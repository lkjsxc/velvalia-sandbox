import ReferentCutRecorded

/-!
# Maintaining the two root maps of Loans

A map is its lookup, a set of holders is a list read by membership. A
missing bucket reads as the empty set. As in the rest of the fragment,
a number names a whole holder and all roots are parameter roots.
-/

namespace Vva.ReferentCut

abbrev RootMap := Nat → Option (List Nat)

structure Loans where
  values : Nat → Option Loan
  targets : RootMap
  mutableTargets : RootMap

def Loans.empty : Loans := ⟨fun _ => none, fun _ => none, fun _ => none⟩

def Loans.index (t : Loans) (only : Bool) : RootMap :=
  if only then t.mutableTargets else t.targets

/-- The bucket read by `for_target`, also the initial set that
    `get_or_default` supplies to an insertion. -/
def bucket (m : RootMap) (r : Nat) : List Nat := (m r).getD []

def Loans.forTarget (t : Loans) (r : Nat) (only : Bool) := bucket (t.index only) r

/-- `remove_index` drops the key when the last holder leaves the set. -/
def removeIndex (entries : Option (List Nat)) (h : Nat) : Option (List Nat) :=
  match entries with
  | none => none
  | some hs =>
    let rest := hs.filter (fun k => decide (k ≠ h))
    if rest.isEmpty then none else some rest

def editRoot (add : Bool) (h : Nat) (m : RootMap) (s : SourceBound) : RootMap :=
  fun r => if s.root = r then
    if add then some ((bucket m r).insert h) else removeIndex (m r) h
  else m r

/-- `index_sources` and `unindex_sources` on one of the two maps. Only
    the mutable map skips a shared footprint. The maps are independent,
    so each can traverse the footprints in order on its own. -/
def editSources (add : Bool) (h : Nat) (only : Bool) (m : RootMap)
    (fp : List SourceBound × Bool) : RootMap :=
  if !only || fp.2 then fp.1.foldl (editRoot add h) m else m

/-- The footprint loop starts with the loan itself. Each retired parent
    contributes sources at its own kind, even on an already visited root. -/
def Loans.edit (t : Loans) (add : Bool) (h : Nat) (g : Loan) : Loans :=
  { values := fun k => if h = k then (if add then some g else none) else t.values k
    targets := g.footprints.foldl (editSources add h false) t.targets
    mutableTargets := g.footprints.foldl (editSources add h true) t.mutableTargets }

def Loans.remove (t : Loans) (h : Nat) : Loans :=
  match t.values h with
  | none => t
  | some g => t.edit false h g

def Loans.push (t : Loans) (loan : Loan) : Loans :=
  let g := pruneCovered loan
  (t.remove g.holder).edit true g.holder g

/-- The calls of `remove_place`. Supply the holders selected by the
    containment test, each with its descendants and their rewritten loans.
    The proof allows any such lists and rewrites. -/
def Loans.removePlace (t : Loans) (ended : List (Nat × List (Nat × Loan))) : Loans :=
  ended.foldl (fun table entry =>
    entry.2.foldl (fun u child => (u.remove child.1).push child.2)
      (table.remove entry.1)) t

def Indexed (t : Loans) : Prop :=
  ∀ r k only, k ∈ t.forTarget r only ↔
    ∃ g, t.values k = some g ∧ g.indexed r only = true

theorem bucket_remove (entries : Option (List Nat)) (h k : Nat) :
    k ∈ (removeIndex entries h).getD [] ↔ k ∈ entries.getD [] ∧ k ≠ h := by
  cases entries with
  | none => simp [removeIndex]
  | some hs =>
    have eq : (removeIndex (some hs) h).getD [] = hs.filter (fun j => decide (j ≠ h)) := by
      simp only [removeIndex]
      cases hs.filter (fun j => decide (j ≠ h)) <;> rfl
    rw [eq]
    simp

theorem bucket_editRoot (add : Bool) (h k r : Nat) (m : RootMap) (s : SourceBound) :
    k ∈ bucket (editRoot add h m s) r ↔
      if h = k ∧ s.root = r then add = true else k ∈ bucket m r := by
  by_cases root : s.root = r
  · cases add <;> by_cases same : h = k <;>
      simp [bucket, editRoot, root, bucket_remove, same, eq_comm]
  · simp [bucket, editRoot, root]

/-- Repeated writes to a membership bit agree, including repeated erasures. -/
theorem fold_membership {α : Type} (step : RootMap → α → RootMap)
    (hit : α → Bool) (add : Bool) (h k r : Nat)
    (one : ∀ m x, k ∈ bucket (step m x) r ↔
      if h = k ∧ hit x = true then add = true else k ∈ bucket m r)
    (xs : List α) (m : RootMap) :
    k ∈ bucket (xs.foldl step m) r ↔
      if h = k ∧ xs.any hit = true then add = true else k ∈ bucket m r := by
  induction xs generalizing m with
  | nil => simp
  | cons x xs ih =>
    rw [List.foldl_cons, ih, one]
    by_cases same : h = k <;> cases hx : hit x <;> cases ht : xs.any hit <;>
      simp [same, hx, ht]

theorem bucket_editSources (add only : Bool) (h k r : Nat)
    (m : RootMap) (fp : List SourceBound × Bool) :
    k ∈ bucket (editSources add h only m fp) r ↔
      if h = k ∧ ((!only || fp.2) && fp.1.any (fun s => decide (s.root = r))) = true
      then add = true else k ∈ bucket m r := by
  unfold editSources
  split
  · rename_i kind
    simp only [kind, Bool.true_and]
    apply fold_membership
    intro u s
    simpa using bucket_editRoot add h k r u s
  · rename_i kind
    simp [kind]

theorem forTarget_edit (t : Loans) (add : Bool) (h : Nat) (g : Loan) (k r : Nat) (only : Bool) :
    k ∈ (t.edit add h g).forTarget r only ↔
      if h = k ∧ g.indexed r only = true then add = true else k ∈ t.forTarget r only := by
  unfold Loans.forTarget Loan.indexed
  cases only <;> apply fold_membership <;> apply bucket_editSources

theorem indexed_empty : Indexed Loans.empty := by
  intro r k only
  cases only <;> simp [Loans.forTarget, bucket, Loans.index, Loans.empty]

theorem Indexed.remove {t : Loans} (ok : Indexed t) (h : Nat) : Indexed (t.remove h) := by
  unfold Loans.remove
  cases old : t.values h with
  | none => exact ok
  | some g =>
    intro r k only
    rw [forTarget_edit, ok]
    by_cases same : h = k
    · subst k
      simp [Loans.edit, old]
    · simp [Loans.edit, same]

theorem values_remove (t : Loans) (h : Nat) : (t.remove h).values h = none := by
  unfold Loans.remove
  cases old : t.values h <;> simp [Loans.edit, old]

theorem Indexed.push {t : Loans} (ok : Indexed t) (loan : Loan) : Indexed (t.push loan) := by
  let g := pruneCovered loan
  change Indexed ((t.remove g.holder).edit true g.holder g)
  intro r k only
  rw [forTarget_edit, ok.remove]
  by_cases same : g.holder = k
  · subst k
    simp [values_remove, Loans.edit]
  · simp [Loans.edit, same]

theorem indexed_fold {α : Type} (step : Loans → α → Loans)
    (preserves : ∀ t, Indexed t → ∀ a, Indexed (step t a))
    (xs : List α) (t : Loans) (ok : Indexed t) : Indexed (xs.foldl step t) := by
  induction xs generalizing t with
  | nil => exact ok
  | cons x xs ih => exact ih _ (preserves t ok x)

theorem Indexed.removePlace {t : Loans} (ok : Indexed t) (ended : List (Nat × List (Nat × Loan))) :
    Indexed (t.removePlace ended) := by
  unfold Loans.removePlace
  apply indexed_fold _ _ _ _ ok
  intro table inv entry
  apply indexed_fold _ _ _ _ (inv.remove entry.1)
  intro u hu child
  exact (hu.remove child.1).push child.2

/-- Union by membership, so repeated roots and candidate order do not matter. -/
def Loans.candidates (t : Loans) (place : Resolved) (write : Bool) : List Nat :=
  place.sources.flatMap (fun s => t.forTarget s.root !write)

theorem Indexed.candidates {t : Loans} (ok : Indexed t) (place : Resolved) (write : Bool)
    (k : Nat) : k ∈ t.candidates place write ↔
      ∃ g, t.values k = some g ∧ g.candidate place write = true := by
  rw [Loans.candidates, List.mem_flatMap]
  constructor
  · rintro ⟨s, hs, listed⟩
    obtain ⟨g, found, hit⟩ := (ok _ _ _).mp listed
    exact ⟨g, found, List.any_eq_true.mpr ⟨s, hs, hit⟩⟩
  · rintro ⟨g, found, candidate⟩
    obtain ⟨s, hs, hit⟩ := List.any_eq_true.mp candidate
    exact ⟨s, hs, (ok _ _ _).mpr ⟨g, found, hit⟩⟩

/-- Every value passes the conflict test if all listed values do. No
    assumption about which ledger produced the table is needed here. -/
theorem Indexed.admits {t : Loans} (ok : Indexed t) (h : Holder) (rest : Path) (write : Bool)
    (scan : ∀ k ∈ t.candidates (h.place rest) write, ∀ g, t.values k = some g →
      refuses g (h.place rest) write = false)
    (k : Nat) (g : Loan) (found : t.values k = some g) :
    refuses g (h.place rest) write = false := by
  apply candidates_admit h rest [g] write _ g (List.Mem.head _)
  intro other member hit
  have eq := List.mem_singleton.mp member
  subst other
  exact scan k ((ok.candidates _ _ k).mpr ⟨g, found, hit⟩) g found

/-- To use the result for a recorded ledger we still need agreement by
    holder, including vacant loans. -/
theorem indexed_ledger_admits {t : Loans} (ok : Indexed t) (l : Ledger)
    (values : ∀ k g, t.values k = some g ↔ g ∈ l.loans ∧ g.holder = k)
    (h : Holder) (rest : Path) (write : Bool)
    (scan : ∀ k ∈ t.candidates (h.place rest) write, ∀ g, t.values k = some g →
      refuses g (h.place rest) write = false) :
    ∀ g ∈ l.loans, refuses g (h.place rest) write = false := by
  intro g member
  exact ok.admits h rest write scan g.holder g ((values _ _).mpr ⟨member, rfl⟩)

end Vva.ReferentCut
