import HttpMethodCompare
import HttpRequestLine
import HttpRequestSteps

namespace Vva.HttpRejection.Framing

/-- The field ends at an in-bounds comma or at the end of the input. The
    terminal tuple repeats the original start, even for the trailing empty
    field after a comma. -/
inductive CommaExit (wire : Bytes) (start : Nat) : Data → Prop
  | found (stop : Nat) (lo : start ≤ stop) (hit : wire[stop]? = some 44) :
      CommaExit wire start (.triple (.view start stop) (.word (stop + 1)) (.word 1))
  | last : CommaExit wire start (.triple (.view start wire.length) (.word start) (.word 0))

/-- Finite execution of the audited inner loop for a representable byte
    slice and a valid starting offset. -/
theorem commaField_total (wire : Bytes) (start : Nat) (valid : start ≤ wire.length)
    (width : wire.length < 2^64) :
    ∃ result, Returns commaPath wire start result start ∧ CommaExit wire start result := by
  let rec scan (i : Nat) (lower : start ≤ i) (upper : i ≤ wire.length) :
      ∃ result, Returns commaPath wire start result i ∧ CommaExit wire start result := by
    by_cases inside : i < wire.length
    · have get := List.getElem?_eq_getElem inside
      have fits : i + 1 < 2^64 := by omega
      by_cases comma : wire[i] = 44
      · refine ⟨_, .done ?_, .found i lower (get.trans (by rw [comma]))⟩
        simp [commaPath, exhausted, succ, size, here, Path.eval, Path.evalOn, Value.evalOn,
          arithmetic, get, inside, lower, upper, comma, fits, guard]
      · have diff : wire[i].toNat ≠ 44 := fun h => comma (UInt8.toNat_inj.mp h)
        obtain ⟨result, tail, shape⟩ := scan (i + 1) (by omega) (by omega)
        refine ⟨result, .next ?_ tail, shape⟩
        simp [commaPath, exhausted, succ, size, here, Path.eval, Path.evalOn, Value.evalOn,
          arithmetic, get, inside, diff, fits, guard]
    · have eq : i = wire.length := by omega
      subst i
      refine ⟨_, .done ?_, .last⟩
      simp [commaPath, exhausted, size, Path.eval, Path.evalOn, Value.evalOn, arithmetic, valid, guard]
  termination_by wire.length - i
  exact scan start (Nat.le_refl _) valid

private def subview (bytes : Bytes) (lo hi : Nat) : Bytes := (bytes.drop lo).take (hi - lo)

inductive Compared (method methods : Bytes) (start stop : Nat) : Bool → Prop
  | done {first last ok} (trim : TrimRun (subview methods start stop) first last)
      (equal : EqualRun method (subview (subview methods start stop) first last) ok) :
      Compared method methods start stop ok

private theorem compare_total (method methods : Bytes) (start stop : Nat)
    (mwidth : method.length < 2^64) (width : methods.length < 2^64) :
    ∃ ok, Compared method methods start stop ok := by
  have bound : (subview methods start stop).length < 2^64 := by
    simp only [subview, List.length_take, List.length_drop]
    omega
  obtain ⟨_, _, trim⟩ := trim_total _ bound
  exact ⟨_, .done trim (equality_total _ _ mwidth)⟩

/-- A true comparison exits immediately. A false comparison either exits on
    the last field or transfers the comma successor to the next iteration. -/
inductive MethodReturns (method wire : Bytes) : Nat → Bool → Prop
  | matched {start stop next flag}
      (split : Returns commaPath wire start (.triple (.view start stop) (.word next) (.word flag)) start)
      (yes : Compared method wire start stop true) : MethodReturns method wire start true
  | missed {start}
      (split : Returns commaPath wire start (.triple (.view start wire.length) (.word start) (.word 0)) start)
      (no : Compared method wire start wire.length false) : MethodReturns method wire start false
  | again {start stop result}
      (split : Returns commaPath wire start (.triple (.view start stop) (.word (stop + 1)) (.word 1)) start)
      (no : Compared method wire start stop false) (tail : MethodReturns method wire (stop + 1) result) :
      MethodReturns method wire start result

theorem methodScan_total (method wire : Bytes) (mwidth : method.length < 2^64)
    (width : wire.length < 2^64) : ∃ result, MethodReturns method wire 0 result := by
  let rec scan (start : Nat) (valid : start ≤ wire.length) : ∃ result, MethodReturns method wire start result := by
    obtain ⟨_, execution, exit⟩ := commaField_total wire start valid width
    cases exit with
    | last =>
      obtain ⟨ok, comparison⟩ := compare_total method wire start wire.length mwidth width
      cases ok with
      | true => exact ⟨true, .matched execution comparison⟩
      | false => exact ⟨false, .missed execution comparison⟩
    | found stop lower hit =>
      have upper := (List.getElem?_eq_some_iff.mp hit).1
      obtain ⟨ok, comparison⟩ := compare_total method wire start stop mwidth width
      cases ok with
      | true => exact ⟨true, .matched execution comparison⟩
      | false =>
        obtain ⟨result, tail⟩ := scan (stop + 1) upper
        exact ⟨result, .again execution comparison tail⟩
  termination_by wire.length - start
  decreasing_by omega
  exact scan 0 (Nat.zero_le _)

private def http10 : Bytes := [72, 84, 84, 80, 47, 49, 46, 48]
private def http11 : Bytes := [72, 84, 84, 80, 47, 49, 46, 49]

inductive SupportedComparison (version : Bytes) : Prop
  | http11 (first : EqualRun version http11 true)
  | http10 (first : EqualRun version http11 false) (second : EqualRun version http10 true)

/-- The actual two space splits, short-circuit version tests, HEAD test, and
    method search on the slices selected by a supported request line. -/
structure RequestMethods (line methods method target version : Bytes) (isHead supported : Bool) : Prop where
  first : Returns delimiterPath line 32
    (.triple (.view 0 method.length) (.view (method.length + 1) line.length) (.word 1)) 0
  second : Returns delimiterPath (target ++ 32 :: version) 32
    (.triple (.view 0 target.length) (.view (target.length + 1) (target ++ 32 :: version).length) (.word 1)) 0
  methodBytes : viewBytes line 0 method.length = method
  afterMethod : viewBytes line (method.length + 1) line.length = target ++ 32 :: version
  targetBytes : viewBytes (target ++ 32 :: version) 0 target.length = target
  versionBytes : viewBytes (target ++ 32 :: version) (target.length + 1)
    (target ++ 32 :: version).length = version
  methodEntry : guardEntry true method = some true
  methodGuard : ∀ classify, (∀ b, classify b = some (token b)) → MethodGuardRun classify method 0
  targetEntry : guardEntry true target = some true
  targetGuard : Returns targetGuardPath target 0 .unit 0
  selected : SupportedComparison version
  headFlag : EqualRun method [72, 69, 65, 68] isHead
  allow : MethodReturns method methods 0 supported

theorem supportedMethods (valid : SupportedLine line) (lineWidth : line.length < 2^64)
    (methods : Bytes) (width : methods.length < 2^64) :
    ∃ method target version head supported,
      line = method ++ 32 :: (target ++ 32 :: version) ∧
      RequestMethods line methods method target version head supported := by
  obtain ⟨method, target, version, shape, methodNonempty, tokens, targetNonempty, visible, versions⟩ := valid
  have lineEq : line = method ++ 32 :: (target ++ 32 :: version) := by
    simpa [List.append_assoc] using shape
  have tokenSpace : (32 : UInt8) ∉ method := by
    intro mem
    have impossible := List.all_eq_true.mp tokens 32 mem
    exact (by decide : token 32 ≠ true) impossible
  have targetSpace : (32 : UInt8) ∉ target := by
    intro mem
    have impossible := List.all_eq_true.mp visible 32 mem
    simp at impossible
  have lengths := lineWidth
  rw [lineEq] at lengths
  simp only [List.length_append, List.length_cons] at lengths
  have mwidth : method.length < 2^64 := by omega
  have restWidth : (target ++ 32 :: version).length < 2^64 := by simp; omega
  have vwidth : version.length < 2^64 := by omega
  obtain ⟨ok, run⟩ := methodScan_total method methods mwidth width
  refine ⟨method, target, version, decide (method = [72, 69, 65, 68]), ok, lineEq, ?_⟩
  have firstCut := wireCut method [32] (target ++ 32 :: version)
  have nextCut := wireCut target [32] version
  have twidth : target.length < 2^64 := by omega
  refine ⟨?_, delimiter_first target version 32 targetSpace restWidth, ?_, ?_, (by simpa [List.append_assoc] using nextCut.1),
    (by simpa [List.append_assoc] using nextCut.2), nonemptyEntry _ methodNonempty, fun _ agrees => methodGuard_total _ agrees tokens mwidth,
    nonemptyEntry _ targetNonempty, targetGuard_total _ visible twidth, ?_, equality_total _ _ mwidth, run⟩
  · rw [lineEq]
    exact
      delimiter_first method (target ++ 32 :: version) 32 tokenSpace (lineEq ▸ lineWidth)
  · rw [lineEq]
    simpa [List.append_assoc] using firstCut.1
  · rw [lineEq]
    simpa [List.append_assoc] using firstCut.2
  · rcases versions with h | h
    · change version = http10 at h
      subst version
      apply SupportedComparison.http10
      · simpa [http10, http11] using equality_total http10 http11 vwidth
      · simpa using equality_total http10 http10 vwidth
    · change version = http11 at h
      subst version
      apply SupportedComparison.http11
      simpa using equality_total http11 http11 vwidth

#print axioms commaField_total
#print axioms methodScan_total
#print axioms supportedMethods

end Vva.HttpRejection.Framing
