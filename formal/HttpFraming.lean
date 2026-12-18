import HttpRejection

namespace Vva.HttpRejection

/-- First CRLF split, expressed over the original wire order. -/
def splitCrlf : Bytes → Option (Bytes × Bytes)
  | [] => none
  | first :: rest =>
    if first = 13 ∧ rest.head? = some 10 then some ([], rest.drop 1)
    else (splitCrlf rest).map fun (pre, suffix) => (first :: pre, suffix)

theorem splitCrlf_first (line rest : Bytes) (undelimited : NoCrlf line) :
    splitCrlf (line ++ crlf ++ rest) = some (line, rest) := by
  induction line with
  | nil => simp [crlf, splitCrlf]
  | cons first line ih =>
    have inner : NoCrlf line := by
      intro pre post found
      apply undelimited (first :: pre) post
      simp [found]
    have skip : ¬ (first = 13 ∧ (line ++ crlf ++ rest).head? = some 10) := by
      intro ⟨firstIsCr, atLf⟩
      subst first
      cases line with
      | nil => simp [crlf] at atLf
      | cons next more =>
        have : next = 10 := by simpa using atLf
        subst next
        exact undelimited [] more rfl
    rw [List.cons_append, List.cons_append, splitCrlf, if_neg skip, ih inner]
    rfl

/-- The checked parser tests a lone LF before testing CR and its successor.
    A missing delimiter or a bare line break takes the status-400 exit. -/
def checkedLine : Bytes → Option (Bytes × Bytes)
  | [] => none
  | b :: tail =>
    if b = 10 then none
    else if b = 13 then
      if tail.head? = some 10 then some ([], tail.drop 1) else none
    else (checkedLine tail).map fun (line, suffix) => (b :: line, suffix)

/-- A framed line may contain a bare CR or LF, since the wire premise only
    singles out complete CRLF pairs. It must take the early-error branch in
    that case. Otherwise both returned ranges are exactly the original cut. -/
theorem checkedLine_first (line rest : Bytes) (undelimited : NoCrlf line) :
    checkedLine (line ++ crlf ++ rest) =
      if 13 ∈ line ∨ 10 ∈ line then none else some (line, rest) := by
  induction line with
  | nil => rfl
  | cons b line ih =>
    have inner : NoCrlf line := by
      intro pre post found
      exact undelimited (b :: pre) post (by simp [found])
    have next (hc : b = 13) : (line ++ crlf ++ rest).head? ≠ some 10 := by
      intro hl
      have first := splitCrlf_first (b :: line) rest undelimited
      rw [List.cons_append, List.cons_append, splitCrlf, if_pos ⟨hc, hl⟩] at first
      simp at first
    by_cases lf : b = 10
    · subst b
      simp [List.cons_append, checkedLine]
    by_cases cr : b = 13
    · have skip := next cr
      subst b
      rw [List.cons_append, List.cons_append, checkedLine, if_neg lf, if_pos rfl, if_neg skip]
      simp
    · rw [List.cons_append, List.cons_append, checkedLine, if_neg lf, if_neg cr, ih inner]
      by_cases invalid : 13 ∈ line ∨ 10 ∈ line <;>
        simp_all [List.mem_cons, eq_comm (a := (13 : UInt8)) (b := b),
          eq_comm (a := (10 : UInt8)) (b := b)]

def splitByte (delimiter : UInt8) : Bytes → Option (Bytes × Bytes)
  | [] => none
  | first :: rest =>
    if first = delimiter then some ([], rest)
    else (splitByte delimiter rest).map fun (pre, suffix) => (first :: pre, suffix)

theorem splitByte_first (delimiter : UInt8) (before after : Bytes) (absent : delimiter ∉ before) :
    splitByte delimiter (before ++ [delimiter] ++ after) = some (before, after) := by
  induction before with
  | nil => simp [splitByte]
  | cons byte before ih =>
    have distinct : byte ≠ delimiter := fun h => absent (List.mem_cons.mpr (.inl h.symm))
    have inner : delimiter ∉ before := fun h => absent (List.mem_cons.mpr (.inr h))
    rw [List.cons_append, List.cons_append, splitByte, if_neg distinct, ih inner]
    rfl

theorem shorterCrlfSuffix (line rest : Bytes) : rest.length < (line ++ crlf ++ rest).length := by
  simp [crlf]
  omega

/-- Replay the CRLF splits through the first empty line and return the body
    suffix. The equality check also rejects an unexpected empty field. -/
def splitHeaders (wire : Bytes) : List Bytes → Option Bytes
  | [] => do
    let (line, rest) ← splitCrlf wire
    guard line.isEmpty
    return rest
  | field :: fields => do
    let (line, rest) ← splitCrlf wire
    guard (!line.isEmpty && line == field)
    splitHeaders rest fields

theorem splitHeaders_throughEmpty (framing : HeaderBytes wire fields) :
    ∃ body, splitHeaders wire fields = some body := by
  induction framing with
  | last body => exact ⟨body, rfl⟩
  | @field line rest fields nonempty undelimited tail ih =>
    obtain ⟨body, final⟩ := ih
    refine ⟨body, ?_⟩
    rw [splitHeaders, splitCrlf_first line rest undelimited]
    simp [guard, nonempty, final]

#print axioms splitCrlf_first
#print axioms checkedLine_first
#print axioms splitByte_first
#print axioms shorterCrlfSuffix
#print axioms splitHeaders_throughEmpty

end Vva.HttpRejection
