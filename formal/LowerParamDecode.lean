import LowerParamStorage
import LowerDecode

/-! Independent decoding and symbolic execution for scalar storage blocks.
Only full-word RBP-relative frame accesses, scalar moves/immediates, jumps,
NOP and the exact return epilogue are admitted. Physical frame validity and
ISA correspondence remain explicit external contracts. -/
namespace Vva.LowerParamDecode
open IRStep LowerParamStorage

inductive Instr where
  | action (action : Action)
  | jump (target : Nat)
  | nop
  | ret
  deriving DecidableEq, Repr

structure Node where
  address : Nat
  next : Nat
  op : Instr
  deriving DecidableEq, Repr

abbrev Code := List Node

structure State (A : Type) where
  pc : Nat
  cells : Loc → A
  returned : Option A := none

abbrev Machine := State Word
abbrev Symbolic := State Atom

def fetch (code : Code) (pc : Nat) : Option Node :=
  code.find? fun node => node.address == pc

def execute (update : (Loc → A) → Action → (Loc → A))
    (node : Node) (s : State A) : State A :=
  match node.op with
  | .action action => ⟨node.next,update s.cells action,none⟩
  | .jump target => ⟨target,s.cells,none⟩
  | .nop => ⟨node.next,s.cells,none⟩
  | .ret => ⟨s.pc,s.cells,some (s.cells (.reg 0))⟩

def transition (update : (Loc → A) → Action → (Loc → A))
    (code : Code) (s : State A) : Option (State A) :=
  if s.returned.isSome then none else (fetch code s.pc).map fun node => execute update node s

def step (code : Code) (s : Machine) : Option Machine :=
  transition LowerParamStorage.apply code s

def track (code : Code) (s : Symbolic) : Option Symbolic :=
  transition LowerParamStorage.track code s

def evalState (inputs : Cells) (s : Symbolic) : Machine :=
  ⟨s.pc,evalSymbols inputs s.cells,s.returned.map (evalAtom inputs)⟩

theorem execute_sound (inputs : Cells) (node : Node) (s : Symbolic) :
    execute LowerParamStorage.apply node (evalState inputs s) =
      evalState inputs (execute LowerParamStorage.track node s) := by
  cases node with
  | mk address next op =>
    cases op with
    | action action =>
      exact congrArg (fun cells => State.mk next cells none)
        (LowerParamStorage.track_sound inputs s.cells action).symm
    | jump target => rfl
    | nop => rfl
    | ret => rfl

theorem track_sound (inputs : Cells) (code : Code) (s : Symbolic) :
    step code (evalState inputs s) = (track code s).map (evalState inputs) := by
  cases hs : s.returned with
  | some value => simp [step,track,transition,evalState,hs]
  | none =>
    cases hf : fetch code s.pc with
    | none => simp [step,track,transition,evalState,hs,hf]
    | some node =>
      simpa only [step,track,transition,evalState,hs,Option.map_none,
        Option.isSome_none,Bool.false_eq_true,if_false,hf,Option.map_some]
        using congrArg some (execute_sound inputs node s)

theorem track_edge {code : Code} {s after : Symbolic}
    (ran : track code s = some after) (inputs : Cells) :
    step code (evalState inputs s) = some (evalState inputs after) := by
  rw [track_sound,ran]
  rfl

def runTo (code : Code) : Nat → Nat → Symbolic → Option Symbolic
  | 0,target,s =>
    if s.returned.isNone && s.pc == target then some s else none
  | fuel+1,target,s =>
    if s.returned.isSome then none
    else if s.pc == target then some s
    else do runTo code fuel target (← track code s)

theorem runTo_sound {code : Code} {fuel target : Nat} {s after : Symbolic}
    (ran : runTo code fuel target s = some after) (inputs : Cells) :
    LowerMachine.Trace (step code) (evalState inputs s) (evalState inputs after) := by
  induction fuel generalizing s with
  | zero =>
    simp only [runTo] at ran
    split at ran
    · cases ran
      exact .refl _
    · contradiction
  | succ fuel ih =>
    cases hs : s.returned with
    | some value => simp [runTo,hs] at ran
    | none =>
      by_cases same : s.pc = target
      · simp [runTo,hs,same] at ran
        cases ran
        exact .refl _
      · cases ht : track code s with
        | none => simp [runTo,hs,same,ht] at ran
        | some middle =>
          have rest : runTo code fuel target middle = some after := by
            simpa [runTo,hs,same,ht] using ran
          exact .cons (track_edge ht inputs) (ih rest)

theorem runTo_arrived {code : Code} {fuel target : Nat} {s after : Symbolic}
    (ran : runTo code fuel target s = some after) :
    after.pc = target ∧ after.returned = none := by
  induction fuel generalizing s with
  | zero =>
    simp only [runTo] at ran
    split at ran
    · rename_i condition
      cases ran
      simpa only [Bool.and_eq_true,beq_iff_eq,Option.isNone_iff_eq_none,
        and_comm] using condition
    · contradiction
  | succ fuel ih =>
    cases hs : s.returned with
    | some value => simp [runTo,hs] at ran
    | none =>
      by_cases same : s.pc = target
      · simp [runTo,hs,same] at ran
        cases ran
        exact ⟨same,hs⟩
      · cases ht : track code s with
        | none => simp [runTo,hs,same,ht] at ran
        | some middle =>
          exact ih (by simpa [runTo,hs,same,ht] using ran)

def runTerminal (code : Code) : Nat → Symbolic → Option Symbolic
  | 0,s => if s.returned.isSome then some s else none
  | fuel+1,s =>
    if s.returned.isSome then some s
    else do runTerminal code fuel (← track code s)

theorem runTerminal_sound {code : Code} {fuel : Nat} {s after : Symbolic}
    (ran : runTerminal code fuel s = some after) (inputs : Cells) :
    LowerMachine.Trace (step code) (evalState inputs s) (evalState inputs after) := by
  induction fuel generalizing s with
  | zero =>
    simp only [runTerminal] at ran
    split at ran
    · cases ran
      exact .refl _
    · contradiction
  | succ fuel ih =>
    cases hs : s.returned with
    | some value =>
      simp [runTerminal,hs] at ran
      cases ran
      exact .refl _
    | none =>
      cases ht : track code s with
      | none => simp [runTerminal,hs,ht] at ran
      | some middle =>
        exact .cons (track_edge ht inputs) (ih (by simpa [runTerminal,hs,ht] using ran))

theorem runTerminal_returned {code : Code} {fuel : Nat} {s after : Symbolic}
    (ran : runTerminal code fuel s = some after) : after.returned.isSome = true := by
  induction fuel generalizing s with
  | zero =>
    simp only [runTerminal] at ran
    split at ran
    · cases ran
      assumption
    · contradiction
  | succ fuel ih =>
    cases hs : s.returned with
    | some value =>
      simp [runTerminal,hs] at ran
      cases ran
      simp [hs]
    | none =>
      cases ht : track code s with
      | none => simp [runTerminal,hs,ht] at ran
      | some middle =>
        exact ih (by simpa [runTerminal,hs,ht] using ran)

theorem terminal_stuck {code : Code} {s : Machine}
    (finished : s.returned.isSome = true) : step code s = none := by
  cases hs : s.returned with
  | none => simp [hs] at finished
  | some value => simp [step,transition,guard,hs]

def actionAllowed (action : Action) : Bool :=
  match destination action with
  | .reg r => ![4,5,12,13].contains r.val
  | .frame _ => true

def allowed : Instr → Bool
  | .action action => actionAllowed action
  | _ => true

/-- Decode only aligned, full-word, negative RBP frame displacements.
The abstract frame distance denotes [RBP-distance, RBP-distance+8). -/
def frameOne (pc frameBytes : Nat) (bytes : List LowerDecode.Byte) :
    Option (Node × List LowerDecode.Byte) := do
  let p ← LowerDecode.parsePrefix bytes
  guard ([0x89,0x8b].contains p.opcode)
  guard (LowerDecode.wide p.rex && LowerDecode.noX p.rex && p.rex % 2 == 0)
  let m :: tail := p.rest | none
  let mode := m.val / 64
  guard ((mode == 1 || mode == 2) && m.val % 8 == 5)
  let width := if mode == 1 then 1 else 4
  guard (width ≤ tail.length)
  let raw := LowerDecode.le (tail.take width)
  let sign := if width == 1 then 128 else 2147483648
  let modulus := if width == 1 then 256 else 4294967296
  let displacement : Int := if raw < sign then raw else (raw : Int) - modulus
  guard (displacement < 0)
  let distance := (-displacement).toNat
  guard (8 ≤ distance ∧ distance ≤ frameBytes ∧ distance % 8 = 0)
  let register := Loc.reg (LowerDecode.fieldReg p.rex m.val)
  let slot := Loc.frame distance
  let action := if p.opcode == 0x89 then Action.mov slot register else Action.mov register slot
  guard (actionAllowed action)
  return (⟨pc,pc+p.count+1+width,.action action⟩,tail.drop width)

def registerOne (pc : Nat) (bytes : List LowerDecode.Byte) :
    Option (Node × List LowerDecode.Byte) := do
  let (node,tail) ← LowerDecode.one pc bytes
  let op ← match node.op with
    | .imm dst value => some (.action (.imm (.reg dst) value))
    | .mov dst src => some (.action (.mov (.reg dst) (.reg src)))
    | .jump target => some (.jump target)
    | .nop => some .nop
    | .ret => some .ret
    | _ => none
  guard (allowed op)
  return (⟨node.address,node.next,op⟩,tail)

def one (pc frameBytes : Nat) (bytes : List LowerDecode.Byte) :
    Option (Node × List LowerDecode.Byte) :=
  (frameOne pc frameBytes bytes).orElse fun _ => registerOne pc bytes

def decodeWith : Nat → Nat → Nat → List LowerDecode.Byte → Option Code
  | 0,_,_,_ => none
  | fuel+1,pc,frameBytes,bytes => do
    let (node,tail) ← one pc frameBytes bytes
    if tail.isEmpty then
      guard (node.op == .ret)
      return [node]
    guard (node.next > pc && node.op != .ret)
    return node :: (← decodeWith fuel node.next frameBytes tail)

def targets (code : Code) : Bool :=
  let addresses := code.map Node.address
  code.all fun node => allowed node.op &&
    match node.op with
    | .jump target => addresses.contains target
    | .ret => true
    | _ => addresses.contains node.next

def decode (bytes : List LowerDecode.Byte) (basePC frameBytes : Nat) : Option Code := do
  guard (basePC < 2^64 ∧ basePC + bytes.length < 2^64 ∧ frameBytes < 2^31)
  let code ← decodeWith (bytes.length+1) basePC frameBytes bytes
  guard (targets code)
  return code

theorem decoded_details {bytes basePC frameBytes code}
    (decoded : decode bytes basePC frameBytes = some code) :
    decodeWith (bytes.length+1) basePC frameBytes bytes = some code ∧
      targets code = true := by
  unfold decode at decoded
  by_cases range : basePC < 2^64 ∧ basePC + bytes.length < 2^64 ∧ frameBytes < 2^31
  · cases body : decodeWith (bytes.length+1) basePC frameBytes bytes with
    | none => simp [guard,range,body] at decoded
    | some candidate =>
      by_cases valid : targets candidate = true
      · simp [guard,range,body,valid] at decoded
        subst code
        exact ⟨rfl,valid⟩
      · simp [guard,range,body,valid] at decoded
        change (none : Option Code) = some code at decoded
        contradiction
  · simp [guard,range] at decoded
    change (none : Option Code) = some code at decoded
    contradiction

theorem decoded_allowed {bytes basePC frameBytes code}
    (decoded : decode bytes basePC frameBytes = some code) :
    code.all (fun node => allowed node.op) = true := by
  have valid := (decoded_details decoded).2
  apply List.all_eq_true.mpr
  intro node member
  have each := List.all_eq_true.mp valid node member
  simp only [Bool.and_eq_true] at each
  exact each.1

/-- Protected register values survive every admitted instruction, including
intermediate cuts. Restoration at function return is a separate obligation. -/
theorem apply_preserves_protected {action : Action} {r : Fin 16}
    (permitted : actionAllowed action = true)
    (reserved : LowerMachine.protectedReg r = true) (cells : Cells) :
    LowerParamStorage.apply cells action (.reg r) = cells (.reg r) := by
  apply LowerParamStorage.apply_unchanged
  intro same
  unfold actionAllowed at permitted
  rw [← same] at permitted
  simp only [LowerMachine.protectedReg] at reserved
  change (![4,5,12,13].contains r.val) = true at permitted
  rw [reserved] at permitted
  contradiction

theorem execute_preserves_protected {node : Node} {r : Fin 16}
    (permitted : allowed node.op = true)
    (reserved : LowerMachine.protectedReg r = true) (s : Machine) :
    (execute LowerParamStorage.apply node s).cells (.reg r) = s.cells (.reg r) := by
  cases h : node.op with
  | action action =>
    simpa [execute,h] using
      apply_preserves_protected (by simpa [allowed,h] using permitted) reserved s.cells
  | jump target | nop | ret => simp [execute,h]

theorem step_details {code : Code} {s after : Machine}
    (ran : step code s = some after) :
    ∃ node, fetch code s.pc = some node ∧
      after = execute LowerParamStorage.apply node s ∧ s.returned = none := by
  cases hs : s.returned with
  | some value => simp [step,transition,hs] at ran
  | none =>
    cases hf : fetch code s.pc with
    | none => simp [step,transition,hs,hf] at ran
    | some node =>
      simp [step,transition,hs,hf] at ran
      exact ⟨node,rfl,ran.symm,rfl⟩

theorem step_preserves_protected {code : Code} {s after : Machine} {r : Fin 16}
    (permitted : code.all (fun node => allowed node.op) = true)
    (reserved : LowerMachine.protectedReg r = true) (ran : step code s = some after) :
    after.cells (.reg r) = s.cells (.reg r) := by
  obtain ⟨node,hf,rfl,_⟩ := step_details ran
  have member := List.mem_of_find?_eq_some hf
  exact execute_preserves_protected (List.all_eq_true.mp permitted node member) reserved s

theorem trace_preserves_protected {code : Code} {s after : Machine} {r : Fin 16}
    (permitted : code.all (fun node => allowed node.op) = true)
    (reserved : LowerMachine.protectedReg r = true)
    (path : LowerMachine.Trace (step code) s after) :
    after.cells (.reg r) = s.cells (.reg r) := by
  induction path with
  | refl => rfl
  | cons edge tail ih => exact ih.trans (step_preserves_protected permitted reserved edge)

theorem decoded_trace_preserves_protected {bytes basePC frameBytes code}
    {s after : Machine} {r : Fin 16}
    (decoded : decode bytes basePC frameBytes = some code)
    (reserved : LowerMachine.protectedReg r = true)
    (path : LowerMachine.Trace (step code) s after) :
    after.cells (.reg r) = s.cells (.reg r) :=
  trace_preserves_protected (decoded_allowed decoded) reserved path

/-- Running instructions advance strictly. RET observes its own cutpoint and
ends execution, so its successor address is irrelevant to this check. -/
def forward (code : Code) : Bool :=
  code.all fun node => match node.op with
    | .ret => true
    | .jump target => node.address < node.next && node.address < target
    | _ => node.address < node.next

theorem fetch_address {code : Code} {pc : Nat} {node : Node}
    (found : fetch code pc = some node) : node.address = pc := by
  have h : (node.address == pc) = true :=
    List.find?_some (p := fun n : Node => n.address == pc) found
  exact beq_iff_eq.mp h

theorem step_increases_or_returns {code : Code} {s after : Machine}
    (ordered : forward code = true) (ran : step code s = some after) :
    s.pc < after.pc ∨ (s.pc = after.pc ∧ after.returned.isSome = true) := by
  obtain ⟨node,hf,rfl,_⟩ := step_details ran
  have member := List.mem_of_find?_eq_some hf
  have each := List.all_eq_true.mp ordered node member
  have address := fetch_address hf
  cases h : node.op with
  | action action | nop =>
    left
    simpa [forward,h,execute,address] using each
  | jump target =>
    left
    have growth : node.address < node.next ∧ node.address < target := by
      simpa [h] using each
    simpa [execute,h,address] using growth.2
  | ret =>
    right
    simp [execute,h]

theorem step_increases {code : Code} {s after : Machine}
    (ordered : forward code = true) (ran : step code s = some after)
    (running : after.returned = none) : s.pc < after.pc := by
  rcases step_increases_or_returns ordered ran with growth | finished
  · exact growth
  · simp [running] at finished

theorem step_nondecreasing {code : Code} {s after : Machine}
    (ordered : forward code = true) (ran : step code s = some after) : s.pc ≤ after.pc := by
  rcases step_increases_or_returns ordered ran with growth | finished
  · exact Nat.le_of_lt growth
  · exact Nat.le_of_eq finished.1

theorem trace_nondecreasing {code : Code} {s after : Machine}
    (ordered : forward code = true) (path : LowerMachine.Trace (step code) s after) :
    s.pc ≤ after.pc := by
  induction path with
  | refl => exact Nat.le_refl _
  | cons edge tail ih => exact Nat.le_trans (step_nondecreasing ordered edge) ih

theorem trace_running_start {code : Code} {s after : Machine}
    (path : LowerMachine.Trace (step code) s after) (running : after.returned = none) :
    s.returned = none := by
  cases path with
  | refl => exact running
  | cons edge tail =>
    obtain ⟨_,_,_,live⟩ := step_details edge
    exact live

theorem path_same_pc {code : Code} {s after : Machine}
    (ordered : forward code = true) (path : LowerMachine.Trace (step code) s after)
    (same : after.pc = s.pc) (running : after.returned = none) : after = s := by
  cases path with
  | refl => rfl
  | cons edge tail =>
    have middleLive := trace_running_start tail running
    have growth := step_increases ordered edge middleLive
    have rest := trace_nondecreasing ordered tail
    exact False.elim ((Nat.ne_of_lt (Nat.lt_of_lt_of_le growth rest)) same.symm)

/-- Two finite executions from the same input that reach the same running
cutpoint have the same complete machine state. -/
theorem cutpoint_unique {code : Code} {s left right : Machine}
    (ordered : forward code = true)
    (a : LowerMachine.Trace (step code) s left)
    (b : LowerMachine.Trace (step code) s right)
    (same : left.pc = right.pc) (leftLive : left.returned = none)
    (rightLive : right.returned = none) : left = right := by
  induction a generalizing right with
  | refl => exact (path_same_pc ordered b same.symm rightLive).symm
  | @cons source middle last edge tail ih =>
    cases b with
    | refl => exact path_same_pc ordered (.cons edge tail) same leftLive
    | @cons _ other _ otherEdge rest =>
      have equal : middle = other := Option.some.inj (edge.symm.trans otherEdge)
      subst other
      exact ih rest same leftLive rightLive

/-- A genuine saved-register store/load pair followed by the exact epilogue. -/
def storageControl : List LowerDecode.Byte :=
  [0x48,0x89,0x5d,0xf8,0x48,0x8b,0x5d,0xf8,0x48,0x89,0xec,0x5d,0xc3]

theorem storage_control_decodes :
    (decode storageControl 4096 8).isSome = true := by decide

theorem frame32_control_decodes :
    (decode [0x48,0x89,0x9d,0x00,0xff,0xff,0xff,
      0x48,0x8b,0x9d,0x00,0xff,0xff,0xff,
      0x48,0x89,0xec,0x5d,0xc3] 4096 256).isSome = true := by decide

theorem frame_oob_refused :
    decode storageControl 4096 0 = none := by decide

theorem positive_frame_refused :
    decode [0x48,0x89,0x5d,0x08,0x48,0x89,0xec,0x5d,0xc3] 4096 32 = none := by decide

theorem unaligned_frame_refused :
    decode [0x48,0x89,0x5d,0xf9,0x48,0x89,0xec,0x5d,0xc3] 4096 32 = none := by decide

theorem frame_register_clobber_refused :
    decode [0x48,0x8b,0x6d,0xf8,0x48,0x89,0xec,0x5d,0xc3] 4096 32 = none := by decide

theorem extended_register_frame_decodes :
    (decode [0x4c,0x89,0x75,0xf8,0x4c,0x8b,0x75,0xf8,
      0x48,0x89,0xec,0x5d,0xc3] 4096 8).isSome = true := by decide

theorem wrong_frame_base_refused :
    decode [0x49,0x89,0x5d,0xf8,0x48,0x89,0xec,0x5d,0xc3] 4096 8 = none := by decide

theorem narrow_frame_refused :
    decode [0x40,0x89,0x5d,0xf8,0x48,0x89,0xec,0x5d,0xc3] 4096 8 = none := by decide

theorem storage_control_forward :
    (decode storageControl 4096 8).map forward = some true := by decide

theorem self_loop_not_forward :
    forward [⟨0,5,.jump 0⟩,⟨5,10,.ret⟩] = false := by decide

#print axioms apply_preserves_protected
#print axioms execute_preserves_protected
#print axioms step_details
#print axioms step_preserves_protected
#print axioms trace_preserves_protected
#print axioms decoded_trace_preserves_protected
#print axioms fetch_address
#print axioms step_increases_or_returns
#print axioms step_increases
#print axioms step_nondecreasing
#print axioms trace_nondecreasing
#print axioms trace_running_start
#print axioms path_same_pc
#print axioms cutpoint_unique
#print axioms execute_sound
#print axioms track_sound
#print axioms track_edge
#print axioms runTo_sound
#print axioms runTo_arrived
#print axioms runTerminal_sound
#print axioms runTerminal_returned
#print axioms terminal_stuck
#print axioms decoded_details
#print axioms decoded_allowed
#print axioms storage_control_decodes
#print axioms frame32_control_decodes
#print axioms frame_oob_refused
#print axioms positive_frame_refused
#print axioms unaligned_frame_refused
#print axioms frame_register_clobber_refused
#print axioms extended_register_frame_decodes
#print axioms wrong_frame_base_refused
#print axioms narrow_frame_refused
#print axioms storage_control_forward
#print axioms self_loop_not_forward
end Vva.LowerParamDecode
