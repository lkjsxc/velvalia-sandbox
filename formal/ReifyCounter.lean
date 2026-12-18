import CounterInput

/-- Print a candidate normal form to avoid reparsing the same file in each
    finite-domain reduction. The emitted definitional equality is checked
    against QuoteIR's full row list before the normal form can be used. -/
def main (args : List String) : IO Unit := do
  let [path, scope] := args | throw (IO.userError "expected checked IR and namespace")
  let lines := (← IO.FS.readFile path).splitOn "\n"
  let some p := Vva.CounterIR.decode lines.dropLast | throw (IO.userError "unsupported counter IR")
  IO.println s!"namespace {scope}\nopen Vva.CounterIR\ndef program : Program :=\n{reprStr p}"
  IO.println s!"theorem decoded : decode rows = some program := by rfl\nend {scope}"
