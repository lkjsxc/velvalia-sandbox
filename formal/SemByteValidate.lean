import SemByteSchedule

/-! Complete source/native validation and the universal selected-program
theorems. The validator walks the independently derived source cut census in
order, symbolically executes the actual decoded native code between proposed
cut positions, checks every reached addition's exact ADD/JNO/cold-arm guard and
operands, every required live scalar, normal return restoration and the
physical epilogue. Plans are proposals only: no Boolean success, expression
equality, range assumption or proof-kind tag in a plan is authoritative. -/
namespace Vva.SemByte

inductive CutPosition where
  | body (address : Nat)
  | trap (address : Nat)
  | returned
  deriving DecidableEq, Repr

structure BoundCut where
  cutId : Nat
  position : CutPosition
  locations : List (Option Loc)
  deriving DecidableEq, Repr

structure Plan where
  cuts : List BoundCut
  guards : List GuardRegion
  deriving DecidableEq, Repr

def AtCut (cut : BoundCut) (state : Machine) : Prop :=
  match cut.position with
  | .body address => state.stopped = none ∧ state.pc = address
  | .trap address => state.stopped = some .trapHandoff ∧ state.pc = address
  | .returned => state.stopped = some .returned

def cutFor (plan : Plan) (q : GuardedCut) : Option BoundCut :=
  plan.cuts.find? (fun c => c.cutId == q.cutId)

def locValue (s : Machine) : Loc → Word
  | .reg r => s.regs r
  | .frame d => load64 s.memory ((s.regs rbp).toNat - d)

/-- Scalars needed by the remaining reached prefix before redefinition or
consumption. Terminal leaves have no live continuation. -/
def liveSet (f : Function) (q : GuardedCut) : List Nat :=
  match q.kind with
  | .running => LowerParamIR.liveAt f.program q.pc
  | _ => []

def CutStorage (f : Function) (rho : Inputs) (q : GuardedCut) (c : BoundCut) (s : Machine) : Prop :=
  ∀ i ∈ liveSet f q, ∀ v, get q.slots i = some v →
    ∃ loc, c.locations[i]? = some (some loc) ∧ locValue s loc = evalExpr rho v.2

/-! ## Entry and terminal contracts -/

def abiReg (i : Nat) : Reg := LowerDecode.register (([7,6,2,1,8,9][i]?).getD 0)

/-- After successful stack guard and frame setup, before callee-save stores
and parameter transfers. No arithmetic range or success assumption; incoming
RBX/R14/R15, flags and local-frame bytes are arbitrary. -/
structure Entry (frame : Frame) (image : Image) (f : Function) (args : Fin f.params → Word)
    (initial : Machine) : Prop where
  pc : initial.pc = image.base
  running : initial.stopped = none
  extent : frame.extent = image.frameBytes
  rbp : initial.regs rbp = BitVec.ofNat 64 frame.base
  rsp : initial.regs rsp = BitVec.ofNat 64 (frame.base - frame.extent)
  aligned : frame.extent % 16 = 0 ∧ frame.base % 16 = 0
  space : frame.extent ≤ frame.base
  bound : frame.base + 16 < 2^64
  floor : frame.stackFloor ≤ frame.base - frame.extent
  callerBP : load64 initial.memory frame.base = frame.callerBP
  returnPC : load64 initial.memory (frame.base + 8) = frame.returnPC
  context : initial.regs r12 = frame.context
  stackFloor : initial.regs r13 = BitVec.ofNat 64 frame.stackFloor
  args : ∀ i : Fin f.params, initial.regs (abiReg i.val) = args i

def OutsidePreserved (frame : Frame) (initial final : Machine) : Prop :=
  ∀ j, ¬ InLocalFrame frame j → final.memory j = initial.memory j

def NormalABI (frame : Frame) (initial final : Machine) (value : Word) : Prop :=
  final.stopped = some .returned ∧ final.pc = frame.returnPC.toNat ∧ final.regs rax = value ∧
  final.regs rbp = frame.callerBP ∧ final.regs rsp = BitVec.ofNat 64 (frame.base + 16) ∧
  final.regs rbx = initial.regs rbx ∧ final.regs r14 = initial.regs r14 ∧
  final.regs r15 = initial.regs r15 ∧ final.regs r12 = initial.regs r12 ∧
  final.regs r13 = initial.regs r13 ∧ OutsidePreserved frame initial final

/-- Overflow handoff: no normal-return restoration claim. -/
def TrapABI (frame : Frame) (image : Image) (site : Site) (initial final : Machine) : Prop :=
  final.stopped = some .trapHandoff ∧ final.pc = image.trap ∧ final.regs rax = 1 ∧
  final.regs r14 = BitVec.ofNat 64 site.line ∧ final.regs r15 = BitVec.ofNat 64 site.file ∧
  final.regs rbp = initial.regs rbp ∧ final.regs rsp = initial.regs rsp ∧
  final.regs r12 = initial.regs r12 ∧ final.regs r13 = initial.regs r13 ∧
  OutsidePreserved frame initial final

def ExitMatch (frame : Frame) (image : Image) (exit : SourceExit) (initial final : Machine) : Prop :=
  match exit with
  | .returned value => NormalABI frame initial final value
  | .overflow site => TrapABI frame image site initial final

def RefinesTerminal (frame : Frame) (image : Image) (f : Function) (args : Fin f.params → Word)
    (initial final : Machine) : Prop :=
  ∃ exit, IRExecution f args exit ∧ ExitMatch frame image exit initial final

/-! ## The validator -/

def symLoc (sym : Sym) : Loc → Expr
  | .reg r => sym.regs r
  | .frame d => sym.cells d

def liveOK (f : Function) (q : GuardedCut) (c : BoundCut) (sym : Sym) : Bool :=
  (liveSet f q).all fun i =>
    match get q.slots i with
    | none => true
    | some v =>
      match c.locations[i]? with
      | some (some loc) => symLoc sym loc == v.2
      | _ => false

def locsOK (image : Image) (c : BoundCut) : Bool :=
  c.locations.all fun l =>
    match l with
    | some (.frame d) => decide (SlotOK image.frameBytes d)
    | _ => true

def protectedInputs (sym : Sym) : Bool :=
  isInput sym rsp && isInput sym rbp && isInput sym r12 && isInput sym r13

structure Pending where
  pre : Sym
  region : GuardRegion
  guards : List Guard
  left : Expr
  right : Expr

structure VState where
  nat : Sym
  guards : List Guard
  pending : Option Pending
  regions : List GuardRegion

def fuelOf (code : Code) : Nat := code.length + 1

def checkCut (f : Function) (image : Image) (code : Code) (st : VState) (q : GuardedCut)
    (c : BoundCut) : Option VState :=
  if c.cutId = q.cutId ∧ c.locations.length = q.slots.length ∧ locsOK image c = true then
    match q.kind, c.position with
    | .running, .body addr =>
      if q.guards = st.guards then do
        let n ← runTo image code (fuelOf code) addr st.nat
        if liveOK f q c n ∧ isInput n rbp then some ⟨n, q.guards, none, st.regions⟩ else none
      else
        match st.regions, q.guards.getLast? with
        | g :: rest, some gd =>
          if q.guards = st.guards ++ [⟨gd.left, gd.right, true⟩] then do
            let n1 ← runTo image code (fuelOf code) g.addPC st.nat
            if checkGuard image code g ∧ n1.regs g.dest = gd.left ∧ n1.regs rcx = gd.right ∧
                protectedInputs n1 ∧ protectedReg g.dest = false then do
              let n2 : Sym := ⟨g.resume, upd n1.regs g.dest (.add64 gd.left gd.right), n1.cells⟩
              let n3 ← runTo image code (fuelOf code) addr n2
              if liveOK f q c n3 ∧ isInput n3 rbp then
                some ⟨n3, q.guards, some ⟨n1, g, st.guards, gd.left, gd.right⟩, rest⟩
              else none
            else none
          else none
        | _, _ => none
    | .trap, .trap addr =>
      match st.pending with
      | some p =>
        if addr = image.trap ∧ q.guards = p.guards ++ [⟨p.left, p.right, false⟩] ∧
            f.sites[q.pc]? = some p.region.site then
          some { st with pending := none }
        else none
      | none => none
    | .returned e, .returned =>
      if q.guards = st.guards then do
        let n ← runTo image code (fuelOf code) (epilogueAddr image) st.nat
        if n.regs rax = e ∧ isInput n rbx ∧ isInput n r14 ∧ isInput n r15 ∧ protectedInputs n ∧
            exactEpilogue image code then
          some { st with nat := n, pending := none }
        else none
      else none
    | _, _ => none
  else none

def checkAll (f : Function) (image : Image) (code : Code) : VState → List GuardedCut → List BoundCut → Bool
  | st, [], [] => st.regions.isEmpty
  | st, q :: qs, c :: cs =>
    match checkCut f image code st q c with
    | some st' => checkAll f image code st' qs cs
    | none => false
  | _, _, _ => false

def idsOK (plan : Plan) : Bool := plan.cuts.map BoundCut.cutId == List.range plan.cuts.length

def validateIR (rows : List String) (functionId : Nat) (image : Image) (plan : Plan) : Bool :=
  match decodeFunction rows functionId, decode image with
  | some f, some code =>
    supportedB f && idsOK plan &&
      checkAll f image code ⟨Sym.init image, [], none, plan.guards⟩ (sourceCuts f) plan.cuts
  | _, _ => false

/-! ## Soundness -/

def LeafOK (frame : Frame) (image : Image) (f : Function) (q : GuardedCut) (ρ : Inputs)
    (initial final : Machine) : Prop :=
  match q.kind with
  | .running => True
  | .trap => ∃ site, f.sites[q.pc]? = some site ∧ TrapABI frame image site initial final
  | .returned e => NormalABI frame initial final (evalExpr ρ e)

def CutOK (f : Function) (image : Image) (code : Code) (q : GuardedCut) (c : BoundCut) : Prop :=
  ∀ frame args initial, Entry frame image f args initial →
    PathHolds (snapshot frame initial) q.guards →
    ∃ final, Trace image code initial final ∧ AtCut c final ∧
      CutStorage f (snapshot frame initial) q c final ∧
      LeafOK frame image f q (snapshot frame initial) initial final

def Reaches (f : Function) (image : Image) (code : Code) (sym : Sym) (guards : List Guard) : Prop :=
  ∀ frame args initial, Entry frame image f args initial →
    PathHolds (snapshot frame initial) guards →
    ∃ m, Trace image code initial m ∧ Rel frame (snapshot frame initial) initial.memory sym m

def PendingOK (f : Function) (image : Image) (code : Code) : Option Pending → Prop
  | none => True
  | some p => checkGuard image code p.region = true ∧ p.pre.pc = p.region.addPC ∧
      p.pre.regs p.region.dest = p.left ∧
      p.pre.regs rcx = p.right ∧ protectedInputs p.pre = true ∧ protectedReg p.region.dest = false ∧
      Reaches f image code p.pre p.guards

def StInv (f : Function) (image : Image) (code : Code) (st : VState) : Prop :=
  Reaches f image code st.nat st.guards ∧ PendingOK f image code st.pending

theorem entry_frame {frame image f args initial} (e : Entry frame image f args initial) :
    FrameOK frame (snapshot frame initial) := ⟨e.rbp, e.space, e.bound⟩

theorem entry_args {frame image f args initial} (e : Entry frame image f args initial) :
    ArgsAgree f args (snapshot frame initial) := fun i => e.args i

theorem input_entry {frame image f args initial sym m r} (_e : Entry frame image f args initial)
    (rel : Rel frame (snapshot frame initial) initial.memory sym m) (h : isInput sym r = true) :
    m.regs r = initial.regs r := input_value rel h

theorem protected_entry {frame image f args initial sym m} (e : Entry frame image f args initial)
    (rel : Rel frame (snapshot frame initial) initial.memory sym m) (h : protectedInputs sym = true) :
    m.regs rsp = initial.regs rsp ∧ m.regs rbp = initial.regs rbp ∧
      m.regs r12 = initial.regs r12 ∧ m.regs r13 = initial.regs r13 := by
  simp only [protectedInputs, Bool.and_eq_true] at h
  exact ⟨input_entry e rel h.1.1.1, input_entry e rel h.1.1.2, input_entry e rel h.1.2,
    input_entry e rel h.2⟩

theorem storage_of_live {f q c sym frame image args initial m}
    (e : Entry frame image f args initial)
    (rel : Rel frame (snapshot frame initial) initial.memory sym m)
    (live : liveOK f q c sym = true) (base : isInput sym rbp = true)
    (locs : locsOK image c = true) :
    CutStorage f (snapshot frame initial) q c m := by
  intro i member v read
  have each := List.all_eq_true.mp live i member
  rw [read] at each
  dsimp only at each
  split at each
  · rename_i loc hl
    refine ⟨loc, hl, ?_⟩
    have same : symLoc sym loc = v.2 := beq_iff_eq.mp each
    rw [← same]
    cases loc with
    | reg r => exact rel.regs r
    | frame d =>
      have slotImage : SlotOK image.frameBytes d := by
        have := List.all_eq_true.mp locs (some (.frame d)) (List.mem_of_getElem? hl)
        simpa using this
      have slot : SlotOK frame.extent d := e.extent ▸ slotImage
      simp only [locValue, symLoc]
      rw [input_entry e rel base, e.rbp, BitVec.toNat_ofNat,
        Nat.mod_eq_of_lt (by have := e.bound; omega)]
      exact rel.cells d slot
  · contradiction

theorem protected_ne {d : Reg} (h : protectedReg d = false) :
    rsp ≠ d ∧ rbp ≠ d ∧ r12 ≠ d ∧ r13 ≠ d := by
  revert h; revert d; decide

theorem load64_congr {a b : Memory} {x : Nat} (h : ∀ j, x ≤ j → j < x + 8 → a j = b j) :
    load64 a x = load64 b x := by
  simp only [load64]
  rw [h x (by omega) (by omega), h (x+1) (by omega) (by omega), h (x+2) (by omega) (by omega),
    h (x+3) (by omega) (by omega), h (x+4) (by omega) (by omega), h (x+5) (by omega) (by omega),
    h (x+6) (by omega) (by omega), h (x+7) (by omega) (by omega)]

theorem guard_rel {frame ρ mem0 n1 m1 g final} {l r : Expr}
    (rel : Rel frame ρ mem0 n1 m1)
    (exit : NormalGuardExit g m1 final (evalExpr ρ l + evalExpr ρ r)) :
    Rel frame ρ mem0 ⟨g.resume, upd n1.regs g.dest (.add64 l r), n1.cells⟩ final := by
  obtain ⟨run, pc, dest, mem, others⟩ := exit
  refine ⟨run, pc, ?_, ?_, ?_⟩
  · intro x
    by_cases same : x = g.dest
    · subst same; simp [upd, dest, evalExpr]
    · simp only [upd, same, if_false]; rw [others x same, rel.regs]
  · intro d slot; rw [mem]; exact rel.cells d slot
  · intro j out; rw [mem]; exact rel.outside j out

theorem runTo_pc {image : Image} {code : Code} :
    ∀ {fuel target sym sym'}, runTo image code fuel target sym = some sym' → sym'.pc = target
  | 0, target, sym, sym', h => by
    simp only [runTo] at h
    split at h
    · cases h; assumption
    · contradiction
  | fuel + 1, target, sym, sym', h => by
    simp only [runTo] at h
    split at h
    · cases h; assumption
    · split at h
      · contradiction
      · rename_i n _
        cases hs : symStep image n sym with
        | none => simp [hs] at h
        | some mid => rw [hs] at h; exact runTo_pc h

theorem checkCut_sound {f image code st q c st'} (decoded : decode image = some code)
    (inv : StInv f image code st)
    (h : checkCut f image code st q c = some st') :
    StInv f image code st' ∧ c.cutId = q.cutId ∧ CutOK f image code q c := by
  unfold checkCut at h
  split at h
  case isFalse => contradiction
  rename_i basic
  obtain ⟨sameId, _, locs⟩ := basic
  obtain ⟨reach, pend⟩ := inv
  suffices key : StInv f image code st' ∧ CutOK f image code q c from ⟨key.1, sameId, key.2⟩
  split at h
  · -- running at a body address
    rename_i kind addr hk hp
    split at h
    · -- transfer or entry
      rename_i sameGuards
      cases hn : runTo image code (fuelOf code) addr st.nat with
      | none => simp [hn] at h
      | some n =>
        simp only [hn, Option.bind_eq_bind, Option.some_bind] at h
        split at h
        · rename_i ok
          cases h
          have witness : ∀ frame args initial, Entry frame image f args initial →
              PathHolds (snapshot frame initial) q.guards →
              ∃ m, Trace image code initial m ∧ Rel frame (snapshot frame initial) initial.memory n m := by
            intro frame args initial e holds
            obtain ⟨m, tm, rm⟩ := reach frame args initial e (sameGuards ▸ holds)
            obtain ⟨_, m', tm', rm'⟩ := runTo_sound (entry_frame e) e.extent rm hn
            exact ⟨m', trace_trans tm tm', rm'⟩
          refine ⟨⟨witness, trivial⟩, ?_⟩
          intro frame args initial e holds
          obtain ⟨m, tm, rm⟩ := witness frame args initial e holds
          have pcn := runTo_pc hn
          refine ⟨m, tm, ?_, storage_of_live e rm ok.1 ok.2 locs, ?_⟩
          · simp only [AtCut, hp]; exact ⟨rm.running, rm.pc.trans pcn⟩
          · simp only [LeafOK, hk]
        · contradiction
    · -- addition
      rename_i notSame
      split at h
      · rename_i g rest gd hr hg
        split at h
        · rename_i shape
          cases hn1 : runTo image code (fuelOf code) g.addPC st.nat with
          | none => simp [hn1] at h
          | some n1 =>
            simp only [hn1, Option.bind_eq_bind, Option.some_bind] at h
            split at h
            · rename_i gok
              obtain ⟨gchk, hl, hr', prot, destOK⟩ := gok
              cases hn3 : runTo image code (fuelOf code) addr
                  ⟨g.resume, upd n1.regs g.dest (.add64 gd.left gd.right), n1.cells⟩ with
              | none => simp [hn3] at h
              | some n3 =>
                simp only [hn3, Option.bind_eq_bind, Option.some_bind] at h
                split at h
                · rename_i ok
                  cases h
                  have pre : Reaches f image code n1 st.guards := by
                    intro frame args initial e holds
                    obtain ⟨m, tm, rm⟩ := reach frame args initial e holds
                    obtain ⟨_, m1, tm1, rm1⟩ := runTo_sound (entry_frame e) e.extent rm hn1
                    exact ⟨m1, trace_trans tm tm1, rm1⟩
                  have witness : Reaches f image code n3 q.guards := by
                    intro frame args initial e holds
                    rw [shape] at holds
                    obtain ⟨before, fits⟩ := path_snoc holds
                    obtain ⟨m1, tm1, rm1⟩ := pre frame args initial e before
                    obtain ⟨m2, tm2, ex2⟩ := guard_normal image code g decoded gchk m1 _ _ _
                      ⟨rm1.running, rm1.pc.trans (runTo_pc hn1),
                        (rm1.regs g.dest).trans (by rw [hl]), (rm1.regs rcx).trans (by rw [hr'])⟩
                      (fits_checked _ _ _ fits)
                    have rm2 := guard_rel rm1 ex2
                    obtain ⟨_, m3, tm3, rm3⟩ := runTo_sound (entry_frame e) e.extent rm2 hn3
                    exact ⟨m3, trace_trans tm1 (trace_trans tm2 tm3), rm3⟩
                  refine ⟨⟨witness, gchk, runTo_pc hn1, hl, hr', prot, destOK, pre⟩, ?_⟩
                  intro frame args initial e holds
                  obtain ⟨m, tm, rm⟩ := witness frame args initial e holds
                  refine ⟨m, tm, ?_, storage_of_live e rm ok.1 ok.2 locs, ?_⟩
                  · simp only [AtCut, hp]; exact ⟨rm.running, rm.pc.trans (runTo_pc hn3)⟩
                  · simp only [LeafOK, hk]
                · contradiction
            · contradiction
        · contradiction
      · contradiction
  · rename_i _ addr hk hp
    split at h
    · rename_i p hpend
      split at h
      · rename_i cond
        obtain ⟨atTrap, guardsEq, siteEq⟩ := cond
        cases h
        rw [hpend] at pend
        obtain ⟨gchk, prepc, hl, hr, prot, destOK, pre⟩ := pend
        refine ⟨⟨reach, trivial⟩, ?_⟩
        intro frame args initial e holds
        rw [guardsEq] at holds
        obtain ⟨before, fails⟩ := path_snoc holds
        obtain ⟨m1, tm1, rm1⟩ := pre frame args initial e before
        obtain ⟨final, tf, ex⟩ := guard_trap image code p.region decoded gchk m1 _ _
          ⟨rm1.running, rm1.pc.trans prepc, (rm1.regs _).trans (by rw [hl]),
            (rm1.regs rcx).trans (by rw [hr])⟩ (fails_checked _ _ _ fails)
        obtain ⟨stop, fpc, frax, f14, f15, fmem, others⟩ := ex
        obtain ⟨psp, pbp, p12, p13⟩ := protected_entry e rm1 prot
        obtain ⟨nsp, nbp, n12, n13⟩ := protected_ne destOK
        refine ⟨final, trace_trans tm1 tf, ?_, ?_, ?_⟩
        · simp only [AtCut, hp]; exact ⟨stop, fpc.trans atTrap.symm⟩
        · intro i member; simp [liveSet, hk] at member
        · simp only [LeafOK, hk]
          refine ⟨p.region.site, siteEq, stop, fpc, frax, f14, f15, ?_, ?_, ?_, ?_, ?_⟩
          · rw [others rbp nbp (by decide) (by decide) (by decide)]; exact pbp
          · rw [others rsp nsp (by decide) (by decide) (by decide)]; exact psp
          · rw [others r12 n12 (by decide) (by decide) (by decide)]; exact p12
          · rw [others r13 n13 (by decide) (by decide) (by decide)]; exact p13
          · intro j out; rw [fmem]; exact rm1.outside j out
      · contradiction
    · contradiction
  · rename_i ex hk hp
    split at h
    · rename_i sameGuards
      cases hn : runTo image code (fuelOf code) (epilogueAddr image) st.nat with
      | none => simp [hn] at h
      | some n =>
        simp only [hn, Option.bind_eq_bind, Option.some_bind] at h
        split at h
        · rename_i ok
          obtain ⟨hax, hbx, h14, h15, prot, epi⟩ := ok
          cases h
          refine ⟨⟨?_, trivial⟩, ?_⟩
          · intro frame args initial e holds
            obtain ⟨m, tm, rm⟩ := reach frame args initial e holds
            obtain ⟨_, m', tm', rm'⟩ := runTo_sound (entry_frame e) e.extent rm hn
            exact ⟨m', trace_trans tm tm', rm'⟩
          · intro frame args initial e holds
            obtain ⟨m, tm, rm⟩ := reach frame args initial e (sameGuards ▸ holds)
            obtain ⟨_, m', tm', rm'⟩ := runTo_sound (entry_frame e) e.extent rm hn
            obtain ⟨psp, pbp, p12, p13⟩ := protected_entry e rm' prot
            have callerOK : load64 m'.memory frame.base = frame.callerBP := by
              rw [← e.callerBP]
              exact load64_congr (fun j lo _ => rm'.outside j (by unfold InLocalFrame; omega))
            have returnOK : load64 m'.memory (frame.base + 8) = frame.returnPC := by
              rw [← e.returnPC]
              exact load64_congr (fun j lo _ => rm'.outside j (by unfold InLocalFrame; omega))
            have ready : EpilogueEntry frame image m' :=
              ⟨rm'.running, rm'.pc.trans (runTo_pc hn), pbp.trans e.rbp, callerOK, returnOK, e.bound⟩
            obtain ⟨final, tf, eff⟩ := epilogue_return image code frame decoded epi m' ready
            obtain ⟨stop, fpc, fbp, fsp, fmem, others⟩ := eff
            refine ⟨final, trace_trans tm (trace_trans tm' tf), ?_, ?_, ?_⟩
            · simp only [AtCut, hp]; exact stop
            · intro i member; simp [liveSet, hk] at member
            · simp only [LeafOK, hk]
              refine ⟨stop, fpc, ?_, fbp, fsp, ?_, ?_, ?_, ?_, ?_, ?_⟩
              · rw [others rax (by decide) (by decide), rm'.regs rax, hax]
              · rw [others rbx (by decide) (by decide)]; exact input_entry e rm' hbx
              · rw [others r14 (by decide) (by decide)]; exact input_entry e rm' h14
              · rw [others r15 (by decide) (by decide)]; exact input_entry e rm' h15
              · rw [others r12 (by decide) (by decide)]; exact p12
              · rw [others r13 (by decide) (by decide)]; exact p13
              · intro j out; rw [fmem]; exact rm'.outside j out
        · contradiction
    · contradiction
  · contradiction

theorem checkAll_sound {f image code} (decoded : decode image = some code) :
    ∀ {st qs cs}, StInv f image code st → checkAll f image code st qs cs = true →
      ∀ q ∈ qs, ∃ c ∈ cs, c.cutId = q.cutId ∧ CutOK f image code q c
  | _, [], [], _, _ => by simp
  | _, [], _ :: _, _, h => by simp [checkAll] at h
  | _, _ :: _, [], _, h => by simp [checkAll] at h
  | st, q :: qs, c :: cs, inv, h => by
    simp only [checkAll] at h
    split at h
    · rename_i st' hc
      obtain ⟨inv', sameId, ok⟩ := checkCut_sound decoded inv hc
      intro q' member
      cases List.mem_cons.mp member with
      | inl same => subst same; exact ⟨c, List.mem_cons_self, sameId, ok⟩
      | inr tail =>
        obtain ⟨c', cm, cid, cok⟩ := checkAll_sound decoded inv' h q' tail
        exact ⟨c', List.mem_cons_of_mem _ cm, cid, cok⟩
    · contradiction

theorem init_inv (f : Function) (image : Image) (code : Code) (regions : List GuardRegion) :
    StInv f image code ⟨Sym.init image, [], none, regions⟩ :=
  ⟨fun frame _ initial e _ => ⟨initial, .refl _, rel_init frame image initial e.pc e.running⟩, trivial⟩

theorem find_unique : ∀ {l : List BoundCut}, (l.map BoundCut.cutId).Nodup →
    ∀ {c : BoundCut}, c ∈ l → ∀ {k : Nat}, c.cutId = k → l.find? (fun x => x.cutId == k) = some c
  | [], _, _, member, _, _ => by simp at member
  | x :: xs, nd, c, member, k, hk => by
    simp only [List.map_cons, List.nodup_cons] at nd
    cases List.mem_cons.mp member with
    | inl same => subst same; simp [List.find?_cons, hk]
    | inr tail =>
      have hx : (x.cutId == k) = false := by
        cases h : x.cutId == k with
        | false => rfl
        | true =>
          have : x.cutId = c.cutId := (beq_iff_eq.mp h).trans hk.symm
          exact absurd (this ▸ List.mem_map_of_mem (f := BoundCut.cutId) tail) nd.1
      simp only [List.find?_cons, hx]
      exact find_unique nd.2 tail hk

theorem cut_sound {f : Function} {q : GuardedCut} (member : q ∈ sourceCuts f) : SrcSound f q := by
  unfold sourceCuts at member
  split at member
  · obtain ⟨c, _, same⟩ := List.mem_map.mp member
    exact same ▸ c.property
  · simp at member

theorem range'_lower : ∀ {s n m : Nat}, m ∈ List.range' s n → s ≤ m
  | _, 0, _, h => by simp [List.range'] at h
  | s, n + 1, m, h => by
    simp only [List.range', List.mem_cons] at h
    cases h with
    | inl e => exact Nat.le_of_eq e.symm
    | inr t => exact Nat.le_of_succ_le (range'_lower t)

theorem range'_nodup : ∀ (s n : Nat), (List.range' s n).Nodup
  | _, 0 => List.nodup_nil
  | s, n + 1 => by
    simp only [List.range']
    exact List.nodup_cons.mpr ⟨fun h => Nat.lt_irrefl s (range'_lower h), range'_nodup (s + 1) n⟩

/-- Constructive replacement for the library's `List.nodup_range`. -/
theorem range_nodup (n : Nat) : (List.range n).Nodup := by
  rw [List.range_eq_range']; exact range'_nodup 0 n

theorem accepted_parts {rows : List String} {functionId : Nat} {image : Image} {plan : Plan}
    (accepted : validateIR rows functionId image plan = true) :
    ∃ f code, decodeFunction rows functionId = some f ∧ decode image = some code ∧ Supported f ∧
      ∀ q ∈ sourceCuts f, ∃ c, cutFor plan q = some c ∧ CutOK f image code q c := by
  unfold validateIR at accepted
  split at accepted
  · rename_i f code hf hc
    simp only [Bool.and_eq_true] at accepted
    obtain ⟨⟨supported, ids⟩, all⟩ := accepted
    have nd : (plan.cuts.map BoundCut.cutId).Nodup := by
      have := beq_iff_eq.mp ids
      rw [this]; exact range_nodup _
    refine ⟨f, code, hf, hc, supported, ?_⟩
    intro q member
    obtain ⟨c, cm, cid, ok⟩ := checkAll_sound hc (init_inv f image code plan.guards) all q member
    exact ⟨c, find_unique nd cm cid, ok⟩
  · contradiction

theorem every_cutpoint
    (rows : List String) (functionId : Nat) (image : Image) (plan : Plan)
    (accepted : validateIR rows functionId image plan = true) :
    ∃ f code,
      decodeFunction rows functionId = some f ∧
      decode image = some code ∧
      ∀ (args : Fin f.params → Word) (frame : Frame) (initial : Machine),
        Entry frame image f args initial →
        ∀ q ∈ sourceCuts f,
          PathHolds (snapshot frame initial) q.guards →
          ∃ c final,
            cutFor plan q = some c ∧
            IRReachCut f args (snapshot frame initial) q ∧
            Vva.LowerMachine.Trace (step image code) initial final ∧
            AtCut c final ∧
            CutStorage f (snapshot frame initial) q c final := by
  obtain ⟨f, code, hf, hc, _, cuts⟩ := accepted_parts accepted
  refine ⟨f, code, hf, hc, ?_⟩
  intro args frame initial e q member holds
  obtain ⟨c, hcut, ok⟩ := cuts q member
  obtain ⟨final, tf, at_, storage, _⟩ := ok frame args initial e holds
  exact ⟨c, final, hcut, cut_sound member args _ (entry_args e) holds, tf, at_, storage⟩

theorem same_at_cut {image code} (wf : CodeWellFormed image code) {c : BoundCut} {s a b : Machine}
    (ta : Trace image code s a) (tb : Trace image code s b) (ha : AtCut c a) (hb : AtCut c b) :
    a = b := by
  unfold AtCut at ha hb
  split at ha
  · rename_i addr hp
    simp only [hp] at hb
    exact running_unique wf ta tb ha.1 hb.1 (ha.2.trans hb.2.symm)
  · rename_i addr hp
    simp only [hp] at hb
    exact terminal_unique' ta tb (Or.inr ha.1) (Or.inr hb.1)
  · rename_i hp
    simp only [hp] at hb
    exact terminal_unique' ta tb (Or.inl ha) (Or.inl hb)

theorem every_execution_at_cut
    (rows : List String) (functionId : Nat) (image : Image) (plan : Plan)
    (accepted : validateIR rows functionId image plan = true) :
    ∃ f code,
      decodeFunction rows functionId = some f ∧
      decode image = some code ∧
      ∀ (args : Fin f.params → Word) (frame : Frame)
        (initial observed : Machine),
        Entry frame image f args initial →
        ∀ q ∈ sourceCuts f, ∀ c,
          cutFor plan q = some c →
          PathHolds (snapshot frame initial) q.guards →
          Vva.LowerMachine.Trace (step image code) initial observed →
          AtCut c observed →
          CutStorage f (snapshot frame initial) q c observed := by
  obtain ⟨f, code, hf, hc, _, cuts⟩ := accepted_parts accepted
  have wf := (decode_sound image code hc).2
  refine ⟨f, code, hf, hc, ?_⟩
  intro args frame initial observed e q member c hcut holds path at_
  obtain ⟨c', hcut', ok⟩ := cuts q member
  rw [hcut] at hcut'
  cases hcut'
  obtain ⟨final, tf, atf, storage, _⟩ := ok frame args initial e holds
  rw [same_at_cut wf path tf at_ atf]
  exact storage

theorem leaf_terminal {f : Function} {frame image q ρ initial final}
    (leaf : q.isLeaf = true) (ok : LeafOK frame image f q ρ initial final) : Terminal final := by
  unfold LeafOK at ok
  split at ok
  · rename_i hk; simp [GuardedCut.isLeaf, hk] at leaf
  · obtain ⟨_, _, stop, _⟩ := ok; exact Or.inr stop
  · exact Or.inl ok.1

theorem leaf_refines {f : Function} {frame image q ρ initial final args}
    (leaf : q.isLeaf = true) (agree : ArgsAgree f args ρ) (holds : PathHolds ρ q.guards)
    (sound : SrcSound f q) (ok : LeafOK frame image f q ρ initial final) :
    RefinesTerminal frame image f args initial final := by
  have reach := sound args ρ agree holds
  unfold IRReachCut at reach
  unfold LeafOK at ok
  split at ok
  · rename_i hk; simp [GuardedCut.isLeaf, hk] at leaf
  · rename_i hk
    obtain ⟨site, hsite, abi⟩ := ok
    refine ⟨.overflow site, ⟨_, _, reach, ?_, q.pc, ?_, hsite⟩, abi⟩
    · simp [GuardedCut.state, mkConcrete, hk, outcomeOf]
    · simp [cutTarget, hk]
  · rename_i e hk
    refine ⟨.returned (evalExpr ρ e), ⟨_, _, reach, ?_⟩, ok⟩
    simp [TerminalExit, GuardedCut.state, mkConcrete, hk, outcomeOf]

theorem selected_refinement
    (rows : List String) (functionId : Nat) (image : Image) (plan : Plan)
    (accepted : validateIR rows functionId image plan = true) :
    ∃ f code,
      decodeFunction rows functionId = some f ∧
      decode image = some code ∧
      ∀ (args : Fin f.params → Word) (frame : Frame) (initial : Machine),
        Entry frame image f args initial →
        ∃ final,
          Vva.LowerMachine.Trace (step image code) initial final ∧
          Terminal final ∧
          RefinesTerminal frame image f args initial final := by
  obtain ⟨f, code, hf, hc, supported, cuts⟩ := accepted_parts accepted
  refine ⟨f, code, hf, hc, ?_⟩
  intro args frame initial e
  obtain ⟨leaf, lm, holds, _⟩ := ir_paths_cover f supported (snapshot frame initial)
  have lm' := List.mem_filter.mp lm
  obtain ⟨c, _, ok⟩ := cuts leaf lm'.1
  obtain ⟨final, tf, _, _, lok⟩ := ok frame args initial e holds
  exact ⟨final, tf, leaf_terminal lm'.2 lok,
    leaf_refines lm'.2 (entry_args e) holds (cut_sound lm'.1) lok⟩

theorem every_terminal_execution
    (rows : List String) (functionId : Nat) (image : Image) (plan : Plan)
    (accepted : validateIR rows functionId image plan = true) :
    ∃ f code,
      decodeFunction rows functionId = some f ∧
      decode image = some code ∧
      ∀ (args : Fin f.params → Word) (frame : Frame)
        (initial observed : Machine),
        Entry frame image f args initial →
        Vva.LowerMachine.Trace (step image code) initial observed →
        Terminal observed →
        RefinesTerminal frame image f args initial observed := by
  obtain ⟨f, code, hf, hc, all⟩ := selected_refinement rows functionId image plan accepted
  refine ⟨f, code, hf, hc, ?_⟩
  intro args frame initial observed e path terminal
  obtain ⟨final, tf, tfinal, refines⟩ := all args frame initial e
  rw [terminal_unique' path tf terminal tfinal]
  exact refines

theorem accepted_supported {rows functionId image plan f}
    (accepted : validateIR rows functionId image plan = true)
    (ir : decodeFunction rows functionId = some f) : Supported f := by
  obtain ⟨f', _, hf, _, supported, _⟩ := accepted_parts accepted
  rw [ir] at hf; cases hf; exact supported

theorem normal_return
    (rows : List String) (functionId : Nat) (image : Image) (plan : Plan)
    (f : Function) (code : Code)
    (ir : decodeFunction rows functionId = some f)
    (bytes : decode image = some code)
    (accepted : validateIR rows functionId image plan = true)
    (args : Fin f.params → Word) (frame : Frame)
    (initial : Machine) (value : Word)
    (entry : Entry frame image f args initial)
    (source : IRExecution f args (.returned value)) :
    ∃ final,
      Vva.LowerMachine.Trace (step image code) initial final ∧
      NormalABI frame initial final value := by
  have supported := accepted_supported accepted ir
  obtain ⟨f', code', hf, hc, all⟩ := selected_refinement rows functionId image plan accepted
  rw [ir] at hf; cases hf
  rw [bytes] at hc; cases hc
  obtain ⟨final, tf, _, exit, ex, mt⟩ := all args frame initial entry
  have := ir_outcome_unique f supported args exit (.returned value) ex source
  subst this
  exact ⟨final, tf, mt⟩

theorem overflow_handoff
    (rows : List String) (functionId : Nat) (image : Image) (plan : Plan)
    (f : Function) (code : Code)
    (ir : decodeFunction rows functionId = some f)
    (bytes : decode image = some code)
    (accepted : validateIR rows functionId image plan = true)
    (args : Fin f.params → Word) (frame : Frame)
    (initial : Machine) (site : Site)
    (entry : Entry frame image f args initial)
    (source : IRExecution f args (.overflow site)) :
    ∃ final,
      Vva.LowerMachine.Trace (step image code) initial final ∧
      TrapABI frame image site initial final := by
  have supported := accepted_supported accepted ir
  obtain ⟨f', code', hf, hc, all⟩ := selected_refinement rows functionId image plan accepted
  rw [ir] at hf; cases hf
  rw [bytes] at hc; cases hc
  obtain ⟨final, tf, _, exit, ex, mt⟩ := all args frame initial entry
  have := ir_outcome_unique f supported args exit (.overflow site) ex source
  subst this
  exact ⟨final, tf, mt⟩

theorem counterexample_refuses
    (rows : List String) (functionId : Nat) (image : Image)
    (f : Function) (code : Code)
    (ir : decodeFunction rows functionId = some f)
    (bytes : decode image = some code)
    (args : Fin f.params → Word) (frame : Frame)
    (initial observed : Machine) (expected : SourceExit)
    (entry : Entry frame image f args initial)
    (source : IRExecution f args expected)
    (path : Vva.LowerMachine.Trace (step image code) initial observed)
    (terminal : Terminal observed)
    (wrong : ¬ ExitMatch frame image expected initial observed) :
    ∀ plan, validateIR rows functionId image plan = false := by
  intro plan
  cases hv : validateIR rows functionId image plan with
  | false => rfl
  | true =>
    exfalso
    have supported := accepted_supported hv ir
    obtain ⟨f', code', hf, hc, all⟩ := every_terminal_execution rows functionId image plan hv
    rw [ir] at hf; cases hf
    rw [bytes] at hc; cases hc
    obtain ⟨exit, ex, mt⟩ := all args frame initial observed entry path terminal
    have := ir_outcome_unique f supported args exit expected ex source
    subst this
    exact wrong mt

/-! ## Body-frame preservation before the epilogue -/

def frameAccessOK (image : Image) : Op → Bool
  | .store d _ | .load _ d => decide (SlotOK image.frameBytes d)
  | _ => true

def bodyWritesAllowed (image : Image) (code : Code) : Bool :=
  code.all fun n => decide (epilogueAddr image ≤ n.addr) ||
    ((writes n.op).all (fun r => !protectedReg r) && frameAccessOK image n.op)

structure FrameEntry (frame : Frame) (image : Image) (initial : Machine) : Prop where
  rbp : initial.regs rbp = BitVec.ofNat 64 frame.base
  extent : frame.extent = image.frameBytes
  space : frame.extent ≤ frame.base
  bound : frame.base + 16 < 2^64

/-- Actual machine steps taken before the first epilogue instruction. -/
inductive BodyTrace (image : Image) (code : Code) : Machine → Machine → Prop where
  | refl (s : Machine) : BodyTrace image code s s
  | cons {s t u : Machine} : step image code s = some t → s.pc < epilogueAddr image →
      BodyTrace image code t u → BodyTrace image code s u

def BodyFrame (frame : Frame) (initial final : Machine) : Prop :=
  final.regs rsp = initial.regs rsp ∧ final.regs rbp = initial.regs rbp ∧
  final.regs r12 = initial.regs r12 ∧ final.regs r13 = initial.regs r13 ∧
  OutsidePreserved frame initial final

theorem body_step {image code frame initial s t} (allowed : bodyWritesAllowed image code = true)
    (entry : FrameEntry frame image initial) (inv : BodyFrame frame initial s)
    (h : step image code s = some t) (before : s.pc < epilogueAddr image) :
    BodyFrame frame initial t := by
  cases hs : s.stopped with
  | some _ => simp [step, hs] at h
  | none =>
  cases hf : fetch code s.pc with
  | none => simp [step, hs, hf] at h
  | some n =>
  rw [step_some hs hf] at h
  obtain rfl := Option.some.inj h
  obtain ⟨addr, member⟩ := fetch_some hf
  have ok := List.all_eq_true.mp allowed n member
  simp only [Bool.or_eq_true, decide_eq_true_eq] at ok
  rcases ok with late | rest
  · exact absurd before (by omega)
  simp only [Bool.and_eq_true, List.all_eq_true] at rest
  obtain ⟨regsOK, access⟩ := rest
  obtain ⟨isp, ibp, i12, i13, iout⟩ := inv
  have keep : ∀ d, d ∈ writes n.op → ∀ w,
      BodyFrame frame initial { s with pc := n.next, regs := setReg s.regs d w } := by
    intro d hd w
    have pd : protectedReg d = false := by simpa using regsOK d hd
    obtain ⟨a, b, c, e⟩ := protected_ne pd
    exact ⟨(setReg_other a w).trans isp, (setReg_other b w).trans ibp,
      (setReg_other c w).trans i12, (setReg_other e w).trans i13, iout⟩
  have same : ∀ m : Machine, m.regs = s.regs → m.memory = s.memory →
      BodyFrame frame initial m := by
    intro m hr hm
    exact ⟨hr ▸ isp, hr ▸ ibp, hr ▸ i12, hr ▸ i13, fun j out => hm ▸ iout j out⟩
  have w1 : ∀ d, writes n.op = [d] → d ∈ writes n.op := fun d h => h ▸ List.mem_singleton_self d
  cases hop : n.op with
  | movRR d r => rw [exec, hop]; exact keep d (w1 d (by rw [hop]; rfl)) _
  | movImm d w => rw [exec, hop]; exact keep d (w1 d (by rw [hop]; rfl)) _
  | load d x => rw [exec, hop]; exact keep d (w1 d (by rw [hop]; rfl)) _
  | add d r =>
    rw [exec, hop]
    have := keep d (w1 d (by rw [hop]; rfl)) (Vva.LowerArith.add64 (s.regs d) (s.regs r)).low
    exact ⟨this.1, this.2.1, this.2.2.1, this.2.2.2.1, this.2.2.2.2⟩
  | sub d r =>
    rw [exec, hop]
    have := keep d (w1 d (by rw [hop]; rfl)) (Vva.LowerArith.sub64 (s.regs d) (s.regs r)).low
    exact ⟨this.1, this.2.1, this.2.2.1, this.2.2.2.1, this.2.2.2.2⟩
  | test a b => rw [exec, hop]; exact same _ rfl rfl
  | jcc cc x => rw [exec, hop]; exact same _ rfl rfl
  | jmp x => rw [exec, hop]; dsimp only; split <;> exact same _ rfl rfl
  | nop => rw [exec, hop]; exact same _ rfl rfl
  | movRspRbp =>
    have := regsOK rsp (by rw [hop]; exact List.mem_singleton_self _); simp [protectedReg] at this
  | popRbp =>
    have := regsOK rsp (by rw [hop]; exact List.mem_cons_of_mem _ (List.mem_singleton_self _)); simp [protectedReg] at this
  | ret =>
    have := regsOK rsp (by rw [hop]; exact List.mem_singleton_self _); simp [protectedReg] at this
  | store d r =>
    rw [exec, hop]
    refine ⟨isp, ibp, i12, i13, ?_⟩
    intro j out
    have slot : SlotOK frame.extent d := by
      rw [entry.extent]; simpa [frameAccessOK, hop] using access
    have addrEq : frameAddr s d = frame.base - d := by
      unfold frameAddr
      rw [ibp, entry.rbp]
      exact sub_toNat (Nat.le_trans slot.2.1 entry.space) (by have := entry.bound; omega)
    show store64 s.memory (frameAddr s d) (s.regs r) j = initial.memory j
    rw [addrEq]
    have away : j < frame.base - frame.extent ∨ frame.base ≤ j := by
      exact outside_cases out
    rw [store_outside _ _ _ _ (slot_in_frame entry.space slot away)]
    exact iout j out

theorem body_trace_frame {image code frame initial} (allowed : bodyWritesAllowed image code = true)
    (entry : FrameEntry frame image initial) {s u : Machine} (t : BodyTrace image code s u) :
    BodyFrame frame initial s → BodyFrame frame initial u := by
  induction t with
  | refl => exact id
  | cons e before _ ih => exact fun inv => ih (body_step allowed entry inv e before)

theorem frame_preserved (image : Image) (code : Code) (frame : Frame)
    (_decoded : decode image = some code)
    (allowed : bodyWritesAllowed image code = true)
    (initial final : Machine)
    (entry : FrameEntry frame image initial)
    (path : BodyTrace image code initial final) :
    BodyFrame frame initial final :=
  body_trace_frame allowed entry path ⟨rfl, rfl, rfl, rfl, fun _ _ => rfl⟩

end Vva.SemByte
