import ReferentCutJoins

/-!
# The loan states the kernel reaches

`Recorded` are the loan states reached from the loans of the parameters by
three steps: a borrow through a live holder, the end of a holder, and a
join of two paths, for a run that came by either of them. This file puts
the steps of `ReferentCutLinks` and `ReferentCutJoins` together.

A join asks a run of one path only. The state of the other path is
`Static`: its loans have their cuts, their live links name holders with a
loan, no two of them have one holder, and each holder is possibly live.
`Static` names no world, no memory and no cell, and the join reads that
path through its loans and its two sets of locals alone
(`joinLeft_reads`, `joinRight_reads`).

A ledger lists the references the run holds, each with its loan, and the
loans that hold no reference. A join makes the second kind. A holder with a
loan on one path only keeps that loan after the join, and on the other path
it holds nothing: `merge` pushes the loan again, and the ledger of a run
that came by the other path lists it as vacant, with no cell and no source.

- `held_merge_left`, `held_merge_right`: what a join leaves one reference
  of the path the run came by. It points where it pointed, it is `Sourced`,
  it has the link invariant under `joinedHistory`, and its live links name
  holders with a loan on one of the paths.
- `kept_meet_left`, `kept_meet_right`: the ledger after a join has all
  that `Kept` asks, for a run that came by either path, where the other
  path is `Static`.
- `recorded_static`: every reached state is `Static`, with no hypothesis on
  the memory. `recorded_join_left` and `recorded_join_right` are the join
  of two reached states, which the model had as its rule before.
- `joinLeft_widened_empty`, `joinRight_widened_empty`: a holder with no
  loan on the path the run came by holds no reference after the join.
- `joinLeft_loans`, `joinRight_loans`: both ledgers list the loans
  `mergeLoans` records.
- `recorded_tracked`: what the kernel's bookkeeping keeps in every reached
  state, with no memory (`Tracked`). No two loans have one holder, a live
  holder has a loan, a holder with a loan is possibly live, and a vacant
  holder is not live.
- `recorded_live_held`, `recorded_put_fresh`, `recorded_vacant_dead`: what
  the two liveness tests of a borrow give. A place that `access` admits
  goes through a holder that holds a reference, a destination that `put`
  admits holds no loan, and a vacant holder passes neither test.
- `recorded_kept`: every reached loan state has the link invariant for
  every held reference, under the history its links are read by.
- `Kept.real`: between two held references that history is the history of
  the path. A join widens the first as `vacuous_parents` reads a link: every
  reference counts as descending from the loan of a holder that has one
  after the join and had none on this path. Such a holder holds no
  reference (`Kept.empty`), so the widening says nothing of a loan that
  covers a cell.
- `recorded_access_untouched`, `recorded_write_unread`: the two access
  theorems for those states. They assume nothing about links, and their
  exception is a descent in the history of the path the run took.
- `root_filter`, `crossed_root`, `candidates_admit`: the kernel tests only
  the loans its root index lists for the roots of the place. A loan the
  test refuses is listed there, also where the refusal is by a storage the
  access crossed, so the premise of the two access theorems holds for
  every loan once it holds for those. No hypothesis.
-/

namespace Vva.ReferentCut

/-! ## The loans of a ledger -/

theorem mem_loans {l : Ledger} {x : Loan} :
    x ∈ l.loans ↔ (∃ g ∈ l.held, g.loan = x) ∨ x ∈ l.vacant := by
  unfold Ledger.loans
  rw [List.mem_append, List.mem_map]

theorem held_loan {l : Ledger} {g : Held} (held : g ∈ l.held) : g.loan ∈ l.loans :=
  mem_loans.mpr (Or.inl ⟨g, held, rfl⟩)

theorem vacant_loan {l : Ledger} {v : Loan} (vacant : v ∈ l.vacant) : v ∈ l.loans :=
  mem_loans.mpr (Or.inr vacant)

theorem mem_active {l : Ledger} {k : Nat} : k ∈ l.active ↔ ∃ x ∈ l.loans, x.holder = k := by
  unfold Ledger.active
  rw [List.mem_map]

theorem held_active {l : Ledger} {g : Held} (held : g ∈ l.held) : g.holder.id ∈ l.active :=
  mem_active.mpr ⟨g.loan, held_loan held, rfl⟩

theorem vacant_active {l : Ledger} {v : Loan} (vacant : v ∈ l.vacant) : v.holder ∈ l.active :=
  mem_active.mpr ⟨v, vacant_loan vacant, rfl⟩

/-- The loan a ledger has for a holder is one of its loans, of that holder. -/
theorem loanOf_some {l : Ledger} {k : Nat} {x : Loan} (found : l.loanOf k = some x) :
    x ∈ l.loans ∧ x.holder = k := by
  unfold Ledger.loanOf at found
  have holds : decide (x.holder = k) = true :=
    List.find?_some (p := fun loan : Loan => decide (loan.holder = k)) found
  exact ⟨List.mem_of_find?_eq_some found, of_decide_eq_true holds⟩

/-- A ledger with no loan for a holder lists it nowhere. -/
theorem loanOf_none {l : Ledger} {k : Nat} (missing : l.loanOf k = none) : k ∉ l.active := by
  intro active
  obtain ⟨x, hx, e⟩ := mem_active.mp active
  unfold Ledger.loanOf at missing
  exact List.find?_eq_none.mp missing x hx (decide_eq_true e)

/-! ## What every reached loan state has -/

/-- What every reached loan state has. -/
structure Kept (w : World) (m : Mem) (l : Ledger) : Prop where
  /-- Each held reference points to the cell that the source it came by
      names, and its loan has that source. -/
  named : ∀ g ∈ l.held, Names w m g.holder ∧ g.holder.source ∈ g.holder.sources
  /-- The cut of every source of every loan is the first shared
      dereference. -/
  cuts : ∀ x ∈ l.loans, ∀ s ∈ x.sources, WellCut s
  /-- The link invariant, under the history the links are read by. -/
  sound : ∀ g ∈ l.held, LinkSound w m l.anc g.holder
  /-- A live link names a holder that holds a loan. -/
  live : ∀ x ∈ l.loans, ∀ p ∈ x.parents, p.retired = none → p.holder ∈ l.active
  /-- A held reference descends from a live loan only of a holder that holds
      one: no reference is taken to descend from a loan its holder will
      record later. -/
  current : ∀ g ∈ l.held, ∀ k, l.anc g.holder.id k none → k ∈ l.active
  /-- The holder of a vacant loan holds no reference. -/
  empty : ∀ g ∈ l.held, ∀ v ∈ l.vacant, g.holder.id ≠ v.holder
  /-- Between held references the history the links are read by is the
      history of the path the run took. What a join adds to the first
      speaks of holders that hold no reference. -/
  real : ∀ g ∈ l.held, ∀ k ∈ l.held, l.anc g.holder.id k.holder.id none →
    l.path g.holder.id k.holder.id none

/-- A held reference came by a source of its loan, and each source has its
    cut. -/
theorem Kept.sourced {w : World} {m : Mem} {l : Ledger} (kept : Kept w m l) {g : Held}
    (held : g ∈ l.held) : g.holder.Sourced :=
  ⟨(kept.named g held).2, kept.cuts g.loan (held_loan held)⟩

/-- What `Static` says of the loans, for the loans of a ledger: `cuts` and
    `live` of `Kept`. Every step keeps the two with no memory, no cell and
    no history, so the state of a path has them whether or not a run of
    this memory reaches it. -/
structure Linked (l : Ledger) : Prop where
  /-- The cut of every source of every loan is the first shared
      dereference. -/
  cuts : ∀ x ∈ l.loans, ∀ s ∈ x.sources, WellCut s
  /-- A live link names a holder that holds a loan. -/
  live : ∀ x ∈ l.loans, ∀ p ∈ x.parents, p.retired = none → p.holder ∈ l.active

theorem Kept.linked {w : World} {m : Mem} {l : Ledger} (kept : Kept w m l) : Linked l :=
  ⟨kept.cuts, kept.live⟩

/-! ## Entry -/

/-- At entry each loan has one source with its cut and no links. -/
theorem linked_entry {held : List Held} {anc : Ancestry}
    (unlinked : ∀ g ∈ held, g.holder.links = [] ∧ WellCut g.holder.source ∧
      g.holder.sources = [g.holder.source]) :
    Linked { held := held, anc := anc } := by
  refine ⟨?_, ?_⟩
  · intro x hx s hs
    cases mem_loans.mp hx with
    | inl listed =>
        obtain ⟨g, hg, e⟩ := listed
        obtain ⟨_, cut, single⟩ := unlinked g hg
        rw [← e] at hs
        have member : s ∈ g.holder.sources := hs
        rw [single] at member
        simp only [List.mem_singleton] at member
        rw [member]
        exact cut
    | inr vacant =>
        have none : x ∈ ([] : List Loan) := vacant
        cases none
  · intro x hx p inside
    cases mem_loans.mp hx with
    | inl listed =>
        obtain ⟨g, hg, e⟩ := listed
        rw [← e] at inside
        have member : p ∈ g.holder.links := inside
        rw [(unlinked g hg).1] at member
        cases member
    | inr vacant =>
        have none : x ∈ ([] : List Loan) := vacant
        cases none

theorem kept_entry {w : World} {m : Mem} {held : List Held}
    (unlinked : ∀ g ∈ held, g.holder.links = [] ∧ Names w m g.holder ∧ WellCut g.holder.source ∧
      g.holder.sources = [g.holder.source]) :
    Kept w m
      { held := held, anc := fun child holder retired => child = holder ∧ retired = none } := by
  have links :=
    linked_entry (held := held)
      (anc := fun child holder retired => child = holder ∧ retired = none)
      (fun g hg => ⟨(unlinked g hg).1, (unlinked g hg).2.2.1, (unlinked g hg).2.2.2⟩)
  refine ⟨?_, links.cuts, ?_, links.live, ?_, ?_, ?_⟩
  · intro g hg
    obtain ⟨_, names, _, single⟩ := unlinked g hg
    refine ⟨names, ?_⟩
    rw [single]
    exact List.Mem.head _
  · intro g hg
    refine ⟨⟨rfl, rfl⟩, ?_⟩
    intro p inside
    rw [(unlinked g hg).1] at inside
    cases inside
  · intro g hg k descends
    have same : g.holder.id = k := descends.1
    rw [← same]
    exact held_active hg
  · intro g _ v vacant
    have none : v ∈ ([] : List Loan) := vacant
    cases none
  · intro g _ k _ descends
    exact descends

/-! ## A borrow -/

theorem borrow_loans (l : Ledger) (h : Held) (rest : Path) (dst : Nat) (mutable : Bool)
    (cell : Cell) :
    (l.borrow h rest dst mutable cell).loans = (h.borrow rest dst mutable cell).loan :: l.loans :=
  rfl

theorem borrow_active (l : Ledger) (h : Held) (rest : Path) (dst : Nat) (mutable : Bool)
    (cell : Cell) : (l.borrow h rest dst mutable cell).active = dst :: l.active :=
  rfl

/-- A borrow through a holder with a loan, whether or not the run holds a
    reference in it. The new loan has the end of every path of the walk,
    each with its cut, and its live links name that holder or a holder a
    live link of its loan names. -/
theorem linked_borrow {l : Ledger} (links : Linked l) {h : Held} (source : h.loan ∈ l.loans)
    (rest : Path) (dst : Nat) (mutable : Bool) (cell : Cell) :
    Linked (l.borrow h rest dst mutable cell) := by
  have grows : ∀ k, k ∈ l.active → k ∈ (l.borrow h rest dst mutable cell).active := by
    intro k active
    rw [borrow_active]
    exact List.Mem.tail _ active
  have through : h.holder.id ∈ l.active := mem_active.mpr ⟨h.loan, source, rfl⟩
  refine ⟨?_, ?_⟩
  · intro x hx
    rw [borrow_loans] at hx
    cases hx with
    | head =>
        intro s inside
        have member : s ∈ (h.holder.reborrow h.mutable rest dst mutable cell).sources := inside
        have same :
            (h.holder.reborrow h.mutable rest dst mutable cell).sources =
              (h.holder.place rest).sources :=
          borrowLoan_sources h.holder.id h.holder.sources h.holder.links h.mutable rest dst mutable
        rw [same] at member
        exact
          ((resolvePlace_wellCut h.holder.id h.holder.links (links.cuts h.loan source) rest).1 s
            member).1
    | tail _ later => exact links.cuts x later
  · intro x hx p inside live
    rw [borrow_loans] at hx
    cases hx with
    | head =>
        have member : p ∈ (h.holder.reborrow h.mutable rest dst mutable cell).links := inside
        cases reborrow_from member with
        | inl own =>
            rw [own.1]
            exact grows _ through
        | inr other =>
            cases other with
            | inl footprint =>
                rw [footprint.2.1] at live
                cases live
            | inr inherited =>
                obtain ⟨q, hq, holder, retired⟩ := inherited
                rw [← holder]
                exact grows _ (links.live h.loan source q hq (retired.trans live))
    | tail _ later => exact grows _ (links.live x later p inside live)

theorem kept_borrow {w : World} {m : Mem} (unique : Unique w m) (lent : Lent w m) {l : Ledger}
    (kept : Kept w m l) {h : Held} (hHeld : h ∈ l.held) {rest : Path} {dst : Nat}
    (mutable : Bool) {cell : Cell} (fresh : dst ∉ l.active)
    (named : den w m h.holder.source.root (h.holder.source.path ++ rest) = some cell) :
    Kept w m (l.borrow h rest dst mutable cell) := by
  have hNames := (kept.named h hHeld).1
  have hSourced := kept.sourced hHeld
  have newSourced := reborrow_sourced hSourced h.mutable rest dst mutable cell
  have apart : ∀ g ∈ l.held, g.holder.id ≠ dst := by
    intro g hg same
    exact fresh (same ▸ held_active hg)
  have grows : ∀ k, k ∈ l.active → k ∈ (l.borrow h rest dst mutable cell).active := by
    intro k active
    rw [borrow_active]
    exact List.Mem.tail _ active
  have links := linked_borrow kept.linked (held_loan hHeld) rest dst mutable cell
  refine ⟨?_, links.cuts, ?_, links.live, ?_, ?_, ?_⟩
  · intro g hg
    have listed : g ∈ h.borrow rest dst mutable cell :: l.held := hg
    cases listed with
    | head => exact ⟨reborrow_names hSourced h.mutable dst mutable named, newSourced.held⟩
    | tail _ later => exact kept.named g later
  · intro g hg
    have listed : g ∈ h.borrow rest dst mutable cell :: l.held := hg
    cases listed with
    | head =>
        exact reborrow_linkSound unique lent (kept.sound h hHeld) hNames hSourced h.mutable dst
          mutable named
    | tail _ later => exact borrow_frame h.holder.id (apart g later) (kept.sound g later)
  · intro g hg k descends
    have listed : g ∈ h.borrow rest dst mutable cell :: l.held := hg
    cases listed with
    | head =>
        have unfolded : borrowedHistory l.anc dst h.holder.id dst k none := descends
        unfold borrowedHistory at unfolded
        rw [if_pos rfl] at unfolded
        cases unfolded with
        | inl own =>
            rw [own.1, borrow_active]
            exact List.Mem.head _
        | inr through => exact grows _ (kept.current h hHeld k through)
    | tail _ later =>
        have unfolded : borrowedHistory l.anc dst h.holder.id g.holder.id k none := descends
        unfold borrowedHistory at unfolded
        rw [if_neg (apart g later)] at unfolded
        exact grows _ (kept.current g later k unfolded)
  · intro g hg v vacant
    have listed : g ∈ h.borrow rest dst mutable cell :: l.held := hg
    have before : v ∈ l.vacant := vacant
    cases listed with
    | head =>
        intro same
        have named : dst = v.holder := same
        exact fresh (named ▸ vacant_active before)
    | tail _ later => exact kept.empty g later v before
  · intro g hg k hk descends
    have listed : g ∈ h.borrow rest dst mutable cell :: l.held := hg
    have other : k ∈ h.borrow rest dst mutable cell :: l.held := hk
    show borrowedHistory l.path dst h.holder.id g.holder.id k.holder.id none
    cases listed with
    | head =>
        have unfolded : borrowedHistory l.anc dst h.holder.id dst k.holder.id none := descends
        unfold borrowedHistory at unfolded
        rw [if_pos rfl] at unfolded
        show borrowedHistory l.path dst h.holder.id dst k.holder.id none
        unfold borrowedHistory
        rw [if_pos rfl]
        cases unfolded with
        | inl own => exact Or.inl own
        | inr through =>
            cases other with
            | head => exact Or.inl ⟨rfl, rfl⟩
            | tail _ earlier => exact Or.inr (kept.real h hHeld k earlier through)
    | tail _ later =>
        have unfolded : borrowedHistory l.anc dst h.holder.id g.holder.id k.holder.id none :=
          descends
        unfold borrowedHistory at unfolded
        rw [if_neg (apart g later)] at unfolded
        unfold borrowedHistory
        rw [if_neg (apart g later)]
        cases other with
        | head => exact (fresh (kept.current g later dst unfolded)).elim
        | tail _ earlier => exact kept.real g later k earlier unfolded

/-! ## The end of a loan -/

theorem finish_held {l : Ledger} {old : Loan} {instruction : Nat} {x : Held}
    (inside : x ∈ (l.finish old instruction).held) :
    ∃ g ∈ l.held, g.holder.id ≠ old.holder ∧ x = g.outlive old instruction := by
  have listed :
      x ∈ (l.held.filter (fun g => decide (g.holder.id ≠ old.holder))).map
        (Held.outlive old instruction) := inside
  obtain ⟨g, hg, e⟩ := List.mem_map.mp listed
  obtain ⟨held, apart⟩ := List.mem_filter.mp hg
  exact ⟨g, held, of_decide_eq_true apart, e.symm⟩

theorem finish_vacant {l : Ledger} {old : Loan} {instruction : Nat} {x : Loan}
    (inside : x ∈ (l.finish old instruction).vacant) :
    ∃ v ∈ l.vacant, v.holder ≠ old.holder ∧ x = endChild old instruction v := by
  have listed :
      x ∈ (l.vacant.filter (fun v => decide (v.holder ≠ old.holder))).map
        (endChild old instruction) := inside
  obtain ⟨v, hv, e⟩ := List.mem_map.mp listed
  obtain ⟨vacant, apart⟩ := List.mem_filter.mp hv
  exact ⟨v, vacant, of_decide_eq_true apart, e.symm⟩

theorem finish_keeps {l : Ledger} {old : Loan} (instruction : Nat) {g : Held}
    (held : g ∈ l.held) (apart : g.holder.id ≠ old.holder) :
    g.outlive old instruction ∈ (l.finish old instruction).held := by
  show g.outlive old instruction ∈
    (l.held.filter (fun g => decide (g.holder.id ≠ old.holder))).map
      (Held.outlive old instruction)
  exact List.mem_map.mpr ⟨g, List.mem_filter.mpr ⟨held, decide_eq_true apart⟩, rfl⟩

theorem finish_leaves {l : Ledger} {old : Loan} (instruction : Nat) {v : Loan}
    (vacant : v ∈ l.vacant) (apart : v.holder ≠ old.holder) :
    endChild old instruction v ∈ (l.finish old instruction).vacant := by
  show endChild old instruction v ∈
    (l.vacant.filter (fun v => decide (v.holder ≠ old.holder))).map (endChild old instruction)
  exact List.mem_map.mpr ⟨v, List.mem_filter.mpr ⟨vacant, decide_eq_true apart⟩, rfl⟩

/-- `remove_place` changes the links of a loan that outlives the ended one,
    and nothing else of it. -/
theorem endChild_same (old : Loan) (instruction : Nat) (child : Loan) :
    (endChild old instruction child).holder = child.holder ∧
      (endChild old instruction child).sources = child.sources := by
  unfold endChild
  split <;> exact ⟨rfl, rfl⟩

/-- A loan after the end of another is a loan from before it, of another
    holder, with the links `remove_place` leaves. -/
theorem finish_loans {l : Ledger} {old : Loan} {instruction : Nat} {x : Loan}
    (inside : x ∈ (l.finish old instruction).loans) :
    ∃ y ∈ l.loans, y.holder ≠ old.holder ∧ x.holder = y.holder ∧ x.sources = y.sources ∧
      x.parents = (endChild old instruction y).parents := by
  cases mem_loans.mp inside with
  | inl listed =>
      obtain ⟨z, hz, e⟩ := listed
      obtain ⟨g, hg, apart, shape⟩ := finish_held hz
      rw [← e, shape]
      exact ⟨g.loan, held_loan hg, apart, rfl, rfl, rfl⟩
  | inr vacant =>
      obtain ⟨v, hv, apart, shape⟩ := finish_vacant vacant
      rw [shape]
      exact ⟨v, vacant_loan hv, apart, (endChild_same old instruction v).1,
        (endChild_same old instruction v).2, rfl⟩

/-- A holder of another loan still holds it. -/
theorem finish_active {l : Ledger} {old : Loan} (instruction : Nat) {k : Nat}
    (active : k ∈ l.active) (apart : k ≠ old.holder) : k ∈ (l.finish old instruction).active := by
  obtain ⟨x, hx, e⟩ := mem_active.mp active
  cases mem_loans.mp hx with
  | inl listed =>
      obtain ⟨g, hg, same⟩ := listed
      have named : g.holder.id = k := by
        rw [← e, ← same]
        rfl
      rw [← named]
      exact held_active (g := g.outlive old instruction)
        (finish_keeps instruction hg (named ▸ apart))
  | inr vacant =>
      have stays := finish_leaves instruction vacant (e ▸ apart)
      rw [← e, ← (endChild_same old instruction x).1]
      exact vacant_active stays

/-- The end of a holder. A loan that outlives it keeps its sources, and a
    live link it keeps names another holder, which still has its loan: the
    links to the ended one are retired or dropped. -/
theorem linked_finish {l : Ledger} (links : Linked l) (old : Loan) (instruction : Nat) :
    Linked (l.finish old instruction) := by
  refine ⟨?_, ?_⟩
  · intro x hx s hs
    obtain ⟨y, hy, _, _, sources, _⟩ := finish_loans hx
    rw [sources] at hs
    exact links.cuts y hy s hs
  · intro x hx p inside live
    obtain ⟨y, hy, _, _, _, parents⟩ := finish_loans hx
    rw [parents] at inside
    cases endChild_links inside with
    | inl stays =>
        have active := links.live y hy p stays.1 live
        have apart : p.holder ≠ old.holder := by
          intro same
          have alive : p.live old.holder = true := by
            show (p.retired.isNone && decide (p.holder = old.holder)) = true
            rw [live, same]
            simp
          rw [alive] at stays
          cases stays.2
        exact finish_active instruction active apart
    | inr retired =>
        obtain ⟨q, _, _, e'⟩ := retired
        rw [e'] at live
        cases live

theorem kept_finish {w : World} {m : Mem} {l : Ledger} (kept : Kept w m l) (old : Loan)
    (instruction : Nat) : Kept w m (l.finish old instruction) := by
  have links := linked_finish kept.linked old instruction
  refine ⟨?_, links.cuts, ?_, links.live, ?_, ?_, ?_⟩
  · intro x hx
    obtain ⟨g, hg, _, e⟩ := finish_held hx
    rw [e]
    exact kept.named g hg
  · intro x hx
    obtain ⟨g, hg, apart, e⟩ := finish_held hx
    rw [e]
    exact outlive_linkSound (old := old) instruction apart (kept.sound g hg)
  · intro x hx y descends
    obtain ⟨g, hg, _, e⟩ := finish_held hx
    rw [e] at descends
    have unfolded :
        endedHistory l.anc old.holder (old.record instruction) g.holder.id y none := descends
    unfold endedHistory at unfolded
    by_cases same : y = old.holder
    · rw [if_pos same] at unfolded
      cases unfolded
    · rw [if_neg same] at unfolded
      exact finish_active instruction (kept.current g hg y unfolded) same
  · intro x hx z hz
    obtain ⟨g, hg, _, e⟩ := finish_held hx
    obtain ⟨v, hv, _, shape⟩ := finish_vacant hz
    rw [e, shape, (endChild_same old instruction v).1]
    exact kept.empty g hg v hv
  · intro x hx z hz descends
    obtain ⟨g, hg, _, e⟩ := finish_held hx
    obtain ⟨k, hk, apart, shape⟩ := finish_held hz
    rw [e, shape] at descends
    rw [e, shape]
    have unfolded :
        endedHistory l.anc old.holder (old.record instruction) g.holder.id k.holder.id none :=
      descends
    unfold endedHistory at unfolded
    rw [if_neg apart] at unfolded
    show endedHistory l.path old.holder (old.record instruction) g.holder.id k.holder.id none
    unfold endedHistory
    rw [if_neg apart]
    exact kept.real g hg k hk unfolded

/-! ## What `merge` leaves one holder -/

/-- The history of a path into a join has what the path's history had. -/
theorem linkSound_joined {w : World} {m : Mem} {anc : Ancestry} {h : Holder}
    (vacant : Nat → Prop) (links : LinkSound w m anc h) :
    LinkSound w m (joinedHistory anc vacant) h :=
  ⟨Or.inl links.self, fun p inside excuses owned permits =>
    Or.inl (links.proven p inside excuses owned permits)⟩

/-- A loan of the kept state is a loan after the join, of the same holder. -/
theorem mergeLoan_kept_some (l : Loan) (other : Option Loan) (activeLeft activeRight : List Nat) :
    ∃ x, mergeLoan (some l) other activeLeft activeRight = some x ∧ x.holder = l.holder := by
  cases other with
  | none => exact ⟨l, rfl, rfl⟩
  | some r => exact ⟨joinLoan l r activeLeft activeRight, rfl, rfl⟩

/-- A loan of the other state is a loan after the join. Its holder is the
    holder of the loan the kept state has, where it has one. -/
theorem mergeLoan_other_some (kept : Option Loan) (r : Loan) (activeLeft activeRight : List Nat) :
    ∃ x, mergeLoan kept (some r) activeLeft activeRight = some x ∧
      (∀ l, kept = some l → x.holder = l.holder) ∧ (kept = none → x.holder = r.holder) := by
  cases kept with
  | none =>
      exact ⟨_, rfl, fun l same => (by cases same), fun _ => rfl⟩
  | some l =>
      exact ⟨joinLoan l r activeLeft activeRight, rfl,
        fun l' same => (by cases same; rfl), fun same => (by cases same)⟩

/-- The other path's loan pushed again has the sources it had. -/
theorem pushed_sources {r : Loan} (cuts : ∀ t ∈ r.sources, WellCut t) {s : SourceBound} :
    s ∈ (pruneCovered { r with sources := normalizeSources (r.sources ++ r.sources) }).sources ↔
      s ∈ r.sources := by
  have unfolded :
      (pruneCovered { r with sources := normalizeSources (r.sources ++ r.sources) }).sources =
        normalizeSources (r.sources ++ r.sources) := rfl
  rw [unfolded]
  constructor
  · intro inside
    cases List.mem_append.mp (normalizeSources_sub _ inside) with
    | inl first => exact first
    | inr second => exact second
  · intro inside
    have member : s ∈ r.sources ++ r.sources := List.mem_append.mpr (Or.inl inside)
    obtain ⟨t, ht, root, path⟩ := normalizeSources_keeps _ member
    have listed : t ∈ r.sources := by
      cases List.mem_append.mp (normalizeSources_sub _ ht) with
      | inl first => exact first
      | inr second => exact second
    have same : t = s := wellCut_eq (cuts t listed) (cuts s inside) root path
    rw [← same]
    exact ht

/-- What `merge` leaves one holder, whatever the two paths hold for it: each
    source has its cut, and a live link names a holder with a loan on one of
    the paths. -/
theorem mergeLoan_kept {left right : Option Loan} {activeLeft activeRight : List Nat} {x : Loan}
    (merged : mergeLoan left right activeLeft activeRight = some x)
    (cutsLeft : ∀ l, left = some l → ∀ t ∈ l.sources, WellCut t)
    (cutsRight : ∀ r, right = some r → ∀ t ∈ r.sources, WellCut t)
    (liveLeft : ∀ l, left = some l → ∀ p ∈ l.parents, p.retired = none →
      p.holder ∈ activeLeft)
    (liveRight : ∀ r, right = some r → ∀ p ∈ r.parents, p.retired = none →
      p.holder ∈ activeRight) :
    (∀ s ∈ x.sources, WellCut s) ∧
      ∀ p ∈ x.parents, p.retired = none → p.holder ∈ activeLeft ∨ p.holder ∈ activeRight := by
  cases left with
  | none =>
      cases right with
      | none => cases merged
      | some r =>
          have shape :
              pruneCovered { r with sources := normalizeSources (r.sources ++ r.sources) } = x :=
            Option.some.inj merged
          rw [← shape]
          refine ⟨?_, ?_⟩
          · intro s inside
            exact cutsRight r rfl s ((pushed_sources (cutsRight r rfl)).mp inside)
          · intro p inside live
            exact Or.inr (liveRight r rfl p (List.mem_filter.mp inside).1 live)
  | some l =>
      cases right with
      | none =>
          have shape : l = x := Option.some.inj merged
          rw [← shape]
          exact ⟨cutsLeft l rfl, fun p inside live => Or.inl (liveLeft l rfl p inside live)⟩
      | some r =>
          have shape : joinLoan l r activeLeft activeRight = x := Option.some.inj merged
          rw [← shape]
          refine ⟨?_, ?_⟩
          · intro s inside
            cases (joinLoan_sources (cutsLeft l rfl) (cutsRight r rfl)).mp inside with
            | inl mine => exact cutsLeft l rfl s mine
            | inr theirs => exact cutsRight r rfl s theirs
          · intro p inside live
            exact joinLoan_live (liveLeft l rfl) (liveRight r rfl) inside live

/-- The reference keeps its holder, whatever loan the join leaves it. -/
theorem joined_id (g : Held) (merged : Option Loan) :
    (g.joined merged).holder.id = g.holder.id := by
  cases merged <;> rfl

/-- The loan of a reference after a join is the loan `merge` leaves its
    holder. -/
theorem joined_loan (g : Held) {merged : Loan} (holder : merged.holder = g.holder.id) :
    (g.joined (some merged)).loan = merged := by
  show
    ({ holder := g.holder.id
       sources := merged.sources
       mutable := merged.mutable
       parents := merged.parents } : Loan) = merged
  rw [← holder]

/-- What a join leaves a reference of the kept state, whether or not the
    other path holds a loan for its holder. It points where it pointed and
    came by the source it came by; its loan has that source, and every
    source has its cut; it has the link invariant under the history of its
    path into the join; and its live links name holders with a loan on one
    of the paths. -/
theorem held_merge_left {w : World} {m : Mem} (unique : Unique w m) (lent : Lent w m)
    {anc : Ancestry} {g : Held} {right : Option Loan} {activeLeft activeRight : List Nat}
    (cuts : ∀ r, right = some r → ∀ t ∈ r.sources, WellCut t)
    (liveRight : ∀ r, right = some r → ∀ p ∈ r.parents, p.retired = none →
      p.holder ∈ activeRight)
    (liveLeft : ∀ p ∈ g.holder.links, p.retired = none → p.holder ∈ activeLeft)
    (names : Names w m g.holder) (sourced : g.holder.Sourced)
    (links : LinkSound w m anc g.holder) :
    Names w m (g.joined (mergeLoan (some g.loan) right activeLeft activeRight)).holder ∧
      (g.joined (mergeLoan (some g.loan) right activeLeft activeRight)).holder.Sourced ∧
      LinkSound w m (joinedHistory anc (fun k => k ∉ activeLeft ∧ k ∈ activeRight))
        (g.joined (mergeLoan (some g.loan) right activeLeft activeRight)).holder ∧
      ∀ p ∈ (g.joined (mergeLoan (some g.loan) right activeLeft activeRight)).holder.links,
        p.retired = none → p.holder ∈ activeLeft ∨ p.holder ∈ activeRight := by
  cases right with
  | none =>
      exact ⟨names, sourced, linkSound_joined _ links,
        fun p inside live => Or.inl (liveLeft p inside live)⟩
  | some r =>
      exact ⟨names, joined_sourced_left g.mutable activeLeft activeRight sourced (cuts r rfl),
        joined_holder_left unique lent g.mutable (cuts r rfl) (liveRight r rfl) names sourced
          links,
        fun p inside live =>
          joinLoan_live (left := g.loan) (right := r) liveLeft (liveRight r rfl) inside live⟩

/-- The same for a reference of the other state. Where the kept state has
    no loan for its holder, `merge` pushes its loan again: the same sources,
    and the links `prune_covered` keeps. -/
theorem held_merge_right {w : World} {m : Mem} (unique : Unique w m) (lent : Lent w m)
    {anc : Ancestry} {g : Held} {left : Option Loan} {activeLeft activeRight : List Nat}
    (holder : ∀ l, left = some l → l.holder = g.holder.id)
    (cuts : ∀ l, left = some l → ∀ t ∈ l.sources, WellCut t)
    (liveLeft : ∀ l, left = some l → ∀ p ∈ l.parents, p.retired = none →
      p.holder ∈ activeLeft)
    (liveRight : ∀ p ∈ g.holder.links, p.retired = none → p.holder ∈ activeRight)
    (names : Names w m g.holder) (sourced : g.holder.Sourced)
    (links : LinkSound w m anc g.holder) :
    Names w m (g.joined (mergeLoan left (some g.loan) activeLeft activeRight)).holder ∧
      (g.joined (mergeLoan left (some g.loan) activeLeft activeRight)).holder.Sourced ∧
      LinkSound w m (joinedHistory anc (fun k => k ∉ activeRight ∧ k ∈ activeLeft))
        (g.joined (mergeLoan left (some g.loan) activeLeft activeRight)).holder ∧
      ∀ p ∈ (g.joined (mergeLoan left (some g.loan) activeLeft activeRight)).holder.links,
        p.retired = none → p.holder ∈ activeLeft ∨ p.holder ∈ activeRight := by
  cases left with
  | none =>
      refine ⟨names, ⟨?_, ?_⟩, ⟨Or.inl links.self, ?_⟩, ?_⟩
      · exact (pushed_sources (r := g.loan) sourced.cuts).mpr sourced.held
      · intro s inside
        exact sourced.cuts s ((pushed_sources (r := g.loan) sourced.cuts).mp inside)
      · intro p inside excuses owned permits
        exact Or.inl (links.proven p (List.mem_filter.mp inside).1 excuses owned permits)
      · intro p inside live
        exact Or.inr (liveRight p (List.mem_filter.mp inside).1 live)
  | some l =>
      exact ⟨names, joined_sourced_right g.mutable activeLeft activeRight sourced (cuts l rfl),
        joined_holder_right unique lent g.mutable (holder l rfl) (cuts l rfl) (liveLeft l rfl)
          names sourced links,
        fun p inside live =>
          joinLoan_live (left := l) (right := g.loan) (liveLeft l rfl) liveRight inside live⟩

/-! ## The ledger after a join, for a run that came by the kept state -/

theorem joinLeft_held {a b : Ledger} {x : Held} (inside : x ∈ (a.joinLeft b).held) :
    ∃ g ∈ a.held,
      x = g.joined (mergeLoan (some g.loan) (b.loanOf g.holder.id) a.active b.active) := by
  have listed :
      x ∈ a.held.map (fun g =>
        g.joined (mergeLoan (some g.loan) (b.loanOf g.holder.id) a.active b.active)) := inside
  obtain ⟨g, hg, e⟩ := List.mem_map.mp listed
  exact ⟨g, hg, e.symm⟩

theorem joinLeft_keeps {a b : Ledger} {g : Held} (held : g ∈ a.held) :
    g.joined (mergeLoan (some g.loan) (b.loanOf g.holder.id) a.active b.active) ∈
      (a.joinLeft b).held := by
  show _ ∈ a.held.map (fun g =>
    g.joined (mergeLoan (some g.loan) (b.loanOf g.holder.id) a.active b.active))
  exact List.mem_map.mpr ⟨g, held, rfl⟩

/-- A holder with no loan on the path the run came by holds no reference
    after the join. The run holds the references of its path, and a ledger
    lists a loan for every reference. These are the holders whose loans
    `joinedHistory` counts every reference as descending from. -/
theorem joinLeft_widened_empty {a b : Ledger} {k : Nat} (missing : k ∉ a.active) :
    ∀ g ∈ (a.joinLeft b).held, g.holder.id ≠ k := by
  intro g hg same
  obtain ⟨x, hx, e⟩ := joinLeft_held hg
  rw [e, joined_id] at same
  exact missing (same ▸ held_active hx)

/-- A vacant loan after the join was vacant on this path, or is a loan of
    the other path whose holder had none here. -/
theorem joinLeft_vacant {a b : Ledger} {x : Loan} (inside : x ∈ (a.joinLeft b).vacant) :
    (∃ v ∈ a.vacant, mergeLoan (some v) (b.loanOf v.holder) a.active b.active = some x) ∨
      ∃ r ∈ b.loans, a.loanOf r.holder = none ∧
        mergeLoan none (some r) a.active b.active = some x := by
  have listed :
      x ∈
        a.vacant.filterMap (fun v => mergeLoan (some v) (b.loanOf v.holder) a.active b.active) ++
          (b.loans.filter (fun r => (a.loanOf r.holder).isNone)).filterMap
            (fun r => mergeLoan none (some r) a.active b.active) := inside
  cases List.mem_append.mp listed with
  | inl mine =>
      obtain ⟨v, hv, e⟩ := List.mem_filterMap.mp mine
      exact Or.inl ⟨v, hv, e⟩
  | inr theirs =>
      obtain ⟨r, hr, e⟩ := List.mem_filterMap.mp theirs
      obtain ⟨member, missing⟩ := List.mem_filter.mp hr
      exact Or.inr ⟨r, member, Option.isNone_iff_eq_none.mp missing, e⟩

theorem joinLeft_leaves_left {a b : Ledger} {v x : Loan} (vacant : v ∈ a.vacant)
    (merged : mergeLoan (some v) (b.loanOf v.holder) a.active b.active = some x) :
    x ∈ (a.joinLeft b).vacant := by
  show x ∈
    a.vacant.filterMap (fun v => mergeLoan (some v) (b.loanOf v.holder) a.active b.active) ++
      (b.loans.filter (fun r => (a.loanOf r.holder).isNone)).filterMap
        (fun r => mergeLoan none (some r) a.active b.active)
  exact List.mem_append.mpr (Or.inl (List.mem_filterMap.mpr ⟨v, vacant, merged⟩))

theorem joinLeft_leaves_right {a b : Ledger} {r x : Loan} (inside : r ∈ b.loans)
    (missing : a.loanOf r.holder = none)
    (merged : mergeLoan none (some r) a.active b.active = some x) :
    x ∈ (a.joinLeft b).vacant := by
  show x ∈
    a.vacant.filterMap (fun v => mergeLoan (some v) (b.loanOf v.holder) a.active b.active) ++
      (b.loans.filter (fun r => (a.loanOf r.holder).isNone)).filterMap
        (fun r => mergeLoan none (some r) a.active b.active)
  refine List.mem_append.mpr (Or.inr (List.mem_filterMap.mpr ⟨r, ?_, merged⟩))
  exact List.mem_filter.mpr ⟨inside, Option.isNone_iff_eq_none.mpr missing⟩

/-- Every loan after the join is what `merge` leaves one holder of the loans
    the two paths have. -/
theorem joinLeft_loans_from {a b : Ledger} {x : Loan} (inside : x ∈ (a.joinLeft b).loans) :
    ∃ left right, mergeLoan left right a.active b.active = some x ∧
      (∀ l, left = some l → l ∈ a.loans) ∧ (∀ r, right = some r → r ∈ b.loans) := by
  cases mem_loans.mp inside with
  | inl listed =>
      obtain ⟨y, hy, e⟩ := listed
      obtain ⟨g, hg, shape⟩ := joinLeft_held hy
      obtain ⟨merged, hm, holder⟩ :=
        mergeLoan_kept_some g.loan (b.loanOf g.holder.id) a.active b.active
      refine ⟨some g.loan, b.loanOf g.holder.id, ?_, ?_, ?_⟩
      · rw [← e, shape, hm, joined_loan g holder]
      · intro l same
        cases same
        exact held_loan hg
      · intro r found
        exact (loanOf_some found).1
  | inr vacant =>
      cases joinLeft_vacant vacant with
      | inl mine =>
          obtain ⟨v, hv, hm⟩ := mine
          refine ⟨some v, b.loanOf v.holder, hm, ?_, fun r found => (loanOf_some found).1⟩
          intro l same
          cases same
          exact vacant_loan hv
      | inr theirs =>
          obtain ⟨r, hr, _, hm⟩ := theirs
          refine ⟨none, some r, hm, fun l same => (by cases same), ?_⟩
          intro r' same
          cases same
          exact hr

/-- A holder with a loan on the kept path has one after the join. -/
theorem joinLeft_active_left {a b : Ledger} {k : Nat} (active : k ∈ a.active) :
    k ∈ (a.joinLeft b).active := by
  obtain ⟨x, hx, e⟩ := mem_active.mp active
  cases mem_loans.mp hx with
  | inl listed =>
      obtain ⟨g, hg, same⟩ := listed
      have named : g.holder.id = k := by
        rw [← e, ← same]
        rfl
      rw [← named, ← joined_id g (mergeLoan (some g.loan) (b.loanOf g.holder.id) a.active b.active)]
      exact held_active (joinLeft_keeps hg)
  | inr vacant =>
      obtain ⟨y, hy, holder⟩ := mergeLoan_kept_some x (b.loanOf x.holder) a.active b.active
      rw [← e, ← holder]
      exact vacant_active (joinLeft_leaves_left vacant hy)

/-- So has a holder with a loan on the other path. -/
theorem joinLeft_active_right {a b : Ledger} {k : Nat} (active : k ∈ b.active) :
    k ∈ (a.joinLeft b).active := by
  obtain ⟨r, hr, e⟩ := mem_active.mp active
  cases found : a.loanOf r.holder with
  | some l =>
      obtain ⟨member, holder⟩ := loanOf_some found
      exact joinLeft_active_left (mem_active.mpr ⟨l, member, holder.trans e⟩)
  | none =>
      rw [← e]
      exact vacant_active
        (v := pruneCovered { r with sources := normalizeSources (r.sources ++ r.sources) })
        (joinLeft_leaves_right hr found rfl)

/-- What a join leaves the loans, where the path the run did not come by
    is `Static`. Each loan after it is what `merge` leaves one holder of
    the loans of the two paths: its sources are sources of those, and a
    live link of it names a holder with a loan on one of the paths, which
    has one after the join. -/
theorem linked_meet_left {a b : Ledger} (linksA : Linked a)
    (staticB : Static b.loans b.maybeLive) : Linked (a.joinLeft b) := by
  have loans :=
    fun (x : Loan) (hx : x ∈ (a.joinLeft b).loans) =>
      match joinLeft_loans_from hx with
      | ⟨_, _, merged, fromA, fromB⟩ =>
          mergeLoan_kept merged (fun l same => linksA.cuts l (fromA l same))
            (fun r same => staticB.cuts r (fromB r same))
            (fun l same => linksA.live l (fromA l same))
            (fun r same => staticB.linked r (fromB r same))
  refine ⟨fun x hx => (loans x hx).1, ?_⟩
  intro x hx p inside live
  cases (loans x hx).2 p inside live with
  | inl mine => exact joinLeft_active_left mine
  | inr theirs => exact joinLeft_active_right theirs

/-- The ledger after a join keeps what `Kept` asks, for a run that came by
    the path whose state `merge` keeps. The references are those of that
    path, the invariant holds under its history into the join, and the
    history of the path is the one it had. Of the other path it takes
    `Static` and no run: its loans have their cuts, and their live links
    name holders with a loan there. Nothing is asked of this memory on
    that path. -/
theorem kept_meet_left {w : World} {m : Mem} (unique : Unique w m) (lent : Lent w m)
    {a b : Ledger} (keptA : Kept w m a) (staticB : Static b.loans b.maybeLive) :
    Kept w m (a.joinLeft b) := by
  have each :=
    fun (g : Held) (hg : g ∈ a.held) =>
      held_merge_left (anc := a.anc) (g := g) (right := b.loanOf g.holder.id)
        (activeLeft := a.active) (activeRight := b.active) unique lent
        (fun r found => staticB.cuts r (loanOf_some found).1)
        (fun r found => staticB.linked r (loanOf_some found).1)
        (keptA.live g.loan (held_loan hg)) (keptA.named g hg).1 (keptA.sourced hg)
        (keptA.sound g hg)
  have links := linked_meet_left keptA.linked staticB
  refine ⟨?_, links.cuts, ?_, links.live, ?_, ?_, ?_⟩
  · intro x hx
    obtain ⟨g, hg, e⟩ := joinLeft_held hx
    rw [e]
    exact ⟨(each g hg).1, (each g hg).2.1.held⟩
  · intro x hx
    obtain ⟨g, hg, e⟩ := joinLeft_held hx
    rw [e]
    exact (each g hg).2.2.1
  · intro x hx k descends
    obtain ⟨g, hg, e⟩ := joinLeft_held hx
    rw [e, joined_id] at descends
    have unfolded :
        a.anc g.holder.id k none ∨
          ((none : Option RetiredLoan) = none ∧ k ∉ a.active ∧ k ∈ b.active) := descends
    cases unfolded with
    | inl real => exact joinLeft_active_left (keptA.current g hg k real)
    | inr vacant => exact joinLeft_active_right vacant.2.2
  · intro x hx v vacant
    obtain ⟨g, hg, e⟩ := joinLeft_held hx
    rw [e, joined_id]
    cases joinLeft_vacant vacant with
    | inl mine =>
        obtain ⟨u, hu, hm⟩ := mine
        obtain ⟨y, hy, holder⟩ := mergeLoan_kept_some u (b.loanOf u.holder) a.active b.active
        have same : y = v := Option.some.inj (hy.symm.trans hm)
        rw [← same, holder]
        exact keptA.empty g hg u hu
    | inr theirs =>
        obtain ⟨r, _, missing, hm⟩ := theirs
        have shape :
            pruneCovered { r with sources := normalizeSources (r.sources ++ r.sources) } = v :=
          Option.some.inj hm
        rw [← shape]
        intro same
        have named : g.holder.id = r.holder := same
        exact loanOf_none missing (named ▸ held_active hg)
  · intro x hx y hy descends
    obtain ⟨g, hg, e⟩ := joinLeft_held hx
    obtain ⟨k, hk, shape⟩ := joinLeft_held hy
    rw [e, shape, joined_id, joined_id] at descends
    rw [e, shape, joined_id, joined_id]
    have unfolded :
        a.anc g.holder.id k.holder.id none ∨
          ((none : Option RetiredLoan) = none ∧ k.holder.id ∉ a.active ∧ k.holder.id ∈ b.active) :=
      descends
    cases unfolded with
    | inl real => exact keptA.real g hg k hk real
    | inr vacant => exact (vacant.2.1 (held_active hk)).elim

/-! ## The ledger after a join, for a run that came by the other state -/

theorem joinRight_held {a b : Ledger} {x : Held} (inside : x ∈ (a.joinRight b).held) :
    ∃ g ∈ b.held,
      x = g.joined (mergeLoan (a.loanOf g.holder.id) (some g.loan) a.active b.active) := by
  have listed :
      x ∈ b.held.map (fun g =>
        g.joined (mergeLoan (a.loanOf g.holder.id) (some g.loan) a.active b.active)) := inside
  obtain ⟨g, hg, e⟩ := List.mem_map.mp listed
  exact ⟨g, hg, e.symm⟩

theorem joinRight_keeps {a b : Ledger} {g : Held} (held : g ∈ b.held) :
    g.joined (mergeLoan (a.loanOf g.holder.id) (some g.loan) a.active b.active) ∈
      (a.joinRight b).held := by
  show _ ∈ b.held.map (fun g =>
    g.joined (mergeLoan (a.loanOf g.holder.id) (some g.loan) a.active b.active))
  exact List.mem_map.mpr ⟨g, held, rfl⟩

/-- The same for a run that came by the other path. -/
theorem joinRight_widened_empty {a b : Ledger} {k : Nat} (missing : k ∉ b.active) :
    ∀ g ∈ (a.joinRight b).held, g.holder.id ≠ k := by
  intro g hg same
  obtain ⟨x, hx, e⟩ := joinRight_held hg
  rw [e, joined_id] at same
  exact missing (same ▸ held_active hx)

/-- A vacant loan after the join is a loan of the kept path whose holder
    holds no reference on this one, or was vacant on this path where the
    kept path has no loan for its holder. -/
theorem joinRight_vacant {a b : Ledger} {x : Loan} (inside : x ∈ (a.joinRight b).vacant) :
    (∃ l ∈ a.loans, (∀ g ∈ b.held, g.holder.id ≠ l.holder) ∧
        mergeLoan (some l) (b.loanOf l.holder) a.active b.active = some x) ∨
      ∃ v ∈ b.vacant, a.loanOf v.holder = none ∧
        mergeLoan none (some v) a.active b.active = some x := by
  have listed :
      x ∈
        (a.loans.filter
            (fun l => !b.held.any (fun g => decide (g.holder.id = l.holder)))).filterMap
            (fun l => mergeLoan (some l) (b.loanOf l.holder) a.active b.active) ++
          (b.vacant.filter (fun v => (a.loanOf v.holder).isNone)).filterMap
            (fun v => mergeLoan none (some v) a.active b.active) := inside
  cases List.mem_append.mp listed with
  | inl mine =>
      obtain ⟨l, hl, e⟩ := List.mem_filterMap.mp mine
      obtain ⟨member, quiet⟩ := List.mem_filter.mp hl
      refine Or.inl ⟨l, member, ?_, e⟩
      intro g hg same
      have loud : b.held.any (fun g => decide (g.holder.id = l.holder)) = true :=
        List.any_eq_true.mpr ⟨g, hg, decide_eq_true same⟩
      rw [loud] at quiet
      cases quiet
  | inr theirs =>
      obtain ⟨v, hv, e⟩ := List.mem_filterMap.mp theirs
      obtain ⟨member, missing⟩ := List.mem_filter.mp hv
      exact Or.inr ⟨v, member, Option.isNone_iff_eq_none.mp missing, e⟩

theorem joinRight_leaves_left {a b : Ledger} {l x : Loan} (inside : l ∈ a.loans)
    (quiet : ∀ g ∈ b.held, g.holder.id ≠ l.holder)
    (merged : mergeLoan (some l) (b.loanOf l.holder) a.active b.active = some x) :
    x ∈ (a.joinRight b).vacant := by
  show x ∈
    (a.loans.filter
        (fun l => !b.held.any (fun g => decide (g.holder.id = l.holder)))).filterMap
        (fun l => mergeLoan (some l) (b.loanOf l.holder) a.active b.active) ++
      (b.vacant.filter (fun v => (a.loanOf v.holder).isNone)).filterMap
        (fun v => mergeLoan none (some v) a.active b.active)
  refine List.mem_append.mpr (Or.inl (List.mem_filterMap.mpr ⟨l, ?_, merged⟩))
  refine List.mem_filter.mpr ⟨inside, ?_⟩
  cases refers : b.held.any (fun g => decide (g.holder.id = l.holder)) with
  | false => rfl
  | true =>
      obtain ⟨g, hg, same⟩ := List.any_eq_true.mp refers
      exact (quiet g hg (of_decide_eq_true same)).elim

theorem joinRight_leaves_right {a b : Ledger} {v x : Loan} (vacant : v ∈ b.vacant)
    (missing : a.loanOf v.holder = none)
    (merged : mergeLoan none (some v) a.active b.active = some x) :
    x ∈ (a.joinRight b).vacant := by
  show x ∈
    (a.loans.filter
        (fun l => !b.held.any (fun g => decide (g.holder.id = l.holder)))).filterMap
        (fun l => mergeLoan (some l) (b.loanOf l.holder) a.active b.active) ++
      (b.vacant.filter (fun v => (a.loanOf v.holder).isNone)).filterMap
        (fun v => mergeLoan none (some v) a.active b.active)
  refine List.mem_append.mpr (Or.inr (List.mem_filterMap.mpr ⟨v, ?_, merged⟩))
  exact List.mem_filter.mpr ⟨vacant, Option.isNone_iff_eq_none.mpr missing⟩

theorem joinRight_loans_from {a b : Ledger} {x : Loan} (inside : x ∈ (a.joinRight b).loans) :
    ∃ left right, mergeLoan left right a.active b.active = some x ∧
      (∀ l, left = some l → l ∈ a.loans) ∧ (∀ r, right = some r → r ∈ b.loans) := by
  cases mem_loans.mp inside with
  | inl listed =>
      obtain ⟨y, hy, e⟩ := listed
      obtain ⟨g, hg, shape⟩ := joinRight_held hy
      obtain ⟨merged, hm, kept, pushed⟩ :=
        mergeLoan_other_some (a.loanOf g.holder.id) g.loan a.active b.active
      have holder : merged.holder = g.holder.id := by
        cases found : a.loanOf g.holder.id with
        | none => exact pushed found
        | some l => exact (kept l found).trans (loanOf_some found).2
      refine ⟨a.loanOf g.holder.id, some g.loan, ?_, ?_, ?_⟩
      · rw [← e, shape, hm, joined_loan g holder]
      · intro l found
        exact (loanOf_some found).1
      · intro r same
        cases same
        exact held_loan hg
  | inr vacant =>
      cases joinRight_vacant vacant with
      | inl mine =>
          obtain ⟨l, hl, _, hm⟩ := mine
          refine ⟨some l, b.loanOf l.holder, hm, ?_, fun r found => (loanOf_some found).1⟩
          intro l' same
          cases same
          exact hl
      | inr theirs =>
          obtain ⟨v, hv, _, hm⟩ := theirs
          refine ⟨none, some v, hm, fun l same => (by cases same), ?_⟩
          intro r same
          cases same
          exact vacant_loan hv

theorem joinRight_active_left {a b : Ledger} {k : Nat} (active : k ∈ a.active) :
    k ∈ (a.joinRight b).active := by
  obtain ⟨l, hl, e⟩ := mem_active.mp active
  by_cases refers : b.held.any (fun g => decide (g.holder.id = l.holder)) = true
  · obtain ⟨g, hg, same⟩ := List.any_eq_true.mp refers
    have named : g.holder.id = k := (of_decide_eq_true same).trans e
    rw [← named, ← joined_id g (mergeLoan (a.loanOf g.holder.id) (some g.loan) a.active b.active)]
    exact held_active (joinRight_keeps hg)
  · obtain ⟨y, hy, holder⟩ := mergeLoan_kept_some l (b.loanOf l.holder) a.active b.active
    have quiet : ∀ g ∈ b.held, g.holder.id ≠ l.holder := by
      intro g hg same
      exact refers (List.any_eq_true.mpr ⟨g, hg, decide_eq_true same⟩)
    rw [← e, ← holder]
    exact vacant_active (joinRight_leaves_left hl quiet hy)

theorem joinRight_active_right {a b : Ledger} {k : Nat} (active : k ∈ b.active) :
    k ∈ (a.joinRight b).active := by
  obtain ⟨x, hx, e⟩ := mem_active.mp active
  cases mem_loans.mp hx with
  | inl listed =>
      obtain ⟨g, hg, same⟩ := listed
      have named : g.holder.id = k := by
        rw [← e, ← same]
        rfl
      rw [← named, ← joined_id g (mergeLoan (a.loanOf g.holder.id) (some g.loan) a.active b.active)]
      exact held_active (joinRight_keeps hg)
  | inr vacant =>
      cases found : a.loanOf x.holder with
      | some l =>
          obtain ⟨member, holder⟩ := loanOf_some found
          exact joinRight_active_left (mem_active.mpr ⟨l, member, holder.trans e⟩)
      | none =>
          rw [← e]
          exact vacant_active
            (v := pruneCovered { x with sources := normalizeSources (x.sources ++ x.sources) })
            (joinRight_leaves_right vacant found rfl)

/-- The same for a run that came by the other path, where the state `merge`
    keeps is `Static`. -/
theorem linked_meet_right {a b : Ledger} (staticA : Static a.loans a.maybeLive)
    (linksB : Linked b) : Linked (a.joinRight b) := by
  have loans :=
    fun (x : Loan) (hx : x ∈ (a.joinRight b).loans) =>
      match joinRight_loans_from hx with
      | ⟨_, _, merged, fromA, fromB⟩ =>
          mergeLoan_kept merged (fun l same => staticA.cuts l (fromA l same))
            (fun r same => linksB.cuts r (fromB r same))
            (fun l same => staticA.linked l (fromA l same))
            (fun r same => linksB.live r (fromB r same))
  refine ⟨fun x hx => (loans x hx).1, ?_⟩
  intro x hx p inside live
  cases (loans x hx).2 p inside live with
  | inl mine => exact joinRight_active_left mine
  | inr theirs => exact joinRight_active_right theirs

/-- The ledger after a join keeps what `Kept` asks for a run that came by
    the other path too. The state `merge` keeps is then the path the run
    did not come by, and `Static` is all that is asked of it. -/
theorem kept_meet_right {w : World} {m : Mem} (unique : Unique w m) (lent : Lent w m)
    {a b : Ledger} (staticA : Static a.loans a.maybeLive) (keptB : Kept w m b) :
    Kept w m (a.joinRight b) := by
  have each :=
    fun (g : Held) (hg : g ∈ b.held) =>
      held_merge_right (anc := b.anc) (g := g) (left := a.loanOf g.holder.id)
        (activeLeft := a.active) (activeRight := b.active) unique lent
        (fun l found => (loanOf_some found).2)
        (fun l found => staticA.cuts l (loanOf_some found).1)
        (fun l found => staticA.linked l (loanOf_some found).1)
        (keptB.live g.loan (held_loan hg)) (keptB.named g hg).1 (keptB.sourced hg)
        (keptB.sound g hg)
  have links := linked_meet_right staticA keptB.linked
  refine ⟨?_, links.cuts, ?_, links.live, ?_, ?_, ?_⟩
  · intro x hx
    obtain ⟨g, hg, e⟩ := joinRight_held hx
    rw [e]
    exact ⟨(each g hg).1, (each g hg).2.1.held⟩
  · intro x hx
    obtain ⟨g, hg, e⟩ := joinRight_held hx
    rw [e]
    exact (each g hg).2.2.1
  · intro x hx k descends
    obtain ⟨g, hg, e⟩ := joinRight_held hx
    rw [e, joined_id] at descends
    have unfolded :
        b.anc g.holder.id k none ∨
          ((none : Option RetiredLoan) = none ∧ k ∉ b.active ∧ k ∈ a.active) := descends
    cases unfolded with
    | inl real => exact joinRight_active_right (keptB.current g hg k real)
    | inr vacant => exact joinRight_active_left vacant.2.2
  · intro x hx v vacant
    obtain ⟨g, hg, e⟩ := joinRight_held hx
    rw [e, joined_id]
    cases joinRight_vacant vacant with
    | inl mine =>
        obtain ⟨l, _, quiet, hm⟩ := mine
        obtain ⟨y, hy, holder⟩ := mergeLoan_kept_some l (b.loanOf l.holder) a.active b.active
        have same : y = v := Option.some.inj (hy.symm.trans hm)
        rw [← same, holder]
        exact quiet g hg
    | inr theirs =>
        obtain ⟨u, hu, _, hm⟩ := theirs
        have shape :
            pruneCovered { u with sources := normalizeSources (u.sources ++ u.sources) } = v :=
          Option.some.inj hm
        rw [← shape]
        exact keptB.empty g hg u hu
  · intro x hx y hy descends
    obtain ⟨g, hg, e⟩ := joinRight_held hx
    obtain ⟨k, hk, shape⟩ := joinRight_held hy
    rw [e, shape, joined_id, joined_id] at descends
    rw [e, shape, joined_id, joined_id]
    have unfolded :
        b.anc g.holder.id k.holder.id none ∨
          ((none : Option RetiredLoan) = none ∧ k.holder.id ∉ b.active ∧ k.holder.id ∈ a.active) :=
      descends
    cases unfolded with
    | inl real => exact keptB.real g hg k hk real
    | inr vacant => exact (vacant.2.1 (held_active hk)).elim

/-! ## The ledger lists the loans `merge` records -/

/-- Among loans of distinct holders, the loan found for a holder is the one
    that has it. -/
theorem find_unique :
    ∀ (loans : List Loan), (loans.map (fun loan => loan.holder)).Nodup → ∀ {x : Loan},
      x ∈ loans → loans.find? (fun loan => decide (loan.holder = x.holder)) = some x
  | [], _, _, inside => by cases inside
  | y :: rest, distinct, x, inside => by
      have parts :
          y.holder ∉ rest.map (fun loan => loan.holder) ∧
            (rest.map (fun loan => loan.holder)).Nodup := List.nodup_cons.mp distinct
      cases inside with
      | head => simp [List.find?]
      | tail _ later =>
          have differs : ¬ y.holder = x.holder := by
            intro same
            exact parts.1 (same ▸ List.mem_map.mpr ⟨x, later, rfl⟩)
          have step :
              (y :: rest).find? (fun loan => decide (loan.holder = x.holder)) =
                rest.find? (fun loan => decide (loan.holder = x.holder)) := by
            simp [List.find?, differs]
          rw [step]
          exact find_unique rest parts.2 later

/-- Where no two loans of a ledger have one holder, as in the kernel's map,
    the loan it has for the holder of one of them is that loan. -/
theorem loanOf_unique {l : Ledger} (distinct : l.active.Nodup) {x : Loan} (inside : x ∈ l.loans) :
    l.loanOf x.holder = some x :=
  find_unique l.loans distinct inside

/-- A loan `merge` records is what it leaves a loan of the kept state, or a
    loan of the other state pushed again. -/
theorem mem_mergeLoans {a b : Ledger} {x : Loan} :
    x ∈ mergeLoans a.loans b.loans ↔
      (∃ l ∈ a.loans, mergeLoan (some l) (b.loanOf l.holder) a.active b.active = some x) ∨
        ∃ r ∈ b.loans, a.loanOf r.holder = none ∧
          mergeLoan none (some r) a.active b.active = some x := by
  unfold mergeLoans
  rw [List.mem_append, List.mem_filterMap, List.mem_filterMap]
  constructor
  · intro inside
    cases inside with
    | inl mine => exact Or.inl mine
    | inr theirs =>
        obtain ⟨r, hr, e⟩ := theirs
        obtain ⟨member, missing⟩ := List.mem_filter.mp hr
        exact Or.inr ⟨r, member, Option.isNone_iff_eq_none.mp missing, e⟩
  · intro inside
    cases inside with
    | inl mine => exact Or.inl mine
    | inr theirs =>
        obtain ⟨r, hr, missing, e⟩ := theirs
        exact Or.inr
          ⟨r, List.mem_filter.mpr ⟨hr, Option.isNone_iff_eq_none.mpr missing⟩, e⟩

/-- For a run that came by the kept state, the ledger after the join lists
    the loans `merge` records, in its order. -/
theorem joinLeft_loans (a b : Ledger) : (a.joinLeft b).loans = mergeLoans a.loans b.loans := by
  have each :
      (fun g : Held =>
          mergeLoan (some g.loan) (b.loanOf g.holder.id) a.active b.active) =
        some ∘ fun g : Held =>
          (g.joined (mergeLoan (some g.loan) (b.loanOf g.holder.id) a.active b.active)).loan := by
    funext g
    obtain ⟨merged, hm, holder⟩ :=
      mergeLoan_kept_some g.loan (b.loanOf g.holder.id) a.active b.active
    show mergeLoan (some g.loan) (b.loanOf g.holder.id) a.active b.active =
      some (g.joined (mergeLoan (some g.loan) (b.loanOf g.holder.id) a.active b.active)).loan
    rw [hm, joined_loan g holder]
  have held :
      (a.held.map Held.loan).filterMap
          (fun l => mergeLoan (some l) (b.loanOf l.holder) a.active b.active) =
        (a.joinLeft b).held.map Held.loan := by
    show _ =
      (a.held.map (fun g =>
        g.joined (mergeLoan (some g.loan) (b.loanOf g.holder.id) a.active b.active))).map
        Held.loan
    rw [List.filterMap_map, List.map_map]
    show
      a.held.filterMap
          (fun g : Held => mergeLoan (some g.loan) (b.loanOf g.holder.id) a.active b.active) =
        a.held.map (fun g : Held =>
          (g.joined (mergeLoan (some g.loan) (b.loanOf g.holder.id) a.active b.active)).loan)
    rw [each, List.filterMap_eq_map]
  show (a.joinLeft b).held.map Held.loan ++ (a.joinLeft b).vacant =
    (a.held.map Held.loan ++ a.vacant).filterMap
        (fun l => mergeLoan (some l) (b.loanOf l.holder) a.active b.active) ++
      (b.loans.filter (fun r => (a.loanOf r.holder).isNone)).filterMap
        (fun r => mergeLoan none (some r) a.active b.active)
  rw [List.filterMap_append, held, List.append_assoc]
  rfl

/-- For a run that came by the other state the ledger lists the same loans,
    where each state has one loan for a holder. `joinRight_loans` is this
    for a `Static` state and a reached one, which have it. -/
theorem joinRight_loans_distinct {a b : Ledger} (distinctA : a.active.Nodup)
    (distinctB : b.active.Nodup) {x : Loan} :
    x ∈ (a.joinRight b).loans ↔ x ∈ mergeLoans a.loans b.loans := by
  rw [mem_mergeLoans]
  constructor
  · intro inside
    cases mem_loans.mp inside with
    | inl listed =>
        obtain ⟨y, hy, e⟩ := listed
        obtain ⟨g, hg, shape⟩ := joinRight_held hy
        obtain ⟨merged, hm, kept, pushed⟩ :=
          mergeLoan_other_some (a.loanOf g.holder.id) g.loan a.active b.active
        have theirs : b.loanOf g.holder.id = some g.loan :=
          loanOf_unique distinctB (held_loan hg)
        cases found : a.loanOf g.holder.id with
        | none =>
            have same : x = merged := by
              rw [← e, shape, hm, joined_loan g (pushed found)]
            refine Or.inr ⟨g.loan, held_loan hg, found, ?_⟩
            rw [same, ← hm, found]
        | some l =>
            obtain ⟨member, named⟩ := loanOf_some found
            have same : x = merged := by
              rw [← e, shape, hm, joined_loan g ((kept l found).trans named)]
            refine Or.inl ⟨l, member, ?_⟩
            rw [named, theirs, same, ← hm, found]
    | inr vacant =>
        cases joinRight_vacant vacant with
        | inl mine =>
            obtain ⟨l, hl, _, hm⟩ := mine
            exact Or.inl ⟨l, hl, hm⟩
        | inr theirs =>
            obtain ⟨v, hv, missing, hm⟩ := theirs
            exact Or.inr ⟨v, vacant_loan hv, missing, hm⟩
  · intro inside
    cases inside with
    | inl mine =>
        obtain ⟨l, hl, hm⟩ := mine
        by_cases refers : ∃ g ∈ b.held, g.holder.id = l.holder
        · obtain ⟨g, hg, named⟩ := refers
          have theirs : b.loanOf l.holder = some g.loan := by
            rw [← named]
            exact loanOf_unique distinctB (held_loan hg)
          have ours : a.loanOf g.holder.id = some l := by
            rw [named]
            exact loanOf_unique distinctA hl
          rw [theirs] at hm
          have entry := joinRight_keeps (a := a) hg
          rw [ours, hm] at entry
          have holder : x.holder = g.holder.id := by
            have shape : joinLoan l g.loan a.active b.active = x := Option.some.inj hm
            rw [← shape]
            exact named.symm
          exact mem_loans.mpr (Or.inl ⟨_, entry, joined_loan g holder⟩)
        · have quiet : ∀ g ∈ b.held, g.holder.id ≠ l.holder :=
            fun g hg same => refers ⟨g, hg, same⟩
          exact vacant_loan (joinRight_leaves_left hl quiet hm)
    | inr theirs =>
        obtain ⟨r, hr, missing, hm⟩ := theirs
        cases mem_loans.mp hr with
        | inl listed =>
            obtain ⟨g, hg, same⟩ := listed
            rw [← same] at missing hm
            have ours : a.loanOf g.holder.id = none := missing
            have entry := joinRight_keeps (a := a) hg
            rw [ours, hm] at entry
            have holder : x.holder = g.holder.id := by
              have shape :
                  pruneCovered
                      { g.loan with
                        sources := normalizeSources (g.loan.sources ++ g.loan.sources) } = x :=
                Option.some.inj hm
              rw [← shape]
              rfl
            exact mem_loans.mpr (Or.inl ⟨_, entry, joined_loan g holder⟩)
        | inr vacant => exact vacant_loan (joinRight_leaves_right vacant missing hm)

/-! ## Distinct holders and liveness -/

/-- The holders with a loan: those that hold a reference, then the vacant
    ones. -/
theorem active_eq (l : Ledger) :
    l.active = l.held.map (fun g => g.holder.id) ++ l.vacant.map (fun v => v.holder) := by
  unfold Ledger.active Ledger.loans
  rw [List.map_append, List.map_map]
  rfl

/-- The holders of what a pass over some loans leaves, where it leaves each
    of them a loan of a known holder. -/
theorem filterMap_holders {α : Type} (f : α → Option Loan) (g : α → Nat) :
    ∀ (xs : List α), (∀ x ∈ xs, ∃ y, f x = some y ∧ y.holder = g x) →
      (xs.filterMap f).map (fun loan => loan.holder) = xs.map g
  | [], _ => rfl
  | x :: rest, each => by
      obtain ⟨y, hy, holder⟩ := each x (List.Mem.head _)
      rw [List.filterMap_cons_some hy, List.map_cons, List.map_cons, holder,
        filterMap_holders f g rest (fun z hz => each z (List.Mem.tail _ hz))]

/-- Two lists with no repeat and no common member have none together. -/
theorem nodup_append {α : Type} {xs ys : List α} (left : xs.Nodup) (right : ys.Nodup)
    (apart : ∀ x ∈ xs, ∀ y ∈ ys, x ≠ y) : (xs ++ ys).Nodup :=
  List.pairwise_append.mpr ⟨left, right, apart⟩

/-- What the kernel's own bookkeeping keeps of a ledger. It speaks of no
    memory and of no link. -/
structure Tracked (l : Ledger) : Prop where
  /-- One loan for a holder, as the kernel's map by holder has. -/
  distinct : l.active.Nodup
  /-- A live holder has a loan. -/
  alive : ∀ k ∈ l.live, k ∈ l.active
  /-- A holder with a loan is possibly live. -/
  owned : ∀ k ∈ l.active, k ∈ l.maybeLive
  /-- A vacant holder is not live. -/
  dead : ∀ v ∈ l.vacant, v.holder ∉ l.live

/-- At entry: the parameters are distinct holders, each live and possibly
    live, and each holds a reference. -/
theorem tracked_entry {held : List Held} {anc : Ancestry}
    (distinct : (held.map (fun g => g.holder.id)).Nodup) :
    Tracked { held := held, anc := anc } := by
  have active :
      ({ held := held, anc := anc } : Ledger).active = held.map (fun g => g.holder.id) := by
    rw [active_eq]
    exact List.append_nil _
  refine ⟨?_, ?_, ?_, ?_⟩
  · rw [active]
    exact distinct
  · intro k live
    rw [active]
    exact live
  · intro k inside
    rw [active] at inside
    exact inside
  · intro v vacant
    have none : v ∈ ([] : List Loan) := vacant
    cases none

/-- A borrow into a destination that `put` admits. The destination is not
    possibly live, so it has no loan, and it is no vacant holder. -/
theorem tracked_borrow {l : Ledger} (tracked : Tracked l) (h : Held) (rest : Path) {dst : Nat}
    (mutable : Bool) (cell : Cell) (fresh : dst ∉ l.maybeLive) :
    Tracked (l.borrow h rest dst mutable cell) := by
  have unused : dst ∉ l.active := fun active => fresh (tracked.owned dst active)
  refine ⟨?_, ?_, ?_, ?_⟩
  · rw [borrow_active]
    exact List.nodup_cons.mpr ⟨unused, tracked.distinct⟩
  · intro k live
    rw [borrow_active]
    have listed : k ∈ dst :: l.live := live
    cases List.mem_cons.mp listed with
    | inl same => exact List.mem_cons.mpr (Or.inl same)
    | inr earlier => exact List.mem_cons.mpr (Or.inr (tracked.alive k earlier))
  · intro k active
    rw [borrow_active] at active
    show k ∈ dst :: l.maybeLive
    cases List.mem_cons.mp active with
    | inl same => exact List.mem_cons.mpr (Or.inl same)
    | inr earlier => exact List.mem_cons.mpr (Or.inr (tracked.owned k earlier))
  · intro v vacant live
    have before : v ∈ l.vacant := vacant
    have listed : v.holder ∈ dst :: l.live := live
    cases List.mem_cons.mp listed with
    | inl same => exact unused (same ▸ vacant_active before)
    | inr earlier => exact tracked.dead v before earlier

/-- The holders with a loan after one ended are among those before it, in
    their order. -/
theorem finish_active_sub (l : Ledger) (old : Loan) (instruction : Nat) :
    (l.finish old instruction).active.Sublist l.active := by
  have held :
      (l.finish old instruction).held.map (fun g => g.holder.id) =
        (l.held.filter (fun g => decide (g.holder.id ≠ old.holder))).map
          (fun g => g.holder.id) := by
    show
      ((l.held.filter (fun g => decide (g.holder.id ≠ old.holder))).map
          (Held.outlive old instruction)).map (fun g => g.holder.id) = _
    rw [List.map_map]
    rfl
  have vacant :
      (l.finish old instruction).vacant.map (fun v => v.holder) =
        (l.vacant.filter (fun v => decide (v.holder ≠ old.holder))).map (fun v => v.holder) := by
    show
      ((l.vacant.filter (fun v => decide (v.holder ≠ old.holder))).map
          (endChild old instruction)).map (fun v => v.holder) = _
    rw [List.map_map]
    exact List.map_congr_left (fun v _ => (endChild_same old instruction v).1)
  rw [active_eq, active_eq, held, vacant]
  exact List.Sublist.append (List.Sublist.map _ List.filter_sublist)
    (List.Sublist.map _ List.filter_sublist)

/-- The end of a holder. `forget` clears both of its bits and ends its loan,
    and leaves every other holder as it was. -/
theorem tracked_finish {l : Ledger} (tracked : Tracked l) (old : Loan) (instruction : Nat) :
    Tracked (l.finish old instruction) := by
  refine ⟨?_, ?_, ?_, ?_⟩
  · exact List.Nodup.sublist (finish_active_sub l old instruction) tracked.distinct
  · intro k live
    have listed : k ∈ l.live.filter (fun k => decide (k ≠ old.holder)) := live
    obtain ⟨before, apart⟩ := List.mem_filter.mp listed
    exact finish_active instruction (tracked.alive k before) (of_decide_eq_true apart)
  · intro k active
    obtain ⟨x, hx, e⟩ := mem_active.mp active
    obtain ⟨y, hy, apart, holder, _, _⟩ := finish_loans hx
    have named : y.holder = k := holder.symm.trans e
    show k ∈ l.maybeLive.filter (fun k => decide (k ≠ old.holder))
    refine List.mem_filter.mpr ⟨tracked.owned k (mem_active.mpr ⟨y, hy, named⟩), ?_⟩
    exact decide_eq_true (named ▸ apart)
  · intro x hx live
    obtain ⟨v, hv, _, shape⟩ := finish_vacant hx
    have listed : x.holder ∈ l.live.filter (fun k => decide (k ≠ old.holder)) := live
    rw [shape, (endChild_same old instruction v).1] at listed
    exact tracked.dead v hv (List.mem_filter.mp listed).1

/-- The holders with a loan after a join: those of the kept state, then
    those of the other state that the kept one has no loan for. -/
theorem joinLeft_active (a b : Ledger) :
    (a.joinLeft b).active =
      a.active ++
        (b.loans.filter (fun r => (a.loanOf r.holder).isNone)).map (fun r => r.holder) := by
  have kept :
      (a.loans.filterMap
          (fun l => mergeLoan (some l) (b.loanOf l.holder) a.active b.active)).map
          (fun loan => loan.holder) = a.loans.map (fun l => l.holder) :=
    filterMap_holders _ _ a.loans (fun l _ => mergeLoan_kept_some l _ _ _)
  have pushed :
      ((b.loans.filter (fun r => (a.loanOf r.holder).isNone)).filterMap
          (fun r => mergeLoan none (some r) a.active b.active)).map (fun loan => loan.holder) =
        (b.loans.filter (fun r => (a.loanOf r.holder).isNone)).map (fun r => r.holder) :=
    filterMap_holders _ _ _ (fun r _ => ⟨_, rfl, rfl⟩)
  show (a.joinLeft b).loans.map (fun loan => loan.holder) = _
  rw [joinLeft_loans]
  show
    (a.loans.filterMap (fun l => mergeLoan (some l) (b.loanOf l.holder) a.active b.active) ++
        (b.loans.filter (fun r => (a.loanOf r.holder).isNone)).filterMap
          (fun r => mergeLoan none (some r) a.active b.active)).map (fun loan => loan.holder) = _
  rw [List.map_append, kept, pushed]
  rfl

/-- A join keeps the bookkeeping, for a run that came by the kept state.
    `merge` leaves a holder live only where both paths did. A holder that
    the other path alone has a loan for was not live on this one, so it is
    not live after the join, and it is vacant here. It is possibly live
    after the join, since the other path left it so. The other path is
    `Static`: it has one loan for a holder, and a holder with a loan there
    is possibly live there. -/
theorem tracked_meet_left {a b : Ledger} (trackedA : Tracked a)
    (staticB : Static b.loans b.maybeLive) : Tracked (a.joinLeft b) := by
  refine ⟨?_, ?_, ?_, ?_⟩
  · rw [joinLeft_active]
    refine nodup_append trackedA.distinct ?_ ?_
    · exact List.Nodup.sublist (List.Sublist.map _ List.filter_sublist) staticB.distinct
    · intro x hx y hy same
      obtain ⟨r, hr, e⟩ := List.mem_map.mp hy
      have missing : a.loanOf r.holder = none :=
        Option.isNone_iff_eq_none.mp (List.mem_filter.mp hr).2
      exact loanOf_none missing ((same.trans e.symm) ▸ hx)
  · intro k live
    have listed : k ∈ a.live.filter (fun k => decide (k ∈ b.live)) := live
    exact joinLeft_active_left (trackedA.alive k (List.mem_filter.mp listed).1)
  · intro k active
    rw [joinLeft_active] at active
    show k ∈ a.maybeLive ++ b.maybeLive
    cases List.mem_append.mp active with
    | inl mine => exact List.mem_append.mpr (Or.inl (trackedA.owned k mine))
    | inr theirs =>
        obtain ⟨r, hr, e⟩ := List.mem_map.mp theirs
        exact List.mem_append.mpr
          (Or.inr (staticB.owned k (mem_active.mpr ⟨r, (List.mem_filter.mp hr).1, e⟩)))
  · intro v vacant live
    have listed : v.holder ∈ a.live.filter (fun k => decide (k ∈ b.live)) := live
    have mine : v.holder ∈ a.live := (List.mem_filter.mp listed).1
    cases joinLeft_vacant vacant with
    | inl kept =>
        obtain ⟨u, hu, hm⟩ := kept
        obtain ⟨y, hy, holder⟩ := mergeLoan_kept_some u (b.loanOf u.holder) a.active b.active
        have same : y = v := Option.some.inj (hy.symm.trans hm)
        rw [← same, holder] at mine
        exact trackedA.dead u hu mine
    | inr pushed =>
        obtain ⟨r, _, missing, hm⟩ := pushed
        have shape :
            pruneCovered { r with sources := normalizeSources (r.sources ++ r.sources) } = v :=
          Option.some.inj hm
        rw [← shape] at mine
        exact loanOf_none missing (trackedA.alive r.holder mine)

/-- The holders with a loan after a join, as the ledger of a run that came
    by the other state lists them: its references, then the holders of the
    kept state that hold none here, then its vacant holders that the kept
    state has no loan for. -/
theorem joinRight_active (a b : Ledger) :
    (a.joinRight b).active =
      b.held.map (fun g => g.holder.id) ++
        ((a.loans.filter
            (fun l => !b.held.any (fun g => decide (g.holder.id = l.holder)))).map
            (fun l => l.holder) ++
          (b.vacant.filter (fun v => (a.loanOf v.holder).isNone)).map (fun v => v.holder)) := by
  have held :
      (a.joinRight b).held.map (fun g => g.holder.id) = b.held.map (fun g => g.holder.id) := by
    show
      (b.held.map (fun g =>
        g.joined (mergeLoan (a.loanOf g.holder.id) (some g.loan) a.active b.active))).map
        (fun g => g.holder.id) = _
    rw [List.map_map]
    exact List.map_congr_left (fun g _ => joined_id g _)
  have kept :
      ((a.loans.filter
            (fun l => !b.held.any (fun g => decide (g.holder.id = l.holder)))).filterMap
          (fun l => mergeLoan (some l) (b.loanOf l.holder) a.active b.active)).map
          (fun loan => loan.holder) =
        (a.loans.filter
          (fun l => !b.held.any (fun g => decide (g.holder.id = l.holder)))).map
          (fun l => l.holder) :=
    filterMap_holders _ _ _ (fun l _ => mergeLoan_kept_some l _ _ _)
  have pushed :
      ((b.vacant.filter (fun v => (a.loanOf v.holder).isNone)).filterMap
          (fun v => mergeLoan none (some v) a.active b.active)).map (fun loan => loan.holder) =
        (b.vacant.filter (fun v => (a.loanOf v.holder).isNone)).map (fun v => v.holder) :=
    filterMap_holders _ _ _ (fun v _ => ⟨_, rfl, rfl⟩)
  have vacant :
      (a.joinRight b).vacant.map (fun v => v.holder) =
        (a.loans.filter
            (fun l => !b.held.any (fun g => decide (g.holder.id = l.holder)))).map
            (fun l => l.holder) ++
          (b.vacant.filter (fun v => (a.loanOf v.holder).isNone)).map (fun v => v.holder) := by
    show
      ((a.loans.filter
              (fun l => !b.held.any (fun g => decide (g.holder.id = l.holder)))).filterMap
            (fun l => mergeLoan (some l) (b.loanOf l.holder) a.active b.active) ++
          (b.vacant.filter (fun v => (a.loanOf v.holder).isNone)).filterMap
            (fun v => mergeLoan none (some v) a.active b.active)).map (fun v => v.holder) = _
    rw [List.map_append, kept, pushed]
  rw [active_eq, held, vacant]

/-- A join keeps the bookkeeping for a run that came by the other state
    too. A holder of the kept state that holds no reference here is vacant
    after the join. It was not live on this path: a live holder has a
    loan, and this path's loan for it, if it has one, is vacant. The kept
    state is `Static`: it has one loan for a holder, and a holder with a
    loan there is possibly live there. A holder that is live after the
    join was live on this path, so it has a loan here: nothing is asked of
    the locals that are live on the other path. -/
theorem tracked_meet_right {a b : Ledger} (staticA : Static a.loans a.maybeLive)
    (trackedB : Tracked b) : Tracked (a.joinRight b) := by
  have split :
      (b.held.map (fun g => g.holder.id) ++ b.vacant.map (fun v => v.holder)).Nodup := by
    rw [← active_eq]
    exact trackedB.distinct
  obtain ⟨heldB, vacantB, apartB⟩ := List.pairwise_append.mp split
  refine ⟨?_, ?_, ?_, ?_⟩
  · rw [joinRight_active]
    refine nodup_append heldB (nodup_append ?_ ?_ ?_) ?_
    · exact List.Nodup.sublist (List.Sublist.map _ List.filter_sublist) staticA.distinct
    · exact List.Nodup.sublist (List.Sublist.map _ List.filter_sublist) vacantB
    · intro x hx y hy same
      obtain ⟨l, hl, el⟩ := List.mem_map.mp hx
      obtain ⟨v, hv, ev⟩ := List.mem_map.mp hy
      have missing : a.loanOf v.holder = none :=
        Option.isNone_iff_eq_none.mp (List.mem_filter.mp hv).2
      have named : l.holder = v.holder := el.trans (same.trans ev.symm)
      exact loanOf_none missing (mem_active.mpr ⟨l, (List.mem_filter.mp hl).1, named⟩)
    · intro x hx y hy same
      cases List.mem_append.mp hy with
      | inl mine =>
          obtain ⟨g, hg, eg⟩ := List.mem_map.mp hx
          obtain ⟨l, hl, el⟩ := List.mem_map.mp mine
          have quiet := (List.mem_filter.mp hl).2
          have loud : b.held.any (fun g => decide (g.holder.id = l.holder)) = true :=
            List.any_eq_true.mpr ⟨g, hg, decide_eq_true (eg.trans (same.trans el.symm))⟩
          rw [loud] at quiet
          cases quiet
      | inr theirs =>
          obtain ⟨v, hv, ev⟩ := List.mem_map.mp theirs
          exact apartB x hx y (List.mem_map.mpr ⟨v, (List.mem_filter.mp hv).1, ev⟩) same
  · intro k live
    have listed : k ∈ a.live.filter (fun k => decide (k ∈ b.live)) := live
    exact joinRight_active_right
      (trackedB.alive k (of_decide_eq_true (List.mem_filter.mp listed).2))
  · intro k active
    rw [joinRight_active] at active
    show k ∈ a.maybeLive ++ b.maybeLive
    cases List.mem_append.mp active with
    | inl held =>
        obtain ⟨g, hg, e⟩ := List.mem_map.mp held
        exact List.mem_append.mpr (Or.inr (trackedB.owned k (e ▸ held_active hg)))
    | inr vacant =>
        cases List.mem_append.mp vacant with
        | inl mine =>
            obtain ⟨l, hl, e⟩ := List.mem_map.mp mine
            exact List.mem_append.mpr
              (Or.inl (staticA.owned k (mem_active.mpr ⟨l, (List.mem_filter.mp hl).1, e⟩)))
        | inr theirs =>
            obtain ⟨v, hv, e⟩ := List.mem_map.mp theirs
            exact List.mem_append.mpr
              (Or.inr (trackedB.owned k (e ▸ vacant_active (List.mem_filter.mp hv).1)))
  · intro v vacant live
    have listed : v.holder ∈ a.live.filter (fun k => decide (k ∈ b.live)) := live
    have theirs : v.holder ∈ b.live := of_decide_eq_true (List.mem_filter.mp listed).2
    cases joinRight_vacant vacant with
    | inl kept =>
        obtain ⟨l, _, quiet, hm⟩ := kept
        obtain ⟨y, hy, holder⟩ := mergeLoan_kept_some l (b.loanOf l.holder) a.active b.active
        have same : y = v := Option.some.inj (hy.symm.trans hm)
        rw [← same, holder] at theirs
        obtain ⟨x, hx, e⟩ := mem_active.mp (trackedB.alive l.holder theirs)
        cases mem_loans.mp hx with
        | inl listedB =>
            obtain ⟨g, hg, shape⟩ := listedB
            have named : g.holder.id = l.holder := by
              rw [← e, ← shape]
              rfl
            exact quiet g hg named
        | inr vacantB' => exact trackedB.dead x vacantB' (e.symm ▸ theirs)
    | inr pushed =>
        obtain ⟨u, hu, _, hm⟩ := pushed
        have shape :
            pruneCovered { u with sources := normalizeSources (u.sources ++ u.sources) } = v :=
          Option.some.inj hm
        rw [← shape] at theirs
        exact trackedB.dead u hu theirs

/-- The kernel's bookkeeping in every reached state. It needs neither the
    tree nor fact 1. At a join it has the run's path by induction and the
    other path by `Static`. -/
theorem recorded_tracked {w : World} {m : Mem} {l : Ledger} (recorded : Recorded w m l) :
    Tracked l := by
  induction recorded with
  | entry held distinct _ => exact tracked_entry distinct
  | borrow h rest dst mutable cell _ _ _ fresh _ ih =>
      exact tracked_borrow ih h rest mutable cell fresh
  | finish old instruction _ _ ih => exact tracked_finish ih old instruction
  | joinLeft _ staticB ihA => exact tracked_meet_left ihA staticB
  | joinRight staticA _ ihB => exact tracked_meet_right staticA ihB

/-- The loans of every reached state have their cuts, and their live links
    name holders with a loan. The induction reads no memory: a borrow goes
    through a holder with a loan, whatever the run holds in it. -/
theorem recorded_linked {w : World} {m : Mem} {l : Ledger} (recorded : Recorded w m l) :
    Linked l := by
  induction recorded with
  | entry held _ unlinked =>
      exact linked_entry
        (fun g hg => ⟨(unlinked g hg).1, (unlinked g hg).2.2.1, (unlinked g hg).2.2.2⟩)
  | borrow h rest dst mutable cell _ source _ _ _ ih =>
      exact linked_borrow ih (source.elim held_loan vacant_loan) rest dst mutable cell
  | finish old instruction _ _ ih => exact linked_finish ih old instruction
  | joinLeft _ staticB ihA => exact linked_meet_left ihA staticB
  | joinRight staticA _ ihB => exact linked_meet_right staticA ihB

/-- A ledger whose loans have their cuts and their live links, and whose
    bookkeeping is the kernel's, is `Static`. -/
theorem linked_static {l : Ledger} (links : Linked l) (tracked : Tracked l) :
    Static l.loans l.maybeLive :=
  ⟨links.cuts, links.live, tracked.distinct, tracked.owned⟩

/-- `Static` asks no more than `Kept` and `Tracked` have. -/
theorem kept_static {w : World} {m : Mem} {l : Ledger} (kept : Kept w m l) (tracked : Tracked l) :
    Static l.loans l.maybeLive :=
  linked_static kept.linked tracked

/-- Every reached state is `Static`, in any memory: the proof uses neither
    the tree nor fact 1, and no cell. So `Static` asks of the path the run
    did not come by nothing that a run of it would not give. -/
theorem recorded_static {w : World} {m : Mem} {l : Ledger} (recorded : Recorded w m l) :
    Static l.loans l.maybeLive :=
  linked_static (recorded_linked recorded) (recorded_tracked recorded)

/-- The join rule the model had before the other path was `Static`: two
    reached states of one memory meet. It is a case of `Recorded.joinLeft`,
    so nothing that rule reached is lost. -/
theorem recorded_join_left {w : World} {m : Mem} {a b : Ledger} (reachedA : Recorded w m a)
    (reachedB : Recorded w m b) : Recorded w m (a.joinLeft b) :=
  Recorded.joinLeft reachedA (recorded_static reachedB)

/-- The same for a run that came by the other state. -/
theorem recorded_join_right {w : World} {m : Mem} {a b : Ledger} (reachedA : Recorded w m a)
    (reachedB : Recorded w m b) : Recorded w m (a.joinRight b) :=
  Recorded.joinRight (recorded_static reachedA) reachedB

/-- A join reads the other path through its loans and its two sets of
    locals alone: two ledgers that agree on those give one ledger after the
    join. The references the other ledger lists, their cells and its
    histories play no part. -/
theorem joinLeft_reads (a : Ledger) {b c : Ledger} (loans : b.loans = c.loans)
    (live : b.live = c.live) (maybeLive : b.maybeLive = c.maybeLive) :
    a.joinLeft b = a.joinLeft c := by
  unfold Ledger.joinLeft Ledger.loanOf Ledger.active
  rw [loans, live, maybeLive]

/-- The same where the run came by the other state: the join reads the kept
    state through its loans and its two sets alone. -/
theorem joinRight_reads {a c : Ledger} (b : Ledger) (loans : a.loans = c.loans)
    (live : a.live = c.live) (maybeLive : a.maybeLive = c.maybeLive) :
    a.joinRight b = c.joinRight b := by
  unfold Ledger.joinRight Ledger.loanOf Ledger.active
  rw [loans, live, maybeLive]

/-- So the other path may be given as its state alone, with no reference
    and no cell. -/
theorem joinLeft_untaken (a b : Ledger) :
    a.joinLeft (Ledger.untaken b.loans b.live b.maybeLive) = a.joinLeft b :=
  joinLeft_reads a rfl rfl rfl

theorem joinRight_untaken (a b : Ledger) :
    (Ledger.untaken a.loans a.live a.maybeLive).joinRight b = a.joinRight b :=
  joinRight_reads b rfl rfl rfl

/-- Every reached state has one loan for a holder, as the kernel's map by
    holder has: the list of loans stands for that map. -/
theorem recorded_distinct {w : World} {m : Mem} {l : Ledger} (recorded : Recorded w m l) :
    l.active.Nodup :=
  (recorded_tracked recorded).distinct

/-- A vacant holder is not live and is possibly live, in every reached
    state. `access` refuses every place through it, so it is not read and
    not borrowed through, and `put` refuses it as a destination. -/
theorem recorded_vacant_dead {w : World} {m : Mem} {l : Ledger} (recorded : Recorded w m l)
    {v : Loan} (vacant : v ∈ l.vacant) : v.holder ∉ l.live ∧ v.holder ∈ l.maybeLive :=
  ⟨(recorded_tracked recorded).dead v vacant,
    (recorded_tracked recorded).owned v.holder (vacant_active vacant)⟩

/-- What the liveness test of `access` gives. A place goes through a holder
    with a loan. If the holder is live, the run holds a reference in it:
    the case of a vacant holder, where a read finds anything, does not
    arise. -/
theorem live_held {l : Ledger} (tracked : Tracked l) {h : Held}
    (source : h ∈ l.held ∨ h.loan ∈ l.vacant) (live : h.holder.id ∈ l.live) : h ∈ l.held := by
  cases source with
  | inl held => exact held
  | inr vacant => exact (tracked.dead h.loan vacant live).elim

/-- `live_held` in every reached state. -/
theorem recorded_live_held {w : World} {m : Mem} {l : Ledger} (recorded : Recorded w m l)
    {h : Held} (source : h ∈ l.held ∨ h.loan ∈ l.vacant) (live : h.holder.id ∈ l.live) :
    h ∈ l.held :=
  live_held (recorded_tracked recorded) source live

/-- What the test of `put` gives: a destination that is not possibly live
    holds no loan, vacant or not. -/
theorem recorded_put_fresh {w : World} {m : Mem} {l : Ledger} (recorded : Recorded w m l)
    {dst : Nat} (fresh : dst ∉ l.maybeLive) : dst ∉ l.active :=
  fun active => fresh ((recorded_tracked recorded).owned dst active)

/-- For a run that came by the other state the ledger after a join lists
    the loans `merge` records too. The kept state is `Static` and the
    other is reached, so each has one loan for a holder. -/
theorem joinRight_loans {w : World} {m : Mem} {a b : Ledger}
    (staticA : Static a.loans a.maybeLive) (reachedB : Recorded w m b) {x : Loan} :
    x ∈ (a.joinRight b).loans ↔ x ∈ mergeLoans a.loans b.loans :=
  joinRight_loans_distinct staticA.distinct (recorded_distinct reachedB)

/-! ## Every reached loan state -/

/-- The kernel keeps the link invariant. Every loan state reached from the
    loans of the parameters by borrows through a live holder, exclusive or
    shared, ends of a holder and joins of two paths has it for every held
    reference. The tree and fact 1 carry the borrow through a holder with
    several sources and the join. The two liveness tests of a borrow carry
    what `kept_borrow` asks: the place goes through a held reference
    (`live_held`), and the destination holds no loan. -/
theorem recorded_kept {w : World} {m : Mem} (unique : Unique w m) (lent : Lent w m) {l : Ledger}
    (recorded : Recorded w m l) : Kept w m l := by
  induction recorded with
  | entry held _ unlinked => exact kept_entry unlinked
  | borrow h rest dst mutable cell reached source live fresh named ih =>
      have tracked := recorded_tracked reached
      exact kept_borrow unique lent ih (live_held tracked source live) mutable
        (fun active => fresh (tracked.owned dst active)) named
  | finish old instruction _ _ ih => exact kept_finish ih old instruction
  | joinLeft _ staticB ihA => exact kept_meet_left unique lent ihA staticB
  | joinRight staticA _ ihB => exact kept_meet_right unique lent staticA ihB

/-- `admitted_access_untouched` for the loans the kernel records, with no
    link assumption: an access the test admits through a held reference
    touches no cell that a held exclusive loan covers, unless the accessing
    reference descends from that loan in the history of the path the run
    took. A join widens the history the links are read by, and not this
    one. -/
theorem recorded_access_untouched {w : World} {entry now : Mem} {l : Ledger}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    (recorded : Recorded w entry l) {g h : Held} {rest : Path} {write : Bool}
    (gHeld : g ∈ l.held) (hHeld : h ∈ l.held)
    (gOwned : Owned g.holder.source.path) (exclusive : g.mutable = true)
    (admitted : refuses g.loan (h.holder.place rest) write = false) :
    ∀ d, Touches now h.holder rest d → Covers now g.holder d →
      l.path h.holder.id g.holder.id none := by
  have kept := recorded_kept unique lent recorded
  intro d touched covered
  exact kept.real h hHeld g gHeld
    (admitted_access_untouched (loan := g.loan) unique lent stable (kept.named g gHeld).1
      (kept.named h hHeld).1 ((kept.sourced gHeld).cuts g.holder.source (kept.named g gHeld).2)
      (kept.sourced hHeld) gOwned
      (kept.named g gHeld).2 exclusive (kept.sound h hHeld) admitted d touched covered)

/-- `admitted_write_unread` for the loans the kernel records. -/
theorem recorded_write_unread {w : World} {entry now : Mem} {l : Ledger}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    (recorded : Recorded w entry l) {g h : Held} {rest : Path}
    (gHeld : g ∈ l.held) (hHeld : h ∈ l.held)
    (target : Owned (h.holder.source.path ++ rest))
    (admitted : refuses g.loan (h.holder.place rest) true = false) :
    ∀ d, Writes now h.holder rest d → Reads now g.holder d →
      l.path h.holder.id g.holder.id none := by
  have kept := recorded_kept unique lent recorded
  intro d written read
  exact kept.real h hHeld g gHeld
    (admitted_write_unread (loan := g.loan) unique lent stable (kept.named g gHeld).1
      (kept.named h hHeld).1 ((kept.sourced gHeld).cuts g.holder.source (kept.named g gHeld).2)
      (kept.sourced hHeld) target
      (kept.named g gHeld).2 (kept.sound h hHeld) admitted d written read)

/-! ## The loans `access` tests -/

/-- An overlap is on one root. -/
theorem overlapsBound_root {a : SourceBound} {bs : List SourceBound}
    (overlap : overlapsBound a bs = true) : ∃ b ∈ bs, b.root = a.root := by
  obtain ⟨b, hb, both⟩ := List.any_eq_true.mp overlap
  have same : overlaps a b = true := by
    simp only [Bool.and_eq_true] at both
    exact both.1.1
  have roots : a.root = b.root := by
    simp only [overlaps, Bool.and_eq_true, decide_eq_true_eq] at same
    exact same.1
  exact ⟨b, hb, roots.symm⟩

/-- A loan that conflicts with what an access touches for a source has a
    footprint on the root of the touched storage: its own, or one a retired
    link of it keeps, exclusive unless the access writes. These are the two
    branches of `conflicts_at`. -/
theorem conflictsAt_footprint {loan : Loan} {parents : List Parent} {source storage : SourceBound}
    {write : Bool} (conflict : conflictsAt loan parents source storage write = true) :
    ∃ footprint ∈ loan.footprints, (write || footprint.2) = true ∧
      ∃ t ∈ footprint.1, t.root = storage.root := by
  unfold conflictsAt at conflict
  cases Bool.or_eq_true _ _ ▸ conflict with
  | inl own =>
      rw [Bool.and_eq_true] at own
      obtain ⟨t, ht, root⟩ := overlapsBound_root own.2
      exact ⟨(loan.sources, loan.mutable), List.Mem.head _, own.1, t, ht, root⟩
  | inr retired =>
      obtain ⟨parent, hp, hit⟩ := List.any_eq_true.mp retired
      cases hr : parent.retired with
      | none =>
          rw [hr] at hit
          cases hit
      | some old =>
          rw [hr] at hit
          simp only [Bool.and_eq_true] at hit
          obtain ⟨t, ht, root⟩ := overlapsBound_root hit.1.2
          have listed : (old.sources, old.mutable) ∈ loan.footprints :=
            List.Mem.tail _ (List.mem_filterMap.mpr ⟨parent, hp, by rw [hr]; rfl⟩)
          exact ⟨(old.sources, old.mutable), listed, hit.1.1, t, ht, root⟩

/-- `name_cut` keeps the root of the source, and the storage it names is on
    that root. -/
theorem nameCutScan_root :
    ∀ (todo : Path) (source : SourceBound) (index : Nat) (read : Bool)
      (storage : Option SourceBound),
      (∀ st, storage = some st → st.root = source.root) →
      (nameCutScan source index todo read storage).source.root = source.root ∧
        ∀ st, (nameCutScan source index todo read storage).storage = some st →
          st.root = source.root
  | [], _, _, _, _, onRoot => ⟨rfl, onRoot⟩
  | p :: rest, source, index, read, storage, onRoot => by
      by_cases hp : p = Proj.deref true
      · by_cases hc : source.cut = 0
        · simp only [nameCutScan, hp, if_true, hc]
          exact nameCutScan_root rest { source with cut := index + 1 } (index + 1) true _
            (fun st named => by cases named; rfl)
        · simp only [nameCutScan, hp, if_true, hc, if_false]
          exact nameCutScan_root rest source (index + 1) true storage onRoot
      · simp only [nameCutScan, hp, if_false]
        exact nameCutScan_root rest source (index + 1) read storage onRoot

/-- The storage a path crosses is on the root of the end of that path. -/
theorem endName_storage_root (source : SourceBound) (rest : Path) {storage : SourceBound}
    (crossed : (endName source rest).storage = some storage) :
    storage.root = (endName source rest).source.root := by
  have scan :=
    nameCutScan_root ((source.path ++ rest).drop ((source.path ++ rest).length - rest.length))
      { source with path := source.path ++ rest } ((source.path ++ rest).length - rest.length)
      false none (fun _ none => by cases none)
  have root : (endName source rest).source.root = source.root := scan.1
  rw [root]
  exact scan.2 storage crossed

/-- Every storage an access crosses has its root among the sources of the
    place. The walk crosses it on a path whose end is a source of the
    place, and `normalize_sources` keeps a source of each origin. No
    hypothesis: the cut of the sources does not matter here. -/
theorem crossed_root (h : Holder) (rest : Path) {entry : SourceBound × SourceBound}
    (crossed : entry ∈ (h.place rest).crossed) :
    ∃ s ∈ (h.place rest).sources, s.root = entry.2.root := by
  have walked :
      entry ∈
        (walkPaths (fun source => steppedLinks h.id source h.links) false rest h.sources).crossed :=
    crossed
  obtain ⟨b, hb, _, storage⟩ := (walkPaths_crossed _ rest h.sources).mp walked
  have ended :
      (endName b rest).source ∈
        (walkPaths (fun source => steppedLinks h.id source h.links) false rest h.sources).sources :=
    (walkPaths_sources _ false rest h.sources).mpr ⟨b, hb, rfl⟩
  obtain ⟨t, ht, root, _⟩ := normalizeSources_keeps _ ended
  exact ⟨t, ht, root.trans (endName_storage_root b rest storage).symm⟩

/-- The root filter. A loan that the conflict test of `access` refuses for
    the place `h.* ++ rest` has a footprint, its own or one a retired link
    keeps, with a source on the root of a source of the place, and that
    footprint is exclusive unless the access writes. The refusal is by a
    source of the place (`conflicts`), or by a storage the access crossed
    (`crossed_conflicts`), whose root is the root of a source
    (`crossed_root`). This needs no hypothesis: not the tree, not fact 1,
    not the cuts, no link invariant, and no reached state. -/
theorem root_filter (h : Holder) (rest : Path) {loan : Loan} {write : Bool}
    (refused : refuses loan (h.place rest) write = true) :
    ∃ s ∈ (h.place rest).sources, ∃ footprint ∈ loan.footprints,
      (write || footprint.2) = true ∧ ∃ t ∈ footprint.1, t.root = s.root := by
  unfold refuses at refused
  rw [Bool.and_eq_true, Bool.or_eq_true] at refused
  cases refused.2 with
  | inl direct =>
      obtain ⟨s, hs, conflict⟩ := List.any_eq_true.mp direct
      obtain ⟨footprint, hf, kind, t, ht, root⟩ := conflictsAt_footprint conflict
      exact ⟨s, (List.mem_filter.mp hs).1, footprint, hf, kind, t, ht, root⟩
  | inr crossed =>
      obtain ⟨entry, he, hit⟩ := List.any_eq_true.mp crossed
      rw [Bool.and_eq_true] at hit
      obtain ⟨footprint, hf, kind, t, ht, root⟩ := conflictsAt_footprint hit.2
      obtain ⟨s, hs, onRoot⟩ := crossed_root h rest he
      exact ⟨s, hs, footprint, hf, kind, t, ht, root.trans onRoot.symm⟩

/-- The same, read on the index: the loan is a candidate. -/
theorem root_filter_candidate (h : Holder) (rest : Path) {loan : Loan} {write : Bool}
    (refused : refuses loan (h.place rest) write = true) :
    loan.candidate (h.place rest) write = true := by
  obtain ⟨s, hs, footprint, hf, kind, t, ht, root⟩ := root_filter h rest refused
  refine List.any_eq_true.mpr ⟨s, hs, List.any_eq_true.mpr ⟨footprint, hf, ?_⟩⟩
  rw [Bool.and_eq_true]
  refine ⟨?_, List.any_eq_true.mpr ⟨t, ht, decide_eq_true root⟩⟩
  cases write <;> simp at kind ⊢ <;> exact kind

/-- The candidate scan refuses where the scan of every loan does. So an
    access the kernel admits against its candidates passes the test of
    every loan, and the `admitted` premise of `recorded_access_untouched`
    and `recorded_write_unread` holds for every held loan. -/
theorem candidates_admit (h : Holder) (rest : Path) (loans : List Loan) (write : Bool)
    (admitted : ∀ g ∈ loans, g.candidate (h.place rest) write = true →
      refuses g (h.place rest) write = false) :
    ∀ g ∈ loans, refuses g (h.place rest) write = false := by
  intro g hg
  cases refused : refuses g (h.place rest) write with
  | false => rfl
  | true => exact refused ▸ admitted g hg (root_filter_candidate h rest refused)

end Vva.ReferentCut
