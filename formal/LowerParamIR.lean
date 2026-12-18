import LowerDecode
import LowerParamStorage
import IRStepConcreteRun

/-! Parameter entry and proof-carrying symbolic execution of scalar transfers.
The selected IR is independently decoded. Arbitrary words inhabit parameter
atoms; no sample value is used to establish the transition derivations. -/
namespace Vva.LowerParamIR
open IRStep LowerParamStorage

abbrev SVal := Ty × Atom
abbrev Slots := List (Option SVal)

def value (inputs : Cells) (v : SVal) : IRStepConcrete.Val :=
  .word v.1 (evalAtom inputs v.2) .plain

def slots (inputs : Cells) (xs : Slots) : IRStepConcrete.Slots :=
  xs.map (Option.map (value inputs))

def get (xs : Slots) (i : Nat) : Option SVal := xs[i]?.join

def take (xs : Slots) (i : Nat) : Option Slots := do
  let _ ← get xs i
  return xs.set i none

def vacant (xs : Slots) (d : Nat) : Bool :=
  match xs[d]? with | some none => true | _ => false

def put (xs : Slots) (d : Nat) (v : SVal) : Option Slots :=
  if vacant xs d then some (xs.set d (some v)) else none

structure Point where
  pc : Nat
  locals : Slots
  returned : Option Atom := none

def concrete (inputs : Cells) (q : Point) : IRStepConcrete.Concrete :=
  ⟨slots inputs q.locals,none,false,
    match q.returned with
    | none => .running
    | some atom => .returned (evalAtom inputs atom)⟩

def abi (i : Nat) : Loc :=
  .reg (LowerDecode.register (([7,6,2,1,8,9][i]?).getD 0))

def initial (p : Program) (params : Nat) : Point :=
  ⟨0,p.locals.zipIdx.map (fun (decl,i) =>
    if i < params then some (decl.ty,.input (abi i)) else none),none⟩

def Start (p : Program) (params : Nat) (inputs : Cells)
    (pc : Nat) (s : IRStepConcrete.Concrete) : Prop :=
  pc = 0 ∧ s = concrete inputs (initial p params)

def scalarDecl (row : String) : Option Decl := do
  let id ← Bundle.localType row
  let ty ← match id with | 3 => some Ty.i64 | 4 => some Ty.usize | _ => none
  return ⟨id,ty,(Input.words row)[3]? == some "mut"⟩

structure Function where
  params : Nat
  program : Program
  deriving DecidableEq, Repr

/-- At most six scalar arguments, scalar result, no authority grants or
function contracts. The existing IR decoder still validates every row. -/
def decode (rows : List String) (fid : Nat) : Option Function := do
  let table ← Bundle.parse rows
  let head :: rest ← table.bodies[fid]? | none
  let ["fn",_,count,"3"] := Input.words head | none
  let params ← Input.decimal count.toList
  guard (0 < params ∧ params ≤ 6)
  let (decls,body) := rest.span (fun r => (Input.words r).head? == some "local")
  let ds ← decls.mapM scalarDecl
  guard (params ≤ ds.length)
  let ops ← body.mapM Bundle.opWords
  let code ← IRStep.decodeRows ds ops
  return ⟨params,⟨.vector,ds,code⟩⟩

/-- Scalar drops need no physical word; definitions kill the old destination.
Backward value liveness is distinct from initialized-slot accounting. -/
def uses : IRStep.Instr → List Nat
  | .op (.copy _ a) | .op (.move _ a _) | .ret a => [a]
  | .op (.arith _ a b _) | .op (.cmp _ a b _) => [a,b]
  | .op (.not _ a) => [a]
  | _ => []
def kills : IRStep.Instr → List Nat
  | .op (.literal d _) | .op (.unit d) | .op (.copy d _) => [d]
  | .op (.move d a _) => [d,a]
  | .op (.drop a) | .ret a => [a]
  | .op (.arith d a b _) | .op (.cmp d a b _) => [d,a,b]
  | .op (.not d a) => [d,a]
  | _ => []
def liveFrom : List IRStep.Instr → List Nat
  | [] => []
  | i::rest => uses i ++ (liveFrom rest).filter (fun a => !(kills i).contains a)
def liveAt (p : Program) (pc : Nat) : List Nat := liveFrom (p.code.drop pc)

theorem live_head (i : IRStep.Instr) (rest : List IRStep.Instr) (a : Nat) :
    a ∈ liveFrom (i::rest) ↔ a ∈ uses i ∨ (a ∈ liveFrom rest ∧ a ∉ kills i) := by
  simp [liveFrom]

theorem slots_get (inputs : Cells) (xs : Slots) (i : Nat) :
    (slots inputs xs)[i]?.join = (get xs i).map (value inputs) := by
  simp [slots,get,List.getElem?_map,Option.bind_map,Option.map_bind,Function.comp_def]

theorem get_sound (inputs : Cells) (q : Point) (i : Nat) :
    (concrete inputs q).get i = (get q.locals i).map (value inputs) :=
  slots_get inputs q.locals i

theorem slots_set (inputs : Cells) (xs : Slots) (i : Nat) (v : Option SVal) :
    slots inputs (xs.set i v) = (slots inputs xs).set i (v.map (value inputs)) := by
  simp [slots,List.map_set]

theorem vacant_sound (inputs : Cells) (xs : Slots) (i : Nat) :
    IRStepConcrete.vacant (slots inputs xs) i = vacant xs i := by
  cases h : xs[i]? with
  | none => simp [vacant,IRStepConcrete.vacant,slots,List.getElem?_map,h]
  | some v =>
    cases v <;> simp [vacant,IRStepConcrete.vacant,slots,List.getElem?_map,h]

theorem put_sound {xs d v ys} (h : put xs d v = some ys) (inputs : Cells) :
    IRStepConcrete.put (slots inputs xs) d (value inputs v) = some (slots inputs ys) := by
  unfold put at h
  split at h
  · cases h
    simp_all [IRStepConcrete.put,vacant_sound,slots_set]
  · contradiction

theorem take_sound {xs a ys} (h : take xs a = some ys) (inputs : Cells) :
    IRStepConcrete.take (slots inputs xs) a = some (slots inputs ys) := by
  cases hg : get xs a with
  | none => simp [take,hg] at h
  | some v =>
    simp [take,hg] at h
    cases h
    change ((slots inputs xs)[a]?.join.bind (fun _ => some ((slots inputs xs).set a none))) = _
    rw [slots_get,hg]
    simp [slots_set]

theorem no_loans (inputs : Cells) (xs : Slots) (base : Nat) (exclusive : Bool) :
    (slots inputs xs).any (IRStepConcrete.loanOf base exclusive) = false := by
  induction xs with
  | nil => rfl
  | cons v rest ih =>
    cases v <;> simp [slots,IRStepConcrete.loanOf,value,ih,slots] at *

theorem no_vectors (inputs : Cells) (v : SVal) :
    IRStepConcrete.isVector (value inputs v) = false := rfl

def ready (pc : Nat) (xs : Slots) : Point := ⟨pc,xs,none⟩

def CutSound (p : Program) (pc : Nat) (xs : Slots) (row : IRStep.Instr)
    (q : Point) : Prop :=
  ∀ inputs, IRStepConcrete.Executes p pc (concrete inputs (ready pc xs)) row
    ⟨if q.returned.isSome then .returned else .normal,q.pc,concrete inputs q,.keep⟩

open IRStepConcrete in
def row (p : Program) (pc : Nat) (xs : Slots) :
    (op : IRStep.Instr) → Option {q : Point // CutSound p pc xs op q}
  | .op (.literal d n) => do
    let ⟨decl,hd⟩ ← inspect p.locals[d]?
    let ⟨scalar⟩ ← require (decl.ty.scalar = true)
    let ⟨ys,out⟩ ← inspect (put xs d (decl.ty,.literal (BitVec.ofNat 64 n)))
    return ⟨ready (pc+1) ys,by
      intro inputs
      exact .literal hd scalar (put_sound out inputs)⟩
  | .op (.copy d a) => do
    let ⟨v,read⟩ ← inspect (get xs a)
    let ⟨copyable⟩ ← require (v.1.copyable = true)
    let ⟨ys,out⟩ ← inspect (put xs d v)
    return ⟨ready (pc+1) ys,by
      intro inputs
      apply Executes.copy (v := value inputs v)
      · simp [get_sound,ready,read]
      · exact copyable
      · exact no_loans inputs xs a true
      · exact put_sound out inputs⟩
  | .op (.drop a) => do
    let ⟨v,read⟩ ← inspect (get xs a)
    let ⟨ys,consumed⟩ ← inspect (take xs a)
    return ⟨ready (pc+1) ys,by
      intro inputs
      have h := Executes.drop (p := p) (pc := pc)
        (s := concrete inputs (ready pc xs)) (v := value inputs v)
        (by simp [get_sound,ready,read])
        (no_loans inputs xs a false) (take_sound consumed inputs)
      exact h⟩
  | .op (.move d a assign) => do
    let ⟨v,read⟩ ← inspect (get xs a)
    let ⟨ys,consumed⟩ ← inspect (take xs a)
    let ⟨decl,hd⟩ ← inspect p.locals[d]?
    let ⟨typed⟩ ← require (v.1 = decl.ty)
    if h : assign = true then
      match live : get xs d with
      | none => do
        let ⟨zs,out⟩ ← inspect (put ys d v)
        return ⟨ready (pc+1) zs,by
          intro inputs
          apply Executes.moveInit (v := value inputs v) (xs := slots inputs ys)
          · exact no_loans inputs xs a false
          · exact no_loans inputs xs d false
          · simp [get_sound,ready,read]
          · exact take_sound consumed inputs
          · exact hd
          · exact typed
          · exact Or.inr (by simp [get_sound,ready,live])
          · simpa [movedSlots,no_vectors] using put_sound out inputs⟩
      | some old => do
        let ⟨oldTyped⟩ ← require (old.1 = decl.ty)
        let ⟨mutable⟩ ← require (decl.mutable = true)
        let ⟨writable⟩ ← require (decl.ty.overwritable = true)
        return ⟨ready (pc+1) (ys.set d (some v)),by
          intro inputs
          have e := Executes.assign (p := p) (pc := pc)
            (s := concrete inputs (ready pc xs)) (v := value inputs v)
            (old := value inputs old) (xs := slots inputs ys)
            (no_loans inputs xs a false) (no_loans inputs xs d false)
            (by simp [get_sound,ready,read])
            (take_sound consumed inputs) hd typed oldTyped
            (by simp [get_sound,ready,live]) mutable writable
          simpa [h,concrete,ready,slots_set,movedSlots,no_vectors] using e⟩
    else do
      let ⟨zs,out⟩ ← inspect (put ys d v)
      return ⟨ready (pc+1) zs,by
        intro inputs
        apply Executes.moveInit (v := value inputs v) (xs := slots inputs ys)
        · exact no_loans inputs xs a false
        · exact no_loans inputs xs d false
        · simp [get_sound,ready,read]
        · exact take_sound consumed inputs
        · exact hd
        · exact typed
        · exact Or.inl (by cases assign <;> simp_all)
        · simpa [movedSlots,no_vectors] using put_sound out inputs⟩
  | .ret a => do
    let ⟨v,read⟩ ← inspect (get xs a)
    let ⟨typed⟩ ← require (v.1 = .i64)
    let ⟨ys,consumed⟩ ← inspect (take xs a)
    let ⟨empty⟩ ← require (ys.all Option.isNone = true)
    return ⟨⟨returnPC p,ys,some v.2⟩,by
      intro inputs
      apply Executes.ret (w := evalAtom inputs v.2) (tag := .plain)
      · simp [get_sound,ready,read,value,typed]
      · exact take_sound consumed inputs
      · simpa [slots,List.all_map,Function.comp_def] using empty
      · rfl⟩
  | _ => none

def step (p : Program) (q : Point) :
    Option {post : Point // ∀ inputs,
      IRStepConcrete.Edge p q.pc (concrete inputs q) post.pc (concrete inputs post)} := do
  let ⟨live⟩ ← IRStepConcrete.require (q.returned = none)
  let ⟨i,code⟩ ← IRStepConcrete.inspect p.code[q.pc]?
  let ⟨post,ran⟩ ← row p q.pc q.locals i
  return ⟨post,by
    intro inputs
    refine ⟨⟨if post.returned.isSome then .returned else .normal,
      post.pc,concrete inputs post,.keep⟩,?_,rfl,rfl⟩
    refine ⟨by simp [concrete,live],i,code,?_⟩
    have same : ready q.pc q.locals = q := by cases q; simp_all [ready]
    simpa only [same] using ran inputs⟩

def Reachable (p : Program) (params : Nat) (q : Point) : Prop :=
  ∀ inputs, PointFacts.Reach (Start p params inputs) (IRStepConcrete.Edge p)
    q.pc (concrete inputs q)

theorem initial_reachable (p : Program) (params : Nat) :
    Reachable p params (initial p params) :=
  fun _ => .entry ⟨rfl,rfl⟩

def walk (p : Program) (params : Nat) : (fuel : Nat) →
    {q : Point // Reachable p params q} →
    List {q : Point // Reachable p params q}
  | 0,q => [q]
  | fuel+1,q =>
    match step p q.val with
    | none => [q]
    | some ⟨post,edge⟩ =>
      q :: walk p params fuel ⟨post,fun inputs =>
        .step (q.property inputs) (edge inputs)⟩

def cuts (p : Program) (params : Nat) : List Point :=
  (walk p params p.code.length ⟨initial p params,initial_reachable p params⟩).map Subtype.val

theorem every_cut_reachable {p params q} (member : q ∈ cuts p params) :
    Reachable p params q := by
  obtain ⟨cut,_member,same⟩ := List.mem_map.mp member
  exact same ▸ cut.property

#print axioms live_head
#print axioms slots_get
#print axioms get_sound
#print axioms slots_set
#print axioms vacant_sound
#print axioms put_sound
#print axioms take_sound
#print axioms no_loans
#print axioms no_vectors
#print axioms row
#print axioms step
#print axioms initial_reachable
#print axioms every_cut_reachable
end Vva.LowerParamIR
