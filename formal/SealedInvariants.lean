import SealedOwners

namespace Vva.Sealed.Invariant

/-- All fields of Physical are ordinary machine values. The private model can
    itself fail on a physical input outside the declared invariant. -/
structure Provider (Physical : Type) where
  surface : Surface
  body : Body Physical
  valid : Physical → Prop
  model : Physical → Option Word

/-- A successful physical construction may never be hidden by a failing model.
    Both sides of a successful return refer to the very object being published. -/
structure Evidence (p : Provider S) (m : Meaning) : Prop where
  make : ∀ x, match p.body.make x with
    | none => m.make x = none
    | some s => p.valid s ∧ ∃ w, m.make x = some w ∧ p.model s = some w
  observe : ∀ s, p.valid s → ∃ w, p.model s = some w ∧ ∀ side, p.body.read side s = some w

theorem establishes (h : Evidence p m) (actual : p.body.make x = some s) : p.valid s := by
  have post := h.make x
  rw [actual] at post
  exact post.1

/-- The relation concerns raw physical handles already in the client and their
    corresponding public words. A closed client starts with the nil case. -/
inductive Related (p : Provider S) : List S → List Word → Prop where
  | nil : Related p [] []
  | cons : p.valid s → p.model s = some w → Related p ss vs → Related p (s :: ss) (w :: vs)

private theorem lookup {p : Provider S} (rel : Related p ss vs) (i : Nat) (hi : i < ss.length) :
    ∃ s w, ss[i]? = some s ∧ vs[i]? = some w ∧ p.valid s ∧ p.model s = some w := by
  induction rel generalizing i with
  | nil => simp at hi
  | cons inv model _ ih =>
    cases i with
    | zero => exact ⟨_, _, rfl, rfl, inv, model⟩
    | succ j => exact ih j (Nat.lt_of_succ_lt_succ hi)

private theorem reads (ev : Evidence p m) (inv : p.valid s) (model : p.model s = some w) :
    ∀ side, p.body.read side s = some w := by
  obtain ⟨v, hv, read⟩ := ev.observe s inv
  cases Option.some.inj (hv.symm.trans model)
  exact read

/-- Simultaneously prove every reached law use and the complete observation.
    This includes a law use before a failing suffix. No subtype or constructor
    premise is supplied by the client. -/
theorem simulation {p : Provider S} (ev : Evidence p m) (outside : principal ≠ api.owner)
    (audit : Bool) (c : Code) (ws : List Word) (ss : List S) (vs : List Word)
    (rel : Related p ss vs) (ok : check principal api ws.length ss.length c = true) :
    ValidUses p.body ws ss c ∧ run p.body audit ws ss c = run (abstractBody m) false ws vs c := by
  induction c generalizing ws ss vs with
  | ret => exact ⟨trivial, rfl⟩
  | emit v k ih =>
    obtain ⟨uses, eq⟩ := ih ws ss vs rel (Bool.and_eq_true_iff.mp ok).2
    exact ⟨uses, by simp only [run, eq]⟩
  | make v k ih =>
    have hk := (Bool.and_eq_true_iff.mp ok).2
    have spec := ev.make (v.value ws)
    cases actual : p.body.make (v.value ws) with
    | none =>
      rw [actual] at spec
      exact ⟨fun s hs => by simp [actual] at hs, by simp [run, nextValue, actual, abstractBody, spec]⟩
    | some s =>
      rw [actual] at spec
      obtain ⟨inv, w, abstract, model⟩ := spec
      obtain ⟨uses, eq⟩ := ih ws (s :: ss) (w :: vs) (.cons inv model rel) hk
      refine ⟨fun t ht => ?_, ?_⟩
      · cases Option.some.inj (ht.symm.trans actual)
        exact uses
      · simpa [run, nextValue, actual, abstractBody, abstract] using eq
  | read side i k ih =>
    obtain ⟨bound, hk⟩ := Bool.and_eq_true_iff.mp ok
    obtain ⟨s, w, hs, hw, inv, model⟩ := lookup rel i (of_decide_eq_true bound)
    have read := reads ev inv model side
    obtain ⟨uses, eq⟩ := ih (w :: ws) ss vs rel hk
    refine ⟨fun t v ht hv => ?_, ?_⟩
    · cases Option.some.inj (ht.symm.trans hs)
      cases Option.some.inj (hv.symm.trans read)
      exact uses
    · simpa [run, nextValue, hs, hw, abstractBody, read] using eq
  | ifZero v y n iy ino =>
    obtain ⟨hy, hn⟩ := Bool.and_eq_true_iff.mp ok
    by_cases hv : v.value ws = 0
    · simpa only [ValidUses, run, if_pos hv] using iy ws ss vs rel (Bool.and_eq_true_iff.mp hy).2
    · simpa only [ValidUses, run, if_neg hv] using ino ws ss vs rel hn
  | useLaw a b k ih =>
    obtain ⟨pre, hk⟩ := Bool.and_eq_true_iff.mp ok
    obtain ⟨bound, rfl⟩ := of_decide_eq_true pre
    obtain ⟨s, w, hs, _, inv, model⟩ := lookup rel a bound
    have read := reads ev inv model
    obtain ⟨uses, eq⟩ := ih ws ss vs rel hk
    refine ⟨⟨⟨s, w, hs, hs, read .left, read .right⟩, uses⟩, ?_⟩
    cases audit <;> simpa [run, nextValue, hs, read] using eq
  | privateOp op => simp [check, permits, outside] at ok

structure Linked (req edge : Edge) (p : Provider S) (laws : Surface → Meaning) (c : Code) : Prop where
  admitted : admit req edge c = true
  binding : edge.provider = p.surface
  evidence : Evidence p (laws p.surface)

private theorem closed (h : Linked req edge p laws c) (audit : Bool) :
    ValidUses p.body [] [] c ∧
    run p.body audit [] [] c = run (abstractBody (laws edge.provider)) false [] [] c := by
  obtain ⟨same, ok⟩ := Bool.and_eq_true_iff.mp h.admitted
  exact simulation (h.binding.symm ▸ h.evidence) (of_decide_eq_true same).2 audit c [] [] [] .nil ok

theorem linkedUses (h : Linked req edge p laws c) : ValidUses p.body [] [] c := (closed h true).1

theorem linkLawPreservation (h : Linked req edge p laws c) :
    run p.body true [] [] c = run p.body false [] [] c :=
  (closed h true).2.trans (closed h false).2.symm

theorem linkedOpacity {p : Provider P} {q : Provider Q}
    (old : Linked req edge p laws c) (new : Linked req edge q laws c) :
    run p.body false [] [] c = run q.body false [] [] c :=
  (closed old false).2.trans (closed new false).2.symm

theorem reuse (old : Linked req edge p laws c) (same : p.surface = q.surface)
    (fresh : Evidence q (laws q.surface)) : Linked req edge q laws c :=
  ⟨old.admitted, old.binding.trans same, fresh⟩

/-- Slice 2 providers already certified on every physical input have the
    trivial invariant and a model that returns on every state. -/
def allPhysical (p : Sealed.Package S) : Provider S :=
  ⟨p.surface, p.body, fun _ => True, fun s => some (p.model s)⟩

theorem ofAllPhysical (link : Sealed.Linked req edge p laws c) :
    Linked req edge (allPhysical p) laws c := by
  refine ⟨link.admitted, link.binding, ?_⟩
  constructor
  · intro x
    have contract := link.evidence.make x
    simp only [allPhysical]
    cases made : p.body.make x with
    | none => simpa [made] using contract.symm
    | some s => exact ⟨trivial, p.model s, by simpa [made] using contract.symm, rfl⟩
  · exact fun s _ => ⟨p.model s, rfl, fun side => link.evidence.read side s⟩

#print axioms ofAllPhysical
#print axioms establishes
#print axioms simulation
#print axioms linkedUses
#print axioms linkLawPreservation
#print axioms linkedOpacity
#print axioms reuse
end Vva.Sealed.Invariant
