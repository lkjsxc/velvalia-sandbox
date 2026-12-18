import SplitPartitions

namespace SpatialPaths

abbrev Fields := List Nat

def hasPrefix : Fields → Fields → Bool
  | [], _ => true
  | _ :: _, [] => false
  | a :: as, b :: bs => a == b && hasPrefix as bs

/-- A first mismatch between resolved fields separates. A prefix may overlap. -/
def separated : Fields → Fields → Bool
  | a :: as, b :: bs => a != b || separated as bs
  | _, _ => false

theorem separated_sound {a b cell : Fields} (h : separated a b = true)
    (ha : hasPrefix a cell = true) (hb : hasPrefix b cell = true) : False := by
  induction a generalizing b cell with
  | nil => simp [separated] at h
  | cons i is ih =>
    cases b with
    | nil => simp [separated] at h
    | cons j js =>
      cases cell with
      | nil => simp [hasPrefix] at ha
      | cons k ks =>
        simp [hasPrefix] at ha hb
        obtain ⟨rfl, ha⟩ := ha
        obtain ⟨rfl, hb⟩ := hb
        exact ih (by simpa [separated] using h) ha hb

end SpatialPaths
