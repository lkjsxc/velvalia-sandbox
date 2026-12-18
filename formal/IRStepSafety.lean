import IRStepRefine

/-! Safety of every finite concrete execution prefix, not only those
selected by the abstract worklist. The predicates inspect concrete
descriptors, words, loan holders, stamps and backing elements. -/
namespace Vva.IRStepConcrete
open IRStep PointFacts

theorem get_inverse {mode cut s a v} (h : (erase mode cut s).get a = some v) :
    ∃ w, s.get a = some w ∧ eraseVal mode cut w = v := by
  cases hg : s.get a with
  | none => simp [hg] at h
  | some w => exact ⟨w,rfl,by simpa [hg] using h⟩

theorem vector_inverse {mode cut s base}
    (h : (erase mode cut s).get base = some .vector) :
    s.get base = some .vector := by
  obtain ⟨v,read,eq⟩ := get_inverse h
  cases v <;> simp_all [eraseVal]

theorem loan_inverse {mode cut s a base ex ix rev}
    (h : (erase mode cut s).get a = some (.loan base ex ix rev)) :
    s.get a = some (.loan base ex ix rev) := by
  obtain ⟨v,read,eq⟩ := get_inverse h
  cases v <;> simp_all [eraseVal]

theorem item_inverse {mode cut s a i}
    (h : (erase mode cut s).get a = some (.item i)) :
    ∃ w, s.get a = some (.item w) ∧ w.toNat = i := by
  obtain ⟨v,read,eq⟩ := get_inverse h
  cases v <;> simp [eraseVal] at eq
  case item w => exact ⟨w,read,eq⟩

theorem backing_inverse {mode cut s xs}
    (h : (erase mode cut s).contents = some xs) :
    ∃ b, s.backing = some b ∧ b.words.map BitVec.toNat = xs := by
  cases hb : s.backing with
  | none => simp [hb] at h
  | some b => exact ⟨b,rfl,by simpa [hb] using h⟩

theorem index_inverse {mode cut s ix i tag}
    (h : IRStep.exactIndex (erase mode cut s) ix = some (i,tag)) :
    ∃ ty w, s.get ix = some (.word ty w tag) ∧ w.toNat = i := by
  cases hi : s.get ix with
  | none => simp [IRStep.exactIndex,hi] at h
  | some v =>
    cases v <;> simp [IRStep.exactIndex,hi,eraseVal] at h
    case word ty w stamp =>
      cases mode with
      | point => by_cases ht : ty = .usize <;> simp [eraseNumber,ht] at h
      | vector =>
        simp [eraseNumber] at h
        exact ⟨ty,w,by simp [h.2],h.1⟩

/-- A concrete slice visit records both the actual descriptor and its
index. Equality is for the same address, permission, extent and backing
read, for every heap and observation time. -/
def SliceSafe (s : Concrete) (base ix : Nat) : Prop :=
  ∃ desc k, s.get base = some (.slice desc) ∧
    s.get ix = some (.word .usize k .plain) ∧ k.toNat < desc.extent.toNat ∧
    ∀ heap now, PointRead.checkedRead heap now desc.address desc.extent k =
      PointRead.backingRead heap now desc.address k

theorem slice_safe_reflect {mode cut s base ix}
    (h : IRStep.sliceIndex (erase mode cut s) base ix = true) :
    SliceSafe s base ix := by
  cases hb : s.get base with
  | none => simp [IRStep.sliceIndex,hb] at h
  | some v =>
    cases v <;> simp [IRStep.sliceIndex,hb,eraseVal] at h
    case slice desc =>
      cases hi : s.get ix with
      | none => simp [hi] at h
      | some v =>
        cases v <;> simp [hi,eraseVal] at h
        case word ty k tag =>
          cases mode with
          | vector => simp [eraseNumber] at h
          | point =>
            by_cases ht : ty = .usize
            · subst ty
              cases tag <;> simp [eraseNumber] at h
              have safe := rank_strict (rank_complete cut k.toNat)
                (rank_complete cut desc.extent.toNat) h
              exact ⟨desc,k,hb,hi,safe,fun _ _ => if_pos safe⟩
            · simp [eraseNumber,ht] at h

/-- Exact vector index and current stamp are checked even if the actual
numerical index would remain in range after a mutation. -/
def VectorIndexSafe (s : Concrete) (base ix : Nat) : Prop :=
  ∃ backing ty k tag, s.backing = some backing ∧
    s.get base = some .vector ∧ s.get ix = some (.word ty k tag) ∧
    k.toNat < backing.words.length ∧ stampCurrent tag base backing.words.length = true

theorem vector_index_reflect {mode cut s base ix}
    (h : IRStep.vectorIndex (erase mode cut s) base ix = true) :
    VectorIndexSafe s base ix := by
  obtain ⟨xs,i,tag,hxs,hi,owner,inside,stamp⟩ := IRStep.vector_index_sound h
  obtain ⟨backing,hb,rfl⟩ := backing_inverse hxs
  obtain ⟨ty,k,hk,rfl⟩ := index_inverse hi
  exact ⟨backing,ty,k,tag,hb,vector_inverse owner,hk,by simpa using inside,by simpa using stamp⟩

/-- The concrete receiver and item are live, the backing contains the
ordered prefix, and all other loans are absent. This is not assumed in
the concrete transition rules: verify derives the ordered prefix and
the length bound at every reached push. -/
def PushReady (s : Concrete) (base receiver item : Nat) : Prop :=
  ∃ backing w, s.backing = some backing ∧ s.get base = some .vector ∧
    s.get receiver = some (.loan base true none backing.words.length) ∧
    s.get item = some (.item w) ∧
    backing.words.map BitVec.toNat = List.range backing.words.length ∧
    w.toNat = backing.words.length ∧ backing.words.length < 6 ∧
    (s.slots.set receiver none).any (loanOf base false) = false

theorem push_ready_reflect {mode cut s base receiver item}
    (h : IRStep.PushReady (erase mode cut s) base receiver item) :
    PushReady s base receiver item := by
  obtain ⟨xs,hxs,owner,recv,arg,ordered,small,exclusive⟩ := h
  obtain ⟨backing,hb,rfl⟩ := backing_inverse hxs
  obtain ⟨w,hw,eq⟩ := item_inverse arg
  have loans : (eraseSlots mode cut (s.slots.set receiver none)).any
      (IRStep.loanOf base false) = false := by simpa only [eraseSlots_set,Option.map_none,erase_slots] using exclusive
  exact ⟨backing,w,hb,vector_inverse owner,
    loan_inverse (by simpa using recv),hw,by simpa using ordered,by simpa using eq,
    by simpa using small,by simpa only [erase_anyLoan] using loans⟩

def DeltaSafe (s : Concrete) : Delta → Prop
  | .append i | .failedPush i =>
    ∃ backing, s.backing = some backing ∧
      backing.words.map BitVec.toNat = List.range backing.words.length ∧
      i = backing.words.length ∧ backing.words.length < 6
  | .new => s.backing = none
  | _ => True

theorem delta_safe_reflect {mode cut s d}
    (h : IRStep.deltaSafe (erase mode cut s) d = true) :
    DeltaSafe s d := by
  cases d <;> try trivial
  case new => cases hb : s.backing <;> simp_all [IRStep.deltaSafe,DeltaSafe]
  case append i =>
    cases hb : s.backing with
    | none => simp [IRStep.deltaSafe,hb] at h
    | some b =>
      simp [IRStep.deltaSafe,hb] at h
      exact ⟨b,hb,h.1.1,h.1.2,h.2⟩
  case failedPush i =>
    cases hb : s.backing with
    | none => simp [IRStep.deltaSafe,hb] at h
    | some b =>
      simp [IRStep.deltaSafe,hb] at h
      exact ⟨b,hb,h.1.1,h.1.2,h.2⟩

theorem instr_defined {p cut pc s row}
    (ok : IRStep.verify p = true) (path : Reach (Start p cut) (Edge p) pc s)
    (code : p.code[pc]? = some row) :
    ∃ ts, IRStep.instrNext p pc (erase p.mode cut s) row = some ts := by
  obtain ⟨inside,_⟩ := List.getElem?_eq_some_iff.mp code
  obtain ⟨ts,h⟩ := IRStep.successors_reachable ok (reachable_refines path)
  exact ⟨ts,by simpa [IRStep.successors,Nat.not_le.mpr inside,code] using h⟩

theorem read_permission {p cut pc s d base ix}
    (defined : ∃ ts, IRStep.instrNext p pc (erase p.mode cut s)
      (.op (.readVec d base ix)) = some ts) :
    hasExclusive s base = false := by
  obtain ⟨ts,ran⟩ := defined
  cases h : hasExclusive s base
  · rfl
  · simp [IRStep.instrNext,IRStep.opNext,guard,h] at ran
    <;> (change none = some ts at ran; contradiction)

theorem borrow_permission {p cut pc s d base exclusive ix}
    (defined : ∃ ts, IRStep.instrNext p pc (erase p.mode cut s)
      (.op (.borrow d base exclusive ix)) = some ts) :
    (if exclusive then hasLoan s base else hasExclusive s base) = false := by
  obtain ⟨ts,ran⟩ := defined
  cases exclusive <;> simp at *
  · cases h : hasExclusive s base
    · rfl
    · simp [IRStep.instrNext,IRStep.opNext,guard,h] at ran
    <;> contradiction
  · cases h : hasLoan s base
    · rfl
    · simp [IRStep.instrNext,IRStep.opNext,guard,h] at ran
    <;> contradiction

theorem push_safe_reflect {mode cut s a b}
    (h : (match (erase mode cut s).get a with
      | some (.loan base true none _) => pushReady (erase mode cut s) base a b
      | _ => false) = true) :
    ∃ base, PushReady s base a b := by
  cases hget : (erase mode cut s).get a with
  | none => simp [hget] at h
  | some v =>
    cases v <;> simp [hget] at h
    case loan base exclusive index revision =>
      cases exclusive <;> cases index <;> simp at h
      exact ⟨base,push_ready_reflect (IRStep.push_ready h)⟩

def SafeAt (p : Program) (pc : Nat) (s : Concrete) : Prop :=
  match p.code[pc]? with
  | some (.op (.readSlice _ base ix)) => SliceSafe s base ix
  | some (.op (.readVec _ base ix)) => VectorIndexSafe s base ix ∧ hasExclusive s base = false
  | some (.op (.borrow _ base exclusive (some ix))) =>
    VectorIndexSafe s base ix ∧ (if exclusive then hasLoan s base else hasExclusive s base) = false
  | some (.op (.push _ recv item)) => ∃ base, PushReady s base recv item
  | _ => True

theorem slice_reachable {p cut pc s d base ix}
    (ok : IRStep.verify p = true) (path : Reach (Start p cut) (Edge p) pc s)
    (code : p.code[pc]? = some (.op (.readSlice d base ix))) :
    SliceSafe s base ix :=
  slice_safe_reflect (by simpa [IRStep.safe,code] using IRStep.safe_reachable ok (reachable_refines path))

theorem vector_read_reachable {p cut pc s d base ix}
    (ok : IRStep.verify p = true) (path : Reach (Start p cut) (Edge p) pc s)
    (code : p.code[pc]? = some (.op (.readVec d base ix))) :
    VectorIndexSafe s base ix ∧ hasExclusive s base = false :=
  ⟨vector_index_reflect (by simpa [IRStep.safe,code] using IRStep.safe_reachable ok (reachable_refines path)),
    read_permission (instr_defined ok path code)⟩

theorem borrow_index_reachable {p cut pc s d base exclusive ix}
    (ok : IRStep.verify p = true) (path : Reach (Start p cut) (Edge p) pc s)
    (code : p.code[pc]? = some (.op (.borrow d base exclusive (some ix)))) :
    VectorIndexSafe s base ix ∧
      (if exclusive then hasLoan s base else hasExclusive s base) = false :=
  ⟨vector_index_reflect (by simpa [IRStep.safe,code] using IRStep.safe_reachable ok (reachable_refines path)),
    borrow_permission (instr_defined ok path code)⟩

theorem push_reachable {p cut pc s d a b}
    (ok : IRStep.verify p = true) (path : Reach (Start p cut) (Edge p) pc s)
    (code : p.code[pc]? = some (.op (.push d a b))) :
    ∃ base, PushReady s base a b :=
  push_safe_reflect (by simpa [IRStep.safe,code] using IRStep.safe_reachable ok (reachable_refines path))

theorem safe_reachable {p cut pc s}
    (ok : IRStep.verify p = true) (path : Reach (Start p cut) (Edge p) pc s) :
    SafeAt p pc s := by
  unfold SafeAt
  split
  · exact slice_reachable ok path (by assumption)
  · exact vector_read_reachable ok path (by assumption)
  · exact borrow_index_reachable ok path (by assumption)
  · exact push_reachable ok path (by assumption)
  · trivial

theorem delta_reachable {p cut pc s c}
    (ok : IRStep.verify p = true) (path : Reach (Start p cut) (Edge p) pc s)
    (step : Step p pc s c) : DeltaSafe s c.delta := by
  obtain ⟨t,ran,_,_,delta,_⟩ := step_refines (cut:=cut) rfl step
  rw [← delta]
  exact delta_safe_reflect (IRStep.delta_reachable ok (reachable_refines path) ran)

theorem vector_index_word {s base ix backing k tag}
    (h : VectorIndexSafe s base ix)
    (back : s.backing = some backing) (index : s.get ix = some (.word .usize k tag)) :
    k.toNat < backing.words.length ∧ stampCurrent tag base backing.words.length = true := by
  obtain ⟨b,ty,w,stamp,hb,_,hi,inside,current⟩ := h
  have eb : b = backing := Option.some.inj (hb.symm.trans back)
  have ei := Option.some.inj (hi.symm.trans index)
  cases ei
  subst b
  exact ⟨inside,current⟩

theorem slice_index_word {s base ix desc k}
    (h : SliceSafe s base ix)
    (read : s.get base = some (.slice desc)) (index : s.get ix = some (.word .usize k .plain)) :
    k.toNat < desc.extent.toNat := by
  obtain ⟨d,w,hd,hi,inside,_⟩ := h
  have ed := Option.some.inj (hd.symm.trans read)
  have ei := Option.some.inj (hi.symm.trans index)
  cases ed
  cases ei
  exact inside

/-- Unlike a statement conditioned on successful reads, this also excludes
    the concrete bounds-fault alternatives from every verified execution. -/
theorem no_bounds_fault {p cut pc s c}
    (ok : IRStep.verify p = true) (path : Reach (Start p cut) (Edge p) pc s)
    (step : Step p pc s c) : c.post.outcome ≠ .trapped .bounds := by
  obtain ⟨running,row,code,ran⟩ := step
  cases ran <;> simp [normal,trapped,discard,running]
  case sliceTrap d base ix desc k mode read index outside empty =>
    exact Nat.not_lt_of_ge outside (slice_index_word (slice_reachable ok path code) read index)
  case borrowTrap d base ix backing k tag mode read perm back index outside =>
    exact Nat.not_lt_of_ge outside (vector_index_word (borrow_index_reachable ok path code).1 back index).1
  case vecTrap d base ix backing k tag mode read perm back index outside =>
    have inside := (vector_index_word (vector_read_reachable ok path code).1 back index).1
    simp [List.getElem?_eq_getElem inside] at outside

def ExecutionSafe (p : Program) : Prop :=
  ∀ cut pc s, Reach (Start p cut) (Edge p) pc s →
    SafeAt p pc s ∧ ∀ c, Step p pc s c →
      DeltaSafe s c.delta ∧ c.post.outcome ≠ .trapped .bounds

theorem verified_concrete_safety {p : Program} (ok : IRStep.verify p = true) :
    ExecutionSafe p :=
  fun _ _ _ path => ⟨safe_reachable ok path,fun _ step =>
    ⟨delta_reachable ok path step,no_bounds_fault ok path step⟩⟩

theorem terminal_outcome {p pc s c} (finished : s.outcome ≠ .running) :
    ¬ Step p pc s c := fun h => finished h.1

#print axioms slice_safe_reflect
#print axioms vector_index_reflect
#print axioms push_ready_reflect
#print axioms delta_safe_reflect
#print axioms slice_reachable
#print axioms vector_read_reachable
#print axioms borrow_index_reachable
#print axioms push_reachable
#print axioms verified_concrete_safety
#print axioms no_bounds_fault
#print axioms vector_index_word
#print axioms slice_index_word
#print axioms terminal_outcome
end Vva.IRStepConcrete
