import ReferentCutSound

/-!
# The link invariant is kept: a borrow and the end of a holder

`ReferentCutSound` assumes `LinkSound` of the accessing holder. Here it is a
property of the loans the kernel records, one step at a time:

- `stepped_link_sound`, `copied_link_sound` (in `ReferentCutSound`): one
  step of the walk through a holder gathers no definite link that can excuse
  but to that holder's loan or to a loan its reference descends from, also
  where a shared borrow copies the reference in a shared holder;
- `borrow_linkSound`: the loan `Op::Borrow` records through a holder with
  one source has the invariant under the history the borrow leaves, with
  neither the tree nor fact 1, and `borrow_frame`: no other holder loses it
  (`reborrow_linkSound` in `ReferentCutJoins` is the borrow through a holder
  with any number of sources);
- `outlive_linkSound`: a holder that outlives an ended loan keeps it, with
  the links `remove_place` leaves and the history that names the ended loan
  by its record.

`ReferentCutRecorded` puts the steps together.
-/

namespace Vva.ReferentCut

/-! ## A borrow -/

/-- The links of the loan a borrow records are among the links one step of
    the walk gathers, or among those of a copy where a shared borrow went
    through a shared holder: `prune_covered` only drops, and a shared borrow
    keeps them all or none. -/
theorem borrowLoan_links {holder : Nat} {source : SourceBound} {links : List Parent}
    {exclusive : Bool} {rest : Path} {dst : Nat} {mutable : Bool} {p : Parent}
    (inside : p ∈ (borrowLoan holder [source] links exclusive rest dst mutable).parents) :
    p ∈ steppedLinks holder source links ∨
      (mutable = false ∧ exclusive = false ∧ p ∈ copiedLinks holder [source] source links) := by
  cases mutable with
  | true =>
      have member : p ∈ (resolvePlace holder [source] links rest).parents :=
        (List.mem_filter.mp inside).1
      exact Or.inl member
  | false =>
      have member : p ∈ (resolveSharedBorrow holder [source] links exclusive rest).parents :=
        (List.mem_filter.mp inside).1
      rw [resolveSharedBorrow_single] at member
      by_cases read : (endName source rest).read = true
      · simp [read] at member
      · cases exclusive with
        | true => exact Or.inl (by simpa [read] using member)
        | false => exact Or.inr ⟨rfl, rfl, by simpa [read] using member⟩

/-- A borrow through a holder with one source keeps the link invariant. The
    loan the kernel records for a borrow through `h` has it under the
    history the borrow leaves: the new reference descends from its own loan
    and from what the reference in `h` descends from. This holds for an
    exclusive borrow, for a shared borrow through an exclusive holder, and
    for a shared borrow through a shared holder, which copies the reference
    in it. With one source no link is proven for some bounds only, so the
    step needs neither the tree nor fact 1. -/
theorem borrow_linkSound {w : World} {m : Mem} {anc : Ancestry} {h : Held}
    (single : h.holder.sources = [h.holder.source])
    (links : LinkSound w m anc h.holder) (names : Names w m h.holder)
    (wellCut : WellCut h.holder.source) (rest : Path) (dst : Nat) (mutable : Bool)
    (cell : Cell) :
    LinkSound w m (borrowedHistory anc dst h.holder.id)
      (h.borrow rest dst mutable cell).holder := by
  refine ⟨?_, ?_⟩
  · show borrowedHistory anc dst h.holder.id dst dst none
    unfold borrowedHistory
    rw [if_pos rfl]
    exact Or.inl ⟨rfl, rfl⟩
  · intro p inside excuses owned permits
    have member :
        p ∈
          (borrowLoan h.holder.id h.holder.sources h.holder.links h.mutable rest dst
            mutable).parents := inside
    rw [single] at member
    have target : Owned (endName h.holder.source rest).source.path := owned
    rw [(endName_wellCut wellCut rest).2.2.1] at target
    have descends : anc h.holder.id p.holder p.retired := by
      cases borrowLoan_links member with
      | inl stepped =>
          exact stepped_link_sound links names (owned_append_left target) stepped excuses
            permits.1
      | inr copied =>
          exact copied_link_sound links names (owned_append_left target) copied.2.2 excuses
            permits.1
    show borrowedHistory anc dst h.holder.id dst p.holder p.retired
    unfold borrowedHistory
    rw [if_pos rfl]
    exact Or.inr descends

/-- A borrow into another holder changes nothing for this one. -/
theorem borrow_frame {w : World} {m : Mem} {anc : Ancestry} {g : Holder} {dst : Nat}
    (through : Nat) (apart : g.id ≠ dst) (links : LinkSound w m anc g) :
    LinkSound w m (borrowedHistory anc dst through) g := by
  refine ⟨?_, ?_⟩
  · show borrowedHistory anc dst through g.id g.id none
    unfold borrowedHistory
    rw [if_neg apart]
    exact links.self
  · intro p inside excuses owned permits
    show borrowedHistory anc dst through g.id p.holder p.retired
    unfold borrowedHistory
    rw [if_neg apart]
    exact links.proven p inside excuses owned permits

/-! ## The end of a holder -/

/-- What `remove_place` leaves of a link: it stays if it was no live link to
    the ended holder, and a live link to it is retired with the ended loan's
    record. None stays live for the ended holder. -/
theorem endChild_links {old : Loan} {instruction : Nat} {child : Loan} {p : Parent}
    (inside : p ∈ (endChild old instruction child).parents) :
    (p ∈ child.parents ∧ p.live old.holder = false) ∨
      ∃ q ∈ child.parents, q.live old.holder = true ∧
        p = { q with retired := some (old.record instruction) } := by
  unfold endChild at inside
  by_cases linked : child.parents.any (fun p => p.live old.holder) = true
  · rw [if_pos linked] at inside
    have member :
        p ∈ (if (old.mutable || overlapsSources old.sources child.sources) = true then
              retireParent child.parents old instruction
            else dropParent child.parents old.holder) :=
      (List.mem_filter.mp inside).1
    by_cases retire : (old.mutable || overlapsSources old.sources child.sources) = true
    · rw [if_pos retire] at member
      obtain ⟨q, hq, e⟩ := List.mem_map.mp member
      by_cases live : q.live old.holder = true
      · rw [if_pos live] at e
        exact Or.inr ⟨q, hq, live, e.symm⟩
      · rw [if_neg live] at e
        rw [← e]
        exact Or.inl ⟨hq, Bool.eq_false_iff.mpr live⟩
    · rw [if_neg retire] at member
      obtain ⟨hp, dead⟩ := List.mem_filter.mp member
      simp only [Bool.not_eq_true'] at dead
      exact Or.inl ⟨hp, dead⟩
  · rw [if_neg linked] at inside
    refine Or.inl ⟨inside, ?_⟩
    cases live : p.live old.holder with
    | false => rfl
    | true => exact absurd (List.any_eq_true.mpr ⟨p, inside, live⟩) linked

theorem ended_of_other {anc : Ancestry} {ended : Nat} {old : RetiredLoan} {child : Nat}
    {p : Parent} (other : p.live ended = false) (descends : anc child p.holder p.retired) :
    endedHistory anc ended old child p.holder p.retired := by
  unfold endedHistory
  by_cases same : p.holder = ended
  · rw [if_pos same]
    cases retired : p.retired with
    | none =>
        have live : p.live ended = true := by
          simp [Parent.live, retired, same]
        rw [live] at other
        cases other
    | some record =>
        rw [retired, same] at descends
        exact Or.inl descends
  · rw [if_neg same]
    exact descends

theorem ended_of_live {anc : Ancestry} {ended : Nat} {old : RetiredLoan} {child : Nat}
    {p : Parent} (live : p.live ended = true) (descends : anc child p.holder p.retired) :
    endedHistory anc ended old child p.holder (some old) := by
  simp only [Parent.live, Bool.and_eq_true, decide_eq_true_eq,
    Option.isNone_iff_eq_none] at live
  rw [live.1, live.2] at descends
  rw [live.2]
  unfold endedHistory
  rw [if_pos rfl]
  exact Or.inr ⟨rfl, descends⟩

/-- The end of a holder keeps the link invariant of every other holder. Its
    links to the ended loan are retired or dropped, and the history names
    the ended loan by the same record. -/
theorem outlive_linkSound {w : World} {m : Mem} {anc : Ancestry} {g : Held} {old : Loan}
    (instruction : Nat) (apart : g.holder.id ≠ old.holder)
    (links : LinkSound w m anc g.holder) :
    LinkSound w m (endedHistory anc old.holder (old.record instruction))
      (g.outlive old instruction).holder := by
  refine ⟨?_, ?_⟩
  · show endedHistory anc old.holder (old.record instruction) g.holder.id g.holder.id none
    unfold endedHistory
    rw [if_neg apart]
    exact links.self
  · intro p inside excuses owned permits
    have member : p ∈ (endChild old instruction g.loan).parents := inside
    cases endChild_links member with
    | inl kept => exact ended_of_other kept.2 (links.proven p kept.1 excuses owned permits)
    | inr retired =>
        obtain ⟨q, hq, live, e⟩ := retired
        rw [e] at permits
        have permitted : Permits w m q g.holder.cell := permits
        have alive : q.excuses = true := by
          simp only [Parent.live, Bool.and_eq_true, Option.isNone_iff_eq_none] at live
          unfold Parent.excuses
          rw [live.1]
        rw [e]
        show endedHistory anc old.holder (old.record instruction) g.holder.id q.holder
          (some (old.record instruction))
        exact ended_of_live live (links.proven q hq alive owned permitted)

end Vva.ReferentCut
