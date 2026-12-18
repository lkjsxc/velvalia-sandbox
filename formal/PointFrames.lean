import PointFacts
import CallRules

/-! Point facts over formal2's local frame and direct-call rules. The scalar
fragment has no heap. For a reference value, preserving its carrier alone
would not establish that its backing storage or extent still exists. -/
namespace Vva.PointFacts
open Calls

/-- An edge across a scalar instruction or a returning acyclic scalar call.
The latter consumes actuals, runs the callee and fills the result slot. -/
inductive FrameStep (fs : List Function) : {n : Nat} →
    Stmt n → Slots n Word → Slots n Word → Prop where
  | scalar {s t : Slots n Word} {i : Instr n} :
      Vva.step id Bin.eval s i = some t → FrameStep fs (.scalar i) s t
  | call {s retained t : Slots n Word} {args g d xs w} :
      takeArgs s args = some (xs, retained) → Returns fs g xs w →
      put retained d w = some t → FrameStep fs (.call d g args) s t

/-- Both directions use the existing unfuelled semantics, including the exact
callee's return judgment; the point transition cannot invent a call result. -/
theorem steps_cons {fs : List Function} {r : Fin n} {s : Slots n Word}
    {i : Stmt n} {rest : List (Stmt n)} {w : Word} :
    Steps fs r s (i :: rest) w ↔ ∃ t, FrameStep fs i s t ∧ Steps fs r t rest w := by
  constructor
  · intro h
    cases h with
    | scalar ht tail => exact ⟨_, .scalar ht, tail⟩
    | call args ret ht tail => exact ⟨_, .call args ret ht, tail⟩
  · rintro ⟨_, fst, tail⟩
    cases fst with
    | scalar ht => exact .scalar ht tail
    | call args ret ht => exact .call args ret ht tail

def touched : Stmt n → List (Fin n)
  | .scalar (.lit d _) | .scalar (.copy d _) => [d]
  | .scalar (.transfer d a) | .scalar (.assign a d) => [a,d]
  | .scalar (.binary d _ a b) => [a,b,d]
  | .scalar (.drop a) => [a]
  | .checked _ d _ a b => a.toList ++ [b,d]
  | .call d _ args => d :: args

private theorem put_other {s t : Slots n α} {d j : Fin n} {v : α}
    (h : put s d v = some t) (other : j ≠ d) : t j = s j := by
  cases eq : s d with
  | some v => simp [put, eq] at h
  | none => simpa [put, eq, setSlot, other] using
      congrArg (fun u => u.map (fun (frame : Slots n α) => frame j)) h.symm

private theorem takeArgs_other {s t : Slots n α} {xs : List α} {args : List (Fin n)} {j : Fin n}
    (h : takeArgs s args = some (xs,t)) (other : j ∉ args) : t j = s j := by
  induction args generalizing s xs with
  | nil => simp [takeArgs] at h; cases h.2; rfl
  | cons i is ih =>
    cases hv : s i with
    | none => simp [takeArgs, hv] at h
    | some x =>
      cases hr : takeArgs (setSlot s i none) is with
      | none => simp [takeArgs, hv, hr] at h
      | some pair =>
        obtain ⟨ys, u⟩ := pair
        simp [takeArgs, hv, hr] at h
        have hj : j ≠ i ∧ j ∉ is := by simpa using other
        obtain ⟨_, rfl⟩ := h
        simpa [setSlot, hj.1] using ih hr hj.2

private theorem scalar_other {s t : Slots n Word} {i : Instr n} {j : Fin n}
    (run : Vva.step id Bin.eval s i = some t) (other : j ∉ touched (.scalar i)) :
    t j = s j := by
  cases i with
  | lit d w => exact put_other run (by simpa [touched] using other)
  | copy d a =>
    cases h : s a with
    | none => simp [Vva.step, h] at run
    | some w =>
      exact put_other (by simpa [Vva.step,h] using run : put s d w = some t)
        (by simpa [touched] using other)
  | transfer d a =>
    have hj : j ≠ a ∧ j ≠ d := by simpa [touched] using other
    cases h : s a with
    | none => simp [Vva.step, h] at run
    | some w => simpa [setSlot, hj.1] using
        put_other (by simpa [Vva.step,h] using run : put (setSlot s a none) d w = some t) hj.2
  | assign a d =>
    have hj : j ≠ a ∧ j ≠ d := by simpa [touched] using other
    by_cases h : a = d
    · simp [Vva.step, h] at run
    · cases hs : s a with
      | none => simp [Vva.step, hs, h] at run
      | some w => simpa [setSlot, hj.1] using
          put_other (by simpa [Vva.step,hs,h] using run : put (setSlot s a none) d w = some t) hj.2
  | binary d op a b =>
    have hj : j ≠ a ∧ j ≠ b ∧ j ≠ d := by simpa [touched] using other
    cases hx : s a with
    | none => simp [Vva.step, hx] at run
    | some x =>
      cases hy : (setSlot s a none) b with
      | none => simp [Vva.step, hx, hy] at run
      | some y => simpa [setSlot, hj.1, hj.2.1] using
          put_other (by simpa [Vva.step,hx,hy] using run :
            put (setSlot (setSlot s a none) b none) d (op.eval x y) = some t) hj.2.2
  | drop a =>
    have hj : j ≠ a := by simpa [touched] using other
    cases h : s a with
    | none => simp [Vva.step,h] at run
    | some w =>
      simp [Vva.step,h] at run
      subst t
      simp [setSlot,hj]

theorem frame_preservation {fs : List Function} {s t : Slots n Word} {i : Stmt n}
    (exec : FrameStep fs i s t) (j : Fin n) (other : j ∉ touched i) : t j = s j := by
  cases exec with
  | scalar h => exact scalar_other h other
  | call args ret ht =>
    simp only [touched, List.mem_cons, not_or] at other
    exact (put_other ht other.1).trans (takeArgs_other args other.2)

/-- Semantic frame rule for an assertion depending on several live slots.
Only exact scope-preserving scalar transitions qualify. -/
theorem frame_fact {fs : List Function} {s t : Slots n Word} {i : Stmt n}
    {deps : List (Fin n)} {claim : Slots n Word → Prop}
    (reads : ∀ u v, (∀ j ∈ deps, u j = v j) → claim u → claim v)
    (exec : FrameStep fs i s t) (apart : ∀ j ∈ deps, j ∉ touched i)
    (h : claim s) : claim t :=
  reads s t (fun j live => (frame_preservation exec j (apart j live)).symm) h

#print axioms steps_cons
#print axioms frame_fact
end Vva.PointFacts
