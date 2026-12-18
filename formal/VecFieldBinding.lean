import Bundle
import VecFieldLoan

namespace VecFieldBinding

open Vva VecFieldLoan

private def number (word : String) : Option Nat := Input.decimal word.toList

private def rawLocation (word : String) : Bool :=
  Input.location word ||
    match word.toList with
    | '@' :: line => (Input.decimal line).getD 0 > 0
    | _ => false

structure Body where
  params : Nat
  result : Nat
  locals : List Nat
  ops : List (List String)

def body (table : Bundle.Table) (fn : Nat) (name : String) : Option Body := do
  let header :: tail ← table.bodies[fn]? | none
  let ["fn", label, params, result] := Input.words header | none
  guard (label == "\"" ++ name ++ "\"")
  let (locals, ops) := tail.span (fun line => (Bundle.localType line).isSome)
  return ⟨← number params, ← number result, ← locals.mapM Bundle.localType,
    ← ops.mapM fun line => do
        let loc :: op := Input.words line | none
        guard (rawLocation loc)
        return loc :: op⟩

private def row : List String → Option Row
  | ["borrow", dst, "mut", parent, "deref", "field", "0"] =>
      return .fieldBorrow (← number dst) (← number parent)
  | "intrinsic" :: dst :: name :: args => do
      let ["", name, ""] := Input.splitChar '"' name | none
      return .intrinsic name (← number dst) (← args.mapM number)
  | ["if", cond] => (number cond).map (fun _ => .control .if_)
  | ["else"] => some (.control .else_)
  | ["end"] => some (.control .end)
  | ["loop"] => some (.control .loop)
  | ["break"] => some (.control (.break 0))
  | ["continue"] => some (.control (.continue 0))
  | ["break-to", depth] => (number depth).map (fun n => .control (.break n))
  | ["continue-to", depth] => (number depth).map (fun n => .control (.continue n))
  | op :: _ =>
      if ["return", "trap"].contains op then some (.control .stop)
      else if ["assign", "binary", "borrow", "call", "drop", "drop-if", "int", "read", "unit"].contains op then
        some .ordinary
      else none
  | [] => none

def recordRows (body : Body) : Option (List Row) := body.ops.mapM fun op => row (op.drop 1)

/-- The special reference is mutable and points to a one-field linear struct
    containing a Vec. Check the payload reference and push element types too. -/
def signature (table : Bundle.Table) (callee : Body) (holder : Nat) : Option (Nat × Nat) := do
  guard (callee.result == 0)
  let parent ← callee.locals[0]?
  let fieldLoan ← callee.locals[holder]?
  let ["ref", "mut", owner] ← table.types[parent]? >>= Bundle.typeWords | none
  let owner ← number owner
  let ["type ", _, " struct consume ", _, suffix] ←
    table.types[owner]?.map (Input.splitChar '"') | none
  let ["", field] := Input.words suffix | none
  let field ← number field
  let ["vec", element] ← table.types[field]? >>= Bundle.typeWords | none
  let ["ref", "mut", target] ← table.types[fieldLoan]? >>= Bundle.typeWords | none
  guard (number target == some field && number element == callee.locals[1]?)
  return (owner, field)

/-- Bind the resolved origin and retirement of the whole loan. Function 0's
    local 0 is the loan passed from function 2's local 2, rooted at its local 1. -/
def ownerExit (table : Bundle.Table) (callee : Body) : Bool :=
  ((do
    let (owner, field) ← signature table callee 2
    let caller ← body table 2 "probe"
    let parent ← callee.locals[0]?
    guard (caller.params == 0 && caller.result == 3 &&
      caller.locals == [field, owner, parent, 3, 0, field, 4, 3])
    guard (caller.ops == [["@40:5", "intrinsic", "0", "\"vec_new\""],
      ["@41:5", "struct", "1", "0"], ["@42:5", "borrow", "2", "mut", "1"],
      ["@43:5", "int", "3", "42"], ["@44:5", "call", "4", "0", "2", "3"],
      ["@44:20", "drop", "4"], ["@45:5", "read", "5", "move", "1", "field", "0"],
      ["@46:5", "drop", "1"], ["@47:5", "int", "6", "0"],
      ["@48:5", "read", "7", "copy", "5", "index", "6"], ["@48:22", "drop", "6"],
      ["@49:5", "drop", "5"], ["@50:5", "return", "7"]])
    guard (callee.ops.take 4 == [["@16:5", "intrinsic", "4", "\"vec_new\""],
      ["@17:5", "borrow", "5", "mut", "4"], ["@18:5", "intrinsic", "8", "\"vec_new\""],
      ["@19:5", "int", "6", "1"]])
    guard (callee.ops.drop 6 == [["@22:5", "drop", "5"], ["@23:5", "drop", "8"],
      ["@24:5", "drop", "4"], ["@24:7", "drop-if", "6"], ["@24:9", "drop-if", "1"],
      ["@25:5", "drop", "0"], ["@26:5", "return", "3"]])
    pure ()) : Option Unit).isSome

structure Selection where
  table : Bundle.Table
  callee : Body
  rows : List Row
  site : Nat

private def sealedTable (text : List String) (members : List String) :
    Option (Bundle.Table × Nat) := do
  -- This raw fixture writes seal membership at the end of the file.
  let member :: reversed := (text.filter (!·.isEmpty)).reverse | none
  let "seal-members" :: memberOwner :: actual := Input.words member | none
  let table ← Bundle.parse reversed.reverse
  guard (table.members.isEmpty && actual == members)
  return (table, ← number memberOwner)

def select (text : List String) (site : Nat) : Option Selection := do
  let (table, memberOwner) ← sealedTable text ["0", "2"]
  guard (table.bodies.length == 3)
  let callee ← body table 0 "record"
  let (owner, _) ← signature table callee 2
  guard (memberOwner == owner && callee.params == 2 && callee.locals[3]? == some 0 &&
    callee.ops[site]? == some ["@20:9", "borrow", "2", "mut", "0", "deref", "field", "0"])
  return ⟨table, callee, ← recordRows callee, site⟩

def selectIncoming (text : List String) : Option Selection := do
  let (table, memberOwner) ← sealedTable text ["0", "1"]
  guard (table.bodies.length == 4)
  let callee ← body table 0 "record"
  let (owner, field) ← signature table callee 3
  let caller ← body table 1 "exercise"
  let ordinary ← body table 2 "branch_ordinary"
  let batch ← body table 3 "branch_batch"
  guard (owner == memberOwner && callee.params == 3 && callee.locals[2]? == some 1 &&
    callee.locals[4]? == some 0 && callee.locals[5]? == some field &&
    caller.params == 1 && caller.locals[0]? == some 1 &&
    caller.ops[4]? == some ["@45:5", "call", "5", "0", "3", "4", "0"] &&
    ordinary.ops.take 2 == [["@61:5", "int", "0", "1"], ["@62:5", "call", "1", "1", "0"]] &&
    batch.ops.take 2 == [["@71:5", "int", "0", "0"], ["@72:5", "call", "1", "1", "0"]])
  return ⟨table, callee, ← recordRows callee, 4⟩

def verdict (text : List String) (site : Nat) : Option Bool := do
  let selected ← select text site
  return admits selected.rows site 2 0

def probeRows (text : List String) : Option (List Row) := do
  let table ← Bundle.parse (text.filter fun line =>
    match line.toList with
    | [] | '#' :: _ => false
    | _ => true)
  guard (table.bodies.length == 1)
  let probe ← body table 0 "probe"
  recordRows probe

def loopEdges (text : List String) : Option (List (Nat × Nat)) :=
  probeRows text >>= controlEdges

end VecFieldBinding
