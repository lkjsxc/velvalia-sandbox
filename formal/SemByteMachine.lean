import SemByteStorage
import LowerArith
import LowerMachine

/-! Independent mathematical x86-64 model for the SemByte fragment: 64-bit
registers, byte memory, arithmetic flags and a boundary-stop marker. ADD,
SUB and TEST use `LowerArith`'s flag definitions; no machine operation
invokes `IRStep.checkedWord` or the IR transition relation. Correspondence of
this model to physical hardware is an explicit trust boundary. Code is
executed from the decoded node list, separate from data memory: stores cannot
modify the selected instructions (an entry/modeling premise). -/
namespace Vva.SemByte

def rax : Reg := 0
def rcx : Reg := 1
def rsp : Reg := 4
def rbp : Reg := 5
def rbx : Reg := 3
def r12 : Reg := 12
def r13 : Reg := 13
def r14 : Reg := 14
def r15 : Reg := 15

/-- Registers whose body writes are refused: RSP, RBP, R12 (context) and
R13 (stack floor). Only the recognized epilogue changes RSP/RBP. -/
def protectedReg (r : Reg) : Bool := r == rsp || r == rbp || r == r12 || r == r13

inductive Cond where
  | o | no | c | nc
  deriving DecidableEq, Repr

def Cond.holds (f : Vva.LowerArith.Flags) : Cond → Bool
  | .o => f.overflow
  | .no => !f.overflow
  | .c => f.carry
  | .nc => !f.carry

/-- Decoded operations. Frame accesses are RBP-relative with a negative
displacement `-d`. SUB, TEST, JO and JC are modeled for control reasoning
about mutants only; positive validation admits the exact checked-ADD/JNO
schedule. -/
inductive Op where
  | movRR (d s : Reg)
  | movImm (d : Reg) (w : Word)
  | store (d : Nat) (s : Reg)
  | load (r : Reg) (d : Nat)
  | add (d s : Reg)
  | sub (d s : Reg)
  | test (a b : Reg)
  | jcc (cc : Cond) (target : Nat)
  | jmp (target : Nat)
  | nop
  | movRspRbp
  | popRbp
  | ret
  deriving DecidableEq, Repr

structure Node where
  addr : Nat
  next : Nat
  op : Op
  bytes : List Byte
  deriving DecidableEq, Repr

abbrev Code := List Node

inductive Stop where
  | returned
  | trapHandoff
  deriving DecidableEq, Repr

structure Machine where
  pc : Nat
  regs : Reg → Word
  memory : Memory
  flags : Vva.LowerArith.Flags
  stopped : Option Stop

/-- Complete selected body bytes, body virtual base, actual frame extent,
independently selected trap target and epilogue offset within the body. -/
structure Image where
  bytes : List Byte
  base : Nat
  frameBytes : Nat
  trap : Nat
  epilogue : Nat
  deriving DecidableEq, Repr

def setReg (regs : Reg → Word) (r : Reg) (w : Word) : Reg → Word :=
  fun x => if x = r then w else regs x

def frameAddr (m : Machine) (d : Nat) : Nat := (m.regs rbp - BitVec.ofNat 64 d).toNat

def fetch (code : Code) (pc : Nat) : Option Node := code.find? (fun n => n.addr == pc)

def testFlags (x : Word) : Vva.LowerArith.Flags := ⟨false, false, some (decide (x = 0))⟩

def exec (image : Image) (m : Machine) (n : Node) : Machine :=
  match n.op with
  | .movRR d s => { m with pc := n.next, regs := setReg m.regs d (m.regs s) }
  | .movImm d w => { m with pc := n.next, regs := setReg m.regs d w }
  | .store d s => { m with pc := n.next, memory := store64 m.memory (frameAddr m d) (m.regs s) }
  | .load r d => { m with pc := n.next, regs := setReg m.regs r (load64 m.memory (frameAddr m d)) }
  | .add d s =>
    let r := Vva.LowerArith.add64 (m.regs d) (m.regs s)
    { m with pc := n.next, regs := setReg m.regs d r.low, flags := r.flags }
  | .sub d s =>
    let r := Vva.LowerArith.sub64 (m.regs d) (m.regs s)
    { m with pc := n.next, regs := setReg m.regs d r.low, flags := r.flags }
  | .test a b => { m with pc := n.next, flags := testFlags (m.regs a &&& m.regs b) }
  | .jcc cc t => { m with pc := if cc.holds m.flags then t else n.next }
  | .jmp t =>
    if t = image.trap then { m with pc := t, stopped := some .trapHandoff }
    else { m with pc := t }
  | .nop => { m with pc := n.next }
  | .movRspRbp => { m with pc := n.next, regs := setReg m.regs rsp (m.regs rbp) }
  | .popRbp =>
    { m with pc := n.next,
             regs := setReg (setReg m.regs rbp (load64 m.memory (m.regs rsp).toNat))
               rsp (m.regs rsp + 8) }
  | .ret =>
    { m with pc := (load64 m.memory (m.regs rsp).toNat).toNat,
             regs := setReg m.regs rsp (m.regs rsp + 8),
             stopped := some .returned }

def step (image : Image) (code : Code) (m : Machine) : Option Machine :=
  match m.stopped with
  | some _ => none
  | none => (fetch code m.pc).map (exec image m)

/-- A call-boundary or trap-handoff observation, never a failed decode step. -/
def Terminal (s : Machine) : Prop := s.stopped = some .returned ∨ s.stopped = some .trapHandoff

theorem terminal_stuck {image code s} (h : Terminal s) : step image code s = none := by
  rcases h with h | h <;> simp [step, h]

abbrev Trace (image : Image) (code : Code) := Vva.LowerMachine.Trace (step image code)

theorem trace_trans {f : σ → Option σ} {a b c} (x : LowerMachine.Trace f a b) (y : LowerMachine.Trace f b c) :
    LowerMachine.Trace f a c := by
  induction x with
  | refl => exact y
  | cons e _ ih => exact .cons e (ih y)

/-- Deterministic traces from one state are ordered by prefix. -/
theorem trace_split {f : σ → Option σ} {s t u}
    (a : LowerMachine.Trace f s t) (b : LowerMachine.Trace f s u) :
    LowerMachine.Trace f t u ∨ LowerMachine.Trace f u t := by
  induction a generalizing u with
  | refl => exact Or.inl b
  | @cons s s' t edge tail ih =>
    cases b with
    | refl => exact Or.inr (.cons edge tail)
    | @cons _ s'' _ edge' rest =>
      have same : s' = s'' := Option.some.inj (edge.symm.trans edge')
      subst same
      exact ih rest

theorem trace_from_stuck {f : σ → Option σ} {s t} (stuck : f s = none) (a : LowerMachine.Trace f s t) :
    s = t := by
  cases a with
  | refl => rfl
  | cons e _ => rw [stuck] at e; contradiction

theorem terminal_unique' {image code s t u}
    (a : Trace image code s t) (b : Trace image code s u)
    (ht : Terminal t) (hu : Terminal u) : t = u := by
  rcases trace_split a b with x | x
  · exact trace_from_stuck (terminal_stuck ht) x
  · exact (trace_from_stuck (terminal_stuck hu) x).symm

end Vva.SemByte
