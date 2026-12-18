import HttpOwnedTextPaths

namespace Vva.HttpRejection.OwnedText
open Vva.Input Operands

private def sourceUses (rows : List (List String)) (slot : String) (definition : Nat) : Bool :=
  rows.zipIdx.all fun (row, pc) =>
    let operand := row[1]?.getD ""
    !row.contains slot || (operand != slot && (
      (pc == definition && row == ["assign", operand, slot]) ||
      row == ["read", operand, "copy", slot] || row == ["borrow", operand, "shared", slot, "deref"])) ||
      row == ["drop",slot]

private def windowEdges (ops : List StructuredControl.Op) (s : Nat) : Option Unit := do
  let wanted : NameEdges := ⟨[(s-1,s)], [(s+49,s+50)], [
    (s+4,[s+5,s+9]), (s+8,[s+47]), (s+10,[s+11,s+44]),
    (s+42,[]), (s+43,[s+46]), (s+44,[])]⟩
  guard (nameEdges ops ⟨s,s+49⟩ == some wanted)

private def site (code : List (List String)) (ops : List StructuredControl.Op)
    (trimmed : String) (drops : List String) (s : Nat) : Option (Roles) := do
  let rows := code.drop s
  let mut r ← bindRows [("%trimmed", trimmed)] (rows.take 14) [
    "borrow %arg shared %trimmed deref", "call %bytes $copy %arg", "call %result $text %bytes",
    "tag-test-place %ok 0 %result", "if %ok", "read %payload move %result variant 0 0",
    "assign %payload %string", "drop-if %result", "else", "tag-test-place %err 1 %result",
    "if %err", "read %status copy %result variant 1 0", "variant %outer 1 %status", "drop %result"]
  let clean ← dropSlots ((rows.drop 14).take 28)
  guard (clean == drops && !clean.contains (← r.lookup "%outer") && !clean.contains (← r.lookup "%result"))
  r ← bindRows r ((rows.drop 42).take 8) [
    "return %outer", "else", "trap \"unreachable ? variant\"", "end", "end", "variant %some 1 %string",
    "drop %old", "assign %some %old"]
  windowEdges ops s
  return r

structure CallerSites where
  callees : Callees
  trimmed : Nat
  destinations : List Nat
  deriving Repr

private def trimmedSlot (code : List (List String)) (trim : Nat) : Option String := do
  let source ← bindRows [("$trim", toString trim)] ((code.drop 632).take 3) [
    "call %value $trim %input", "assign %value %trimmed", "read %test copy %trimmed"]
  let trimmed ← source.lookup "%trimmed"
  guard (sourceUses code trimmed 633)
  return trimmed

private def targets (roles : Roles) (types : List Nat) (result : Nat) : Option ((Nat × Nat) × Nat) := do
  let get (role : String) := (roles.lookup role).bind String.toNat?
  let status ← get "%status"
  let outer ← get "%outer"
  guard (types[status]? == some 9 && types[outer]? == some result)
  return ((← get "$copy", ← get "$text"), ← get "%old")

/-- At the three conversions in the earlier-field corridor, the saved trimmed
    view has only one defining row in the entire caller. Bind each tag and
    follow the status across its exact cleanup and the string into storage. -/
def auditCaller (file block : List String) (trim : Nat) (nameDrops : List Nat) : Option CallerSites := do
  let ops ← callerOps block
  let hdr :: rest := block | none
  let "fn" :: _ :: "2" :: result :: _ := words hdr | none
  let (decls, body) := rest.span (fun row => (Bundle.localType row).isSome)
  let types ← decls.mapM Bundle.localType
  let code ← body.mapM Bundle.opWords
  let trimmed ← trimmedSlot code trim
  let resultType ← result.toNat?
  let drops := trimmed :: nameDrops.map toString
  let results ← [908,1009,1110].mapM fun s => do
    let roles ← site code ops trimmed drops s
    targets roles types resultType
  let calls := results.map Prod.fst
  let dests := results.map Prod.snd
  let [(copy,text)] := calls.eraseDups | none
  guard (decide dests.Nodup)
  return ⟨← auditHelpers file copy text, ← decimal trimmed.toList, dests⟩

end Vva.HttpRejection.OwnedText
