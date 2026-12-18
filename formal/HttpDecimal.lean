import HttpFramingRun

namespace Vva.HttpRejection.Decimal
open Framing

def limit : Nat := 1844674407370955161

def errorResult : Data := .variant 1 (.word 400)
def errorPath : Path := .returned (.variant 1 (.lit 400))

/-- At a loop boundary the pair carries the next cursor and accumulator. -/
def entryPath : Path :=
  .test (.binary "\"==\"" size (.lit 0)) errorPath (.returned (.pair (.lit 0) (.lit 0)))

def digit : Value := .binary "\"-\"" here (.lit 48)

def update (base : Value) : Path :=
  let product := Value.binary "\"*\"" base (.lit 10)
  let sum := Value.binary "\"+\"" product digit
  let next := succ .index
  .requireValue product (.requireValue sum (.requireValue next (.returned (.pair next sum))))

def visitPath : Path :=
  let atLimit := Path.test (.binary "\">\"" digit (.lit 5)) errorPath (update (.lit limit))
  let large := Path.test (.binary "\">\"" .parameter (.lit limit)) errorPath atLimit
  let accumulate := Path.test (.binary "\"<\"" .parameter (.lit limit)) (update .parameter) large
  let upper := Path.test (.binary "\">\"" here (.lit 57)) errorPath (.requireValue digit accumulate)
  .test exhausted (.returned (.variant 0 .parameter))
    (.requireValue here (.test (.binary "\"<\"" here (.lit 48)) errorPath upper))

inductive Scan (wire : Bytes) (answer : Data) : Nat → Nat → Prop where
  | done {i value} (step : visitPath.eval wire value i = some (.returned answer)) :
      Scan wire answer i value
  | next {i value j newValue}
      (step : visitPath.eval wire value i = some (.returned (.pair (.word j) (.word newValue))))
      (tail : Scan wire answer j newValue) : Scan wire answer i value

def Allowed (answer : Data) : Prop :=
  answer = errorResult ∨ ∃ n, n < 2^64 ∧ answer = .variant 0 (.word n)

private theorem scan_total (wire : Bytes) (width : wire.length < 2^64)
    (i value : Nat) (valid : value < 2^64) :
    ∃ answer, Allowed answer ∧ Scan wire answer i value := by
  by_cases h : i < wire.length
  · let b := wire[i].toNat
    have byte := List.getElem?_eq_getElem h
    have atByte : here.evalOn wire [] value i = some (.word b) := by
      simp [here, Value.evalOn, h, byte, b, guard]
    have room : i + 1 < 2^64 := by omega
    have stepI : (succ .index).evalOn wire [] value i = some (.word (i + 1)) := by
      simp [succ, Value.evalOn, arithmetic, room]
    have test : exhausted.evalOn wire [] value i = some (.flag false) := by
      simp [exhausted, size, Value.evalOn, arithmetic, h]
    by_cases low : b < 48
    · refine ⟨errorResult, Or.inl rfl, Scan.done ?_⟩
      simp [visitPath, Path.eval, Path.evalOn, test, atByte, Value.evalOn, arithmetic,
        low, errorPath, errorResult]
    · have ge : 48 ≤ b := by omega
      by_cases high : 57 < b
      · refine ⟨errorResult, Or.inl rfl, Scan.done ?_⟩
        simp [visitPath, Path.eval, Path.evalOn, test, atByte, Value.evalOn, arithmetic,
          low, high, errorPath, errorResult]
      · have digitValue : digit.evalOn wire [] value i = some (.word (b - 48)) := by
          simp [digit, Value.evalOn, atByte, arithmetic, ge]
        have digitBound : b - 48 ≤ 9 := by omega
        by_cases small : value < limit
        · have prodFits : value * 10 < 2^64 := by unfold limit at small; omega
          have fits : value * 10 + (b - 48) < 2^64 := by unfold limit at small; omega
          obtain ⟨answer, allowed, rest⟩ := scan_total wire width (i+1) _ fits
          refine ⟨answer, allowed, Scan.next ?_ rest⟩
          simp [visitPath, Path.eval, Path.evalOn, test, atByte, digitValue, Value.evalOn,
            arithmetic, low, high, small, update, stepI, prodFits, fits]
        · by_cases tooLarge : limit < value
          · refine ⟨errorResult, Or.inl rfl, Scan.done ?_⟩
            simp [visitPath, Path.eval, Path.evalOn, test, atByte, digitValue, Value.evalOn,
              arithmetic, low, high, small, tooLarge, errorPath, errorResult]
          · by_cases over : 5 < b - 48
            · refine ⟨errorResult, Or.inl rfl, Scan.done ?_⟩
              simp [visitPath, Path.eval, Path.evalOn, test, atByte, digitValue, Value.evalOn,
                arithmetic, low, high, small, tooLarge, over, errorPath, errorResult]
            · have prodFits : limit * 10 < 2^64 := by decide
              have fits : limit * 10 + (b - 48) < 2^64 := by unfold limit; omega
              obtain ⟨answer, allowed, rest⟩ := scan_total wire width (i+1) _ fits
              refine ⟨answer, allowed, Scan.next ?_ rest⟩
              simp [visitPath, Path.eval, Path.evalOn, test, atByte, digitValue, Value.evalOn,
                arithmetic, low, high, small, tooLarge, over, update, stepI, prodFits, fits]
  · refine ⟨.variant 0 (.word value), Or.inr ⟨value, valid, rfl⟩, Scan.done ?_⟩
    simp [visitPath, Path.eval, Path.evalOn, exhausted, size, Value.evalOn, arithmetic, h]
termination_by wire.length - i

inductive FromEntry (wire : Bytes) (answer : Data) : Prop where
  | done (step : entryPath.eval wire 0 0 = some (.returned answer)) : FromEntry wire answer
  | scan {i value} (step : entryPath.eval wire 0 0 = some (.returned (.pair (.word i) (.word value))))
      (tail : Scan wire answer i value) : FromEntry wire answer

theorem number_total (wire : Bytes) (width : wire.length < 2^64) :
    ∃ answer, Allowed answer ∧ FromEntry wire answer := by
  by_cases empty : wire.length = 0
  · refine ⟨errorResult, Or.inl rfl, .done ?_⟩
    simp [entryPath, errorPath, errorResult, Path.eval, Path.evalOn, Value.evalOn, size,
      arithmetic, empty]
  · obtain ⟨answer, allowed, tail⟩ := scan_total wire width 0 0 (by decide)
    refine ⟨answer, allowed, .scan ?_ tail⟩
    simp [entryPath, Path.eval, Path.evalOn, Value.evalOn, size, arithmetic, empty]

#print axioms number_total
end Vva.HttpRejection.Decimal
