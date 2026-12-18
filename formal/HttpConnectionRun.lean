import HttpMethodProgress

namespace Vva.HttpRejection.Framing

/-- The counted scans in all_tokens and same either break at the bound,
    return false at a failing probe, or check the increment and visit the
    following byte. A probe contains the indexed reads and the byte call. -/
inductive CheckedScan (length : Nat) (probe : Nat → Option Bool) : Nat → Bool → Prop where
  | done {i} (endOfView : length ≤ i) : CheckedScan length probe i true
  | failed {i} (inside : i < length) (answer : probe i = some false) : CheckedScan length probe i false
  | next {i result} (inside : i < length) (answer : probe i = some true)
      (fits : (BitVec.ofNat 64 i + 1#64).toNat = i+1) (tail : CheckedScan length probe (i+1) result) :
      CheckedScan length probe i result

private theorem scan_total (length : Nat) (probe : Nat → Option Bool) (width : length < 2^64)
    (ready : ∀ i, i < length → ∃ b, probe i = some b) (i : Nat) : ∃ b, CheckedScan length probe i b := by
  by_cases inside : i < length
  · obtain ⟨b, answer⟩ := ready i inside
    cases b with
    | false => exact ⟨false, .failed inside answer⟩
    | true =>
      obtain ⟨result, tail⟩ := scan_total length probe width ready (i+1)
      refine ⟨result, .next inside answer ?_ tail⟩
      change (BitVec.ofNat 64 i + BitVec.ofNat 64 1).toNat = _
      rw [BitVec.ofNat_add_ofNat, BitVec.toNat_ofNat, Nat.mod_eq_of_lt]
      omega
  · exact ⟨true, .done (by omega)⟩
termination_by length - i

private def tokenProbe (field : Bytes) (i : Nat) := field[i]?.map token

private def sameProbe (lower : UInt8 → UInt8) (field constant : Bytes) (i : Nat) : Option Bool := do
  let byte ← field[i]?
  let other ← constant[i]?
  return lower byte == other

/-- A previous true flag short-circuits. Unequal lengths take the first
    false return in same. Both indices are live on the equal-length path. -/
inductive OptionFlag (lower : UInt8 → UInt8) (field constant : Bytes) : Bool → Bool → Prop where
  | kept : OptionFlag lower field constant true true
  | unequal (sizes : field.length ≠ constant.length) : OptionFlag lower field constant false false
  | scanned {answer} (sizes : field.length = constant.length)
      (run : CheckedScan field.length (sameProbe lower field constant) 0 answer) :
      OptionFlag lower field constant false answer

private theorem flag_total (lower : UInt8 → UInt8) (field constant : Bytes) (old : Bool)
    (width : field.length < 2^64) : ∃ b, OptionFlag lower field constant old b := by
  cases old with
  | true => exact ⟨true, .kept⟩
  | false =>
    by_cases eq : field.length = constant.length
    · obtain ⟨b, scan⟩ := scan_total field.length (sameProbe lower field constant) width (by
        intro i inside
        have right : i < constant.length := eq ▸ inside
        exact ⟨lower field[i] == constant[i], by simp [sameProbe, List.getElem?_eq_getElem inside, List.getElem?_eq_getElem right]⟩) 0
      exact ⟨b, .scanned eq scan⟩
    · exact ⟨false, .unequal eq⟩

private def closeBytes : Bytes := [99,108,111,115,101]
private def keepAliveBytes : Bytes := [107,101,101,112,45,97,108,105,118,101]
private def partBytes (field : Bytes) (lo hi : Nat) := (field.drop lo).take (hi-lo)

private theorem part_width (field : Bytes) (lo hi : Nat) (width : field.length < 2^64) :
    (partBytes field lo hi).length < 2^64 := by
  simp only [partBytes, List.length_take, List.length_drop]
  omega

abbrev ConnectionFlags := Bool × Bool

inductive OptionStep (lower : UInt8 → UInt8) (field : Bytes) (old : ConnectionFlags) :
    Option ConnectionFlags → Prop where
  | invalid (reject : CheckedScan field.length (tokenProbe field) 0 false) : OptionStep lower field old none
  | valid {close keep} (yes : CheckedScan field.length (tokenProbe field) 0 true)
      (one : OptionFlag lower field closeBytes old.1 close)
      (two : OptionFlag lower field keepAliveBytes old.2 keep) : OptionStep lower field old (some (close,keep))

inductive TrimmedOption (lower : UInt8 → UInt8) (piece : Bytes) (old : ConnectionFlags) :
    Option ConnectionFlags → Prop where
  | done {lo hi result} (trim : TrimRun piece lo hi)
      (step : OptionStep lower (partBytes piece lo hi) old result) : TrimmedOption lower piece old result

private theorem trimmedOption_total (lower : UInt8 → UInt8) (piece : Bytes) (old : ConnectionFlags)
    (width : piece.length < 2^64) : ∃ r, TrimmedOption lower piece old r := by
  obtain ⟨lo,hi,trim⟩ := trim_total piece width
  let field := partBytes piece lo hi
  have bound := part_width piece lo hi width
  obtain ⟨b, tokens⟩ := scan_total field.length (tokenProbe field) bound (by
    intro i inside
    exact ⟨token field[i], by simp [tokenProbe, List.getElem?_eq_getElem inside]⟩) 0
  cases b with
  | false => exact ⟨none, .done trim (.invalid tokens)⟩
  | true =>
    obtain ⟨_,one⟩ := flag_total lower field closeBytes old.1 bound
    obtain ⟨_,two⟩ := flag_total lower field keepAliveBytes old.2 bound
    exact ⟨_, .done trim (.valid tokens one two)⟩

/-- none denotes the sole error, 400. A continued iteration uses field 1
    of the comma result; the last tuple returns both accumulated flags. -/
inductive ConnectionRun (lower : UInt8 → UInt8) (wire : Bytes) :
    Nat → ConnectionFlags → Option ConnectionFlags → Prop where
  | bad {start stop next found old}
      (split : Returns commaPath wire start (.triple (.view start stop) (.word next) (.word found)) start)
      (part : TrimmedOption lower (partBytes wire start stop) old none) :
      ConnectionRun lower wire start old none
  | last {start old flags}
      (split : Returns commaPath wire start (.triple (.view start wire.length) (.word start) (.word 0)) start)
      (part : TrimmedOption lower (partBytes wire start wire.length) old (some flags)) :
      ConnectionRun lower wire start old (some flags)
  | again {start stop old flags result}
      (split : Returns commaPath wire start (.triple (.view start stop) (.word (stop+1)) (.word 1)) start)
      (part : TrimmedOption lower (partBytes wire start stop) old (some flags))
      (tail : ConnectionRun lower wire (stop+1) flags result) : ConnectionRun lower wire start old result

theorem connectionOptions_total (lower : UInt8 → UInt8) (wire : Bytes) (width : wire.length < 2^64) :
    ∃ result, ConnectionRun lower wire 0 (false,false) result := by
  let rec scan (start : Nat) (old : ConnectionFlags) (valid : start ≤ wire.length) :
      ∃ result, ConnectionRun lower wire start old result := by
    obtain ⟨_, run, shape⟩ := commaField_total wire start valid width
    cases shape with
    | last =>
      obtain ⟨r, part⟩ := trimmedOption_total lower _ old (part_width wire start wire.length width)
      cases r with
      | none => exact ⟨none, .bad run part⟩
      | some flags => exact ⟨some flags, .last run part⟩
    | found stop lo hit =>
      obtain ⟨r, part⟩ := trimmedOption_total lower _ old (part_width wire start stop width)
      cases r with
      | none => exact ⟨none, .bad run part⟩
      | some flags =>
        have next := (List.getElem?_eq_some_iff.mp hit).1
        obtain ⟨r, tail⟩ := scan (stop+1) flags next
        exact ⟨r, .again run part tail⟩
  termination_by wire.length - start
  decreasing_by omega
  exact scan 0 (false,false) (Nat.zero_le _)

#print axioms connectionOptions_total

end Vva.HttpRejection.Framing
