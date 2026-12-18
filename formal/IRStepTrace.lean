import VectorBinding

/-! Construct actual finite Reach witnesses for controls. A single generic
    trace runner selects decoded successors; reference allocations are
    checked against the finite heap before a moving success. No fixture
    supplies a list of edge constructors or a transfer function. -/
namespace Vva.IRStepTrace
open PointFacts VectorPoint MovingVec AllocatorRefinement

private theorem header_key {p : Nat} {rows : List (Nat × Option Header)} {a : Header}
    (h : findHeader p rows = some a) : ∃ r, r ∈ rows ∧ r.1 = p := by
  induction rows with
  | nil => simp [findHeader] at h
  | cons r rest ih =>
    rcases r with ⟨q,v⟩
    by_cases eq : p = q
    · exact ⟨(q,v),List.mem_cons_self,eq.symm⟩
    · obtain ⟨r,hr,id⟩ := ih (by simpa [findHeader,eq] using h)
      exact ⟨r,List.mem_cons_of_mem _ hr,id⟩

private def apart (h : Heap) (base cap : Nat) (q : Nat) : Bool :=
  match h.header q,h.payload.get q with
  | some a,some b => base+16+cap ≤ a.base || a.base+16+b.capacity ≤ base
  | _,_ => true

def placementOK (h : Heap) (base cap : Nat) : Bool :=
  0 < base && base % 8 == 0 && base+16+cap ≤ maxWord &&
  h.headers.all (fun r => apart h base cap r.1)

theorem placement_sound {h : Heap} {base cap old : Nat} {excludeOld : Bool}
    (ok : placementOK h base cap = true) : Placement h old base cap excludeOld := by
  simp [placementOK,beq_iff_eq] at ok
  refine ⟨ok.1.1.1,ok.1.1.2,ok.1.2,?_⟩
  intro q a b ha hb _
  obtain ⟨r,mem,id⟩ := header_key ha
  have sep := ok.2 r.1 r.2 (by cases r; exact mem)
  rw [id] at sep
  simpa [apart,ha,hb] using sep

def moveOK (fr : Frame) (base : Nat) : Bool :=
  match sourceClass (fr.desc.capacity*2*stride) with
  | none => false
  | some k => placementOK fr.heap base (classCapacity k)

theorem move_place {fr : Frame} {base : Nat} (ok : moveOK fr base = true) :
    PlacementAt fr .move base := by
  intro a b ha hb k hk _ _
  have place : placementOK fr.heap base (classCapacity k) = true := by
    simpa [moveOK,hk] using ok
  have noSame : base ≠ a.base := by
    intro same
    have all := (placement_sound (old := fr.desc.pointer.epoch) (excludeOld := false) place).2.2.2
    have sep := all _ _ _ ha hb (Or.inl rfl)
    omega
  simpa using And.intro (placement_sound (old := fr.desc.pointer.epoch)
    (excludeOld := decide (dedicatedLimit < b.capacity)) place) noSame

theorem refuse_place (fr : Frame) : PlacementAt fr .refuse 0 := by
  intro a b _ _ k _ _ impossible
  exact False.elim (impossible rfl)

/-- Reference schedule for replay witnesses only. The general theorem
    in VectorFlow is quantified over HostLaws and NativeLaws. The two
    numeric addresses here are test choices, not proof-site metadata. -/
def effect? (runtime : List String) (text : NativeText) (d : IRStep.Delta)
    (fr : Option Frame) : Option (Option Frame) :=
  match d,fr with
  | .keep, _ => some fr
  | .new, none => some none
  | .new, some _ => none
  | .dispose, _ => some none
  | .append i, none =>
    if i == 0 then some (some (seed 4096)) else none
  | .append i, some f => do
    guard (f.desc.length != f.desc.capacity || moveOK f 8192)
    let .pushed h d ← boundNativePush runtime text referenceHost referenceNative f.heap f.desc i .move 8192 | none
    return some (advance f h d)
  | .failedPush _, none => some none
  | .failedPush i, some f => do
    let .trapped h d ← boundNativePush runtime text referenceHost referenceNative f.heap f.desc i .refuse 0 | none
    return some {f with heap := h, desc := d}

theorem effect_sound {runtime text d fr next}
    (ran : effect? runtime text d fr = some next) :
    Effect runtime text referenceHost referenceNative d fr next := by
  cases d with
  | keep =>
    simp [effect?] at ran
    subst next; exact .keep _
  | new =>
    cases fr <;> simp [effect?] at ran
    subst next; exact .new
  | dispose =>
    simp [effect?] at ran
    subst next; exact .dispose _
  | append i =>
    cases fr with
    | none =>
      by_cases eq : i = 0
      · subst i
        simp [effect?] at ran
        subst next
        exact .seed 4096 (by unfold InitialPlacement; decide) (seed_effect referenceLaws referenceNativeLaws 4096)
      · simp [effect?,eq] at ran
    | some f =>
      simp only [effect?] at ran
      by_cases full : f.desc.length = f.desc.capacity
      · have good : moveOK f 8192 = true := by
          by_cases good : moveOK f 8192 = true
          · exact good
          · simp [full,Bool.not_eq_true] at good
            simp [full,good,guard] at ran
            change none = some next at ran
            contradiction
        simp [full,good,guard] at ran
        generalize run : boundNativePush runtime text referenceHost referenceNative f.heap f.desc i .move 8192 = r at ran
        cases r with
        | none => simp at ran
        | some out =>
          cases out with
          | trapped h d => simp at ran
          | pushed h d =>
            simp at ran
            subst next
            exact .append f i .move 8192 h d (fun _ => move_place good) run
      · simp [full,guard] at ran
        generalize run : boundNativePush runtime text referenceHost referenceNative f.heap f.desc i .move 8192 = r at ran
        cases r with
        | none => simp at ran
        | some out =>
          cases out with
          | trapped h d => simp at ran
          | pushed h d =>
            simp at ran
            subst next
            exact .append f i .move 8192 h d (fun h => False.elim (full h)) run
  | failedPush i =>
    cases fr with
    | none =>
      simp [effect?] at ran
      subst next; exact .seedFailed i
    | some f =>
      simp only [effect?] at ran
      generalize run : boundNativePush runtime text referenceHost referenceNative f.heap f.desc i .refuse 0 = r at ran
      cases r with
      | none => simp at ran
      | some out =>
        cases out with
        | pushed h d => simp at ran
        | trapped h d =>
          simp at ran
          subst next
          exact .failed f i .refuse 0 h d (fun _ => refuse_place f) run

abbrev Visit := Nat × VectorPoint.State

private def choose (ts : List IRStep.Transition) (fail : Bool) : Option IRStep.Transition :=
  ts.find? (fun t => (t.kind == .trap) == fail)

def step? (p : IRStep.Program) (runtime : List String) (text : NativeText)
    (v : Visit) (fail : Bool) : Option Visit := do
  let ts ← IRStep.successors p v.1 v.2.logical
  let t ← choose ts fail
  let fr ← effect? runtime text t.delta v.2.backing
  return (t.target,⟨t.apply v.2.logical,fr⟩)

theorem step_sound {p runtime text v w fail}
    (ran : step? p runtime text v fail = some w) :
    VectorPoint.Edge p runtime text referenceHost referenceNative v.1 v.2 w.1 w.2 := by
  unfold step? at ran
  cases h : IRStep.successors p v.1 v.2.logical with
  | none => simp [h] at ran
  | some ts =>
    rw [h] at ran
    change (choose ts fail).bind (fun t =>
      (effect? runtime text t.delta v.2.backing).bind (fun fr =>
        some (t.target, ⟨t.apply v.2.logical,fr⟩))) = some w at ran
    cases ht : choose ts fail with
    | none => simp [ht] at ran
    | some t =>
      rw [ht] at ran
      change (effect? runtime text t.delta v.2.backing).bind _ = some w at ran
      cases hf : effect? runtime text t.delta v.2.backing with
      | none => simp [hf] at ran
      | some fr =>
        rw [hf] at ran
        change some (t.target, ⟨t.apply v.2.logical,fr⟩) = some w at ran
        have eq := Option.some.inj ran
        subst w
        exact ⟨t,⟨ts,h,List.mem_of_find?_eq_some (by simpa [choose] using ht)⟩,rfl,rfl,effect_sound hf⟩

/-- The fuel bounds only this existence witness, never the universal
    safety proof. The caller names a numeric point and predicate, not a
    proof of any incoming edge. -/
def seek (p : IRStep.Program) (runtime : List String) (text : NativeText)
    (test selectTrap : Visit → Bool) : Nat → Visit → Option Visit
  | 0, _ => none
  | fuel+1, v =>
    if test v then some v else do
      seek p runtime text test selectTrap fuel (← step? p runtime text v (selectTrap v))

theorem seek_sound {p runtime text test selectTrap fuel v w}
    (path : Reach (VectorPoint.Start p) (VectorPoint.Edge p runtime text referenceHost referenceNative) v.1 v.2)
    (ran : seek p runtime text test selectTrap fuel v = some w) :
    Reach (VectorPoint.Start p) (VectorPoint.Edge p runtime text referenceHost referenceNative) w.1 w.2 := by
  induction fuel generalizing v with
  | zero => simp [seek] at ran
  | succ fuel ih =>
    by_cases found : test v = true
    · simp [seek,found] at ran
      subst w; exact path
    · simp [seek,found] at ran
      cases hs : step? p runtime text v (selectTrap v) with
      | none => simp [hs] at ran
      | some next =>
        simp [hs] at ran
        exact ih (.step path (step_sound hs)) ran

def start? (p : IRStep.Program) : Option Visit := do
  let s ← (IRStep.entries p).head?
  return (0,⟨s,none⟩)

theorem start_sound {p v} (h : start? p = some v) :
    Reach (VectorPoint.Start p) (VectorPoint.Edge p runtime text referenceHost referenceNative) v.1 v.2 := by
  unfold start? at h
  cases hs : (IRStep.entries p).head? with
  | none => simp [hs] at h
  | some s =>
    simp [hs] at h
    subst v
    obtain ⟨rest,eq⟩ := List.head?_eq_some_iff.mp hs
    exact .entry ⟨⟨rfl,by rw [eq]; simp⟩,rfl⟩

def witness (p : IRStep.Program) (runtime : List String) (text : NativeText)
    (test : Visit → Bool) (selectTrap : Visit → Bool := fun _ => false) : Option Visit := do
  seek p runtime text test selectTrap 4096 (← start? p)

theorem witness_sound {p runtime text test selectTrap v}
    (ran : witness p runtime text test selectTrap = some v) :
    Reach (VectorPoint.Start p) (VectorPoint.Edge p runtime text referenceHost referenceNative) v.1 v.2 := by
  unfold witness at ran
  cases hs : start? p with
  | none => simp [hs] at ran
  | some w =>
    simp only [hs,Option.bind_some] at ran
    exact seek_sound (start_sound hs) ran

theorem seek_found {p runtime text test selectTrap fuel v w}
    (ran : seek p runtime text test selectTrap fuel v = some w) : test w = true := by
  induction fuel generalizing v with
  | zero => simp [seek] at ran
  | succ fuel ih =>
    by_cases found : test v = true
    · simp [seek,found] at ran
      subst w; exact found
    · simp [seek,found] at ran
      cases hs : step? p runtime text v (selectTrap v) with
      | none => simp [hs] at ran
      | some next =>
        simp [hs] at ran
        exact ih ran

theorem witness_exists {p runtime text test selectTrap}
    (ok : (witness p runtime text test selectTrap).isSome = true) :
    ∃ v : Visit, Reach (VectorPoint.Start p) (VectorPoint.Edge p runtime text referenceHost referenceNative) v.1 v.2 ∧
      test v = true := by
  cases hw : witness p runtime text test selectTrap with
  | none => simp [hw] at ok
  | some v =>
    refine ⟨v,witness_sound hw,?_⟩
    unfold witness at hw
    cases hs : start? p with
    | none => simp [hs] at hw
    | some w =>
      simp only [hs,Option.bind_some] at hw
      exact seek_found hw

#print axioms witness_exists

#print axioms placement_sound
#print axioms move_place
#print axioms effect_sound
#print axioms step_sound
#print axioms witness_sound
end Vva.IRStepTrace
