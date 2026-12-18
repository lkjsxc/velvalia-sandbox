import Bundle
import ControlMap

namespace Vva.HttpRejection
open Vva.Input StructuredControl

/-- Read control from every instruction of an admitted caller, including the
    outer loops. Successful non-control steps fall through. Trap and return
    leave the frame. Whole-file IR admission is a separate prerequisite. -/
def controlOp (row : List String) : Option Op :=
  match row with
  | ["if", _] => some .if_
  | ["else"] => some .else_
  | ["end"] => some .end
  | ["loop"] => some .loop
  | ["break"] => some (.break 0)
  | ["continue"] => some (.continue 0)
  | ["break-to", depth] => (decimal depth.toList).map .break
  | ["continue-to", depth] => (decimal depth.toList).map .continue
  | ["return", _] | "trap" :: _ => some .stop
  | op :: _ =>
    if ["assign", "binary", "borrow", "call", "drop", "drop-if", "int", "intrinsic", "read",
        "slice-borrow", "struct", "tag-test-place", "text", "unary", "unit", "variant",
        "view-range"].contains op then some .plain else none
  | [] => none

def callerBlockAt (rows : List String) (caller : Nat) : Option (List String) := do
  Bundle.functionAt caller (← Bundle.functionSection rows)

def callerOps (block : List String) : Option (List Op) := do
  let "fn" :: _ :: "2" :: _ :: _ ← words <$> block.head? | none
  let (_, body) := block.drop 1 |>.span (fun row => (Bundle.localType row).isSome)
  body.mapM (fun row => (Bundle.opWords row).bind controlOp)

structure NameRegion where
  init : Nat
  last : Nat

def NameRegion.contains (region : NameRegion) (pc : Nat) : Bool :=
  region.init ≤ pc && pc ≤ region.last

structure NameEdges where
  entries : List (Nat × Nat)
  exits : List (Nat × Nat)
  transfers : List (Nat × List Nat)
  deriving DecidableEq, Repr

/-- Include every possible incoming edge, even when its source lies outside
    the name loop. Inside the window retain every non-fallthrough successor
    list, including terminal instructions with no successors. -/
def nameEdges (ops : List Op) (region : NameRegion) : Option NameEdges := do
  guard (0 < region.init && region.init ≤ region.last && region.last + 1 < ops.length)
  let jumps ← StructuredControl.edges ops
  let mut pending := jumps.mergeSort (fun a b => a.1 ≤ b.1)
  let mut entries := []
  let mut exits := []
  let mut transfers := []
  for (op, pc) in ops.zipIdx do
    let jump := pending.head?.filter (fun edge => edge.1 == pc)
    if jump.isSome then
      pending := pending.drop 1
    let inside := region.contains pc
    let successors := ControlMap.interpreterTargets op pc (jump.map Prod.snd)
    for dest in successors do
      if !inside && region.contains dest then
        entries := (pc, dest) :: entries
      if inside && !region.contains dest then
        exits := (pc, dest) :: exits
    if inside && successors != [pc + 1] then
      transfers := (pc, successors) :: transfers
  guard pending.isEmpty
  return ⟨entries.reverse, exits.reverse, transfers.reverse⟩

/-- Layout of the parser's standalone name scan after splitting at the
    first colon. Offsets start at the index initializer. The exhausted-index
    break is the only normal exit. Returning the error leaves the frame. -/
def splitNameEdges (init : Nat) : NameEdges where
  entries := [(init - 1, init)]
  exits := [(init + 11, init + 65)]
  transfers := [
    (init + 10, [init + 11, init + 13]),
    (init + 11, [init + 65]),
    (init + 18, [init + 19, init + 51]),
    (init + 48, []),
    (init + 50, [init + 54]),
    (init + 63, [init + 3]),
    (init + 64, [init + 3])]

end Vva.HttpRejection
