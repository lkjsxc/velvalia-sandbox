import HttpFieldInstructions
import HttpFieldDispatch
import HttpFieldExits
import HttpPrefixOwners
import HttpOptionObservers
import HttpOwnedTextCaller
import HttpDecimalPaths
import HttpAuthorityPaths
import HttpFieldValuePaths

namespace Vva.HttpRejection.EarlierField
open Vva.Input

structure Selection where
  authority : Authority.VerifiedBody
  names : FieldCompare.Selection
  token : Classifier
  tokenChecked : token.matchesToken = true

structure Verified where
  body : Body
  leaves : Selection
  checked : trace (step body) 593 body.entry = some expected

private def verifyToken (file : List String) (n : Nat) : Option {c : Classifier // c.matchesToken = true} := do
  let block ← callerBlockAt file n
  let c ← decodeClassifier n block
  if h : c.matchesToken = true then return ⟨c,h⟩ else none

private def selectLeaves (file : List String) (parser : Nat) (names : NameSites) : Option Selection := do
  let comparison ← FieldCompare.fileDispatch file parser
  let authority ← Authority.audit file parser
  guard (comparison.nameSlot == names.viewSlot && comparison.lower == authority.sites.lower)
  let checked ← verifyToken file names.classifier
  return ⟨authority, comparison, checked.val, checked.property⟩

private def numbers (file : List String) (parser : Nat) (s : FieldCallees.Sites) : Option Unit := do
  let (number,empty) ← Decimal.audit file parser
  guard (number == s.number && empty == s.empty)

private def options (file : List String) (rows : List (List String)) (names : NameSites)
    (comma trim : Nat) (comparison : FieldCompare.Selection) : Option Nat := do
  let ["call",_,target,_] ← rows[1172]? | none
  let conn ← Connection.audit file (← decimal target.toList) comma trim names.classifier comparison.same
  guard (conn.lower == comparison.lower)
  return conn.options

private def callList (cmp authority number conn : Nat) (observers : List (Nat × Nat))
    (text : OwnedText.Callees) : List (Nat × Nat) :=
  FieldCompare.dispatch.map (fun a => (a.call,cmp)) ++ observers ++
    [(687,authority),(783,number),(1172,conn)] ++
    ([909,1010,1111] : List Nat).flatMap (fun pc => [(pc,text.copy),(pc+1,text.text)])

private def selected (file block : List String) (parser : Nat) (names : NameSites) (trim comma : Nat)
    (rows : List (List String)) : Option (List (Nat × Nat) × Selection × Nat) := do
  let leaves ← selectLeaves file parser names
  numbers file parser leaves.authority.sites
  let observers ← OptionObservers.audit file block
  let text ← OwnedText.auditCaller file block trim names.errorDrops
  guard (text.destinations == [205,207,209])
  let conn ← options file rows names comma trim leaves.names
  let sites := leaves.authority.sites
  let calls := callList leaves.names.same sites.authority sites.number conn observers text.callees
  return (calls,leaves,text.trimmed)

private def readRows (block : List String) : Option (List (List String)) := do
  let (_,code) := block.drop 1 |>.span fun row => (Bundle.localType row).isSome
  code.mapM Bundle.opWords

private def fieldStart (file block : List String) (names : NameSites) : Option (Nat × Nat) := do
  let (comma,trim,eq) ← methodCallees file names.allow
  guard (Framing.commaFieldPath file comma == some Framing.commaPath)
  let _ ← Framing.auditComparisons file trim eq
  let _ ← Framing.fieldValueAudit file block 564 names.split trim names.resultType names.errorDrops
  return (comma,trim)

private def bodyFor (block : List String) (rows : List (List String)) (names : NameSites)
    (trimmed : Nat) (calls : List (Nat × Nat)) : Option Body := do
  let ops ← callerOps block
  let jumps ← StructuredControl.edges ops
  let initial := trimmed :: names.errorDrops
  guard (initial.length == 28 && decide initial.Nodup)
  let targets := ops.zipIdx.map fun (op,pc) => ControlMap.interpreterTargets op pc (jumps.lookup pc)
  return ⟨rows.toArray,targets.toArray,initial,calls,names.viewSlot,trimmed⟩

private def checkCalls (file block : List String) (names : NameSites) (trimmed : Nat)
    (calls : List (Nat × Nat)) : Option Unit := do
  let exits ← FieldExits.audit file block (toString trimmed) (names.errorDrops.map toString)
  guard (calls.length == exits.allCalls.length && exits.allCalls.all fun (pc,n) => calls.lookup pc == some n)

private def certify (b : Body) (leaves : Selection) : Except String Verified :=
  if h : trace (step b) 593 b.entry = some expected then .ok ⟨b,leaves,h⟩
  else .error "earlier field instruction trace"

private def required (x : Option α) (reason : String) : Except String α :=
  match x with | some a => .ok a | none => .error reason

def audit (file : List String) (parser : Nat) : Except String Verified := do
  let block ← required (callerBlockAt file parser) "parser body"
  let names ← required (nameOperands file block 564) "name operands"
  let rows ← required (readRows block) "parser rows"
  let (comma,trim) ← required (fieldStart file block names) "field value origin"
  let (calls,leaves,trimmed) ← required (selected file block parser names trim comma rows) "earlier field callee"
  let _ ← required (checkCalls file block names trimmed calls) "earlier field exits"
  let _ ← PrefixOwners.audit file block false
  let b ← required (bodyFor block rows names trimmed calls) "entry owners or transfers"
  certify b leaves

theorem Verified.exec (v : Verified) (answers : Question → Bool) :
    Execution (step v.body) answers v.body.entry (expected.eval answers) :=
  trace_exec v.checked answers

#print axioms Verified.exec
end Vva.HttpRejection.EarlierField
