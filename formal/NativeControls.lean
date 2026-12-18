import Input

open Vva Vva.X86 Vva.Input

namespace NativeControls

private def overwrite : Body 2 := ⟨[.lit 0 3, .lit 1 6, .binary 0 .xor 0 1], 0⟩
example : admit overwrite = true := by decide
example : denote overwrite = some 5 := by decide

private def value : Body 1 := ⟨[.lit 0 42], 0⟩
private def literalBytes : List Byte := [0x41,0xb8,42,0,0,0,0x4c,0x89,0xc0] ++ exitBytes
example : validate value literalBytes = true := by decide
-- A changed destination would leave RAX dependent on the incoming machine.
example : validate value ([0x41,0xb8,42,0,0,0,0x4c,0x89,0xc1] ++ exitBytes) = false := by decide
-- The instruction whitelist excludes memory addressing and callee-owned RSP.
example : (decode ([0x48,0x89,0] ++ exitBytes)).isNone = true := by decide
example : (decode ([0x48,0x89,0xc4] ++ exitBytes)).isNone = true := by decide
example : (decode literalBytes.dropLast).isNone = true := by decide
example : (decode (literalBytes ++ [0x90])).isNone = true := by decide

private def headText := "fn \"probe\" 0 3\nlocal \"x\" 3 let\n"
private def finish := "\n@1:1 return 0\nendfn"
example : acceptedText (headText ++ "@1:1 int 0 -9223372036854775808" ++ finish) = true := by decide
example : acceptedText (headText ++ "@1:1 int 0 9223372036854775808" ++ finish) = false := by decide
example : acceptedText (headText ++ "@1:1 int 1 42" ++ finish) = false := by decide
example : acceptedText (headText ++ "@1:1 int 0 42\n@1:1 trap" ++ finish) = false := by decide
example : acceptedText (headText ++ "@1:1 int 0 42" ++ finish ++ "\n@1:1 drop 0") = false := by decide

#print axioms X86.return_refinement
#print axioms Input.checked_text_refines

end NativeControls
