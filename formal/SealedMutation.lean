import SealedInvariants

/-! Whole-receiver updates of independently owned, alias-free handle slots. -/
namespace Vva.Sealed.Mutation

open Invariant (Related)

/-- Failure carries the actual published receiver. -/
inductive Exit (S : Type)
  | ok (post : S)
  | trap (post : S)
  deriving Repr, DecidableEq

structure Provider (S : Type) extends Invariant.Provider S where
  methodId : Nat
  update : S → Exit S

structure Contract extends Meaning where
  update : Word → Option Word

structure Evidence (p : Provider S) (m : Contract) : Prop extends
    Invariant.Evidence p.toProvider m.toMeaning where
  change : ∀ s w, p.valid s → p.model s = some w →
    match p.update s with
    | .ok t => p.valid t ∧ ∃ v, m.update w = some v ∧ p.model t = some v
    | .trap t => t = s ∧ m.update w = none

/-- At a trapping call the whole modeled store is unchanged, even when two
    representations of the same model would satisfy the private invariant. -/
theorem atomicFailure {p : Provider S} (ev : Evidence p m) (hs : List S)
    (i : Nat) (bound : i < hs.length) (inv : p.valid hs[i])
    (trapped : p.update hs[i] = .trap t) :
    hs.set i t = hs ∧ ∃ w, p.model hs[i] = some w ∧ m.update w = none := by
  obtain ⟨w, model, _⟩ := ev.observe hs[i] inv
  have post := ev.change hs[i] w inv model
  rw [trapped] at post
  exact ⟨post.1 ▸ List.set_getElem_self bound, w, model, post.2⟩


inductive Client
  | ret (v : Term)
  | emit (v : Term) (k : Client)
  | make (v : Term) (k : Client)
  | read (side : Side) (i : Nat) (k : Client)
  | ifZero (v : Term) (yes no : Client)
  | useLaw (i j : Nat) (k : Client)
  | privateOp (op : Access)
  | update (i : Nat) (k : Client)
  | useObserved (reg object : Nat) (k : Client)
  deriving Repr

/-- Known origin of each saved word, in the current de Bruijn environments.
    Execution does not consult these facts. -/
abbrev Facts := Nat → Nat → Bool

def empty : Facts := fun _ _ => false

def afterMake (f : Facts) : Facts
  | _, 0 => false
  | r, i+1 => f r i

def afterRead (f : Facts) (i : Nat) : Facts
  | 0, j => decide (i = j)
  | r+1, j => f r j

def afterUpdate (f : Facts) (i : Nat) : Facts := fun r j => decide (i ≠ j) && f r j

theorem killsEveryObservation (f : Facts) (i r : Nat) : afterUpdate f i r i = false := by
  simp [afterUpdate]

def check (principal : Principal) (api : Surface) (nw nh : Nat) (f : Facts) : Client → Bool
  | .ret v => v.inScope nw
  | .emit v k => v.inScope nw && check principal api nw nh f k
  | .make v k => v.inScope nw && check principal api nw (nh+1) (afterMake f) k
  | .read _ i k => decide (i < nh) && check principal api (nw+1) nh (afterRead f i) k
  | .ifZero v y n => v.inScope nw && check principal api nw nh f y && check principal api nw nh f n
  | .useLaw i j k => decide (i < nh ∧ i = j) && check principal api nw nh f k
  | .privateOp op => permits principal api.owner op
  | .update i k => decide (i < nh) && check principal api nw nh (afterUpdate f i) k
  | .useObserved r i k => decide (i < nh) && f r i && check principal api nw nh f k

/-- Existing immutable clients retain their original checks on every path. -/
def ofImmutable : Code → Client
  | .ret v => .ret v
  | .emit v k => .emit v (ofImmutable k)
  | .make v k => .make v (ofImmutable k)
  | .read side i k => .read side i (ofImmutable k)
  | .ifZero v y n => .ifZero v (ofImmutable y) (ofImmutable n)
  | .useLaw i j k => .useLaw i j (ofImmutable k)
  | .privateOp op => .privateOp op

theorem immutableCheck (c : Code) (nw nh : Nat) (f : Facts) :
    check principal api nw nh f (ofImmutable c) = Sealed.check principal api nw nh c := by
  induction c generalizing nw nh f <;> simp_all [check, ofImmutable, Sealed.check]


/-- Track one existing register/receiver pair along a client path. Reads
    prepend registers, constructors prepend handles, and updates keep both
    indices. Branches, output and law uses preserve the context. -/
inductive Follows : Facts → Nat → Nat → Facts → Nat → Nat → Prop where
  | start : Follows f r i f r i
  | make : Follows f r i g a b → Follows f r i (afterMake g) a (b+1)
  | read : Follows f r i g a b → Follows f r i (afterRead g j) (a+1) b
  | update : Follows f r i g a b → Follows f r i (afterUpdate g j) a b

private theorem staysKilled (path : Follows f r i g a b) (dead : f r i = false) :
    g a b = false := by
  induction path with
  | start => exact dead
  | make _ ih => exact ih
  | read _ ih => exact ih
  | update _ ih => simp [afterUpdate, ih]

/-- Even after arbitrary later rereads or an ABA sequence, the old copied
    register cannot supply evidence about this receiver. A new read has its
    own, different register. -/
theorem staleUseRefused (path : Follows (afterUpdate f i) r i g a b) :
    check principal api nw nh g (.useObserved a b k) = false := by
  simp [check, staysKilled path (killsEveryObservation f i r)]


/-- This trace exposes every client-visible boundary to the proof, including
    the concrete post-store at a trap. The public observation erases heaps. -/
inductive Trace (S : Type)
  | stop (hs : List S) (result : Option Word)
  | more (hs : List S) (output : Option Word) (tail : Trace S)
  | invalidLaw (hs : List S)
  deriving Repr

def Trace.publicResult : Trace S → Observation
  | .stop _ r => ([], r)
  | .invalidLaw _ => ([], none)
  | .more _ out t => (out.toList ++ t.publicResult.1, t.publicResult.2)

def Trace.Safe (p : Invariant.Provider S) : Trace S → Prop
  | .stop hs _ => ∀ s ∈ hs, p.valid s
  | .more hs _ t => (∀ s ∈ hs, p.valid s) ∧ t.Safe p
  | .invalidLaw _ => False

def run (body : Body S) (modify : S → Exit S) (ws : List Word) (hs : List S) : Client → Trace S
  | .ret v => .stop hs (some (v.value ws))
  | .emit v k => .more hs (some (v.value ws)) (run body modify ws hs k)
  | .make v k => match body.make (v.value ws) with
    | none => .stop hs none
    | some s => .more hs none (run body modify ws (s :: hs) k)
  | .read side i k => match hs[i]?.bind (body.read side) with
    | none => .stop hs none
    | some w => .more hs none (run body modify (w :: ws) hs k)
  | .ifZero v y n => if v.value ws = 0 then run body modify ws hs y else run body modify ws hs n
  | .useLaw i j k =>
    match hs[i]?.bind (body.read .left), hs[j]?.bind (body.read .right) with
    | some a, some b => if a = b then .more hs none (run body modify ws hs k) else .invalidLaw hs
    | _, _ => .invalidLaw hs
  | .privateOp op => .stop hs (body.inspect op)
  | .update i k =>
    match hs[i]? with
    | none => .stop hs none
    | some s => match modify s with
      | .ok t => .more hs none (run body modify ws (hs.set i t) k)
      | .trap t => .more hs none (.stop (hs.set i t) none)
  | .useObserved r i k =>
    match ws[r]?, hs[i]?.bind (body.read .right) with
    | some a, some b => if a = b then .more hs none (run body modify ws hs k) else .invalidLaw hs
    | _, _ => .invalidLaw hs

/-- The embedding also preserves the complete audited public observation,
    even on failures. Old programs cannot invoke the new method. -/
theorem immutableRun (body : Body S) (modify : S → Exit S) (c : Code) (ws : List Word) (hs : List S) :
    (run body modify ws hs (ofImmutable c)).publicResult = Sealed.run body true ws hs c := by
  induction c generalizing ws hs with
  | ret => rfl
  | emit v k ih => simp [ofImmutable, run, Sealed.run, Trace.publicResult, ih]
  | make v k ih =>
    cases hm : body.make (v.value ws) <;>
      simp [ofImmutable, run, Sealed.run, nextValue, hm, Trace.publicResult, ih]
  | read side i k ih =>
    cases hit : hs[i]? with
    | none => simp [ofImmutable, run, Sealed.run, nextValue, hit, Trace.publicResult]
    | some s =>
      cases hr : body.read side s <;>
        simp [ofImmutable, run, Sealed.run, nextValue, hit, hr, Trace.publicResult, ih]
  | ifZero v y n iy ino =>
    by_cases hv : v.value ws = 0
    · simpa only [ofImmutable, run, Sealed.run, if_pos hv] using iy ws hs
    · simpa only [ofImmutable, run, Sealed.run, if_neg hv] using ino ws hs
  | useLaw i j k ih =>
    cases hi : hs[i]? with
    | none => simp [ofImmutable, run, Sealed.run, nextValue, hi, Trace.publicResult]
    | some a =>
      cases hj : hs[j]? with
      | none =>
        cases hr : body.read .left a <;>
          simp [ofImmutable, run, Sealed.run, nextValue, hi, hj, hr, Trace.publicResult]
      | some b =>
        cases hl : body.read .left a <;> cases hr : body.read .right b <;>
          simp [ofImmutable, run, Sealed.run, nextValue, hi, hj, hl, hr, Trace.publicResult]
        split <;> simp_all [Trace.publicResult]
  | privateOp => rfl


def abstractUpdate (m : Contract) (w : Word) : Exit Word :=
  match m.update w with
  | none => .trap w
  | some v => .ok v

inductive Refines (p : Invariant.Provider S) : Trace S → Trace Word → Prop where
  | stop : Related p ss vs → Refines p (.stop ss r) (.stop vs r)
  | more : Related p ss vs → Refines p t u → Refines p (.more ss out t) (.more vs out u)

private theorem allValid (h : Related p ss vs) : ∀ s ∈ ss, p.valid s := by
  induction h with
  | nil => simp
  | cons inv _ _ ih => simpa using And.intro inv ih

theorem Refines.safe (h : Refines p t u) : t.Safe p := by
  induction h with
  | stop h => exact allValid h
  | more h _ ih => exact ⟨allValid h, ih⟩

theorem Refines.sameResult (h : Refines p t u) : t.publicResult = u.publicResult := by
  induction h with
  | stop => rfl
  | more _ _ ih => simp only [Trace.publicResult, ih]

private theorem lookup (rel : Related p ss vs) (i : Nat) (bound : i < ss.length) :
    ∃ s w, ss[i]? = some s ∧ vs[i]? = some w ∧ p.valid s ∧ p.model s = some w := by
  induction rel generalizing i with
  | nil => simp at bound
  | cons inv model _ ih =>
    cases i with
    | zero => exact ⟨_, _, rfl, rfl, inv, model⟩
    | succ j => exact ih j (Nat.lt_of_succ_lt_succ bound)

private theorem replace (rel : Related p ss vs) (i : Nat) (inv : p.valid t)
    (model : p.model t = some v) : Related p (ss.set i t) (vs.set i v) := by
  induction rel generalizing i with
  | nil => cases i <;> exact .nil
  | cons hi hm tail ih =>
    cases i with
    | zero => exact .cons inv model tail
    | succ j => exact .cons hi hm (ih j)

private theorem currentRead (ev : Evidence p m) (inv : p.valid s) (model : p.model s = some w)
    (side : Side) : p.body.read side s = some w := by
  obtain ⟨v, hm, read⟩ := ev.observe s inv
  exact (Option.some.inj (hm.symm.trans model)) ▸ read side

def Holds (f : Facts) (ws vs : List Word) : Prop :=
  ∀ r i, f r i = true → ∃ w, ws[r]? = some w ∧ vs[i]? = some w

private theorem made (h : Holds f ws vs) (v : Word) : Holds (afterMake f) ws (v :: vs) := by
  intro r i hf
  cases i with
  | zero => contradiction
  | succ j => exact h r j hf

private theorem observed (h : Holds f ws vs) (hw : vs[i]? = some w) :
    Holds (afterRead f i) (w :: ws) vs := by
  intro r j hf
  cases r with
  | zero =>
    have eq : i = j := of_decide_eq_true hf
    exact ⟨w, rfl, eq ▸ hw⟩
  | succ r => exact h r j hf

private theorem changed (h : Holds f ws vs) (i : Nat) (v : Word) :
    Holds (afterUpdate f i) ws (vs.set i v) := by
  intro r j hf
  obtain ⟨ne, old⟩ := Bool.and_eq_true_iff.mp hf
  obtain ⟨w, hw, hj⟩ := h r j old
  have different : i ≠ j := of_decide_eq_true ne
  exact ⟨w, hw, by simpa [List.getElem?_set_ne different] using hj⟩

/-- Concrete and public bodies run independently. Every pair of published
    heaps is related, including the receiver returned on a failed call. -/
theorem simulation {p : Provider S} {m : Contract} (ev : Evidence p m)
    (outside : principal ≠ api.owner) (c : Client) (ws : List Word) (ss : List S)
    (vs : List Word) (f : Facts) (rel : Related p.toProvider ss vs) (facts : Holds f ws vs)
    (ok : check principal api ws.length ss.length f c = true) :
    Refines p.toProvider (run p.body p.update ws ss c)
      (run (abstractBody m.toMeaning) (abstractUpdate m) ws vs c) := by
  induction c generalizing ws ss vs f with
  | ret => exact .stop rel
  | emit v k ih => exact .more rel (ih _ _ _ _ rel facts (Bool.and_eq_true_iff.mp ok).2)
  | make v k ih =>
    have post := ev.make (v.value ws)
    cases he : p.body.make (v.value ws) with
    | none =>
      rw [he] at post
      simpa [run, he, abstractBody, post] using (Refines.stop (r := none) rel)
    | some s =>
      rw [he] at post
      obtain ⟨inv,w,hm,model⟩ := post
      have tail := ih ws (s :: ss) (w :: vs) _ (.cons inv model rel) (made facts w)
        (Bool.and_eq_true_iff.mp ok).2
      simpa [run, he, abstractBody, hm] using (Refines.more (out := none) rel tail)
  | read side i k ih =>
    obtain ⟨hi,hk⟩ := Bool.and_eq_true_iff.mp ok
    obtain ⟨s,w,hs,hw,inv,hm⟩ := lookup rel i (of_decide_eq_true hi)
    have tail := ih (w :: ws) ss vs _ rel (observed facts hw) hk
    simpa [run, hs, hw, abstractBody, currentRead ev inv hm] using
      (Refines.more (out := none) rel tail)
  | ifZero v y n iy ino =>
    obtain ⟨hy,hn⟩ := Bool.and_eq_true_iff.mp ok
    by_cases hv : v.value ws = 0
    · simpa only [run, if_pos hv] using iy ws ss vs f rel facts (Bool.and_eq_true_iff.mp hy).2
    · simpa only [run, if_neg hv] using ino ws ss vs f rel facts hn
  | useLaw i j k ih =>
    obtain ⟨pre,hk⟩ := Bool.and_eq_true_iff.mp ok
    obtain ⟨hi,rfl⟩ := of_decide_eq_true pre
    obtain ⟨s,w,hs,hw,inv,hm⟩ := lookup rel i hi
    simpa [run, hs, hw, abstractBody, currentRead ev inv hm] using
      (Refines.more (out := none) rel (ih ws ss vs f rel facts hk))
  | privateOp => simp [check, permits, outside] at ok
  | update i k ih =>
    obtain ⟨hi,hk⟩ := Bool.and_eq_true_iff.mp ok
    obtain ⟨s,w,hs,hw,inv,hm⟩ := lookup rel i (of_decide_eq_true hi)
    have post := ev.change s w inv hm
    cases step : p.update s with
    | ok t =>
      rw [step] at post
      obtain ⟨valid,v,contract,model⟩ := post
      have tail := ih ws (ss.set i t) (vs.set i v) _ (replace rel i valid model)
        (changed facts i v) (by simpa using hk)
      simpa [run, hs, hw, step, abstractUpdate, contract] using (Refines.more (out := none) rel tail)
    | trap t =>
      rw [step] at post
      obtain ⟨rfl,contract⟩ := post
      simpa [run, hs, hw, step, abstractUpdate, contract] using
        (Refines.more (out := none) rel (Refines.stop (r := none) (replace rel i inv hm)))
  | useObserved r i k ih =>
    obtain ⟨pre,hk⟩ := Bool.and_eq_true_iff.mp ok
    obtain ⟨hi,hf⟩ := Bool.and_eq_true_iff.mp pre
    obtain ⟨s,w,hs,hw,inv,hm⟩ := lookup rel i (of_decide_eq_true hi)
    obtain ⟨v,hr,hv⟩ := facts r i hf
    cases Option.some.inj (hw.symm.trans hv)
    simpa [run, hr, hs, hw, abstractBody, currentRead ev inv hm] using
      (Refines.more (out := none) rel (ih ws ss vs f rel facts hk))

structure Interface where
  base : Edge
  methodId : Nat
  deriving DecidableEq, Repr

def admit (req actual : Interface) (c : Client) : Bool :=
  decide (req = actual ∧ req.base.consumer ≠ actual.base.provider.owner) &&
    check req.base.consumer actual.base.provider 0 0 empty c

structure Linked (req edge : Interface) (p : Provider S) (laws : Interface → Contract) (c : Client) : Prop where
  admitted : admit req edge c = true
  surface : edge.base.provider = p.surface
  methodBinding : edge.methodId = p.methodId
  evidence : Evidence p (laws edge)

theorem linkedSimulation (h : Linked req edge p laws c) :
    Refines p.toProvider (run p.body p.update [] [] c)
      (run (abstractBody (laws edge).toMeaning) (abstractUpdate (laws edge)) [] [] c) := by
  obtain ⟨edgeOk,ok⟩ := Bool.and_eq_true_iff.mp h.admitted
  exact simulation h.evidence (of_decide_eq_true edgeOk).2 c [] [] [] empty .nil
    (by intro r i hf; contradiction) ok

/-- All boundary states in a closed admitted execution, including terminal
    failure, satisfy the predicate. Every reached law audit succeeds. -/
theorem preservation (h : Linked req edge p laws c) : (run p.body p.update [] [] c).Safe p.toProvider :=
  (linkedSimulation h).safe

theorem opacity {p : Provider P} {q : Provider Q} (hp : Linked req edge p laws c)
    (hq : Linked req edge q laws c) :
    (run p.body p.update [] [] c).publicResult = (run q.body q.update [] [] c).publicResult :=
  (linkedSimulation hp).sameResult.trans (linkedSimulation hq).sameResult.symm

#print axioms atomicFailure
#print axioms immutableCheck
#print axioms immutableRun
#print axioms killsEveryObservation
#print axioms staleUseRefused
#print axioms simulation
#print axioms preservation
#print axioms opacity

end Vva.Sealed.Mutation
