import IRStep
import PointRead

/-! Concrete selected-function semantics. The machine stores full words, not
ranks. The single admitted vector owns an ordered backing and retains its
address across nonallocating appends. Stamps are ghost provenance, not
runtime bounds guards. A fault records the pre-instruction observation:
there is no continuation or unwinding from that cut. -/
namespace Vva.IRStepConcrete
open IRStep

structure Slice where
  address : PointRead.Address
  extent : Word
  elements : List Word

structure Backing where
  address : Nat
  words : List Word

def Backing.capacity (b : Backing) : Nat := capacityAt b.words.length
def Backing.append (b : Backing) (w : Word) (address : Nat) : Backing :=
  ⟨if b.words.length == b.capacity then address else b.address, b.words ++ [w]⟩

inductive Val where
  | unit
  | flag (b : Bool)
  | word (ty : Ty) (bits : Word) (stamp : Stamp)
  | slice (desc : Slice)
  | item (bits : Word)
  | vector
  | loan (owner : Nat) (exclusive : Bool) (index : Option Nat) (revision : Nat)

def Val.ty : Val → Ty
  | .unit => .unit
  | .flag _ => .flag
  | .word t _ _ => t
  | .slice _ => .slice
  | .item _ => .item
  | .vector => .vec
  | .loan _ _ (some _) _ => .sharedItem
  | .loan _ true none _ => .mutVec
  | .loan _ false none _ => .sharedVec

inductive Fault where | arithmetic | bounds | allocation deriving DecidableEq
inductive Outcome where | running | trapped (why : Fault) | returned (bits : Word)
  deriving DecidableEq

abbrev Slots := List (Option Val)

structure Concrete where
  slots : Slots
  backing : Option Backing
  created : Bool
  outcome : Outcome := .running

def Concrete.get (s : Concrete) (a : Nat) : Option Val := s.slots[a]?.join

def take (xs : Slots) (a : Nat) : Option Slots := do
  let _ ← xs[a]?.join
  return xs.set a none

def takeTwo (xs : Slots) (a b : Nat) : Option Slots := do
  let ys ← take xs a
  take ys b

def vacant (xs : Slots) (d : Nat) : Bool :=
  match xs[d]? with | some none => true | _ => false

def put (xs : Slots) (d : Nat) (v : Val) : Option Slots :=
  if vacant xs d then some (xs.set d (some v)) else none

def isVector : Val → Bool | .vector => true | _ => false

def loanOf (base : Nat) (exclusiveOnly : Bool) : Option Val → Bool
  | some (.loan owner exclusive _ _) => owner == base && (!exclusiveOnly || exclusive)
  | _ => false

def hasLoan (s : Concrete) (base : Nat) : Bool := s.slots.any (loanOf base false)
def hasExclusive (s : Concrete) (base : Nat) : Bool := s.slots.any (loanOf base true)

def invalidate (xs : Slots) (base : Nat) : Slots :=
  xs.map fun v => match v with
    | some (.word ty w (.seen owner _)) =>
      if owner == base then some (.word ty w .conflict) else v
    | _ => v

def movedSlots (xs : Slots) (a : Nat) (v : Val) : Slots :=
  if isVector v then invalidate xs a else xs

def discard (s : Concrete) (xs : Slots) (v : Val) : Concrete :=
  { s with slots := xs, backing := if isVector v then none else s.backing }

structure Cut where
  kind : EdgeKind
  target : Nat
  post : Concrete
  delta : Delta := .keep

def normal (pc : Nat) (s : Concrete) (xs : Slots) : Cut :=
  ⟨.normal,pc+1,{s with slots := xs},.keep⟩

def trapped (p : Program) (pc : Nat) (s : Concrete) (why : Fault)
    (delta : Delta := .keep) : Cut :=
  ⟨.trap,trapPC p pc,{s with outcome := .trapped why},delta⟩

/-- The exact operands are consumed in source order. The trap is a
    terminal observation, not a new live frame after partial consumption. -/
inductive Executes (p : Program) (pc : Nat) (s : Concrete) : IRStep.Instr → Cut → Prop where
  | literal {d n decl ys}
      (hd : p.locals[d]? = some decl) (scalar : decl.ty.scalar = true)
      (out : put s.slots d (.word decl.ty (BitVec.ofNat 64 n) .plain) = some ys) :
      Executes p pc s (.op (.literal d n)) (normal pc s ys)
  | unit {d ys} (out : put s.slots d .unit = some ys) :
      Executes p pc s (.op (.unit d)) (normal pc s ys)
  | copy {d a v ys}
      (read : s.get a = some v) (copyable : v.ty.copyable = true)
      (perm : hasExclusive s a = false)
      (out : put s.slots d v = some ys) :
      Executes p pc s (.op (.copy d a)) (normal pc s ys)
  | moveInit {d a assign v xs ys decl}
      (srcPerm : hasLoan s a = false) (dstPerm : hasLoan s d = false)
      (read : s.get a = some v) (consumed : take s.slots a = some xs)
      (hd : p.locals[d]? = some decl) (typed : v.ty = decl.ty)
      (empty : assign = false ∨ s.get d = none)
      (out : put (movedSlots xs a v) d v = some ys) :
      Executes p pc s (.op (.move d a assign)) (normal pc s ys)
  | assign {d a v old xs decl}
      (srcPerm : hasLoan s a = false) (dstPerm : hasLoan s d = false)
      (read : s.get a = some v) (consumed : take s.slots a = some xs)
      (hd : p.locals[d]? = some decl) (typed : v.ty = decl.ty)
      (oldTyped : old.ty = decl.ty) (live : s.get d = some old)
      (mutable : decl.mutable = true)
      (writable : decl.ty.overwritable = true) :
      Executes p pc s (.op (.move d a true))
        (normal pc s ((movedSlots xs a v).set d (some v)))
  | drop {a v xs} (read : s.get a = some v) (perm : hasLoan s a = false)
      (consumed : take s.slots a = some xs) :
      Executes p pc s (.op (.drop a))
        ⟨.normal,pc+1,discard s xs v,if isVector v then .dispose else .keep⟩
  | arith {d a b op decl x y sx sy xs ys}
      (hd : p.locals[d]? = some decl) (scalar : decl.ty.scalar = true)
      (left : s.get a = some (.word decl.ty x sx))
      (right : s.get b = some (.word decl.ty y sy))
      (consumed : takeTwo s.slots a b = some xs)
      (fits : inWord decl.ty (mathArith op (wordInt decl.ty x) (wordInt decl.ty y)) = true)
      (out : put xs d (.word decl.ty (BitVec.ofInt 64
        (mathArith op (wordInt decl.ty x) (wordInt decl.ty y))) (sx.combine sy)) = some ys) :
      Executes p pc s (.op (.arith d a b op)) (normal pc s ys)
  | arithTrap {d a b op decl x y sx sy xs}
      (hd : p.locals[d]? = some decl) (scalar : decl.ty.scalar = true)
      (left : s.get a = some (.word decl.ty x sx))
      (right : s.get b = some (.word decl.ty y sy))
      (consumed : takeTwo s.slots a b = some xs)
      (empty : vacant xs d = true)
      (fails : inWord decl.ty (mathArith op (wordInt decl.ty x) (wordInt decl.ty y)) = false) :
      Executes p pc s (.op (.arith d a b op)) (trapped p pc s .arithmetic)
  | cmp {d a b op decl x y sx sy xs ys}
      (ha : p.locals[a]? = some decl) (scalar : decl.ty.scalar = true)
      (left : s.get a = some (.word decl.ty x sx))
      (right : s.get b = some (.word decl.ty y sy))
      (consumed : takeTwo s.slots a b = some xs)
      (out : put xs d (.flag (compareWord decl.ty op x y)) = some ys) :
      Executes p pc s (.op (.cmp d a b op)) (normal pc s ys)
  | not {d a b xs ys} (read : s.get a = some (.flag b))
      (consumed : take s.slots a = some xs) (out : put xs d (.flag (!b)) = some ys) :
      Executes p pc s (.op (.not d a)) (normal pc s ys)
  | readSlice {d base ix desc k w ys}
      (mode : p.mode = .point) (read : s.get base = some (.slice desc))
      (index : s.get ix = some (.word .usize k .plain))
      (inside : k.toNat < desc.extent.toNat)
      (element : desc.elements[desc.address.first+k.toNat]? = some w)
      (out : put s.slots d (.word .i64 w .plain) = some ys) :
      Executes p pc s (.op (.readSlice d base ix)) (normal pc s ys)
  | sliceTrap {d base ix desc k}
      (mode : p.mode = .point) (read : s.get base = some (.slice desc))
      (index : s.get ix = some (.word .usize k .plain))
      (outside : desc.extent.toNat ≤ k.toNat) (empty : vacant s.slots d = true) :
      Executes p pc s (.op (.readSlice d base ix)) (trapped p pc s .bounds)
  | newVec {d ys} (mode : p.mode = .vector)
      (fresh : s.created = false) (unowned : s.backing = none)
      (out : put s.slots d .vector = some ys) :
      Executes p pc s (.op (.newVec d))
        ⟨.normal,pc+1,{s with slots := ys, backing := some ⟨0,[]⟩, created := true},.new⟩
  | item {d a w tag xs ys} (mode : p.mode = .vector)
      (read : s.get a = some (.word .i64 w tag))
      (consumed : take s.slots a = some xs) (out : put xs d (.item w) = some ys) :
      Executes p pc s (.op (.item d a)) (normal pc s ys)
  | borrow {d base exclusive backing ys} (mode : p.mode = .vector)
      (read : s.get base = some .vector)
      (perm : (if exclusive then hasLoan s base else hasExclusive s base) = false)
      (back : s.backing = some backing)
      (out : put s.slots d (.loan base exclusive none backing.words.length) = some ys) :
      Executes p pc s (.op (.borrow d base exclusive none)) (normal pc s ys)
  | borrowIndex {d base ix backing k tag ys} (mode : p.mode = .vector)
      (read : s.get base = some .vector) (perm : hasExclusive s base = false)
      (back : s.backing = some backing) (index : s.get ix = some (.word .usize k tag))
      (inside : k.toNat < backing.words.length)
      (out : put s.slots d (.loan base false (some k.toNat) backing.words.length) = some ys) :
      Executes p pc s (.op (.borrow d base false (some ix))) (normal pc s ys)
  | borrowTrap {d base ix backing k tag} (mode : p.mode = .vector)
      (read : s.get base = some .vector) (perm : hasExclusive s base = false)
      (back : s.backing = some backing) (index : s.get ix = some (.word .usize k tag))
      (outside : backing.words.length ≤ k.toNat) :
      Executes p pc s (.op (.borrow d base false (some ix))) (trapped p pc s .bounds)
  | len {d a base backing xs ys} (mode : p.mode = .vector)
      (read : s.get a = some (.loan base false none backing.words.length))
      (owner : s.get base = some .vector) (back : s.backing = some backing)
      (fits : backing.words.length < 2^64)
      (consumed : take s.slots a = some xs)
      (out : put xs d (.word .usize (BitVec.ofNat 64 backing.words.length)
        (.seen base backing.words.length)) = some ys) :
      Executes p pc s (.op (.len d a)) (normal pc s ys)
  | push {d a b base backing w xs ys address} (mode : p.mode = .vector)
      (recv : s.get a = some (.loan base true none backing.words.length))
      (item : s.get b = some (.item w)) (owner : s.get base = some .vector)
      (back : s.backing = some backing) (consumed : takeTwo s.slots a b = some xs)
      (perm : xs.any (loanOf base false) = false)
      (out : put xs d .unit = some ys) :
      Executes p pc s (.op (.push d a b))
        ⟨.normal,pc+1,{s with slots := ys, backing := some (backing.append w address)},.append w.toNat⟩
  | pushTrap {d a b base backing w xs} (mode : p.mode = .vector)
      (recv : s.get a = some (.loan base true none backing.words.length))
      (item : s.get b = some (.item w)) (owner : s.get base = some .vector)
      (back : s.backing = some backing) (consumed : takeTwo s.slots a b = some xs)
      (perm : xs.any (loanOf base false) = false) (empty : vacant xs d = true)
      (full : backing.words.length = backing.capacity) :
      Executes p pc s (.op (.push d a b)) (trapped p pc s .allocation (.failedPush w.toNat))
  | readVec {d base ix backing k tag w ys} (mode : p.mode = .vector)
      (read : s.get base = some .vector) (perm : hasExclusive s base = false)
      (back : s.backing = some backing) (index : s.get ix = some (.word .usize k tag))
      (element : backing.words[k.toNat]? = some w)
      (out : put s.slots d (.word .i64 w .plain) = some ys) :
      Executes p pc s (.op (.readVec d base ix)) (normal pc s ys)
  | vecTrap {d base ix backing k tag} (mode : p.mode = .vector)
      (read : s.get base = some .vector) (perm : hasExclusive s base = false)
      (back : s.backing = some backing) (index : s.get ix = some (.word .usize k tag))
      (outside : backing.words[k.toNat]? = none) :
      Executes p pc s (.op (.readVec d base ix)) (trapped p pc s .bounds)
  | readLoan {d a base backing i w ys} (mode : p.mode = .vector)
      (read : s.get a = some (.loan base false (some i) backing.words.length))
      (owner : s.get base = some .vector) (back : s.backing = some backing)
      (element : backing.words[i]? = some w)
      (out : put s.slots d (.word .i64 w .plain) = some ys) :
      Executes p pc s (.op (.readLoan d a)) (normal pc s ys)
  | branch {a yes no b xs} (read : s.get a = some (.flag b))
      (consumed : take s.slots a = some xs) :
      Executes p pc s (.branch a yes no)
        ⟨if b then .yes else .no,if b then yes else no,{s with slots := xs},.keep⟩
  | jump (kind : EdgeKind) (q : Nat) :
      Executes p pc s (.jump kind q) ⟨kind,q,s,.keep⟩
  | ret {a w tag xs} (read : s.get a = some (.word .i64 w tag))
      (consumed : take s.slots a = some xs) (empty : xs.all Option.isNone = true)
      (released : s.backing = none) :
      Executes p pc s (.ret a)
        ⟨.returned,returnPC p,{s with slots := xs, outcome := .returned w},.keep⟩

def Step (p : Program) (pc : Nat) (s : Concrete) (t : Cut) : Prop :=
  s.outcome = .running ∧ ∃ row, p.code[pc]? = some row ∧ Executes p pc s row t

def Edge (p : Program) (pc : Nat) (s : Concrete) (q : Nat) (u : Concrete) : Prop :=
  ∃ t, Step p pc s t ∧ q = t.target ∧ u = t.post

def entrySlots (p : Program) : Slots := List.replicate p.locals.length none

/-- The only point entry is the incoming shared descriptor and count.
    The backing is immutable throughout this selected invocation. -/
inductive Entry (p : Program) (cut : Nat) : Concrete → Prop where
  | point (desc : Slice) (count : Word)
      (mode : p.mode = .point) (fixed : cut = count.toNat)
      (contract : count.toNat ≤ desc.extent.toNat)
      (storage : desc.address.first + desc.extent.toNat ≤ desc.elements.length)
      (permission : desc.address.ref.permission = .shared) :
      Entry p cut ⟨((entrySlots p).set 0 (some (.slice desc))).set 1
        (some (.word .usize count .plain)),none,false,.running⟩
  | vector (mode : p.mode = .vector) :
      Entry p cut ⟨entrySlots p,none,false,.running⟩

def Start (p : Program) (cut : Nat) (pc : Nat) (s : Concrete) : Prop :=
  pc = 0 ∧ Entry p cut s

def eraseNumber (mode : Mode) (cut : Nat) (ty : Ty) (w : Word) : Number :=
  match mode with
  | .vector => .exact w.toNat
  | .point => if ty == .usize then .rank (rankOf cut w.toNat) else .opaque

def eraseVal (mode : Mode) (cut : Nat) : Val → IRStep.Value
  | .unit => .unit
  | .flag b => .flag b
  | .word ty w tag => .num (eraseNumber mode cut ty w) tag
  | .slice d => .slice (rankOf cut d.extent.toNat)
  | .item w => .item w.toNat
  | .vector => .vector
  | .loan base exclusive index rev => .loan base exclusive index rev

def eraseSlots (mode : Mode) (cut : Nat) (xs : Slots) : IRStep.Slots :=
  xs.map (Option.map (eraseVal mode cut))

def erase (mode : Mode) (cut : Nat) (s : Concrete) : IRStep.State :=
  ⟨eraseSlots mode cut s.slots,s.backing.map (fun b => b.words.map BitVec.toNat),s.created⟩

def Refines (p : Program) (cut : Nat) (s : Concrete) (a : IRStep.State) : Prop :=
  a = erase p.mode cut s

end Vva.IRStepConcrete
