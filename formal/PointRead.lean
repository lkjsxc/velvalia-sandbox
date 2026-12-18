import BoundsFacts
import Lending

/-! The only check whose redundancy follows from the loop certificate is
the comparison with the current descriptor's element count. Both reads below
resolve the same generation, path, permission, lifetime and backing element. -/
namespace Vva.PointRead
open Bounds PointFacts

structure Address where
  ref : Lending.Ref
  first : Nat

/-- Live storage for one generation and projected base path at the read point.
A retired or unresolvable path returns none. -/
abbrev Heap := Lending.Storage → List Nat → Option (List Word)

inductive Result where
  | value (w : Word)
  | bounds
  | invalidStorage
  deriving DecidableEq, Repr

def backingRead (heap : Heap) (now : Nat) (a : Address) (k : Word) : Result := Id.run do
  if a.ref.permission != .shared || now ≥ a.ref.expires then return .invalidStorage
  let some xs := heap a.ref.storage a.ref.path | return .invalidStorage
  let some w := xs[a.first+k.toNat]? | return .invalidStorage
  return .value w

def checkedRead (heap : Heap) (now : Nat) (a : Address) (extent k : Word) : Result :=
  if k.toNat < extent.toNat then backingRead heap now a k else .bounds

/-- With an actual checked view of live storage, both operations return the
same element word. The extent is measured in elements relative to this offset. -/
theorem same_element (heap : Heap) (now : Nat) (a : Address) (xs : List Word) (extent k : Word)
    (perm : a.ref.permission = .shared) (alive : now < a.ref.expires)
    (storage : heap a.ref.storage a.ref.path = some xs)
    (fits : a.first + extent.toNat ≤ xs.length) (safe : k.toNat < extent.toNat) :
    ∃ w, backingRead heap now a k = .value w ∧ checkedRead heap now a extent k = .value w := by
  have inside : a.first + k.toNat < xs.length := by omega
  refine ⟨xs[a.first+k.toNat], ?_, ?_⟩ <;>
    simp [Id.run, checkedRead, safe, backingRead, perm, Nat.not_le_of_lt alive, storage,
      List.getElem?_eq_getElem inside]

/-- One guarded read and the same read with that one comparison removed have
identical outcomes on *all* stores and heaps at every visit in the slot model.
A backing fault remains observable. An earlier arithmetic or entry trap
never reaches this instruction. -/
theorem file_read_agreement (rows : List String) (fn pc : Nat) (h : checkAt rows fn pc = true) :
    ∃ p, parseLoop rows fn = some p ∧ p.access = pc ∧
      ∀ (s : Store Address), Reach (SlotStart p) (SlotEdge p) pc s →
        ∀ (a : Address) (extent k : Word), s p.slice = some (.slice a extent) →
          s p.idx = some (.word k) → ∀ heap now,
            checkedRead heap now a extent k = backingRead heap now a k := by
  obtain ⟨p,hp,site,safe⟩ := file_slot_bounds rows fn pc h
  exact ⟨p,hp,site,fun s visit a len k d i heap now =>
    if_pos (safe s visit a len k d i)⟩

#print axioms same_element
#print axioms file_read_agreement
end Vva.PointRead
