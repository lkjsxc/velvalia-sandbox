import HttpClassifier
import HttpFramingPaths
import HttpFramingRun
import HttpOperandRoles

namespace Vva.HttpRejection.FieldCallees
open Vva.Input Operands

def asciiLower (byte : UInt8) : UInt8 :=
  if 65 ≤ byte && byte ≤ 90 then byte + 32 else byte

def matchesLower (fn : Classifier) : Bool :=
  (List.range 256).all fun n =>
    let byte := UInt8.ofNat n
    fn.evalWord byte == some (asciiLower byte).toNat

theorem lowerOnByte (fn : Classifier) (agrees : matchesLower fn = true) (byte : UInt8) :
    fn.evalWord byte = some (asciiLower byte).toNat := by
  have tested := List.all_eq_true.mp agrees byte.toNat (List.mem_range.mpr byte.toFin.isLt)
  change (fn.evalWord (UInt8.ofNat byte.toNat) == some (asciiLower (UInt8.ofNat byte.toNat)).toNat) = true at tested
  rw [UInt8.ofNat_toNat] at tested
  exact beq_iff_eq.mp tested

def emptyTest : Framing.Path := .returned (.binary "\"==\"" (.len .bytes) (.lit 0))

theorem empty_returns (wire : Bytes) :
    emptyTest.eval wire 0 0 = some (.returned (.flag wire.isEmpty)) := by
  cases wire <;> simp [emptyTest, Framing.Path.eval, Framing.Path.evalOn, Framing.Value.evalOn, Framing.arithmetic]

private structure Body where
  types : List Nat
  code : List (List String)

private def readBody (file : List String) (ordinal : Nat) : Option Body := do
  let _ :: rest ← callerBlockAt file ordinal | none
  let (decls, body) := rest.span (fun row => (Bundle.localType row).isSome)
  return ⟨← decls.mapM Bundle.localType, ← body.mapM Bundle.opWords⟩

private def callAt (b : Body) (pc : Nat) : Option Nat := do
  let "call" :: _ :: target :: _ ← b.code[pc]? | none
  decimal target.toList

private def allCalls (b : Body) : List Nat :=
  (b.code.zipIdx.filter (fun (op,_) => op.head? == some "call")).map Prod.snd

private def slice (b : Body) (start : Nat) (pattern : List String) (roles : Roles := []) :=
  bindRows roles ((b.code.drop start).take pattern.length) pattern

private def straight (b : Body) (start last : Nat) : Option Unit := do
  let edges ← nameEdges (← b.code.mapM controlOp) ⟨start,last⟩
  guard (!edges.entries.isEmpty && edges.entries.all (fun (_, dest) => dest == start) &&
    edges.exits == [(last,last+1)] && edges.transfers.isEmpty)

private def callFromView (b : Body) (pc : Nat) (view : String) : Option Nat := do
  let r ← slice b (pc-1) ["read %arg copy %view","call %result $callee %arg"] [("%view",view)]
  straight b (pc-1) pc
  decimal (← r.lookup "$callee").toList

structure Sites where
  number : Nat
  empty : Nat
  authority : Nat
  lower : Nat
  deriving Repr

private def numberCall (file : List String) (b : Body) (expected view : Nat) : Option Nat := do
  let r ← slice b 0 ["borrow %arg shared 0 deref","call %empty $isEmpty %arg","if %empty"]
  let empty ← decimal (← r.lookup "$isEmpty").toList
  guard (allCalls b == [1] && empty == expected)
  guard (Framing.emptyPath file empty == some emptyTest)
  guard (b.types.head? == some view && (r.lookup "%arg").bind (typeOf b.types) == some view)
  let edges ← StructuredControl.edges (← b.code.mapM controlOp)
  guard (edges.all (fun (_, dest) => 2 < dest))
  return empty

private def authorityCall (b : Body) (expected view : Nat) : Option Nat := do
  let r ← slice b 39 ["read %at copy %cursor","read %byte copy 0 deref index %at",
    "call %lowered $lower %byte","assign %lowered %saved"]
  straight b 39 42
  let lower ← decimal (← r.lookup "$lower").toList
  guard (allCalls b == [41] && lower == expected && b.types.head? == some view)
  for slot in ["%byte","%lowered","%saved"] do
    guard ((r.lookup slot).bind (typeOf b.types) == some 5)
  return lower

private def cleanLayout (file : List String) (view : Nat) : Option Unit := do
  let prelude := file.takeWhile (!·.startsWith "fn ")
  byteView prelude view
  let primitives := prelude.filter (·.startsWith "type ")
  for (ty, decl) in [(0,["unit"]),(1,["bool"]), (4,["int","64","unsigned"]), (5,["int","8","unsigned"])] do
    guard ((primitives[ty]?.bind Bundle.typeWords) == some decl)
  for line in prelude do
    if line.startsWith "destructor " then
      let ["destructor", t, _] := words line | none
      guard (![0,1,4,5,view].contains (← decimal t.toList))

private def trimmedView (parser : Body) : Option String := do
  let ["assign", trimmedResult, view] ← parser.code[633]? | none
  let ["call", dst, _, _] ← parser.code[632]? | none
  guard (dst == trimmedResult && preservesLocal view ((parser.code.drop 634).take (783-634)))
  return view

/-- Connect the two inner calls to the selected outer callees and to their
    operands. IR admission supplies the live referent at each read. -/
def audit (file : List String) (caller : Nat) : Option Sites := do
  let parser ← readBody file caller
  let view ← trimmedView parser
  let viewType ← typeOf parser.types view
  cleanLayout file viewType
  let number ← callFromView parser 783 view
  let authority ← callFromView parser 687 view
  let same ← readBody file (← callAt parser 679)
  let empty ← numberCall file (← readBody file number) (← callAt parser 525) viewType
  let lower ← authorityCall (← readBody file authority) (← callAt same 35) viewType
  return ⟨number,empty,authority,lower⟩

end Vva.HttpRejection.FieldCallees
