import HttpConnectionRun
import HttpFieldCallees

namespace Vva.HttpRejection.FieldCompare
open Framing FieldCallees

private def probe (lower : UInt8 → UInt8) (name literal : Bytes) (i : Nat) : Option Bool := do
  let a ← name[i]?
  let b ← literal[i]?
  return lower a == b

private theorem scan (lower : UInt8 → UInt8) (name literal : Bytes)
    (sameLength : name.length = literal.length) (width : name.length < 2^64) (i : Nat) :
    CheckedScan name.length (probe lower name literal) i ((name.drop i).map lower == literal.drop i) := by
  by_cases inside : i < name.length
  · have peer : i < literal.length := sameLength ▸ inside
    rw [List.drop_eq_getElem_cons inside, List.drop_eq_getElem_cons peer, List.map_cons]
    by_cases equal : lower name[i] = literal[i]
    · have tail := scan lower name literal sameLength width (i+1)
      have test : probe lower name literal i = some true := by
        simp [probe,List.getElem?_eq_getElem inside,List.getElem?_eq_getElem peer,equal]
      have fit : (BitVec.ofNat 64 i + 1#64).toNat = i+1 := by
        change (BitVec.ofNat 64 i + BitVec.ofNat 64 1).toNat = _
        rw [BitVec.ofNat_add_ofNat, BitVec.toNat_ofNat, Nat.mod_eq_of_lt]
        omega
      simpa only [List.cons_beq_cons, equal, beq_self_eq_true, Bool.true_and] using (CheckedScan.next inside test fit tail)
    · have test : probe lower name literal i = some false := by
        simp [probe,List.getElem?_eq_getElem inside,List.getElem?_eq_getElem peer,equal]
      have ne : (lower name[i] == literal[i]) = false := beq_eq_false_iff_ne.mpr equal
      simpa only [List.cons_beq_cons, ne, Bool.false_and] using (CheckedScan.failed inside test)
  · have left := Nat.le_of_not_lt inside
    have right : literal.length ≤ i := sameLength ▸ left
    simpa [List.drop_eq_nil_of_le left,List.drop_eq_nil_of_le right] using
      (CheckedScan.done (probe := probe lower name literal) left)
termination_by name.length-i

/-- The actual comparator tests lengths first. Equal lengths give in-bounds
    loads in both views, then only the name byte is lowered. -/
theorem field_compare (name literal : Bytes) (width : name.length < 2^64) :
    OptionFlag asciiLower name literal false (name.map asciiLower == literal) := by
  by_cases size : name.length = literal.length
  · apply OptionFlag.scanned size
    simpa using scan asciiLower name literal size width 0
  · have diff : name.map asciiLower ≠ literal := by
      intro eq
      exact size (by simpa using congrArg List.length eq)
    rw [beq_eq_false_iff_ne.mpr diff]
    exact (OptionFlag.unequal (lower := asciiLower) size)

#print axioms field_compare
end Vva.HttpRejection.FieldCompare
