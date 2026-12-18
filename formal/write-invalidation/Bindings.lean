import WriteIR
import WriteInvalidation
import VecFieldBinding

namespace WriteBindings

open Vva WriteInvalidation VecFieldBinding SpatialPaths

set_option maxRecDepth 2000

private def localRegion (slot : Nat) (path : Fields) : Region := ⟨.local slot, path⟩

private def aggregateWrites (table : Bundle.Table) : Option (List Region) := do
  let fn ← body table 0 "aggregate"
  guard (fn.params == 1 && fn.locals.take 5 == [20, 22, 23, 23, 3] &&
    fn.ops.take 5 == [["@11:29", "borrow", "1", "mut", "0", "field", "0"],
      ["@11:16", "struct", "2", "1"], ["@11:1", "assign", "2", "3"],
      ["@12:18", "int", "4", "9"], ["@12:5", "assign", "4", "3", "field", "0", "deref"]])
  -- Local 3's field 0 contains the loan originally held in local 1.
  return placeWrites [⟨localRegion 3 [0], [⟨localRegion 0 [0], true⟩]⟩]
    (.through (localRegion 3 [0]) [])

private def rebindKills (table : Bundle.Table) : Option Bool := do
  let fn ← body table 1 "descriptor"
  guard (fn.locals[8]? == some 29 && fn.locals[10]? == some 4 &&
    fn.ops[7]? == some ["@20:21", "slice-borrow", "7", "shared", "3"] &&
    fn.ops[8]? == some ["@20:1", "assign", "7", "8"] &&
    fn.ops[10]? == some ["@21:1", "assign", "9", "10"] &&
    fn.ops[11]? == some ["@22:21", "read", "11", "copy", "10"] &&
    fn.ops[12]? == some ["@22:29", "borrow", "12", "shared", "8", "deref"] &&
    fn.ops[13]? == some ["@22:29", "intrinsic", "13", "\"vec_len\"", "12"] &&
    fn.ops[15]? == some ["@22:21", "binary", "15", "\"<\"", "11", "14"] &&
    ((fn.ops.drop 25).take 8) == [
      ["@23:13", "slice-borrow", "20", "shared", "6"], ["@23:5", "drop", "8"],
      ["@23:5", "assign", "20", "8"], ["@23:5", "unit", "21"], ["@17:1", "drop", "21"],
      ["@24:20", "read", "22", "copy", "10"], ["@24:28", "borrow", "23", "shared", "8", "deref"],
      ["@24:28", "intrinsic", "24", "\"vec_len\"", "23"]])
  let descriptor := localRegion 8 []
  return invalidates (placeWrites [] (.storage descriptor)) (lengthBound 0 (localRegion 10 []) descriptor)

private def summaryEffect (row : List String) : Option (Option Effect) :=
  match row.drop 1 with
  | ["assign", _, "0", "deref", "field", slot] => do
      let slot ← Input.decimal slot.toList
      guard (slot < 2)
      return some ⟨0, [], [slot], .write⟩
  | ["assign", _, dst] => do
      guard (dst != "0")
      return none
  | ["int", _, _] | ["read", _, "copy", _] | ["read", _, "copy", "0", "deref", "field", "0"] |
      ["unit", _] | ["drop", _] | ["return", _] => some none
  | _ => none

private def writesOf (fn : Body) : Option Summary := do
  guard (fn.params == 1 && fn.locals[0]? == some 21 && fn.result == 0)
  return (← fn.ops.mapM summaryEffect).filterMap id

private def selectedFrame (table : Bundle.Table) : Option Bool := do
  let lawful ← body table 2 "lawful"
  let restoring ← body table 3 "write_and_restore"
  let caller ← body table 4 "selected"
  let other ← body table 5 "decoy_control"
  let lawfulWrites ← writesOf lawful
  let restoreWrites ← writesOf restoring
  guard (lawfulWrites == [⟨0, [], [1], .write⟩] &&
    restoreWrites == [⟨0, [], [0], .write⟩, ⟨0, [], [0], .write⟩, ⟨0, [], [1], .write⟩] &&
    caller.locals[3]? == some 20 && caller.locals[4]? == some 21 &&
    caller.ops[4]? == some ["@41:12", "borrow", "4", "mut", "3"] &&
    caller.ops[7]? == some ["@42:5", "read", "6", "copy", "3", "field", "0"] &&
    other.ops[5]? == some ["@47:5", "call", "5", "3", "4"])
  let ["@41:5", "call", "5", callee, "4"] ← caller.ops[5]? | none
  let callee ← Input.decimal callee.toList
  guard (callee == 2 || callee == 3)
  let loan : Loan := ⟨localRegion 4 [], [⟨localRegion 3 [], true⟩]⟩
  let writes ← callWrites [[], [], lawfulWrites, restoreWrites] [loan] ⟨callee, [4]⟩
  return !invalidates writes ⟨0, [localRegion 3 [0]]⟩

private def typed (rows : List String) : Option Bundle.Table := do
  let table ← Bundle.parse rows
  guard (table.types[20]? == some "type \"Pair\" struct move \"left\" 3 \"right\" 3" &&
    table.types[21]? == some "type \"&mut t20\" ref mut 20" &&
    table.types[22]? == some "type \"&mut t3\" ref mut 3" &&
    table.types[23]? == some "type \"Held\" struct move \"loan\" 22" &&
    table.types[29]? == some "type \"&t28\" ref shared 28")
  return table

theorem aggregate_loan : (typed Original.rows >>= aggregateWrites).map (fun writes =>
    invalidates writes ⟨0, [localRegion 0 [0]]⟩ &&
      !invalidates writes ⟨1, [localRegion 0 [1]]⟩) = some true := by decide

theorem rebinding_changes_dependency : (typed Original.rows >>= rebindKills) = some true := by decide

theorem selected_callee_preserves_frame : (typed Original.rows >>= selectedFrame) = some true := by decide

theorem redirected_call_refused : (typed Redirected.rows >>= selectedFrame) = some false := by decide

theorem missing_actual_refused :
    callWrites [[⟨0, [], [0], .write⟩]] [] ⟨0, [4]⟩ = none := by decide

end WriteBindings
