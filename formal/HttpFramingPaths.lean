import HttpNameOperands
import HttpBytePaths

namespace Vva.HttpRejection.Framing
open Vva.Input StructuredControl

abbrev Slots := List (String × Value)

private def takeSlot (s : Slots) (key : String) : Option (Value × Slots) := do
  return (← s.lookup key, s.eraseP (·.1 == key))

private def storeSlot (s : Slots) (key : String) (v : Value) : Option Slots := do
  guard ((decimal key.toList).map toString == some key && (s.lookup key).isNone)
  return (key, v) :: s

structure TraceCuts where
  head : Nat := 3
  whitespace : Option Nat := none
  cut : Nat → Option (Slots → Option Path) := fun _ => none

/-- Symbolically execute until return or the first backedge. Emit every
    indexed load, exclusive range and addition, even if its value is later
    discarded. Admission supplies the instruction types and loan validity. -/
def trace (cuts : TraceCuts) (rows : Array (List String)) (jumps : List (Nat × Nat))
    (args : Slots) (index : String) : Nat → Nat → Slots → Option Path
  | 0, _, _ => none
  | fuel + 1, pc, s => do
    if let some terminal := cuts.cut pc then return ← terminal s
    let resume := trace cuts rows jumps args index fuel
    let next := resume (pc + 1)
    let put := fun slots key value => do next (← storeSlot slots key value)
    let row ← rows[pc]?
    match row with
    | ["loop"] => next s
    | ["unit", d] => put s d .unit
    | ["int", d, n] => put s d (.lit (← decimal n.toList))
    | ["read", d, "copy", a] | ["borrow", d, "shared", a, "deref"] =>
      put s d (← s.lookup a)
    | ["assign", a, d] =>
      let (v, s) ← takeSlot s a
      next (← storeSlot (s.eraseP (·.1 == d)) d v)
    | ["drop", a] => next (← takeSlot s a).2
    | ["intrinsic", d, "\"vec_len\"", a] =>
      let (v, s) ← takeSlot s a
      put s d (.len v)
    | ["read", d, "copy", a, "deref", "index", i] =>
      let v := Value.byte (← s.lookup a) (← s.lookup i)
      return .requireValue v (← put s d v)
    | ["view-range", d, "shared", "exclusive", i, j, a, "deref"] =>
      let (lo, s) ← takeSlot s i
      let (hi, s) ← takeSlot s j
      let v := Value.range (← s.lookup a) lo hi
      return .requireValue v (← put s d v)
    | ["call", d, fn, a] =>
      let target ← decimal fn.toList
      guard (cuts.whitespace == some target)
      let (byte, s) ← takeSlot s a
      put s d (.whitespace byte)
    | ["unary", d, "\"!\"", a] =>
      let (v, s) ← takeSlot s a
      put s d (.neg v)
    | ["binary", d, op, a, b] =>
      guard (["\"+\"", "\"-\"", "\"<\"", "\"<=\"", "\">\"", "\">=\"", "\"==\"", "\"!=\""].contains op)
      let (x, s) ← takeSlot s a
      let (y, s) ← takeSlot s b
      let v := Value.binary op x y
      let tail ← put s d v
      return if op == "\"+\"" || op == "\"-\"" then .requireValue v tail else tail
    | ["struct", d, a, b] =>
      let (x, s) ← takeSlot s a
      let (y, s) ← takeSlot s b
      put s d (.pair x y)
    | ["struct", d, a, b, c] =>
      let (x, s) ← takeSlot s a
      let (y, s) ← takeSlot s b
      let (z, s) ← takeSlot s c
      put s d (.triple x y z)
    | ["variant", d, tag, a] =>
      let (v, s) ← takeSlot s a
      put s d (.variant (← decimal tag.toList) v)
    | ["if", a] =>
      let (v, s) ← takeSlot s a
      return .test v (← next s) (← resume (← jumps.lookup pc) s)
    | ["else"] | ["break"] => resume (← jumps.lookup pc) s
    | ["end"] =>
      guard ((jumps.lookup pc).isNone)
      next s
    | ["continue"] =>
      guard (jumps.lookup pc == some cuts.head)
      let (i, s) ← takeSlot s index
      guard (s.length == args.length && args.all (fun (a, v) => s.lookup a == some v))
      return .again i
    | ["return", a] =>
      let (v, s) ← takeSlot s a
      guard s.isEmpty
      return .returned v
    | _ => none

private def fileMetadata : List String → Bool
  | [] => true
  | ["file", ordinal] => (decimal ordinal.toList).isSome
  | _ => false

private def helperRows (file block : List String) (hasDelimiter : Bool) :
    Option (List Nat × List (List String)) := do
  let header :: localsAndCode := block | none
  let "fn" :: _ :: arity :: result :: metadata := words header | none
  guard (fileMetadata metadata && arity == (if hasDelimiter then "2" else "1"))
  let (leaves, tail) := localsAndCode.span (·.startsWith "return-leaf ")
  let projection := if hasDelimiter then "field " else "variant 0 0 field "
  let expected := ["1", "0"].map (fun field => "return-leaf 0 " ++ projection ++ field ++ " bound 0")
  guard (leaves.mergeSort == expected.mergeSort)
  let (decls, rows) := tail.span (fun row => (Bundle.localType row).isSome)
  let types ← decls.mapM Bundle.localType
  let view ← types[0]?
  guard (!hasDelimiter || types[1]? == some 5)
  framingTypes file view (← decimal result.toList) hasDelimiter types
  return (types, ← rows.mapM Bundle.opWords)

private def initialIndex (types : List Nat) (code : List (List String)) (args : Slots) :
    Option String := do
  let [["int", zero, "0"], ["assign", source, idx], ["loop"]] := code.take 3 | none
  guard (zero == source && (decimal zero.toList).map toString == some zero)
  let slot ← decimal idx.toList
  guard (idx == toString slot && types[slot]? == some 4)
  guard ((args.lookup zero).isNone && (args.lookup idx).isNone)
  return idx

/-- The only live values at loop entry are the formals and the index.
    The concrete entry initializes that same index to zero. Loop resumption
    verifies the unchanged formals and consumes every other temporary. -/
def helperPath (file : List String) (target : Nat) (hasDelimiter : Bool) : Option Path := do
  let block ← callerBlockAt file target
  let (types, code) ← helperRows file block hasDelimiter
  let args : Slots := if hasDelimiter then [("0", .bytes), ("1", .parameter)] else [("0", .bytes)]
  let idx ← initialIndex types code args
  let edges ← StructuredControl.edges (← code.mapM controlOp)
  trace {} code.toArray edges args idx code.length 3 ((idx, .index) :: args)

def commaFieldPath (file : List String) (target : Nat) : Option Path := do
  let header :: rest ← callerBlockAt file target | none
  let "fn" :: _ :: "2" :: result :: meta := words header | none
  guard (meta == ["from", "0"] || (meta.length == 4 && meta.drop 2 == ["from", "0"] && fileMetadata (meta.take 2)))
  let (decls, rows) := rest.span (fun row => (Bundle.localType row).isSome)
  let types ← decls.mapM Bundle.localType
  let view ← types[0]?
  let prelude := file.takeWhile (!·.startsWith "fn ")
  byteView prelude view
  guard (types[1]? == some 4)
  let tuple ← decimal result.toList
  let decl ← (prelude.filter (·.startsWith "type "))[tuple]?
  let "type " :: _ :: tail := splitChar '"' decl | none
  guard ((words (String.intercalate "\"" tail)).drop 1 ==
    ["struct", "copy", "\"0\"", toString view, "\"1\"", "4", "\"2\"", "1"])
  let allowed := [0, 1, 4, 5, view, tuple]
  guard (types.all allowed.contains)
  for row in prelude do
    if let ["destructor", ty, _] := words row then
      guard (!allowed.contains (← decimal ty.toList))
  let code ← rows.mapM Bundle.opWords
  let [["read", tmp, "copy", "1"], ["assign", src, idx], ["loop"]] := code.take 3 | none
  let slot ← decimal idx.toList
  let scratch ← decimal tmp.toList
  guard (tmp == src && tmp == toString scratch && idx == toString slot &&
    scratch != slot && scratch ≥ 2 && slot ≥ 2 &&
    types[scratch]? == some 4 && types[slot]? == some 4)
  let args : Slots := [("0", .bytes), ("1", .parameter)]
  let edges ← StructuredControl.edges (← code.mapM controlOp)
  trace {} code.toArray edges args idx code.length 3 ((idx, .index) :: args)

/-- All three emptiness tests must select the same helper and its only
    return must compare the length of argument zero with zero. -/
def emptyPath (file : List String) (target : Nat) : Option Path := do
  let header :: rest ← callerBlockAt file target | none
  let "fn" :: _ :: "1" :: "1" :: meta := words header | none
  guard (fileMetadata meta)
  let (decls, rows) := rest.span (fun row => (Bundle.localType row).isSome)
  let types ← decls.mapM Bundle.localType
  let view ← types[0]?
  byteView (file.takeWhile (!·.startsWith "fn ")) view
  guard (types.all [0, 1, 4, view].contains)
  let code ← rows.mapM Bundle.opWords
  let edges ← StructuredControl.edges (← code.mapM controlOp)
  let args : Slots := [("0", .bytes)]
  trace {} code.toArray edges args "" code.length 0 args

end Vva.HttpRejection.Framing
