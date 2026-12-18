import HttpOperandRoles
import HttpFieldValue
import HttpMethodPaths

namespace Vva.HttpRejection.Framing

open Vva.Input Operands

private def valueRoles (code : List (List String)) (init split trim : Nat) : Option Roles := do
  let start := init + 65
  let guardCode := code.drop start
  let roles ← bindRows [("$split", toString split), ("$trim", toString trim)]
    ((code.drop (init - 55)).take 5) [
      "call %parts $split %field %colon", "read %left copy %parts field 0", "assign %left %name",
      "read %right copy %parts field 1", "assign %right %value"]
  let value ← roles.lookup "%value"
  guard (preservesLocal value ((code.drop (init - 50)).take (start - (init - 50))))
  let r ← bindRows roles (guardCode.take 11) [
    "unit %afterName", "drop %afterName", "read %arg copy %value", "call %view $trim %arg",
    "assign %view %trimmed", "read %check copy %trimmed", "call %valid $validator %check",
    "unary %invalid \"!\" %valid", "if %invalid", "int %status 400", "variant %err 1 %status"]
  let r ← bindRows r ((guardCode.drop 39).take 7) [
    "return %err", "unit %dead", "else", "unit %accepted", "assign %accepted %join", "end", "drop %join"]
  return r

private def valueCleanup (file : List String) (guardCode : List (List String)) (r : Roles)
    (types nameDrops : List Nat) (resultType : Nat) : Option Unit := do
  let trimmed ← r.lookup "%trimmed"
  let drops ← dropSlots ((guardCode.drop 11).take 28)
  guard (drops == trimmed :: nameDrops.map toString && !drops.contains (← r.lookup "%err"))
  let ty (role : String) := (r.lookup role).bind (typeOf types)
  let view ← ty "%value"
  byteView (file.takeWhile (!·.startsWith "fn ")) view
  guard (ty "%trimmed" == some view && ty "%valid" == some 1 && ty "%err" == some resultType)

private def valueEdges (code : List (List String)) (init start : Nat) : Option Unit := do
  let expected : NameEdges := ⟨[(init + 11, start)], [(start + 45, start + 46)],
    [(start + 8, [start + 9, start + 42]), (start + 39, []), (start + 41, [start + 45])]⟩
  guard (nameEdges (← code.mapM controlOp) ⟨start, start + 45⟩ == some expected)

/-- Link the field value at the colon split to the selected trim and validator.
    The extra drop on the 400 path is the shared view returned by trim.
    nameOperands checks the types and structural drops of the remaining slots. -/
def fieldValueBinding (file block : List String) (init split trim resultType : Nat) (nameDrops : List Nat) : Option Nat := do
  let (decls, body) := block.drop 1 |>.span (fun row => (Bundle.localType row).isSome)
  let types ← decls.mapM Bundle.localType
  let code ← body.mapM Bundle.opWords
  let start := init + 65
  let guardCode := code.drop start
  let r ← valueRoles code init split trim
  valueCleanup file guardCode r types nameDrops resultType
  valueEdges code init start
  decimal (← r.lookup "$validator").toList

/-- A bool slot initialized by an integer literal has its canonical value on
    the following if. Comparisons remain in the path for the kernel evaluator. -/
private def selectBoolLiterals : Path → Path
  | .test condition yes no =>
    match condition with
    | .lit 0 => selectBoolLiterals no
    | .lit 1 => selectBoolLiterals yes
    | _ => .test condition (selectBoolLiterals yes) (selectBoolLiterals no)
  | .requireValue v rest => .requireValue v (selectBoolLiterals rest)
  | .again i => .again i
  | .returned v => .returned v

def fieldValueAudit (file block : List String) (init split trim resultType : Nat) (nameDrops : List Nat) : Option Nat := do
  let target ← fieldValueBinding file block init split trim resultType nameDrops
  let path ← byteValidatorLoop file target
  guard (selectBoolLiterals path == fieldValuePath)
  return target

end Vva.HttpRejection.Framing
