import SpatialPaths

namespace AffineSlots

open SpatialPaths

/-- Checker facts for a single local array, after resolving its owner. -/
structure State where
  live : Bool
  maybeLive : Bool
  moved : Nat → Bool
  definitelyMoved : Nat → Bool

def full : State := ⟨true, true, fun _ => false, fun _ => false⟩
def forgotten : State := ⟨false, false, fun _ => false, fun _ => false⟩

def join (a b : State) : State :=
  ⟨a.live && b.live, a.maybeLive || b.maybeLive,
    fun k => a.moved k || b.moved k, fun k => a.definitelyMoved k && b.definitelyMoved k⟩

inductive Place where
  | root
  | slot (index : Nat)
  | dynamic
  deriving DecidableEq

def overlaps : Place → Place → Bool
  | .slot i, .slot j => !separated [i] [j]
  | _, _ => true

/-- Active loans passed here already have the same resolved owner. Reads
    receive the conflicting exclusive loans; mutations receive all blockers. -/
def unblocked (loans : List Place) (p : Place) : Bool :=
  !(loans.any (overlaps p))

def noMoves (n : Nat) (s : State) : Bool :=
  (List.range n).all (fun k => !s.moved k)

def readable (n : Nat) (s : State) (p : Place) (loans : List Place) : Bool :=
  s.live && unblocked loans p &&
    match p with
    | .slot k => decide (k < n) && !s.moved k
    | .root | .dynamic => noMoves n s

def refillable (n : Nat) (s : State) (p : Place) (loans : List Place) : Bool :=
  match p with
  | .slot k => s.live && unblocked loans p && decide (k < n) && s.definitelyMoved k
  | _ => false

def dropSlotAllowed (n : Nat) (s : State) (k : Nat) (loans : List Place)
    (conditional : Bool) : Bool :=
  s.live && unblocked loans (.slot k) && decide (k < n) && (conditional || !s.moved k)

def rootDropAllowed (s : State) (loans : List Place) (conditional : Bool) : Bool :=
  (conditional && !s.maybeLive) || ((conditional || s.live) && unblocked loans .root)

def canReturn (s : State) : Bool := !s.maybeLive

def setMoved (s : State) (index : Nat) (absent : Bool) : State :=
  { s with
      moved := fun k => if k = index then absent else s.moved k
      definitelyMoved := fun k => if k = index then absent else s.definitelyMoved k }

/-- Concrete owner state. A live zero-length shell differs from a dead owner.
    Each live payload has a slot identity and an arbitrary value. -/
abbrev Storage (n : Nat) (α : Type) := Option (Fin n → Option α)

def Agrees (s : State) (storage : Storage n α) : Prop :=
  (s.live = true → storage.isSome = true) ∧
  (s.maybeLive = false → storage = none) ∧
  ∀ slots, storage = some slots → ∀ k : Fin n,
    (s.moved k.val = false → (slots k).isSome = true) ∧
    (s.definitelyMoved k.val = true → slots k = none)

theorem full_agrees (payloads : Fin n → α) : Agrees full (some fun k => some (payloads k)) := by
  simp [Agrees, full]

theorem forget_agrees : Agrees forgotten (none : Storage n α) := by
  simp [Agrees, forgotten]

theorem join_agrees_left {s t : State} {storage : Storage n α}
    (h : Agrees s storage) : Agrees (join s t) storage := by
  constructor
  · exact fun hs => h.1 ((Bool.and_eq_true_iff.mp hs).1)
  constructor
  · exact fun hs => h.2.1 ((Bool.or_eq_false_iff.mp hs).1)
  intro slots hs k
  have point := h.2.2 slots hs k
  exact ⟨fun hm => point.1 ((Bool.or_eq_false_iff.mp hm).1),
    fun hm => point.2 ((Bool.and_eq_true_iff.mp hm).1)⟩

theorem join_comm (a b : State) : join a b = join b a := by
  simp only [join, Bool.and_comm, Bool.or_comm]

theorem join_agrees_right {s t : State} {storage : Storage n α}
    (h : Agrees t storage) : Agrees (join s t) storage := by
  rw [join_comm]
  exact join_agrees_left h

def writeSlot (slots : Fin n → Option α) (index : Fin n) (payload : Option α) :
    Fin n → Option α :=
  fun k => if k = index then payload else slots k

theorem write_matches {s : State} {slots : Fin n → Option α} (index : Fin n)
    (h : Agrees s (some slots)) (payload : Option α) :
    Agrees (setMoved s index.val payload.isNone) (some (writeSlot slots index payload)) := by
  simp only [Agrees, Option.isSome_some, implies_true, reduceCtorEq, false_implies,
    Option.some.injEq, forall_eq', true_and]
  refine ⟨fun hm => Option.noConfusion (h.2.1 hm), ?_⟩
  intro k
  by_cases eq : k = index
  · subst k
    cases payload <;> simp [setMoved, writeSlot]
  · have ne : k.val ≠ index.val := fun he => eq (Fin.ext he)
    simpa [setMoved, writeSlot, eq, ne] using h.2.2 slots rfl k

theorem move_transfers {s : State} {storage : Storage n α} {k : Nat}
    {loans : List Place} (h : Agrees s storage) (allowed : readable n s (.slot k) loans = true) :
    ∃ (index : Fin n), ∃ slots payload,
      index.val = k ∧ storage = some slots ∧ slots index = some payload ∧
      (writeSlot slots index none) index = none ∧
      (∀ j, j ≠ index → (writeSlot slots index none) j = slots j) ∧
      Agrees (setMoved s k true) (some (writeSlot slots index none)) := by
  simp [readable, Bool.and_eq_true] at allowed
  obtain ⟨⟨alive, _⟩, hk, present⟩ := allowed
  have live := h.1 alive
  cases storage with
  | none => contradiction
  | some slots =>
    let index : Fin n := ⟨k, hk⟩
    have occupied := (h.2.2 slots rfl index).1 present
    cases found : slots index with
    | none => simp [found] at occupied
    | some payload =>
      exact ⟨index, slots, payload, rfl, rfl, found, by simp [writeSlot],
        fun j hj => by simp [writeSlot, hj], write_matches index h none⟩

theorem refill_transfers {s : State} {storage : Storage n α} {k : Nat}
    {loans : List Place} (h : Agrees s storage)
    (allowed : refillable n s (.slot k) loans = true) (payload : α) :
    ∃ (index : Fin n), ∃ slots, index.val = k ∧ storage = some slots ∧ slots index = none ∧
      (writeSlot slots index (some payload)) index = some payload ∧
      (∀ j, j ≠ index → (writeSlot slots index (some payload)) j = slots j) ∧
      Agrees (setMoved s k false) (some (writeSlot slots index (some payload))) := by
  simp [refillable, Bool.and_eq_true] at allowed
  obtain ⟨⟨⟨alive, _⟩, hk⟩, absent⟩ := allowed
  have live := h.1 alive
  cases storage with
  | none => contradiction
  | some slots =>
    let index : Fin n := ⟨k, hk⟩
    exact ⟨index, slots, rfl, rfl, (h.2.2 slots rfl index).2 absent, by simp [writeSlot],
      fun j hj => by simp [writeSlot, hj], write_matches index h (some payload)⟩

-- The cleanup delta identifies the consumed shell and every remaining
-- payload by slot. An absent shell emits no delta, even at extent zero.
def cleanupRoot (storage : Storage n α) : Storage n α × Storage n α :=
  (storage, none)

theorem root_cleanup_exact {s : State} {storage : Storage n α} {loans : List Place}
    {conditional : Bool} (h : Agrees s storage)
    (allowed : rootDropAllowed s loans conditional = true) :
    (cleanupRoot storage).1 = storage ∧ Agrees forgotten (cleanupRoot storage).2 ∧
      (conditional = false → storage.isSome = true) := by
  refine ⟨rfl, forget_agrees, ?_⟩
  intro strict
  exact h.1 (by simp [rootDropAllowed, strict, Bool.and_eq_true] at allowed; exact allowed.1)

theorem whole_read_live {s : State} {storage : Storage n α} {loans : List Place}
    (h : Agrees s storage) (allowed : readable n s .root loans = true) :
    ∃ slots, storage = some slots ∧ ∀ k, (slots k).isSome = true := by
  simp [readable, noMoves, Bool.and_eq_true, List.all_eq_true] at allowed
  have live := h.1 allowed.1.1
  cases storage with
  | none => contradiction
  | some slots =>
    exact ⟨slots, rfl, fun k => (h.2.2 slots rfl k).1 (allowed.2 k k.isLt)⟩

theorem slot_cleanup_exact {s : State} {storage : Storage n α} {k : Nat}
    {loans : List Place} {conditional : Bool} (h : Agrees s storage)
    (allowed : dropSlotAllowed n s k loans conditional = true) :
    ∃ (index : Fin n), ∃ slots, index.val = k ∧ storage = some slots ∧
      (conditional = false → (slots index).isSome = true) ∧
      (writeSlot slots index none) index = none ∧
      (∀ j, j ≠ index → (writeSlot slots index none) j = slots j) ∧
      Agrees (setMoved s k true) (some (writeSlot slots index none)) := by
  simp [dropSlotAllowed, Bool.and_eq_true] at allowed
  obtain ⟨⟨⟨alive, _⟩, hk⟩, drop⟩ := allowed
  have live := h.1 alive
  cases storage with
  | none => contradiction
  | some slots =>
    let index : Fin n := ⟨k, hk⟩
    refine ⟨index, slots, rfl, rfl, ?_, by simp [writeSlot],
      fun j hj => by simp [writeSlot, hj], write_matches index h none⟩
    intro strict
    exact (h.2.2 slots rfl index).1 (by simpa [strict] using drop)

theorem normal_return_discharged {s : State} {storage : Storage n α}
    (h : Agrees s storage) (allowed : canReturn s = true) : storage = none := by
  exact h.2.1 (by simpa [canReturn] using allowed)

end AffineSlots
