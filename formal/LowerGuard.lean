import LowerMachine

/-! Universal execution of the compiler's checked-arithmetic guard schedule.
The cutpoint numbers name decoded instructions, not ELF byte offsets.
This module proves the instruction/flag/branch/trap schedule. A byte validator
must separately establish that an emitted region has this decoded schedule.
The normal continuation is closed with RET to observe RAX; that RET is a
local proof harness, not a claim that every emitted guard ends its function.
The terminal trap node uses LowerMachine's stated external trap ABI. -/
namespace Vva.LowerGuard
open LowerMachine IRStepConcrete

def simpleCode (op : LowerMachine.Op) (cc : Nat) (line file : Word) : Code :=
  [⟨0,1,op⟩,⟨1,2,.branch cc 6⟩,
   ⟨2,3,.imm 14 line⟩,⟨3,4,.imm 15 file⟩,⟨4,5,.imm 0 1⟩,
   ⟨5,6,.jump 7⟩,⟨6,6,.ret⟩,⟨7,7,.trap⟩]

def multiplyCode (line file : Word) : Code :=
  [⟨0,1,.mul 1⟩,⟨1,2,.test 2 2⟩,⟨2,3,.branch 4 7⟩,
   ⟨3,4,.imm 14 line⟩,⟨4,5,.imm 15 file⟩,⟨5,6,.imm 0 1⟩,
   ⟨6,7,.jump 8⟩,⟨7,7,.ret⟩,⟨8,8,.trap⟩]

/-- ADD/SUB use JNO when signed and JNC when unsigned; IMUL uses JNO.
Unsigned MUL uses TEST RDX,RDX followed by JZ. -/
def code (signed : Bool) (op : IRStep.Arith) (line file : Word) : Code :=
  match op with
  | .add => simpleCode (.add 0 1) (if signed then 1 else 3) line file
  | .sub => simpleCode (.sub 0 1) (if signed then 1 else 3) line file
  | .mul => if signed then simpleCode (.imul 0 1) 1 line file
    else multiplyCode line file

def initial (cells : Key → Cell) (x y : Word) : Machine :=
  ⟨0,write (write cells (.reg 0) (some x)) (.reg 1) (some y),.running⟩

/-- A bounded witness builder over actual Machine.step, not the IR driver. -/
def run (instructions : Code) : Nat → Machine → Option Machine
  | 0,s => some s
  | fuel+1,s =>
    if s.outcome != .running then some s
    else match LowerMachine.step instructions s with
      | none => none
      | some after => run instructions fuel after

theorem run_sound {instructions fuel s last}
    (ran : run instructions fuel s = some last) :
    Trace (LowerMachine.step instructions) s last := by
  induction fuel generalizing s with
  | zero =>
    simp only [run] at ran
    cases ran
    exact .refl _
  | succ fuel ih =>
    by_cases finished : s.outcome ≠ .running
    · simp [run,finished] at ran
      cases ran
      exact .refl _
    · have live : s.outcome = .running := by simpa using finished
      cases hs : LowerMachine.step instructions s with
      | none => simp [run,live,hs] at ran
      | some after =>
        have rest : run instructions fuel after = some last := by
          simpa [run,live,hs] using ran
        exact .cons hs (ih rest)

def result : Option Word → Outcome
  | none => .trapped .arithmetic
  | some w => .returned w

theorem flagWord_nonzero (b : Bool) : (flagWord b != 0#64) = b := by
  cases b <;> decide

private theorem overflow_eq_not_fits (n : Int) :
    LowerArith.signedOverflow n =
      !decide (-(9223372036854775808 : Int) ≤ n ∧ n < 9223372036854775808) := by
  have h : (¬ (n < -(2^63 : Int) ∨ (2^63 : Int) ≤ n)) ↔
      (-(9223372036854775808 : Int) ≤ n ∧ n < 9223372036854775808) := by
    simp only [not_or, Int.not_lt, Int.not_le]
    rfl
  have hd : decide (¬ (n < -(2^63 : Int) ∨ (2^63 : Int) ≤ n)) =
      decide (-(9223372036854775808 : Int) ≤ n ∧ n < 9223372036854775808) := by
    simp only [h]
  have hn := congrArg Bool.not hd
  simpa only [decide_not, Bool.not_not, LowerArith.signedOverflow, LowerArith.signedLimit]
    using hn

#print axioms overflow_eq_not_fits

set_option maxRecDepth 4096 in
set_option maxHeartbeats 2000000 in
private theorem unsigned_add_run (cells : Key → Cell) (x y line file : Word) :
    (run (code false .add line file) 9 (initial cells x y)).map
        (fun s => s.outcome) =
      some (result (LowerArith.nativeChecked false .add x y)) := by
  by_cases h : LowerArith.modulus ≤ x.toNat + y.toNat <;>
    simp [code,simpleCode,multiplyCode,run,initial,LowerMachine.step,guard,
      fetch,List.find?,evaluate,reads,arg,bit,condition,arithmetic,flags,
      apply,applyWrites,List.foldl,write,flagKeys,flagWord_nonzero,
      LowerArith.nativeChecked,LowerArith.add64,LowerArith.sub64,
      LowerArith.imul64,LowerArith.mul64,LowerArith.test64,
      overflow_eq_not_fits,result,h]

#print axioms unsigned_add_run

set_option maxRecDepth 4096 in
set_option maxHeartbeats 2000000 in
private theorem unsigned_sub_run (cells : Key → Cell) (x y line file : Word) :
    (run (code false .sub line file) 9 (initial cells x y)).map
        (fun s => s.outcome) =
      some (result (LowerArith.nativeChecked false .sub x y)) := by
  by_cases h : x.toNat < y.toNat <;>
    simp [code,simpleCode,multiplyCode,run,initial,LowerMachine.step,guard,
      fetch,List.find?,evaluate,reads,arg,bit,condition,arithmetic,flags,
      apply,applyWrites,List.foldl,write,flagKeys,flagWord_nonzero,
      LowerArith.nativeChecked,LowerArith.add64,LowerArith.sub64,
      LowerArith.imul64,LowerArith.mul64,LowerArith.test64,
      overflow_eq_not_fits,result,h]

#print axioms unsigned_sub_run

set_option maxRecDepth 4096 in
set_option maxHeartbeats 2000000 in
private theorem unsigned_mul_run (cells : Key → Cell) (x y line file : Word) :
    (run (code false .mul line file) 9 (initial cells x y)).map
        (fun s => s.outcome) =
      some (result (LowerArith.nativeChecked false .mul x y)) := by
  by_cases h : LowerArith.mulHigh x y = 0#64 <;>
    simp [code,simpleCode,multiplyCode,run,initial,LowerMachine.step,guard,
      fetch,List.find?,evaluate,reads,arg,bit,condition,arithmetic,flags,
      apply,applyWrites,List.foldl,write,flagKeys,flagWord_nonzero,
      LowerArith.nativeChecked,LowerArith.add64,LowerArith.sub64,
      LowerArith.imul64,LowerArith.mul64,LowerArith.test64,
      overflow_eq_not_fits,result,h]

#print axioms unsigned_mul_run

set_option maxRecDepth 4096 in
set_option maxHeartbeats 2000000 in
private theorem signed_add_run (cells : Key → Cell) (x y line file : Word) :
    (run (code true .add line file) 9 (initial cells x y)).map
        (fun s => s.outcome) =
      some (result (LowerArith.nativeChecked true .add x y)) := by
  by_cases h : -(9223372036854775808 : Int) ≤ x.toInt + y.toInt ∧
      x.toInt + y.toInt < 9223372036854775808 <;>
    simp [code,simpleCode,multiplyCode,run,initial,LowerMachine.step,guard,
      fetch,List.find?,evaluate,reads,arg,bit,condition,arithmetic,flags,
      apply,applyWrites,List.foldl,write,flagKeys,flagWord_nonzero,
      LowerArith.nativeChecked,LowerArith.add64,LowerArith.sub64,
      LowerArith.imul64,LowerArith.mul64,LowerArith.test64,
      overflow_eq_not_fits,result,h]

#print axioms signed_add_run

set_option maxRecDepth 4096 in
set_option maxHeartbeats 2000000 in
private theorem signed_sub_run (cells : Key → Cell) (x y line file : Word) :
    (run (code true .sub line file) 9 (initial cells x y)).map
        (fun s => s.outcome) =
      some (result (LowerArith.nativeChecked true .sub x y)) := by
  by_cases h : -(9223372036854775808 : Int) ≤ x.toInt - y.toInt ∧
      x.toInt - y.toInt < 9223372036854775808 <;>
    simp [code,simpleCode,multiplyCode,run,initial,LowerMachine.step,guard,
      fetch,List.find?,evaluate,reads,arg,bit,condition,arithmetic,flags,
      apply,applyWrites,List.foldl,write,flagKeys,flagWord_nonzero,
      LowerArith.nativeChecked,LowerArith.add64,LowerArith.sub64,
      LowerArith.imul64,LowerArith.mul64,LowerArith.test64,
      overflow_eq_not_fits,result,h]

#print axioms signed_sub_run

set_option maxRecDepth 4096 in
set_option maxHeartbeats 2000000 in
private theorem signed_mul_run (cells : Key → Cell) (x y line file : Word) :
    (run (code true .mul line file) 9 (initial cells x y)).map
        (fun s => s.outcome) =
      some (result (LowerArith.nativeChecked true .mul x y)) := by
  by_cases h : -(9223372036854775808 : Int) ≤ x.toInt * y.toInt ∧
      x.toInt * y.toInt < 9223372036854775808 <;>
    simp [code,simpleCode,multiplyCode,run,initial,LowerMachine.step,guard,
      fetch,List.find?,evaluate,reads,arg,bit,condition,arithmetic,flags,
      apply,applyWrites,List.foldl,write,flagKeys,flagWord_nonzero,
      LowerArith.nativeChecked,LowerArith.add64,LowerArith.sub64,
      LowerArith.imul64,LowerArith.mul64,LowerArith.test64,
      overflow_eq_not_fits,result,h]

#print axioms signed_mul_run
theorem guard_run_outcome (signed : Bool) (op : IRStep.Arith)
    (cells : Key → Cell) (x y line file : Word) :
    (run (code signed op line file) 9 (initial cells x y)).map
        (fun s => s.outcome) = some (result (LowerArith.nativeChecked signed op x y)) := by
  cases signed <;> cases op
  · exact unsigned_add_run cells x y line file
  · exact unsigned_sub_run cells x y line file
  · exact unsigned_mul_run cells x y line file
  · exact signed_add_run cells x y line file
  · exact signed_sub_run cells x y line file
  · exact signed_mul_run cells x y line file


/-- All incoming registers and flags are arbitrary except the two operands.
The result is a genuine trace of independent machine instructions. -/
theorem checked_execution (signed : Bool) (op : IRStep.Arith)
    (cells : Key → Cell) (x y line file : Word) :
    ∃ last, Trace (LowerMachine.step (code signed op line file))
        (initial cells x y) last ∧
      last.outcome = result (LowerArith.nativeChecked signed op x y) := by
  have h := guard_run_outcome signed op cells x y line file
  cases ran : run (code signed op line file) 9 (initial cells x y) with
  | none => simp [ran] at h
  | some last =>
    simp [ran] at h
    exact ⟨last,run_sound ran,h⟩

theorem checked_execution_refines (signed : Bool) (op : IRStep.Arith)
    (cells : Key → Cell) (x y line file : Word) :
    ∃ last, Trace (LowerMachine.step (code signed op line file))
        (initial cells x y) last ∧
      last.outcome =
        result (IRStep.checkedWord (LowerArith.scalarTy signed) op x y) := by
  simpa only [LowerArith.native_checked_correct] using
    checked_execution signed op cells x y line file

theorem result_terminal (w : Option Word) : result w ≠ .running := by
  cases w <;> simp [result]

/-- Determinism covers every finite native prefix, including its trap arm. -/
theorem every_guard_execution (signed : Bool) (op : IRStep.Arith)
    (cells : Key → Cell) (x y line file : Word) (observed : Machine)
    (path : Trace (LowerMachine.step (code signed op line file))
      (initial cells x y) observed) :
    observed.outcome = .running ∨ observed.outcome =
      result (IRStep.checkedWord (LowerArith.scalarTy signed) op x y) := by
  by_cases live : observed.outcome = .running
  · exact Or.inl live
  · obtain ⟨last,ran,out⟩ := checked_execution_refines signed op cells x y line file
    have terminal : last.outcome ≠ .running := by rw [out]; exact result_terminal _
    have same := terminal_unique ran path (step_terminal terminal) (step_terminal live)
    exact Or.inr (by rw [← same,out])

#print axioms flagWord_nonzero
#print axioms run_sound
#print axioms guard_run_outcome
#print axioms checked_execution
#print axioms checked_execution_refines
#print axioms result_terminal
#print axioms every_guard_execution
end Vva.LowerGuard
