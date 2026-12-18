import HttpAuthority

namespace Vva.HttpRejection.Authority
open Framing FieldCallees

structure Machine where
  lower : Classifier
  branch : HostForm → Path

def Machine.Checked (m : Machine) : Prop :=
  matchesLower m.lower = true ∧ ∀ f, agrees (m.branch f) f = true

def selected (m : Machine) (form : HostForm) (b : UInt8) : Option UInt8 := do
  if form == .bracket then
    let n ← m.lower.evalWord b
    guard (n < 256)
    return UInt8.ofNat n
  return b

inductive State where
  | entry
  | head (form : HostForm) (saved cursor : Nat)
  | finish (form : HostForm) (saved cursor : Nat)
  | suffix (colon : Nat)
  | done (answer : Bool)

def bit (b : Bool) : Data := .word (if b then 1 else 0)
private abbrev Result (p : Path) (wire : Bytes) (saved i : Nat) (d : Data) :=
  p.eval wire saved i = some (.returned d)

inductive Move (m : Machine) (w : Bytes) : State → State → Prop where
  | empty (step : Result entryPath w 0 0 (.word 0)) : Move m w .entry (.done false)
  | startBr {i} (step : Result entryPath w 0 0 (.variant 0 (.word i))) :
      Move m w .entry (.head .bracket 0 i)
  | startName {i} (step : Result entryPath w 0 0 (.variant 1 (.word i))) :
      Move m w .entry (.head .plain 0 i)
  | exhausted {f s i} (step : Result headPath w s i (.variant 1 (.word i))) :
      Move m w (.head f s i) (.finish f s i)
  | visit {f s i} {b mapped : UInt8} {action dest}
      (readByte : Result headPath w s i (.variant 0 (.word b.toNat)))
      (call : selected m f b = some mapped)
      (classify : evalChoice mapped (m.branch f) = some action)
      (effect : match action with
        | .reject => dest = .done false
        | .leave => dest = .finish f s i
        | .advance => ∃ j, advancePath.eval w s i = some (.again j) ∧ dest = .head f s j) :
      Move m w (.head f s i) dest
  | result {f s i b} (step : Result (exitPath f) w s i (bit b)) :
      Move m w (.finish f s i) (.done b)
  | host {f s i j} (step : Result (exitPath f) w s i (.variant 2 (.word j))) :
      Move m w (.finish f s i) (.suffix j)
  | suffixResult {i b} (step : Result suffixPath w 0 i (bit b)) :
      Move m w (.suffix i) (.done b)
  | port {i j} (step : Result suffixPath w 0 i (.pair (.word i) (.word j))) :
      Move m w (.suffix i) (.head .port i j)

inductive Runs (m : Machine) (w : Bytes) (answer : Bool) : State → Prop where
  | done : Runs m w answer (.done answer)
  | next {x y} (step : Move m w x y) (tail : Runs m w answer y) : Runs m w answer x

private abbrev Total (m : Machine) (w : Bytes) (s : State) := ∃ b, Runs m w b s

private theorem at_byte (w : Bytes) (s i : Nat) (h : i < w.length) :
    here.evalOn w [] s i = some (.word w[i].toNat) := by
  simp [here, Value.evalOn, h, List.getElem?_eq_getElem h, guard]

private theorem scan_total (m : Machine) (checked : m.Checked) (w : Bytes)
    (width : w.length < 2^64) (f : HostForm) (saved i : Nat)
    (finish : ∀ j, Total m w (.finish f saved j)) : Total m w (.head f saved i) := by
  by_cases inside : i < w.length
  · let b := w[i]
    have atByte := at_byte w saved i inside
    have readByte : Result headPath w saved i (.variant 0 (.word b.toNat)) := by
      simp [Result, headPath, exhausted, size, enter, Path.eval, Path.evalOn, Value.evalOn,
        arithmetic, inside, atByte, b]
    let mapped := if f == .bracket then asciiLower b else b
    have call : selected m f b = some mapped := by
      have bound : (asciiLower b).toNat < 256 := (asciiLower b).toFin.isLt
      cases f <;> simp [selected, mapped, lowerOnByte _ checked.1, bound, guard]
    have classified := choice_on_byte (checked.2 f) mapped
    cases outcome : choice f mapped with
    | reject =>
      exact ⟨false, .next (.visit (action := .reject) (dest := .done false) readByte call (by simpa [outcome] using classified) rfl) .done⟩
    | leave =>
      obtain ⟨answer,tail⟩ := finish i
      exact ⟨answer, .next (.visit (action := .leave) (dest := .finish f saved i) readByte call (by simpa [outcome] using classified) rfl) tail⟩
    | advance =>
      have fits : i+1 < 2^64 := by omega
      have progress : advancePath.eval w saved i = some (.again (i+1)) := by
        simp [advancePath, succ, Path.eval, Path.evalOn, Value.evalOn, arithmetic, fits]
      obtain ⟨answer,tail⟩ := scan_total m checked w width f saved (i+1) finish
      exact ⟨answer, .next (.visit (action := .advance) (dest := .head f saved (i+1)) readByte call (by simpa [outcome] using classified) ⟨_, progress, rfl⟩) tail⟩
  · obtain ⟨answer,tail⟩ := finish i
    refine ⟨answer,.next (.exhausted ?_) tail⟩
    simp [Result, headPath, exhausted, size, enter, Path.eval, Path.evalOn, Value.evalOn,
      arithmetic, inside]
termination_by w.length - i

private theorem suffix_total (m : Machine) (checked : m.Checked) (w : Bytes)
    (width : w.length < 2^64) (i : Nat) : Total m w (.suffix i) := by
  by_cases inside : i < w.length
  · have atByte := at_byte w 0 i inside
    have fits : i+1 < 2^64 := by omega
    by_cases colon : w[i].toNat = 58
    · by_cases last : w.length ≤ i+1
      · refine ⟨false,.next (.suffixResult ?_) .done⟩
        simp [Result, suffixPath, endTest, succ, failPath, bit, size, Path.eval, Path.evalOn,
          Value.evalOn, arithmetic, atByte, colon, Nat.not_le.mpr inside, fits, last]
      · obtain ⟨answer,tail⟩ := scan_total m checked w width .port i (i+1) (fun _ =>
          ⟨true,.next (.result (by rfl)) .done⟩)
        refine ⟨answer,.next (.port ?_) tail⟩
        simp [Result, suffixPath, endTest, succ, size, Path.eval, Path.evalOn, Value.evalOn,
          arithmetic, atByte, colon, Nat.not_le.mpr inside, fits, last]
    · refine ⟨false,.next (.suffixResult ?_) .done⟩
      simp [Result, suffixPath, endTest, failPath, bit, size, Path.eval, Path.evalOn,
        Value.evalOn, arithmetic, atByte, colon, Nat.not_le.mpr inside]
  · refine ⟨true,.next (.suffixResult ?_) .done⟩
    simp [Result, suffixPath, endTest, passPath, bit, size, Path.eval, Path.evalOn,
      Value.evalOn, arithmetic, Nat.le_of_not_lt inside]

private theorem finish_total (m : Machine) (checked : m.Checked) (w : Bytes)
    (width : w.length < 2^64) (f : HostForm) (i : Nat) : Total m w (.finish f 0 i) := by
  cases f with
  | port => exact ⟨true,.next (.result (by rfl)) .done⟩
  | plain =>
    by_cases zero : i = 0
    · refine ⟨false,.next (.result ?_) .done⟩
      simp [Result, exitPath, bit, failPath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, zero]
    · obtain ⟨answer,tail⟩ := suffix_total m checked w width i
      refine ⟨answer,.next (.host ?_) tail⟩
      simp [Result, exitPath, enter, Path.eval, Path.evalOn, Value.evalOn, arithmetic, zero]
  | bracket =>
    by_cases one : i = 1
    · refine ⟨false,.next (.result ?_) .done⟩
      simp [Result, exitPath, bit, failPath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, one]
    · by_cases endAt : w.length ≤ i
      · refine ⟨false,.next (.result ?_) .done⟩
        simp [Result, exitPath, bit, failPath, endTest, size, Path.eval, Path.evalOn, Value.evalOn,
          arithmetic, one, endAt]
      · have fits : i+1 < 2^64 := by omega
        obtain ⟨answer,tail⟩ := suffix_total m checked w width (i+1)
        refine ⟨answer,.next (.host ?_) tail⟩
        simp [Result, exitPath, enter, endTest, size, succ, Path.eval, Path.evalOn, Value.evalOn,
          arithmetic, one, endAt, fits]

theorem authority_total (m : Machine) (checked : m.Checked) (w : Bytes) (width : w.length < 2^64) :
    ∃ answer : Bool, Runs m w answer .entry := by
  cases w with
  | nil => exact ⟨false,.next (.empty (by rfl)) .done⟩
  | cons b bs =>
    by_cases bracket : b.toNat = 91
    · obtain ⟨answer,tail⟩ := scan_total m checked _ width .bracket 0 1 (finish_total m checked _ width .bracket)
      refine ⟨answer,.next (.startBr ?_) tail⟩
      simp [Result, entryPath, first, enter, size, Path.eval, Path.evalOn, Value.evalOn,
        arithmetic, bracket, guard]
    · obtain ⟨answer,tail⟩ := scan_total m checked _ width .plain 0 0 (finish_total m checked _ width .plain)
      refine ⟨answer,.next (.startName ?_) tail⟩
      simp [Result, entryPath, first, enter, size, Path.eval, Path.evalOn, Value.evalOn,
        arithmetic, bracket, guard]

#print axioms authority_total

end Vva.HttpRejection.Authority
