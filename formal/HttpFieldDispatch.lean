import HttpFieldCompare
import HttpConnectionPaths
import HttpNameOperands
import HttpOperandRoles

namespace Vva.HttpRejection.FieldCompare
open Vva.Input Operands FieldCallees

structure Arm where
  call : Nat
  name : String
  otherwise : Nat

def dispatch : List Arm := [
  ⟨679,"host",736⟩, ⟨740,"content-length",836⟩, ⟨840,"transfer-encoding",849⟩,
  ⟨853,"expect",862⟩, ⟨866,"authorization",963⟩, ⟨967,"x-desk",1064⟩,
  ⟨1068,"last-event-id",1165⟩, ⟨1169,"connection",1249⟩]

private def literalText (bytes : Bytes) : String :=
  let digits := "0123456789abcdef".toList
  let hex := bytes.flatMap (fun b => [digits[b.toNat / 16]!, digits[b.toNat % 16]!])
  "\"" ++ String.mk hex ++ "\""

/-- Throughout the live interval a mention of the selected descriptor must
    observe its value or release the local on an exit. Ordinary IR admission
    supplies initialization at the next use. -/
private def observes (slot : String) (row : List String) : Bool :=
  if !row.contains slot then true else
    match row with
    | ["read", d, "copy", a] | ["borrow", d, "shared", a, "deref"] => d != slot && a == slot
    | ["read", d, "copy", a, "deref", "index", i] => d != slot && a == slot && i != slot
    | ["drop", a] => a == slot
    | _ => false

private structure Context where
  code : List (List String)
  ops : List StructuredControl.Op
  locals : List Nat
  prelude : List String
  types : List String
  name : String
  view : Nat
  same : Nat

private def staticBytes (c : Context) (ref length : Nat) : Option Unit := do
  let ["ref","shared",array] ← (c.types[ref]?).bind Bundle.typeWords | none
  let target ← decimal array.toList
  guard ((c.types[target]?).bind Bundle.typeWords == some ["array","5",toString length])
  for row in c.prelude do
    if row.startsWith "destructor " then
      let ["destructor",ty,_] := words row | none
      guard (![ref,target,c.view,1,5].contains (← decimal ty.toList))

private def window (c : Context) (arm : Arm) : Option Unit := do
  let first := arm.call-4
  let bytes := arm.name.toUTF8.data.toList
  let roles ← bindRows [("%name",c.name),("$same",toString c.same)] ((c.code.drop first).take 6)
    ["read %actual copy %name", "text %literal " ++ literalText bytes,
     "slice-borrow %expected shared %literal deref", "drop %literal",
     "call %matched $same %actual %expected", "if %matched"]
  let ty := fun key => (roles.lookup key).bind (typeOf c.locals)
  guard (ty "%actual" == some c.view && ty "%expected" == some c.view && ty "%matched" == some 1)
  staticBytes c (← ty "%literal") bytes.length
  let e ← nameEdges c.ops ⟨first,arm.call+1⟩
  let branch := arm.call+1
  guard (!e.entries.isEmpty && e.entries.all (fun (_,dest) => dest == first))
  guard (e.transfers == [(branch,[branch+1,arm.otherwise])] &&
    e.exits == [(branch,branch+1),(branch,arm.otherwise)])

structure Selection where
  nameSlot : Nat
  same : Nat
  lower : Nat
  classifier : Classifier
  agrees : matchesLower classifier = true

private def callerContext (file block : List String) (names : NameSites) : Option Context := do
  let (decls,body) := block.drop 1 |>.span (fun row => (Bundle.localType row).isSome)
  let code ← body.mapM Bundle.opWords
  let locals ← decls.mapM Bundle.localType
  let name := toString names.viewSlot
  guard (((code.drop 512).take (1171-512)).all (observes name))
  let ["call",_,target,_,_] ← code[679]? | none
  let prelude := file.takeWhile (!·.startsWith "fn ")
  return ⟨code, ← code.mapM controlOp, locals, prelude, prelude.filter (·.startsWith "type "), name,
    ← typeOf locals name, ← decimal target.toList⟩

private def selectedLower (file : List String) (names : NameSites) (ctx : Context) : Option Nat := do
  let ["call",_,opts,_] ← ctx.code[1172]? | none
  let (comma,trim,_) ← methodCallees file names.allow
  let calls ← Connection.audit file (← decimal opts.toList) comma trim names.classifier ctx.same
  return calls.lower

private def certifyLower (file : List String) (name same lower : Nat) : Option Selection := do
  let block ← callerBlockAt file lower
  let leaf ← decodeByteFunction lower 5 block
  if h : matchesLower leaf = true then return ⟨name,same,lower,leaf,h⟩ else none

/-- Select the comparator at all eight branches and the lower body it invokes.
    The connection reader checks every instruction, local type and structured
    control marker of the same selected two-view comparator. -/
def fileDispatch (file : List String) (caller : Nat) : Option Selection := do
  let block ← callerBlockAt file caller
  let names ← nameOperands file block 564
  let ctx ← callerContext file block names
  for arm in dispatch do window ctx arm
  certifyLower file names.viewSlot ctx.same (← selectedLower file names ctx)

theorem Selection.comparison (s : Selection) (name : Bytes) (arm : Arm) (width : name.length < 2^64) :
    (∀ b, s.classifier.evalWord b = some (asciiLower b).toNat) ∧
    Framing.OptionFlag asciiLower name arm.name.toUTF8.data.toList false
      (name.map asciiLower == arm.name.toUTF8.data.toList) :=
  ⟨lowerOnByte _ s.agrees, field_compare _ _ width⟩

end Vva.HttpRejection.FieldCompare
