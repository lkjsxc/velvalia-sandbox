import AllocatorNativeSource
import AllocatorInputs

namespace AllocatorRefinement.Controls
open MovingVec
open AllocatorRefinement.Inputs

theorem decoded_good : decode baseline = some good := by decide
theorem decoded_p7 : decode p7Source = some p7 := by decide
theorem decoded_transpose : decode transposeSource = some transpose := by decide
theorem decoded_short : decode shortSource = some shortCopy := by decide
theorem decoded_missing : decode missingSource = some missingFree := by decide
theorem decoded_early : decode earlySource = some earlyHeader := by decide
theorem decoded_benign : decode benignSource = some good := by decide

def actualNative : NativeText := ⟨nativePushLines,nativeCleanupLines,nativeLayoutLines⟩
theorem decoded_native_text : nativeRecognized actualNative = true := by decide
example : nativeRecognized {actualNative with push := actualNative.push ++ ["unexpected instruction"]} = false := by decide
example : decode (baseline ++ ["unexpected statement"]) = none := by decide

theorem actual_source_refines : Universal baseline := decoded_universal decoded_good
theorem benign_source_refines : Universal benignSource := decoded_universal decoded_benign

def fixtureHeader (k : Nat) : Header := newHeader 4096 k
def fixtureBlock (k : Nat) (xs : List Elem) : Block := ⟨classCapacity k,xs⟩
def fixtureHeap (k : Nat) (xs : List Elem) : Heap :=
  ⟨⟨1,[(0,some (fixtureBlock k xs))]⟩,[(0,some (fixtureHeader k))]⟩
def ptr : Pointer := ⟨4112,0⟩

theorem fixture_header (k : Nat) (xs : List Elem) :
    (fixtureHeap k xs).header ptr.epoch = some (fixtureHeader k) := rfl

theorem fixture_payload (k : Nat) (xs : List Elem) :
    (fixtureHeap k xs).payload.get ptr.epoch = some (fixtureBlock k xs) := rfl

theorem fixture_wf (k : Nat) (xs : List Elem)
    (valid : (fixtureHeader k).valid (fixtureBlock k xs)) :
    WellFormed (fixtureHeap k xs) := by
  constructor
  · intro p hp
    have hn : p ≠ 0 := Nat.ne_of_gt hp
    simp [fixtureHeap,Mem.get,findBlock,hn]
  · intro p
    by_cases hp : p = 0 <;> simp [fixtureHeap,Heap.header,findHeader,Mem.get,findBlock,hp]
  · intro p a b ha hb
    by_cases hp : p = 0
    · subst p
      simp [fixtureHeap,Heap.header,findHeader] at ha
      simp [fixtureHeap,Mem.get,findBlock] at hb
      subst a; subst b
      exact valid
    · simp [fixtureHeap,Heap.header,findHeader,hp] at ha
  · intro p q a b c d hn ha _ hc _
    by_cases hp : p = 0
    · subst p
      have hq : q ≠ 0 := Ne.symm hn
      simp [fixtureHeap,Heap.header,findHeader,hq] at hc
    · simp [fixtureHeap,Heap.header,findHeader,hp] at ha

theorem fixture_place (k : Nat) (xs : List Elem) (base cap : Nat) (exclude : Bool)
    (positive : 0 < base) (align : base % 8 = 0)
    (bound : base + 16 + cap ≤ maxWord)
    (space : exclude = true ∨ base + 16 + cap ≤ 4096 ∨
      4096 + 16 + classCapacity k ≤ base) :
    Placement (fixtureHeap k xs) ptr.epoch base cap exclude := by
  refine ⟨positive,align,bound,?_⟩
  intro q a b ha hb hq
  by_cases hzero : q = 0
  · subst q
    simp [fixtureHeap,Heap.header,findHeader] at ha
    simp [fixtureHeap,Mem.get,findBlock] at hb
    subst a; subst b
    rcases space with he | hs
    · simp [ptr,he] at hq
    · exact hs
  · simp [fixtureHeap,Heap.header,findHeader,hzero] at ha

def fullCells : List Elem := [1,2,3,4]
def pairCells : List Elem := [20,22]
def pooledHeap := fixtureHeap 1 fullCells
def pairHeap := fixtureHeap 0 pairCells
def bigHeap := fixtureHeap 17 pairCells

theorem pooled_wf : WellFormed pooledHeap :=
  fixture_wf _ _ (by unfold Header.valid Block.sized; decide)
theorem pair_wf : WellFormed pairHeap :=
  fixture_wf _ _ (by unfold Header.valid Block.sized; decide)
theorem big_wf : WellFormed bigHeap :=
  fixture_wf _ _ (by unfold Header.valid Block.sized; decide)

theorem pooled_place :
    HostAddress pooledHeap ptr (fixtureHeader 1) (fixtureBlock 1 fullCells) 64 .move 8192 := by
  intro k hk _ _
  have hc : sourceClass 64 = some 2 := by decide
  rw [hc] at hk; cases hk
  have hded : ¬ dedicatedLimit < (fixtureBlock 1 fullCells).capacity := by decide
  simp only [hded, false_and, if_false, decide_false]
  exact ⟨fixture_place _ _ _ _ _ (by decide) (by decide) (by decide) (by decide),by decide⟩

theorem pair_place :
    HostAddress pairHeap ptr (fixtureHeader 0) (fixtureBlock 0 pairCells) 32 .move 8192 := by
  intro k hk _ _
  have hc : sourceClass 32 = some 1 := by decide
  rw [hc] at hk; cases hk
  have hded : ¬ dedicatedLimit < (fixtureBlock 0 pairCells).capacity := by decide
  simp only [hded, false_and, if_false, decide_false]
  exact ⟨fixture_place _ _ _ _ _ (by decide) (by decide) (by decide) (by decide),by decide⟩

theorem refused_place :
    HostAddress bigHeap ptr (fixtureHeader 17) (fixtureBlock 17 pairCells) 4194304 .refuse 0 := by
  intro _ _ _ h; contradiction

/-- Independent, decidable projections of the laws, with necessity proofs.
    In particular retirement and refusal are not reducible to the sequence
    oracle from slice 5. -/
def capacityCheck (bytes : Nat) : Result → Bool
  | .refused _ => true
  | .returned h p => (h.payload.get p.epoch).any (fun b => decide (bytes ≤ b.capacity))

def initializedCheck (xs : List Elem) : Result → Bool
  | .refused _ => true
  | .returned h p => (h.payload.get p.epoch).any (fun b => decide (xs.length = b.cells.length))

def orderedCheck (xs : List Elem) : Result → Bool
  | .refused _ => true
  | .returned h p => (h.payload.get p.epoch).any (fun b => decide (xs = b.cells))

def retirementCheck (p : Pointer) : Result → Bool
  | .refused _ => true
  | .returned h q => decide (p.epoch = q.epoch ∨
      (h.payload.get p.epoch = none ∧ h.header p.epoch = none))

def refusalCheck (h : Heap) : Result → Bool
  | .refused t => decide (t = h)
  | .returned _ _ => true

theorem capacity_necessary {h : Heap} {p : Pointer} {xs : List Elem} {bytes : Nat} {out : Result}
    (hc : Contract h.payload (some p.epoch) xs bytes out.project) :
    capacityCheck bytes out = true := by
  cases out with
  | refused _ => rfl
  | returned t q =>
    obtain ⟨⟨b,hb,hcap,_,_⟩,_⟩ := hc
    simp [capacityCheck,hb,hcap]

theorem initialized_necessary {h : Heap} {p : Pointer} {xs : List Elem} {bytes : Nat} {out : Result}
    (hc : Contract h.payload (some p.epoch) xs bytes out.project) :
    initializedCheck xs out = true := by
  cases out with
  | refused _ => rfl
  | returned t q =>
    obtain ⟨⟨b,hb,_,he,_⟩,_⟩ := hc
    simp [initializedCheck,hb,he]

theorem ordered_necessary {h : Heap} {p : Pointer} {xs : List Elem} {bytes : Nat} {out : Result}
    (hc : Contract h.payload (some p.epoch) xs bytes out.project) :
    orderedCheck xs out = true := by
  cases out with
  | refused _ => rfl
  | returned t q =>
    obtain ⟨⟨b,hb,_,he,_⟩,_⟩ := hc
    simp [orderedCheck,hb,he]

theorem retirement_necessary {h : Heap} {p : Pointer} {xs : List Elem} {bytes : Nat} {out : Result}
    (hc : Contract h.payload (some p.epoch) xs bytes out.project) (hp : PhysicalLaw h p out) :
    retirementCheck p out = true := by
  cases out with
  | refused _ => rfl
  | returned t q =>
    by_cases hn : p.epoch = q.epoch
    · simp [retirementCheck,hn]
    · have hr := hc.2.1 p.epoch rfl hn
      have hh := (hp.2.2.1 hn).1
      simp [retirementCheck,hn,hr,hh]

theorem refusal_necessary {h : Heap} {p : Pointer} {out : Result}
    (hp : PhysicalLaw h p out) : refusalCheck h out = true := by
  cases out with
  | refused t =>
    change t = h at hp
    simp [refusalCheck,hp]
  | returned _ _ => rfl

theorem reject_fixture {lines : List String} {k : Nat} {xs : List Elem} {bytes base : Nat}
    {choice : Choice} {out : Result}
    (wf : WellFormed (fixtureHeap k xs))
    (place : HostAddress (fixtureHeap k xs) ptr (fixtureHeader k) (fixtureBlock k xs)
      bytes choice base)
    (actual : sourceRun lines referenceHost (fixtureHeap k xs) ptr bytes choice base = some out)
    (violated : ¬ (Contract (fixtureHeap k xs).payload (some ptr.epoch) xs bytes out.project ∧
      PhysicalLaw (fixtureHeap k xs) ptr out)) : ¬ Universal lines := by
  intro all
  obtain ⟨r,hr,_,hc,hphys⟩ := all referenceHost referenceLaws _ ptr _ _
    wf (fixture_header k xs) rfl (fixture_payload k xs) bytes choice base place
  rw [actual] at hr
  cases hr
  exact violated ⟨hc,hphys⟩

def pooledRun (lines : List String) : Option Result :=
  sourceRun lines referenceHost pooledHeap ptr 64 .move 8192
def pairRun (lines : List String) : Option Result :=
  sourceRun lines referenceHost pairHeap ptr 32 .move 8192
def bigRefusal (lines : List String) : Option Result :=
  sourceRun lines referenceHost bigHeap ptr 4194304 .refuse 0

def p7Out : Result := (pooledRun p7Source).getD (.refused pooledHeap)
def transposeOut : Result := (pairRun transposeSource).getD (.refused pairHeap)
def shortOut : Result := (pooledRun shortSource).getD (.refused pooledHeap)
def missingOut : Result := (pooledRun missingSource).getD (.refused pooledHeap)
def earlyOut : Result := (bigRefusal earlySource).getD (.refused bigHeap)

theorem p7_capacity_fails : capacityCheck 64 p7Out = false := by decide
theorem transpose_order_fails : orderedCheck pairCells transposeOut = false := by decide
theorem short_initialized_fails : initializedCheck fullCells shortOut = false := by decide
theorem missing_retirement_fails : retirementCheck ptr missingOut = false := by decide
theorem early_refusal_fails : refusalCheck bigHeap earlyOut = false := by decide

theorem p7_rejected : ¬ Universal p7Source := by
  apply reject_fixture pooled_wf pooled_place (out := p7Out) (by decide)
  intro h
  have he := capacity_necessary h.1
  rw [p7_capacity_fails] at he
  contradiction

theorem transpose_rejected : ¬ Universal transposeSource := by
  apply reject_fixture pair_wf pair_place (out := transposeOut) (by decide)
  intro h
  have he := ordered_necessary h.1
  rw [transpose_order_fails] at he
  contradiction

theorem short_rejected : ¬ Universal shortSource := by
  apply reject_fixture pooled_wf pooled_place (out := shortOut) (by decide)
  intro h
  have he := initialized_necessary h.1
  rw [short_initialized_fails] at he
  contradiction

theorem missing_rejected : ¬ Universal missingSource := by
  apply reject_fixture pooled_wf pooled_place (out := missingOut) (by decide)
  intro h
  have he := retirement_necessary h.1 h.2
  rw [missing_retirement_fails] at he
  contradiction

theorem early_rejected : ¬ Universal earlySource := by
  apply reject_fixture big_wf refused_place (out := earlyOut) (by decide)
  intro h
  have he := refusal_necessary h.2
  change refusalCheck bigHeap earlyOut = true at he
  rw [early_refusal_fails] at he
  contradiction

-- Each negative is a positive proof of rejection of the actual source-derived
-- body. These additional controls distinguish capacity/length from order,
-- and payload-only refusal from the header-preservation law.
example : capacityCheck 32 transposeOut = true ∧ initializedCheck pairCells transposeOut = true := by decide
example : capacityCheck 64 shortOut = true ∧ retirementCheck ptr shortOut = true := by decide
example : orderedCheck fullCells missingOut = true := by decide
example : earlyOut.project = .refused bigHeap.payload := by decide
example : earlyOut = .refused (bigHeap.changeClass ptr.epoch 18) := by decide
example : (bigHeap.changeClass ptr.epoch 18).header ptr.epoch = some (fixtureHeader 18) := by decide

example : pooledRun baseline = some (.returned (pooledFinal pooledHeap 0 8192 2 fullCells) ⟨8208,1⟩) := by decide
example : bigRefusal baseline = some (.refused bigHeap) := by decide
example : sourceRun baseline referenceHost bigHeap ptr 4194304 .inPlace 0 =
  some (.returned (inPlaceFinal bigHeap 0 (fixtureHeader 17) 18 pairCells) ptr) := by decide
example : sourceRun baseline referenceHost bigHeap ptr 4194304 .move 16777216 =
  some (.returned (movingFinal bigHeap 0 (fixtureHeader 17) 16777216 18 pairCells) ⟨16777232,1⟩) := by decide

def reused := allocEffect (pooledHeap.retire 0) 4096 1
example : reused.resolve ptr = none ∧ reused.resolve ⟨4112,1⟩ = some (fixtureHeader 1) := by decide
example : reused.payload.get 0 = none ∧ reused.payload.get 1 = some ⟨32,[]⟩ := by decide

def d : Descriptor := ⟨ptr,4,4⟩
def pushed := boundNativePush baseline actualNative referenceHost referenceNative pooledHeap d 5 .move 8192
def afterPush := (pooledFinal pooledHeap 0 8192 2 fullCells).setPayload 1 ⟨64,[1,2,3,4,5]⟩
def afterDesc : Descriptor := ⟨⟨8208,1⟩,5,8⟩
example : boundNativePush p7Source actualNative referenceHost referenceNative pooledHeap d 5 .move 8192 = none := by decide
example : pushed = some (.pushed afterPush afterDesc) := by decide
example : boundNativePush baseline actualNative referenceHost referenceNative pooledHeap d 5 .refuse 0 =
  some (.trapped pooledHeap d) := by decide
example : boundNativeCleanup actualNative referenceHost referenceNative afterPush afterDesc =
  some (afterPush.retire 1,[1,2,3,4,5]) := by decide

#print axioms actual_source_refines
#print axioms benign_source_refines
#print axioms run_project
#print axioms word_header_shift
#print axioms live_address_unique
#print axioms bound_native_push
#print axioms bound_native_cleanup
#print axioms run_physical
#print axioms refinement
#print axioms native_full_push
#print axioms decoded_native_push
#print axioms native_cleanup_sound
#print axioms reused_address
#print axioms p7_rejected
#print axioms transpose_rejected
#print axioms short_rejected
#print axioms missing_rejected
#print axioms early_rejected

#eval (capacityCheck 64 p7Out, orderedCheck pairCells transposeOut,
  initializedCheck fullCells shortOut, retirementCheck ptr missingOut, refusalCheck bigHeap earlyOut)

end AllocatorRefinement.Controls
