import HttpDecimal
import HttpDecimalTrace
import HttpOperandRoles

namespace Vva.HttpRejection.Decimal
open Vva.Input Framing Operands

private def tyOf (types : List Nat) (slot : String) : Option Nat := do
  types[← decimal slot.toList]?

private structure Body where
  header : List String
  types : List Nat
  rows : List (List String)

private def readBody (file : List String) (target : Nat) : Option Body := do
  let hdr :: rest ← callerBlockAt file target | none
  let (decls, code) := rest.span (fun row => (Bundle.localType row).isSome)
  return ⟨words hdr, ← decls.mapM Bundle.localType, ← code.mapM Bundle.opWords⟩

private def fragment (b : Body) (pc : Nat) (patterns : List String) (roles : Roles := []) :=
  bindRows roles ((b.rows.drop pc).take patterns.length) patterns

private def callSite (parser : Body) : Option (Nat × Nat) := do
  let r ← fragment parser 632 ["call %trimmed $trim %value", "assign %trimmed %saved"]
  let r ← fragment parser 782 ["read %arg copy %saved","call %result $number %arg"] r
  guard (preservesLocal (← r.lookup "%saved") ((parser.rows.drop 634).take (782-634)))
  let e ← nameEdges (← parser.rows.mapM controlOp) ⟨782,783⟩
  guard (e.entries == [(781,782)] && e.exits == [(783,784)] && e.transfers.isEmpty)
  return (← decimal (← r.lookup "$number").toList, ← tyOf parser.types (← r.lookup "%arg"))

private def checkTypes (file : List String) (types : List Nat) (view result : Nat) : Option Unit := do
  let prelude := file.takeWhile (!·.startsWith "fn ")
  byteView prelude view
  let decls := prelude.zipIdx.filter (·.1.startsWith "type ")
  for (ty, tokens) in [(0,["unit"]),(1,["bool"]),(4,["int","64","unsigned"]),
      (5,["int","8","unsigned"]),(9,["int","16","unsigned"])] do
    let (decl, _) ← decls[ty]?
    guard (Bundle.typeWords decl == some tokens)
  let (decl, offset) ← decls[result]?
  guard (Bundle.typeWords decl == some ["enum","copy"])
  let tags := (prelude.drop (offset+1)).takeWhile (·.startsWith "variant ")
  guard (tags.map words == [["variant","\"Ok\"","\"0\"","4"],["variant","\"Err\"","\"0\"","9"]])
  let allowed := [0,1,4,5,9,view,result]
  guard (types.all allowed.contains)
  for row in prelude do
    if row.startsWith "destructor " then
      let ["destructor", ty, _] := words row | none
      guard (!allowed.contains (← decimal ty.toList))

private def typedArithmetic (types : List Nat) (rows : List (List String)) : Option Unit := do
  for row in rows do
    if let ["binary", dest, op, a, b] := row then
      guard (tyOf types a == some 4 && tyOf types b == some 4)
      if ["\"+\"","\"-\"","\"*\""].contains op then guard (tyOf types dest == some 4)

private def loopSlots (b : Body) : Option (String × String) := do
  let r ← fragment b 13 ["int %zeroValue 0","assign %zeroValue %acc","int %zeroIndex 0",
    "assign %zeroIndex %index","loop"]
  let index ← r.lookup "%index"
  let acc ← r.lookup "%acc"
  guard (tyOf b.types acc == some 4 && tyOf b.types index == some 4)
  return (index, acc)

private def innerCall (file : List String) (b : Body) : Option Nat := do
  let r ← fragment b 0 ["borrow %arg shared 0 deref","call %flag $empty %arg"]
  let empty ← decimal (← r.lookup "$empty").toList
  guard (emptyPath file empty == some (.returned (.binary "\"==\"" size (.lit 0))))
  let cast ← fragment b 30 ["intrinsic %wide \"cast\" %byte"]
  guard (tyOf b.types (← cast.lookup "%wide") == some 4 &&
    tyOf b.types (← cast.lookup "%byte") == some 5)
  return empty

/-- The boundary owns exactly the original shared view and its two counters. -/
private def boundary (index acc : String) (s : Framing.Slots) : Option Path := do
  guard (s.length == 3 && s.lookup "0" == some .bytes)
  return .returned (.pair (← s.lookup index) (← s.lookup acc))

private def paths (b : Body) (empty : Nat) : Option Unit := do
  let (index, acc) ← loopSlots b
  let edges ← StructuredControl.edges (← b.rows.mapM controlOp)
  guard (b.rows[154]? == some ["continue"] && edges.lookup 154 == some 18)
  let args : Framing.Slots := [("0", .bytes)]
  let finish := boundary index acc
  guard (walk b.rows.toArray edges empty 18 finish 5 0 args == some entryPath)
  let loopArgs := (index,Value.index) :: (acc,Value.parameter) :: args
  guard (walk b.rows.toArray edges empty 154 finish 5 18 loopArgs == some visitPath)

/-- Select the two numeric callees and match every reachable evaluation path,
    including the final strict drops and the state entering the next visit. -/
def audit (file : List String) (caller : Nat) : Option (Nat × Nat) := do
  let (number, view) ← callSite (← readBody file caller)
  let b ← readBody file number
  let "fn" :: _ :: "1" :: result :: meta := b.header | none
  guard (meta.isEmpty || (meta.head? == some "file" && meta.length == 2))
  guard (b.types.head? == some view)
  checkTypes file b.types view (← decimal result.toList)
  typedArithmetic b.types b.rows
  let empty ← innerCall file b
  paths b empty
  return (number, empty)

end Vva.HttpRejection.Decimal
