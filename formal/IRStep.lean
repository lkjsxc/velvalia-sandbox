import IRStepDecode
import PointFacts

/-! One instruction at a time, with explicit normal, conditional, backedge,
    return and trap cuts. The numeric domain is exact on closed 64-bit word patterns
    (signed interpretation is determined by the decoded type) and a conservative three-way order quotient for arbitrary slice
    arguments. The latter has a fixed cut (the incoming count), not a
    loop-iteration-specific symbolic name. -/
namespace Vva.IRStep
open PointFacts

inductive Rank where | below | equal | above deriving DecidableEq, Repr

def Rank.code : Rank → Nat
  | .below => 0 | .equal => 1 | .above => 2

def rankOf (cut n : Nat) : Rank :=
  if n < cut then .below else if n = cut then .equal else .above

def Rank.represents (r : Rank) (cut n : Nat) : Prop :=
  match r with
  | .below => n < cut
  | .equal => n = cut
  | .above => cut < n

theorem rank_complete (cut n : Nat) : (rankOf cut n).represents cut n := by
  by_cases h : n < cut
  · simp [rankOf,h,Rank.represents]
  · by_cases eq : n = cut
    · simp [rankOf,h,eq,Rank.represents]
    · simp [rankOf,h,eq,Rank.represents]
      omega

theorem rank_strict {a b : Rank} {cut x y : Nat}
    (ha : a.represents cut x) (hb : b.represents cut y)
    (h : a.code < b.code) : x < y := by
  cases a <;> cases b <;> simp_all [Rank.represents,Rank.code] <;> omega

inductive Number where
  | exact (n : Nat)
  | rank (r : Rank)
  | opaque
  deriving DecidableEq, Repr

/-- Stamp identifies the vector owner and its initialized extent revision.
    In this fragment pushes are the only mutation and only one vector may
    be created; every append increments the revision, even without moving.
    Moving the owner to another slot also invalidates the old stamp. -/
inductive Stamp where
  | plain
  | seen (owner revision : Nat)
  | conflict
  deriving DecidableEq, Repr

def Stamp.combine (a b : Stamp) : Stamp :=
  if a == .plain then b else if b == .plain || a == b then a else .conflict

inductive Value where
  | unit | flag (b : Bool)
  | num (n : Number) (stamp : Stamp)
  | slice (extent : Rank)
  | item (n : Nat)
  | vector
  | loan (owner : Nat) (exclusive : Bool) (index : Option Nat) (revision : Nat)
  deriving DecidableEq, Repr

abbrev Slots := List (Option Value)

structure State where
  slots : Slots
  contents : Option (List Nat)
  created : Bool
  deriving DecidableEq, Repr

def State.get (s : State) (a : Nat) : Option Value := s.slots[a]?.join

def consume (xs : Slots) (a : Nat) : Option Slots := do
  let _ ← xs[a]?.join
  return xs.set a none

def put (xs : Slots) (d : Nat) (v : Value) : Option Slots := do
  guard (xs[d]? == some none)
  return xs.set d (some v)

def consumes (xs : Slots) (as : List Nat) : Option Slots :=
  as.foldlM consume xs

def loanOf (base : Nat) (exclusiveOnly : Bool) : Option Value → Bool
  | some (.loan owner exclusive _ _) => owner == base && (!exclusiveOnly || exclusive)
  | _ => false

def hasLoan (s : State) (base : Nat) : Bool := s.slots.any (loanOf base false)
def hasExclusive (s : State) (base : Nat) : Bool := s.slots.any (loanOf base true)

def invalidate (xs : Slots) (base : Nat) : Slots :=
  xs.map (fun v => match v with
    | some (.num n (.seen owner _)) =>
      if owner == base then some (.num n .conflict) else v
    | _ => v)

def Rank.choices : List Rank := [.below,.equal,.above]

def numbers (p : Program) (d n : Nat) : List Number :=
  match p.mode with
  | .vector => [.exact n]
  | .point => if (p.locals[d]?).map Decl.ty == some .usize then Rank.choices.map .rank else [.opaque]

def cmpNat (op : Comparison) (x y : Nat) : Bool :=
  match op with
  | .lt => decide (x < y)
  | .le => decide (x ≤ y)

def compare (op : Comparison) (x y : Number) : List Bool :=
  match x,y with
  | .exact a,.exact b => [cmpNat op a b]
  | .rank a,.rank b =>
    if a == b && a != .equal then [false,true] else [cmpNat op a.code b.code]
  | _,_ => [false,true]

/-- The quotient does not constrain two words on the same side of the cut.
    Equal-rank non-singletons take both outcomes. -/
theorem compare_rank_sound (op : Comparison) {a b : Rank} {cut x y : Nat}
    (ha : a.represents cut x) (hb : b.represents cut y) :
    cmpNat op x y ∈ compare op (.rank a) (.rank b) := by
  cases a <;> cases b <;> cases op <;>
    simp_all [Rank.represents,Rank.code,compare,cmpNat] <;> omega

/-- Mathematical interpretation of the exact bits at a typed scalar slot.
    The checked result is constructed only after checking its full-width
    signed or unsigned range. Negative signed results are normal words. -/
def wordInt (ty : Ty) (w : Word) : Int :=
  if ty == .i64 then w.toInt else Int.ofNat w.toNat

def mathArith (op : Arith) (x y : Int) : Int :=
  match op with | .add => x+y | .sub => x-y | .mul => x*y

def inWord (ty : Ty) (n : Int) : Bool :=
  if ty == .i64 then decide (-(2^63 : Int) ≤ n ∧ n < 2^63)
  else decide (0 ≤ n ∧ n < 2^64)

def checkedWord (ty : Ty) (op : Arith) (x y : Word) : Option Word :=
  let n := mathArith op (wordInt ty x) (wordInt ty y)
  if inWord ty n then some (BitVec.ofInt 64 n) else none

def compareWord (ty : Ty) (op : Comparison) (x y : Word) : Bool :=
  if ty == .i64 then
    match op with
    | .lt => decide (x.toInt < y.toInt)
    | .le => decide (x.toInt ≤ y.toInt)
  else cmpNat op x.toNat y.toNat

def compareTyped (ty : Ty) (op : Comparison) (x y : Number) : List Bool :=
  match x,y with
  | .exact a,.exact b => [compareWord ty op (BitVec.ofNat 64 a) (BitVec.ofNat 64 b)]
  | _,_ => compare op x y

/-- The exact domain interprets the full word pattern using the decoded
    scalar type. The quotient includes every normal rank and the trap. -/
def arithmetic (p : Program) (d : Nat) (op : Arith) (x y : Number) :
    Option (List Number × Bool) := do
  let ty ← p.locals[d]?
  match x,y with
  | .exact a,.exact b =>
    match checkedWord ty.ty op (BitVec.ofNat 64 a) (BitVec.ofNat 64 b) with
    | some w => some ([.exact w.toNat],false)
    | none => some ([],true)
  | _,_ =>
    return (numbers p d 0,true)

/-- The ideal backing capacity at a committed length. Formal6 verifies
    physical effects only through the ordered prefix of six elements;
    the extra cases do not grant a physical certificate. -/
def capacityAt : Nat → Nat
  | 0 => 0
  | n+1 =>
    let c := capacityAt n
    if n == c then max 4 (2*c) else c

def allocationNeeded (n : Nat) : Bool := n == capacityAt n

inductive Delta where
  | keep | new | append (item : Nat) | dispose | failedPush (item : Nat)
  deriving DecidableEq, Repr

structure Transition where
  kind : EdgeKind
  target : Nat
  slots : Slots
  delta : Delta := .keep
  deriving DecidableEq, Repr

def Transition.apply (s : State) (t : Transition) : State :=
  { slots := t.slots
    contents := match t.delta with
      | .keep | .failedPush _ => s.contents
      | .new => some []
      | .append i => s.contents.map (· ++ [i])
      | .dispose => none
    created := s.created || t.delta == .new }

def trapPC (p : Program) (pc : Nat) : Nat := p.code.length + pc
def returnPC (p : Program) : Nat := 2*p.code.length

def normal (pc : Nat) (xs : Slots) (effect : Delta := .keep) : Transition :=
  ⟨.normal,pc+1,xs,effect⟩
def trap (p : Program) (pc : Nat) (s : State) (effect : Delta := .keep) : Transition :=
  ⟨.trap,trapPC p pc,s.slots,effect⟩

def outputs (pc : Nat) (xs : Slots) (d : Nat) (vs : List Value) :
    Option (List Transition) :=
  vs.mapM (fun v => do return normal pc (← put xs d v))

def exactIndex (s : State) (ix : Nat) : Option (Nat × Stamp) := do
  let .num (.exact n) tag ← s.get ix | none
  return (n,tag)

def stampCurrent (tag : Stamp) (base length : Nat) : Bool :=
  tag == .plain || tag == .seen base length

def vectorIndex (s : State) (base ix : Nat) : Bool :=
  match s.contents, exactIndex s ix with
  | some xs, some (i,tag) => s.get base == some .vector &&
      i < xs.length && stampCurrent tag base xs.length
  | _,_ => false

theorem vector_index_sound {s : State} {base ix : Nat}
    (ok : vectorIndex s base ix = true) :
    ∃ xs i tag, s.contents = some xs ∧ exactIndex s ix = some (i,tag) ∧
      s.get base = some .vector ∧ i < xs.length ∧ stampCurrent tag base xs.length = true := by
  cases hs : s.contents with
  | none => simp [vectorIndex,hs] at ok
  | some xs =>
    cases hx : exactIndex s ix with
    | none => simp [vectorIndex,hs,hx] at ok
    | some pair =>
      obtain ⟨i,tag⟩ := pair
      simp [vectorIndex,hs,hx,beq_iff_eq] at ok
      exact ⟨xs,i,tag,rfl,rfl,ok.1.1,ok.1.2,ok.2⟩

/-- Even a numerically retained scalar cannot re-use old extent evidence. -/
theorem old_stamp_invalid (owner n : Nat) :
    stampCurrent (.seen owner n) owner (n+1) = false := by
  have h : Stamp.seen owner n ≠ .seen owner (n+1) := by
    intro eq
    have hn := Stamp.seen.inj eq
    omega
  have plain : Stamp.seen owner n ≠ .plain := fun h => Stamp.noConfusion h
  unfold stampCurrent
  rw [show (Stamp.seen owner n == .plain) = false from beq_eq_false_iff_ne.mpr plain,
      show (Stamp.seen owner n == .seen owner (n+1)) = false from beq_eq_false_iff_ne.mpr h]
  rfl


def pushReady (s : State) (base receiver item : Nat) : Bool :=
  match s.contents with
  | none => false
  | some xs => s.get base == some .vector &&
      s.get receiver == some (.loan base true none xs.length) &&
      s.get item == some (.item xs.length) &&
      xs == List.range xs.length && xs.length < 6 &&
      !( (s.slots.set receiver none).any (loanOf base false))

def PushReady (s : State) (base receiver item : Nat) : Prop :=
  ∃ xs, s.contents = some xs ∧ s.get base = some .vector ∧
    s.get receiver = some (.loan base true none xs.length) ∧
    s.get item = some (.item xs.length) ∧ xs = List.range xs.length ∧
    xs.length < 6 ∧ (s.slots.set receiver none).any (loanOf base false) = false

theorem push_ready {s : State} {base receiver item : Nat}
    (h : pushReady s base receiver item = true) : PushReady s base receiver item := by
  cases hs : s.contents with
  | none => simp [pushReady,hs] at h
  | some xs =>
    simp [pushReady,hs,beq_iff_eq] at h
    rcases h with ⟨⟨⟨⟨⟨a,b⟩,c⟩,d⟩,e⟩,f⟩
    exact ⟨xs,hs,a,b,c,d,e,by simpa using f⟩

def sliceIndex (s : State) (base ix : Nat) : Bool :=
  match s.get base,s.get ix with
  | some (.slice extent), some (.num (.rank i) .plain) => i.code < extent.code
  | _,_ => false

def Ty.overwritable : Ty → Bool
  | .item | .vec => false
  | _ => true

/-- Transfer of one decoded row, independent of safety obligations. A stale
    numeric index still executes; possible bounds faults have trap edges. -/
def opNext (p : Program) (pc : Nat) (s : State) : Op → Option (List Transition)
  | .literal d n => outputs pc s.slots d ((numbers p d (BitVec.ofNat 64 n).toNat).map (fun x => .num x .plain))
  | .unit d => outputs pc s.slots d [.unit]
  | .copy d a => do
    guard (!hasExclusive s a)
    outputs pc s.slots d [← s.get a]
  | .move d a assign => do
    guard (!hasLoan s a && !hasLoan s d)
    let v ← s.get a
    let xs ← consume s.slots a
    let xs := if v == .vector then invalidate xs a else xs
    let target ← p.locals[d]?
    if assign && (s.get d).isSome then
      guard (target.mutable && target.ty.overwritable)
      return [normal pc (xs.set d (some v))]
    else outputs pc xs d [v]
  | .drop a => do
    guard (!hasLoan s a)
    let v ← s.get a
    return [normal pc (← consume s.slots a) (if v == .vector then .dispose else .keep)]
  | .arith d a b op => do
    let .num x sx ← s.get a | none
    let .num y sy ← s.get b | none
    let xs ← consumes s.slots [a,b]
    let (ns,mayTrap) ← arithmetic p d op x y
    let ts ← outputs pc xs d (ns.map (fun n => .num n (sx.combine sy)))
    return ts ++ (if mayTrap then [trap p pc s] else [])
  | .cmp d a b op => do
    let .num x _ ← s.get a | none
    let .num y _ ← s.get b | none
    let ty ← p.locals[a]?
    outputs pc (← consumes s.slots [a,b]) d ((compareTyped ty.ty op x y).map .flag)
  | .not d a => do
    let .flag b ← s.get a | none
    outputs pc (← consume s.slots a) d [.flag (!b)]
  | .readSlice d base ix => do
    let .slice ext ← s.get base | none
    let .num (.rank i) .plain ← s.get ix | none
    let outcomes := compare .lt (.rank i) (.rank ext)
    let ts ← if outcomes.contains true then outputs pc s.slots d [.num .opaque .plain] else some []
    return ts ++ (if outcomes.contains false then [trap p pc s] else [])
  | .newVec d => do
    guard (!s.created && s.contents.isNone)
    return [normal pc (← put s.slots d .vector) .new]
  | .item d a => do
    let .num (.exact i) _ ← s.get a | none
    outputs pc (← consume s.slots a) d [.item i]
  | .borrow d base exclusive ix => do
    guard (s.get base == some .vector && !(if exclusive then hasLoan s base else hasExclusive s base))
    let xs ← s.contents
    let index ← match ix with
      | none => some none
      | some i => some (some (← exactIndex s i).1)
    if let some i := index then
      if i ≥ xs.length then return [trap p pc s]
    outputs pc s.slots d [.loan base exclusive index xs.length]
  | .len d a => do
    let .loan base false none rev ← s.get a | none
    let xs ← s.contents
    guard (s.get base == some .vector && rev == xs.length)
    outputs pc (← consume s.slots a) d [.num (.exact xs.length) (.seen base rev)]
  | .push d a b => do
    let .loan base true none rev ← s.get a | none
    let .item i ← s.get b | none
    let xs ← s.contents
    let consumed ← consumes s.slots [a,b]
    guard (s.get base == some .vector && rev == xs.length &&
      !(consumed.any (loanOf base false)))
    let ts := [normal pc (← put consumed d .unit) (.append i)]
    return ts ++ (if allocationNeeded xs.length then [trap p pc s (.failedPush i)] else [])
  | .readVec d base ix => do
    guard (s.get base == some .vector && !hasExclusive s base)
    let xs ← s.contents
    let (i,_) ← exactIndex s ix
    match xs[i]? with
    | none => some [trap p pc s]
    | some x => outputs pc s.slots d [.num (.exact x) .plain]
  | .readLoan d a => do
    let .loan base false (some i) rev ← s.get a | none
    let xs ← s.contents
    guard (s.get base == some .vector && rev == xs.length)
    let x ← xs[i]?
    outputs pc s.slots d [.num (.exact x) .plain]

def instrNext (p : Program) (pc : Nat) (s : State) : Instr → Option (List Transition)
  | .op op => opNext p pc s op
  | .branch a yes no => do
    let .flag b ← s.get a | none
    return [⟨if b then .yes else .no,if b then yes else no,← consume s.slots a,.keep⟩]
  | .jump kind q => return [⟨kind,q,s.slots,.keep⟩]
  | .ret a => do
    let .num _ _ ← s.get a | none
    let xs ← consume s.slots a
    guard (xs.all Option.isNone && s.contents.isNone)
    return [⟨.returned,returnPC p,xs,.keep⟩]

def successors (p : Program) (pc : Nat) (s : State) : Option (List Transition) :=
  if pc ≥ p.code.length then
    if pc ≤ returnPC p then some [] else none
  else do
    instrNext p pc s (← p.code[pc]?)

def safe (p : Program) (pc : Nat) (s : State) : Bool :=
  match p.code[pc]? with
  | some (.op (.readSlice _ base ix)) => sliceIndex s base ix
  | some (.op (.readVec _ base ix)) | some (.op (.borrow _ base _ (some ix))) => vectorIndex s base ix
  | some (.op (.push _ a b)) =>
    match s.get a with
    | some (.loan base true none _) => pushReady s base a b
    | _ => false
  | _ => true

/-- Formal6's present physical theorem covers the ordered unique prefix
    0..5 and the 4-to-8 capacity transition. This obligation is tested at
    every append, including the first allocation and the failure cut.
    It is not an assumption in the step relation. -/
def deltaSafe (s : State) (d : Delta) : Bool :=
  match d with
  | .append i | .failedPush i =>
    match s.contents with
    | some xs => xs == List.range xs.length && i == xs.length && xs.length < 6
    | none => false
  | .new => s.contents.isNone
  | _ => true

def entries (p : Program) : List State :=
  let empty := List.replicate p.locals.length none
  match p.mode with
  | .vector => [⟨empty,none,false⟩]
  | .point => [Rank.equal,.above].map (fun r =>
      ⟨(empty.set 0 (some (.slice r))).set 1 (some (.num (.rank .equal) .plain)),none,false⟩)

/-- The decoded entry contract supplies the point cut. Every admitted
    concrete count/extent pair has its rank representation in entries;
    no fixture-specific length or initial index is needed. -/
theorem point_entry_sound {p : Program} (hp : p.mode = .point)
    {count extent : Nat} (h : count ≤ extent) :
    let empty := List.replicate p.locals.length (none : Option Value)
    ⟨(empty.set 0 (some (.slice (rankOf count extent)))).set 1
      (some (.num (.rank (rankOf count count)) .plain)),none,false⟩ ∈ entries p := by
  dsimp only
  have hc : rankOf count count = .equal := by simp [rankOf]
  rw [hc]
  by_cases he : extent = count
  · subst extent
    simp [entries,hp,rankOf]
  · have hl : ¬ extent < count := by omega
    simp [entries,hp,rankOf,hl,he]

/-- Every concrete usize result is included in the point-mode widening.
    Arithmetic success uses this fact; the separate trap edge represents
    checked-word failure. -/
theorem point_number_cover {p : Program} {d cut n : Nat}
    (hp : p.mode = .point) (hd : (p.locals[d]?).map Decl.ty = some .usize) :
    Number.rank (rankOf cut n) ∈ numbers p d n := by
  simp [numbers,hp,hd,Rank.choices]
  cases rankOf cut n <;> simp

def Start (p : Program) (pc : Nat) (s : State) : Prop := pc = 0 ∧ s ∈ entries p

def Step (p : Program) (pc : Nat) (s : State) (t : Transition) : Prop :=
  ∃ ts, successors p pc s = some ts ∧ t ∈ ts

def Edge (p : Program) (pc : Nat) (s : State) (q : Nat) (u : State) : Prop :=
  ∃ t, Step p pc s t ∧ q = t.target ∧ u = t.apply s

abbrev Visit := Nat × State
abbrev VisitTable := List (List State)

def bucket (vs : VisitTable) (pc : Nat) : List State := (vs[pc]?).getD []

private def member (v : Visit) (vs : VisitTable) : Bool := decide (v.2 ∈ bucket vs v.1)

def stepOK (p : Program) (vs : VisitTable) (v : Visit) : Bool :=
  safe p v.1 v.2 &&
  match successors p v.1 v.2 with
  | none => false
  | some ts => ts.all (fun t => deltaSafe v.2 t.delta && member (t.target,t.apply v.2) vs)

/-- Join is union of whole abstract states, not union of independent slot
    facts. A state at a join is checked for every predecessor. Backedges
    use exactly the same membership test. Bucket by actual numeric PC so
    the kernel need not compare a state against unrelated instructions. -/
def closed (p : Program) (vs : VisitTable) : Bool :=
  (entries p).all (fun s => member (0,s) vs) &&
  (List.range vs.length).all (fun pc => (bucket vs pc).all (fun s => stepOK p vs (pc,s)))

/-- Search is not trusted. Even a buggy search or fuel exhaustion cannot
    establish closure, since the kernel independently checks all edges.
    Fuel is an external experiment limit; refusal grants no evidence. -/
private def discover (p : Program) : Nat → List Visit → VisitTable → VisitTable
  | 0, _, seen => seen
  | fuel+1, todo, seen =>
    match todo with
    | [] => seen
    | v :: rest =>
      if member v seen then discover p fuel rest seen
      else
        let seen' := seen.set v.1 (v.2 :: bucket seen v.1)
        -- Record the refusing state before stopping. Closure cannot validate
        -- this table: the state itself, not a dropped work item, fails.
        if !safe p v.1 v.2 then seen'
        else match successors p v.1 v.2 with
          | none => seen'
          | some more =>
            if !(more.all (fun t => deltaSafe v.2 t.delta)) then seen'
            else discover p fuel ((more.map (fun t => (t.target,t.apply v.2))) ++ rest) seen'

def visitTable (p : Program) : VisitTable :=
  discover p 4096 ((entries p).map (0,·)) (List.replicate (returnPC p+1) [])

/-- Conversely, discovery itself introduces only states reached by actual
    row edges. This is useful for non-vacuity and counterexample witnesses;
    the closure theorem does not rely on this search invariant. -/
private def ReachedTable (p : Program) (vs : VisitTable) : Prop :=
  ∀ pc s, s ∈ bucket vs pc → Reach (Start p) (Edge p) pc s

private theorem insert_reached {p : Program} {vs : VisitTable} {v : Visit}
    (old : ReachedTable p vs) (hit : Reach (Start p) (Edge p) v.1 v.2) :
    ReachedTable p (vs.set v.1 (v.2 :: bucket vs v.1)) := by
  intro pc s mem
  unfold bucket at mem
  rw [List.getElem?_set] at mem
  by_cases eq : v.1 = pc
  · subst pc
    by_cases inside : v.1 < vs.length
    · have hm : s ∈ v.2 :: bucket vs v.1 := by simpa [inside,bucket] using mem
      rcases List.mem_cons.mp hm with rfl | h
      · exact hit
      · exact old _ _ h
    · simp [inside] at mem
  · rw [if_neg eq] at mem
    exact old pc s mem

private theorem discover_sound {p : Program} (fuel : Nat) (todo : List Visit) (seen : VisitTable)
    (work : ∀ v ∈ todo, Reach (Start p) (Edge p) v.1 v.2)
    (old : ReachedTable p seen) :
    ReachedTable p (discover p fuel todo seen) := by
  induction fuel generalizing todo seen with
  | zero => exact old
  | succ fuel ih =>
    cases todo with
    | nil => exact old
    | cons v rest =>
      have hit := work v (by simp)
      have pending : ∀ w ∈ rest, Reach (Start p) (Edge p) w.1 w.2 :=
        fun w hw => work w (by simp [hw])
      have saved := insert_reached old hit
      by_cases known : member v seen = true
      · simpa [discover,known] using ih rest seen pending old
      · simp only [discover,known,Bool.false_eq_true,if_false]
        cases sf : safe p v.1 v.2 with
        | false => simpa [sf] using saved
        | true =>
          simp only [sf,Bool.not_true,if_false]
          cases nx : successors p v.1 v.2 with
          | none => exact saved
          | some more =>
            cases del : more.all (fun t => deltaSafe v.2 t.delta) with
            | false => simpa [del] using saved
            | true =>
              simp only [del,Bool.not_true,if_false]
              apply ih _ _ _ saved
              intro w hw
              rcases List.mem_append.mp hw with hm | hr
              · obtain ⟨t,ht,rfl⟩ := List.mem_map.mp hm
                exact .step hit ⟨t,⟨more,nx,ht⟩,rfl,rfl⟩
              · exact pending w hr

theorem discovered_reachable {p : Program} {pc s}
    (mem : s ∈ bucket (visitTable p) pc) : Reach (Start p) (Edge p) pc s := by
  apply discover_sound 4096 _ _ _ _ pc s mem
  · intro v hv
    obtain ⟨entry,he,rfl⟩ := List.mem_map.mp hv
    exact .entry ⟨rfl,he⟩
  · intro q u h
    simp only [bucket,List.getElem?_replicate] at h
    split at h <;> simp_all

def unsafeAt (p : Program) (pc : Nat) : Bool :=
  (bucket (visitTable p) pc).any (fun s => !safe p pc s)

theorem unsafe_witness {p : Program} {pc : Nat} (h : unsafeAt p pc = true) :
    ∃ s, Reach (Start p) (Edge p) pc s ∧ safe p pc s = false := by
  obtain ⟨s,mem,hs⟩ := List.any_eq_true.mp h
  exact ⟨s,discovered_reachable mem,by simpa using hs⟩

def visits (p : Program) : List Visit :=
  ((List.range (visitTable p).length).flatMap (fun pc => (bucket (visitTable p) pc).map (pc,·)))

def verify (p : Program) : Bool := closed p (visitTable p)

private theorem closed_at {p : Program} {vs : VisitTable} (ok : closed p vs = true)
    {pc s} (mem : s ∈ bucket vs pc) : stepOK p vs (pc,s) = true := by
  have inside : pc < vs.length := by
    by_cases h : pc < vs.length
    · exact h
    · exfalso
      have eq : vs[pc]? = none := List.getElem?_eq_none (by omega)
      simp [bucket,eq] at mem
  exact List.all_eq_true.mp (List.all_eq_true.mp (Bool.and_eq_true_iff.mp ok).2 _
    (List.mem_range.mpr inside)) _ mem

theorem reachable {p : Program} {vs : VisitTable} (ok : closed p vs = true) :
    ∀ pc s, Reach (Start p) (Edge p) pc s → s ∈ bucket vs pc := by
  intro pc s path
  induction path with
  | entry h =>
    obtain ⟨rfl,hs⟩ := h
    exact of_decide_eq_true (List.all_eq_true.mp (Bool.and_eq_true_iff.mp ok).1 _ hs)
  | step _ edge ih =>
    obtain ⟨t,⟨ts,ran,ht⟩,rfl,rfl⟩ := edge
    have all := (Bool.and_eq_true_iff.mp (closed_at ok ih)).2
    rw [show successors p _ _ = some ts from ran] at all
    exact of_decide_eq_true ((Bool.and_eq_true_iff.mp (List.all_eq_true.mp all _ ht)).2)

theorem safe_reachable {p : Program} (ok : verify p = true)
    {pc s} (path : Reach (Start p) (Edge p) pc s) : safe p pc s = true :=
  (Bool.and_eq_true_iff.mp (closed_at ok (reachable ok pc s path))).1

theorem successors_reachable {p : Program} (ok : verify p = true)
    {pc s} (path : Reach (Start p) (Edge p) pc s) :
    ∃ ts, successors p pc s = some ts := by
  have h := (Bool.and_eq_true_iff.mp (closed_at ok (reachable ok pc s path))).2
  cases hn : successors p pc s with
  | none => simp [hn] at h
  | some ts => exact ⟨ts,rfl⟩

theorem delta_reachable {p : Program} (ok : verify p = true)
    {pc s t} (path : Reach (Start p) (Edge p) pc s) (move : Step p pc s t) :
    deltaSafe s t.delta = true := by
  obtain ⟨ts,ran,ht⟩ := move
  have all := (Bool.and_eq_true_iff.mp (closed_at ok (reachable ok pc s path))).2
  rw [ran] at all
  exact (Bool.and_eq_true_iff.mp (List.all_eq_true.mp all _ ht)).1

theorem terminal {p : Program} {pc s t} (cut : p.code.length ≤ pc) : ¬ Step p pc s t := by
  rintro ⟨ts,ran,mem⟩
  simp only [successors, if_pos cut] at ran
  split at ran <;> simp_all

theorem slice_bound {s : State} {base ix : Nat} {r i : Rank} {cut len k : Nat}
    (h : sliceIndex s base ix = true)
    (d : s.get base = some (.slice r)) (a : s.get ix = some (.num (.rank i) .plain))
    (hl : r.represents cut len) (hk : i.represents cut k) : k < len := by
  have lt : i.code < r.code := by simpa [sliceIndex,d,a] using h
  exact rank_strict hk hl lt

/-- Reports the first failing reached instruction in the explored set.
    Used only as a diagnostic: the checked proposition is closure itself. -/
def failures (p : Program) : List Nat :=
  ((visits p).filter (fun v => !stepOK p (visitTable p) v)).map Prod.fst

#print axioms point_entry_sound
#print axioms point_number_cover
#print axioms rank_complete
#print axioms rank_strict
#print axioms compare_rank_sound
#print axioms discovered_reachable
#print axioms unsafe_witness
#print axioms reachable
#print axioms safe_reachable
#print axioms delta_reachable
#print axioms terminal
#print axioms slice_bound
#print axioms push_ready
#print axioms vector_index_sound
#print axioms old_stamp_invalid
end Vva.IRStep
