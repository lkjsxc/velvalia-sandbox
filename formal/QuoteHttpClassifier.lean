import HttpClassifier

open Vva.HttpRejection

/-- The file bridge selects the actual call target and quotes its complete
    body. The kernel independently decodes the quotation and checks execution. -/
def main (args : List String) : IO Unit := do
  let [path, caller, pc, output] := args |
    throw (IO.userError "expected IR file, caller index, call PC and output")
  let (some caller, some pc) := (caller.toNat?, pc.toNat?) |
    throw (IO.userError "invalid call location")
  let text ← IO.FS.readFile path
  let "" :: rev := (text.splitOn "\n").reverse |
    throw (IO.userError "unterminated IR file")
  let some (target, block) := classifierBlockAt rev.reverse caller pc |
    throw (IO.userError "classifier call or callee refused")
  let quoted := String.intercalate ",\n" (block.map reprStr)
  IO.FS.writeFile output s!"import HttpClassifier\nopen Vva.HttpRejection\n\
    def target : Nat := {target}\ndef block : List String := [\n{quoted}]\n"
  IO.println s!"function {caller} instruction {pc} selects function {target}"
