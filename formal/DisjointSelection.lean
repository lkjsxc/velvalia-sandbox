import SplitPartitions

namespace SplitPartitions

/-- The runtime guard precedes exposure of both children. Failure has no split. -/
def select (n left right : Nat) : Option Split :=
  if hl : left < n then
    if hr : right < n then
      if hd : left ≠ right then
        some (flatSplit ⟨left, hl⟩ ⟨right, hr⟩ (fun h => hd (congrArg Fin.val h)))
      else none
    else none
  else none

theorem selection_admitted {n left right : Nat} {split : Split}
    (h : select n left right = some split) :
    left < n ∧ right < n ∧ left ≠ right ∧
      split.left = singleton left ∧ split.right = singleton right := by
  by_cases hl : left < n <;> by_cases hr : right < n <;> by_cases hd : left ≠ right
  all_goals simp [select, hl, hr, hd] at h
  subst split
  exact ⟨hl, hr, hd, rfl, rfl⟩

end SplitPartitions
