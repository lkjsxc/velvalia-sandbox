import HttpNameControl

namespace Vva.HttpRejection.Framing
open Vva.Input StructuredControl

structure CounterSite where
  head : Nat
  increment : Nat
  latch : Nat
  slot : String
  deriving Repr

/-- Exclude forming any alias to the index, including before its loop.
    Only a whole assignment, a value copy, and retirement can mention the
    slot. Literals, direct-call ordinals and variant tags are separate spaces. -/
private def rankUse (idx : String) (mayAssign : Bool) (row : List String) : Bool := Id.run do
  match row with
  | ["assign", src, dst] => return src != idx && (dst != idx || mayAssign)
  | ["read", dst, "copy", _] => return dst != idx
  | ["drop", _] => return true
  | ["int", dst, _] | ["text", dst, _] => return dst != idx
  | "call" :: dst :: _ :: args | "intrinsic" :: dst :: _ :: args
  | "variant" :: dst :: _ :: args | "binary" :: dst :: _ :: args
  | "unary" :: dst :: _ :: args => return dst != idx && !args.contains idx
  | _ => return !(row.drop 1).contains idx

private def updateSlot (rows : Array (List String)) (types : Array Nat) (head inc : Nat) :
    Option String := do
  let ["int", one, "1"] ← rows[inc]? | none
  let ["read", value, "copy", idx] ← rows[inc+1]? | none
  let ["binary", sum, "\"+\"", left, right] ← rows[inc+2]? | none
  let ["assign", result, dst] ← rows[inc+3]? | none
  guard (left == value && right == one && result == sum && dst == idx &&
    ([one,value,sum,idx].eraseDups.length == 4))
  let ["read", _, "copy", first] ← rows[head]? | none
  guard (first == idx)
  for key in [one, value, sum, idx] do
    let n ← decimal key.toList
    guard (key == toString n && types[n]? == some 4)
  return idx

private def rankWindow (rows : Array (List String)) (idx : String) (head inc latch : Nat) :
    Option Unit := do
  for pc in (List.range (latch - (inc+4))).map (inc+4 + ·) do
    guard (!(← rows[pc]?).contains idx)
  for (row, pc) in rows.toList.zipIdx do
    guard (rankUse idx (pc < head || latch+1 < pc || pc == inc+3) row)

private def checkLoop (rows : Array (List String)) (types : Array Nat) (ops : List Op)
    (head latch : Nat) : Option CounterSite := do
  guard (head > 0 && rows[head-1]? == some ["loop"] && rows[latch]? == some ["continue"] &&
    rows[latch+1]? == some ["end"])
  let tail := ((rows.toList.take latch).drop head).reverse.takeWhile fun row =>
    match row with
    | ["unit", _] | ["drop", _] => true
    | _ => false
  guard (latch ≥ head + tail.length + 4)
  let inc := latch - tail.length - 4
  let idx ← updateSlot rows types head inc
  rankWindow rows idx head inc latch
  let edges ← nameEdges ops ⟨inc, latch+1⟩
  guard (edges == ⟨[(inc-1, inc)], [(latch, head), (latch+1, head)],
    [(latch,[head]), (latch+1,[head])]⟩)
  return ⟨head, inc, latch, idx⟩

/-- Audit every backward transfer of a function with disjoint counted loops.
    Between head visits every other edge goes forward. Successful returns
    from the direct callees are an additional progress obligation. -/
def counterSites (file : List String) (target : Nat) : Option (List CounterSite) := do
  let prelude := file.takeWhile (!·.startsWith "fn ")
  let primitive ← (prelude.filter (·.startsWith "type "))[4]?
  guard (Bundle.typeWords primitive == some ["int", "64", "unsigned"])
  let header :: rest ← callerBlockAt file target | none
  let "fn" :: _ :: arity :: _ ← pure (words header) | none
  let nargs ← decimal arity.toList
  let (decls, body) := rest.span (fun row => (Bundle.localType row).isSome)
  let types ← decls.mapM Bundle.localType
  let rows ← body.mapM Bundle.opWords
  let ops ← rows.mapM controlOp
  let edges ← StructuredControl.edges ops
  let mut sites := []
  let mut last := 0
  for (row, pc) in rows.zipIdx do
    if row == ["continue"] then
      let head ← edges.lookup pc
      guard (last < head)
      let site ← checkLoop rows.toArray types.toArray ops head pc
      let idx ← decimal site.slot.toList
      guard (idx ≥ nargs)
      sites := site :: sites
      last := pc + 1
  let backwards := edges.filter fun (pc, dest) => dest ≤ pc
  let allowed := sites.flatMap fun site => [(site.latch, site.head), (site.latch+1, site.head)]
  guard (backwards.length == allowed.length && backwards.all allowed.contains)
  return sites.reverse

end Vva.HttpRejection.Framing
