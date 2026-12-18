import HttpRequestEntry
open Vva.HttpRejection.RequestEntry

def main (args : List String) : IO Unit := do
  let [path,p] := args | throw (IO.userError "expected IR and parser ordinal")
  let some parser := p.toNat? | throw (IO.userError "invalid parser ordinal")
  let "" :: rows := ((← IO.FS.readFile path).splitOn "\n").reverse | throw (IO.userError "unterminated IR")
  match audit rows.reverse parser with
  | .error e => throw (IO.userError e)
  | .ok c => IO.println s!"parser {parser}, request entry to header 409, allowlist {c.program.sites.allow}, {c.header.field.body.calls.length} field calls"

#print axioms Certificate.invalidHeader
