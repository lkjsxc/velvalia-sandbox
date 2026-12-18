import ReferentCutIndex

/-!
# Loans by holder along a recorded run

A list enumerates a map's values, once per holder. The order need not
be the map's order. At a join the untaken state supplies an existing
map, not a sequence of insertions that would prune its links again.
-/

namespace Vva.ReferentCut

def Agrees (t : Loans) (l : Ledger) : Prop :=
  ∀ k g, t.values k = some g ↔ g ∈ l.loans ∧ g.holder = k

theorem lookup_iff {l : Ledger} (distinct : l.active.Nodup) (k : Nat) (g : Loan) :
    l.loanOf k = some g ↔ g ∈ l.loans ∧ g.holder = k := by
  refine ⟨loanOf_some, ?_⟩
  rintro ⟨member, rfl⟩
  exact loanOf_unique distinct member

theorem Agrees.lookup {t : Loans} {l : Ledger} (ok : Agrees t l) (k : Nat) :
    t.values k = l.loanOf k := by
  cases found : l.loanOf k with
  | some g => exact (ok k g).mpr (loanOf_some found)
  | none =>
    cases value : t.values k with
    | none => rfl
    | some g => exact (loanOf_none found (mem_active.mpr ⟨g, (ok k g).mp value⟩)).elim

theorem values_remove_at (t : Loans) (h k : Nat) :
    (t.remove h).values k = if h = k then none else t.values k := by
  by_cases same : h = k
  · subst k
    simp [values_remove]
  · unfold Loans.remove
    cases t.values h <;> simp [Loans.edit, same]

theorem values_push (t : Loans) (x : Loan) (k : Nat) :
    (t.push x).values k = if x.holder = k then some (pruneCovered x) else t.values k := by
  change (if x.holder = k then some (pruneCovered x) else (t.remove x.holder).values k) = _
  rw [values_remove_at]
  split <;> rfl

/-- In each loop the current lookup for a still unvisited holder equals
    the original lookup. Thus even a step reading the evolving table
    (notably the join) can be specified one holder at a time. -/
theorem values_loop (step : Loans → Loan → Loans) (before : Nat → Option Loan)
    (after : Loan → Option Loan) (xs : List Loan) (t : Loans)
    (distinct : (xs.map Loan.holder).Nodup)
    (initial : ∀ x ∈ xs, t.values x.holder = before x.holder)
    (one : ∀ x ∈ xs, ∀ u : Loans, u.values x.holder = before x.holder →
      ∀ k, (step u x).values k = if x.holder = k then after x else u.values k)
    (k : Nat) :
    (xs.foldl step t).values k =
      (xs.find? (fun x => decide (x.holder = k))).elim (t.values k) after := by
  induction xs generalizing t with
  | nil => rfl
  | cons x xs ih =>
    obtain ⟨fresh, rest⟩ := List.nodup_cons.mp distinct
    have edit := one x (by simp) t (initial x (by simp))
    have untouched : ∀ y ∈ xs, (step t x).values y.holder = before y.holder := by
      intro y hy
      have ne : x.holder ≠ y.holder := fun eq => fresh (List.mem_map.mpr ⟨y, hy, eq.symm⟩)
      rw [edit, if_neg ne, initial y (by simp [hy])]
    rw [List.foldl_cons, ih _ rest untouched (fun y hy => one y (by simp [hy])), edit]
    by_cases same : x.holder = k
    · subst k
      have miss : xs.find? (fun y => decide (y.holder = x.holder)) = none := by
        apply List.find?_eq_none.mpr
        intro y hy eq
        exact fresh (List.mem_map.mpr ⟨y, hy, of_decide_eq_true eq⟩)
      simp [List.find?, miss]
    · simp [List.find?, same]

/-- The parameter loop starts from the empty table. Its repeated pushes
    are also the operation of Loans::extend. -/
def Loans.extend (t : Loans) (xs : List Loan) := xs.foldl Loans.push t

theorem Indexed.extend {t : Loans} (ok : Indexed t) (xs : List Loan) : Indexed (t.extend xs) :=
  indexed_fold _ (fun _ inv x => inv.push x) xs t ok

theorem agrees_entry {l : Ledger} (distinct : l.active.Nodup)
    (empty : ∀ x ∈ l.loans, x.parents = []) : Agrees (Loans.empty.extend l.loans) l := by
  intro k g
  unfold Loans.extend
  rw [values_loop Loans.push Loans.empty.values some l.loans Loans.empty distinct
    (fun _ _ => rfl) (by
      intro x member u _ j
      have fixed : pruneCovered x = x := by
        have nil := empty x member
        cases x
        simp_all [pruneCovered]
      rw [values_push, fixed]) k]
  change (l.loanOf k).elim none some = some g ↔ _
  rw [← lookup_iff distinct]
  cases l.loanOf k <;> rfl

/-- The raw loan at the common Op::Borrow and Op::SliceBorrow push. -/
def borrowInput (x : Loan) (rest : Path) (dst : Nat) (mutable : Bool) : Loan :=
  let resolved :=
    if mutable then resolvePlace x.holder x.sources x.parents rest
    else resolveSharedBorrow x.holder x.sources x.parents x.mutable rest
  ⟨dst, resolved.sources, mutable, resolved.parents⟩

theorem Agrees.borrow {t : Loans} {l : Ledger} (ok : Agrees t l) (h : Held)
    (rest : Path) (dst : Nat) (mutable : Bool) (cell : Cell) (fresh : dst ∉ l.active) :
    Agrees (t.push (borrowInput h.loan rest dst mutable)) (l.borrow h rest dst mutable cell) := by
  intro k g
  rw [values_push, borrow_loans, List.mem_cons]
  change (if dst = k then some (h.borrow rest dst mutable cell).loan else t.values k) = some g ↔ _
  by_cases eq : dst = k
  · subst k
    rw [if_pos rfl, Option.some.injEq]
    constructor
    · rintro rfl
      exact ⟨.inl rfl, rfl⟩
    · rintro ⟨same | member, key⟩
      · exact same.symm
      · exact (fresh (mem_active.mpr ⟨g, member, key⟩)).elim
  · rw [if_neg eq, ok]
    refine ⟨fun p => ⟨.inr p.1, p.2⟩, ?_⟩
    rintro ⟨rfl | member, key⟩
    · exact (eq key).elim
    · exact ⟨member, key⟩

/-- Whole locals are within one another exactly at equality. The ended
    key has already been removed. Enumerate the remaining live links to
    that local as the parent index would, skipping every other key. -/
def Loans.visitChild (old : Loan) (i : Nat) (t : Loans) (x : Loan) : Loans :=
  match t.values x.holder with
  | none => t
  | some child =>
    if child.parents.any (fun p => p.live old.holder) then
      (t.remove x.holder).push
        { child with parents :=
            if old.mutable || overlapsSources old.sources child.sources then
              retireParent child.parents old i
            else dropParent child.parents old.holder }
    else t

def Loans.finish (t : Loans) (xs : List Loan) (old : Loan) (i : Nat) :=
  xs.foldl (Loans.visitChild old i) (t.remove old.holder)

theorem Indexed.finish {t : Loans} (ok : Indexed t) (xs : List Loan) (old : Loan) (i : Nat) :
    Indexed (t.finish xs old i) := by
  apply indexed_fold _ _ _ _ (ok.remove old.holder)
  intro u inv x
  unfold Loans.visitChild
  split
  · exact inv
  · split
    · exact (inv.remove _).push _
    · exact inv

theorem outlive_loan (old : Loan) (i : Nat) (h : Held) :
    (h.outlive old i).loan = endChild old i h.loan := by
  unfold Held.outlive
  unfold endChild
  split <;> rfl

theorem mem_finish_iff {l : Ledger} {old g : Loan} {i : Nat} :
    g ∈ (l.finish old i).loans ↔
      ∃ x ∈ l.loans, x.holder ≠ old.holder ∧ endChild old i x = g := by
  constructor
  · intro member
    rcases mem_loans.mp member with ⟨h, hh, rfl⟩ | vacant
    · obtain ⟨y, hy, ne, rfl⟩ := finish_held hh
      exact ⟨y.loan, held_loan hy, ne, (outlive_loan _ _ _).symm⟩
    · obtain ⟨y, hy, ne, rfl⟩ := finish_vacant vacant
      exact ⟨y, vacant_loan hy, ne, rfl⟩
  · rintro ⟨x, member, ne, rfl⟩
    rcases mem_loans.mp member with ⟨h, hh, rfl⟩ | vacant
    · rw [← outlive_loan]
      exact held_loan (finish_keeps i hh ne)
    · exact vacant_loan (finish_leaves i vacant ne)

def afterEnd (old : Loan) (i : Nat) (x : Loan) : Option Loan :=
  if old.holder = x.holder then none else some (endChild old i x)

theorem Agrees.finish {t : Loans} {l : Ledger} (ok : Agrees t l) (distinct : l.active.Nodup)
    (old : Loan) (i : Nat) : Agrees (t.finish l.loans old i) (l.finish old i) := by
  intro k g
  have one : ∀ x ∈ l.loans, ∀ u : Loans,
      u.values x.holder = (t.remove old.holder).values x.holder →
      ∀ j, (Loans.visitChild old i u x).values j =
        if x.holder = j then afterEnd old i x else u.values j := by
    intro x member u read j
    rw [values_remove_at, (ok _ _).mpr ⟨member, rfl⟩] at read
    unfold Loans.visitChild afterEnd
    rw [read]
    by_cases eq : old.holder = x.holder
    · rw [if_pos eq] at read
      by_cases same : x.holder = j
      · subst j
        simpa [eq] using read
      · simp [eq, same]
    · rw [if_neg eq] at read
      simp only [if_neg eq, endChild]
      split
      · rw [values_push, values_remove_at]
        change (if x.holder = j then _ else _) = _
        split <;> rfl
      · by_cases same : x.holder = j
        · subst j
          simpa using read
        · simp [same]
  unfold Loans.finish
  rw [values_loop _ _ _ _ _ distinct (fun _ _ => rfl) one k, values_remove_at, ok.lookup]
  change (l.loanOf k).elim _ _ = some g ↔ _
  rw [mem_finish_iff]
  constructor
  · cases found : l.loanOf k with
    | none => simp
    | some x =>
      obtain ⟨member, key⟩ := loanOf_some found
      simp only [Option.elim, afterEnd]
      split
      · intro h; cases h
      · rename_i ne
        rintro h
        cases h
        exact ⟨⟨x, member, Ne.symm ne, rfl⟩, (endChild_same _ _ _).1.trans key⟩
  · rintro ⟨⟨x, member, ne, rfl⟩, rfl⟩
    rw [(endChild_same _ _ _).1, loanOf_unique distinct member]
    simp [afterEnd, Ne.symm ne]

/-- The loan just before the push in merge, projected to the fields
    of the fragment. Without a prior loan the sources are appended to
    themselves and normalized, and the parents are left alone. -/
def joinInput (prior : Option Loan) (r : Loan) (a b : List Nat) : Loan :=
  match prior with
  | none => { r with sources := normalizeSources (r.sources ++ r.sources) }
  | some p =>
    { p with
      sources := normalizeSources (p.sources ++ r.sources)
      parents := joinParents (vacuousParents p.parents r.parents a) p.sources
        (vacuousParents r.parents p.parents b) r.sources }

def Loans.mergeStep (a b : List Nat) (activeB : Loan → Bool) (t : Loans) (r : Loan) : Loans :=
  let prior := t.values r.holder
  if prior.isNone && !activeB r then t else t.push (joinInput prior r a b)

/-- Both states reach the join. Only the effects on loans are modeled.
    An inactive loan removed from the left could never enter its active
    set, so both active sets can be read from the incoming lists. -/
def Loans.merge (t : Loans) (a b : List Loan) (activeA activeB : Loan → Bool) : Loans :=
  let absent := a.filter (fun x =>
    !activeA x && (b.find? (fun y => decide (y.holder = x.holder))).all (fun y => !activeB y))
  let kept := absent.foldl (fun u x => u.remove x.holder) t
  let left := (a.filter activeA).map Loan.holder
  let right := (b.filter activeB).map Loan.holder
  b.foldl (Loans.mergeStep left right activeB) kept

theorem Indexed.merge {t : Loans} (ok : Indexed t) (a b : List Loan) (activeA activeB : Loan → Bool) :
    Indexed (t.merge a b activeA activeB) := by
  simp only [Loans.merge]
  apply indexed_fold
  · intro u inv x
    simp only [Loans.mergeStep]
    split
    · exact inv
    · exact inv.push _
  · exact indexed_fold _ (fun _ inv x => inv.remove x.holder) _ _ ok

/-- One lookup characterizes membership in the ledger's two-list join. -/
theorem merge_lookup {a b : Ledger} (da : a.active.Nodup) (db : b.active.Nodup)
    (k : Nat) (g : Loan) :
    mergeLoan (a.loanOf k) (b.loanOf k) a.active b.active = some g ↔
      g ∈ mergeLoans a.loans b.loans ∧ g.holder = k := by
  rw [mem_mergeLoans]
  constructor
  · intro result
    cases left : a.loanOf k with
    | some p =>
      obtain ⟨hp, key⟩ := loanOf_some left
      rw [left] at result
      obtain ⟨x, hx, holder⟩ := mergeLoan_kept_some p (b.loanOf k) a.active b.active
      rw [result] at hx
      cases hx
      exact ⟨.inl ⟨p, hp, by rw [key]; exact result⟩, holder.trans key⟩
    | none =>
      rw [left] at result
      cases right : b.loanOf k with
      | none => rw [right] at result; cases result
      | some r =>
        obtain ⟨hr, key⟩ := loanOf_some right
        rw [right] at result
        cases result
        exact ⟨.inr ⟨r, hr, key ▸ left, rfl⟩, key⟩
  · rintro ⟨(⟨p, hp, result⟩ | ⟨r, hr, missing, result⟩), rfl⟩
    · obtain ⟨x, hx, holder⟩ := mergeLoan_kept_some p (b.loanOf p.holder) a.active b.active
      rw [result] at hx
      cases hx
      rw [holder, loanOf_unique da hp]
      exact result
    · cases result
      change mergeLoan (a.loanOf r.holder) (b.loanOf r.holder) _ _ = _
      rw [missing, loanOf_unique db hr]
      rfl

/-- With whole local holders, loan_active returns true on each side.
    The absence pass removes nothing and the right loop skips nothing. -/
theorem Agrees.merge {t : Loans} {a b : Ledger} (ok : Agrees t a)
    (da : a.active.Nodup) (db : b.active.Nodup) {activeA activeB : Loan → Bool}
    (allA : ∀ x ∈ a.loans, activeA x = true) (allB : ∀ x ∈ b.loans, activeB x = true)
    (k : Nat) (g : Loan) :
    (t.merge a.loans b.loans activeA activeB).values k = some g ↔
      g ∈ mergeLoans a.loans b.loans ∧ g.holder = k := by
  let absentOnBoth := fun x : Loan =>
    !activeA x && (b.loanOf x.holder).all (fun y => !activeB y)
  have absent : a.loans.filter absentOnBoth = [] := by
    -- Inspect the first removal directly. List.filter_eq_nil_iff uses choice.
    cases eq : a.loans.filter absentOnBoth with
    | nil => rfl
    | cons x xs =>
      have hit : x ∈ a.loans.filter absentOnBoth := eq.symm ▸ List.Mem.head xs
      obtain ⟨member, inactive⟩ := List.mem_filter.mp hit
      simp [absentOnBoth, allA x member] at inactive
  unfold absentOnBoth Ledger.loanOf at absent
  let joined := fun r : Loan => mergeLoan (a.loanOf r.holder) (some r) a.active b.active
  have one : ∀ r ∈ b.loans, ∀ u : Loans, u.values r.holder = a.loanOf r.holder →
      ∀ j, (Loans.mergeStep a.active b.active activeB u r).values j =
        if r.holder = j then joined r else u.values j := by
    intro r hr u read j
    simp only [Loans.mergeStep, read, allB r hr, Bool.not_true, Bool.and_false,
      Bool.false_eq_true, if_false, values_push, joined]
    cases prior : a.loanOf r.holder with
    | none => rfl
    | some p =>
      have key := (loanOf_some prior).2
      change (if p.holder = j then _ else _) = _
      rw [key]
      rfl
  simp only [Loans.merge]
  rw [absent, List.foldl_nil, List.filter_eq_self.mpr allA, List.filter_eq_self.mpr allB]
  change (b.loans.foldl (Loans.mergeStep a.active b.active activeB) t).values k = some g ↔ _
  rw [values_loop _ _ _ _ _ db (fun r _ => ok.lookup r.holder) one k, ok.lookup,
    ← merge_lookup da db]
  change (b.loanOf k).elim _ joined = some g ↔ _
  cases right : b.loanOf k with
  | none => cases a.loanOf k <;> rfl
  | some r =>
    obtain ⟨_, rfl⟩ := loanOf_some right
    rfl

/-- A snapshot of the untaken map, including its two root indexes. Static
    says nothing about how it was built. In particular it does not imply
    that pushing its loans again leaves them unchanged. -/
def Ledger.snapshot (l : Ledger) : Loans :=
  let roots := fun only r =>
    let hs := (l.loans.filter (fun x => x.indexed r only)).map Loan.holder
    if hs.isEmpty then none else some hs
  ⟨l.loanOf, roots false, roots true⟩

theorem snapshot_agrees {l : Ledger} (d : l.active.Nodup) : Agrees l.snapshot l :=
  lookup_iff d

theorem snapshot_indexed {l : Ledger} (d : l.active.Nodup) : Indexed l.snapshot := by
  intro r k only
  have read : l.snapshot.forTarget r only =
      (l.loans.filter (fun x => x.indexed r only)).map Loan.holder := by
    let hs := (l.loans.filter (fun x => x.indexed r only)).map Loan.holder
    have eq : l.snapshot.forTarget r only =
        (if hs.isEmpty then none else some hs).getD [] := by cases only <;> rfl
    rw [eq]
    change _ = hs
    cases hs <;> rfl
  rw [read]
  change _ ↔ ∃ g, l.loanOf k = some g ∧ g.indexed r only = true
  simp only [List.mem_map, List.mem_filter, lookup_iff d]
  constructor
  · rintro ⟨x, ⟨hx, hit⟩, key⟩
    exact ⟨x, ⟨hx, key⟩, hit⟩
  · rintro ⟨x, ⟨hx, key⟩, hit⟩
    exact ⟨x, ⟨hx, hit⟩, key⟩

/-- Enumerate values in the order of the ledger's keys. Agreement
    guarantees each lookup succeeds, including for vacant holders. -/
theorem Agrees.enumerate {t : Loans} {l : Ledger} (ok : Agrees t l) :
    l.active.filterMap t.values = l.loans := by
  have loop : ∀ xs : List Loan, (∀ x ∈ xs, x ∈ l.loans) →
      (xs.map Loan.holder).filterMap t.values = xs := by
    intro xs
    induction xs with
    | nil => intros; rfl
    | cons x xs ih =>
      intro sub
      have read := (ok x.holder x).mpr ⟨sub x (by simp), rfl⟩
      simp [read, ih (fun y hy => sub y (by simp [hy]))]
  exact loop l.loans (fun _ member => member)

def Loans.borrow (t : Loans) (src : Nat) (rest : Path) (dst : Nat) (mutable : Bool) : Loans :=
  match t.values src with
  | none => t
  | some x => t.push (borrowInput x rest dst mutable)

def Loans.endLocal (t : Loans) (keys : List Nat) (h i : Nat) : Loans :=
  match t.values h with
  | none => t
  | some old => t.finish (keys.filterMap t.values) old i

def Loans.meet (t u : Loans) (left right : List Nat) : Loans :=
  t.merge (left.filterMap t.values) (right.filterMap u.values) (fun _ => true) (fun _ => true)

/-- The table steps alongside the ledger. Retain just the premises about
    keys that these steps need. The recorded run supplies them below. -/
inductive Along : Ledger → Loans → Prop
  | entry {l : Ledger} : l.active.Nodup → (∀ x ∈ l.loans, x.parents = []) →
      Along l (Loans.empty.extend l.loans)
  | borrow {l : Ledger} {t : Loans} (h : Held) (rest : Path) (dst : Nat) (mutable : Bool)
      (cell : Cell) : Along l t → h.loan ∈ l.loans → dst ∉ l.active →
      Along (l.borrow h rest dst mutable cell) (t.borrow h.holder.id rest dst mutable)
  | finish {l : Ledger} {t : Loans} (old : Loan) (i : Nat) :
      Along l t → l.active.Nodup → old ∈ l.loans →
      Along (l.finish old i) (t.endLocal l.active old.holder i)
  | joinLeft {a b : Ledger} {t : Loans} :
      Along a t → a.active.Nodup → Static b.loans b.maybeLive →
      Along (a.joinLeft b) (t.meet b.snapshot a.active b.active)
  | joinRight {a b : Ledger} {u : Loans} :
      Static a.loans a.maybeLive → Along b u → b.active.Nodup →
      Along (a.joinRight b) (a.snapshot.meet u a.active b.active)

theorem recorded_along {w : World} {m : Mem} {l : Ledger} (run : Recorded w m l) :
    ∃ t, Along l t := by
  induction run with
  | entry held distinct entry =>
    refine ⟨_, .entry (tracked_entry distinct).distinct ?_⟩
    intro x hx
    rcases mem_loans.mp hx with ⟨h, member, rfl⟩ | vacant
    · exact (entry h member).1
    · cases vacant
  | borrow h rest dst mutable cell run source _ fresh _ ih =>
    obtain ⟨_, prev⟩ := ih
    exact ⟨_, .borrow h rest dst mutable cell prev (source.elim held_loan vacant_loan)
      (recorded_put_fresh run fresh)⟩
  | finish old i run member ih =>
    obtain ⟨_, prev⟩ := ih
    exact ⟨_, .finish old i prev (recorded_distinct run) member⟩
  | joinLeft run other ih =>
    obtain ⟨_, prev⟩ := ih
    exact ⟨_, .joinLeft prev (recorded_distinct run) other⟩
  | joinRight other run ih =>
    obtain ⟨_, prev⟩ := ih
    exact ⟨_, .joinRight other prev (recorded_distinct run)⟩

theorem Along.sound {l : Ledger} {t : Loans} (steps : Along l t) : Indexed t ∧ Agrees t l := by
  induction steps with
  | entry distinct empty => exact ⟨indexed_empty.extend _, agrees_entry distinct empty⟩
  | borrow h rest dst mutable cell _ member fresh ih =>
    have read := (ih.2 h.holder.id h.loan).mpr ⟨member, rfl⟩
    simp only [Loans.borrow, read]
    exact ⟨ih.1.push _, ih.2.borrow h rest dst mutable cell fresh⟩
  | finish old i _ distinct member ih =>
    have read := (ih.2 old.holder old).mpr ⟨member, rfl⟩
    simp only [Loans.endLocal, read, ih.2.enumerate]
    exact ⟨ih.1.finish _ _ _, ih.2.finish distinct old i⟩
  | @joinLeft a b t _ da other ih =>
    rw [Loans.meet, ih.2.enumerate, (snapshot_agrees (l := b) other.distinct).enumerate]
    refine ⟨ih.1.merge _ _ _ _, ?_⟩
    intro k g
    rw [joinLeft_loans]
    exact ih.2.merge da other.distinct (fun _ _ => rfl) (fun _ _ => rfl) k g
  | @joinRight a b u other _ db ih =>
    have left := snapshot_agrees (l := a) other.distinct
    rw [Loans.meet, left.enumerate, ih.2.enumerate]
    refine ⟨(snapshot_indexed (l := a) other.distinct).merge _ _ _ _, ?_⟩
    intro k g
    rw [joinRight_loans_distinct other.distinct db]
    exact left.merge other.distinct db (fun _ _ => rfl) (fun _ _ => rfl) k g

theorem Along.admits {l : Ledger} {t : Loans} (steps : Along l t)
    (h : Holder) (rest : Path) (write : Bool)
    (scan : ∀ k ∈ t.candidates (h.place rest) write, ∀ g, t.values k = some g →
      refuses g (h.place rest) write = false) :
    ∀ g ∈ l.loans, refuses g (h.place rest) write = false :=
  indexed_ledger_admits steps.sound.1 l steps.sound.2 h rest write scan

end Vva.ReferentCut
