import IRStepTrace

/-! Common witness tests, deliberately independent of the source shape.
    The replay driver supplies exact quoted rows and numeric sites. -/
namespace Vva.VectorBinding.Controls
open PointFacts VectorPoint MovingVec AllocatorRefinement IRStepTrace

def model (rows : List String) (fn : Nat) : IRStep.Program :=
  (IRStep.decodeProgram rows fn).getD ⟨.vector,[],[]⟩

def atLength (pc n : Nat) (v : Visit) : Bool :=
  v.1 == pc && v.2.backing.any (fun fr => fr.counter == n && fr.desc.length == n)

theorem length_witness {p runtime text pc n selectTrap}
    (found : (witness p runtime text (atLength pc n) selectTrap).isSome = true) :
    ∃ s fr, Reach (VectorPoint.Start p) (VectorPoint.Edge p runtime text referenceHost referenceNative) pc s ∧
      s.backing = some fr ∧ fr.counter = n ∧ fr.desc.length = n := by
  obtain ⟨v,path,check⟩ := witness_exists found
  have eq : v.1 = pc := of_decide_eq_true (Bool.and_eq_true_iff.mp check).1
  rw [eq] at path
  cases back : v.2.backing with
  | none => simp [atLength,back] at check
  | some fr =>
    have sizes := (Bool.and_eq_true_iff.mp check).2
    simp [back,beq_iff_eq] at sizes
    exact ⟨v.2,fr,path,back,sizes.1,sizes.2⟩

def badAt (p : IRStep.Program) (pc : Nat) (v : Visit) : Bool :=
  v.1 == pc && !IRStep.safe p pc v.2.logical

def stuckAt (p : IRStep.Program) (pc : Nat) (v : Visit) : Bool :=
  v.1 == pc && (IRStep.successors p pc v.2.logical).isNone

theorem bad_witness {p runtime text pc selectTrap}
    (found : (witness p runtime text (badAt p pc) selectTrap).isSome = true) :
    ∃ s, Reach (IRStep.Start p) (IRStep.Edge p) pc s ∧ IRStep.safe p pc s = false := by
  obtain ⟨v,path,check⟩ := witness_exists found
  have eq : v.1 = pc := of_decide_eq_true (Bool.and_eq_true_iff.mp check).1
  rw [eq] at path
  exact ⟨v.2.logical,project_reach path,by simpa using (Bool.and_eq_true_iff.mp check).2⟩

theorem stuck_witness {p runtime text pc selectTrap}
    (found : (witness p runtime text (stuckAt p pc) selectTrap).isSome = true) :
    ∃ s, Reach (IRStep.Start p) (IRStep.Edge p) pc s ∧ IRStep.successors p pc s = none := by
  obtain ⟨v,path,check⟩ := witness_exists found
  have eq : v.1 = pc := of_decide_eq_true (Bool.and_eq_true_iff.mp check).1
  rw [eq] at path
  have no := (Bool.and_eq_true_iff.mp check).2
  cases hs : IRStep.successors p pc v.2.logical with
  | none => exact ⟨v.2.logical,project_reach path,hs⟩
  | some ts => simp [hs] at no

def p7At (runtime : List String) (text : NativeText)
    (pc : Nat) (v : Visit) : Bool :=
  atLength pc 4 v && v.2.backing.any (fun fr =>
    (boundNativePush runtime text referenceHost referenceNative fr.heap fr.desc fr.counter .move 8192).isNone)

/-- Reach the actual full visit under P7, then evaluate the real guarded
    allocator/native composition. No result equality licenses this append. -/
theorem p7_witness {p runtime text pc selectTrap}
    (found : (witness p runtime text (p7At runtime text pc) selectTrap).isSome = true) :
    ∃ s fr, Reach (VectorPoint.Start p) (VectorPoint.Edge p runtime text referenceHost referenceNative) pc s ∧
      s.backing = some fr ∧ fr.counter = 4 ∧
      boundNativePush runtime text referenceHost referenceNative fr.heap fr.desc fr.counter .move 8192 = none := by
  obtain ⟨v,path,check⟩ := witness_exists found
  obtain ⟨there,failed⟩ := Bool.and_eq_true_iff.mp check
  have eq : v.1 = pc := of_decide_eq_true (Bool.and_eq_true_iff.mp there).1
  rw [eq] at path
  cases back : v.2.backing with
  | none => simp [back] at failed
  | some fr =>
    have sz := (Bool.and_eq_true_iff.mp there).2
    simp [back,beq_iff_eq] at sz
    simp [back] at failed
    cases run : boundNativePush runtime text referenceHost referenceNative fr.heap fr.desc fr.counter .move 8192 with
    | none => exact ⟨v.2,fr,path,back,sz.1,run⟩
    | some out => simp [run] at failed

theorem failure_witness {p runtime text pc selectTrap}
    (found : (witness p runtime text (atLength (IRStep.trapPC p pc) 4) selectTrap).isSome = true) :
    ∃ s fr, Reach (VectorPoint.Start p) (VectorPoint.Edge p runtime text referenceHost referenceNative)
      (IRStep.trapPC p pc) s ∧ s.backing = some fr ∧ fr.desc.length = 4 ∧
      ¬ Live fr 5 ∧ ∀ q u, ¬ VectorPoint.Edge p runtime text referenceHost referenceNative (IRStep.trapPC p pc) s q u := by
  obtain ⟨s,fr,path,back,_,len⟩ := length_witness found
  refine ⟨s,fr,path,back,len,?_,?_⟩
  · intro h
    have eq := h.length
    omega
  · intro q u
    apply VectorPoint.terminal
    unfold IRStep.trapPC
    omega

theorem certified_visit {cert rows site runtime text p n selectTrap}
    (ok : bind cert rows site runtime text = true)
    (decoded : IRStep.decodeProgram rows site.function = some p)
    (found : (witness p runtime text (atLength site.pc n) selectTrap).isSome = true) :
    ∃ s fr, Reach (VectorPoint.Start p) (VectorPoint.Edge p runtime text referenceHost referenceNative) site.pc s ∧
      s.backing = some fr ∧ fr.counter = n ∧ fr.desc.length = n ∧
      Live (arm fr site.descriptor site.receiver) fr.counter ∧
      Armed (arm fr site.descriptor site.receiver) ∧ fr.counter < 6 := by
  obtain ⟨s,fr,path,back,count,len⟩ := length_witness found
  obtain ⟨q,hq,law⟩ := bound_point cert rows site runtime text ok referenceLaws referenceNativeLaws
  have eq : q = p := Option.some.inj (hq.symm.trans decoded)
  subst q
  exact ⟨s,fr,path,back,count,len,(law s path).2.2 fr back⟩

/-- The trace can name a current stamped index, without supplying any
    intermediate transfer. The witness must obtain it from decoded rows. -/
def atIndex (pc len slot index : Nat) (tag : IRStep.Stamp) (v : Visit) : Bool :=
  atLength pc len v && IRStep.exactIndex v.2.logical slot == some (index,tag)

theorem indexed_witness {p runtime text pc len slot index tag selectTrap}
    (found : (witness p runtime text (atIndex pc len slot index tag) selectTrap).isSome = true) :
    ∃ s fr, Reach (VectorPoint.Start p) (VectorPoint.Edge p runtime text referenceHost referenceNative) pc s ∧
      s.backing = some fr ∧ fr.counter = len ∧ fr.desc.length = len ∧
      IRStep.exactIndex s.logical slot = some (index,tag) := by
  obtain ⟨v,path,h⟩ := witness_exists found
  have parts := Bool.and_eq_true_iff.mp h
  have lenParts := Bool.and_eq_true_iff.mp parts.1
  have eq : v.1 = pc := of_decide_eq_true lenParts.1
  rw [eq] at path
  cases back : v.2.backing with
  | none => simp [back] at lenParts
  | some fr =>
    have sizes := lenParts.2
    simp [back,beq_iff_eq] at sizes
    exact ⟨v.2,fr,path,back,sizes.1,sizes.2,by simpa [beq_iff_eq] using parts.2⟩

#print axioms indexed_witness
#print axioms certified_visit

#print axioms length_witness
#print axioms bad_witness
#print axioms stuck_witness
#print axioms p7_witness
#print axioms failure_witness
end Vva.VectorBinding.Controls
