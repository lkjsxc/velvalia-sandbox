import HttpFramingRun

namespace Vva.HttpRejection.Framing

/-- The split flag short circuits the check. For a present field the
    selected emptiness helper compares its shared view length with zero. -/
def guardEntry (present : Bool) (view : Bytes) : Option Bool := do
  if !present then return false
  let path := Path.returned (.binary "\"==\"" (.len .bytes) (.lit 0))
  let .returned (.flag empty) ← path.eval view 0 0 | none
  return !empty

theorem nonemptyEntry (view : Bytes) (nonempty : view ≠ []) :
    guardEntry true view = some true := by
  cases view with
  | nil => exact False.elim (nonempty rfl)
  | cons b rest => simp [guardEntry, Path.eval, Path.evalOn, Value.evalOn, arithmetic]

/-- Success leaves the request-component loop. An invalid component cannot
    reach that continuation. The caller's error cleanup is outside this cut. -/
def acceptedGuard : Path := .returned .unit
def invalidGuard : Path := .returned (.lit 0)

def methodLoadPath : Path :=
  .test exhausted acceptedGuard (.requireValue here (.returned here))

/-- Parameter is the boolean returned by the selected classifier on the
    byte read at the cut. Its ABI encodes true as 1 and false as 0. -/
def methodResumePath : Path :=
  let answer := Value.binary "\"==\"" .parameter (.lit 1)
  .test (.neg answer) invalidGuard (.requireValue (succ .index) (.again (succ .index)))

def targetGuardPath : Path :=
  let step := Path.requireValue (succ .index) (.again (succ .index))
  .test exhausted acceptedGuard (.requireValue here
    (.test (.binary "\"<=\"" here (.lit 32)) invalidGuard
      (.test (.binary "\">=\"" here (.lit 127)) invalidGuard step)))

inductive MethodGuardRun (classify : UInt8 → Option Bool) (view : Bytes) : Nat → Prop
  | done {i} (endOfView : methodLoadPath.eval view 0 i = some (.returned .unit)) :
      MethodGuardRun classify view i
  | advance {i : Nat} {byte : UInt8}
      (load : methodLoadPath.eval view 0 i = some (.returned (.word byte.toNat)))
      (call : classify byte = some true)
      (step : methodResumePath.eval view 1 i = some (.again (i + 1)))
      (rest : MethodGuardRun classify view (i + 1)) : MethodGuardRun classify view i

theorem methodGuard_total {classify : UInt8 → Option Bool} (view : Bytes)
    (agrees : ∀ b, classify b = some (token b))
    (tokens : view.all token = true) (width : view.length < 2^64) :
    MethodGuardRun classify view 0 := by
  let rec run (i : Nat) (bound : i ≤ view.length) : MethodGuardRun classify view i := by
    by_cases inside : i < view.length
    · have hit := List.getElem?_eq_getElem inside
      have fits : i + 1 < 2^64 := by omega
      apply MethodGuardRun.advance (byte := view[i])
      · simp [methodLoadPath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, exhausted,
          size, here, inside, hit, guard]
      · rw [agrees, List.all_eq_true.mp tokens _ (List.getElem_mem inside)]
      · simp [methodResumePath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, succ, fits]
      · exact run (i + 1) inside
    · apply MethodGuardRun.done
      simp [methodLoadPath, Path.eval, Path.evalOn, Value.evalOn, arithmetic, exhausted,
        size, inside, acceptedGuard]
  termination_by view.length - i
  exact run 0 (Nat.zero_le _)

theorem targetGuard_total (view : Bytes)
    (visible : view.all (fun b => 32 < b.toNat && b.toNat < 127) = true)
    (width : view.length < 2^64) : Returns targetGuardPath view 0 .unit 0 := by
  let rec run (i : Nat) (bound : i ≤ view.length) : Returns targetGuardPath view 0 .unit i := by
    by_cases inside : i < view.length
    · have hit := List.getElem?_eq_getElem inside
      have fits : i + 1 < 2^64 := by omega
      have valid := List.all_eq_true.mp visible _ (List.getElem_mem inside)
      have both : 32 < view[i].toNat ∧ view[i].toNat < 127 := by simpa using valid
      have lower : ¬ view[i].toNat ≤ 32 := by omega
      have upper : ¬ view[i].toNat ≥ 127 := by omega
      apply Runs.next (j := i + 1) _ (run (i + 1) inside)
      simp [targetGuardPath, Path.evalOn, Value.evalOn, arithmetic, exhausted, size,
        here, succ, inside, hit, lower, upper, fits, guard]
    · apply Runs.done
      simp [targetGuardPath, Path.evalOn, Value.evalOn, arithmetic, exhausted,
        size, inside, acceptedGuard]
  termination_by view.length - i
  exact run 0 (Nat.zero_le _)

#print axioms methodGuard_total
#print axioms targetGuard_total

end Vva.HttpRejection.Framing
