import IRStepConcrete

/-! A proof-carrying executable *test driver* for the concrete relation.
    It chooses one allocation outcome/address; every selected edge comes
    with its operational derivation. Universal safety quantifies over the
    relation, not the driver's choices or fuel. -/
namespace Vva.IRStepConcrete
open IRStep

def inspect (x : Option α) : Option {v : α // x = some v} :=
  match x with
  | none => none
  | some v => some ⟨v,rfl⟩

def require (q : Prop) [Decidable q] : Option (PLift q) :=
  if h : q then some ⟨h⟩ else none

def requireNone (x : Option α) : Option (PLift (x = none)) :=
  match x with
  | none => some ⟨rfl⟩
  | some _ => none

/-- Proof-carrying choices for the executable witness. Allocation choices
    do not constrain the relational semantics. -/
structure Choices where
  failAt : Option Nat := none
  address : Nat := 1024

def chooseOp (p : Program) (pc : Nat) (s : Concrete) (ch : Choices) :
    (op : IRStep.Op) → Option {c : Cut // Executes p pc s (.op op) c}
  | .literal d n => do
    let ⟨decl,hd⟩ ← inspect p.locals[d]?
    let ⟨scalar⟩ ← require (decl.ty.scalar = true)
    let ⟨ys,out⟩ ← inspect (put s.slots d (.word decl.ty (BitVec.ofNat 64 n) .plain))
    return ⟨normal pc s ys,.literal hd scalar out⟩
  | .unit d => do
    let ⟨ys,out⟩ ← inspect (put s.slots d .unit)
    return ⟨normal pc s ys,.unit out⟩
  | .copy d a => do
    let ⟨v,read⟩ ← inspect (s.get a)
    let ⟨copyable⟩ ← require (v.ty.copyable = true)
    let ⟨perm⟩ ← require (hasExclusive s a = false)
    let ⟨ys,out⟩ ← inspect (put s.slots d v)
    return ⟨normal pc s ys,.copy read copyable perm out⟩
  | .move d a assign => do
    let ⟨srcPerm⟩ ← require (hasLoan s a = false)
    let ⟨dstPerm⟩ ← require (hasLoan s d = false)
    let ⟨v,read⟩ ← inspect (s.get a)
    let ⟨xs,consumed⟩ ← inspect (take s.slots a)
    let ⟨decl,hd⟩ ← inspect p.locals[d]?
    let ⟨typed⟩ ← require (v.ty = decl.ty)
    if h : assign = true then
      match live : s.get d with
      | none =>
        let ⟨ys,out⟩ ← inspect (put (movedSlots xs a v) d v)
        return ⟨normal pc s ys,.moveInit srcPerm dstPerm read consumed hd typed (Or.inr live) out⟩
      | some old =>
        let ⟨oldTyped⟩ ← require (old.ty = decl.ty)
        let ⟨mutable⟩ ← require (decl.mutable = true)
        let ⟨writable⟩ ← require (decl.ty.overwritable = true)
        return ⟨normal pc s ((movedSlots xs a v).set d (some v)),
          h ▸ Executes.assign srcPerm dstPerm read consumed hd typed oldTyped live mutable writable⟩
    else
      let ⟨ys,out⟩ ← inspect (put (movedSlots xs a v) d v)
      return ⟨normal pc s ys,.moveInit srcPerm dstPerm read consumed hd typed
        (Or.inl (by cases assign <;> simp_all)) out⟩
  | .drop a => do
    let ⟨v,read⟩ ← inspect (s.get a)
    let ⟨perm⟩ ← require (hasLoan s a = false)
    let ⟨xs,consumed⟩ ← inspect (take s.slots a)
    return ⟨⟨.normal,pc+1,discard s xs v,if isVector v then .dispose else .keep⟩,
      .drop read perm consumed⟩
  | .arith d a b op => do
    let ⟨decl,hd⟩ ← inspect p.locals[d]?
    let ⟨scalar⟩ ← require (decl.ty.scalar = true)
    let ⟨.word tx x sx,l⟩ ← inspect (s.get a) | none
    let ⟨.word ty y sy,r⟩ ← inspect (s.get b) | none
    let ⟨ex⟩ ← require (tx = decl.ty)
    let ⟨ey⟩ ← require (ty = decl.ty)
    have left : s.get a = some (.word decl.ty x sx) := by simpa only [ex] using l
    have right : s.get b = some (.word decl.ty y sy) := by simpa only [ey] using r
    let ⟨xs,consumed⟩ ← inspect (takeTwo s.slots a b)
    let n := mathArith op (wordInt decl.ty x) (wordInt decl.ty y)
    if fits : inWord decl.ty n = true then
      let ⟨ys,out⟩ ← inspect (put xs d (.word decl.ty (BitVec.ofInt 64 n) (sx.combine sy)))
      return ⟨normal pc s ys,.arith hd scalar left right consumed fits out⟩
    else
      let ⟨empty⟩ ← require (vacant xs d = true)
      return ⟨trapped p pc s .arithmetic,.arithTrap hd scalar left right consumed empty
        (by cases he : inWord decl.ty n <;> simp_all)⟩
  | .cmp d a b op => do
    let ⟨decl,ha⟩ ← inspect p.locals[a]?
    let ⟨scalar⟩ ← require (decl.ty.scalar = true)
    let ⟨.word tx x sx,l⟩ ← inspect (s.get a) | none
    let ⟨.word ty y sy,r⟩ ← inspect (s.get b) | none
    let ⟨ex⟩ ← require (tx = decl.ty)
    let ⟨ey⟩ ← require (ty = decl.ty)
    have left : s.get a = some (.word decl.ty x sx) := by simpa only [ex] using l
    have right : s.get b = some (.word decl.ty y sy) := by simpa only [ey] using r
    let ⟨xs,consumed⟩ ← inspect (takeTwo s.slots a b)
    let ⟨ys,out⟩ ← inspect (put xs d (.flag (compareWord decl.ty op x y)))
    return ⟨normal pc s ys,.cmp ha scalar left right consumed out⟩
  | .not d a => do
    let ⟨.flag b,read⟩ ← inspect (s.get a) | none
    let ⟨xs,consumed⟩ ← inspect (take s.slots a)
    let ⟨ys,out⟩ ← inspect (put xs d (.flag (!b)))
    return ⟨normal pc s ys,.not read consumed out⟩
  | .readSlice d base ix => do
    let ⟨mode⟩ ← require (p.mode = .point)
    let ⟨.slice desc,read⟩ ← inspect (s.get base) | none
    let ⟨.word .usize k .plain,index⟩ ← inspect (s.get ix) | none
    if inside : k.toNat < desc.extent.toNat then
      let ⟨w,element⟩ ← inspect desc.elements[desc.address.first+k.toNat]?
      let ⟨ys,out⟩ ← inspect (put s.slots d (.word .i64 w .plain))
      return ⟨normal pc s ys,.readSlice mode read index inside element out⟩
    else
      let ⟨empty⟩ ← require (vacant s.slots d = true)
      return ⟨trapped p pc s .bounds,.sliceTrap mode read index (Nat.le_of_not_gt inside) empty⟩
  | .newVec d => do
    let ⟨mode⟩ ← require (p.mode = .vector)
    let ⟨fresh⟩ ← require (s.created = false)
    let ⟨unowned⟩ ← requireNone s.backing
    let ⟨ys,out⟩ ← inspect (put s.slots d .vector)
    return ⟨⟨.normal,pc+1,{s with slots := ys,backing := some ⟨0,[]⟩,created := true},.new⟩,
      .newVec mode fresh unowned out⟩
  | .item d a => do
    let ⟨mode⟩ ← require (p.mode = .vector)
    let ⟨.word .i64 w _tag,read⟩ ← inspect (s.get a) | none
    let ⟨xs,consumed⟩ ← inspect (take s.slots a)
    let ⟨ys,out⟩ ← inspect (put xs d (.item w))
    return ⟨normal pc s ys,.item mode read consumed out⟩
  | .borrow d base exclusive none => do
    let ⟨mode⟩ ← require (p.mode = .vector)
    let ⟨.vector,read⟩ ← inspect (s.get base) | none
    let ⟨perm⟩ ← require ((if exclusive then hasLoan s base else hasExclusive s base) = false)
    let ⟨b,back⟩ ← inspect s.backing
    let ⟨ys,out⟩ ← inspect (put s.slots d (.loan base exclusive none b.words.length))
    return ⟨normal pc s ys,.borrow mode read perm back out⟩
  | .borrow d base false (some ix) => do
    let ⟨mode⟩ ← require (p.mode = .vector)
    let ⟨.vector,read⟩ ← inspect (s.get base) | none
    let ⟨perm⟩ ← require (hasExclusive s base = false)
    let ⟨b,back⟩ ← inspect s.backing
    let ⟨.word .usize k tag,index⟩ ← inspect (s.get ix) | none
    if inside : k.toNat < b.words.length then
      let ⟨ys,out⟩ ← inspect (put s.slots d (.loan base false (some k.toNat) b.words.length))
      return ⟨normal pc s ys,.borrowIndex mode read perm back index inside out⟩
    else
      return ⟨trapped p pc s .bounds,.borrowTrap mode read perm back index (Nat.le_of_not_gt inside)⟩
  | .borrow _ _ true (some _) => none -- not a decoded row
  | .len d a => do
    let ⟨mode⟩ ← require (p.mode = .vector)
    let ⟨.loan base false none rev,r⟩ ← inspect (s.get a) | none
    let ⟨.vector,owner⟩ ← inspect (s.get base) | none
    let ⟨b,back⟩ ← inspect s.backing
    let ⟨same⟩ ← require (rev = b.words.length)
    have read : s.get a = some (.loan base false none b.words.length) := by simpa only [same] using r
    let ⟨fits⟩ ← require (b.words.length < 2^64)
    let ⟨xs,consumed⟩ ← inspect (take s.slots a)
    let ⟨ys,out⟩ ← inspect (put xs d (.word .usize (BitVec.ofNat 64 b.words.length)
      (.seen base b.words.length)))
    return ⟨normal pc s ys,.len mode read owner back fits consumed out⟩
  | .push d a b => do
    let ⟨mode⟩ ← require (p.mode = .vector)
    let ⟨.loan base true none rev,r⟩ ← inspect (s.get a) | none
    let ⟨.item w,item⟩ ← inspect (s.get b) | none
    let ⟨.vector,owner⟩ ← inspect (s.get base) | none
    let ⟨backing,back⟩ ← inspect s.backing
    let ⟨same⟩ ← require (rev = backing.words.length)
    have recv : s.get a = some (.loan base true none backing.words.length) := by simpa only [same] using r
    let ⟨xs,consumed⟩ ← inspect (takeTwo s.slots a b)
    let ⟨perm⟩ ← require (xs.any (loanOf base false) = false)
    if fail : ch.failAt = some backing.words.length ∧ backing.words.length = backing.capacity then
      let ⟨empty⟩ ← require (vacant xs d = true)
      return ⟨trapped p pc s .allocation (.failedPush w.toNat),
        .pushTrap mode recv item owner back consumed perm empty fail.2⟩
    else
      let ⟨ys,out⟩ ← inspect (put xs d .unit)
      return ⟨⟨.normal,pc+1,{s with slots := ys,backing := some (backing.append w (ch.address + 1024*backing.words.length))},.append w.toNat⟩,
        .push mode recv item owner back consumed perm out⟩
  | .readVec d base ix => do
    let ⟨mode⟩ ← require (p.mode = .vector)
    let ⟨.vector,read⟩ ← inspect (s.get base) | none
    let ⟨perm⟩ ← require (hasExclusive s base = false)
    let ⟨b,back⟩ ← inspect s.backing
    let ⟨.word .usize k tag,index⟩ ← inspect (s.get ix) | none
    match element : b.words[k.toNat]? with
    | some w =>
      let ⟨ys,out⟩ ← inspect (put s.slots d (.word .i64 w .plain))
      return ⟨normal pc s ys,.readVec mode read perm back index element out⟩
    | none => return ⟨trapped p pc s .bounds,.vecTrap mode read perm back index element⟩
  | .readLoan d a => do
    let ⟨mode⟩ ← require (p.mode = .vector)
    let ⟨.loan base false (some i) rev,r⟩ ← inspect (s.get a) | none
    let ⟨.vector,owner⟩ ← inspect (s.get base) | none
    let ⟨b,back⟩ ← inspect s.backing
    let ⟨same⟩ ← require (rev = b.words.length)
    have read : s.get a = some (.loan base false (some i) b.words.length) := by simpa only [same] using r
    let ⟨w,element⟩ ← inspect b.words[i]?
    let ⟨ys,out⟩ ← inspect (put s.slots d (.word .i64 w .plain))
    return ⟨normal pc s ys,.readLoan mode read owner back element out⟩

def chooseRow (p : Program) (pc : Nat) (s : Concrete) (ch : Choices) :
    (row : IRStep.Instr) → Option {c : Cut // Executes p pc s row c}
  | .op op => chooseOp p pc s ch op
  | .branch a yes no => do
    let ⟨.flag b,read⟩ ← inspect (s.get a) | none
    let ⟨xs,consumed⟩ ← inspect (take s.slots a)
    return ⟨⟨if b then .yes else .no,if b then yes else no,{s with slots := xs},.keep⟩,
      .branch read consumed⟩
  | .jump kind q => some ⟨⟨kind,q,s,.keep⟩,.jump kind q⟩
  | .ret a => do
    let ⟨.word .i64 w _tag,read⟩ ← inspect (s.get a) | none
    let ⟨xs,consumed⟩ ← inspect (take s.slots a)
    let ⟨empty⟩ ← require (xs.all Option.isNone = true)
    let ⟨released⟩ ← requireNone s.backing
    return ⟨⟨.returned,returnPC p,{s with slots := xs,outcome := .returned w},.keep⟩,
      .ret read consumed empty released⟩

def chooseStep (p : Program) (pc : Nat) (s : Concrete) (ch : Choices) :
    Option {c : Cut // Step p pc s c} := do
  let ⟨running⟩ ← require (s.outcome = .running)
  let ⟨row,code⟩ ← inspect p.code[pc]?
  let ⟨c,ran⟩ ← chooseRow p pc s ch row
  return ⟨c,⟨running,row,code,ran⟩⟩

open PointFacts

def Extends (p : Program) (pc : Nat) (s : Concrete) (last : Nat × Concrete) : Prop :=
  ∀ start, Reach start (Edge p) pc s → Reach start (Edge p) last.1 last.2

def advance (p : Program) (ch : Choices) : (fuel pc : Nat) → (s : Concrete) →
    {last : Nat × Concrete // Extends p pc s last}
  | 0,pc,s => ⟨(pc,s),fun _ path => path⟩
  | fuel+1,pc,s =>
    match chooseStep p pc s ch with
    | none => ⟨(pc,s),fun _ path => path⟩
    | some ⟨c,ran⟩ =>
      let ⟨last,path⟩ := advance p ch fuel c.target c.post
      ⟨last,fun start before => path start (.step before ⟨c,ran,rfl,rfl⟩)⟩

theorem advance_reachable {p cut pc s} (ch : Choices) (fuel : Nat)
    (path : Reach (Start p cut) (Edge p) pc s) :
    Reach (Start p cut) (Edge p) (advance p ch fuel pc s).val.1
      (advance p ch fuel pc s).val.2 :=
  (advance p ch fuel pc s).property _ path

#print axioms advance_reachable
end Vva.IRStepConcrete
