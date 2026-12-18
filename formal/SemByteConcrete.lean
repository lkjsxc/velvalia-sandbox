import SemByteBindings

/-! Concrete execution helpers for the fixed control bundles: a fueled run of
the decoded machine, the independently computed source exit for concrete
inputs, Boolean checks of the entry premise and terminal observations, and
general entry satisfiability. Every Boolean check is connected to its
propositional meaning by a proved lemma; no control relies on an unconnected
Boolean. -/
namespace Vva.SemByte

open Vva.LowerArith (Flags)
open Vva.Evidence (ProofEvidence)

/-! ## Concrete machine runs -/

def run (image : Image) (code : Code) : Nat → Machine → Machine
  | 0, m => m
  | n + 1, m =>
    match step image code m with
    | some m' => run image code n m'
    | none => m

theorem run_trace (image : Image) (code : Code) :
    ∀ n m, Vva.LowerMachine.Trace (step image code) m (run image code n m)
  | 0, m => .refl m
  | n + 1, m => by
    simp only [run]
    split
    · rename_i m' h; exact .cons h (run_trace image code n m')
    · exact .refl m

def terminalB (m : Machine) : Bool :=
  m.stopped == some .returned || m.stopped == some .trapHandoff

theorem terminal_of_B {m : Machine} (h : terminalB m = true) : Terminal m := by
  unfold terminalB at h
  simp only [Bool.or_eq_true, beq_iff_eq] at h
  exact h

/-! ## Independent concrete source exit -/

def holdsB (ρ : Inputs) (gs : List Guard) : Bool := gs.all fun g => fitsAdd ρ g.left g.right == g.fits

theorem holds_of_B {ρ : Inputs} {gs : List Guard} (h : holdsB ρ gs = true) : PathHolds ρ gs := by
  intro g mem
  exact beq_iff_eq.mp (List.all_eq_true.mp h g mem)

def leafExit (f : Function) (ρ : Inputs) (q : GuardedCut) : Option SourceExit :=
  match q.kind with
  | .running => none
  | .trap => (f.sites[q.pc]?).map .overflow
  | .returned e => some (.returned (evalExpr ρ e))

def sourceExit (f : Function) (ρ : Inputs) : Option SourceExit :=
  ((terminalPaths f).find? (fun q => holdsB ρ q.guards)).bind (leafExit f ρ)

theorem sourceExit_sound (f : Function) (args : Fin f.params → Word) (ρ : Inputs)
    (agree : ArgsAgree f args ρ) {e : SourceExit} (h : sourceExit f ρ = some e) :
    IRExecution f args e := by
  unfold sourceExit at h
  cases hq : (terminalPaths f).find? (fun q => holdsB ρ q.guards) with
  | none => simp [hq] at h
  | some q =>
    rw [hq] at h
    change leafExit f ρ q = some e at h
    have found := List.find?_some hq
    have holds := holds_of_B found
    have member := (List.mem_filter.mp (List.mem_of_find?_eq_some hq)).1
    have reach := cut_sound member args ρ agree holds
    unfold IRReachCut at reach
    unfold leafExit at h
    split at h
    · contradiction
    · rename_i hk
      cases hs : f.sites[q.pc]? with
      | none => simp [hs] at h
      | some site =>
        simp only [hs, Option.map_some', Option.some.injEq] at h
        subst h
        refine ⟨_, _, reach, ?_, q.pc, ?_, hs⟩
        · simp [GuardedCut.state, mkConcrete, hk, outcomeOf]
        · simp [cutTarget, hk]
    · rename_i v hk
      simp only [Option.some.injEq] at h
      subst h
      refine ⟨_, _, reach, ?_⟩
      simp [TerminalExit, GuardedCut.state, mkConcrete, hk, outcomeOf]

/-! ## Terminal observations -/

/-- Every register, PC and status conjunct of `NormalABI` (outside-frame
preservation is the universal theorem's business). -/
def normalB (frame : Frame) (initial final : Machine) (value : Word) : Bool :=
  final.stopped == some .returned && final.pc == frame.returnPC.toNat && final.regs rax == value &&
  final.regs rbp == frame.callerBP && final.regs rsp == BitVec.ofNat 64 (frame.base + 16) &&
  final.regs rbx == initial.regs rbx && final.regs r14 == initial.regs r14 &&
  final.regs r15 == initial.regs r15 && final.regs r12 == initial.regs r12 &&
  final.regs r13 == initial.regs r13

def trapB (frame : Frame) (image : Image) (site : Site) (initial final : Machine) : Bool :=
  let _ := frame
  final.stopped == some .trapHandoff && final.pc == image.trap && final.regs rax == 1 &&
  final.regs r14 == BitVec.ofNat 64 site.line && final.regs r15 == BitVec.ofNat 64 site.file &&
  final.regs rbp == initial.regs rbp && final.regs rsp == initial.regs rsp &&
  final.regs r12 == initial.regs r12 && final.regs r13 == initial.regs r13

def exitB (frame : Frame) (image : Image) (exit : SourceExit) (initial final : Machine) : Bool :=
  match exit with
  | .returned v => normalB frame initial final v
  | .overflow site => trapB frame image site initial final

theorem not_exit_of_B {frame image exit initial final}
    (h : exitB frame image exit initial final = false) : ¬ ExitMatch frame image exit initial final := by
  intro m
  cases exit with
  | returned v =>
    obtain ⟨a, b, c, d, e, f, g, i, j, k, _⟩ := m
    simp [exitB, normalB, a, b, c, d, e, f, g, i, j, k] at h
  | overflow site =>
    obtain ⟨a, b, c, d, e, f, g, i, j, _⟩ := m
    simp [exitB, trapB, a, b, c, d, e, f, g, i, j] at h

/-! ## Entry premise -/

def entryB (frame : Frame) (image : Image) (initial : Machine) : Bool :=
  initial.pc == image.base && initial.stopped == none && frame.extent == image.frameBytes &&
  initial.regs rbp == BitVec.ofNat 64 frame.base &&
  initial.regs rsp == BitVec.ofNat 64 (frame.base - frame.extent) &&
  frame.extent % 16 == 0 && frame.base % 16 == 0 && decide (frame.extent ≤ frame.base) &&
  decide (frame.base + 16 < 2^64) && decide (frame.stackFloor ≤ frame.base - frame.extent) &&
  load64 initial.memory frame.base == frame.callerBP &&
  load64 initial.memory (frame.base + 8) == frame.returnPC &&
  initial.regs r12 == frame.context && initial.regs r13 == BitVec.ofNat 64 frame.stackFloor

def regArgs (f : Function) (initial : Machine) : Fin f.params → Word :=
  fun i => initial.regs (abiReg i.val)

theorem entry_of_B {frame image initial} (f : Function) (h : entryB frame image initial = true) :
    Entry frame image f (regArgs f initial) initial := by
  simp only [entryB, Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at h
  obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨pc, run⟩, ext⟩, bp⟩, sp⟩, a1⟩, a2⟩, space⟩, bound⟩, floor⟩, cbp⟩, rpc⟩, ctx⟩, sf⟩ := h
  exact ⟨pc, run, ext, bp, sp, ⟨Nat.eq_of_beq_eq_true (by simpa using a1), Nat.eq_of_beq_eq_true (by simpa using a2)⟩,
    space, bound, floor, cbp, rpc, ctx, sf, fun _ => rfl⟩

/-! ## Concrete refusal and agreement -/

def refutesB (rows : List String) (functionId : Nat) (image : Image) (frame : Frame)
    (initial : Machine) (fuel : Nat) : Bool :=
  match decodeFunction rows functionId, decode image with
  | some f, some code =>
    entryB frame image initial &&
    match sourceExit f (snapshot frame initial) with
    | some e => terminalB (run image code fuel initial) &&
        !exitB frame image e initial (run image code fuel initial)
    | none => false
  | _, _ => false

/-- A concrete decoded wrong terminal trace refuses every plan. -/
theorem refutes_sound {rows functionId image frame initial fuel}
    (h : refutesB rows functionId image frame initial fuel = true) :
    ∀ plan, validateIR rows functionId image plan = false := by
  unfold refutesB at h
  split at h
  · rename_i f code hf hc
    simp only [Bool.and_eq_true] at h
    obtain ⟨entry, rest⟩ := h
    split at rest
    · rename_i e he
      simp only [Bool.and_eq_true, Bool.not_eq_true'] at rest
      have en := entry_of_B f entry
      exact counterexample_refuses rows functionId image f code hf hc (regArgs f initial) frame initial
        (run image code fuel initial) e en (sourceExit_sound f _ _ (entry_args en) he)
        (run_trace image code fuel initial) (terminal_of_B rest.1) (not_exit_of_B rest.2)
    · contradiction
  · contradiction

def agreesB (rows : List String) (functionId : Nat) (image : Image) (frame : Frame)
    (initial : Machine) (fuel : Nat) (expected : SourceExit) : Bool :=
  match decodeFunction rows functionId, decode image with
  | some f, some code =>
    entryB frame image initial && sourceExit f (snapshot frame initial) == some expected &&
      terminalB (run image code fuel initial) && exitB frame image expected initial (run image code fuel initial)
  | _, _ => false

/-- A finite control: the source exit is `expected`, and an actual decoded
machine trace reaches a terminal whose observed registers match it. -/
theorem agrees_sound {rows functionId image frame initial fuel expected}
    (h : agreesB rows functionId image frame initial fuel expected = true) :
    ∃ f code, decodeFunction rows functionId = some f ∧ decode image = some code ∧
      IRExecution f (regArgs f initial) expected ∧
      Vva.LowerMachine.Trace (step image code) initial (run image code fuel initial) ∧
      Terminal (run image code fuel initial) ∧
      exitB frame image expected initial (run image code fuel initial) = true := by
  unfold agreesB at h
  split at h
  · rename_i f code hf hc
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨⟨⟨entry, src⟩, term⟩, ok⟩ := h
    exact ⟨f, code, hf, hc, sourceExit_sound f _ _ (entry_args (entry_of_B f entry)) src,
      run_trace image code fuel initial, terminal_of_B term, ok⟩
  · contradiction

/-! ## Concrete initial states -/

def zeroFlags : Flags := ⟨false, false, none⟩

def regIndex (r : Reg) : Option Nat := (List.range 6).find? (fun k => abiReg k == r)

def mkMemory (frame : Frame) (cells : List (Nat × Word)) : Memory :=
  cells.foldl (fun mem (d, w) => store64 mem (frame.base - d) w)
    (store64 (store64 (fun _ => 0) frame.base frame.callerBP) (frame.base + 8) frame.returnPC)

def mkRegs (frame : Frame) (args : List Word) (saved : List (Reg × Word)) (r : Reg) : Word :=
  if r = rbp then BitVec.ofNat 64 frame.base
  else if r = rsp then BitVec.ofNat 64 (frame.base - frame.extent)
  else if r = r12 then frame.context
  else if r = r13 then BitVec.ofNat 64 frame.stackFloor
  else match regIndex r with
    | some k => args.getD k 0
    | none => ((saved.find? (fun p => p.1 == r)).map Prod.snd).getD 0

def mkMachine (image : Image) (frame : Frame) (args : List Word) (saved : List (Reg × Word))
    (cells : List (Nat × Word)) : Machine :=
  ⟨image.base, mkRegs frame args saved, mkMemory frame cells, zeroFlags, none⟩

/-- A frame with nonzero caller, return and context words. -/
def stdFrame (image : Image) : Frame :=
  ⟨2^32, image.frameBytes, 0x7ffe00001230, 0x401234, 0x5a5a5a5a, 2^20⟩

/-! ## Entry satisfiability for every argument assignment -/

theorem abi_index : ∀ k, k < 6 → regIndex (abiReg k) = some k := by decide

theorem abi_unprotected : ∀ k, k < 6 →
    abiReg k ≠ rbp ∧ abiReg k ≠ rsp ∧ abiReg k ≠ r12 ∧ abiReg k ≠ r13 := by decide

def satRegs (base extent : Nat) (f : Function) (args : Fin f.params → Word) (r : Reg) : Word :=
  if r = rbp then BitVec.ofNat 64 base
  else if r = rsp then BitVec.ofNat 64 (base - extent)
  else if r = r12 then 0
  else if r = r13 then 0
  else match regIndex r with
    | some k => if h : k < f.params then args ⟨k, h⟩ else 0
    | none => 0

theorem zero_load (a : Nat) : load64 (fun _ => 0) a = 0 := by
  simp [load64]

/-- The entry premise is satisfiable for every argument assignment, so no
positive result is vacuous through a contradictory `Entry`. -/
theorem entry_satisfiable (image : Image) (f : Function) (h16 : image.frameBytes % 16 = 0)
    (small : image.frameBytes ≤ 2^32) (hp : f.params ≤ 6) (args : Fin f.params → Word) :
    ∃ frame initial, Entry frame image f args initial := by
  refine ⟨⟨2^33, image.frameBytes, 0, 0, 0, 0⟩,
    ⟨image.base, satRegs (2^33) image.frameBytes f args, fun _ => 0, zeroFlags, none⟩,
    rfl, rfl, rfl, by simp [satRegs], ?_, ⟨h16, by show (2^33 : Nat) % 16 = 0; decide⟩,
    by show image.frameBytes ≤ 2^33; omega, by show (2^33 : Nat) + 16 < 2^64; decide,
    by show 0 ≤ 2^33 - image.frameBytes; omega,
    zero_load _, zero_load _, ?_, ?_, ?_⟩
  · simp [satRegs, show rsp ≠ rbp by decide]
  · simp [satRegs, show r12 ≠ rbp by decide, show r12 ≠ rsp by decide]
  · simp [satRegs, show r13 ≠ rbp by decide, show r13 ≠ rsp by decide, show r13 ≠ r12 by decide]
  · intro i
    have lt : i.val < 6 := Nat.lt_of_lt_of_le i.isLt hp
    obtain ⟨a, b, c, d⟩ := abi_unprotected i.val lt
    simp only [satRegs, if_neg a, if_neg b, if_neg c, if_neg d, abi_index i.val lt, dif_pos i.isLt]

theorem u32_lt (b0 b1 b2 b3 : Byte) : u32 b0 b1 b2 b3 < 2^32 := by
  unfold u32
  have h0 := b0.isLt; have h1 := b1.isLt; have h2 := b2.isLt; have h3 := b3.isLt
  simp only [BitVec.toNat] at *
  omega

/-- Every accepted binding's image admits an entry for every argument. -/
theorem bound_entry_satisfiable {expected quoted packet b}
    (hb : bindPacket expected quoted packet = some b) :
    ∀ f, decodeFunction b.rows b.functionId = some f →
      ∀ args : Fin f.params → Word, ∃ frame initial, Entry frame b.image f args initial := by
  intro f hf args
  have bd := bind_packet_sound expected quoted packet b hb
  obtain ⟨f', hf', sup, _⟩ := bd.census
  rw [bd.rows, bd.functionId, hf'] at hf
  have same := Option.some.inj hf
  subst same
  have hp : f'.params ≤ 6 := by
    unfold Supported supportedB at sup
    simp only [Bool.and_eq_true, decide_eq_true_eq] at sup
    exact sup.1.1.1.2
  obtain ⟨_, _, ext, _, h16, _⟩ := bd.frame
  have small : b.image.frameBytes ≤ 2^32 := by
    rw [← ext]; unfold prologueExtent u32At; exact Nat.le_of_lt (u32_lt _ _ _ _)
  exact entry_satisfiable b.image f' h16 small hp args

def EntrySatisfiable (b : Binding) : Prop :=
  ∀ f, decodeFunction b.rows b.functionId = some f →
    ∀ args : Fin f.params → Word, ∃ frame initial, Entry frame b.image f args initial

/-- Typed bound universal evidence plus model-entry satisfiability. -/
def BoundPositive (expected : Selection) (quoted : QuotedArtifacts) (packet : List Byte) : Prop :=
  ∃ b, bindPacket expected quoted packet = some b ∧
    ProofEvidence (semByteObligation expected quoted b) ∧ EntrySatisfiable b

theorem bound_positive {expected quoted packet}
    (h : checkPacket expected quoted packet = .accepted) : BoundPositive expected quoted packet := by
  obtain ⟨b, hb, ev⟩ := check_packet_accepted h
  exact ⟨b, hb, ev, bound_entry_satisfiable hb⟩

theorem refuse_of_decode_none {rows functionId image} (h : decode image = none) :
    ∀ plan, validateIR rows functionId image plan = false := by
  intro plan
  unfold validateIR
  split
  · rename_i hc; rw [h] at hc; contradiction
  · rfl

end Vva.SemByte
