import LowerDecode
import IRStepConcreteRun
import IRStepSafety

/-! Byte validation for the closed scalar fragment. The two executions are
independent: physical register/flag evaluation and typed concrete IR.
Fuel bounds certificate search only; the theorem quantifies over all finite
native prefixes and all incoming register/flag assignments. -/
namespace Vva.LowerValidate
open IRStepConcrete LowerMachine
structure ArithmeticSite where
  signed : Bool
  op : IRStep.Arith
  deriving DecidableEq, Repr

def scalarInstr : IRStep.Instr → Bool
  | .op (.literal ..) | .op (.unit ..) | .op (.copy ..)
  | .op (.move ..) | .op (.drop ..) | .op (.arith ..)
  | .op (.cmp ..) | .op (.not ..) | .branch .. | .jump .. | .ret .. => true
  | _ => false

def closedScalar (p : IRStep.Program) : Bool :=
  p.mode == .vector &&
  p.locals.all (fun d => [.unit,.flag,.i64,.usize].contains d.ty) &&
  p.code.all scalarInstr

def expectedArithmetic (p : IRStep.Program) : List ArithmeticSite :=
  p.code.filterMap fun row => match row with
    | .op (.arith d _ _ op) =>
      some ⟨(p.locals[d]?).any (fun decl => decl.ty == .i64),op⟩
    | _ => none

/-- The entire cold arm must be the actual trap ABI and the normal edge
must skip precisely that arm. A removed guard cannot pass by preserving
one nonoverflowing sample's return value. -/
def guardTail (code : Code) (trap i cc : Nat) : Bool :=
  match code[i]?,code[i+1]?,code[i+2]?,code[i+3]?,code[i+4]? with
  | some branch,some line,some file,some result,some jump =>
    match branch.op,line.op,file.op,result.op,jump.op with
    | .branch actual resume,.imm l _,.imm f _,.imm r w,.jump target =>
      actual == cc && resume == jump.next &&
      l == 14 && f == 15 && r == 0 && w == 1 && target == trap &&
      branch.next == line.address && line.next == file.address &&
      file.next == result.address && result.next == jump.address
    | _,_,_,_,_ => false
  | _,_,_,_,_ => false

def observedOne (code : Code) (trap i : Nat) (op : Op) : Option (Option ArithmeticSite) := do
  match op with
  | .add .. | .sub .. =>
    let n ← code[i+1]?
    let .branch cc _ := n.op | none
    guard (cc == 1 || cc == 3)
    guard (guardTail code trap (i+1) cc)
    return some ⟨cc == 1,match op with | .add .. => .add | _ => .sub⟩
  | .imul .. =>
    guard (guardTail code trap (i+1) 1)
    return some ⟨true,.mul⟩
  | .mul _ =>
    let n ← code[i+1]?
    guard (n.op == .test 2 2)
    guard (guardTail code trap (i+2) 4)
    return some ⟨false,.mul⟩
  | _ => return none

def observedArithmetic (code : Code) (trap : Nat) : Option (List ArithmeticSite) := do
  let xs ← code.zipIdx.mapM fun (n,i) => observedOne code trap i n.op
  return xs.filterMap id

def guardPolicy (p : IRStep.Program) (code : Code) (trap : Nat) : Bool :=
  observedArithmetic code trap == some (expectedArithmetic p)

def initial (p : IRStep.Program) : Concrete :=
  ⟨entrySlots p,none,false,.running⟩

def concreteResult (p : IRStep.Program) (fuel : Nat) : Nat × Concrete :=
  (advance p {} fuel 0 (initial p)).val

def validate (p : IRStep.Program) (bytes : List LowerDecode.Byte)
    (entry trap nativeFuel irFuel : Nat) : Bool :=
  match LowerDecode.decode bytes entry trap with
  | none => false
  | some code =>
    match run code nativeFuel (unknown entry) with
    | none => false
    | some last =>
      closedScalar p && IRStep.verify p && guardPolicy p code trap &&
      decide (last.outcome ≠ .running) &&
      last.outcome == (concreteResult p irFuel).2.outcome

theorem closed_mode {p} (h : closedScalar p = true) : p.mode = .vector := by
  simp only [closedScalar,Bool.and_eq_true,beq_iff_eq] at h
  exact h.1.1

theorem accepted_details {p bytes entry trap nf rf}
    (h : validate p bytes entry trap nf rf = true) :
    ∃ code last, LowerDecode.decode bytes entry trap = some code ∧
      run code nf (unknown entry) = some last ∧
      closedScalar p = true ∧ IRStep.verify p = true ∧ guardPolicy p code trap = true ∧
      last.outcome ≠ .running ∧ last.outcome = (concreteResult p rf).2.outcome := by
  unfold validate at h
  cases hd : LowerDecode.decode bytes entry trap with
  | none => simp [hd] at h
  | some code =>
    cases hr : run code nf (unknown entry) with
    | none => simp [hd,hr] at h
    | some last =>
      simp only [hd,hr,Bool.and_eq_true,decide_eq_true_eq,beq_iff_eq] at h
      exact ⟨code,last,rfl,hr,h.1.1.1.1,h.1.1.1.2,h.1.1.2,h.1.2,h.2⟩

theorem initial_entry {p} (mode : p.mode = .vector) :
    Start p 0 0 (initial p) := ⟨rfl,Entry.vector mode⟩

theorem concrete_reachable {p} (mode : p.mode = .vector) (fuel : Nat) :
    PointFacts.Reach (Start p 0) (Edge p)
      (concreteResult p fuel).1 (concreteResult p fuel).2 :=
  advance_reachable {} fuel (.entry (initial_entry mode))

/-- Every finite native execution has an equal observable at a genuinely
reachable concrete-IR state. Running prefixes stutter at the concrete entry;
terminal native prefixes match the proved concrete terminal execution.
This is deliberately not a state correspondence at each IR instruction. -/
theorem every_finite_execution_refines {p bytes entry trap nf rf}
    (accepted : validate p bytes entry trap nf rf = true) :
    ∃ code, LowerDecode.decode bytes entry trap = some code ∧
      ∀ (cells : Key → Cell) (last : Machine),
        Trace (LowerMachine.step code) ⟨entry,cells,.running⟩ last →
        ∃ pc s, PointFacts.Reach (Start p 0) (Edge p) pc s ∧
          s.outcome = last.outcome := by
  obtain ⟨code,native,decoded,ran,closed,_verified,_guards,terminal,same⟩ :=
    accepted_details accepted
  refine ⟨code,decoded,?_⟩
  intro cells last path
  have observation := every_prefix (unknown_related entry cells) ran terminal path
  cases observation with
  | inl live =>
    exact ⟨0,initial p,.entry (initial_entry (closed_mode closed)),live.symm⟩
  | inr endSame =>
    exact ⟨(concreteResult p rf).1,(concreteResult p rf).2,
      concrete_reachable (closed_mode closed) rf,(endSame.trans same).symm⟩

/-- Acceptance proves existence of the terminal native run as well as its
agreement; it does not merely assume that an execution eventually returns. -/
theorem validated_terminal_exists {p bytes entry trap nf rf}
    (accepted : validate p bytes entry trap nf rf = true) :
    ∃ code, LowerDecode.decode bytes entry trap = some code ∧
      ∀ cells : Key → Cell, ∃ last : Machine,
        Trace (LowerMachine.step code) ⟨entry,cells,.running⟩ last ∧
        last.outcome = (concreteResult p rf).2.outcome ∧ last.outcome ≠ .running := by
  obtain ⟨code,native,decoded,ran,_closed,_verified,_guards,terminal,same⟩ :=
    accepted_details accepted
  refine ⟨code,decoded,?_⟩
  intro cells
  obtain ⟨last,path,related⟩ := run_sound (unknown_related entry cells) ran
  refine ⟨last,path,related.2.1.symm.trans same,?_⟩
  rw [← related.2.1]
  exact terminal

theorem validated_concrete_safety {p bytes entry trap nf rf}
    (accepted : validate p bytes entry trap nf rf = true) : ExecutionSafe p := by
  obtain ⟨_,_,_,_,_,verified,_,_,_⟩ := accepted_details accepted
  exact verified_concrete_safety verified

#print axioms accepted_details
#print axioms concrete_reachable
#print axioms every_finite_execution_refines
#print axioms validated_terminal_exists
#print axioms validated_concrete_safety
end Vva.LowerValidate
