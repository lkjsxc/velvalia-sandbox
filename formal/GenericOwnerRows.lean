import GenericOwners
import UnitSealRows

/-! A companion to the complete UnitSealRows decoder. That decoder deliberately
treats calls as whole-value operations. Here the same quoted file rows also
determine numeric call targets and exact imported signatures. No function-name
prefix is interpreted as a principal. This fixture fragment handles direct
calls and binds; indirect invocation uses the separately bound callable. -/
namespace GenericOwnerRows
open GenericOwners Vva.Input

structure FunctionRows where
  name : String
  header : String
  params : Nat
  locals : List String
  code : List String
  deriving DecidableEq, Repr

private def begins (needle value : String) : Bool := needle.toList.isPrefixOf value.toList

private def header (line : String) : Option (String × Nat) := do
  let ["fn ",name,tail] := splitChar '"' line | none
  let count :: _ := (words tail).filter (· != "") | none
  return (name, ← decimal count.toList)

private def finish (head : String) (rows : List String) : Option FunctionRows := do
  let (name,params) ← header head
  let (locals,code) := rows.span (fun row => begins "local " row)
  guard (locals.length ≥ params)
  return ⟨name,head,params,locals,code⟩

private def functions (lines : List String) : Option (List FunctionRows) := do
  let rows := lines.dropWhile (fun row => !begins "fn " row)
  let mut current : Option String := none
  let mut body : List String := []
  let mut result : List FunctionRows := []
  for row in rows do
    if begins "fn " row then
      guard current.isNone
      current := some row
    else if row == "endfn" then
      result := result ++ [← finish (← current) body]
      current := none
      body := []
    else if begins "seal-members " row then
      guard current.isNone
    else
      guard current.isSome
      body := body ++ [row]
  guard current.isNone
  return result

private def signature (f : FunctionRows) : String × List String :=
  (f.header,f.locals.take f.params)

/-- Derive bindings only after the full pair decoder validates every declaration,
instruction, and import signature. Local bodies are never matched by name. -/
def table (provider consumer : String) (ownerRows clientRows : List String) :
    Option BindingTable := do
  let _ ← UnitSealRows.pair provider consumer ownerRows clientRows
  let owners ← functions ownerRows
  let clients ← functions clientRows
  let bindings ← clients.mapM fun f => do
    if f.code.isEmpty then
      let selected ← owners.find? (fun candidate => signature candidate == signature f)
      return some (Origin.mk provider selected.name)
    else pure none
  return ⟨consumer,clients.map (·.name),bindings⟩

structure BoundRow where
  caller : Nat
  ordinal : Nat
  site : String
  target : Nat
  origin : Origin
  deriving DecidableEq, Repr

/-- The ordinal is relative to the actual function body and includes all
noncall rows. Out-of-range targets fail even though the access-only model does
not need their numeric values to deny field access. -/
def calls (provider consumer : String) (ownerRows clientRows : List String) :
    Option (List BoundRow) := do
  let bindings ← table provider consumer ownerRows clientRows
  let clients ← functions clientRows
  let mut result := []
  for (f,caller) in clients.zipIdx do
    for (row,ordinal) in f.code.zipIdx do
      match words row with
      | site :: "call" :: _dst :: target :: _args
      | site :: "bind" :: _dst :: target :: _args =>
        let target ← decimal target.toList
        result := result ++ [⟨caller,ordinal,site,target,← resolve bindings target⟩]
      | _ => pure ()
  return result

def forwarded (provider consumer : String) (ownerRows clientRows : List String)
    (slots : List Nat) : Option (List Origin) := do
  reexport (← table provider consumer ownerRows clientRows) slots

end GenericOwnerRows
