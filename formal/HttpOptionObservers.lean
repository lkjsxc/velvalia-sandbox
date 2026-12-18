import HttpNameControl
import HttpOperandRoles

namespace Vva.HttpRejection.OptionObservers
open Vva.Input Operands

private def body : List String := [
  "tag-test-place 1 0 0 deref", "if 1", "int 2 0", "assign 2 3", "else",
  "tag-test-place 4 1 0 deref", "if 4", "int 5 1", "assign 5 3", "else",
  "trap \"unreachable match\"", "end", "end", "drop 0", "return 3"]

private structure Types where
  prelude : List String
  headers : List (String × Nat)

private def Types.decl (types : Types) (ty : Nat) : Option (List String) := do
  let (hdr, _) ← types.headers[ty]?
  let "type " :: _ :: tail := splitChar '"' hdr | none
  return (words (String.intercalate "\"" tail)).drop 1

private def Types.plain (types : Types) (tys : List Nat) : Option Unit := do
  for line in types.prelude do
    if line.startsWith "destructor " then
      let ["destructor",ty,_] := words line | none
      guard (!tys.contains (← decimal ty.toList))

private def layout (t : Types) (ref owner : Nat) (ownedText : Bool) : Option Unit := do
  guard (t.decl ref == some ["ref","shared",toString owner] && t.decl 1 == some ["bool"])
  let (_,i) ← t.headers[owner]?
  let ["variant","\"Some\"","\"0\"",payload] := words (← t.prelude[i+2]?) | none
  guard (t.prelude[i+1]? == some "variant \"None\"" && t.prelude[i+3]? == some "endtype")
  let ty ← decimal payload.toList
  if ownedText then
    guard (t.decl owner == some ["enum","move"])
    let some ["struct","move","\"bytes\"",v] := t.decl ty | none
    let vec ← decimal v.toList
    guard (t.decl vec == some ["vec","5"] && t.decl 5 == some ["int","8","unsigned"])
    t.plain [1,ref,owner,ty,vec,5]
  else
    guard (t.decl owner == some ["enum","copy"] && t.decl ty == some ["int","64","unsigned"])
    t.plain [1,ref,owner,ty]

private def observer (file : List String) (t : Types) (target ref owner : Nat) (ownedText : Bool) :
    Option Unit := do
  let hdr :: rest ← callerBlockAt file target | none
  let "fn" :: _ :: "1" :: "1" :: _ := words hdr | none
  let (locals, code) := rest.span (fun line => (Bundle.localType line).isSome)
  guard (locals.mapM Bundle.localType == some [ref,1,1,1,1,1])
  let _ ← bindRows [] (← code.mapM Bundle.opWords) body
  layout t ref owner ownedText

private structure Site where
  pc : Nat
  target : Nat
  ref : Nat
  owner : Nat
  deriving Repr

private def callSite (code : List (List String)) (ops : List StructuredControl.Op)
    (locals : List Nat) (pc : Nat) (slot : String) : Option Site := do
  let roles ← bindRows [] ((code.drop (pc-1)).take 3) [
    "borrow %arg shared %owner","call %observed $target %arg","if %observed"]
  guard (roles.lookup "%owner" == some slot && (roles.lookup "%observed").bind (typeOf locals) == some 1)
  let expected : NameEdges := ⟨[(pc-2,pc-1)],[(pc+1,pc+2),(pc+1,pc+35)],[(pc+1,[pc+2,pc+35])]⟩
  guard (nameEdges ops ⟨pc-1,pc+1⟩ == some expected)
  return ⟨pc, ← decimal (← roles.lookup "$target").toList,
    ← typeOf locals (← roles.lookup "%arg"), ← typeOf locals slot⟩

/-- Bind the four duplicate-field tests to their saved options, genuine callees,
    boolean branch conditions and exact successor PCs. Each callee observes
    both tags on the shared referent and returns the corresponding constant. -/
def audit (file block : List String) : Option (List (Nat × Nat)) := do
  let (locals, code) := block.drop 1 |>.span (fun line => (Bundle.localType line).isSome)
  let ops ← callerOps block
  let insns ← code.mapM Bundle.opWords
  let localTypes ← locals.mapM Bundle.localType
  let sites ← [(743,"199"),(869,"205"),(970,"207"),(1071,"209")].mapM fun (pc,slot) =>
    callSite insns ops localTypes pc slot
  let a :: b :: rest := sites | none
  guard (a.target != b.target && rest.all (fun c => c.target == b.target && c.ref == b.ref && c.owner == b.owner))
  let prelude := file.takeWhile (!·.startsWith "fn ")
  let t : Types := ⟨prelude,prelude.zipIdx.filter (·.1.startsWith "type ")⟩
  observer file t a.target a.ref a.owner false
  observer file t b.target b.ref b.owner true
  return sites.map fun s => (s.pc,s.target)

end Vva.HttpRejection.OptionObservers
