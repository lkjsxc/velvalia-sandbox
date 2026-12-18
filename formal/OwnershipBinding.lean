import Bundle
import OwnershipControls

namespace OwnershipBinding

open Vva

structure Body where
  types : List String
  rows : List String

def body (rows : List String) (function : Nat) (name : String) : Option Body := do
  let table ← Bundle.parse (rows.filter (fun line => line.toList.head? != some '#'))
  let code ← table.bodies[function]?
  let "fn" :: label :: _ ← code.head?.map Input.words | none
  guard (label.toList == '"' :: (name.toList ++ ['"']))
  return ⟨table.types, code⟩

def pc (b : Body) (index : Nat) : Option (List String) :=
  (b.rows.filterMap Bundle.opWords)[index]?

def extent (b : Body) (localId : Nat) : Option Nat := do
  let ty ← (b.rows.filter (fun row => (Input.words row).head? == some "local"))[localId]? >>= Bundle.localType
  let ["array", _, len] ← b.types[ty]? >>= Bundle.typeWords | none
  Input.decimal len.toList

def contract (b : Body) : Option PairTransport.Contract := do
  let marked ← (b.rows.filter (fun row => (Input.words row).head? == some "return-leaf")).mapM fun row => do
    let ["return-leaf", "0", "field", slot, "disjoint", owner] := Input.words row | none
    return ([← Input.decimal slot.toList], ⟨← Input.decimal owner.toList, []⟩)
  PairTransport.declare marked

/-- Replay the identical straight-line prefix of the raw intrinsic twins.
    Obtain extent from the owner's declared type and values from the two index
    definitions wired to this exact intrinsic instruction. -/
def rawSplit (b : Body) (site : Nat) : Option (Option SplitPartitions.Split) := do
  let ["intrinsic", _, "disjoint_mut", input, left, right] ← pc b site | none
  let ["slice-borrow", dst, "mut", owner] ← pc b (site - 1) | none
  let ["int", r, j] ← pc b (site - 2) | none
  let ["int", l, i] ← pc b (site - 3) | none
  let "array" :: initialized :: elements ← pc b (site - 4) | none
  guard (site ≥ 4 && dst == input && r == right && l == left && l != r &&
    initialized == owner && ![l, r, dst].contains owner && dst != l && dst != r)
  let n ← extent b (← Input.decimal owner.toList)
  guard (elements.length == n)
  return SplitPartitions.select n (← Input.decimal i.toList) (← Input.decimal j.toList)

/-- The emitted specimens immediately transfer their initializer to the
    named owner local. Raw specimens initialize the named owner directly. -/
def arrayOwner (b : Body) (init : Nat) : Option (Nat × Nat) := do
  let "array" :: owner :: elements ← pc b init | none
  let owner ← match pc b (init + 1) with
    | some ["assign", src, dst] => if src == owner then some dst else none
    | _ => some owner
  let owner ← Input.decimal owner.toList
  let n ← extent b owner
  guard (elements.length == n)
  return (owner, n)

def movedSlot (b : Body) (init site : Nat) : Option (Nat × Nat × Nat) := do
  let (owner, n) ← arrayOwner b init
  let ["read", _, "move", used, "field", field] ← pc b site | none
  guard (Input.decimal used.toList == some owner && init < site)
  return (owner, n, ← Input.decimal field.toList)

end OwnershipBinding
