import Init

/-- Quote the entire canonical file, including the numeric function-table order.
    Only the final newline is removed. Kernel-side readers interpret the rows. -/
def main (args : List String) : IO Unit := do
  let (path, output, moduleName, scope) ← match args with
    | [p,o,m] => pure (p,o,m,none)
    | [p,o,m,s] => pure (p,o,m,some s)
    | _ => throw (IO.userError "expected IR, output, proof module and optional namespace")
  let text ← IO.FS.readFile path
  let "" :: rev := (text.splitOn "\n").reverse | throw (IO.userError "unterminated IR file")
  let quoted := String.intercalate ",\n" (rev.reverse.map reprStr)
  let start := (scope.map (fun s => s!"namespace {s}\n")).getD ""
  let stop := (scope.map (fun s => s!"end {s}\n")).getD ""
  IO.FS.writeFile output s!"import {moduleName}\nset_option maxRecDepth 16384\nset_option maxHeartbeats 1600000\n{start}def rows : List String := [\n{quoted}]\n{stop}"
