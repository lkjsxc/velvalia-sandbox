import Bundle

/-! A program point is the instruction about to execute in a particular function
and invocation. Its meaning is universal over finite execution prefixes,
including arbitrarily many trips around a loop. The state type selects which
observations must be retained (e.g. a complete descriptor, not its name). -/
namespace Vva.PointFacts

variable {σ : Type} {start : Nat → σ → Prop} {edge : Nat → σ → Nat → σ → Prop}

inductive Reach (start : Nat → σ → Prop) (edge : Nat → σ → Nat → σ → Prop) :
    Nat → σ → Prop where
  | entry {p s} : start p s → Reach start edge p s
  | step {p s q t} : Reach start edge p s → edge p s q t → Reach start edge q t

def Holds (start : Nat → σ → Prop) (edge : Nat → σ → Nat → σ → Prop)
    (pc : Nat) (claim : σ → Prop) : Prop :=
  ∀ s, Reach start edge pc s → claim s

theorem invariant {inv : Nat → σ → Prop}
    (hentry : ∀ p s, start p s → inv p s)
    (hstep : ∀ p s q t, Reach start edge p s → inv p s → edge p s q t → inv q t) :
    ∀ p, Holds start edge p (inv p) := by
  intro p s run
  induction run with
  | entry h => exact hentry _ _ h
  | step before move ih => exact hstep _ _ _ _ before ih move

/-- At a join all reachable incoming edges count. A trap/return with no
successor contributes no state; a loop backedge contributes on every visit. -/
theorem all_predecessors {q : Nat} {P : σ → Prop} :
    Holds start edge q P ↔
      (∀ s, start q s → P s) ∧
      (∀ p s t, Reach start edge p s → edge p s q t → P t) := by
  constructor
  · intro h
    exact ⟨fun s init => h s (.entry init), fun _ _ t path e => h t (.step path e)⟩
  · rintro ⟨init, incoming⟩ t h
    cases h with
    | entry first => exact init _ first
    | step path last => exact incoming _ _ _ path last

/-- A path's old observation can be used on a new edge if its current value
agrees. A changed observation needs fresh evidence for the target predicate. -/
theorem transport {α : Type} {P : α → Prop} {old new : σ → α} {s t : σ}
    (fact : P (old s)) (same : new t = old s) : P (new t) := same ▸ fact

/-- A concrete path is sufficient to disprove a universal program-point claim. -/
theorem refuted {p : Nat} {s : σ} {P : σ → Prop}
    (path : Reach start edge p s) (wrong : ¬ P s) : ¬ Holds start edge p P :=
  fun all => wrong (all s path)

#print axioms invariant
#print axioms all_predecessors
end Vva.PointFacts
