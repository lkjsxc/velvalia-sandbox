import HttpCounterSites
import HttpOperandRoles

namespace Vva.HttpRejection.OwnedText
open Vva.Input Operands

private def copyVector : List String := [
  "intrinsic 1 \"vec_new\"", "assign 1 2", "int 3 0", "assign 3 4", "loop", "read 5 copy 4",
  "borrow 6 shared 0 deref", "intrinsic 7 \"vec_len\" 6", "read 8 copy 7", "binary 9 \"<\" 5 8",
  "drop 7", "unary 10 \"!\" 9", "if 10", "break", "end", "read 11 copy 4",
  "read 12 copy 0 deref index 11", "borrow 13 mut 2", "intrinsic 14 \"vec_push\" 13 12",
  "drop 14", "drop 11", "int 15 1", "read 16 copy 4", "binary 17 \"+\" 16 15", "assign 17 4",
  "unit 18", "drop 18", "unit 19", "drop 19", "continue", "end", "unit 20", "drop 20",
  "read 21 move 2", "drop 4", "drop 0", "return 21"]

private def requestText : List String := [
  "read 1 move 0", "call 2 $convert 1", "tag-test-place 3 0 2", "if 3", "read 4 move 2 variant 0 0",
  "assign 4 5", "read 6 move 5", "variant 7 0 6", "assign 7 8", "drop 2", "else",
  "tag-test-place 9 1 2", "if 9", "int 10 400", "variant 11 1 10", "assign 11 8", "drop 2",
  "else", "trap \"unreachable match\"", "end", "end", "return 8"]

private def fromBytes : List String := [
  "borrow 1 shared 0", "slice-borrow 2 shared 1 deref", "drop 1", "call 3 $valid 2", "if 3",
  "read 4 move 0", "struct 5 4", "variant 6 0 5", "assign 6 7", "else", "read 8 move 0",
  "struct 9 8", "variant 10 1 9", "assign 10 7", "end", "return 7"]

private def validBytes : List String := [
  "read 1 copy 0", "intrinsic 2 \"str_from_utf8\" 1", "borrow 3 shared 2", "call 4 $isOk 3",
  "drop 2", "drop 0", "return 4"]

private def testOk : List String := [
  "tag-test-place 1 0 0 deref", "if 1", "int 2 1", "assign 2 3", "else",
  "tag-test-place 4 1 0 deref", "if 4", "int 5 0", "assign 5 3", "else",
  "trap \"unreachable match\"", "end", "end", "drop 0", "return 3"]

private structure Body where
  result : Nat
  types : List Nat
  roles : Roles

private def readBody (file : List String) (target : Nat) (pattern : List String) : Option Body := do
  let hdr :: rest ← callerBlockAt file target | none
  let "fn" :: _ :: "1" :: ret :: _ := words hdr | none
  let (decls, body) := rest.span (fun row => (Bundle.localType row).isSome)
  return ⟨← decimal ret.toList, ← decls.mapM Bundle.localType,
    ← bindRows [] (← body.mapM Bundle.opWords) pattern⟩

private def Body.callee (b : Body) (role : String) : Option Nat := do
  decimal (← b.roles.lookup role).toList

private structure TypeTable where
  headers : List (String × Nat)
  prelude : List String

private def TypeTable.decl (t : TypeTable) (ty : Nat) : Option (List String) := do
  let (hdr, _) ← t.headers[ty]?
  let "type " :: _ :: tail := splitChar '"' hdr | none
  return (words (String.intercalate "\"" tail)).drop 1

private def TypeTable.expectResult (t : TypeTable) (ty : Nat) (mode : String)
    (ok err : Nat) : Option Unit := do
  guard (t.decl ty == some ["enum", mode])
  let (_, i) ← t.headers[ty]?
  guard ((t.prelude.drop (i+1)).take 3 == [
    s!"variant \"Ok\" \"0\" {ok}", s!"variant \"Err\" \"0\" {err}", "endtype"])

private def TypeTable.noDestructors (t : TypeTable) (tys : List Nat) : Option Unit := do
  for row in t.prelude do
    if row.startsWith "destructor " then
      let ["destructor", ty, _] := words row | none
      guard (!tys.contains (← decimal ty.toList))

private def localsMatch (copy text convert valid isOk : Body) : Option Unit := do
  let view ← copy.types[0]?
  let vec := copy.result
  let vecMut ← copy.types[13]?
  let vecRef ← convert.types[1]?
  let string ← convert.types[5]?
  let bad ← convert.types[9]?
  let validated := convert.result
  let result := text.result
  let check ← valid.types[2]?
  let checkRef ← isOk.types[0]?
  guard (copy.types == [view,vec,vec,4,4,4,view,4,4,1,1,4,5,vecMut,0,4,4,4,0,0,0,vec])
  guard (text.types == [vec,vec,validated,1,string,string,string,result,result,1,9,result])
  guard (convert.types == [vec,vecRef,view,1,vec,string,validated,validated,vec,bad,validated])
  guard (valid.result == 1 && valid.types == [view,view,check,checkRef,1])
  guard (isOk.result == 1 && isOk.types == [checkRef,1,1,1,1,1])

private def ownedTypes (t : TypeTable) (copy text convert : Body) : Option Unit := do
  let view ← copy.types[0]?
  let vec := copy.result
  let vecMut ← copy.types[13]?
  let vecRef ← convert.types[1]?
  let string ← convert.types[5]?
  let bad ← convert.types[9]?
  let validated := convert.result
  let result := text.result
  let some ["ref", "shared", slice] := t.decl view | none
  let sliceTy ← decimal slice.toList
  guard (t.decl sliceTy == some ["slice", "shared", "5"])
  guard (t.decl vec == some ["vec","5"] && t.decl vecMut == some ["ref","mut",toString vec] &&
    t.decl vecRef == some ["ref","shared",toString vec])
  for ty in [string,bad] do
    guard (t.decl ty == some ["struct", "move", "\"bytes\"", toString vec])
  t.expectResult validated "move" string bad
  t.expectResult result "move" string 9

private def validationTypes (t : TypeTable) (valid : Body) : Option (List Nat) := do
  let check ← valid.types[2]?
  let checkRef ← valid.types[3]?
  guard (t.decl checkRef == some ["ref","shared",toString check])
  let (_, pos) ← t.headers[check]?
  let ["variant", "\"Ok\"", "\"0\"", strRef] := words (← t.prelude[pos+1]?) | none
  let ["variant", "\"Err\"", "\"0\"", error] := words (← t.prelude[pos+2]?) | none
  let refTy ← decimal strRef.toList
  let errorTy ← decimal error.toList
  t.expectResult check "copy" refTy errorTy
  let some ["ref", "shared", str] := t.decl refTy | none
  let strTy ← decimal str.toList
  guard (t.decl strTy == some ["str"] && t.decl errorTy == some ["struct","copy"])
  return [strTy,refTy,errorTy]

private def layout (t : TypeTable) (copy text convert valid isOk : Body) : Option Unit := do
  localsMatch copy text convert valid isOk
  ownedTypes t copy text convert
  let extras ← validationTypes t valid
  guard (t.decl 0 == some ["unit"] && t.decl 1 == some ["bool"] &&
    t.decl 4 == some ["int","64","unsigned"] && t.decl 5 == some ["int","8","unsigned"] &&
    t.decl 9 == some ["int","16","unsigned"])
  t.noDestructors (extras ++ copy.types ++ text.types ++ convert.types ++ valid.types ++ isOk.types)

structure Callees where
  copy : Nat
  text : Nat
  fromUtf8 : Nat
  valid : Nat
  isOk : Nat
  deriving Repr

/-- Follow the actual three nested call operands. Every row of each selected
    body is bound, including both tag tests, the join assignments and drops.
    The leaf calls use the sealed byte-vector and UTF-8 operations. -/
def auditHelpers (file : List String) (copy text : Nat) : Option Callees := do
  let c ← readBody file copy copyVector
  let t ← readBody file text requestText
  let convert ← t.callee "$convert"
  let f ← readBody file convert fromBytes
  let valid ← f.callee "$valid"
  let v ← readBody file valid validBytes
  let isOk ← v.callee "$isOk"
  let i ← readBody file isOk testOk
  let prelude := file.takeWhile (!·.startsWith "fn ")
  layout ⟨prelude.zipIdx.filter (·.1.startsWith "type "), prelude⟩ c t f v i
  let [site] ← Framing.counterSites file copy | none
  guard (site.head == 5 && site.increment == 21 && site.latch == 29 && site.slot == "4")
  return ⟨copy, text, convert, valid, isOk⟩

end Vva.HttpRejection.OwnedText
