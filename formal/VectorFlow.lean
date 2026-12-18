import IRStep
import VectorPoint

namespace Vva.VectorPoint
open MovingVec AllocatorRefinement PointFacts

def OutcomeLaw (s : Frame) : PushResult → Prop
  | .pushed h d =>
    Live (published s h d) (s.counter+1) ∧
    (s.desc.length = s.desc.capacity → retired s (published s h d)) ∧
    (s.desc.length ≠ s.desc.capacity → d.pointer = s.desc.pointer)
  | .trapped h d => h = s.heap ∧ d = s.desc ∧ s.counter = 4

theorem push_outcome {runtime : List String} {text : NativeText}
    (decoded : decode runtime = some good) (recognized : nativeRecognized text = true)
    {host : Host} {ops : NativeOps} (hlaws : HostLaws host) (nlaws : NativeLaws ops)
    {s : Frame} (live : Live s s.counter) (armed : Armed s) (test : s.counter < 6)
    (choice : Choice) (base : Nat)
    (place : s.desc.length = s.desc.capacity → PlacementAt s choice base) :
    ∃ out, boundNativePush runtime text host ops s.heap s.desc s.counter choice base = some out ∧
      OutcomeLaw s out := by
  by_cases full : s.desc.length = s.desc.capacity
  · obtain ⟨out,ran,_,law⟩ := full_transition live armed test full decoded recognized hlaws nlaws
      choice base (place full)
    refine ⟨out,ran,?_⟩
    cases out with
    | trapped h d =>
      exact ⟨law.1,law.2.1,full_count live test full⟩
    | pushed h d =>
      exact ⟨law.1,fun _ => law.2.1,fun hn => False.elim (hn full)⟩
  · obtain ⟨h,d,ran,liv,ptr⟩ := nonfull live test full decoded recognized nlaws choice base
    exact ⟨.pushed h d,ran,liv,fun hf => False.elim (full hf),fun _ => ptr⟩



/-- The backing component is quiescent between effects. Live reference
    holders and item temporaries are tracked by IRStep, not duplicated in
    this frame. At a push the checked receiver and item arm this component. -/
def HeapMatches (contents : Option (List Nat)) (f : Option Frame) : Prop :=
  match contents with
  | none => f = none
  | some [] => f = none
  | some (x::xs) => ∃ fr, f = some fr ∧ Live fr (x::xs).length ∧
      fr.counter = (x::xs).length ∧ Idle fr ∧ x::xs = List.range (x::xs).length

def advance (fr : Frame) (h : Heap) (d : Descriptor) : Frame :=
  {published fr h d with counter := fr.counter+1}

def AppendReady (s : IRStep.State) (i : Nat) : Prop :=
  ∃ xs, s.contents = some xs ∧ xs = List.range xs.length ∧ i = xs.length ∧ xs.length < 6

theorem append_ready {s : IRStep.State} {i : Nat}
    (ok : IRStep.deltaSafe s (.append i) = true) : AppendReady s i := by
  cases hs : s.contents with
  | none => simp [IRStep.deltaSafe,hs] at ok
  | some xs =>
    simp [IRStep.deltaSafe,hs,beq_iff_eq] at ok
    exact ⟨xs,hs,ok.1.1,ok.1.2,ok.2⟩

/-- One physical effect per logical delta. In particular a failed push
    cannot realize the append edge. The null allocation is the separately
    validated seed schedule of formal6; terminal null failure and final
    cleanup remain host/trap-order boundaries. -/
inductive Effect (runtime : List String) (text : NativeText) (host : Host) (ops : NativeOps) :
    IRStep.Delta → Option Frame → Option Frame → Prop where
  | keep (fr) : Effect runtime text host ops .keep fr fr
  | new : Effect runtime text host ops .new none none
  | dispose (fr) : Effect runtime text host ops .dispose fr none
  | seed (base : Nat) (place : InitialPlacement base)
      (executed : finishPush ops (host.allocate emptyHeap base 1)
        ⟨⟨base+16,0⟩,0,4⟩ 0 0 = some (.pushed (VectorPoint.seed base).heap (VectorPoint.seed base).desc)) :
      Effect runtime text host ops (.append 0) none (some (VectorPoint.seed base))
  | seedFailed (i : Nat) : Effect runtime text host ops (.failedPush i) none none
  | append (fr : Frame) (i : Nat) (choice : Choice) (base : Nat) (h : Heap) (d : Descriptor)
      (place : fr.desc.length = fr.desc.capacity → PlacementAt fr choice base)
      (executed : boundNativePush runtime text host ops fr.heap fr.desc i choice base = some (.pushed h d)) :
      Effect runtime text host ops (.append i) (some fr) (some (advance fr h d))
  | failed (fr : Frame) (i : Nat) (choice : Choice) (base : Nat) (h : Heap) (d : Descriptor)
      (place : fr.desc.length = fr.desc.capacity → PlacementAt fr choice base)
      (executed : boundNativePush runtime text host ops fr.heap fr.desc i choice base = some (.trapped h d)) :
      Effect runtime text host ops (.failedPush i) (some fr) (some {fr with heap := h, desc := d})

private theorem heap_nonempty {xs : List Nat} {fr : Frame}
    (m : HeapMatches (some xs) (some fr)) :
    Live fr xs.length ∧ fr.counter = xs.length ∧ Idle fr ∧ xs = List.range xs.length := by
  cases xs with
  | nil => simp [HeapMatches] at m
  | cons x xs =>
    obtain ⟨f,eq,rest⟩ := m
    cases eq
    exact rest

private theorem heap_empty {xs : List Nat}
    (m : HeapMatches (some xs) none) : xs = [] := by
  cases xs with
  | nil => rfl
  | cons x xs => simp [HeapMatches] at m

private theorem heap_publish {xs : List Nat} {fr : Frame}
    (positive : 0 < xs.length) (liv : Live fr xs.length)
    (counter : fr.counter = xs.length) (idle : Idle fr) (pref : xs = List.range xs.length) :
    HeapMatches (some xs) (some fr) := by
  cases xs with
  | nil => simp at positive
  | cons x xs => exact ⟨fr,rfl,liv,counter,idle,pref⟩

/-- Per-predecessor physical transfer. Its cases are effects of decoded
    instructions; no PC, loop bound variable, or fixture shape occurs. -/
theorem transfer {runtime text host ops}
    (decoded : decode runtime = some good) (recognized : nativeRecognized text = true)
    (hlaws : HostLaws host) (nlaws : NativeLaws ops)
    {s : IRStep.State} {t : IRStep.Transition} {fr next : Option Frame}
    (m : HeapMatches s.contents fr) (ok : IRStep.deltaSafe s t.delta = true)
    (eff : Effect runtime text host ops t.delta fr next) :
    HeapMatches (t.apply s).contents next := by
  cases t with
  | mk kind target slots delta =>
    cases eff with
    | keep f => exact m
    | new => rfl
    | dispose f => rfl
    | seed base place executed =>
      obtain ⟨xs,hs,_,_,_⟩ := append_ready ok
      rw [hs] at m
      have empty := heap_empty m
      subst xs
      change HeapMatches (s.contents.map (· ++ [0])) (some (VectorPoint.seed base))
      rw [hs]
      exact ⟨_,rfl,seed_live base place,rfl,⟨rfl,rfl⟩,rfl⟩
    | seedFailed i => exact m
    | append f i choice base h d place executed =>
      obtain ⟨xs,hs,_,index,small⟩ := append_ready ok
      rw [hs] at m
      obtain ⟨liv,counter,idle,pref⟩ := heap_nonempty m
      have live : Live f f.counter := counter ▸ liv
      have ci : i = f.counter := index.trans counter.symm
      have bound : f.counter < 6 := counter ▸ small
      let a := arm f f.origin 0
      have la : Live a a.counter := arm_live live _ _
      have aa : Armed a := ⟨rfl,rfl⟩
      obtain ⟨out,ran,law⟩ := push_outcome decoded recognized hlaws nlaws la aa bound choice base place
      have actual : boundNativePush runtime text host ops a.heap a.desc a.counter choice base = some (.pushed h d) := by
        simpa [a,arm,ci] using executed
      have eq : out = .pushed h d := Option.some.inj (ran.symm.trans actual)
      subst out
      have nextLive : Live (advance f h d) (f.counter+1) := counter_live law.1
      change HeapMatches (s.contents.map (· ++ [i])) (some (advance f h d))
      rw [hs]
      apply heap_publish
      · simp
      · simpa [counter] using nextLive
      · simp [advance,published,counter]
      · exact ⟨rfl,rfl⟩
      · rw [List.length_append]; simp only [List.length_singleton, List.range_succ]; rw [← pref,index]
    | failed f i choice base h d place executed =>
      have ok' : IRStep.deltaSafe s (.append i) = true := ok
      obtain ⟨xs,hs,_,index,small⟩ := append_ready ok'
      rw [hs] at m
      obtain ⟨liv,counter,idle,pref⟩ := heap_nonempty m
      have live : Live f f.counter := counter ▸ liv
      have ci : i = f.counter := index.trans counter.symm
      have bound : f.counter < 6 := counter ▸ small
      let a := arm f f.origin 0
      have la : Live a a.counter := arm_live live _ _
      have aa : Armed a := ⟨rfl,rfl⟩
      obtain ⟨out,ran,law⟩ := push_outcome decoded recognized hlaws nlaws la aa bound choice base place
      have actual : boundNativePush runtime text host ops a.heap a.desc a.counter choice base = some (.trapped h d) := by
        simpa [a,arm,ci] using executed
      have eq : out = .trapped h d := Option.some.inj (ran.symm.trans actual)
      subst out
      have hh : h = f.heap := law.1
      have dd : d = f.desc := law.2.1
      subst h; subst d
      simpa [IRStep.Transition.apply,hs] using m

structure State where
  logical : IRStep.State
  backing : Option Frame

def Start (p : IRStep.Program) (pc : Nat) (s : State) : Prop :=
  IRStep.Start p pc s.logical ∧ s.backing = none

def Edge (p : IRStep.Program) (runtime : List String) (text : NativeText)
    (host : Host) (ops : NativeOps) (pc : Nat) (s : State) (q : Nat) (u : State) : Prop :=
  ∃ t, IRStep.Step p pc s.logical t ∧ q = t.target ∧ u.logical = t.apply s.logical ∧
    Effect runtime text host ops t.delta s.backing u.backing

theorem project_reach {p runtime text host ops pc s}
    (path : Reach (Start p) (Edge p runtime text host ops) pc s) :
    Reach (IRStep.Start p) (IRStep.Edge p) pc s.logical := by
  induction path with
  | entry h => exact .entry h.1
  | step _ e ih =>
    obtain ⟨t,move,target,logical,_⟩ := e
    exact .step ih ⟨t,move,target,logical⟩

/-- Reach induction includes the first allocation, both arms of every
    branch, all backedges and all trap cuts. No physical invariant is
    supplied at an intermediate program point. -/
theorem loop_invariant {p runtime text host ops pc s}
    (ok : IRStep.verify p = true)
    (decoded : decode runtime = some good) (recognized : nativeRecognized text = true)
    (hlaws : HostLaws host) (nlaws : NativeLaws ops)
    (path : Reach (Start p) (Edge p runtime text host ops) pc s) :
    HeapMatches s.logical.contents s.backing := by
  induction path with
  | @entry pc st h =>
    have hs := h.1.2
    have empty : st.logical.contents = none := by
      cases hm : p.mode <;> simp [IRStep.entries,hm] at hs
      · rcases hs with h | h <;> rw [h]
      · rw [hs]
    simp [empty,HeapMatches,h.2]
  | step prev e ih =>
    obtain ⟨t,move,target,logical,eff⟩ := e
    rw [logical]
    exact transfer decoded recognized hlaws nlaws ih
      (IRStep.delta_reachable ok (project_reach prev) move) eff

/-- At a non-null push, derive the physical preconditions from the
    decoded receiver/item and the invariant, rather than hard-coded locals. -/
theorem at_push {s : State} {base receiver item : Nat} {fr : Frame}
    (m : HeapMatches s.logical.contents s.backing)
    (ready : IRStep.PushReady s.logical base receiver item)
    (back : s.backing = some fr) :
    Live (arm fr base receiver) fr.counter ∧ Armed (arm fr base receiver) ∧ fr.counter < 6 := by
  obtain ⟨xs,hs,_,_,_,_,small,_⟩ := ready
  rw [hs,back] at m
  obtain ⟨liv,counter,_⟩ := heap_nonempty m
  exact ⟨arm_live (counter ▸ liv) _ _,⟨rfl,rfl⟩,counter ▸ small⟩

theorem index_at {s : State} {base ix : Nat} {fr : Frame}
    (m : HeapMatches s.logical.contents s.backing)
    (safe : IRStep.vectorIndex s.logical base ix = true)
    (back : s.backing = some fr) :
    ∃ i tag, IRStep.exactIndex s.logical ix = some (i,tag) ∧
      IRStep.stampCurrent tag base fr.desc.length = true ∧
      IndexCurrent (observation {fr with origin := base}) i {fr with origin := base} := by
  obtain ⟨xs,i,tag,hs,hi,_,lt,current⟩ := IRStep.vector_index_sound safe
  rw [hs,back] at m
  obtain ⟨liv,_,_,_⟩ := heap_nonempty m
  obtain ⟨a,b,dv,_,_⟩ := liv.backing
  refine ⟨i,tag,hi,by simpa [liv.length] using current,⟨⟨rfl,?_⟩,?_⟩⟩
  · change (fr.heap.resolve fr.desc.pointer).isSome = true
    rw [resolve_of dv.header dv.pointer]; rfl
  · simpa [observation,liv.length] using lt

theorem reached_index {p runtime text host ops pc s fr base ix dst}
    (ok : IRStep.verify p = true)
    (decoded : decode runtime = some good) (recognized : nativeRecognized text = true)
    (hlaws : HostLaws host) (nlaws : NativeLaws ops)
    (path : Reach (Start p) (Edge p runtime text host ops) pc s)
    (site : p.code[pc]? = some (.op (.readVec dst base ix)))
    (back : s.backing = some fr) :
    ∃ i tag, IRStep.exactIndex s.logical ix = some (i,tag) ∧
      IRStep.stampCurrent tag base fr.desc.length = true ∧
      IndexCurrent (observation {fr with origin := base}) i {fr with origin := base} := by
  have safe := IRStep.safe_reachable ok (project_reach path)
  exact index_at (loop_invariant ok decoded recognized hlaws nlaws path)
    (by simpa [IRStep.safe,site] using safe) back

theorem terminal {p runtime text host ops pc s q u}
    (cut : p.code.length ≤ pc) : ¬ Edge p runtime text host ops pc s q u := by
  rintro ⟨t,move,_,_,_⟩
  exact IRStep.terminal cut move

#print axioms push_outcome
#print axioms transfer
#print axioms loop_invariant
#print axioms at_push
#print axioms index_at
#print axioms reached_index
#print axioms terminal
end Vva.VectorPoint
