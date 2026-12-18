import M1Input

namespace M1.Native

def checked (b : Capture) : Bool := (decode b).any agrees

theorem emitted_checked : checked actual = true := by decide +kernel

/-- Equality of *ordered effects*, including terminal rejection, across
the qualified capture and the API model on every valid input. -/
theorem emitted_trace (s : State) (h : s.valid) (c : Call) :
    (decode actual).bind (fun d => project d s c) = plan s c := by
  have ok := emitted_checked
  unfold checked at ok
  cases hd : decode actual with
  | none => simp [hd] at ok
  | some d =>
    rw [hd] at ok
    exact trace_agreement d ok s h c

theorem emitted_conservation {s : State} {c : Call} {t : Trace} (h : s.valid)
    (ht : (decode actual).bind (fun d => project d s c) = some t) :
    (commit s t).valid ∧ ∀ f, balance s c t f = true :=
  conservation h ((emitted_trace s h c).symm.trans ht)

/-- Replace the occupied branch displacement by zero. Both edges now
reach the rights comparison at 3a04. -/
def bypass : Capture := { actual with occupied := actual.occupied.set 2 0 }

/-- Move INVLPG from 3b2a to just before RET. The unchanged stores publish
the frame while the old translation can still be cached. -/
def late : Capture :=
  let b := actual.retirement
  let moved := b.take 3 ++ (b.drop 6).take 33 ++ (b.drop 3).take 3 ++ b.drop 39
  { actual with retirement := moved }

private def busy : State := {
  image := .mapped, data := .held
  owners := ⟨some .image, none⟩
  ptes := ⟨some .image, none⟩
}

theorem bypass_overwrites :
    busy.valid ∧ plan busy (mapCall .data 0x40000000 2) = some (refuse .data) ∧
    (decode bypass).bind (fun d => project d busy (mapCall .data 0x40000000 2)) =
      some (install .code .data) ∧
    (commit busy (install .code .data)).valid = false ∧ checked bypass = false := by
  decide +kernel

private def delayed : Trace :=
  [.scrub .code, .pte .code none, .owner .code none, .mark .data .held,
    .tag 1, .payload .data, .invalidate .code]

theorem late_same_exit :
    swapped.valid ∧
    (decode late).bind (fun d => project d swapped (.unmap (page 0x40000000))) = some delayed ∧
    commit swapped delayed = commit swapped (retire .code .data) ∧ checked late = false := by
  decide +kernel

-- Interior entry into the first store is outside the two recognized targets.
example : decode { actual with occupied := actual.occupied.set 2 0x35 } = none := by
  decide +kernel

end M1.Native
