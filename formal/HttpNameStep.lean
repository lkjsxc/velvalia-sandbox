import HttpRejection

namespace Vva.HttpRejection

inductive NameStep where
  | exhausted
  | reject400
  | advance (index : Nat)
  deriving DecidableEq

/-- The semantic operations of one guarded name iteration. The input name
    is a fixed byte view, so length and element use the same sequence. -/
def nameStep (name : Bytes) (index : Nat) : Option NameStep := do
  if index < name.length then
    let byte ← name[index]?
    return if token byte then .advance (index + 1) else .reject400
  else
    return .exhausted

theorem nameStep_reject (atByte : name[index]? = some byte) (invalid : token byte = false) :
    nameStep name index = some .reject400 := by
  have inside := (List.getElem?_eq_some_iff.mp atByte).1
  simp [nameStep, inside, atByte, invalid]

theorem nameStep_advance (atByte : name[index]? = some byte) (valid : token byte = true)
    (wordSize : name.length < 2 ^ 64) :
    nameStep name index = some (.advance (index + 1)) ∧
    (BitVec.ofNat 64 index + 1#64).toNat = index + 1 ∧
    name.length - (index + 1) < name.length - index := by
  have inside := (List.getElem?_eq_some_iff.mp atByte).1
  refine ⟨by simp [nameStep, inside, atByte, valid], ?_, by omega⟩
  change (BitVec.ofNat 64 index + BitVec.ofNat 64 1).toNat = _
  rw [BitVec.ofNat_add_ofNat, BitVec.toNat_ofNat, Nat.mod_eq_of_lt]
  omega

theorem nameStep_exhausted (covered : name.length ≤ index) :
    nameStep name index = some .exhausted := by
  simp [nameStep, Nat.not_lt_of_ge covered]

#print axioms nameStep_reject
#print axioms nameStep_advance
#print axioms nameStep_exhausted

end Vva.HttpRejection
