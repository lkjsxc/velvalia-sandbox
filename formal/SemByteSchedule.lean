import SemByteDecode
import SemByteIR

/-! Symbolic native storage, finite guard reflection, and the universal local
lemmas over actual decoded nodes: the checked ADD/JNO normal continuation in
the actual destination register, the separate cold-arm trap handoff, the
physical three-instruction epilogue and body-frame preservation. -/
namespace Vva.SemByte

theorem fetch_some {code : Code} {pc : Nat} {n : Node} (h : fetch code pc = some n) :
    n.addr = pc ∧ n ∈ code := by
  unfold fetch at h
  have := List.find?_some h
  exact ⟨by simpa using this, List.mem_of_find?_eq_some h⟩

theorem step_some {image : Image} {code : Code} {m : Machine} {n : Node}
    (run : m.stopped = none) (h : fetch code m.pc = some n) :
    step image code m = some (exec image m n) := by
  simp [step, run, h]

/-! ## Arithmetic correspondence (scoped reuse of `LowerArith`) -/

theorem checked_add_i64 (x y : Word) :
    Vva.LowerArith.nativeChecked true .add x y =
      Vva.IRStep.checkedWord .i64 .add x y :=
  Vva.LowerArith.native_checked_correct true .add x y

theorem overflow_iff (x y : Word) :
    (Vva.LowerArith.add64 x y).flags.overflow = true ↔
      Vva.IRStep.checkedWord .i64 .add x y = none := by
  rw [← checked_add_i64]
  simp only [Vva.LowerArith.nativeChecked, if_true]
  cases (Vva.LowerArith.add64 x y).flags.overflow <;> simp

theorem checked_some {x y result : Word}
    (h : Vva.IRStep.checkedWord .i64 .add x y = some result) :
    (Vva.LowerArith.add64 x y).flags.overflow = false ∧ result = x + y := by
  rw [← checked_add_i64] at h
  simp only [Vva.LowerArith.nativeChecked, if_true] at h
  cases ho : (Vva.LowerArith.add64 x y).flags.overflow <;> simp [ho] at h
  exact ⟨rfl, h.symm⟩

theorem fits_checked (ρ : Inputs) (l r : Expr) (h : fitsAdd ρ l r = true) :
    Vva.IRStep.checkedWord .i64 .add (evalExpr ρ l) (evalExpr ρ r) =
      some (evalExpr ρ l + evalExpr ρ r) := by
  unfold fitsAdd at h
  have := Vva.LowerArith.signed_add_result (evalExpr ρ l) (evalExpr ρ r)
  simp only [Vva.LowerArith.add64] at this
  simp only [IRStep.checkedWord, IRStep.mathArith, IRStep.wordInt,
    show (IRStep.Ty.i64 == IRStep.Ty.i64) = true from rfl, if_true]
  rw [if_pos h, this]

theorem fails_checked (ρ : Inputs) (l r : Expr) (h : fitsAdd ρ l r = false) :
    Vva.IRStep.checkedWord .i64 .add (evalExpr ρ l) (evalExpr ρ r) = none := by
  unfold fitsAdd at h
  simp [IRStep.checkedWord, IRStep.mathArith, IRStep.wordInt, h]

/-! ## Symbolic native state -/

structure Sym where
  pc : Nat
  regs : Reg → Expr
  cells : Nat → Expr

def upd {α β : Type} [DecidableEq α] (f : α → β) (a : α) (b : β) : α → β :=
  fun x => if x = a then b else f x

def Sym.init (image : Image) : Sym :=
  ⟨image.base, fun r => .input (.reg r), fun d => .input (.frame d)⟩

def snapshot (frame : Frame) (initial : Machine) : Inputs
  | .reg register => initial.regs register
  | .frame distance =>
      if SlotOK frame.extent distance then
        load64 initial.memory (frame.base - distance)
      else 0

structure FrameOK (frame : Frame) (ρ : Inputs) : Prop where
  rbp : ρ (.reg rbp) = BitVec.ofNat 64 frame.base
  space : frame.extent ≤ frame.base
  bound : frame.base + 16 < 2^64

structure Rel (frame : Frame) (ρ : Inputs) (mem0 : Memory) (sym : Sym) (m : Machine) : Prop where
  running : m.stopped = none
  pc : m.pc = sym.pc
  regs : ∀ r, m.regs r = evalExpr ρ (sym.regs r)
  cells : ∀ d, SlotOK frame.extent d → load64 m.memory (frame.base - d) = evalExpr ρ (sym.cells d)
  outside : ∀ j, ¬ InLocalFrame frame j → m.memory j = mem0 j

def isInput (sym : Sym) (r : Reg) : Bool := sym.regs r == .input (.reg r)

theorem input_value {frame ρ mem0 sym m r} (rel : Rel frame ρ mem0 sym m)
    (h : isInput sym r = true) : m.regs r = ρ (.reg r) := by
  have e : sym.regs r = .input (.reg r) := beq_iff_eq.mp h
  rw [rel.regs, e]; rfl

theorem sub_toNat {base d : Nat} (hd : d ≤ base) (hb : base < 2^64) :
    (BitVec.ofNat 64 base - BitVec.ofNat 64 d).toNat = base - d := by
  rw [BitVec.toNat_sub, BitVec.toNat_ofNat, BitVec.toNat_ofNat]
  rw [Nat.mod_eq_of_lt hb, Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt hd hb)]
  omega

theorem frame_addr {frame ρ mem0 sym m d} (ok : FrameOK frame ρ) (rel : Rel frame ρ mem0 sym m)
    (base : isInput sym rbp = true) (slot : SlotOK frame.extent d) :
    frameAddr m d = frame.base - d := by
  unfold frameAddr
  rw [input_value rel base, ok.rbp]
  exact sub_toNat (Nat.le_trans slot.2.1 ok.space) (by have := ok.bound; omega)

theorem rel_init (frame : Frame) (image : Image) (initial : Machine)
    (pc : initial.pc = image.base) (run : initial.stopped = none) :
    Rel frame (snapshot frame initial) initial.memory (Sym.init image) initial :=
  ⟨run, pc, fun _ => rfl, fun d slot => by simp [Sym.init, evalExpr, snapshot, slot], fun _ _ => rfl⟩

/-! ## Symbolic straight-line steps -/

def symStep (image : Image) (n : Node) (sym : Sym) : Option Sym :=
  match n.op with
  | .movRR d s => some ⟨n.next, upd sym.regs d (sym.regs s), sym.cells⟩
  | .movImm d w => some ⟨n.next, upd sym.regs d (.literal w), sym.cells⟩
  | .store d s =>
    if isInput sym rbp ∧ SlotOK image.frameBytes d then
      some ⟨n.next, sym.regs, upd sym.cells d (sym.regs s)⟩
    else none
  | .load r d =>
    if isInput sym rbp ∧ SlotOK image.frameBytes d then
      some ⟨n.next, upd sym.regs r (sym.cells d), sym.cells⟩
    else none
  | .nop => some { sym with pc := n.next }
  | .jmp t => if t = image.trap then none else some { sym with pc := t }
  | _ => none

theorem setReg_same (regs : Reg → Word) (r : Reg) (w : Word) : setReg regs r w r = w := by
  simp [setReg]

theorem setReg_other {regs : Reg → Word} {r x : Reg} (h : x ≠ r) (w : Word) :
    setReg regs r w x = regs x := by
  simp [setReg, h]

theorem setReg_eval {ρ : Inputs} {regs : Reg → Word} {sregs : Reg → Expr}
    (h : ∀ r, regs r = evalExpr ρ (sregs r)) (d : Reg) (e : Expr) (w : Word)
    (hw : w = evalExpr ρ e) :
    ∀ r, setReg regs d w r = evalExpr ρ (upd sregs d e r) := by
  intro r
  by_cases same : r = d
  · subst same; simp [setReg, upd, hw]
  · simp [setReg, upd, same, h r]

theorem symStep_sound {image : Image} {code : Code} {frame : Frame} {ρ : Inputs} {mem0 : Memory}
    {sym sym' : Sym} {m : Machine} {n : Node}
    (ok : FrameOK frame ρ) (extent : frame.extent = image.frameBytes)
    (rel : Rel frame ρ mem0 sym m) (fetched : fetch code m.pc = some n)
    (h : symStep image n sym = some sym') :
    step image code m = some (exec image m n) ∧ Rel frame ρ mem0 sym' (exec image m n) := by
  refine ⟨step_some rel.running fetched, ?_⟩
  unfold symStep at h
  cases hop : n.op <;> simp only [hop, reduceCtorEq] at h
  case movRR d s =>
    cases h
    simp only [exec, hop]
    exact ⟨rel.running, rfl, setReg_eval rel.regs d _ _ (rel.regs s), rel.cells, rel.outside⟩
  case movImm d w =>
    cases h
    simp only [exec, hop]
    exact ⟨rel.running, rfl, setReg_eval rel.regs d _ _ rfl, rel.cells, rel.outside⟩
  case store d s =>
    split at h
    · rename_i cond
      cases h
      have slot : SlotOK frame.extent d := extent ▸ cond.2
      have addr := frame_addr ok rel cond.1 slot
      simp only [exec, hop, addr]
      refine ⟨rel.running, rfl, rel.regs, ?_, ?_⟩
      · intro d' slot'
        by_cases same : d' = d
        · subst same; simp [upd, store_load_same, rel.regs s]
        · rw [store_load_other _ _ _ _ (slots_apart ok.space slot slot' (Ne.symm same))]
          simp [upd, same, rel.cells d' slot']
      · intro j outside
        show store64 m.memory (frame.base - d) (m.regs s) j = mem0 j
        have away : j < frame.base - frame.extent ∨ frame.base ≤ j := by
          exact outside_cases outside
        rw [store_outside m.memory (frame.base - d) j (m.regs s) (slot_in_frame ok.space slot away)]
        exact rel.outside j outside
    · contradiction
  case load r d =>
    split at h
    · rename_i cond
      cases h
      have slot : SlotOK frame.extent d := extent ▸ cond.2
      have addr := frame_addr ok rel cond.1 slot
      simp only [exec, hop, addr]
      exact ⟨rel.running, rfl, setReg_eval rel.regs r _ _ (rel.cells d slot), rel.cells, rel.outside⟩
    · contradiction
  case nop =>
    cases h
    simpa [exec, hop] using (⟨rel.running, rfl, rel.regs, rel.cells, rel.outside⟩ :
      Rel frame ρ mem0 { sym with pc := n.next } { m with pc := n.next })
  case jmp t =>
    split at h
    · contradiction
    · rename_i notTrap
      cases h
      simpa [exec, hop, notTrap] using (⟨rel.running, rfl, rel.regs, rel.cells, rel.outside⟩ :
        Rel frame ρ mem0 { sym with pc := t } { m with pc := t })

def runTo (image : Image) (code : Code) : Nat → Nat → Sym → Option Sym
  | 0, target, sym => if sym.pc = target then some sym else none
  | fuel + 1, target, sym =>
    if sym.pc = target then some sym
    else match fetch code sym.pc with
      | none => none
      | some n => (symStep image n sym).bind (runTo image code fuel target)

theorem runTo_sound {image : Image} {code : Code} {frame : Frame} {ρ : Inputs} {mem0 : Memory}
    (ok : FrameOK frame ρ) (extent : frame.extent = image.frameBytes) :
    ∀ {fuel target sym sym' m}, Rel frame ρ mem0 sym m →
      runTo image code fuel target sym = some sym' →
      sym'.pc = target ∧ ∃ m', Trace image code m m' ∧ Rel frame ρ mem0 sym' m'
  | 0, target, sym, sym', m, rel, h => by
    simp only [runTo] at h
    split at h
    · cases h; exact ⟨by assumption, m, .refl _, rel⟩
    · contradiction
  | fuel + 1, target, sym, sym', m, rel, h => by
    simp only [runTo] at h
    split at h
    · cases h; exact ⟨by assumption, m, .refl _, rel⟩
    · split at h
      · contradiction
      · rename_i n fetched
        cases hs : symStep image n sym with
        | none => simp [hs] at h
        | some mid =>
          simp only [hs, Option.some_bind] at h
          have fetched' : fetch code m.pc = some n := by rw [rel.pc]; exact fetched
          obtain ⟨stepped, rel'⟩ := symStep_sound ok extent rel fetched' hs
          obtain ⟨pc, m', trace, rel''⟩ := runTo_sound ok extent rel' h
          exact ⟨pc, m', .cons stepped trace, rel''⟩

/-! ## Guard regions -/

structure GuardRegion where
  addPC : Nat
  jnoPC : Nat
  coldPC : Nat
  resume : Nat
  trapJmpPC : Nat
  dest : Reg
  site : Site
  deriving DecidableEq, Repr

def checkGuard (image : Image) (code : Code) (g : GuardRegion) : Bool :=
  match fetch code g.addPC, fetch code g.jnoPC, fetch code g.coldPC, fetch code g.trapJmpPC with
  | some a, some j, some c1, some t =>
    a.op == .add g.dest rcx && a.next == g.jnoPC &&
    j.op == .jcc .no g.resume && j.next == g.coldPC &&
    c1.op == .movImm r14 (BitVec.ofNat 64 g.site.line) &&
    t.op == .jmp image.trap &&
    (match fetch code c1.next with
     | some c2 =>
       c2.op == .movImm r15 (BitVec.ofNat 64 g.site.file) &&
       (match fetch code c2.next with
        | some c3 => c3.op == .movImm rax 1 && c3.next == g.trapJmpPC
        | none => false)
     | none => false)
  | _, _, _, _ => false

/-- Exact ADD/JNO adjacency (no intervening flag writer), the external jump
target, and the cold-arm immediates and destinations. -/
def GuardShape (image : Image) (code : Code) (g : GuardRegion) : Prop :=
  ∃ a j c1 c2 c3 t,
    fetch code g.addPC = some a ∧ a.op = .add g.dest rcx ∧ a.next = g.jnoPC ∧
    fetch code g.jnoPC = some j ∧ j.op = .jcc .no g.resume ∧ j.next = g.coldPC ∧
    fetch code g.coldPC = some c1 ∧ c1.op = .movImm r14 (BitVec.ofNat 64 g.site.line) ∧
    fetch code c1.next = some c2 ∧ c2.op = .movImm r15 (BitVec.ofNat 64 g.site.file) ∧
    fetch code c2.next = some c3 ∧ c3.op = .movImm rax 1 ∧ c3.next = g.trapJmpPC ∧
    fetch code g.trapJmpPC = some t ∧ t.op = .jmp image.trap

theorem guard_shape (image : Image) (code : Code) (g : GuardRegion)
    (_decoded : decode image = some code)
    (accepted : checkGuard image code g = true) :
    GuardShape image code g := by
  unfold checkGuard at accepted
  split at accepted
  · rename_i a j c1 t ha hj hc ht
    simp only [Bool.and_eq_true, beq_iff_eq] at accepted
    obtain ⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, rest⟩ := accepted
    split at rest
    · rename_i c2 hc2
      simp only [Bool.and_eq_true, beq_iff_eq] at rest
      obtain ⟨h7, rest⟩ := rest
      split at rest
      · rename_i c3 hc3
        simp only [Bool.and_eq_true, beq_iff_eq] at rest
        exact ⟨a, j, c1, c2, c3, t, ha, h1, h2, hj, h3, h4, hc, h5, hc2, h7, hc3, rest.1, rest.2, ht, h6⟩
      · contradiction
    · contradiction
  · contradiction

def GuardEntry (g : GuardRegion) (s : Machine) (x y : Word) : Prop :=
  s.stopped = none ∧ s.pc = g.addPC ∧ s.regs g.dest = x ∧ s.regs rcx = y

def NormalGuardExit (g : GuardRegion) (initial final : Machine) (result : Word) : Prop :=
  final.stopped = none ∧ final.pc = g.resume ∧ final.regs g.dest = result ∧
    final.memory = initial.memory ∧ ∀ r, r ≠ g.dest → final.regs r = initial.regs r

def TrapGuardExit (image : Image) (g : GuardRegion) (initial final : Machine) : Prop :=
  final.stopped = some .trapHandoff ∧ final.pc = image.trap ∧ final.regs rax = 1 ∧
    final.regs r14 = BitVec.ofNat 64 g.site.line ∧ final.regs r15 = BitVec.ofNat 64 g.site.file ∧
    final.memory = initial.memory ∧
    ∀ r, r ≠ g.dest → r ≠ rax → r ≠ r14 → r ≠ r15 → final.regs r = initial.regs r

theorem guard_normal (image : Image) (code : Code) (g : GuardRegion)
    (decoded : decode image = some code)
    (accepted : checkGuard image code g = true)
    (initial : Machine) (x y result : Word)
    (entry : GuardEntry g initial x y)
    (fits : Vva.IRStep.checkedWord .i64 .add x y = some result) :
    ∃ final,
      Vva.LowerMachine.Trace (step image code) initial final ∧
      NormalGuardExit g initial final result := by
  obtain ⟨a, j, _, _, _, _, ha, aop, anext, hj, jop, _, _⟩ := guard_shape image code g decoded accepted
  obtain ⟨run, pc, hx, hy⟩ := entry
  obtain ⟨noOverflow, value⟩ := checked_some fits
  let m1 := exec image initial a
  have s1 : step image code initial = some m1 := step_some run (by rw [pc]; exact ha)
  have m1run : m1.stopped = none := by simp [m1, exec, aop, run]
  have m1pc : m1.pc = g.jnoPC := by simp [m1, exec, aop, anext]
  have s2 : step image code m1 = some (exec image m1 j) := step_some m1run (by rw [m1pc]; exact hj)
  refine ⟨exec image m1 j, .cons s1 (.cons s2 (.refl _)), ?_⟩
  simp only [m1, exec, aop, jop, Cond.holds, hx, hy, noOverflow, Bool.not_false, if_true]
  refine ⟨run, rfl, by simp [setReg, value, Vva.LowerArith.add64], rfl, ?_⟩
  intro r hr
  simp [setReg, hr]

theorem guard_trap (image : Image) (code : Code) (g : GuardRegion)
    (decoded : decode image = some code)
    (accepted : checkGuard image code g = true)
    (initial : Machine) (x y : Word)
    (entry : GuardEntry g initial x y)
    (overflow : Vva.IRStep.checkedWord .i64 .add x y = none) :
    ∃ final,
      Vva.LowerMachine.Trace (step image code) initial final ∧
      TrapGuardExit image g initial final := by
  obtain ⟨a, j, c1, c2, c3, t, ha, aop, anext, hj, jop, jnext, hc1, c1op, hc2, c2op, hc3, c3op,
    c3next, ht, top⟩ := guard_shape image code g decoded accepted
  obtain ⟨run, pc, hx, hy⟩ := entry
  have isOverflow := (overflow_iff x y).mpr overflow
  let m1 := exec image initial a
  have s1 : step image code initial = some m1 := step_some run (by rw [pc]; exact ha)
  have m1run : m1.stopped = none := by simp [m1, exec, aop, run]
  have m1pc : m1.pc = g.jnoPC := by simp [m1, exec, aop, anext]
  let m2 := exec image m1 j
  have s2 : step image code m1 = some m2 := step_some m1run (by rw [m1pc]; exact hj)
  have m2run : m2.stopped = none := by simp [m2, exec, jop, m1run]
  have m2pc : m2.pc = g.coldPC := by
    simp [m2, m1, exec, jop, aop, Cond.holds, hx, hy, isOverflow, jnext]
  let m3 := exec image m2 c1
  have s3 : step image code m2 = some m3 := step_some m2run (by rw [m2pc]; exact hc1)
  have m3run : m3.stopped = none := by simp [m3, exec, c1op, m2run]
  have m3pc : m3.pc = c1.next := by simp [m3, exec, c1op]
  let m4 := exec image m3 c2
  have s4 : step image code m3 = some m4 := step_some m3run (by rw [m3pc]; exact hc2)
  have m4run : m4.stopped = none := by simp [m4, exec, c2op, m3run]
  have m4pc : m4.pc = c2.next := by simp [m4, exec, c2op]
  let m5 := exec image m4 c3
  have s5 : step image code m4 = some m5 := step_some m4run (by rw [m4pc]; exact hc3)
  have m5run : m5.stopped = none := by simp [m5, exec, c3op, m4run]
  have m5pc : m5.pc = g.trapJmpPC := by simp [m5, exec, c3op, c3next]
  have s6 : step image code m5 = some (exec image m5 t) := step_some m5run (by rw [m5pc]; exact ht)
  refine ⟨exec image m5 t, .cons s1 (.cons s2 (.cons s3 (.cons s4 (.cons s5 (.cons s6 (.refl _)))))), ?_⟩
  simp only [m5, m4, m3, m2, m1, exec, top, c3op, c2op, c1op, jop, aop, if_true]
  refine ⟨rfl, rfl, by simp [setReg], by simp [setReg, rax, r14, r15], by simp [setReg, rax, r14, r15],
    rfl, ?_⟩
  intro r h1 h2 h3 h4
  simp [setReg, h1, h2, h3, h4]

/-! ## The physical epilogue -/

def exactEpilogue (image : Image) (code : Code) : Bool := epilogueExact image code

def EpilogueEntry (frame : Frame) (image : Image) (s : Machine) : Prop :=
  s.stopped = none ∧ s.pc = epilogueAddr image ∧ s.regs rbp = BitVec.ofNat 64 frame.base ∧
    load64 s.memory frame.base = frame.callerBP ∧
    load64 s.memory (frame.base + 8) = frame.returnPC ∧ frame.base + 16 < 2^64

def EpilogueEffect (frame : Frame) (initial final : Machine) : Prop :=
  final.stopped = some .returned ∧ final.pc = frame.returnPC.toNat ∧
    final.regs rbp = frame.callerBP ∧ final.regs rsp = BitVec.ofNat 64 (frame.base + 16) ∧
    final.memory = initial.memory ∧ ∀ r, r ≠ rsp → r ≠ rbp → final.regs r = initial.regs r

theorem epilogue_return (image : Image) (code : Code) (frame : Frame)
    (_decoded : decode image = some code)
    (epilogue : exactEpilogue image code = true)
    (initial : Machine)
    (ready : EpilogueEntry frame image initial) :
    ∃ final,
      Vva.LowerMachine.Trace (step image code) initial final ∧
      EpilogueEffect frame initial final := by
  unfold exactEpilogue epilogueExact at epilogue
  dsimp only at epilogue
  split at epilogue
  · rename_i mv p r hm hp hr
    simp only [Bool.and_eq_true, beq_iff_eq] at epilogue
    obtain ⟨⟨⟨⟨⟨mop, mnext⟩, pop⟩, pnext⟩, rop⟩, _⟩ := epilogue
    obtain ⟨run, pc, hrbp, caller, ret, bound⟩ := ready
    have baseLt : frame.base < 2^64 := by omega
    have eight : (8 : Word).toNat = 8 := by decide
    have t0 : (BitVec.ofNat 64 frame.base).toNat = frame.base := by
      rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt baseLt]
    have t8 : (BitVec.ofNat 64 frame.base + 8).toNat = frame.base + 8 := by
      rw [BitVec.toNat_add, t0, eight]; omega
    have w16 : BitVec.ofNat 64 frame.base + 8 + 8 = BitVec.ofNat 64 (frame.base + 16) := by
      apply BitVec.eq_of_toNat_eq
      rw [BitVec.toNat_add, t8, eight, BitVec.toNat_ofNat]
    have ne : rbp ≠ rsp := by decide
    let e := epilogueAddr image
    let M1 : Machine := { initial with
      pc := e + 3, regs := setReg initial.regs rsp (BitVec.ofNat 64 frame.base) }
    let M2 : Machine := { M1 with
      pc := e + 4, regs := setReg (setReg M1.regs rbp frame.callerBP) rsp (BitVec.ofNat 64 frame.base + 8) }
    let M3 : Machine := { M2 with
      pc := frame.returnPC.toNat, regs := setReg M2.regs rsp (BitVec.ofNat 64 frame.base + 8 + 8),
      stopped := some .returned }
    have s1 : step image code initial = some M1 := by
      rw [step_some run (by rw [pc]; exact hm)]
      unfold exec; rw [mop]; simp only [mnext, hrbp, M1, e]
    have s2 : step image code M1 = some M2 := by
      rw [step_some (m := M1) (by exact run) (by exact hp)]
      unfold exec; rw [pop]
      simp only [pnext, M2, M1, e, setReg_same, t0, caller]
    have s3 : step image code M2 = some M3 := by
      rw [step_some (m := M2) (by exact run) (by exact hr)]
      unfold exec; rw [rop]
      simp only [M3, M2, M1, setReg_same, t8, ret]
    refine ⟨M3, .cons s1 (.cons s2 (.cons s3 (.refl _))), rfl, rfl, ?_, ?_, rfl, ?_⟩
    · simp only [M3, M2, setReg_other ne, setReg_same]
    · simp only [M3, setReg_same, w16]
    · intro x h1 h2
      simp only [M3, M2, M1, setReg_other h1, setReg_other h2]
  · contradiction

/-! ## Forward control and running-state uniqueness -/

theorem step_forward {image : Image} {code : Code} (wf : CodeWellFormed image code)
    {m m' : Machine} (h : step image code m = some m') (run' : m'.stopped = none) :
    m.pc < m'.pc := by
  obtain ⟨_, forward, _, targets, jccTrap, _, _⟩ := wf
  unfold step at h
  split at h
  · contradiction
  · cases hf : fetch code m.pc with
    | none => simp [hf] at h
    | some n =>
      simp only [hf, Option.map_some', Option.some.injEq] at h
      subst h
      obtain ⟨addr, member⟩ := fetch_some hf
      have lt := forward n member
      rw [addr] at lt
      unfold exec at run' ⊢
      cases hop : n.op <;> simp only [hop] at run' ⊢ <;> try exact lt
      case jcc cc t =>
        have notTrap := jccTrap n member cc t hop
        have := (targets n member t (by simp [target?, hop]) notTrap).1
        rw [addr] at this
        split <;> assumption
      case jmp t =>
        split at run'
        · simp at run'
        · rename_i notTrap
          simp only [notTrap, if_false]
          have := (targets n member t (by simp [target?, hop]) notTrap).1
          rwa [addr] at this
      case ret => simp at run'

theorem trace_forward {image : Image} {code : Code} (wf : CodeWellFormed image code) :
    ∀ {a b : Machine}, Trace image code a b → b.stopped = none → a = b ∨ a.pc < b.pc := by
  intro a b t run
  induction t with
  | refl => exact Or.inl rfl
  | @cons s t u e tail ih =>
    rcases ih run with same | lt
    · subst same; exact Or.inr (step_forward wf e run)
    · have tRun : t.stopped = none := by
        cases ht : t.stopped with
        | none => rfl
        | some _ =>
          have stuck : step image code t = none := by simp [step, ht]
          have := trace_from_stuck stuck tail
          subst this; rw [ht] at run; contradiction
      exact Or.inr (Nat.lt_trans (step_forward wf e tRun) lt)

theorem running_unique {image : Image} {code : Code} (wf : CodeWellFormed image code)
    {s a b : Machine} (ta : Trace image code s a) (tb : Trace image code s b)
    (ra : a.stopped = none) (rb : b.stopped = none) (pc : a.pc = b.pc) : a = b := by
  rcases trace_split ta tb with x | x
  · rcases trace_forward wf x rb with e | lt
    · exact e
    · exact absurd lt (by rw [pc]; exact Nat.lt_irrefl _)
  · rcases trace_forward wf x ra with e | lt
    · exact e.symm
    · exact absurd lt (by rw [pc]; exact Nat.lt_irrefl _)

end Vva.SemByte
