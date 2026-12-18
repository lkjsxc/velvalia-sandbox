import SealedMutation

namespace Vva.Sealed.Mutation.Counter

def surface : Surface := ⟨⟨1, 3⟩, 7, 10, 11, 12, 13, 14, 1⟩
def api : Interface := ⟨⟨⟨1, 2⟩, 0, surface⟩, 15⟩

def initial (x : Word) : Option Word := if x.toNat ≤ 256 then some x else none

def successor (x : Word) := BitVec.ofNat 64 (x.toNat + 1)

def advance (x : Word) : Option Word := if x.toNat < 256 then some (successor x) else none

def contract (_ : Interface) : Contract := ⟨⟨initial⟩, advance⟩

private theorem successorBound (h : w.toNat < 256) : (successor w).toNat ≤ 256 := by
  simp [successor, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (show w.toNat + 1 < 2^64 by omega)]
  omega

def scalar : Provider Word where
  surface := surface
  valid w := w.toNat ≤ 256
  model := some
  body := ⟨initial, fun _ w => some w, fun _ => none⟩
  methodId := api.methodId
  update w := if w.toNat < 256 then .ok (successor w) else .trap w

theorem scalarEvidence : Evidence scalar (contract api) := by
  constructor
  · constructor
    · intro x
      by_cases h : x.toNat ≤ 256 <;> simp [scalar, contract, initial, h]
    · exact fun w _ => ⟨w, rfl, fun _ => rfl⟩
  · intro s w _ hm
    change some s = some w at hm
    cases Option.some.inj hm
    by_cases h : s.toNat < 256 <;> simp [scalar, contract, advance, h, successorBound]

/-- Byte-and-carry encoding with a full-width cached public word. At count
    256 the carry selects the limit and masks the low byte. -/
structure Cached where
  low : BitVec 8
  carry : Bool
  cache : Word
  deriving DecidableEq, Repr

def Cached.value (s : Cached) : Word :=
  if s.carry then 256 else BitVec.ofNat 64 s.low.toNat

def Cached.valid (s : Cached) : Prop := s.cache.toNat ≤ 256 ∧ s.value = s.cache

def pack (w : Word) : Cached := ⟨BitVec.ofNat 8 w.toNat, decide (w.toNat = 256), w⟩

theorem packValid (h : w.toNat ≤ 256) : (pack w).valid := by
  refine ⟨h, ?_⟩
  apply BitVec.eq_of_toNat_eq
  by_cases full : w.toNat = 256
  · simp [Cached.value, pack, full]
  · have small : w.toNat < 2^8 := by omega
    have wide : w.toNat < 2^64 := by omega
    simp [Cached.value, pack, full, BitVec.toNat_ofNat, Nat.mod_eq_of_lt small, Nat.mod_eq_of_lt wide]

def increment (s : Cached) : Exit Cached :=
  if s.cache.toNat < 256 then .ok (pack (successor s.cache)) else .trap s

def cached : Provider Cached where
  surface := surface
  methodId := api.methodId
  valid := Cached.valid
  model s := some s.cache
  body := ⟨fun w => (initial w).map pack, fun side s =>
    some (match side with | .left => s.cache | .right => s.value), fun _ => none⟩
  update := increment

theorem cachedEvidence : Evidence cached (contract api) := by
  constructor
  · constructor
    · intro w
      by_cases h : w.toNat ≤ 256
      · simpa [cached, initial, contract, h] using And.intro (packValid h) (show (pack w).cache = w from rfl)
      · simp [cached, initial, contract, h]
    · intro s hv
      refine ⟨s.cache, rfl, ?_⟩
      intro side
      cases side with
      | left => rfl
      | right => exact congrArg some hv.2
  · intro s w _ hm
    change some s.cache = some w at hm
    cases Option.some.inj hm
    by_cases h : s.cache.toNat < 256
    · exact (by simpa [cached, increment, contract, advance, h, pack] using packValid (successorBound h))
    · simp [cached, increment, contract, advance, h]

/-- Incrementing only the narrow digit loses the carry on 255 → 256.
    The public cache still advances as specified. -/
def lostCarry : Provider Cached := {cached with update := (fun s =>
  if s.cache.toNat < 256 then .ok ⟨s.low + 1, s.carry, successor s.cache⟩ else .trap s)}

def overflowPost : Cached := ⟨0, false, 256⟩

theorem plausibleCache :
    lostCarry.update (pack 255) = .ok overflowPost ∧
    lostCarry.model overflowPost = advance 255 ∧
    lostCarry.body.read .left overflowPost = some 256 ∧
    lostCarry.body.read .right overflowPost = some 0 := by decide

theorem overflowRefused : ¬ Evidence lostCarry m := by
  intro ev
  have h := ev.change (pack 255) 255 (packValid (by decide)) rfl
  rw [plausibleCache.1] at h
  exact (by decide : overflowPost.value ≠ overflowPost.cache) h.1.2

/-- At the limit, a premature low-byte store leaves even the two concrete
    readers agreeing and the predicate true. It still changes the receiver. -/
def partialWrite : Provider Cached := {cached with update := (fun s =>
  if s.cache.toNat < 256 then .ok (pack (successor s.cache))
  else .trap {s with low := s.low + 1})}

def partialPost : Cached := ⟨1, true, 256⟩

theorem partialWitness :
    partialWrite.update (pack 256) = .trap partialPost ∧
    partialPost.valid ∧ partialPost.cache = (pack 256).cache ∧ partialPost ≠ pack 256 := by
  exact ⟨rfl, ⟨by decide, rfl⟩, rfl, by decide⟩

theorem partialRefused : ¬ Evidence partialWrite m := by
  intro ev
  have h := ev.change (pack 256) 256 (packValid (by decide)) rfl
  rw [partialWitness.1] at h
  exact partialWitness.2.2.2 h.1

/-- Weakening the private predicate or changing the model cannot rescue
    these exact methods. Both witnesses start at actual constructor results. -/
private theorem fromMake {p : Provider S} (ev : Evidence p m) (hx : p.body.make x = some s) :
    p.valid s ∧ ∃ w, p.model s = some w := by
  have h := ev.make x
  rw [hx] at h
  obtain ⟨inv,w,_,hm⟩ := h
  exact ⟨inv,w,hm⟩

theorem lostCarryAnyDeclaration (valid : Cached → Prop) (model : Cached → Option Word) :
    ¬ Evidence {lostCarry with valid := valid, model := model} m := by
  intro ev
  obtain ⟨inv,w,hm⟩ := fromMake ev (x := 255) (s := pack 255) rfl
  have post := ev.change _ w inv hm
  change (match lostCarry.update (pack 255) with
    | .ok t => valid t ∧ ∃ v, m.update w = some v ∧ model t = some v
    | .trap t => t = pack 255 ∧ m.update w = none) at post
  rw [plausibleCache.1] at post
  obtain ⟨v,_,hr⟩ := ev.observe overflowPost post.1
  have l : (some (256 : Word)) = some v := hr .left
  have r : (some (0 : Word)) = some v := hr .right
  exact (by decide : (256 : Word) ≠ 0) (Option.some.inj (l.trans r.symm))

theorem partialAnyDeclaration (valid : Cached → Prop) (model : Cached → Option Word) :
    ¬ Evidence {partialWrite with valid := valid, model := model} m := by
  intro ev
  obtain ⟨inv,w,hm⟩ := fromMake ev (x := 256) (s := pack 256) rfl
  have post := ev.change _ w inv hm
  change (match partialWrite.update (pack 256) with
    | .ok t => valid t ∧ ∃ v, m.update w = some v ∧ model t = some v
    | .trap t => t = pack 256 ∧ m.update w = none) at post
  rw [partialWitness.1] at post
  exact partialWitness.2.2.2 post.1


/-- Always returning unchanged is valid but violates the public increment. -/
theorem wrongDeltaRefused : ¬ Evidence {cached with update := Exit.ok} (contract api) := by
  intro ev
  obtain ⟨_, w, hw, hm⟩ := ev.change (pack 3) 3 (packValid (by decide)) rfl
  have four : advance 3 = some 4 := rfl
  have three : some (3 : Word) = some w := hm
  exact (by decide : (3 : Word) ≠ 4) (Option.some.inj (three.trans (hw.symm.trans four)))

def readUpdateRead : Client :=
  .make (.literal 255) (.read .left 0 (.update 0 (.emit (.reg 0)
    (.read .right 0 (.useObserved 0 0 (.ret (.reg 0)))))))

theorem scalarLink (h : admit api api c = true) : Linked api api scalar contract c :=
  ⟨h, rfl, rfl, scalarEvidence⟩

theorem cachedLink (h : admit api api c = true) : Linked api api cached contract c :=
  ⟨h, rfl, rfl, cachedEvidence⟩

theorem allClients (h : admit api api c = true) :
    (run scalar.body scalar.update [] [] c).publicResult =
    (run cached.body cached.update [] [] c).publicResult :=
  opacity (scalarLink h) (cachedLink h)

theorem freshObservation :
    admit api api readUpdateRead = true ∧
    (run cached.body cached.update [] [] readUpdateRead).publicResult = ([255], some 256) := by decide

theorem staleRefused :
    admit api api (.make (.literal 255) (.read .left 0 (.update 0
      (.useObserved 0 0 (.ret (.reg 0)))))) = false := by decide

/-- Creating another handle shifts indices; changing it preserves the
    original receiver's observation. -/
theorem disjointObservation :
    admit api api (.make (.literal 3) (.read .left 0 (.make (.literal 3)
      (.update 0 (.useObserved 0 1 (.ret (.reg 0))))))) = true := by decide

theorem failedPrefix :
    (run cached.body cached.update [] []
      (.make (.literal 256) (.emit (.literal 7) (.update 0 (.ret (.literal 1)))))).publicResult
        = ([7], none) := by decide

#print axioms scalarEvidence
#print axioms packValid
#print axioms cachedEvidence
#print axioms plausibleCache
#print axioms overflowRefused
#print axioms partialWitness
#print axioms partialRefused
#print axioms lostCarryAnyDeclaration
#print axioms partialAnyDeclaration
#print axioms wrongDeltaRefused
#print axioms allClients
#print axioms freshObservation
#print axioms staleRefused
#print axioms disjointObservation
#print axioms failedPrefix
end Vva.Sealed.Mutation.Counter
