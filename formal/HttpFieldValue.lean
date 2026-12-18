import HttpMethodCompare

namespace Vva.HttpRejection.Framing

def fieldValueByte (b : UInt8) : Bool :=
  (b.toNat == 9 || decide (32 ≤ b.toNat)) && b.toNat != 127

def fieldValuePath : Path :=
  let no := Path.returned (.lit 0)
  let step := Path.requireValue (succ .index) (.again (succ .index))
  let high := Path.test (.binary "\"==\"" here (.lit 127)) no step
  .test exhausted (.returned (.lit 1)) (.requireValue here
    (.test (.binary "\"<\"" here (.lit 32))
      (.test (.binary "\"!=\"" here (.lit 9)) no high) high))

/-- Starting at any in-bounds cursor, the checked increment advances one byte.
    The helper returns true exactly when every remaining byte is a field value byte. -/
theorem fieldValue_total (view : Bytes) (width : view.length < 2^64) :
    Returns fieldValuePath view 0 (.word (if view.all fieldValueByte then 1 else 0)) 0 := by
  let rec scan (i : Nat) (bound : i ≤ view.length) :
      Returns fieldValuePath view 0 (.word (if (view.drop i).all fieldValueByte then 1 else 0)) i := by
    by_cases inside : i < view.length
    · rw [List.drop_eq_getElem_cons inside, List.all_cons]
      have hit := List.getElem?_eq_getElem inside
      have fits : i + 1 < 2^64 := by omega
      by_cases low : view[i].toNat < 32
      · have small : ¬32 ≤ view[i].toNat := by omega
        have notDel : view[i].toNat ≠ 127 := by omega
        by_cases tab : view[i].toNat = 9
        · have ok : fieldValueByte view[i] = true := by simp [fieldValueByte, tab]
          rw [ok, Bool.true_and]
          apply Runs.next (j := i+1) _ (scan (i+1) inside)
          simp [fieldValuePath, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, here,
            succ, inside, hit, fits, tab, guard]
        · have bad : fieldValueByte view[i] = false := by simp [fieldValueByte, tab, small]
          rw [bad]
          apply Runs.done
          simp [fieldValuePath, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, here,
            inside, hit, low, tab, guard]
      · have large : 32 ≤ view[i].toNat := by omega
        by_cases del : view[i].toNat = 127
        · have bad : fieldValueByte view[i] = false := by simp [fieldValueByte, del]
          rw [bad]
          apply Runs.done
          simp [fieldValuePath, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, here,
            inside, hit, low, del, guard]
        · have ok : fieldValueByte view[i] = true := by simp [fieldValueByte, large, del]
          rw [ok, Bool.true_and]
          apply Runs.next (j := i+1) _ (scan (i+1) inside)
          simp [fieldValuePath, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, here,
            succ, inside, hit, low, del, fits, guard]
    · have endOfView : view.length ≤ i := by omega
      rw [List.drop_eq_nil_of_le endOfView]
      apply Runs.done
      simp [fieldValuePath, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, inside]
  termination_by view.length - i
  simpa using scan 0 (Nat.zero_le _)

/-- The validator consumes the exact slice returned by the two trim loops. -/
theorem trimmedFieldValue_total (raw : Bytes) (width : raw.length < 2^64) :
    ∃ lo hi, TrimRun raw lo hi ∧
      let field := (raw.drop lo).take (hi - lo)
      Returns fieldValuePath field 0 (.word (if field.all fieldValueByte then 1 else 0)) 0 := by
  obtain ⟨lo, hi, trim⟩ := trim_total raw width
  refine ⟨lo, hi, trim, fieldValue_total _ ?_⟩
  simp only [List.length_take, List.length_drop]
  exact Nat.lt_of_le_of_lt (Nat.le_trans (Nat.min_le_right _ _) (Nat.sub_le ..)) width

#print axioms fieldValue_total
#print axioms trimmedFieldValue_total

end Vva.HttpRejection.Framing
