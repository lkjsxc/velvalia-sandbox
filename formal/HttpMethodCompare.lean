import HttpFramingRun

namespace Vva.HttpRejection.Framing

/-- Integer literals in bool locals use 0 and 1. Scalar comparisons
    return a flag directly. Both denote the same checked bool type. -/
private def returnedBool : Exit → Option Bool
  | .returned (.flag bit) => some bit
  | .returned (.word 0) => some false
  | .returned (.word 1) => some true
  | _ => none

theorem whitespace_byte (byte : UInt8) :
    (wsPath.eval [] byte.toNat 0).bind returnedBool = some (isWhitespace byte.toNat) := by
  by_cases eq : byte.toNat = 32 <;>
    simp [isWhitespace, wsPath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, returnedBool, eq]

structure TrimRun (field : Bytes) (first last : Nat) : Prop where
  leading : Returns trimLeftPath field 0 (.pair (.word first) (.word field.length)) 0
  trailing : Returns trimRightPath field first (.view first last) field.length
  ordered : first ≤ last
  bound : last ≤ field.length

theorem trim_total (field : Bytes) (width : field.length < 2^64) :
    ∃ first last, TrimRun field first last := by
  let rec left (i : Nat) (bound : i ≤ field.length) :
      ∃ first ≤ field.length, Returns trimLeftPath field 0 (.pair (.word first) (.word field.length)) i := by
    by_cases inside : i < field.length
    · have hit := List.getElem?_eq_getElem inside
      have fits : i + 1 < 2^64 := by omega
      cases h : isWhitespace field[i].toNat with
      | true =>
        obtain ⟨first, upper, tail⟩ := left (i + 1) inside
        refine ⟨first, upper, .next ?_ tail⟩
        simp [trimLeftPath, Path.evalOn, Value.evalOn, arithmetic, exhausted, here, succ, size,
          inside, fits, hit, h, guard]
      | false =>
        refine ⟨i, bound, .done ?_⟩
        simp [trimLeftPath, Path.evalOn, Value.evalOn, arithmetic, exhausted, here, size,
          inside, hit, h, guard]
    · refine ⟨i, bound, .done ?_⟩
      simp [trimLeftPath, Path.evalOn, Value.evalOn, arithmetic, exhausted, size, inside]
  termination_by field.length - i
  obtain ⟨first, upper, leading⟩ := left 0 (Nat.zero_le _)
  let rec right (last : Nat) (lo : first ≤ last) (hi : last ≤ field.length) :
      ∃ stop, first ≤ stop ∧ stop ≤ field.length ∧ Returns trimRightPath field first (.view first stop) last := by
    have ordered : ¬first > last := Nat.not_lt_of_ge lo
    have bounded : ¬last > field.length := Nat.not_lt_of_ge hi
    cases last with
    | zero =>
      have z : first = 0 := by omega
      refine ⟨0, lo, hi, .done ?_⟩
      simp [trimRightPath, Path.evalOn, Value.evalOn, arithmetic, size, z, guard]
    | succ n =>
      have pos : n + 1 > 0 := by omega
      have step : 1 ≤ n + 1 := by omega
      have inside : n < field.length := hi
      have hit := List.getElem?_eq_getElem inside
      by_cases before : n < first
      · refine ⟨n+1, lo, hi, .done ?_⟩
        simp [trimRightPath, Path.evalOn, Value.evalOn, arithmetic, size, pos, step, before,
          ordered, bounded, lo, hi, guard]
      · have notPast : ¬n ≥ field.length := Nat.not_le_of_lt inside
        cases h : isWhitespace field[n].toNat with
        | true =>
          obtain ⟨stop, lows, highs, tail⟩ := right n (by omega) (by omega)
          refine ⟨stop, lows, highs, .next ?_ tail⟩
          simp [trimRightPath, Path.evalOn, Value.evalOn, arithmetic, size, pos, step, before,
            notPast, hit, inside, h, guard]
        | false =>
          refine ⟨n+1, lo, hi, .done ?_⟩
          simp [trimRightPath, Path.evalOn, Value.evalOn, arithmetic, size, pos, step, before,
            notPast, hit, inside, h, ordered, bounded, lo, hi, guard]
  termination_by last
  obtain ⟨last, lo, hi, trailing⟩ := right field.length upper (Nat.le_refl _)
  exact ⟨first, last, ⟨leading, trailing, lo, hi⟩⟩

inductive EqualRun (left right : Bytes) : Bool → Prop
  | lengthMiss (entry : equalityEntryPath.evalOn left right 0 0 = some (.returned (.word 0))) :
      EqualRun left right false
  | scan {ok : Bool} (entry : equalityEntryPath.evalOn left right 0 0 = some (.again 0))
      (loop : Runs equalityLoopPath left right 0 (.word (if ok then 1 else 0)) 0) :
      EqualRun left right ok

theorem equality_total (left right : Bytes) (width : left.length < 2^64) :
    EqualRun left right (decide (left = right)) := by
  by_cases lengths : left.length = right.length
  · have entry : equalityEntryPath.evalOn left right 0 0 = some (.again 0) := by
      simp [equalityEntryPath, Path.evalOn, Value.evalOn, arithmetic, size, lengths]
    apply EqualRun.scan entry
    let rec scan (i : Nat) (upto : ∀ j < i, left[j]? = right[j]?) (bound : i ≤ left.length) :
        Runs equalityLoopPath left right 0 (.word (if decide (left = right) then 1 else 0)) i := by
      by_cases inside : i < left.length
      · have other : i < right.length := lengths ▸ inside
        have hit := List.getElem?_eq_getElem inside
        have hit' := List.getElem?_eq_getElem other
        have fits : i + 1 < 2^64 := by omega
        by_cases same : left[i] = right[i]
        · have hn : left[i].toNat = right[i].toNat := congrArg UInt8.toNat same
          apply Runs.next (j := i + 1)
          · simp [equalityLoopPath, exhausted, here, succ, size, Path.evalOn, Value.evalOn,
              arithmetic, inside, other, hit, hit', hn, fits, guard]
          · apply scan (i + 1) _ inside
            intro j hj
            by_cases earlier : j < i
            · exact upto j earlier
            · have : j = i := by omega
              subst j
              simp [hit, hit', same]
        · have diff : left[i].toNat ≠ right[i].toNat := fun h => same (UInt8.toNat_inj.mp h)
          have mismatch : left ≠ right := by
            intro eq
            subst right
            exact same rfl
          apply Runs.done
          simp [equalityLoopPath, exhausted, here, size, Path.evalOn, Value.evalOn,
            arithmetic, inside, other, hit, hit', diff, mismatch, guard]
      · have eq : left = right := by
          apply List.ext_getElem?
          intro j
          by_cases inRange : j < i
          · exact upto j inRange
          · have past : left.length ≤ j := by omega
            have past' : right.length ≤ j := by omega
            simp [List.getElem?_eq_none past, List.getElem?_eq_none past']
        subst right
        apply Runs.done
        simp [equalityLoopPath, exhausted, size, Path.evalOn, Value.evalOn, arithmetic, inside]
    termination_by left.length - i
    exact scan 0 (by intro j hj; omega) (Nat.zero_le _)
  · have different : left ≠ right := fun eq => lengths (congrArg List.length eq)
    simp only [different, decide_false]
    apply EqualRun.lengthMiss
    simp [equalityEntryPath, Path.evalOn, Value.evalOn, arithmetic, size, lengths]

#print axioms whitespace_byte
#print axioms trim_total
#print axioms equality_total

end Vva.HttpRejection.Framing
