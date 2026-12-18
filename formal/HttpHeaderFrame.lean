import Std

namespace Vva.HttpRejection.HeaderFrame

/-- Offsets are relative to the header call's return-address slot (parser RBP − 9928). -/
structure Area where
  start : Nat
  size : Nat
  deriving Repr, DecidableEq

def Area.stop (a : Area) := a.start + a.size
def Area.shift (a : Area) (origin : Nat) : Area := ⟨origin + a.start, a.size⟩
def apart (a b : Area) : Bool := a.stop ≤ b.start || b.stop ≤ a.start

abbrev Store := Nat × Area

def safe (cells : List Area) (s : Store) := cells.all (apart s.2)

def saved : List Area := [⟨160,8⟩, ⟨152,8⟩, ⟨144,8⟩, ⟨16,8⟩, ⟨9928,8⟩, ⟨9936,8⟩]

def ownersAndFlags : List Area := [⟨7544,32⟩, ⟨7576,32⟩, ⟨7608,32⟩, ⟨7542,2⟩]

structure Edit where
  area : Area
  byte : Nat → Option UInt8

def apply (m : Nat → Option UInt8) (e : Edit) (p : Nat) :=
  if e.area.start ≤ p ∧ p < e.area.stop then e.byte p else m p

/-- Calls can also use lower stack frames and exclusive heap or runtime memory.
    The latter ranges must be separate from the entire live parser window. -/
inductive Covered (table : List Store) (origin : Nat) (e : Edit) : Prop where
  | localStore (s : Store) : s ∈ table → e.area = s.2.shift origin → Covered table origin e
  | nested : e.area.stop ≤ origin → Covered table origin e
  | external : apart e.area ⟨origin,9944⟩ = true → Covered table origin e

theorem preserves {table : List Store} {cells : List Area} {origin : Nat}
    (checked : table.all (safe cells) = true) (cell : Area) (mem : cell ∈ cells)
    (fits : cell.stop ≤ 9944) (edits : List Edit) (covered : ∀ e ∈ edits, Covered table origin e)
    (initial : Nat → Option UInt8) (i : Nat) (inside : i < cell.size) :
    edits.foldl apply initial (origin + cell.start + i) = initial (origin + cell.start + i) := by
  induction edits generalizing initial with
  | nil => rfl
  | cons e es ih =>
    rw [List.foldl_cons, ih (fun x hx => covered x (by simp [hx]))]
    have frame := covered e (by simp)
    have outside : ¬ (e.area.start ≤ origin + cell.start + i ∧
        origin + cell.start + i < e.area.stop) := by
      cases frame with
      | localStore s member eq =>
        have ok := List.all_eq_true.mp (List.all_eq_true.mp checked s member) cell mem
        simp only [apart, Bool.or_eq_true, decide_eq_true_eq, Area.stop] at ok
        rw [eq]
        simp only [Area.shift, Area.stop]
        omega
      | nested below => omega
      | external dis =>
        simp only [apart, Bool.or_eq_true, decide_eq_true_eq, Area.stop] at dis
        unfold Area.stop at fits
        change ¬ (e.area.start ≤ _ ∧ _ < e.area.start + e.area.size)
        omega
    simp [apply, outside]

end Vva.HttpRejection.HeaderFrame
