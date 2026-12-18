import LowerArith
import IRStepConcrete

/-! Independent register/flag machine and proved partial evaluation.
Unknown incoming values are never guessed. Undefined flags remain absent. -/
namespace Vva.LowerMachine
open IRStepConcrete
abbrev Reg := Fin 16
inductive Key where
  | reg (r : Reg)
  | carry | overflow | zero | sign
  deriving DecidableEq, Repr
inductive Op where
  | imm (d : Reg) (w : Word)
  | mov (d a : Reg)
  | movzx (d a : Reg)
  | add (d a : Reg)
  | sub (d a : Reg)
  | imul (d a : Reg)
  | mul (a : Reg)
  | cmp (a b : Reg)
  | test (a b : Reg)
  | xor (d a : Reg)
  | setcc (d : Reg) (cc : Nat)
  | branch (cc target : Nat)
  | jump (target : Nat)
  | nop | ret | trap
  deriving DecidableEq, Repr
structure Node where
  address : Nat
  next : Nat
  op : Op
  deriving DecidableEq, Repr
abbrev Code := List Node
abbrev Cell := Option Word
structure State (A : Type) where
  pc : Nat
  cells : Key → A
  outcome : Outcome := .running
abbrev Machine := State Cell
abbrev Known := State (Option Cell)
structure Action where
  writes : List (Key × Cell)
  target : Nat
  outcome : Outcome := .running

def flagWord (b : Bool) : Word := if b then 1 else 0
def flags (f : LowerArith.Flags) (low : Word) (hasSign : Bool := true) :
    List (Key × Cell) :=
  [(.carry,some (flagWord f.carry)),(.overflow,some (flagWord f.overflow)),
   (.zero,f.zero.map flagWord),
   (.sign,if hasSign then some (flagWord (decide (low.toInt < 0))) else none)]
def flagKeys : List Key := [.carry,.overflow,.zero,.sign]
def reads : Op → List Key
  | .imm .. | .jump .. | .nop => []
  | .mov _ a | .movzx _ a => [.reg a]
  | .add d a | .sub d a | .imul d a | .xor d a => [.reg d,.reg a]
  | .mul a => [.reg 0,.reg a]
  | .cmp a b | .test a b => [.reg a,.reg b]
  | .setcc _ _ | .branch _ _ => flagKeys
  | .ret | .trap => [.reg 0]
def arg (xs : List Cell) (i : Nat) : Option Word := xs[i]?.join
def bit (xs : List Cell) (i : Nat) : Option Bool := do
  let w ← arg xs i
  return w != 0
/-- Parity conditions refuse. -/
def condition (cc : Nat) (xs : List Cell) : Option Bool :=
  match cc with
  | 0 => bit xs 1
  | 1 => (! ·) <$> bit xs 1
  | 2 => bit xs 0
  | 3 => (! ·) <$> bit xs 0
  | 4 => bit xs 2
  | 5 => (! ·) <$> bit xs 2
  | 6 => do return (← bit xs 0) || (← bit xs 2)
  | 7 => do return !((← bit xs 0) || (← bit xs 2))
  | 8 => bit xs 3
  | 9 => (! ·) <$> bit xs 3
  | 12 => do return (← bit xs 3) != (← bit xs 1)
  | 13 => do return (← bit xs 3) == (← bit xs 1)
  | 14 => do return (← bit xs 2) || ((← bit xs 3) != (← bit xs 1))
  | 15 => do return !((← bit xs 2) || ((← bit xs 3) != (← bit xs 1)))
  | _ => none
def arithmetic (next : Nat) (d : Reg) (r : LowerArith.Result)
    (hasSign : Bool := true) : Action :=
  ⟨(.reg d,some r.low) :: flags r.flags r.low hasSign,next,.running⟩
/-- Independent ISA operations. A setcc node includes its following zero
extension; standalone movzx is an exact low-byte read. No IR step is invoked. -/
def evaluate (n : Node) (xs : List Cell) : Option Action :=
  match n.op with
  | .imm d w => some ⟨[(.reg d,some w)],n.next,.running⟩
  | .mov d _ => do return ⟨[(.reg d,some (← arg xs 0))],n.next,.running⟩
  | .movzx d _ => do return ⟨[(.reg d,some ((← arg xs 0) &&& 255))],n.next,.running⟩
  | .add d _ => do return arithmetic n.next d (LowerArith.add64 (← arg xs 0) (← arg xs 1))
  | .sub d _ => do return arithmetic n.next d (LowerArith.sub64 (← arg xs 0) (← arg xs 1))
  | .imul d _ => do
    return arithmetic n.next d (LowerArith.imul64 (← arg xs 0) (← arg xs 1)) false
  | .mul _ => do
    let r := LowerArith.mul64 (← arg xs 0) (← arg xs 1)
    return ⟨[(.reg 0,some r.low),(.reg 2,r.high)] ++
      flags r.flags r.low false,n.next,.running⟩
  | .cmp _ _ => do
    let r := LowerArith.sub64 (← arg xs 0) (← arg xs 1)
    return ⟨flags r.flags r.low,n.next,.running⟩
  | .test _ _ => do
    let w := (← arg xs 0) &&& (← arg xs 1)
    return ⟨flags (LowerArith.test64 w) w,n.next,.running⟩
  | .xor d _ => do
    let w := (← arg xs 0) ^^^ (← arg xs 1)
    return ⟨(.reg d,some w) :: flags (LowerArith.test64 w) w,n.next,.running⟩
  | .setcc d cc => do
    return ⟨[(.reg d,some (flagWord (← condition cc xs)))],n.next,.running⟩
  | .branch cc target => do
    return ⟨[],if (← condition cc xs) then target else n.next,.running⟩
  | .jump target => some ⟨[],target,.running⟩
  | .nop => some ⟨[],n.next,.running⟩
  | .ret => do return ⟨[],n.address,.returned (← arg xs 0)⟩
  | .trap => do
    let code ← arg xs 0
    if code == 1 then return ⟨[],n.address,.trapped .arithmetic⟩
    else if code == 3 then return ⟨[],n.address,.trapped .bounds⟩
    else none

def write (cells : Key → A) (k : Key) (v : A) : Key → A :=
  fun i => if i = k then v else cells i
def applyWrites (cells : Key → Cell) (xs : List (Key × Cell)) : Key → Cell :=
  xs.foldl (fun cells (k,v) => write cells k v) cells
def applyKnown (cells : Key → Option Cell) (xs : List (Key × Cell)) : Key → Option Cell :=
  xs.foldl (fun cells (k,v) => write cells k (some v)) cells
def apply (s : Machine) (a : Action) : Machine :=
  ⟨a.target,applyWrites s.cells a.writes,a.outcome⟩
def applyTrack (s : Known) (a : Action) : Known :=
  ⟨a.target,applyKnown s.cells a.writes,a.outcome⟩
def fetch (code : Code) (pc : Nat) : Option Node :=
  code.find? (fun n => n.address == pc)
def step (code : Code) (s : Machine) : Option Machine := do
  guard (s.outcome == .running)
  let n ← fetch code s.pc
  let a ← evaluate n ((reads n.op).map s.cells)
  return apply s a
def track (code : Code) (s : Known) : Option Known := do
  guard (s.outcome == .running)
  let n ← fetch code s.pc
  let xs ← (reads n.op).mapM s.cells
  let a ← evaluate n xs
  return applyTrack s a
def Agrees (k : Key → Option Cell) (m : Key → Cell) : Prop :=
  ∀ i v, k i = some v → m i = v
def Related (k : Known) (m : Machine) : Prop :=
  k.pc = m.pc ∧ k.outcome = m.outcome ∧ Agrees k.cells m.cells

theorem collect_sound {k : Key → Option Cell} {m : Key → Cell}
    (h : Agrees k m) (ks : List Key) {vs : List Cell}
    (found : ks.mapM k = some vs) : ks.map m = vs := by
  induction ks generalizing vs with
  | nil => simpa using found
  | cons i rest ih =>
    cases hi : k i with
    | none => simp [List.mapM_cons,hi] at found
    | some v =>
      cases hr : rest.mapM k with
      | none => simp [List.mapM_cons,hi,hr] at found
      | some tail =>
        simp [List.mapM_cons,hi,hr] at found
        subst vs
        simp [h i v hi,ih hr]

theorem write_agrees {k : Key → Option Cell} {m : Key → Cell}
    (h : Agrees k m) (i : Key) (v : Cell) :
    Agrees (write k i (some v)) (write m i v) := by
  intro j w hw
  by_cases same : j = i
  · subst j
    simpa [write] using hw
  · simpa [write,same] using h j w (by simpa [write,same] using hw)

theorem writes_agree {k : Key → Option Cell} {m : Key → Cell}
    (h : Agrees k m) (xs : List (Key × Cell)) :
    Agrees (applyKnown k xs) (applyWrites m xs) := by
  induction xs generalizing k m with
  | nil => exact h
  | cons x xs ih => exact ih (write_agrees h x.1 x.2)

theorem apply_related {k m} (h : Related k m) (a : Action) :
    Related (applyTrack k a) (apply m a) :=
  ⟨rfl,rfl,writes_agree h.2.2 a.writes⟩

theorem track_sound {code k next m}
    (h : Related k m) (ran : track code k = some next) :
    ∃ post, step code m = some post ∧ Related next post := by
  rcases h with ⟨pc,out,agree⟩
  unfold track at ran
  by_cases live : k.outcome = .running
  · cases hf : fetch code k.pc with
    | none => simp [guard,live,hf] at ran
    | some n =>
      cases hv : (reads n.op).mapM k.cells with
      | none => simp [guard,live,hf,hv] at ran
      | some vs =>
        have values := collect_sound agree (reads n.op) hv
        cases ha : evaluate n vs with
        | none => simp [guard,live,hf,hv,ha] at ran
        | some a =>
          simp [guard,live,hf,hv,ha] at ran
          subst next
          refine ⟨apply m a,?_,apply_related ⟨pc,out,agree⟩ a⟩
          simp [step,guard,← out,← pc,live,hf,values,ha]
  · simp [guard,live] at ran
    change none = some next at ran
    contradiction

inductive Trace (f : S → Option S) : S → S → Prop where
  | refl (s) : Trace f s s
  | cons {s t u} (edge : f s = some t) (tail : Trace f t u) : Trace f s u

theorem terminal_unique {f : S → Option S} {s t u}
    (a : Trace f s t) (b : Trace f s u) (ht : f t = none) (hu : f u = none) : t = u := by
  induction a generalizing u with
  | refl s =>
    cases b with
    | refl => rfl
    | cons edge tail => rw [ht] at edge; contradiction
  | @cons s t v edge tail ih =>
    cases b with
    | refl => rw [hu] at edge; contradiction
    | @cons _ t' _ other rest =>
      have eq : t = t' := Option.some.inj (edge.symm.trans other)
      subst t'
      exact ih rest ht hu

def run (code : Code) : Nat → Known → Option Known
  | 0,s => if s.outcome == .running then none else some s
  | fuel+1,s => do
    if s.outcome != .running then return s
    run code fuel (← track code s)

theorem run_sound {code fuel k last m}
    (related : Related k m) (ran : run code fuel k = some last) :
    ∃ post, Trace (step code) m post ∧ Related last post := by
  induction fuel generalizing k m with
  | zero =>
    simp only [run] at ran
    split at ran
    · contradiction
    · cases ran
      exact ⟨m,.refl _,related⟩
  | succ fuel ih =>
    by_cases finished : k.outcome ≠ .running
    · simp [run,finished] at ran
      cases ran
      exact ⟨m,.refl _,related⟩
    · have live : k.outcome = .running := by simpa using finished
      cases ht : track code k with
      | none => simp [run,live,ht] at ran
      | some next =>
        have rest : run code fuel next = some last := by simpa [run,live,ht] using ran
        obtain ⟨after,edge,rel⟩ := track_sound related ht
        obtain ⟨post,path,relLast⟩ := ih rel rest
        exact ⟨post,.cons edge path,relLast⟩

theorem step_terminal {code s} (done : s.outcome ≠ .running) :
    step code s = none := by simp [step,guard,done]

/-- Terminal observable refinement, not a per-IR-step state simulation. -/
theorem every_prefix {code fuel k last m observed}
    (related : Related k m) (ran : run code fuel k = some last)
    (finished : last.outcome ≠ .running) (path : Trace (step code) m observed) :
    observed.outcome = .running ∨ observed.outcome = last.outcome := by
  by_cases live : observed.outcome = .running
  · exact Or.inl live
  · obtain ⟨post,native,rel⟩ := run_sound related ran
    have endPost : post.outcome ≠ .running := by rw [← rel.2.1]; exact finished
    have same := terminal_unique native path (step_terminal endPost) (step_terminal live)
    exact Or.inr (by rw [← same,← rel.2.1])

def unknown (entry : Nat) : Known := ⟨entry,fun _ => none,.running⟩
theorem unknown_related (entry : Nat) (cells : Key → Cell) :
    Related (unknown entry) ⟨entry,cells,.running⟩ :=
  ⟨rfl,rfl,by intro _ _ h; contradiction⟩

#print axioms collect_sound
#print axioms write_agrees
#print axioms writes_agree
#print axioms apply_related
#print axioms track_sound
#print axioms terminal_unique
#print axioms run_sound
#print axioms every_prefix
#print axioms step_terminal
#print axioms unknown_related

/-- Body invariants for the ordinary unprofiled, no-grant, zero-argument closed
terminal entry in src/native/platform.vva. RSP/RBP retain the selected frame,
R12 retains the runtime context, and R13 retains the runtime stack floor.
The admitted caller records RAX through R12 and completes; incoming RBX/R14/R15
values are dead on that normal-return path. R14/R15 carry metadata on the
separately contracted trap path.

This is not a general callable-function ABI. The allocator's ordinary
RBX/R14/R15 saves and reloads use frame memory, which the decoder does not
support. Profiling and grant-preparation contexts are outside this entry
contract; the profiler helpers' sample/unwind registers are a separate local
convention. Return observes epilogue entry. Valid initial frame/context state
and the physical epilogue remain external assumptions. -/
def protectedReg (r : Reg) : Bool := [4,5,12,13].contains r.val

def writtenRegs : Op → List Reg
  | .imm d _ | .mov d _ | .movzx d _ | .add d _ | .sub d _
  | .imul d _ | .xor d _ | .setcc d _ => [d]
  | .mul _ => [0,2]
  | _ => []

/-- Enforce the selected terminal-entry register policy above. This predicate
does not assert a general application or profiler-helper calling convention. -/
def preservesABI (op : Op) : Bool :=
  (writtenRegs op).all (fun r => !protectedReg r)

def registerWrites (xs : List (Key × Cell)) : List Reg :=
  xs.filterMap fun pair => match pair.1 with
    | .reg r => some r
    | _ => none

/-- The syntactic clobber list exactly covers the independent ISA action's
register writes, including both implicit outputs of unsigned multiplication. -/
theorem evaluate_register_writes {n xs a} (ran : evaluate n xs = some a) :
    registerWrites a.writes = writtenRegs n.op := by
  cases hop : n.op with
  | imm d w =>
    simp [evaluate,hop] at ran
    subst a
    simp [registerWrites,writtenRegs,hop]
  | mov d source | movzx d source | ret =>
    cases hx : arg xs 0 with
    | none => simp [evaluate,hop,hx] at ran
    | some x =>
      simp [evaluate,hop,hx] at ran
      subst a
      simp [registerWrites,writtenRegs,hop]
  | add d source | sub d source | imul d source | xor d source
  | mul source | cmp left right | test left right =>
    cases hx : arg xs 0 with
    | none => simp [evaluate,hop,hx] at ran
    | some x =>
      cases hy : arg xs 1 with
      | none => simp [evaluate,hop,hx,hy] at ran
      | some y =>
        simp [evaluate,hop,hx,hy] at ran
        subst a
        simp [registerWrites,writtenRegs,hop,arithmetic,flags]
  | setcc d cc | branch cc d =>
    cases hc : condition cc xs with
    | none => simp [evaluate,hop,hc] at ran
    | some b =>
      simp [evaluate,hop,hc] at ran
      subst a
      simp [registerWrites,writtenRegs,hop]
  | jump target | nop =>
    simp [evaluate,hop] at ran
    subst a
    simp [registerWrites,writtenRegs,hop]
  | trap =>
    cases hx : arg xs 0 with
    | none => simp [evaluate,hop,hx] at ran
    | some x =>
      simp [evaluate,hop,hx] at ran
      split at ran
      · cases ran
        simp [registerWrites,writtenRegs,hop]
      · split at ran
        · cases ran
          simp [registerWrites,writtenRegs,hop]
        · contradiction

theorem applyWrites_unchanged {cells : Key → Cell} {xs : List (Key × Cell)} {key : Key}
    (outside : ∀ pair ∈ xs, pair.1 ≠ key) :
    applyWrites cells xs key = cells key := by
  induction xs generalizing cells with
  | nil => rfl
  | cons pair rest ih =>
    have head := outside pair (by simp)
    have tail : ∀ other ∈ rest, other.1 ≠ key :=
      fun other member => outside other (by simp [member])
    change applyWrites (write cells pair.1 pair.2) rest key = cells key
    rw [ih tail]
    simp [write,Ne.symm head]

theorem evaluate_preservesABI {n xs a r}
    (allowed : preservesABI n.op = true) (reserved : protectedReg r = true)
    (ran : evaluate n xs = some a) (cells : Key → Cell) :
    applyWrites cells a.writes (.reg r) = cells (.reg r) := by
  have absent : r ∉ writtenRegs n.op := by
    intro member
    have h := List.all_eq_true.mp allowed r member
    simp [reserved] at h
  have actual : r ∉ registerWrites a.writes := by
    rw [evaluate_register_writes ran]
    exact absent
  apply applyWrites_unchanged
  intro pair member same
  apply actual
  apply List.mem_filterMap.mpr
  exact ⟨pair,member,by simp [same]⟩

theorem step_preservesABI {code s post r}
    (allowed : code.all (fun n => preservesABI n.op) = true)
    (reserved : protectedReg r = true) (ran : step code s = some post) :
    post.cells (.reg r) = s.cells (.reg r) := by
  unfold step at ran
  by_cases live : s.outcome = .running
  · cases hf : fetch code s.pc with
    | none => simp [guard,live,hf] at ran
    | some n =>
      have member : n ∈ code := List.mem_of_find?_eq_some hf
      have opAllowed := List.all_eq_true.mp allowed n member
      cases ha : evaluate n ((reads n.op).map s.cells) with
      | none => simp [guard,live,hf,ha] at ran
      | some a =>
        simp [guard,live,hf,ha] at ran
        subst post
        exact evaluate_preservesABI opAllowed reserved ha s.cells
  · simp [guard,live] at ran
    change none = some post at ran
    contradiction

/-- Every admitted native prefix preserves the reserved entry cells.
This proves unchanged cells, not validity of their initial contents or a
complete physical call/return contract. The final ret node observes entry
to the separately contracted epilogue. -/
theorem trace_preservesABI {code s post r}
    (allowed : code.all (fun n => preservesABI n.op) = true)
    (reserved : protectedReg r = true) (path : Trace (step code) s post) :
    post.cells (.reg r) = s.cells (.reg r) := by
  induction path with
  | refl => rfl
  | cons edge tail ih => exact ih.trans (step_preservesABI allowed reserved edge)

#print axioms evaluate_register_writes
#print axioms applyWrites_unchanged
#print axioms evaluate_preservesABI
#print axioms step_preservesABI
#print axioms trace_preservesABI

end Vva.LowerMachine
