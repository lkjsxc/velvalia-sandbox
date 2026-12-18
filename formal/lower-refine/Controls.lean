import LowerValidate
namespace LowerControls
open Vva
def p : IRStep.Program :=
  ⟨.vector,[⟨0,.i64,false⟩],[.op (.literal 0 42),.ret 0]⟩
def ordinary : List LowerDecode.Byte := [0xb8,42,0,0,0,0x48,0x89,0xec,0x5d,0xc3]
def frameClobber : List LowerDecode.Byte :=
  [0xb8,42,0,0,0,0xbd,0,0,0,0,0x48,0x89,0xec,0x5d,0xc3]
def contextClobber : List LowerDecode.Byte :=
  [0xb8,42,0,0,0,0x41,0xbc,0,0,0,0,0x48,0x89,0xec,0x5d,0xc3]
def rspClobber : List LowerDecode.Byte :=
  [0xb8,42,0,0,0,0xbc,0,0,0,0,0x48,0x89,0xec,0x5d,0xc3]
def r13Clobber : List LowerDecode.Byte :=
  [0xb8,42,0,0,0,0x41,0xbd,0,0,0,0,0x48,0x89,0xec,0x5d,0xc3]

/-- These incoming values are dead across the selected unprofiled, no-grant
terminal entry. Each body still returns 42; these are not general ABI tests. -/
def rbxClobber : List LowerDecode.Byte :=
  [0xb8,42,0,0,0,0xbb,0,0,0,0,0x48,0x89,0xec,0x5d,0xc3]
def r14Clobber : List LowerDecode.Byte :=
  [0xb8,42,0,0,0,0x41,0xbe,0,0,0,0,0x48,0x89,0xec,0x5d,0xc3]
def r15Clobber : List LowerDecode.Byte :=
  [0xb8,42,0,0,0,0x41,0xbf,0,0,0,0,0x48,0x89,0xec,0x5d,0xc3]

/-- A representative RBX save/reload through [RBP-8]. Frame-memory restoration
is outside the decoder, even when the surrounding scalar result is correct. -/
def savedRegisterMemory : List LowerDecode.Byte :=
  [0x48,0x89,0x5d,0xf8,0xb8,42,0,0,0,0x48,0x8b,0x5d,0xf8,
   0x48,0x89,0xec,0x5d,0xc3]
def innerTarget : List LowerDecode.Byte :=
  [0xb8,42,0,0,0,0xe9,0xf7,0xff,0xff,0xff,0x48,0x89,0xec,0x5d,0xc3]
def forever : List LowerDecode.Byte :=
  [0xe9,0xfb,0xff,0xff,0xff,0x48,0x89,0xec,0x5d,0xc3]
def incoming : List LowerDecode.Byte :=
  [0x48,0x89,0xc8,0x48,0x89,0xec,0x5d,0xc3]

theorem ordinary_passes : LowerValidate.validate p ordinary 4096 256 4 4 = true := by decide
theorem frame_refused : LowerDecode.decode frameClobber 4096 256 = none := by decide
theorem context_refused : LowerDecode.decode contextClobber 4096 256 = none := by decide
theorem rsp_refused : LowerDecode.decode rspClobber 4096 256 = none := by decide
theorem r13_refused : LowerDecode.decode r13Clobber 4096 256 = none := by decide
theorem rbx_clobber_passes : LowerValidate.validate p rbxClobber 4096 256 4 4 = true := by decide
theorem r14_clobber_passes : LowerValidate.validate p r14Clobber 4096 256 4 4 = true := by decide
theorem r15_clobber_passes : LowerValidate.validate p r15Clobber 4096 256 4 4 = true := by decide
theorem saved_register_memory_refused :
    LowerDecode.decode savedRegisterMemory 4096 256 = none := by decide
theorem saved_register_reload_refused :
    LowerDecode.decode (savedRegisterMemory.drop 4) 4096 256 = none := by decide
theorem interior_target_refused : LowerDecode.decode innerTarget 4096 256 = none := by decide
theorem incomplete_epilogue_refused : LowerDecode.decode (ordinary.take 9) 4096 256 = none := by decide
theorem exhausted_refused : LowerValidate.validate p ordinary 4096 256 0 4 = false := by decide
theorem infinite_refused : LowerValidate.validate p forever 4096 256 16 4 = false := by decide
theorem unknown_input_refused : LowerValidate.validate p incoming 4096 256 4 4 = false := by decide
theorem unrepresentable_trap_refused :
    LowerDecode.decode ordinary 4096 (2^64) = none := by decide

def fullByteTheorem := LowerValidate.every_finite_execution_refines ordinary_passes
def nativeTerminal := LowerValidate.validated_terminal_exists ordinary_passes
#print axioms ordinary_passes
#print axioms frame_refused
#print axioms context_refused
#print axioms rsp_refused
#print axioms r13_refused
#print axioms rbx_clobber_passes
#print axioms r14_clobber_passes
#print axioms r15_clobber_passes
#print axioms saved_register_memory_refused
#print axioms saved_register_reload_refused
#print axioms interior_target_refused
#print axioms incomplete_epilogue_refused
#print axioms exhausted_refused
#print axioms infinite_refused
#print axioms unknown_input_refused
#print axioms unrepresentable_trap_refused
#print axioms fullByteTheorem
#print axioms nativeTerminal
end LowerControls
