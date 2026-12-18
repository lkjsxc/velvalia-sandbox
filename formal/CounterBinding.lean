import CounterSlots

namespace Vva.CounterIR
open Calls Sealed.Mutation.Counter

structure Sites where
  publish : RowSite
  full : RowSite
  deriving Repr, DecidableEq

def method (p : Program) (s : Cached) :=
  run p 2 incrementSlot [.ref true false] {receiver := some s}

def reader (p : Program) (s : Cached) :=
  run p 1 readSlot [.ref false false] {receiver := some s}

def factory (p : Program) (w : Word) := run p 1 makeSlot [.word w] {}

def expected (cert : Sites) (s : Cached) : Result :=
  match increment s with
  | .ok t => ⟨.returned .unit, {receiver := some t, lastWrite := some cert.publish}, []⟩
  | .trap t => ⟨.trapped (.explicit cert.full "counter full"), {receiver := some t}, []⟩

def agrees (p : Program) (cert : Sites) (s : Cached) : Bool :=
  decide (method p s = some (expected cert s)) &&
  decide (reader p s = some ⟨.returned (.word s.cache), {receiver := some s}, []⟩)

def small (n : Nat) := BitVec.ofNat 64 n

/-- At the limit the carry masks the low byte. Both families are required even
    though the constructor emits just one of the 256 full representations. -/
def entry (n : Nat) (full : Bool) : Cached :=
  ⟨BitVec.ofNat 8 n, full, if full then 256 else small n⟩

def point (p : Program) (c : Sites) (n : Nat) : Bool :=
  agrees p c (entry n false) && agrees p c (entry n true) &&
  decide (factory p (small n) = some ⟨.returned (.owned (pack (small n))), {}, []⟩)

/-- Balanced proof of a finite interval. Kernel reductions are independent at
    each leaf, so replay never needs all 512 executions in one reduction. -/
def Cover (ok : Nat → Bool) (start : Nat) : Nat → Prop
  | 0 => ok start = true
  | d+1 => Cover ok start d ∧ Cover ok (start + 2^d) d

theorem Cover.get {ok : Nat → Bool} {start depth : Nat} (h : Cover ok start depth)
    (lo : start ≤ i) (hi : i < start + 2^depth) : ok i = true := by
  induction depth generalizing start with
  | zero =>
    have : i = start := by simp at hi; omega
    simpa [this] using h
  | succ d ih =>
    change Cover ok start d ∧ Cover ok (start + 2^d) d at h
    rw [Nat.pow_succ] at hi
    by_cases lt : i < start + 2^d
    · exact ih h.1 lo lt
    · exact ih h.2 (by omega) (by omega)

private theorem enumerate (s : Cached) (v : s.valid) :
    s = entry s.low.toNat s.carry := by
  obtain ⟨low,carry,cache⟩ := s
  obtain ⟨_,hv⟩ := v
  cases carry <;> simp_all [entry,Cached.value,small]

structure Admitted (p : Program) (c : Sites) : Prop where
  cases : Cover (point p c) 0 8
  limit : factory p 256 = some ⟨.returned (.owned (pack 256)), {}, []⟩
  outside : ∀ w : Word, 256 < w.toNat →
    ∃ site, factory p w = some ⟨.trapped (.explicit site "counter input out of range"), {}, []⟩

theorem binding (h : Admitted p c) (s : Cached) (v : s.valid) :
    method p s = some (expected c s) ∧
    reader p s = some ⟨.returned (.word s.cache), {receiver := some s}, []⟩ := by
  have bound : s.low.toNat < 0 + 2^8 := s.low.isLt
  have tested := h.cases.get (Nat.zero_le _) bound
  simp only [point, Bool.and_eq_true] at tested
  have ok : agrees p c s = true := by
    rw [enumerate s v]
    cases s.carry
    · exact tested.1.1
    · exact tested.1.2
  simpa [agrees] using ok

/-- Actual slot outcome, carrier invariant and public transition. Structural
    execution failure has no admitted case. Trap equality includes the absence
    of a prior receiver write and the exact callee row. -/
theorem normalAndTrap (h : Admitted p c) (s : Cached) (v : s.valid) :
    (∃ t, method p s = some ⟨.returned .unit,
          {receiver := some t, lastWrite := some c.publish}, []⟩ ∧
       t.valid ∧ advance s.cache = some t.cache) ∨
    (method p s = some ⟨.trapped (.explicit c.full "counter full"),
          {receiver := some s}, []⟩ ∧ advance s.cache = none) := by
  have hm := (binding h s v).1
  have law := cachedEvidence.change s s.cache v rfl
  simp only [cached, contract] at law
  unfold expected at hm
  cases e : increment s with
  | ok t =>
    rw [e] at hm law
    obtain ⟨inv,w,adv,eq⟩ := law
    exact .inl ⟨t,hm,inv,Option.some.inj eq ▸ adv⟩
  | trap t =>
    rw [e] at hm law
    exact .inr ⟨law.1 ▸ hm,law.2⟩

theorem factoryLaw (h : Admitted p c) (w : Word) :
    if w.toNat ≤ 256 then factory p w = some ⟨.returned (.owned (pack w)), {}, []⟩
    else ∃ site, factory p w = some ⟨.trapped (.explicit site "counter input out of range"), {}, []⟩ := by
  split
  next le =>
    by_cases eq : w.toNat = 256
    · have hw : w = 256 := BitVec.eq_of_toNat_eq eq
      simpa [hw] using h.limit
    · have bound : w.toNat < 0 + 2^8 := by omega
      have tested := h.cases.get (Nat.zero_le _) bound
      simpa [point,small] using (of_decide_eq_true (Bool.and_eq_true_iff.mp tested).2)
  next n => exact h.outside w (by omega)

/-- Erase locations only after proving total decoded execution on valid
    entries. Both observer roles use the one actual read export of this file. -/
private def eraseUpdate (r : Result) : Option (Sealed.Mutation.Exit Cached) := do
  let s ← r.heap.receiver
  match r.control with
  | .returned .unit => return .ok s
  | .trapped _ => return .trap s
  | _ => none

def owner (p : Program) : Sealed.Mutation.Provider Cached :=
  {cached with
    body := ⟨fun w => (factory p w).bind fun r => match r.control with
                 | .returned (.owned s) => some s | _ => none,
             fun _ s => (reader p s).bind fun r => match r.control with
                 | .returned (.word w _) => some w | _ => none,
             fun _ => none⟩
    update := fun s => ((method p s).bind eraseUpdate).getD (.trap s)}

theorem ownerEvidence (h : Admitted p c) : Sealed.Mutation.Evidence (owner p) (contract api) := by
  constructor
  · constructor
    · intro w
      have hm := factoryLaw h w
      by_cases hw : w.toNat ≤ 256
      · rw [if_pos hw] at hm
        simpa [owner,hm,cached,contract,initial,hw] using
          And.intro (packValid hw) (show (pack w).cache = w from rfl)
      · rw [if_neg hw] at hm
        obtain ⟨site,hr⟩ := hm
        simp [owner,hr,cached,contract,initial,hw]
    · intro s hv
      exact ⟨s.cache,rfl,fun _ => by simp [owner,(binding h s hv).2]⟩
  · intro s w hv model
    have law := cachedEvidence.change s w hv model
    have eq : (owner p).update s = increment s := by
      simp only [owner,(binding h s hv).1,Option.bind_some,expected]
      cases increment s <;> rfl
    rw [eq]
    exact law

#print axioms ownerEvidence
inductive Verdict where
  | pass | unsupported | refused (site : RowSite)
  deriving DecidableEq, Repr

private def methodReturn (p : Program) : Option RowSite := do
  let fn ← p[incrementSlot]?
  let row ← fn.code.getLast?
  let .ret _ := row.op | none
  return row.site

/-- On failure, report a write (even an idempotent one) before the actual
    trap, or the trap itself when the method never wrote. If a returning
    method never wrote, its terminal return owns the missed postcondition.
    The file decoder requires exactly one return, at the end of the method. -/
def reviewMethod (p : Program) (c : Sites) (s : Cached) : Verdict := Id.run do
  let some r := method p s | return .unsupported
  if r = expected c s then return .pass
  if let some site := r.heap.lastWrite then return .refused site
  match r.control with
  | .trapped t => return .refused t.site
  | .returned _ => return ((methodReturn p).map Verdict.refused).getD .unsupported
  | .running => return .unsupported

theorem witnessRefuses (v : s.valid) (bad : reviewMethod p c s = .refused site) :
    ¬ Admitted p c := by
  intro admitted
  simp [reviewMethod,(binding admitted s v).1,Id.run] at bad

#print axioms witnessRefuses
def ProviderLaw (rows : List String) (c : Sites) : Prop :=
  ∃ p, decode rows = some p ∧ Admitted p c

theorem fileLaw (h : ProviderLaw rows c) :
    ∃ p, decode rows = some p ∧
      ∀ s : Cached, s.valid → method p s = some (expected c s) ∧
        reader p s = some ⟨.returned (.word s.cache), {receiver := some s}, []⟩ := by
  obtain ⟨p,decoded,admitted⟩ := h
  exact ⟨p,decoded,binding admitted⟩

structure Claim where
  useSite : RowSite
  readSite : RowSite
  right : Bool
  deriving DecidableEq, Repr

/-- The probe must execute the named use and return normally. A lookup on an
    absent row or an old epoch cannot discharge this client-owned claim. -/
def clientCheck (p : Program) (c : Claim) : Bool :=
  match run p 3 probeSlot [] {} with
  | some ⟨.returned (.word ..),_,uses⟩ => currentAt uses c.useSite c.readSite c.right
  | _ => false

def ClientLaw (rows : List String) (c : Sites) (claim : Claim) : Prop :=
  ∃ p, decode rows = some p ∧ Admitted p c ∧ clientCheck p claim = true

theorem refusedProvider (hp : decode rows = some p) (bad : ¬ Admitted p c) : ¬ ProviderLaw rows c := by
  rintro ⟨q,hq,ha⟩
  rw [hp] at hq
  exact bad (Option.some.inj hq ▸ ha)

theorem refusedClient (hp : decode rows = some p) (bad : clientCheck p claim = false) :
    ¬ ClientLaw rows c claim := by
  rintro ⟨q,hq,_,ha⟩
  rw [hp] at hq
  cases Option.some.inj hq
  rw [bad] at ha
  contradiction

#print axioms fileLaw
#print axioms refusedProvider
#print axioms refusedClient
#print axioms binding
#print axioms normalAndTrap
#print axioms factoryLaw
end Vva.CounterIR
