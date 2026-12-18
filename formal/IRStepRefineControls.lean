import IRStepSafety

/-! Counterexamples to weakened *transfer*, not merely rejected source
    fixtures. The concrete executions are proved by the independent
    operational rules; Boolean reductions test the actual mutant edge sets.
    A local related-state counterexample suffices against universal simulation. -/
namespace Vva.IRStepRefineControls
open IRStep
open IRStepConcrete (Concrete Val Cut Executes erase eraseSlots Refines)

def Matches (p : Program) (cut : Nat) (s : Concrete) (c : Cut)
    (t : Transition) : Prop :=
  t.kind = c.kind ∧ t.target = c.target ∧ t.delta = c.delta ∧
    Refines p cut c.post (t.apply (IRStepConcrete.erase p.mode cut s))

theorem matching_unique {p cut s c t} (m : Matches p cut s c t) :
    t = c.project p.mode cut := by
  obtain ⟨kind,target,delta,post⟩ := m
  have slots : t.slots = eraseSlots p.mode cut c.post.slots :=
    congrArg State.slots post
  cases t
  simp_all [IRStepConcrete.Cut.project]

theorem no_match {p cut s c ts}
    (absent : (ts.map (fun xs : List Transition => xs.contains (c.project p.mode cut))).getD false = false) :
    ¬ ∃ t, IRStepConcrete.Has ts t ∧ Matches p cut s c t := by
  rintro ⟨t,⟨xs,eq,mem⟩,m⟩
  subst ts
  rw [matching_unique m] at mem
  have present := List.contains_iff_mem.mpr mem
  simp [present] at absent
  exact absent mem

def Breaks (next : Program → Nat → State → Option (List Transition))
    (p : Program) (cut pc : Nat) (s : Concrete) (c : Cut) : Prop :=
  IRStepConcrete.Step p pc s c ∧
  ¬ ∃ t, IRStepConcrete.Has (next p pc (IRStepConcrete.erase p.mode cut s)) t ∧ Matches p cut s c t

def scalarDecl (ty : Ty) : Decl :=
  ⟨if ty == .i64 then 3 else 4,ty,true⟩

def scalarProgram (mode : Mode) (ty : Ty) (op : Arith) : Program :=
  ⟨mode,[scalarDecl ty,scalarDecl ty,scalarDecl ty,scalarDecl .i64],
    [.op (.arith 2 0 1 op),.ret 3]⟩

def scalarState (ty : Ty) (x y : Word) : Concrete :=
  ⟨[some (.word ty x .plain),some (.word ty y .plain),none,none],none,false,.running⟩

-- Replacing quotient widening with preservation of the left operand's
-- rank loses 1 + 1 = 2 at the cut 2, even though the mutant keeps traps.
def preserveRank (p : Program) (pc : Nat) (s : State) : Option (List Transition) :=
  match p.code[pc]? with
  | some (.op (.arith d a b _)) => do
    let .num x sx ← s.get a | none
    let .num _ sy ← s.get b | none
    let xs ← consumes s.slots [a,b]
    let ts ← outputs pc xs d [.num x (sx.combine sy)]
    return ts ++ [trap p pc s]
  | _ => successors p pc s

def rankP := scalarProgram .point .usize .add
def rankS := scalarState .usize 1 1
def rankC : Cut := IRStepConcrete.normal 0 rankS
  [none,none,some (.word .usize 2 .plain),none]

theorem rank_decoded : decodeRows rankP.locals
    [["binary","2","\"+\"","0","1"],["return","3"]] = some rankP.code := by decide

theorem rank_step : IRStepConcrete.Step rankP 0 rankS rankC := by
  refine ⟨rfl,_,rfl,?_⟩
  exact Executes.arith (decl := scalarDecl .usize) (x := 1) (y := 1)
    (sx := .plain) (sy := .plain) (xs := [none,none,none,none])
    (d := 2) (a := 0) (b := 1) (op := .add)
    rfl rfl rfl rfl rfl (by decide) rfl

theorem rank_mutant_breaks : Breaks preserveRank rankP 2 0 rankS rankC :=
  ⟨rank_step,no_match (by decide)⟩

-- A transfer that forgets terminal arithmetic traps cannot simulate
-- unsigned underflow, signed positive overflow or signed negative overflow.
def omitTraps (p : Program) (pc : Nat) (s : State) : Option (List Transition) :=
  (successors p pc s).map (List.filter (fun t => t.kind != .trap))

def underP := scalarProgram .vector .usize .sub
def underS := scalarState .usize 0 1
def underC := IRStepConcrete.trapped underP 0 underS .arithmetic

theorem underflow_step : IRStepConcrete.Step underP 0 underS underC := by
  refine ⟨rfl,_,rfl,?_⟩
  exact Executes.arithTrap (decl := scalarDecl .usize) (x := 0) (y := 1)
    (sx := .plain) (sy := .plain) (xs := [none,none,none,none])
    (d := 2) (a := 0) (b := 1) (op := .sub)
    rfl rfl rfl rfl rfl rfl (by decide)

theorem underflow_mutant_breaks : Breaks omitTraps underP 0 0 underS underC :=
  ⟨underflow_step,no_match (by decide)⟩

def overP := scalarProgram .vector .i64 .add
def overS := scalarState .i64 (BitVec.ofNat 64 (2^63-1)) 1
def overC := IRStepConcrete.trapped overP 0 overS .arithmetic

theorem overflow_step : IRStepConcrete.Step overP 0 overS overC := by
  refine ⟨rfl,_,rfl,?_⟩
  exact Executes.arithTrap (decl := scalarDecl .i64)
    (x := BitVec.ofNat 64 (2^63-1)) (y := 1)
    (sx := .plain) (sy := .plain) (xs := [none,none,none,none])
    (d := 2) (a := 0) (b := 1) (op := .add)
    rfl rfl rfl rfl rfl rfl (by decide)

theorem overflow_mutant_breaks : Breaks omitTraps overP 0 0 overS overC :=
  ⟨overflow_step,no_match (by decide)⟩

def lowP := scalarProgram .vector .i64 .sub
def lowS := scalarState .i64 (BitVec.ofNat 64 (2^63)) 1
def lowC := IRStepConcrete.trapped lowP 0 lowS .arithmetic

theorem signed_underflow_step : IRStepConcrete.Step lowP 0 lowS lowC := by
  refine ⟨rfl,_,rfl,?_⟩
  exact Executes.arithTrap (decl := scalarDecl .i64)
    (x := BitVec.ofNat 64 (2^63)) (y := 1)
    (sx := .plain) (sy := .plain) (xs := [none,none,none,none])
    (d := 2) (a := 0) (b := 1) (op := .sub)
    rfl rfl rfl rfl rfl rfl (by decide)

theorem signed_underflow_mutant_breaks : Breaks omitTraps lowP 0 0 lowS lowC :=
  ⟨signed_underflow_step,no_match (by decide)⟩

-- A negative signed result that fits is a *normal* word, not a trap.
theorem negative_is_normal :
    checkedWord .i64 .sub 0 1 = some (BitVec.ofInt 64 (-1)) ∧
    compareWord .i64 .lt (BitVec.ofInt 64 (-1)) 0 = true := by decide

-- Erasing the extent stamp from vec_len output is not a valid simulation
-- even at the moment of length observation, before any further append.
def eraseLenStamp (p : Program) (pc : Nat) (s : State) : Option (List Transition) :=
  match p.code[pc]? with
  | some (.op (.len d a)) => do
    let .loan base false none rev ← s.get a | none
    let xs ← s.contents
    guard (s.get base == some .vector && rev == xs.length)
    outputs pc (← consume s.slots a) d [.num (.exact xs.length) .plain]
  | _ => successors p pc s

def lenP : Program :=
  ⟨.vector,[⟨7,.vec,true⟩,⟨8,.sharedVec,true⟩,scalarDecl .usize,scalarDecl .i64],
    [.op (.len 2 1),.ret 3]⟩

def lenB : IRStepConcrete.Backing := ⟨32,[0,1]⟩
def lenS : Concrete := ⟨[some .vector,some (.loan 0 false none 2),none,none],some lenB,true,.running⟩
def lenC : Cut := IRStepConcrete.normal 0 lenS
  [some .vector,none,some (.word .usize 2 (.seen 0 2)),none]

theorem len_decoded : decodeRows lenP.locals
    [["intrinsic","2","\"vec_len\"","1"],["return","3"]] = some lenP.code := by decide

theorem len_step : IRStepConcrete.Step lenP 0 lenS lenC := by
  refine ⟨rfl,_,rfl,?_⟩
  exact Executes.len (backing := lenB) (base := 0) (d := 2) (a := 1)
    (xs := [some .vector,none,none,none])
    rfl rfl rfl rfl (by decide) rfl rfl

theorem stamp_mutant_breaks : Breaks eraseLenStamp lenP 0 0 lenS lenC :=
  ⟨len_step,no_match (by decide)⟩

#print axioms matching_unique
#print axioms no_match
#print axioms rank_decoded
#print axioms rank_mutant_breaks
#print axioms underflow_mutant_breaks
#print axioms overflow_mutant_breaks
#print axioms signed_underflow_mutant_breaks
#print axioms negative_is_normal
#print axioms len_decoded
#print axioms stamp_mutant_breaks
end Vva.IRStepRefineControls
