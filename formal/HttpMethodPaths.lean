import HttpFramingPaths

namespace Vva.HttpRejection.Framing
open Vva.Input StructuredControl

private structure MethodBody where
  rows : Array (List String)
  jumps : List (Nat × Nat)

private def methodBody (file : List String) (target : Nat) (formals : List Nat)
    (result : Nat) (borrowed : Bool) (allowed : List Nat) : Option MethodBody := do
  let header :: rest ← callerBlockAt file target | none
  let "fn" :: _ :: arity :: ret :: metadata := words header | none
  guard (arity == toString formals.length && ret == toString result)
  let tail := if metadata.head? == some "file" then metadata.drop 2 else metadata
  guard ((metadata.head? != some "file" || (metadata[1]?.bind (fun s => decimal s.toList)).isSome) &&
    tail == (if borrowed then ["from", "0"] else []))
  let (decls, rows) := rest.span (fun row => (Bundle.localType row).isSome)
  let types ← decls.mapM Bundle.localType
  guard (types.take formals.length == formals && types.all allowed.contains)
  for row in file.takeWhile (!·.startsWith "fn ") do
    if let ["destructor", ty, _] := words row then
      guard (!allowed.contains (← decimal ty.toList))
  let ops ← rows.mapM Bundle.opWords
  return ⟨ops.toArray, ← StructuredControl.edges (← ops.mapM controlOp)⟩

private def stateIs (actual expected : Slots) : Bool :=
  actual.length == expected.length && expected.all fun (key, v) => actual.lookup key == some v

private def atState (pc : Nat) (expected : Slots) (exit : Path) :
    Nat → Option (Slots → Option Path) := fun here =>
  if here == pc then some fun s => if stateIs s expected then some exit else none else none

private def unaryBody (file : List String) (target : Nat) : Option Path := do
  let b ← methodBody file target [5] 1 false [1, 5]
  let args : Slots := [("0", .parameter)]
  trace {} b.rows b.jumps args "" b.rows.size 0 args

/-- Each cut checks every live slot at that point. The leading trim loop
    passes its index and the original length to the trailing loop. The latter
    preserves that first index at its backedge and returns a source range. -/
def auditComparisons (file : List String) (trim equal : Nat) : Option Nat := do
  let _ :: rest ← callerBlockAt file trim | none
  let view ← rest.head?.bind Bundle.localType
  byteView (file.takeWhile (!·.startsWith "fn ")) view
  let allowed := [0, 1, 4, 5, view]
  let t ← methodBody file trim [view] view true allowed
  let ["call", _, ws, _] ← t.rows[15]? | none
  let space ← decimal ws.toList
  guard (unaryBody file space == some wsPath)
  let bytes : Slots := [("0", .bytes)]
  let start := atState 3 (("2", .lit 0) :: bytes) (.again (.lit 0))
  guard (trace {cut := start} t.rows t.jumps bytes "" t.rows.size 0 bytes == some (.again (.lit 0)))
  let left : Slots := ("2", .index) :: bytes
  let switch := atState 44 (("25", size) :: left) (.returned (.pair .index size))
  guard (trace {whitespace := some space, cut := switch} t.rows t.jumps bytes "2"
    t.rows.size 3 left == some trimLeftPath)
  let right : Slots := ("2", .parameter) :: bytes
  guard (trace {head := 44, whitespace := some space} t.rows t.jumps right "25"
    t.rows.size 44 (("25", .index) :: right) == some trimRightPath)
  let e ← methodBody file equal [view, view] 1 false allowed
  let args : Slots := [("0", .bytes), ("1", .peer)]
  let first := atState 23 (("14", .lit 0) :: args) (.again (.lit 0))
  guard (trace {cut := first} e.rows e.jumps args "" e.rows.size 0 args == some equalityEntryPath)
  guard (trace {head := 23} e.rows e.jumps args "14" e.rows.size 23
    (("14", .index) :: args) == some equalityLoopPath)
  return space


/-- Start a boolean byte validator at its real zero assignment. At the backedge
    only the formal view and the next index may remain. -/
def byteValidatorLoop (file : List String) (target : Nat) : Option Path := do
  let _ :: rest ← callerBlockAt file target | none
  let (decls, _) := rest.span (fun row => (Bundle.localType row).isSome)
  let types ← decls.mapM Bundle.localType
  let view ← types[0]?
  byteView (file.takeWhile (!·.startsWith "fn ")) view
  let body ← methodBody file target [view] 1 false [0, 1, 4, 5, view]
  let ["assign", _, idx] ← body.rows[1]? | none
  let index ← decimal idx.toList
  guard (idx == toString index && types[index]? == some 4 && body.rows[2]? == some ["loop"])
  let args : Slots := [("0", .bytes)]
  let start := atState 3 ((idx, .lit 0) :: args) (.again (.lit 0))
  guard (trace {cut := start} body.rows body.jumps args idx body.rows.size 0 args == some (.again (.lit 0)))
  trace {} body.rows body.jumps args idx body.rows.size 3 ((idx, .index) :: args)


end Vva.HttpRejection.Framing
