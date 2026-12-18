import HttpNameControl
import HttpOperandRoles

namespace Vva.HttpRejection.FieldExits
open Vva.Input Operands

private structure Context where
  code : List (List String)
  ops : List StructuredControl.Op
  types : List Nat
  result : Nat
  cleanup : List String
  prelude : List String

private def resultLayout (prelude : List String) (ty : Nat) : Option Unit := do
  let (hdr, pos) ← (prelude.zipIdx.filter (·.1.startsWith "type "))[ty]?
  let some ["enum", mode] := Bundle.typeWords hdr | none
  guard (mode == "copy" || mode == "move")
  let ["variant","\"Ok\"","\"0\"", _] := words (← prelude[pos+1]?) | none
  guard (prelude[pos+2]? == some "variant \"Err\" \"0\" 9" && prelude[pos+3]? == some "endtype")

private def roleType (c : Context) (roles : Roles) (key : String) := (roles.lookup key).bind (typeOf c.types)

private def common (c : Context) (roles : Roles) (dropStart ret : Nat) : Option Unit := do
  let slots ← dropSlots ((c.code.drop dropStart).take (ret-dropStart))
  guard (slots == c.cleanup && !slots.contains (← roles.lookup "%outer"))
  guard (roleType c roles "%status" == some 9 && roleType c roles "%outer" == some c.result)

private def direct (c : Context) (ret : Nat) : Option Unit := do
  let start := ret - 30
  let roles ← bindRows [] ((c.code.drop start).take 2) ["int %status 400","variant %outer 1 %status"]
  let _ ← bindRows roles ((c.code.drop ret).take 1) ["return %outer"]
  common c roles (start+2) ret
  let expected : NameEdges := ⟨[(start-1,start)], [], [(ret,[])]⟩
  guard (nameEdges c.ops ⟨start,ret⟩ == some expected)

private def tagRows (c : Context) (pc : Nat) (mode : String) : Option Roles := do
  let entry := c.code.drop pc
  bindRows [] (entry.take 12) ["call %nested $target %arg",
    "tag-test-place %ok 0 %nested", "if %ok", s!"read %value {mode} %nested variant 0 0",
    "assign %value %saved", "drop-if %nested", "else", "tag-test-place %err 1 %nested",
    "if %err", "read %status copy %nested variant 1 0", "variant %outer 1 %status", "drop %nested"]

private def tagEdges (c : Context) (pc ret : Nat) : Option Unit := do
  let expected : NameEdges := ⟨[(pc-1,pc)], [(pc+6,ret+5),(ret+4,ret+5)], [
    (pc+2,[pc+3,pc+7]),(pc+6,[ret+5]),(pc+8,[pc+9,ret+2]),(ret,[]),
    (ret+1,[ret+4]),(ret+2,[])]⟩
  guard (nameEdges c.ops ⟨pc,ret+4⟩ == some expected)

private def forwarded (c : Context) (pc : Nat) (mode : String) : Option Nat := do
  let ret := pc+40
  let roles ← tagRows c pc mode
  let _ ← bindRows roles ((c.code.drop ret).take 5) [
    "return %outer","else","trap \"unreachable ? variant\"","end","end"]
  common c roles (pc+12) ret
  guard (!c.cleanup.contains (← roles.lookup "%nested"))
  resultLayout c.prelude (← roleType c roles "%nested")
  tagEdges c pc ret
  decimal (← roles.lookup "$target").toList

private def opPCs (code : List (List String)) (op : String) : List Nat :=
  (((code.drop 675).take 592).zipIdx.filter (fun (row,_) => row.head? == some op)).map (fun x => x.2+675)

structure Sites where
  directReturns : List Nat
  forwardedCalls : List (Nat × Nat)
  allCalls : List (Nat × Nat)
  deriving Repr

private def interval (c : Context) : Option Unit := do
  let edges ← nameEdges c.ops ⟨675,1266⟩
  guard (edges.entries == [(674,675)] && edges.exits == [(1266,1267)] &&
    edges.transfers.all (fun (pc,dests) => dests.all (pc < ·)))
  guard (opPCs c.code "trap" == [825,952,1053,1154,1214] &&
    opPCs c.code "return" == [722,775,823,901,950,1002,1051,1103,1152,1212])

private def check (c : Context) : Option Sites := do
  interval c
  let returns := [722,775,901,1002,1103]
  for ret in returns do direct c ret
  let sources := [(783,"copy"),(910,"move"),(1011,"move"),(1112,"move"),(1172,"copy")]
  let targets ← sources.mapM fun (pc,mode) => do return (pc, ← forwarded c pc mode)
  let calls ← (opPCs c.code "call").mapM fun pc => do
    let "call" :: _ :: target :: _ ← c.code[pc]? | none
    return (pc, ← decimal target.toList)
  guard (calls.map Prod.fst == [
    679,687,740,743,783,840,853,866,869,909,910,967,970,1010,1011,1068,1071,1111,1112,1169,1172])
  return ⟨returns,targets,calls⟩

/-- Every nonterminal transfer in the earlier-field region advances the PC.
    Returns either construct the 400 or forward the u16 of a selected callee.
    The only traps follow failure of both tests on the same two-variant result.
    Callee termination and the execution of structural drops are separate
    obligations for this region. -/
def audit (file block : List String) (trimmed : String) (nameDrops : List String) : Option Sites := do
  let ops ← callerOps block
  let hdr :: rest := block | none
  let "fn" :: _ :: "2" :: ret :: _ := words hdr | none
  let prelude := file.takeWhile (!·.startsWith "fn ")
  let result ← decimal ret.toList
  resultLayout prelude result
  let (decls, rows) := rest.span (fun row => (Bundle.localType row).isSome)
  check ⟨← rows.mapM Bundle.opWords,ops,← decls.mapM Bundle.localType,result,trimmed :: nameDrops,prelude⟩

end Vva.HttpRejection.FieldExits
