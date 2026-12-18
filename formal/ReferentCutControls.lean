import ReferentCutValues

/-!
# Controls for the cut of a stored shared reference

One parameter `w: &mut W` with `W { r: &T, x }` and `T { a }`. Each control
drops one fact of the soundness argument, keeps the others, and shows an
access the test admits that touches a cell an exclusive loan covers:

- fact 1: `w.r` points into the storage of `w` (`fact1_countermodel`);
- fact 2: the body stored `&w.x` in `w.r` (`fact2_countermodel`);
- fact 3: the test without `crossed` admits
  `let e = &mut w.r; let x = w.r.a;` (`fact3_counterexample`).

The positives show that the theorems of `ReferentCutSound` are not vacuous:
the test admits what the cut was made for, and the old test refused it.

The link controls drop what the links add:

- the link invariant: a proven link that is no descent (`link_countermodel`);
- the retired branch of `conflicts_at` (`retired_counterexample`);
- `retire_parent` at the end of a holder: a link left live names the next
  loan of that holder (`stale_link_countermodel`).

`borrow_records`, `finish_records` and `reuse_recorded` show that the holders
these controls write by hand are the ones the modeled kernel steps record.

A shared borrow that copies and a join have controls of their own:

- the footprint a copy keeps is proven for its cell and names no loan the
  copy descends from, which is why the invariant asks only links that can
  excuse (`copied_footprint_names_no_loan`);
- a link that `vacuous_parents` takes as proven is no descent on the path
  that lacked the holder, so a join keeps the invariant under
  `joinedHistory` and not under the path's history alone
  (`vacuous_join_countermodel`);
- a link one path lacked stays proven for the other path's source only, and
  a join that kept it proven for every source would break the invariant
  (`flattened_join_countermodel`);
- `same_set` on a list with a source twice accepts a list with another
  source (`sameSet_needs_distinct`).

The join is a step of `Recorded`:

- `join_recorded`: after the join of those two paths the run that never
  assigned `k` holds `h` and `w`, and the loan of `k` is listed with no
  reference. Both ledgers list the loans `merge` records;
- `vacant_write_recorded`: the test admits a write through `h` beside that
  loan, by the link `vacuous_parents` took as proven. The history the links
  are read by says `h` descends from `k`; the history of the path does not,
  and `k` holds no reference. Beside `w` the access theorem gives a descent
  on the path;
- `vacant_reuse_recorded`: the loan of `k` ends, `let e = &mut *w` takes its
  holder, and the test refuses the write through `h` that it refuses after
  `k` ended on a path that had assigned it.

A join asks a run of one path only, and `Static` of the other:

- `static_join_unreached`: `let s; if c { s = &*w.r }` in a memory where
  `w.r` holds no reference, for a run that skips the arm. Under the rule
  with a run of both paths (`RecordedBoth`) no reached state lists the loan
  of `s`, so the kernel's state after the join is none of them;
- `static_join_recorded`, `static_join_untouched`: with the arm's state
  taken as `Static` the join is a step, and so is `let t = &mut w.x` after
  it. The access theorem then says that `w.y = 1` touches no cell `t`
  covers;
- `unstatic_join_countermodel`: four states of the arm that `Static`
  refuses, one for each thing it asks, and the join with each lacks what
  the join theorems conclude;
- `both_recorded`: every state the rule with two runs reached is a state of
  `Recorded`.

A holder with several sources has two more:

- the walk with `finish_path` cut down to `inherit_parent` takes a link one
  path gathered as proven for the end of every path, and the test then
  admits a write through `h` that changes what `k` reads, where `k` was
  borrowed through `h` on the path the run took
  (`inherited_walk_countermodel`). `several_sources_admitted` and
  `several_sources_descend` are the access the kernel walk admits with the
  theorem that says why, and `reborrow_records` a borrow through such a
  holder;
- a shared borrow through such a holder: `shared_reborrow_records` where
  the holder is exclusive and the walk copies nothing, also where every
  path reads the stored `&T` and keeps no links; `copy_several_records`
  and `one_sided_copy` where the holder is shared and the walk copies, with
  the footprint of every source and a link `finish_path` leaves proven for
  one end; `copy_several_sound` is the invariant of such a copy from a
  state of `Recorded`;
- two referent names may stand for one cell and overlap nowhere, so the
  join theorem stated for the cell of a storage name fails of a referent
  name, and the walk needs it read on names (`twin_referents`).

The root filter has a control and its twin. After `let k = &mut *w; let s
= &k.x;` and the end of `k`, the shared `s` keeps the exclusive footprint
of `k`. A read of `*w.r` conflicts with it by the slot `w.r` it crosses
alone, and the root filter finds `s` by the root of that slot and the
footprint `s` retained (`retained_crossed_refused`,
`retained_root_filter`). An index that lists the footprint at the kind of
`s` misses it. With `s` ended no loan refuses the read
(`released_admitted`).

`bound_covers` before a3d1f352 had no cut. The loop rule alone used that
text. `old_pruned_access_untouched` and `old_pruned_write_unread` show that
it kept every restriction this model can state; `old_text_uncovered` shows
that its reason was false in memory; `old_text_untyped_control` shows what
it would have dropped had an exclusive loan existed inside a referent.
-/

namespace Vva.ReferentCut

/-! ## The world -/

/-- Root `r` is storage in allocation `r + 1`; allocation 0 is outside. -/
def world : World := { base := fun root => { allocation := root + 1, fields := [] } }

/-- The cell of `w.r`. -/
def slotR : Cell := { allocation := 1, fields := [0] }

/-- The cell of `w.x`. -/
def cellX : Cell := { allocation := 1, fields := [1] }

/-- A `T` outside the storage of `w`. -/
def outside : Cell := { allocation := 0, fields := [] }

/-- The caller lent `w` while `w.r` pointed outside it. -/
def lentMem : Mem := fun c => if c = slotR then Val.ref outside true else Val.data

/-- `w.r` points at `w.x`. -/
def selfMem : Mem := fun c => if c = slotR then Val.ref cellX true else Val.data

/-- `*w`. -/
def storageAll : SourceBound := { root := 0, path := [], cut := 0 }

/-- `w.r`, the place of the stored reference. -/
def storageR : SourceBound := { root := 0, path := [Proj.field 0], cut := 0 }

/-- `w.x`. -/
def storageX : SourceBound := { root := 0, path := [Proj.field 1], cut := 0 }

/-- `*w.r`, the referent, with its cut. -/
def referentName : SourceBound :=
  { root := 0, path := [Proj.field 0, Proj.deref true], cut := 2 }

/-- The cell `w` points to. -/
def cellW : Cell := { allocation := 1, fields := [] }

/-- The parameter `w`, holder 0. Its loan has no links. -/
def wholeW : Holder := { id := 0, source := storageAll, links := [], cell := cellW }

/-- A proven live link to `w`: what a borrow through `w` records. -/
def linkW : Parent := { holder := 0, retired := none, definite := true, only := [] }

/-- `let e = &mut *w`, holder 1. -/
def exclusiveAll : Holder := { id := 1, source := storageAll, links := [linkW], cell := cellW }

/-- `let e = &mut w.r`, holder 1. -/
def exclusiveR : Holder := { id := 1, source := storageR, links := [linkW], cell := slotR }

/-- `let t = w.r` where `w.r` points outside, holder 2. A copy has no links. -/
def copyOutside : Holder := { id := 2, source := referentName, links := [], cell := outside }

/-- `let t = w.r` where `w.r` points at `w.x`. -/
def copySelf : Holder := { id := 2, source := referentName, links := [], cell := cellX }

/-- The written projections of `w.r.a`. -/
def readRA : Path := [Proj.field 0, Proj.deref true, Proj.field 0]

/-- The test of `access` without the crossed storages. -/
def refusesWithoutCrossed (loan : Loan) (resolved : Resolved) (write : Bool) : Bool :=
  let pending := unexcused resolved.parents loan.holder resolved.sources
  !pending.isEmpty && conflicts loan resolved.parents pending write

/-- A name as the untyped walk spells it: no cut. This is the rule before
    the referent had a root of its own. -/
def forgetCut (s : SourceBound) : SourceBound := { s with cut := 0 }

/-- A holder whose loan was recorded under that rule. -/
def uncut (h : Holder) : Holder :=
  { h with source := forgetCut h.source, sources := h.sources.map forgetCut }

/-! ## The facts in these memories -/

/-- With no exclusive reference in memory, an owned path is a field path. -/
theorem owned_fields {m : Mem} (none : ∀ c t, m c ≠ Val.ref t false) :
    ∀ (p : Path) (c d : Cell), Owned p → addr m c p = some d →
      ∃ ns : List Nat, p = ns.map Proj.field ∧
        d = { allocation := c.allocation, fields := c.fields ++ ns }
  | [], c, d, _, h => by
      have same : c = d := by
        injection h
      refine ⟨[], rfl, ?_⟩
      rw [← same, List.append_nil]
  | Proj.field index :: p, c, d, owned, h => by
      have next : addr m (c.ext index) p = some d := h
      obtain ⟨ns, hp, hd⟩ := owned_fields none p (c.ext index) d (owned_tail owned) next
      refine ⟨index :: ns, by rw [hp]; rfl, ?_⟩
      rw [hd]
      show ({ allocation := c.allocation, fields := (c.fields ++ [index]) ++ ns } : Cell) = _
      rw [List.append_assoc]
      rfl
  | Proj.deref true :: p, _, _, owned, _ => absurd rfl (owned_head owned)
  | Proj.deref false :: p, c, d, _, h => by
      have unfolded :
          (match m c with
            | Val.ref target kind => if kind = false then addr m target p else Option.none
            | Val.data => Option.none) = some d := h
      cases hm : m c with
      | data =>
          rw [hm] at unfolded
          cases unfolded
      | ref target kind =>
          cases kind with
          | false => exact absurd hm (none c target)
          | true =>
              rw [hm] at unfolded
              cases unfolded

theorem map_field_injective :
    ∀ (xs ys : List Nat), xs.map Proj.field = ys.map Proj.field → xs = ys
  | [], [], _ => rfl
  | [], _ :: _, h => by cases h
  | _ :: _, [], h => by cases h
  | x :: xs, y :: ys, h => by
      have h' : Proj.field x :: xs.map Proj.field = Proj.field y :: ys.map Proj.field := h
      injection h' with hxy hrest
      injection hxy with hx
      rw [hx, map_field_injective xs ys hrest]

/-- With no exclusive reference in memory the storage of `world` is a tree. -/
theorem unique_of_no_exclusive {m : Mem} (none : ∀ c t, m c ≠ Val.ref t false) :
    Unique world m := by
  intro r₁ r₂ p q c hp hq dp dq
  obtain ⟨ns₁, ep, ec₁⟩ := owned_fields none p _ c hp dp
  obtain ⟨ns₂, eq, ec₂⟩ := owned_fields none q _ c hq dq
  rw [ec₁] at ec₂
  injection ec₂ with halloc hfields
  have roots : r₁ = r₂ := Nat.succ.inj halloc
  have fields : ns₁ = ns₂ := by
    have h : ([] : List Nat) ++ ns₁ = [] ++ ns₂ := hfields
    exact h
  refine ⟨roots, ?_⟩
  rw [ep, eq, fields]

theorem lentMem_no_exclusive : ∀ c t, lentMem c ≠ Val.ref t false := by
  intro c t h
  unfold lentMem at h
  by_cases hc : c = slotR
  · rw [if_pos hc] at h
    injection h with _ kind
    cases kind
  · rw [if_neg hc] at h
    cases h

theorem selfMem_no_exclusive : ∀ c t, selfMem c ≠ Val.ref t false := by
  intro c t h
  unfold selfMem at h
  by_cases hc : c = slotR
  · rw [if_pos hc] at h
    injection h with _ kind
    cases kind
  · rw [if_neg hc] at h
    cases h

/-- From the outside allocation `lentMem` leads nowhere else. -/
theorem lentMem_outside :
    ∀ (t : Path) (c d : Cell), c.allocation = 0 → addr lentMem c t = some d →
      d.allocation = 0
  | [], c, d, hc, h => by
      have same : c = d := by
        injection h
      rw [← same]
      exact hc
  | Proj.field index :: t, c, d, hc, h => by
      have next : addr lentMem (c.ext index) t = some d := h
      exact lentMem_outside t (c.ext index) d hc next
  | Proj.deref shared :: t, c, d, hc, h => by
      have unfolded :
          (match lentMem c with
            | Val.ref target kind => if kind = shared then addr lentMem target t else Option.none
            | Val.data => Option.none) = some d := h
      have plain : lentMem c = Val.data := by
        unfold lentMem
        have other : c ≠ slotR := by
          intro e
          rw [e] at hc
          cases hc
        rw [if_neg other]
      rw [plain] at unfolded
      cases unfolded

/-- Fact 1 holds in `lentMem`. -/
theorem lentMem_lent : Lent world lentMem := by
  intro r₁ r₂ s t x c hs hx ds dx
  unfold den at ds dx
  rw [addr_append] at ds
  cases hstore : addr lentMem (world.base r₁) s with
  | none =>
      rw [hstore] at ds
      cases ds
  | some slot =>
      rw [hstore] at ds
      have read :
          (match lentMem slot with
            | Val.ref target kind =>
                if kind = true then addr lentMem target t else Option.none
            | Val.data => Option.none) = some c := ds
      have reached : c.allocation = 0 := by
        unfold lentMem at read
        by_cases hslot : slot = slotR
        · rw [if_pos hslot] at read
          exact lentMem_outside t outside c rfl read
        · rw [if_neg hslot] at read
          cases read
      obtain ⟨ns, _, ec⟩ := owned_fields lentMem_no_exclusive x _ c hx dx
      rw [ec] at reached
      cases reached

theorem stable_refl (w : World) (m : Mem) : Stable w m m := fun _ _ => rfl

/-- Fact 1 fails in `selfMem`: the referent `*w.r` is the cell of `w.x`. -/
theorem selfMem_not_lent : ¬ Lent world selfMem := by
  intro lent
  exact lent 0 0 [Proj.field 0] [] [Proj.field 1] cellX (by decide) (by decide) rfl rfl

/-- `selfMem` is `lentMem` after the write `w.r = &w.x`. -/
theorem selfMem_written : selfMem = update lentMem slotR (Val.ref cellX true) := by
  funext c
  unfold selfMem update lentMem
  by_cases hc : c = slotR
  · rw [if_pos hc, if_pos hc]
  · rw [if_neg hc, if_neg hc, if_neg hc]

/-! ## Fact 3: the crossed storage -/

/-- `let e = &mut w.r; let x = w.r.a;` with every other fact in force. The
    read touches the cell of `w.r`, which `e` covers. The test refuses it by
    the crossed storage alone: without that clause it is admitted. -/
theorem fact3_counterexample :
    Unique world lentMem ∧ Lent world lentMem ∧ Stable world lentMem lentMem ∧
    Names world lentMem exclusiveR ∧ Names world lentMem wholeW ∧
    WellCut exclusiveR.source ∧ wholeW.Sourced ∧ Owned exclusiveR.source.path ∧
    refuses (exclusiveR.loan true) (wholeW.place readRA) false = true ∧
    refusesWithoutCrossed (exclusiveR.loan true) (wholeW.place readRA) false = false ∧
    Touches lentMem wholeW readRA slotR ∧ Covers lentMem exclusiveR slotR :=
  ⟨unique_of_no_exclusive lentMem_no_exclusive, lentMem_lent, stable_refl _ _,
    rfl, rfl, rfl, sourced_single rfl rfl, by decide, by decide, by decide,
    Or.inl ⟨[Proj.field 0], true, [Proj.field 0], rfl, rfl⟩,
    ⟨[], owned_nil, rfl⟩⟩

/-- The crossed storage the test checks is the place of the reference. -/
theorem fact3_crossed :
    wholeW.place readRA =
      { sources := [{ root := 0, path := readRA, cut := 2 }]
        parents := [linkW]
        crossed := [({ root := 0, path := readRA, cut := 2 }, storageR)] } := by
  decide

/-! ## Fact 1: the referent is not inside the storage -/

/-- `w.r` points at `w.x`; `let t = w.r; let e = &mut *w;` and a read of
    `*t`. Every hypothesis of `admitted_access_untouched` holds except fact 1,
    the test admits the read, and the read touches `w.x`, which `e` covers. -/
theorem fact1_countermodel :
    Unique world selfMem ∧ ¬ Lent world selfMem ∧ Stable world selfMem selfMem ∧
    Names world selfMem exclusiveAll ∧ Names world selfMem copySelf ∧
    WellCut exclusiveAll.source ∧ copySelf.Sourced ∧ Owned exclusiveAll.source.path ∧
    refuses (exclusiveAll.loan true) (copySelf.place []) false = false ∧
    Touches selfMem copySelf [] cellX ∧ Covers selfMem exclusiveAll cellX :=
  ⟨unique_of_no_exclusive selfMem_no_exclusive, selfMem_not_lent, stable_refl _ _,
    rfl, rfl, rfl, sourced_single rfl rfl, by decide, by decide,
    Or.inr ⟨[], rfl⟩,
    ⟨[Proj.field 1], by decide, rfl⟩⟩

/-- The callee of `origin_parameter_self_reference`: `let t = w.r; w.x = 5;`
    and a read of `*t`. The test admits the write beside `t`, and without
    fact 1 the write changes the cell `t` reads. -/
theorem fact1_write_countermodel :
    refuses (copySelf.loan false) (wholeW.place [Proj.field 1]) true = false ∧
    Owned (wholeW.source.path ++ [Proj.field 1]) ∧
    Writes selfMem wholeW [Proj.field 1] cellX ∧ Reads selfMem copySelf cellX :=
  ⟨by decide, by decide, ⟨[], owned_nil, rfl⟩, ⟨[], rfl⟩⟩

/-- The rule before the cut did not rest on fact 1 here: it refused the read. -/
theorem fact1_old_rule_refuses :
    refuses (exclusiveAll.loan true) ((uncut copySelf).place []) false = true := by
  decide

/-! ## Fact 2: a stored reference keeps its referent -/

/-- Facts 0 and 1 hold at entry. The body then stores `&w.x` in `w.r`, a
    write `check_external_write` refuses. After it the name `*w.r` no longer
    means its entry referent: a copy `let t = w.r` holds what the name means
    now, the test admits a read of `*t` beside `let e = &mut *w`, and the
    read touches `w.x`, which `e` covers. -/
theorem fact2_countermodel :
    Unique world lentMem ∧ Lent world lentMem ∧
    selfMem = update lentMem slotR (Val.ref cellX true) ∧
    checkExternalWrite storageR true [storageX] = false ∧
    ¬ Stable world lentMem selfMem ∧
    Names world lentMem exclusiveAll ∧ Names world selfMem copySelf ∧
    ¬ Names world lentMem copySelf ∧
    WellCut exclusiveAll.source ∧ copySelf.Sourced ∧ Owned exclusiveAll.source.path ∧
    refuses (exclusiveAll.loan true) (copySelf.place []) false = false ∧
    Touches selfMem copySelf [] cellX ∧ Covers selfMem exclusiveAll cellX :=
  ⟨unique_of_no_exclusive lentMem_no_exclusive, lentMem_lent, selfMem_written,
    by decide,
    fun stable => by
      have moved := stable 0 [Proj.field 0, Proj.deref true]
      have now : den world selfMem 0 [Proj.field 0, Proj.deref true] = some cellX := rfl
      have entry : den world lentMem 0 [Proj.field 0, Proj.deref true] = some outside := rfl
      rw [now, entry] at moved
      revert moved
      decide,
    rfl, rfl,
    fun names => by
      have entry : den world lentMem 0 [Proj.field 0, Proj.deref true] = some outside := rfl
      have held : den world lentMem 0 [Proj.field 0, Proj.deref true] = some cellX := names
      rw [entry] at held
      revert held
      decide,
    rfl, sourced_single rfl rfl, by decide, by decide,
    Or.inr ⟨[], rfl⟩,
    ⟨[Proj.field 1], by decide, rfl⟩⟩

/-- The write `check_external_write` accepts is the one that changes
    nothing: `let t = w.r; w.r = t;`. -/
theorem write_back_accepted :
    checkExternalWrite storageR true [copyOutside.source] = true ∧
    update lentMem slotR (Val.ref copyOutside.cell true) = lentMem :=
  ⟨by decide,
    external_write_same (w := world) (entry := lentMem) (stable_refl _ _)
      (target := storageR) (slot := slotR) rfl rfl (by decide)⟩

/-! ## Positives -/

/-- The name the kernel gives a copy of `w.r` is the referent with its cut. -/
theorem copy_named : copiedSource storageAll [Proj.field 0, Proj.deref true] = referentName := by
  decide

/-- `let t = w.r; let e = &mut *w;` and a read of `t.a`: the cut admits it
    and the rule before the cut refused it. -/
theorem copy_reborrow_admitted :
    refuses (exclusiveAll.loan true) (copyOutside.place [Proj.field 0]) false = false ∧
    refuses (exclusiveAll.loan true) ((uncut copyOutside).place [Proj.field 0]) false =
      true := by
  decide

/-- That read touches nothing `e` covers. -/
theorem copy_reborrow_untouched :
    ∀ d, Touches lentMem copyOutside [Proj.field 0] d → ¬ Covers lentMem exclusiveAll d :=
  unlinked_access_untouched (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent
    (stable_refl _ _) (g := exclusiveAll) (h := copyOutside) rfl rfl rfl (List.Mem.head _)
    (sourced_single rfl rfl) (by decide) rfl (by decide) copy_reborrow_admitted.1

/-- `let t = w.r;` and a write of `w.r` or of `w.x` while `t` lives: the cut
    admits both and the rule before the cut refused the first. -/
theorem storage_write_admitted :
    refuses (copyOutside.loan false) (wholeW.place [Proj.field 0]) true = false ∧
    refuses (copyOutside.loan false) (wholeW.place [Proj.field 1]) true = false ∧
    refuses ((uncut copyOutside).loan false) (wholeW.place [Proj.field 0]) true = true := by
  decide

/-- The write of `w.r` changes nothing `t` may read. -/
theorem storage_write_unread :
    ∀ d, Writes lentMem wholeW [Proj.field 0] d → ¬ Reads lentMem copyOutside d :=
  unlinked_write_unread (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent
    (stable_refl _ _) (g := copyOutside) (h := wholeW) rfl rfl rfl (List.Mem.head _)
    (sourced_single rfl rfl) (by decide) rfl (by decide) storage_write_admitted.1

/-- The removed overlap in memory: `*w` and `*w.r` share no cell. -/
theorem storage_and_referent_apart :
    holdsReference storageAll referentName = true ∧
    ∀ d, (∃ e, Owned e ∧ den world lentMem 0 e = some d) →
      ¬ (∃ e, den world lentMem 0 ([Proj.field 0, Proj.deref true] ++ e) = some d) :=
  ⟨by decide,
    cut_separation lentMem_lent (stable_refl _ _) (a := storageAll) (b := referentName)
      rfl (by decide)⟩

/-! ## Links: the excuse -/

/-- A proven live link to `e`. -/
def linkE : Parent := { holder := 1, retired := none, definite := true, only := [] }

/-- What `let k = &mut *w` retired with when it ended at instruction 7. -/
def endedK : RetiredLoan := { instruction := some 7, sources := [storageAll], mutable := true }

/-- The retired link a reference borrowed through `k` keeps. -/
def retiredK : Parent := { holder := 1, retired := some endedK, definite := true, only := [] }

/-- `let f = &mut e.x`, holder 3: borrowed through `e`, which was borrowed
    through `w`. -/
def reborrowX : Holder := { id := 3, source := storageX, links := [linkE, linkW], cell := cellX }

/-- Holder 4: a reference to `w.x` whose loan carries a proven link to `e`
    although it was not borrowed through `e`. -/
def stray : Holder := { id := 4, source := storageX, links := [linkE], cell := cellX }

/-- `let g = &mut k.x`, holder 5, after `k` ended. -/
def laterX : Holder := { id := 5, source := storageX, links := [retiredK, linkW], cell := cellX }

/-- `let g2 = &mut k.r`, holder 6, after `k` ended. -/
def laterR : Holder := { id := 6, source := storageR, links := [retiredK, linkW], cell := slotR }

/-- The history of these programs: every reference descends from its own
    loan, and from the loans it was borrowed through. -/
def history : Ancestry := fun child holder retired =>
  (child = holder ∧ retired = none) ∨
    (child, holder, retired) ∈
      [(1, 0, none), (3, 1, none), (3, 0, none), (5, 0, none), (5, 1, some endedK),
       (6, 0, none), (6, 1, some endedK)]

theorem reborrow_links : LinkSound world lentMem history reborrowX := by
  refine ⟨Or.inl ⟨rfl, rfl⟩, ?_⟩
  intro p inside _ _ _
  have listed : p ∈ [linkE, linkW] := inside
  cases listed with
  | head => exact Or.inr (by decide)
  | tail _ rest =>
      cases rest with
      | head => exact Or.inr (by decide)
      | tail _ none => cases none

theorem later_links : LinkSound world lentMem history laterX := by
  refine ⟨Or.inl ⟨rfl, rfl⟩, ?_⟩
  intro p inside _ _ _
  have listed : p ∈ [retiredK, linkW] := inside
  cases listed with
  | head => exact Or.inr (by decide)
  | tail _ rest =>
      cases rest with
      | head => exact Or.inr (by decide)
      | tail _ none => cases none

/-- `let e = &mut *w; let f = &mut e.x;` and a write of `*f`: the link to `e`
    excuses it, and without the link the test refuses it. -/
theorem reborrow_admitted :
    refuses (exclusiveAll.loan true) (reborrowX.place []) true = false ∧
    refuses (exclusiveAll.loan true) ({ reborrowX with links := [] }.place []) true =
      true := by
  decide

/-- That write touches `w.x`, which `e` covers, and the theorem says why it
    may: `f` descends from the loan of `e`. -/
theorem reborrow_descends :
    Touches lentMem reborrowX [] cellX ∧ Covers lentMem exclusiveAll cellX ∧
    history 3 1 none :=
  ⟨Or.inr ⟨[], rfl⟩, ⟨[Proj.field 1], by decide, rfl⟩,
    admitted_access_untouched (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent
      (stable_refl _ _) (g := exclusiveAll) (h := reborrowX) (loan := exclusiveAll.loan true)
      rfl rfl rfl (sourced_single rfl rfl) (by decide) (List.Mem.head _) rfl reborrow_links
      reborrow_admitted.1
      cellX (Or.inr ⟨[], rfl⟩) ⟨[Proj.field 1], by decide, rfl⟩⟩

theorem stray_no_descent : ¬ history 4 1 none := by
  unfold history
  decide

/-- The link invariant dropped. Every other hypothesis of
    `admitted_access_untouched` holds. The loan of holder 4 carries a proven
    link to `e` that is no descent, the test admits a read through it, and
    the read touches `w.x`, which `e` covers. -/
theorem link_countermodel :
    Unique world lentMem ∧ Lent world lentMem ∧ Stable world lentMem lentMem ∧
    Names world lentMem exclusiveAll ∧ Names world lentMem stray ∧
    WellCut exclusiveAll.source ∧ stray.Sourced ∧ Owned exclusiveAll.source.path ∧
    history 4 4 none ∧ ¬ LinkSound world lentMem history stray ∧
    refuses (exclusiveAll.loan true) (stray.place []) false = false ∧
    Touches lentMem stray [] cellX ∧ Covers lentMem exclusiveAll cellX ∧
    ¬ history 4 1 none :=
  ⟨unique_of_no_exclusive lentMem_no_exclusive, lentMem_lent, stable_refl _ _,
    rfl, rfl, rfl, sourced_single rfl rfl, by decide, Or.inl ⟨rfl, rfl⟩,
    fun links =>
      stray_no_descent
        (links.proven linkE (List.Mem.head _) rfl (by decide) ⟨rfl, Or.inl rfl⟩),
    by decide, Or.inr ⟨[], rfl⟩, ⟨[Proj.field 1], by decide, rfl⟩, stray_no_descent⟩

/-! ## Links: the retired footprint -/

/-- `conflicts_at` cut down to its first clause: the loan's own sources. -/
def ownClash (loan : Loan) (storage : SourceBound) (write : Bool) : Bool :=
  (write || loan.mutable) && overlapsBound storage loan.sources

/-- The test of `access` without the retired footprints. -/
def refusesOwnSources (loan : Loan) (resolved : Resolved) (write : Bool) : Bool :=
  let pending := unexcused resolved.parents loan.holder resolved.sources
  !pending.isEmpty &&
    (pending.any (fun source => ownClash loan source write) ||
      resolved.crossed.any (fun entry =>
        !resolved.parents.any (fun p => p.live loan.holder && p.covers entry.1) &&
          ownClash loan entry.2 write))

theorem whole_no_descent : ¬ history 0 5 none ∧ ¬ history 0 1 (some endedK) := by
  unfold history
  decide

/-- `let k = &mut *w; let g = &mut k.x;`, then `k` ends and `w.r` is read
    through `w`. The loan of `g` names `w.x` alone and retains the footprint
    of `k`. The read touches `w.r`, which `k` covered. The test refuses it by
    the retired footprint alone: without that branch it is admitted. -/
theorem retired_counterexample :
    Unique world lentMem ∧ Lent world lentMem ∧ Stable world lentMem lentMem ∧
    Names world lentMem exclusiveAll ∧ Names world lentMem wholeW ∧
    WellCut exclusiveAll.source ∧ wholeW.Sourced ∧ Owned exclusiveAll.source.path ∧
    retiredK ∈ (laterX.loan true).parents ∧ exclusiveAll.source ∈ endedK.sources ∧
    LinkSound world lentMem history wholeW ∧
    refuses (laterX.loan true) (wholeW.place [Proj.field 0]) false = true ∧
    refusesOwnSources (laterX.loan true) (wholeW.place [Proj.field 0]) false = false ∧
    Touches lentMem wholeW [Proj.field 0] slotR ∧ Covers lentMem exclusiveAll slotR ∧
    ¬ history 0 5 none ∧ ¬ history 0 1 (some endedK) :=
  ⟨unique_of_no_exclusive lentMem_no_exclusive, lentMem_lent, stable_refl _ _,
    rfl, rfl, rfl, sourced_single rfl rfl, by decide, List.Mem.head _, List.Mem.head _,
    ⟨Or.inl ⟨rfl, rfl⟩, fun _ inside => by cases inside⟩,
    by decide, by decide, Or.inr ⟨[], rfl⟩, ⟨[Proj.field 0], by decide, rfl⟩,
    whole_no_descent.1, whole_no_descent.2⟩

/-- Two references borrowed through `k` and alive after it: a write through
    one beside the other is excused by the link each keeps to the ended
    loan. Without that link the test refuses it. A footprint that names no
    ended loan, as a copied shared reference leaves, excuses nothing. -/
theorem sibling_excused :
    refuses (laterR.loan true) (laterX.place []) true = false ∧
    refuses (laterR.loan true) ({ laterX with links := [linkW] }.place []) true = true ∧
    refuses
      ({ laterR with links :=
          [{ retiredK with retired := some { endedK with instruction := none } }] }.loan true)
      ({ laterX with links :=
          [{ retiredK with retired := some { endedK with instruction := none } }] }.place [])
      true = true := by
  decide

/-- That write changes `w.x`, which `k` could read, and the theorem says why
    it may: the writer descends from the other holder or from `k`. -/
theorem sibling_descends :
    Writes lentMem laterX [] cellX ∧ Reads lentMem exclusiveAll cellX ∧
    (history 5 6 none ∨ history 5 1 (some endedK)) :=
  ⟨⟨[], owned_nil, rfl⟩, ⟨[Proj.field 1], rfl⟩,
    retired_write_unread (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent
      (stable_refl _ _) (k := exclusiveAll) (h := laterX) (loan := laterR.loan true)
      (q := retiredK) (old := endedK) rfl rfl rfl (sourced_single rfl rfl) (by decide)
      (List.Mem.head _) rfl
      (List.Mem.head _) later_links sibling_excused.1 cellX ⟨[], owned_nil, rfl⟩
      ⟨[Proj.field 1], rfl⟩⟩

/-! ## Links: how a loan comes by them -/

/-- `recorded_kept` in the memory of the controls: it is a tree and the
    caller lent it. -/
theorem lent_kept {l : Ledger} (recorded : Recorded world lentMem l) : Kept world lentMem l :=
  recorded_kept (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent recorded

/-- The parameter `w`, lent exclusively. -/
def heldW : Held := { holder := wholeW, mutable := true }

/-- `let e = &mut *w`, holder 1. -/
def heldE : Held := { holder := exclusiveAll, mutable := true }

/-- `let g = &mut k.x`, holder 5, while `k` in holder 1 lives. -/
def earlierX : Holder := { id := 5, source := storageX, links := [linkE, linkW], cell := cellX }

/-- The holders written by hand above are what `Op::Borrow` records:
    `let e = &mut *w`, then `let f = &mut e.x` and `let g = &mut k.x`. -/
theorem borrow_records :
    heldW.borrow [] 1 true cellW = heldE ∧
    heldE.borrow [Proj.field 1] 3 true cellX = { holder := reborrowX, mutable := true } ∧
    heldE.borrow [Proj.field 1] 5 true cellX = { holder := earlierX, mutable := true } := by
  decide

/-- The end of `k` at instruction 7 leaves `g` as `laterX`: its link to `k`
    names the ended loan. A holder with no link to `k` is left as it was. -/
theorem finish_records :
    Held.outlive heldE.loan 7 { holder := earlierX, mutable := true } =
      { holder := laterX, mutable := true } ∧
    Held.outlive heldE.loan 7 heldW = heldW := by
  decide

/-- At entry: the parameter `w` alone. -/
def entryLedger : Ledger :=
  { held := [heldW], anc := fun child holder retired => child = holder ∧ retired = none }

/-- `let k = &mut *w; let g = &mut k.x;`, then `k` ends at instruction 7 and
    `let e = &mut *w` takes its holder. -/
def reuseLedger : Ledger :=
  (((entryLedger.borrow heldW [] 1 true cellW).borrow heldE [Proj.field 1] 5 true cellX).finish
    heldE.loan 7).borrow heldW [] 1 true cellW

theorem entry_recorded : Recorded world lentMem entryLedger :=
  Recorded.entry [heldW] (by decide) (by
    intro g hg
    simp only [List.mem_singleton] at hg
    rw [hg]
    exact ⟨rfl, rfl, rfl, rfl⟩)

/-- That program is a loan state of the model, and the kernel holds `e`,
    `g` with its retired link, and `w`. -/
theorem reuse_recorded :
    Recorded world lentMem reuseLedger ∧
    reuseLedger.held = [heldE, { holder := laterX, mutable := true }, heldW] := by
  have first :=
    Recorded.borrow heldW [] 1 true cellW entry_recorded (Or.inl (List.Mem.head _)) (by decide)
      (by decide) rfl
  have second :=
    Recorded.borrow heldE [Proj.field 1] 5 true cellX first (Or.inl (by decide)) (by decide)
      (by decide) rfl
  have third := Recorded.finish heldE.loan 7 second (by decide)
  exact ⟨Recorded.borrow heldW [] 1 true cellW third (Or.inl (by decide)) (by decide)
      (by decide) rfl, by decide⟩

/-- Its history: `g` descends from its own loan, from the ended loan of `k`
    and from `w`, and not from the loan `e` holds now. -/
theorem reuse_history :
    reuseLedger.anc 5 5 none ∧ reuseLedger.anc 5 1 (some endedK) ∧ reuseLedger.anc 5 0 none ∧
    ¬ reuseLedger.anc 5 1 none :=
  ⟨Or.inl ⟨rfl, rfl⟩, Or.inr ⟨rfl, Or.inr (Or.inl ⟨rfl, rfl⟩)⟩,
    Or.inr (Or.inr ⟨rfl, rfl⟩), fun descends => descends⟩

/-- The end of a holder without `retire_parent`. `k` ended, `e` took its
    holder, and `g` kept its link to that holder live. The link now names
    the loan of `e`, which `g` was not borrowed through. Every other
    hypothesis of `admitted_write_unread` holds, the invariant fails, the
    test admits a write through `g`, and the write changes `w.x`, which `e`
    covers. With the link retired, as the kernel leaves it, the invariant
    holds by `recorded_kept` and the test refuses the write. -/
theorem stale_link_countermodel :
    Unique world lentMem ∧ Lent world lentMem ∧ Stable world lentMem lentMem ∧
    Names world lentMem exclusiveAll ∧ Names world lentMem earlierX ∧
    WellCut exclusiveAll.source ∧ earlierX.Sourced ∧
    Owned (earlierX.source.path ++ []) ∧
    reuseLedger.anc 5 5 none ∧ ¬ LinkSound world lentMem reuseLedger.anc earlierX ∧
    refuses (exclusiveAll.loan true) (earlierX.place []) true = false ∧
    Writes lentMem earlierX [] cellX ∧ Covers lentMem exclusiveAll cellX ∧
    ¬ reuseLedger.anc 5 1 none ∧
    LinkSound world lentMem reuseLedger.anc laterX ∧
    refuses (exclusiveAll.loan true) (laterX.place []) true = true :=
  ⟨unique_of_no_exclusive lentMem_no_exclusive, lentMem_lent, stable_refl _ _,
    rfl, rfl, rfl, sourced_single rfl rfl, by decide, reuse_history.1,
    fun links =>
      reuse_history.2.2.2
        (links.proven linkE (List.Mem.head _) rfl (by decide) ⟨rfl, Or.inl rfl⟩),
    by decide, ⟨[], owned_nil, rfl⟩, ⟨[Proj.field 1], by decide, rfl⟩, reuse_history.2.2.2,
    (lent_kept reuse_recorded.1).sound { holder := laterX, mutable := true } (by decide),
    by decide⟩

/-! ## Links: a shared borrow that copies -/

/-- `let s = &*w`, holder 10: a shared borrow through the exclusive `w`. -/
def sharedAll : Holder := { id := 10, source := storageAll, links := [linkW], cell := cellW }

def heldS : Held := { holder := sharedAll, mutable := false }

/-- The footprint a copy of the reference in `s` keeps: the loan of `s`,
    with no instruction. -/
def footprintS : RetiredLoan := { instruction := none, sources := [storageAll], mutable := false }

def copiedS : Parent := { holder := 10, retired := some footprintS, definite := true, only := [] }

/-- `let t = &s.x`, holder 11: the shared borrow copies the reference in
    `s`. It keeps the footprint of `s` and the links of `s`, and no live
    link to `s`. -/
def copyX : Holder := { id := 11, source := storageX, links := [copiedS, linkW], cell := cellX }

/-- These holders are what the modeled `Op::Borrow` records. -/
theorem copy_records :
    heldW.borrow [] 10 false cellW = heldS ∧
    heldS.borrow [Proj.field 1] 11 false cellX = { holder := copyX, mutable := false } := by
  decide

/-- `let s = &*w; let t = &s.x;`. -/
def copyLedger : Ledger :=
  (entryLedger.borrow heldW [] 10 false cellW).borrow heldS [Proj.field 1] 11 false cellX

theorem copy_recorded :
    Recorded world lentMem copyLedger ∧
    copyLedger.held = [{ holder := copyX, mutable := false }, heldS, heldW] := by
  have first :=
    Recorded.borrow heldW [] 10 false cellW entry_recorded (Or.inl (List.Mem.head _)) (by decide)
      (by decide) rfl
  exact ⟨Recorded.borrow heldS [Proj.field 1] 11 false cellX first (Or.inl (by decide)) (by decide)
      (by decide) rfl,
    by decide⟩

theorem copy_no_descent : ¬ copyLedger.anc 11 10 (some footprintS) := by
  intro descends
  have unfolded :
      (10 = 11 ∧ some footprintS = none) ∨
        ((10 = 10 ∧ some footprintS = none) ∨ (0 = 10 ∧ some footprintS = none)) :=
    descends
  cases unfolded with
  | inl h => cases h.2
  | inr h =>
      cases h with
      | inl h => cases h.2
      | inr h => cases h.2

/-- Why the invariant asks only links that can excuse. The copy is a loan
    state of the model and has the invariant. The footprint it keeps is
    proven for the cell it points to, cannot excuse, and names no loan the
    copy descends from: the copy descends from the loan of `s` and from `w`.
    The invariant asked of every proven link fails here. -/
theorem copied_footprint_names_no_loan :
    LinkSound world lentMem copyLedger.anc copyX ∧
    copiedS ∈ copyX.links ∧ Permits world lentMem copiedS copyX.cell ∧
    copiedS.excuses = false ∧ ¬ copyLedger.anc 11 10 (some footprintS) ∧
    copyLedger.anc 11 10 none ∧ copyLedger.anc 11 0 none :=
  ⟨(lent_kept copy_recorded.1).sound { holder := copyX, mutable := false } (by decide),
    List.Mem.head _, ⟨rfl, Or.inl rfl⟩, rfl, copy_no_descent,
    Or.inr (Or.inl ⟨rfl, rfl⟩), Or.inr (Or.inr ⟨rfl, rfl⟩)⟩

/-! ## Links: a join -/

/-- `let k = &mut *w; let h = &mut k.x;`: the path that borrows through `k`,
    holder 1. `h` is `earlierX`, holder 5. -/
def throughLedger : Ledger :=
  (entryLedger.borrow heldW [] 1 true cellW).borrow heldE [Proj.field 1] 5 true cellX

theorem through_recorded :
    Recorded world lentMem throughLedger ∧
    throughLedger.held = [{ holder := earlierX, mutable := true }, heldE, heldW] := by
  have first :=
    Recorded.borrow heldW [] 1 true cellW entry_recorded (Or.inl (List.Mem.head _)) (by decide)
      (by decide) rfl
  exact ⟨Recorded.borrow heldE [Proj.field 1] 5 true cellX first (Or.inl (by decide)) (by decide)
      (by decide) rfl,
    by decide⟩

theorem through_sound :
    LoanSound world lentMem throughLedger.anc (earlierX.loan true) cellX :=
  (loanSound_iff true (by decide)).mpr
    ((lent_kept through_recorded.1).sound { holder := earlierX, mutable := true }
      (by decide))

/-- `let h = &mut w.x`, holder 5, on a path that never assigned `k`. -/
def directX : Holder := { id := 5, source := storageX, links := [linkW], cell := cellX }

def directLedger : Ledger := entryLedger.borrow heldW [Proj.field 1] 5 true cellX

theorem direct_recorded :
    Recorded world lentMem directLedger ∧
    directLedger.held = [{ holder := directX, mutable := true }, heldW] :=
  ⟨Recorded.borrow heldW [Proj.field 1] 5 true cellX entry_recorded (Or.inl (List.Mem.head _))
      (by decide) (by decide) rfl,
    by decide⟩

theorem direct_sound : LoanSound world lentMem directLedger.anc (directX.loan true) cellX :=
  (loanSound_iff true (by decide)).mpr
    ((lent_kept direct_recorded.1).sound { holder := directX, mutable := true } (by decide))

theorem direct_no_descent : ¬ directLedger.anc 5 1 none := by
  intro descends
  have unfolded :
      (1 = 5 ∧ (none : Option RetiredLoan) = none) ∨
        (0 = 1 ∧ (none : Option RetiredLoan) = none) := descends
  cases unfolded with
  | inl h => exact absurd h.1 (by decide)
  | inr h => exact absurd h.1 (by decide)

theorem storageX_cut : ∀ t ∈ [storageX], WellCut t := by
  intro t member
  simp only [List.mem_singleton] at member
  rw [member]
  rfl

theorem storageR_cut : ∀ t ∈ [storageR], WellCut t := by
  intro t member
  simp only [List.mem_singleton] at member
  rw [member]
  rfl

theorem through_live :
    ∀ p ∈ (earlierX.loan true).parents, p.retired = none → p.holder ∈ [0, 1, 5] := by
  intro p member _
  have listed : p ∈ [linkE, linkW] := member
  cases listed with
  | head => decide
  | tail _ rest =>
      cases rest with
      | head => decide
      | tail _ none => cases none

/-- The join of those two paths, where the path without `k` holds no loan
    for it: `vacuous_parents` takes the link to `k` as proven there, and the
    joined loan of `h` keeps it proven for every source. -/
theorem vacuous_join :
    joinLoan (earlierX.loan true) (directX.loan true) [0, 1, 5] [0, 5] = earlierX.loan true := by
  decide

/-- A join does not keep the invariant under the history of a path alone.
    On the path that never assigned `k`, `h` has the invariant and descends
    from no loan of `k`. The joined loan carries a link to `k` that is
    proven for the cell `h` points to, so the invariant fails under that
    path's history. It holds under `joinedHistory`: `k` holds a loan after
    the join and held no reference on this path. -/
theorem vacuous_join_countermodel :
    LoanSound world lentMem directLedger.anc (directX.loan true) cellX ∧
    linkE ∈ (joinLoan (earlierX.loan true) (directX.loan true) [0, 1, 5] [0, 5]).parents ∧
    Permits world lentMem linkE cellX ∧ ¬ directLedger.anc 5 1 none ∧
    ¬ LoanSound world lentMem directLedger.anc
        (joinLoan (earlierX.loan true) (directX.loan true) [0, 1, 5] [0, 5]) cellX ∧
    LoanSound world lentMem
      (joinedHistory directLedger.anc (fun k => k ∉ [0, 5] ∧ k ∈ [0, 1, 5]))
      (joinLoan (earlierX.loan true) (directX.loan true) [0, 1, 5] [0, 5]) cellX ∧
    (1 ∉ [0, 5] ∧ 1 ∈ [0, 1, 5]) :=
  ⟨direct_sound, by decide, ⟨rfl, Or.inl rfl⟩, direct_no_descent,
    fun sound => direct_no_descent (sound.proven linkE (by decide) rfl ⟨rfl, Or.inl rfl⟩),
    joinLoan_right_sound (left := earlierX.loan true) (right := directX.loan true)
      (s := storageX) (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent rfl
      storageX_cut through_live (List.Mem.head _) (by decide) rfl rfl direct_sound,
    by decide⟩

/-- After that join the access theorem applies with no link assumption. On
    the path that never assigned `k`, `h` keeps `w.x` as its one source and
    is `earlierX` with the joined links. The test admits a write through it
    beside the loan the join keeps for `k`, and the theorem gives the
    exception: `h` descends from the loan of `k` in the joined history. On
    this path that is no descent: `k` holds no reference here. -/
theorem joined_write_vacuous :
    directX.joined (joinLoan (earlierX.loan true) (directX.loan true) [0, 1, 5] [0, 5]) =
      earlierX ∧
    refuses (exclusiveAll.loan true) (earlierX.place []) true = false ∧
    Writes lentMem earlierX [] cellX ∧ Reads lentMem exclusiveAll cellX ∧
    joinedHistory directLedger.anc (fun k => k ∉ [0, 5] ∧ k ∈ [0, 1, 5]) 5 1 none ∧
    ¬ directLedger.anc 5 1 none :=
  ⟨by decide, by decide, ⟨[], owned_nil, rfl⟩, ⟨[Proj.field 1], rfl⟩,
    admitted_write_unread (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent
      (stable_refl _ _) (g := exclusiveAll)
      (h := directX.joined (joinLoan (earlierX.loan true) (directX.loan true) [0, 1, 5] [0, 5]))
      (loan := exclusiveAll.loan true) (rest := []) rfl rfl rfl
      (joined_sourced_right true [0, 1, 5] [0, 5] (sourced_single rfl rfl) storageX_cut)
      (by decide) (List.Mem.head _)
      (joined_holder_right (left := earlierX.loan true) (h := directX)
        (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent true rfl storageX_cut
        through_live
        rfl (sourced_single rfl rfl)
        ((lent_kept direct_recorded.1).sound { holder := directX, mutable := true }
          (by decide)))
      (by decide) cellX ⟨[], owned_nil, rfl⟩ ⟨[Proj.field 1], rfl⟩,
    direct_no_descent⟩

/-- `let k = &mut w.x; let h = &mut w.r;`: a path where `k` holds a loan and
    `h` was not borrowed through it. -/
def otherK : Holder := { id := 1, source := storageX, links := [linkW], cell := cellX }

def directR : Holder := { id := 5, source := storageR, links := [linkW], cell := slotR }

def apartLedger : Ledger :=
  (entryLedger.borrow heldW [Proj.field 1] 1 true cellX).borrow heldW [Proj.field 0] 5 true slotR

theorem apart_recorded :
    Recorded world lentMem apartLedger ∧
    apartLedger.held =
      [{ holder := directR, mutable := true }, { holder := otherK, mutable := true }, heldW] := by
  have first :=
    Recorded.borrow heldW [Proj.field 1] 1 true cellX entry_recorded (Or.inl (List.Mem.head _))
      (by decide) (by decide) rfl
  exact ⟨Recorded.borrow heldW [Proj.field 0] 5 true slotR first (Or.inl (by decide)) (by decide)
      (by decide) rfl,
    by decide⟩

theorem apart_sound : LoanSound world lentMem apartLedger.anc (directR.loan true) slotR :=
  (loanSound_iff true (by decide)).mpr
    ((lent_kept apart_recorded.1).sound { holder := directR, mutable := true } (by decide))

/-- The link to `k`, proven for `w.x` alone. -/
def linkEX : Parent := { holder := 1, retired := none, definite := true, only := [storageX] }

/-- The join of `let k = &mut *w; let h = &mut k.x;` with that path. Both
    hold a loan for `k`. The link of `h` to `k` stays proven for `w.x`, the
    source of the path that had it, which overlaps no source of the other. -/
theorem one_sided_join :
    joinLoan (earlierX.loan true) (directR.loan true) [0, 1, 5] [0, 1, 5] =
      { holder := 5, sources := [storageX, storageR], mutable := true,
        parents := [linkEX, linkW] } := by
  decide

/-- On the path that had the link, the joined link is still proven for the
    cell `h` points to, the theorem applies, and `h` descends from the loan
    of `k`. -/
theorem one_sided_join_sound :
    Permits world lentMem linkEX cellX ∧
    LoanSound world lentMem
      (joinedHistory throughLedger.anc (fun k => k ∉ [0, 1, 5] ∧ k ∈ [0, 1, 5]))
      (joinLoan (earlierX.loan true) (directR.loan true) [0, 1, 5] [0, 1, 5]) cellX ∧
    throughLedger.anc 5 1 none :=
  ⟨⟨rfl, Or.inr ⟨storageX, List.Mem.head _, [], fun _ => owned_nil, rfl⟩⟩,
    joinLoan_left_sound (left := earlierX.loan true) (right := directR.loan true)
      (s := storageX) (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent storageR_cut
      (by
        intro p member _
        have listed : p ∈ [linkW] := member
        simp only [List.mem_singleton] at listed
        rw [listed]
        decide)
      (List.Mem.head _) (by decide) rfl rfl through_sound,
    Or.inr (Or.inl ⟨rfl, rfl⟩)⟩

theorem apart_no_descent :
    ¬ joinedHistory apartLedger.anc (fun k => k ∉ [0, 1, 5] ∧ k ∈ [0, 1, 5]) 5 1 none := by
  intro descends
  cases descends with
  | inl real =>
      have shape :
          (1 = 5 ∧ (none : Option RetiredLoan) = none) ∨
            (0 = 1 ∧ (none : Option RetiredLoan) = none) := real
      cases shape with
      | inl h => exact absurd h.1 (by decide)
      | inr h => exact absurd h.1 (by decide)
  | inr vacant => exact vacant.2.1 (by decide)

/-- A join that kept the link proven for every source. On the path that
    lacked it, `h` points to `w.r` and has the invariant; it does not
    descend from the loan of `k`, which holds a loan on both paths. The
    flattened link is proven for `w.r`, so the invariant fails. The joined
    loan the kernel records has it. -/
theorem flattened_join_countermodel :
    LoanSound world lentMem apartLedger.anc (directR.loan true) slotR ∧
    ¬ joinedHistory apartLedger.anc (fun k => k ∉ [0, 1, 5] ∧ k ∈ [0, 1, 5]) 5 1 none ∧
    ¬ LoanSound world lentMem
        (joinedHistory apartLedger.anc (fun k => k ∉ [0, 1, 5] ∧ k ∈ [0, 1, 5]))
        { holder := 5, sources := [storageX, storageR], mutable := true,
          parents := [linkE, linkW] } slotR ∧
    LoanSound world lentMem
      (joinedHistory apartLedger.anc (fun k => k ∉ [0, 1, 5] ∧ k ∈ [0, 1, 5]))
      (joinLoan (earlierX.loan true) (directR.loan true) [0, 1, 5] [0, 1, 5]) slotR :=
  ⟨apart_sound, apart_no_descent,
    fun sound =>
      apart_no_descent (sound.proven linkE (List.Mem.head _) rfl ⟨rfl, Or.inl rfl⟩),
    joinLoan_right_sound (left := earlierX.loan true) (right := directR.loan true)
      (s := storageR) (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent rfl
      storageX_cut through_live (List.Mem.head _) (by decide) rfl rfl apart_sound⟩

/-! ## A join inside `Recorded` -/

/-- The join of `let k = &mut *w; let h = &mut k.x;` with `let h = &mut
    w.x;`, for a run that came by the second path, which never assigned
    `k`. -/
def vacantLedger : Ledger := throughLedger.joinRight directLedger

/-- That join is a step of the model. The run holds `h`, with the joined
    loan, and `w`; the loan of `k` is listed with no reference. For a run
    that came by the first path every loan has its reference. Both ledgers
    list the loans `merge` records. -/
theorem join_recorded :
    Recorded world lentMem vacantLedger ∧
    vacantLedger.held = [{ holder := earlierX, mutable := true }, heldW] ∧
    vacantLedger.vacant = [exclusiveAll.loan true] ∧
    Recorded world lentMem (throughLedger.joinLeft directLedger) ∧
    (throughLedger.joinLeft directLedger).held = throughLedger.held ∧
    (throughLedger.joinLeft directLedger).vacant = [] ∧
    (throughLedger.joinLeft directLedger).loans =
      mergeLoans throughLedger.loans directLedger.loans ∧
    ∀ x, x ∈ vacantLedger.loans ↔ x ∈ mergeLoans throughLedger.loans directLedger.loans :=
  ⟨recorded_join_right through_recorded.1 direct_recorded.1, by decide, by decide,
    recorded_join_left through_recorded.1 direct_recorded.1, by decide, by decide,
    joinLeft_loans _ _,
    fun _ => joinRight_loans (recorded_static through_recorded.1) direct_recorded.1⟩

/-- After that join the test admits a write through `h` beside the loan
    kept for `k`: the link to `k` that `vacuous_parents` took as proven
    excuses it. The history the links are read by says `h` descends from
    that loan. The history of the path does not, and it need not: `k` holds
    no reference on this path, so its loan covers no cell. Beside `w`,
    which does hold one, `recorded_write_unread` gives a descent on the
    path. -/
theorem vacant_write_recorded :
    refuses (exclusiveAll.loan true) (earlierX.place []) true = false ∧
    vacantLedger.anc 5 1 none ∧ ¬ vacantLedger.path 5 1 none ∧
    (∀ g ∈ vacantLedger.held, g.holder.id ≠ 1) ∧
    refuses heldW.loan (earlierX.place []) true = false ∧
    Writes lentMem earlierX [] cellX ∧ Reads lentMem wholeW cellX ∧
    vacantLedger.path 5 0 none :=
  ⟨by decide, Or.inr ⟨rfl, by decide, by decide⟩, direct_no_descent, by decide, by decide,
    ⟨[], owned_nil, rfl⟩, ⟨[Proj.field 1], rfl⟩,
    recorded_write_unread (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent
      (stable_refl _ _) join_recorded.1 (g := heldW)
      (h := { holder := earlierX, mutable := true }) (rest := []) (by decide) (by decide)
      (by decide) (by decide) cellX ⟨[], owned_nil, rfl⟩ ⟨[Proj.field 1], rfl⟩⟩

/-- The loan of `k` ends at instruction 7 on that path, and `let e = &mut
    *w` takes its holder. -/
def vacantReuseLedger : Ledger :=
  (vacantLedger.finish (exclusiveAll.loan true) 7).borrow heldW [] 1 true cellW

/-- A vacant loan ends as any other, and its holder is a destination again.
    The run then holds what it holds in `reuse_recorded`, where `k` had
    held a reference: `h` keeps the retired link, the invariant holds, and
    the test refuses a write through `h` beside `e`. The history the links
    are read by names the ended loan of `k` as an ancestor of `h`; the
    history of the path does not. Neither says `h` descends from the loan
    `e` holds now. -/
theorem vacant_reuse_recorded :
    Recorded world lentMem vacantReuseLedger ∧
    vacantReuseLedger.held = reuseLedger.held ∧ vacantReuseLedger.vacant = [] ∧
    vacantReuseLedger.anc 5 1 (some endedK) ∧ ¬ vacantReuseLedger.path 5 1 (some endedK) ∧
    ¬ vacantReuseLedger.anc 5 1 none ∧
    LinkSound world lentMem vacantReuseLedger.anc laterX ∧
    refuses (exclusiveAll.loan true) (laterX.place []) true = true := by
  have recorded : Recorded world lentMem vacantReuseLedger :=
    Recorded.borrow heldW [] 1 true cellW
      (Recorded.finish (exclusiveAll.loan true) 7 join_recorded.1 (by decide))
      (Or.inl (by decide)) (by decide) (by decide) rfl
  refine ⟨recorded, by decide, by decide, Or.inr ⟨rfl, Or.inr ⟨rfl, by decide, by decide⟩⟩, ?_,
    fun descends => descends,
    (lent_kept recorded).sound { holder := laterX, mutable := true } (by decide), by decide⟩
  intro descends
  have shape :
      ((1 = 5 ∧ some endedK = none) ∨ (0 = 1 ∧ some endedK = none)) ∨
        (endedK = (exclusiveAll.loan true).record 7 ∧ directLedger.path 5 1 none) := descends
  cases shape with
  | inl earlier =>
      cases earlier with
      | inl h => exact absurd h.1 (by decide)
      | inr h => exact absurd h.1 (by decide)
  | inr ended => exact direct_no_descent ended.2

/-- Liveness after that join. `k` was live on the first path alone, so it
    is not live and it is possibly live: `access` refuses every place
    through it, and `put` refuses it as a destination. `h` and `w` are
    live. The kernel has one state after the join, so the run that came by
    the first path, which holds a reference in `k`, may not use it either.
    A borrow into `k` now would leave it two loans. Once the vacant loan
    ended, `k` is no longer possibly live, and `vacant_reuse_recorded`
    borrows into it. -/
theorem vacant_dead :
    1 ∉ vacantLedger.live ∧ 1 ∈ vacantLedger.maybeLive ∧
    5 ∈ vacantLedger.live ∧ 0 ∈ vacantLedger.live ∧
    1 ∉ (throughLedger.joinLeft directLedger).live ∧
    1 ∈ (throughLedger.joinLeft directLedger).maybeLive ∧
    ¬ (vacantLedger.borrow heldW [] 1 true cellW).active.Nodup ∧
    1 ∉ (vacantLedger.finish (exclusiveAll.loan true) 7).maybeLive := by
  decide

/-- What a read of the vacant `k` might find: a reference to `w.r`. The
    loan the kernel has for `k` names the whole of `w`. -/
def strayK : Held :=
  { holder := { exclusiveAll with source := storageR, cell := slotR }, mutable := true }

/-- `let f = &mut *k` through the vacant `k`, holder 3, had `access` no
    liveness test. -/
def strayLedger : Ledger := vacantLedger.borrow strayK [] 3 true slotR

/-- The reference that borrow makes: the kernel's loan for it has the
    sources and the links of a borrow through `k`. -/
def strayF : Holder := (strayK.borrow [] 3 true slotR).holder

/-- Without the liveness test of `access` the borrow step fails. The run
    that never assigned `k` borrows through it: the step has the kernel's
    loan for `k`, a destination that `put` admits and a cell the place
    names, and lacks only that `k` is live. The new reference came by no
    source of its loan, so the state is not `Kept`. The test then admits a
    write through it beside the loan of `w`, by the link to `w` that the
    loan of `k` carries. The write changes the cell of `w.r`, which the
    loan of `w` may read, and the reference descends from no loan of `w`
    on the path the run took: the conclusion of `recorded_write_unread`
    fails. -/
theorem vacant_borrow_countermodel :
    strayK.loan ∈ vacantLedger.vacant ∧ strayK.holder.id ∉ vacantLedger.live ∧
    3 ∉ vacantLedger.maybeLive ∧
    den world lentMem strayK.holder.source.root (strayK.holder.source.path ++ []) = some slotR ∧
    ¬ Kept world lentMem strayLedger ∧
    refuses heldW.loan (strayF.place []) true = false ∧
    Writes lentMem strayF [] slotR ∧ Reads lentMem wholeW slotR ∧
    ¬ strayLedger.path 3 0 none := by
  refine ⟨by decide, by decide, by decide, rfl, ?_, by decide, ⟨[], owned_nil, rfl⟩,
    ⟨[Proj.field 0], rfl⟩, ?_⟩
  · intro kept
    exact absurd (kept.named (strayK.borrow [] 3 true slotR) (List.Mem.head _)).2 (by decide)
  · intro descends
    have unfolded :
        (0 = 3 ∧ (none : Option RetiredLoan) = none) ∨
          (1 = 0 ∧ (none : Option RetiredLoan) = none) := descends
    cases unfolded with
    | inl h => exact absurd h.1 (by decide)
    | inr h => exact absurd h.1 (by decide)

/-- A second entry loan given the holder of `w`: the loan of `w.x`. -/
def twinX : Held :=
  { holder := { id := 0, source := storageX, links := [], cell := cellX }, mutable := true }

/-- Two entry loans of one holder, which `Recorded.entry` refuses. -/
def repeatedLedger : Ledger :=
  { held := [heldW, twinX], anc := fun child holder retired => child = holder ∧ retired = none }

/-- Without distinct holders at entry the list of loans is no map. The
    lookup by holder finds the first of the two loans alone. At a join of
    that state with itself, `merge` pairs each loan of the kept state with
    the first of the other, and the ledger of the run that came by the
    other pairs each of its references with the first of the kept state:
    the two list different loans, and `joinRight_loans` fails. -/
theorem repeated_holder_countermodel :
    ¬ repeatedLedger.active.Nodup ∧
    repeatedLedger.loanOf 0 = some heldW.loan ∧
    joinLoan twinX.loan heldW.loan [0, 0] [0, 0] ∈
      mergeLoans repeatedLedger.loans repeatedLedger.loans ∧
    joinLoan twinX.loan heldW.loan [0, 0] [0, 0] ∉
      (repeatedLedger.joinRight repeatedLedger).loans := by
  decide

/-! ## A holder with several sources -/

/-- `let k = &mut *w; let h = &mut *k;`, holder 5: the whole of `w`, through
    `k`. -/
def viaAll : Holder := { id := 5, source := storageAll, links := [linkE, linkW], cell := cellW }

def wholeLedger : Ledger :=
  (entryLedger.borrow heldW [] 1 true cellW).borrow heldE [] 5 true cellW

theorem whole_recorded :
    Recorded world lentMem wholeLedger ∧
    wholeLedger.held = [{ holder := viaAll, mutable := true }, heldE, heldW] := by
  have first :=
    Recorded.borrow heldW [] 1 true cellW entry_recorded (Or.inl (List.Mem.head _)) (by decide)
      (by decide) rfl
  exact ⟨Recorded.borrow heldE [] 5 true cellW first (Or.inl (by decide)) (by decide)
      (by decide) rfl, by decide⟩

/-- The holder the join of that path with `let k = &mut *w; let h = &mut
    k.x;` leaves on the first of them: both sources, and both links proven
    for either. -/
def joinedAll : Holder :=
  viaAll.joined (joinLoan (viaAll.loan true) (earlierX.loan true) [0, 1, 5] [0, 1, 5])

theorem joined_all :
    joinedAll =
      { id := 5, source := storageAll, links := [linkE, linkW], cell := cellW,
        sources := [storageAll, storageX] } := by
  decide

/-- A read of `h.r.a` through that holder beside the loan of `k`. The walk
    follows both sources and `finish_path` joins the two paths; the link to
    `k` excuses each end, the test admits the read, and without the link it
    refuses by the storage `w.r` that the path of `*w` crossed. -/
theorem several_sources_admitted :
    (joinedAll.place readRA).sources =
      [{ root := 0, path := [Proj.field 1, Proj.field 0, Proj.deref true, Proj.field 0],
         cut := 3 },
       { root := 0, path := readRA, cut := 2 }] ∧
    (joinedAll.place readRA).parents = [{ linkW with holder := 5 }, linkE, linkW] ∧
    refuses (exclusiveAll.loan true) (joinedAll.place readRA) false = false ∧
    refuses (exclusiveAll.loan true) ({ joinedAll with links := [linkW] }.place readRA) false =
      true := by
  decide

/-- The join of those two paths, for a run that came by the first. -/
def severalLedger : Ledger := wholeLedger.joinLeft throughLedger

/-- It is a loan state of the model, and the run holds `h` with both
    sources. A borrow through it is a step of the model too. -/
theorem several_recorded :
    Recorded world lentMem severalLedger ∧
    severalLedger.held = [{ holder := joinedAll, mutable := true }, heldE, heldW] ∧
    severalLedger.vacant = [] ∧
    Recorded world lentMem
      (severalLedger.borrow { holder := joinedAll, mutable := true } [Proj.field 0] 3 true slotR) :=
  have joined : Recorded world lentMem severalLedger :=
    recorded_join_left whole_recorded.1 through_recorded.1
  ⟨joined, by decide, by decide,
    Recorded.borrow { holder := joinedAll, mutable := true } [Proj.field 0] 3 true slotR joined
      (Or.inl (by decide)) (by decide) (by decide) rfl⟩

/-- That read touches the cell of `w.r`, which `k` covers, and the access
    theorem says why it may, with no assumption about links: `h` descends
    from the loan of `k` in the history of the path the run took. -/
theorem several_sources_descend :
    Touches lentMem joinedAll readRA slotR ∧ Covers lentMem exclusiveAll slotR ∧
    severalLedger.path 5 1 none :=
  ⟨Or.inl ⟨[Proj.field 0], true, [Proj.field 0], rfl, rfl⟩, ⟨[Proj.field 0], by decide, rfl⟩,
    recorded_access_untouched (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent
      (stable_refl _ _) several_recorded.1 (g := heldE)
      (h := { holder := joinedAll, mutable := true }) (rest := readRA) (write := false)
      (by decide) (by decide) (by decide) rfl several_sources_admitted.2.2.1 slotR
      (Or.inl ⟨[Proj.field 0], true, [Proj.field 0], rfl, rfl⟩) ⟨[Proj.field 0], by decide, rfl⟩⟩

/-- `w.y`, a third field of `W`, and a field of it. -/
def storageY : SourceBound := { root := 0, path := [Proj.field 2], cut := 0 }

def storageYB : SourceBound := { root := 0, path := [Proj.field 2, Proj.field 0], cut := 0 }

/-- A field of `w.x`. -/
def storageXA : SourceBound := { root := 0, path := [Proj.field 1, Proj.field 0], cut := 0 }

def cellY : Cell := { allocation := 1, fields := [2] }

def cellYB : Cell := { allocation := 1, fields := [2, 0] }

def cellXA : Cell := { allocation := 1, fields := [1, 0] }

/-- `let k = &mut w.y; let h = &mut k.b;`: here `h` is borrowed through
    `k`. -/
def kY : Holder := { id := 1, source := storageY, links := [linkW], cell := cellY }

def hYB : Holder := { id := 5, source := storageYB, links := [linkE, linkW], cell := cellYB }

def innerLedger : Ledger :=
  (entryLedger.borrow heldW [Proj.field 2] 1 true cellY).borrow { holder := kY, mutable := true }
    [Proj.field 0] 5 true cellYB

theorem inner_recorded :
    Recorded world lentMem innerLedger ∧
    innerLedger.held =
      [{ holder := hYB, mutable := true }, { holder := kY, mutable := true }, heldW] := by
  have first :=
    Recorded.borrow heldW [Proj.field 2] 1 true cellY entry_recorded (Or.inl (List.Mem.head _))
      (by decide) (by decide) rfl
  exact ⟨Recorded.borrow { holder := kY, mutable := true } [Proj.field 0] 5 true cellYB first
      (Or.inl (by decide)) (by decide) (by decide) rfl,
    by decide⟩

/-- A proven live link to `h`, holder 5. -/
def linkH : Parent := { holder := 5, retired := none, definite := true, only := [] }

/-- `let h = &mut w.x; let k = &mut h.a;`: here `k` is borrowed through
    `h`, and `h` may not be used while `k` lives. `h` is `directX`. -/
def kXA : Holder := { id := 1, source := storageXA, links := [linkH, linkW], cell := cellXA }

def outerLedger : Ledger :=
  (entryLedger.borrow heldW [Proj.field 1] 5 true cellX).borrow
    { holder := directX, mutable := true } [Proj.field 0] 1 true cellXA

theorem outer_recorded :
    Recorded world lentMem outerLedger ∧
    outerLedger.held =
      [{ holder := kXA, mutable := true }, { holder := directX, mutable := true }, heldW] := by
  have first :=
    Recorded.borrow heldW [Proj.field 1] 5 true cellX entry_recorded (Or.inl (List.Mem.head _))
      (by decide) (by decide) rfl
  exact ⟨Recorded.borrow { holder := directX, mutable := true } [Proj.field 0] 1 true cellXA first
      (Or.inl (by decide)) (by decide) (by decide) rfl,
    by decide⟩

/-- The loans `merge` records where those two paths meet. The link of `h`
    to `k` stays proven for `w.y.b`, the source of the path that had it. -/
def mergedH : Loan := joinLoan (hYB.loan true) (directX.loan true) [0, 1, 5] [0, 1, 5]

def mergedK : Loan := joinLoan (kY.loan true) (kXA.loan true) [0, 1, 5] [0, 1, 5]

theorem merged_loans :
    mergedH =
      { holder := 5, sources := [storageYB, storageX], mutable := true,
        parents := [{ linkE with only := [storageYB] }, linkW] } ∧
    mergedK =
      { holder := 1, sources := [storageY, storageXA], mutable := true,
        parents := [linkW, { linkH with only := [storageXA] }] } := by
  decide

/-- `h` after that join, on the path where `k` was borrowed through it. -/
def mergedOuter : Holder := directX.joined mergedH

/-- The walk with `finish_path` cut down to `inherit_parent`: the links of
    every path are taken together, as the links along one path are. -/
def inheritedPaths (holder : Nat) (links : List Parent) (rest : Path) :
    List SourceBound → Resolved
  | [] => { sources := [], parents := [], crossed := [] }
  | source :: later =>
      let done := inheritedPaths holder links rest later
      let named := endName source rest
      { sources := done.sources ++ [named.source]
        parents := (steppedLinks holder source links).foldl inheritParent done.parents
        crossed :=
          done.crossed ++
            match named.storage with
            | some storage => [(named.source, storage)]
            | none => [] }

def inheritedPlace (h : Holder) (rest : Path) : Resolved :=
  let walked := inheritedPaths h.id h.links rest h.sources
  { walked with sources := normalizeSources walked.sources }

theorem outer_no_descent :
    ¬ joinedHistory outerLedger.anc (fun k => k ∉ [0, 1, 5] ∧ k ∈ [0, 1, 5]) 5 1 none := by
  intro descends
  cases descends with
  | inl real =>
      have shape :
          (1 = 5 ∧ (none : Option RetiredLoan) = none) ∨
            (0 = 1 ∧ (none : Option RetiredLoan) = none) := real
      cases shape with
      | inl h => exact absurd h.1 (by decide)
      | inr h => exact absurd h.1 (by decide)
  | inr vacant => exact vacant.2.1 (by decide)

theorem merged_outer_live :
    ∀ p ∈ (hYB.loan true).parents, p.retired = none → p.holder ∈ [0, 1, 5] := by
  intro p member _
  have listed : p ∈ [linkE, linkW] := member
  cases listed with
  | head => decide
  | tail _ rest =>
      cases rest with
      | head => decide
      | tail _ none => cases none

theorem storageYB_cut : ∀ t ∈ [storageYB], WellCut t := by
  intro t member
  simp only [List.mem_singleton] at member
  rw [member]
  rfl

/-- The join in `finish_path` dropped. After the join `h` has the sources of
    both paths and a link to `k` that only the path through `k` proved. On
    the other path `k` was borrowed through `h`, and `h` descends from no
    loan of `k`. Every hypothesis of `admitted_write_unread` holds there.
    The kernel walk keeps the link proven for the end of the path that had
    it alone and the test refuses a write of `*h`. With the links of the
    paths taken together the test admits that write, and it changes `w.x.a`,
    which `k` reads. -/
theorem inherited_walk_countermodel :
    Unique world lentMem ∧ Lent world lentMem ∧ Stable world lentMem lentMem ∧
    Names world lentMem kXA ∧ Names world lentMem mergedOuter ∧
    WellCut kXA.source ∧ mergedOuter.Sourced ∧ Owned (mergedOuter.source.path ++ []) ∧
    kXA.source ∈ mergedK.sources ∧
    LinkSound world lentMem
      (joinedHistory outerLedger.anc (fun k => k ∉ [0, 1, 5] ∧ k ∈ [0, 1, 5])) mergedOuter ∧
    (mergedOuter.place []).parents =
      [{ linkW with holder := 5 }, { linkE with only := [storageYB] }, linkW] ∧
    refuses mergedK (mergedOuter.place []) true = true ∧
    (inheritedPlace mergedOuter []).parents = [{ linkW with holder := 5 }, linkE, linkW] ∧
    refuses mergedK (inheritedPlace mergedOuter []) true = false ∧
    Writes lentMem mergedOuter [] cellXA ∧ Reads lentMem kXA cellXA ∧
    ¬ joinedHistory outerLedger.anc (fun k => k ∉ [0, 1, 5] ∧ k ∈ [0, 1, 5]) 5 1 none :=
  ⟨unique_of_no_exclusive lentMem_no_exclusive, lentMem_lent, stable_refl _ _,
    rfl, rfl, rfl,
    joined_sourced_right true [0, 1, 5] [0, 1, 5] (sourced_single rfl rfl) storageYB_cut,
    by decide, by decide,
    joined_holder_right (left := hYB.loan true) (h := directX)
      (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent true rfl storageYB_cut
      merged_outer_live rfl (sourced_single rfl rfl)
      ((lent_kept outer_recorded.1).sound { holder := directX, mutable := true } (by decide)),
    by decide, by decide, by decide, by decide,
    ⟨[Proj.field 0], by decide, rfl⟩, ⟨[], rfl⟩, outer_no_descent⟩

/-- An exclusive borrow through a holder with several sources: `let f =
    &mut h.r` through `joinedAll`, holder 3. The loan has the ends of both
    paths and the links `finish_path` joined. -/
theorem reborrow_records :
    joinedAll.reborrow true [Proj.field 0] 3 true slotR =
      { id := 3, source := storageR, cell := slotR,
        links := [{ linkW with holder := 5 }, linkE, linkW],
        sources := [{ root := 0, path := [Proj.field 1, Proj.field 0], cut := 0 }, storageR] } := by
  decide

/-! ## A shared borrow through a holder with several sources -/

/-- `let t = &h.r` through `joinedAll`, holder 3, where the loan of `h` is
    exclusive. The walk copies nothing: the loan has the sources and the
    links of the exclusive borrow. Where the borrow reads the stored `&T`,
    `&h.r.a`, both paths keep no links, and the sources are those an access
    of the place names. -/
theorem shared_reborrow_records :
    joinedAll.reborrow true [Proj.field 0] 3 false slotR =
      joinedAll.reborrow true [Proj.field 0] 3 true slotR ∧
    (joinedAll.reborrow true readRA 3 false outside).links = [] ∧
    (joinedAll.reborrow true readRA 3 false outside).sources = (joinedAll.place readRA).sources ∧
    (joinedAll.reborrow true readRA 3 true outside).links =
      [{ linkW with holder := 5 }, linkE, linkW] := by
  decide

/-- `let k = &mut *w; let s = &*k;`: `s`, holder 5, is a shared reference to
    the whole of `w`, borrowed through `k`. -/
def sharedLedger : Ledger :=
  (entryLedger.borrow heldW [] 1 true cellW).borrow heldE [] 5 false cellW

theorem shared_recorded :
    Recorded world lentMem sharedLedger ∧
    sharedLedger.held = [{ holder := viaAll, mutable := false }, heldE, heldW] := by
  have first :=
    Recorded.borrow heldW [] 1 true cellW entry_recorded (Or.inl (List.Mem.head _)) (by decide)
      (by decide) rfl
  exact ⟨Recorded.borrow heldE [] 5 false cellW first (Or.inl (by decide)) (by decide)
      (by decide) rfl, by decide⟩

/-- `s` after the join of that path with `let k = &mut *w; let s = &k.x;`,
    on the first of them: a shared loan with both sources, and both links
    proven for either. -/
def sharedJoined : Holder :=
  viaAll.joined (joinLoan (viaAll.loan false) (earlierX.loan false) [0, 1, 5] [0, 1, 5])

theorem shared_joined :
    sharedJoined =
      { id := 5, source := storageAll, links := [linkE, linkW], cell := cellW,
        sources := [storageAll, storageX] } := by
  decide

/-- The footprint a copy of the reference in `s` keeps after that join:
    every source of the loan of `s`. -/
def footprintJoined : RetiredLoan :=
  { instruction := none, sources := [storageAll, storageX], mutable := false }

/-- `let t = &s.r` through that holder, holder 3. The borrow copies the
    reference in `s`: the loan has the end of both paths, the footprint of
    the copied loan with both its sources, the links of that loan, and no
    live link to `s`. -/
theorem copy_several_records :
    sharedJoined.reborrow false [Proj.field 0] 3 false slotR =
      { id := 3, source := storageR, cell := slotR,
        links :=
          [{ holder := 5, retired := some footprintJoined, definite := true, only := [] },
            linkE, linkW],
        sources := [{ root := 0, path := [Proj.field 1, Proj.field 0], cut := 0 }, storageR] } := by
  decide

/-- That copy has the link invariant, from a state of `Recorded`, the join
    and the borrow, with no assumption about links. Its link to `k` is
    proven for the cell it points to, and it descends from the loan of `k`:
    the reference it copied was borrowed through `k`. -/
theorem copy_several_sound :
    LinkSound world lentMem
      (borrowedHistory
        (joinedHistory sharedLedger.anc (fun k => k ∉ [0, 1, 5] ∧ k ∈ [0, 1, 5])) 3 5)
      (sharedJoined.reborrow false [Proj.field 0] 3 false slotR) ∧
    borrowedHistory
      (joinedHistory sharedLedger.anc (fun k => k ∉ [0, 1, 5] ∧ k ∈ [0, 1, 5])) 3 5 3 1 none := by
  have sound :=
    reborrow_linkSound (h := sharedJoined) (rest := [Proj.field 0]) (cell := slotR)
      (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent
      (joined_holder_left (h := viaAll) (right := earlierX.loan false)
        (unique_of_no_exclusive lentMem_no_exclusive) lentMem_lent false storageX_cut
        through_live rfl (sourced_single rfl rfl)
        ((lent_kept shared_recorded.1).sound { holder := viaAll, mutable := false }
          (by decide)))
      rfl (joined_sourced_left false [0, 1, 5] [0, 1, 5] (sourced_single rfl rfl) storageX_cut)
      false 3 false rfl
  exact ⟨sound, sound.proven linkE (by decide) rfl (by decide) ⟨rfl, Or.inl rfl⟩⟩

/-- `let k = &mut w.y; let s = &k.b;` joined with `let s = &w.x;`, where `k`
    holds a loan apart from it: `s`, holder 5, is a shared reference with
    both sources, and its link to `k` is proven for `w.y.b` alone. This is
    `s` on the second path. -/
def sharedOuter : Holder :=
  directX.joined (joinLoan (hYB.loan false) (directX.loan false) [0, 1, 5] [0, 1, 5])

def storageYBA : SourceBound :=
  { root := 0, path := [Proj.field 2, Proj.field 0, Proj.field 0], cut := 0 }

def footprintOuter : RetiredLoan :=
  { instruction := none, sources := [storageYB, storageX], mutable := false }

/-- `let t = &s.a` through that holder, holder 3. Each path of the copy has
    the footprint and the links of the copied loan along its source, and
    `finish_path` joins the paths: the link to `k` stays proven for the end
    of the path that had it, `w.y.b.a`, and not for `w.x.a`. For `let t =
    &*s` the loan has the sources of the copied loan, and `prune_covered`
    drops the footprint, which lies inside them. -/
theorem one_sided_copy :
    sharedOuter =
      { id := 5, source := storageX, cell := cellX,
        links := [{ linkE with only := [storageYB] }, linkW],
        sources := [storageYB, storageX] } ∧
    sharedOuter.reborrow false [Proj.field 0] 3 false cellXA =
      { id := 3, source := storageXA, cell := cellXA,
        links :=
          [{ holder := 5, retired := some footprintOuter, definite := true, only := [] },
            { linkE with only := [storageYBA] }, linkW],
        sources := [storageXA, storageYBA] } ∧
    sharedOuter.reborrow false [] 3 false cellX =
      { id := 3, source := storageX, cell := cellX,
        links := [{ linkE with only := [storageYB] }, linkW],
        sources := [storageX, storageYB] } := by
  decide

/-! ## Referents with one cell -/

/-- `w.q`, a second stored `&T`, in field 3. -/
def slotQ : Cell := { allocation := 1, fields := [3] }

/-- `w.r` and `w.q` point to the same `T` outside the storage. -/
def twinMem : Mem := fun c =>
  if c = slotR then Val.ref outside true else if c = slotQ then Val.ref outside true else Val.data

/-- `*w.q`, the other referent name of that cell. -/
def twinName : SourceBound := { root := 0, path := [Proj.field 3, Proj.deref true], cut := 2 }

/-- A link to `k` that only the alternative with the source `*w.r` proved. -/
def linkER : Parent := { linkE with only := [referentName] }

/-- Why the walk needs the join read on names. An alternative with the
    source `*w.r` proved a link; one with `*w.q` lacked it. The joined link
    is proven for `*w.r` alone. In `twinMem` that bound stands for the cell
    `*w.q` names too, so the link is `Permits` for the cell the second
    alternative's reference points to, and that alternative had no link:
    what `joinParents_right` concludes of a storage name fails of a referent
    name. Read on names, as the test of `access` reads it, the link does not
    cover `*w.q`. -/
theorem twin_referents :
    joinParents [linkE] [referentName] [] [twinName] = [linkER] ∧
    den world twinMem 0 referentName.path = some outside ∧
    den world twinMem 0 twinName.path = some outside ∧
    Permits world twinMem linkER outside ∧
    linkER.covers referentName = true ∧ linkER.covers twinName = false :=
  ⟨by decide, rfl, rfl,
    ⟨rfl, Or.inr ⟨referentName, List.Mem.head _, [], fun cut => absurd cut (by decide), rfl⟩⟩,
    by decide, by decide⟩

/-! ## The loop rule and the text of `bound_covers` before a3d1f352 -/

/-- A loan over `*w` that retains an ended exclusive loan on `w.x`. -/
def loopCarrier : Loan :=
  { holder := 7, sources := [storageAll], mutable := true,
    parents :=
      [{ holder := 7,
         retired := some { instruction := some 9, sources := [storageX], mutable := true },
         definite := true, only := [] }] }

/-- The loop rule drops that link, and the loan's own source still refuses a
    read of `w.x`. -/
theorem loop_rule_prunes :
    (pruneCovered loopCarrier).parents = [] ∧
    refuses (pruneCovered loopCarrier) (wholeW.place [Proj.field 1]) false = true := by
  decide

/-- The backedge of that loop. `Loans::push` pruned the link, so the loan
    the backedge brings equals the loan of the loop entry, which never had
    it. With the link the backedge is refused. -/
theorem backedge_restored :
    Loan.same { loopCarrier with parents := [] } (pruneCovered loopCarrier) = true ∧
    Loan.same { loopCarrier with parents := [] } loopCarrier = false := by
  decide

/-- `same_set` compares lengths and asks that the first list lie in the
    second. Where the first has a source twice, the second may have a source
    the first lacks: `backedge_sources` asks distinct sources of the entry
    loan, as `normalize_sources` leaves them. -/
theorem sameSet_needs_distinct :
    sameSet [storageX, storageX] [storageX, storageR] = true ∧
    storageR ∉ [storageX, storageX] := by
  decide

/-- `bound_covers` before a3d1f352: a prefix covers, with no regard for the
    cut. Only `covered_retired` used this text; `Parent::covers` had the cut
    spelled out. -/
def boundCoversOld (outer inner : SourceBound) : Bool :=
  decide (outer.root = inner.root) && isPrefix outer.path inner.path

/-- `covered_retired` with that text. -/
def coveredRetiredOld (loan : Loan) (parent : Parent) : Bool :=
  match parent.retired with
  | some old =>
      (loan.mutable || !old.mutable) &&
        old.sources.all (fun inner => loan.sources.any (fun outer => boundCoversOld outer inner))
  | none => false

/-- `prune_covered` with that text. -/
def pruneCoveredOld (loan : Loan) : Loan :=
  { loan with parents := loan.parents.filter (fun parent => !coveredRetiredOld loan parent) }

/-- `Parent::covers` as it would read with that text. No kernel had it. -/
def Parent.coversOld (p : Parent) (source : SourceBound) : Bool :=
  p.definite && (p.only.isEmpty || p.only.any (fun bound => boundCoversOld bound source))

/-- The two texts agree wherever the inner bound names storage. -/
theorem old_text_agrees_on_storage {outer inner : SourceBound} (storage : inner.cut = 0) :
    boundCoversOld outer inner = boundCovers outer inner := by
  simp [boundCoversOld, boundCovers, holdsReference, storage]

theorem old_covers_agrees_on_storage (p : Parent) {source : SourceBound}
    (storage : source.cut = 0) : p.coversOld source = p.covers source := by
  simp only [Parent.coversOld, Parent.covers, old_text_agrees_on_storage storage]

theorem storage_not_outside : ¬ Denotes world lentMem storageAll outside := by
  intro ⟨e, he, de⟩
  obtain ⟨ns, _, ec⟩ := owned_fields lentMem_no_exclusive e _ outside (he rfl) de
  injection ec with alloc _
  cases alloc

/-- The reason the old text gave is false in memory: it says `*w` covers
    `*w.r`, and the referent is no cell of the storage. The text with the cut
    says it does not. -/
theorem old_text_uncovered :
    boundCoversOld storageAll referentName = true ∧
    boundCovers storageAll referentName = false ∧
    Denotes world lentMem referentName outside ∧
    ¬ Denotes world lentMem storageAll outside :=
  ⟨by decide, by decide, ⟨[], fun _ => owned_nil, rfl⟩, storage_not_outside⟩

/-- A link proven for `*w` alone. -/
def storageOnly : Parent := { holder := 1, retired := none, definite := true, only := [storageAll] }

/-- The excuse rule needs the cut too: with the old text a link proven for
    `*w` alone would count as proven for `*w.r`, a cell none of its bounds
    stands for. `covers_permits` fails for that reading. -/
theorem old_covers_unpermitted :
    storageOnly.coversOld referentName = true ∧ storageOnly.covers referentName = false ∧
    Denotes world lentMem referentName outside ∧
    ¬ Permits world lentMem storageOnly outside :=
  ⟨by decide, by decide, ⟨[], fun _ => owned_nil, rfl⟩,
    fun permits => by
      cases permits.2 with
      | inl empty => cases empty
      | inr bound =>
          obtain ⟨bound, inside, stands⟩ := bound
          have listed : bound ∈ [storageAll] := inside
          cases listed with
          | head => exact storage_not_outside stands
          | tail _ none => cases none⟩

/-- A loan over `*w` that retains an ended shared loan on `*w.r`. -/
def referentCarrier : Loan :=
  { holder := 7, sources := [storageAll], mutable := true,
    parents :=
      [{ holder := 2,
         retired := some { instruction := some 9, sources := [referentName], mutable := false },
         definite := true, only := [] }] }

/-- The old text dropped that link; the text with the cut keeps it. -/
theorem old_text_prunes_referent :
    (pruneCoveredOld referentCarrier).parents = [] ∧
    (pruneCovered referentCarrier).parents = referentCarrier.parents := by
  decide

theorem coveredRetiredOld_prefix {loan : Loan} {q : Parent} {old : RetiredLoan}
    (retired : q.retired = some old) (pruned : coveredRetiredOld loan q = true) :
    (old.mutable = true → loan.mutable = true) ∧
      ∀ inner ∈ old.sources, ∃ outer ∈ loan.sources,
        outer.root = inner.root ∧ isPrefix outer.path inner.path = true := by
  simp only [coveredRetiredOld, retired, Bool.and_eq_true, Bool.or_eq_true, List.all_eq_true,
    List.any_eq_true, Bool.not_eq_true', boundCoversOld, decide_eq_true_eq] at pruned
  obtain ⟨strong, inside⟩ := pruned
  refine ⟨?_, ?_⟩
  · intro exclusive
    cases strong with
    | inl h => exact h
    | inr h =>
        rw [exclusive] at h
        cases h
  · intro inner member
    obtain ⟨outer, held, root, pre⟩ := inside inner member
    exact ⟨outer, held, root, pre⟩

/-- The old text dropped no restriction this model can state. After it has
    pruned a retired link, an access the test admits still touches no cell
    that the ended exclusive loan covered, unless the accessing reference
    descends from the carrier. The ended loan names storage, as every
    exclusive loan does, and there the two texts agree. -/
theorem old_pruned_access_untouched {w : World} {entry now : Mem} {anc : Ancestry}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {k h : Holder} {loan : Loan} {q : Parent} {old : RetiredLoan} {rest : Path}
    {write : Bool}
    (kNames : Names w entry k) (hNames : Names w entry h)
    (hSources : h.Sourced) (kOwned : Owned k.source.path)
    (cuts : ∀ s ∈ loan.sources, WellCut s)
    (retired : q.retired = some old) (pruned : coveredRetiredOld loan q = true)
    (held : k.source ∈ old.sources) (exclusive : old.mutable = true)
    (links : LinkSound w entry anc h)
    (admitted : refuses (pruneCoveredOld loan) (h.place rest) write = false) :
    ∀ d, Touches now h rest d → Covers now k d → anc h.id loan.holder none := by
  obtain ⟨strong, inside⟩ := coveredRetiredOld_prefix retired pruned
  obtain ⟨outer, member, root, pre⟩ := inside k.source held
  exact covered_access_untouched (loan := pruneCoveredOld loan) unique lent stable kNames
    hNames hSources kOwned member (cuts outer member) root pre (strong exclusive) links admitted

/-- The same for writes, with no hypothesis on the ended loan: a cell that a
    write changes is a cell of the storage, so the name of the ended loan
    that reaches it names storage. A footprint inside a referent, the only
    kind the two texts treat differently, is out of reach of every write. -/
theorem old_pruned_write_unread {w : World} {entry now : Mem} {anc : Ancestry}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {k h : Holder} {loan : Loan} {q : Parent} {old : RetiredLoan} {rest : Path}
    (kNames : Names w entry k) (hNames : Names w entry h)
    (hSources : h.Sourced) (target : Owned (h.source.path ++ rest))
    (cuts : ∀ s ∈ loan.sources, WellCut s)
    (retired : q.retired = some old) (pruned : coveredRetiredOld loan q = true)
    (held : k.source ∈ old.sources)
    (links : LinkSound w entry anc h)
    (admitted : refuses (pruneCoveredOld loan) (h.place rest) true = false) :
    ∀ d, Writes now h rest d → Reads now k d → anc h.id loan.holder none := by
  obtain ⟨_, inside⟩ := coveredRetiredOld_prefix retired pruned
  obtain ⟨outer, member, root, pre⟩ := inside k.source held
  exact covered_write_unread (loan := pruneCoveredOld loan) unique lent stable kNames hNames
    hSources target member (cuts outer member) root pre links admitted

/-- A second copy of `w.r`, holder 8. -/
def otherCopy : Holder := { id := 8, source := referentName, links := [], cell := outside }

/-- A loan over `*w` that retains an ended exclusive loan on `*w.r`. No
    program has one: an exclusive borrow cannot pass a `&T`. -/
def untypedCarrier : Loan :=
  { holder := 7, sources := [storageAll], mutable := true,
    parents :=
      [{ holder := 2,
         retired := some { instruction := some 9, sources := [referentName], mutable := true },
         definite := true, only := [] }] }

/-- What the old text would have dropped. Take away the hypothesis that an
    exclusive loan names storage: an ended exclusive loan on `*w.r`, retained
    by a loan over `*w`. The old text prunes its link, and the test then
    admits a read of `*w.r` through another copy, a cell the ended loan
    covered. The text with the cut keeps the link and the test refuses. -/
theorem old_text_untyped_control :
    ¬ Owned copyOutside.source.path ∧
    (pruneCoveredOld untypedCarrier).parents = [] ∧
    (pruneCovered untypedCarrier).parents = untypedCarrier.parents ∧
    refuses (pruneCoveredOld untypedCarrier) (otherCopy.place []) false = false ∧
    refuses (pruneCovered untypedCarrier) (otherCopy.place []) false = true ∧
    Touches lentMem otherCopy [] outside ∧ Covers lentMem copyOutside outside :=
  ⟨by decide, by decide, by decide, by decide, by decide,
    Or.inr ⟨[], rfl⟩, ⟨[], owned_nil, rfl⟩⟩

/-! ## The root filter -/

/-- `let s = &k.x`, holder 5, while `k` in holder 1 lives: a shared borrow
    through the exclusive `k`. It copies nothing and keeps a live link to
    `k`. -/
def heldSX : Held := { holder := earlierX, mutable := false }

/-- `s` after `k` ended at instruction 7. It is shared, and its link to `k`
    keeps the footprint of `k`, which is exclusive. -/
def retainedS : Held := { holder := laterX, mutable := false }

/-- The written projections of `*w.r`. -/
def readR : Path := [Proj.field 0, Proj.deref true]

/-- `let k = &mut *w; let s = &k.x;`, then `k` ends at instruction 7. -/
def retainLedger : Ledger :=
  ((entryLedger.borrow heldW [] 1 true cellW).borrow heldE [Proj.field 1] 5 false cellX).finish
    heldE.loan 7

/-- The twin: `s` ends too, at instruction 8. -/
def releasedLedger : Ledger := retainLedger.finish retainedS.loan 8

/-- The index with retired footprints taken at the kind of their carrier:
    `push` calling `index_sources` with `loan.mutable` where it passes
    `old.mutable`. -/
def Loan.carrierIndexed (loan : Loan) (root : Nat) (mutableOnly : Bool) : Bool :=
  (!mutableOnly || loan.mutable) &&
    (loan.sources ++ (loan.parents.filterMap (fun parent => parent.retired)).flatMap
        (fun old => old.sources)).any (fun s => decide (s.root = root))

/-- The candidates of `access` read on that index. -/
def Loan.carrierCandidate (loan : Loan) (resolved : Resolved) (write : Bool) : Bool :=
  resolved.sources.any (fun s => loan.carrierIndexed s.root !write)

/-- Both programs are loan states of the model. The shared borrow records
    `s` with a live link to `k`, the end of `k` retires it, and the end of
    `s` leaves `w` alone. -/
theorem retain_recorded :
    heldE.borrow [Proj.field 1] 5 false cellX = heldSX ∧
    Held.outlive heldE.loan 7 heldSX = retainedS ∧
    Recorded world lentMem retainLedger ∧ retainLedger.held = [retainedS, heldW] ∧
    retainLedger.vacant = [] ∧
    Recorded world lentMem releasedLedger ∧ releasedLedger.loans = [heldW.loan] := by
  have first :=
    Recorded.borrow heldW [] 1 true cellW entry_recorded (Or.inl (List.Mem.head _)) (by decide)
      (by decide) rfl
  have second :=
    Recorded.borrow heldE [Proj.field 1] 5 false cellX first (Or.inl (by decide)) (by decide)
      (by decide) rfl
  have third := Recorded.finish heldE.loan 7 second (by decide)
  exact ⟨by decide, by decide, third, by decide, rfl,
    Recorded.finish retainedS.loan 8 third (by decide), by decide⟩

/-- The retained exclusive footprint, found by the crossed slot alone. In
    the state after `k` ended, a read of `*w.r` through `w` reads the slot
    `w.r` on its way, and that slot is inside the footprint of `k`, which
    the shared `s` keeps at the kind `k` had. The test refuses the read
    against `s`. The referent itself is no conflict, since the cut takes it
    out of `*w`: without the crossed storages the test admits it. The read
    does touch the cell of `w.r`, which `k` covered.

    The root filter finds `s` all the same. The crossed slot is on root 0,
    which is the root of the one source of the place, and the only
    footprint of `s` that a read asks for is the retained one: `s` itself
    is shared. The index takes it at the kind it retired with. Taken at the
    kind of `s` instead, as a mutant of `push` would, the index lists `s`
    for no root of a read, and the candidate scan admits the read that the
    scan of every loan refuses. -/
theorem retained_crossed_refused :
    (wholeW.place readR).sources = [referentName] ∧
    (wholeW.place readR).crossed = [(referentName, storageR)] ∧
    refuses retainedS.loan (wholeW.place readR) false = true ∧
    refusesWithoutCrossed retainedS.loan (wholeW.place readR) false = false ∧
    Touches lentMem wholeW readR slotR ∧ Covers lentMem exclusiveAll slotR ∧
    retainedS.loan.mutable = false ∧ retiredK ∈ retainedS.loan.parents ∧
    (∀ footprint ∈ retainedS.loan.footprints, (false || footprint.2) = true →
      footprint = (endedK.sources, endedK.mutable)) ∧
    storageR.root = referentName.root ∧ storageAll.root = storageR.root ∧
    retainedS.loan.candidate (wholeW.place readR) false = true ∧
    retainedS.loan.carrierCandidate (wholeW.place readR) false = false :=
  ⟨by decide, by decide, by decide, by decide,
    Or.inl ⟨[Proj.field 0], true, [], rfl, rfl⟩, ⟨[Proj.field 0], by decide, rfl⟩,
    rfl, List.Mem.head _, by decide, rfl, rfl, by decide, by decide⟩

/-- What `root_filter` and `crossed_root` give for that refusal: the slot
    `w.r` that the read crossed has the root of a source of the place, and
    `s` has a footprint with a source on that root that a read asks for,
    which is the retained footprint of `k`. -/
theorem retained_root_filter :
    (∃ s ∈ (wholeW.place readR).sources, s.root = storageR.root) ∧
    ∃ s ∈ (wholeW.place readR).sources, ∃ footprint ∈ retainedS.loan.footprints,
      (false || footprint.2) = true ∧ ∃ t ∈ footprint.1, t.root = s.root ∧
        footprint = (endedK.sources, endedK.mutable) := by
  obtain ⟨s, hs, footprint, hf, kind, t, ht, root⟩ :=
    root_filter wholeW readR retained_crossed_refused.2.2.1
  have crossed : (referentName, storageR) ∈ (wholeW.place readR).crossed := by decide
  exact ⟨crossed_root wholeW readR crossed,
    s, hs, footprint, hf, kind, t, ht, root, retained_crossed_refused.2.2.2.2.2.2.2.2.1 _ hf kind⟩

/-- The twin, with `s` ended before the read. No loan of the state refuses
    it, and the candidate scan admits it as the scan of every loan does.
    With `s` held the scan of every loan and the candidate scan both refuse
    it. -/
theorem released_admitted :
    releasedLedger.loans.any (fun g => refuses g (wholeW.place readR) false) = false ∧
    (releasedLedger.loans.filter (fun g => g.candidate (wholeW.place readR) false)).any
      (fun g => refuses g (wholeW.place readR) false) = false ∧
    retainLedger.loans.any (fun g => refuses g (wholeW.place readR) false) = true ∧
    (retainLedger.loans.filter (fun g => g.candidate (wholeW.place readR) false)).any
      (fun g => refuses g (wholeW.place readR) false) = true ∧
    (retainLedger.loans.filter (fun g => g.carrierCandidate (wholeW.place readR) false)).any
      (fun g => refuses g (wholeW.place readR) false) = false := by
  decide

/-! ## Root map updates -/

/-- End `k` and reinsert its child `s` with the retired link. The shared
    source and the exclusive footprint both use root 0. -/
def retainedTable : Loans :=
  ((Loans.empty.push heldE.loan).push heldSX.loan).removePlace [(1, [(5, retainedS.loan)])]

theorem retained_reindexed :
    retainedTable.values 5 = some retainedS.loan ∧
    retainedTable.targets 0 = some [5] ∧ retainedTable.mutableTargets 0 = some [5] ∧
    5 ∈ retainedTable.candidates (wholeW.place readR) false ∧
    (retainedTable.remove 5).targets 0 = none ∧
    (retainedTable.remove 5).mutableTargets 0 = none := by
  decide

/-- Reuse the holder for a loan on root 1 alone. Compare with inserting
    the same value and sources without first removing the old loan. -/
def nextLoan : Loan := ⟨5, [{ storageAll with root := 1 }], false, []⟩

def staleTable : Loans := retainedTable.edit true 5 (pruneCovered nextLoan)

theorem replacement_clears :
    (retainedTable.push nextLoan).values 5 = staleTable.values 5 ∧
    (retainedTable.push nextLoan).targets 1 = some [5] ∧
    (retainedTable.push nextLoan).targets 0 = none ∧
    (retainedTable.push nextLoan).mutableTargets 0 = none ∧
    5 ∉ (retainedTable.push nextLoan).candidates (wholeW.place readR) false ∧
    5 ∈ staleTable.candidates (wholeW.place readR) false := by
  decide

/-- The run borrowed directly, so the kept state alone has a loan for
    holder 1. The join both preserves that vacant loan and adds its link
    to holder 5. Ending holder 1 must then visit holder 5. -/
def vacantTable : Loans :=
  throughLedger.snapshot.meet ((Loans.empty.extend entryLedger.loans).borrow 0
    [Proj.field 1] 5 true) throughLedger.active directLedger.active

def endedTable : Loans := vacantTable.endLocal vacantLedger.active 1 7

theorem vacant_agreement :
    Agrees vacantTable vacantLedger ∧ Agrees endedTable (vacantLedger.finish heldE.loan 7) ∧
    ¬ Agrees (vacantTable.remove 1) (vacantLedger.finish heldE.loan 7) ∧
    vacantTable.values 1 = some heldE.loan ∧ vacantTable.values 5 = some (earlierX.loan true) ∧
    endedTable.values 5 = some (laterX.loan true) ∧
    (Loans.empty.push loopCarrier).values 7 = some { loopCarrier with parents := [] } := by
  have start : Along entryLedger (Loans.empty.extend entryLedger.loans) := by
    apply Along.entry (recorded_distinct entry_recorded)
    intro x member
    have eq : x = heldW.loan := List.mem_singleton.mp member
    rw [eq]
    rfl
  have direct := Along.borrow heldW [Proj.field 1] 5 true cellX start (by decide) (by decide)
  have joined : Along vacantLedger vacantTable :=
    Along.joinRight (recorded_static through_recorded.1) direct
      (recorded_distinct direct_recorded.1)
  have ended : Along (vacantLedger.finish heldE.loan 7) endedTable :=
    Along.finish heldE.loan 7 joined (recorded_distinct join_recorded.1) (by decide)
  refine ⟨joined.sound.2, ended.sound.2, ?_, by decide, by decide, by decide, by decide⟩
  intro stale
  have wrong := (stale 5 (laterX.loan true)).mpr ⟨by decide, rfl⟩
  exact absurd wrong (by decide)

/-- Static checks the loans as given. Replaying the untaken table
    through push would change even a left-only loan of the join. -/
def loopSnapshot : Ledger := Ledger.untaken [loopCarrier] [] [7]

theorem static_snapshot :
    Static loopSnapshot.loans loopSnapshot.maybeLive ∧
    (loopSnapshot.snapshot.meet Loans.empty [7] []).values 7 = some loopCarrier ∧
    (Loans.empty.extend loopSnapshot.loans).values 7 ≠ some loopCarrier := by
  decide

/-! ## A join with a path this memory cannot run -/

/-- Every cell holds data. The cell of `w.r` holds no reference here, so
    `*w.r` names nothing. No typed memory of `W { r: &T, x, y }` is like
    this: the example stands for a place that denotes in some memories
    only, as the payload of a variant does. -/
def nullMem : Mem := fun _ => Val.data

/-- In `nullMem` a path that names a cell has no dereference. -/
theorem nullMem_fields :
    ∀ (p : Path) (c d : Cell), addr nullMem c p = some d → ∀ kind, Proj.deref kind ∉ p
  | [], _, _, _, _ => by
      intro inside
      cases inside
  | Proj.field index :: p, c, d, h, kind => by
      have next : addr nullMem (c.ext index) p = some d := h
      intro inside
      cases inside with
      | tail _ later => exact nullMem_fields p (c.ext index) d next kind later
  | Proj.deref _ :: _, _, d, h, _ => by
      have nothing : (Option.none : Option Cell) = some d := h
      cases nothing

theorem nullMem_named {root : Nat} {p : Path} {c : Cell}
    (named : den world nullMem root p = some c) (kind : Bool) : Proj.deref kind ∉ p :=
  nullMem_fields p _ c named kind

theorem nullMem_no_exclusive : ∀ c t, nullMem c ≠ Val.ref t false := by
  intro c t h
  have plain : Val.data = Val.ref t false := h
  cases plain

/-- Fact 1 holds in `nullMem`: no name goes through a stored reference. -/
theorem nullMem_lent : Lent world nullMem := by
  intro r₁ r₂ s t x c _ _ ds _
  exact nullMem_named ds true (List.mem_append.mpr (Or.inr (List.Mem.head _)))

/-- `let s = &*w.r`, holder 12: the loan `Op::Borrow` records for it through
    `w`. It reads the stored `&T`, so it has no links. -/
def armS : Loan :=
  { holder := 12, sources := [referentName], mutable := false, parents := [] }

/-- The state the kernel has at the end of the arm `{ s = &*w.r }`: the
    loans of `s` and of `w`, both live. It is written with no reference
    and no cell. -/
def armState : Ledger := Ledger.untaken [armS, heldW.loan] [12, 0] [12, 0]

/-- `let s; if c { s = &*w.r }` for a run that skipped the arm, where
    `merge` keeps the state of the run. -/
def skipLedger : Ledger := entryLedger.joinLeft armState

/-- The same where `merge` keeps the state of the arm. -/
def skipRightLedger : Ledger := armState.joinRight entryLedger

/-- `let t = &mut w.x`, holder 13, after that join. -/
def heldT : Held :=
  { holder := { id := 13, source := storageX, links := [linkW], cell := cellX }, mutable := true }

def skipTLedger : Ledger := skipLedger.borrow heldW [Proj.field 1] 13 true cellX

/-- `armState` is what the modeled `Op::Borrow` leaves, whatever cell a run
    of the arm would give `s`, and the join with that ledger is the join
    with the state alone. -/
theorem arm_state (cell : Cell) :
    (entryLedger.borrow heldW [Proj.field 0, Proj.deref true] 12 false cell).loans =
      armState.loans ∧
    (entryLedger.borrow heldW [Proj.field 0, Proj.deref true] 12 false cell).live =
      armState.live ∧
    (entryLedger.borrow heldW [Proj.field 0, Proj.deref true] 12 false cell).maybeLive =
      armState.maybeLive ∧
    entryLedger.joinLeft (entryLedger.borrow heldW [Proj.field 0, Proj.deref true] 12 false cell) =
      skipLedger := by
  have loans :
      (entryLedger.borrow heldW [Proj.field 0, Proj.deref true] 12 false cell).loans =
        armState.loans :=
    (show
      (entryLedger.borrow heldW [Proj.field 0, Proj.deref true] 12 false cell).loans =
        (entryLedger.borrow heldW [Proj.field 0, Proj.deref true] 12 false outside).loans
      from rfl).trans (by decide)
  exact ⟨loans, rfl, rfl, joinLeft_reads entryLedger loans rfl rfl⟩

/-- The join rule the model had before `Static`: `Recorded` with a run of
    both paths at a join, each in this memory with a cell for every
    borrow. -/
inductive RecordedBoth (w : World) (m : Mem) : Ledger → Prop
  | entry (held : List Held) :
      (held.map (fun g => g.holder.id)).Nodup →
      (∀ g ∈ held, g.holder.links = [] ∧ Names w m g.holder ∧ WellCut g.holder.source ∧
        g.holder.sources = [g.holder.source]) →
      RecordedBoth w m
        { held := held, anc := fun child holder retired => child = holder ∧ retired = none }
  | borrow {l : Ledger} (h : Held) (rest : Path) (dst : Nat) (mutable : Bool) (cell : Cell) :
      RecordedBoth w m l → (h ∈ l.held ∨ h.loan ∈ l.vacant) →
      h.holder.id ∈ l.live →
      dst ∉ l.maybeLive →
      den w m h.holder.source.root (h.holder.source.path ++ rest) = some cell →
      RecordedBoth w m (l.borrow h rest dst mutable cell)
  | finish {l : Ledger} (old : Loan) (instruction : Nat) :
      RecordedBoth w m l → old ∈ l.loans →
      RecordedBoth w m (l.finish old instruction)
  | joinLeft {a b : Ledger} :
      RecordedBoth w m a → RecordedBoth w m b → RecordedBoth w m (a.joinLeft b)
  | joinRight {a b : Ledger} :
      RecordedBoth w m a → RecordedBoth w m b → RecordedBoth w m (a.joinRight b)

/-- Every state that rule reached is a state of `Recorded`. -/
theorem both_recorded {w : World} {m : Mem} {l : Ledger} (reached : RecordedBoth w m l) :
    Recorded w m l := by
  induction reached with
  | entry held distinct unlinked => exact Recorded.entry held distinct unlinked
  | borrow h rest dst mutable cell _ source live fresh named ih =>
      exact Recorded.borrow h rest dst mutable cell ih source live fresh named
  | finish old instruction _ inside ih => exact Recorded.finish old instruction ih inside
  | joinLeft _ _ ihA ihB => exact recorded_join_left ihA ihB
  | joinRight _ _ ihA ihB => exact recorded_join_right ihA ihB

/-- A join adds no source: a source of the loan `merge` leaves a holder is
    a source of a loan one of the paths had for it. -/
theorem mergeLoan_sources {left right : Option Loan} {activeLeft activeRight : List Nat}
    {x : Loan} (merged : mergeLoan left right activeLeft activeRight = some x) {s : SourceBound}
    (inside : s ∈ x.sources) :
    (∃ l, left = some l ∧ s ∈ l.sources) ∨ ∃ r, right = some r ∧ s ∈ r.sources := by
  cases left with
  | none =>
      cases right with
      | none => cases merged
      | some r =>
          have shape :
              pruneCovered { r with sources := normalizeSources (r.sources ++ r.sources) } = x :=
            Option.some.inj merged
          rw [← shape] at inside
          have listed : s ∈ normalizeSources (r.sources ++ r.sources) := inside
          cases List.mem_append.mp (normalizeSources_sub _ listed) with
          | inl first => exact Or.inr ⟨r, rfl, first⟩
          | inr second => exact Or.inr ⟨r, rfl, second⟩
  | some l =>
      cases right with
      | none =>
          have shape : l = x := Option.some.inj merged
          rw [← shape] at inside
          exact Or.inl ⟨l, rfl, inside⟩
      | some r =>
          have shape : joinLoan l r activeLeft activeRight = x := Option.some.inj merged
          rw [← shape] at inside
          have listed : s ∈ normalizeSources (l.sources ++ r.sources) := inside
          cases List.mem_append.mp (normalizeSources_sub _ listed) with
          | inl mine => exact Or.inl ⟨l, rfl, mine⟩
          | inr theirs => exact Or.inr ⟨r, rfl, theirs⟩

/-- Under the rule with a run of both paths, no loan of a state reached in
    `nullMem` has a dereference in a source. An entry loan names a cell. A
    borrow names one through a source of the holder it goes through, and
    every source of its loan is a source of that holder's loan with the
    same projections after it. The end of a holder and a join add no
    source. -/
theorem both_null_fields {l : Ledger} (reached : RecordedBoth world nullMem l) :
    ∀ x ∈ l.loans, ∀ s ∈ x.sources, ∀ kind, Proj.deref kind ∉ s.path := by
  induction reached with
  | entry held _ unlinked =>
      intro x hx s hs kind
      cases mem_loans.mp hx with
      | inl listed =>
          obtain ⟨g, hg, e⟩ := listed
          obtain ⟨_, names, _, single⟩ := unlinked g hg
          rw [← e] at hs
          have member : s ∈ g.holder.sources := hs
          rw [single] at member
          simp only [List.mem_singleton] at member
          rw [member]
          exact nullMem_named names kind
      | inr vacant =>
          have none : x ∈ ([] : List Loan) := vacant
          cases none
  | borrow h rest dst mutable cell reached source _ _ named ih =>
      intro x hx s hs kind
      rw [borrow_loans] at hx
      cases hx with
      | head =>
          have listed := source.elim (fun held => held_loan held) (fun vacant => vacant_loan vacant)
          have links := recorded_linked (both_recorded reached)
          have member : s ∈ (h.holder.reborrow h.mutable rest dst mutable cell).sources := hs
          have same :
              (h.holder.reborrow h.mutable rest dst mutable cell).sources =
                (h.holder.place rest).sources :=
            borrowLoan_sources h.holder.id h.holder.sources h.holder.links h.mutable rest dst
              mutable
          rw [same] at member
          obtain ⟨_, b, hb, _, path⟩ :=
            (resolvePlace_wellCut h.holder.id h.holder.links (links.cuts h.loan listed) rest).1 s
              member
          rw [path]
          intro inside
          cases List.mem_append.mp inside with
          | inl before => exact ih h.loan listed b hb kind before
          | inr after => exact nullMem_named named kind (List.mem_append.mpr (Or.inr after))
      | tail _ later => exact ih x later s hs kind
  | finish old instruction _ _ ih =>
      intro x hx s hs
      obtain ⟨y, hy, _, _, sources, _⟩ := finish_loans hx
      rw [sources] at hs
      exact ih y hy s hs
  | joinLeft _ _ ihA ihB =>
      intro x hx s hs
      obtain ⟨left, right, merged, fromA, fromB⟩ := joinLeft_loans_from hx
      cases mergeLoan_sources merged hs with
      | inl mine =>
          obtain ⟨l, same, inside⟩ := mine
          exact ihA l (fromA l same) s inside
      | inr theirs =>
          obtain ⟨r, same, inside⟩ := theirs
          exact ihB r (fromB r same) s inside
  | joinRight _ _ ihA ihB =>
      intro x hx s hs
      obtain ⟨left, right, merged, fromA, fromB⟩ := joinRight_loans_from hx
      cases mergeLoan_sources merged hs with
      | inl mine =>
          obtain ⟨l, same, inside⟩ := mine
          exact ihA l (fromA l same) s inside
      | inr theirs =>
          obtain ⟨r, same, inside⟩ := theirs
          exact ihB r (fromB r same) s inside

theorem null_entry_recorded : Recorded world nullMem entryLedger :=
  Recorded.entry [heldW] (by decide) (by
    intro g hg
    simp only [List.mem_singleton] at hg
    rw [hg]
    exact ⟨rfl, rfl, rfl, rfl⟩)

/-- The rule with a run of both paths, in `nullMem`. The run skips the arm,
    and its own path is a run under that rule. `*w.r` names no cell, so the
    arm has no borrow step, and no state that rule reaches lists the loan
    of `s`, whatever references it holds. The kernel's state after the
    join lists it, whichever state `merge` keeps. So the ledger after the
    join is no state of that rule, nor is the one after `let t = &mut
    w.x`, and `recorded_access_untouched` said nothing of the write that
    follows. -/
theorem static_join_unreached :
    den world nullMem 0 [Proj.field 0, Proj.deref true] = none ∧
    RecordedBoth world nullMem entryLedger ∧
    (∀ l, RecordedBoth world nullMem l → armS ∉ l.loans) ∧
    armS ∈ skipLedger.loans ∧ armS ∈ skipRightLedger.loans ∧ armS ∈ skipTLedger.loans ∧
    ¬ RecordedBoth world nullMem skipLedger ∧ ¬ RecordedBoth world nullMem skipRightLedger ∧
    ¬ RecordedBoth world nullMem skipTLedger := by
  have unreached : ∀ l, RecordedBoth world nullMem l → armS ∉ l.loans := by
    intro l reached inside
    exact both_null_fields reached armS inside referentName (List.Mem.head _) true (by decide)
  have entry : RecordedBoth world nullMem entryLedger :=
    RecordedBoth.entry [heldW] (by decide) (by
      intro g hg
      simp only [List.mem_singleton] at hg
      rw [hg]
      exact ⟨rfl, rfl, rfl, rfl⟩)
  exact ⟨rfl, entry, unreached, by decide, by decide, by decide,
    fun reached => unreached _ reached (by decide),
    fun reached => unreached _ reached (by decide),
    fun reached => unreached _ reached (by decide)⟩

/-- With the other path `Static`, that join is a step. The state of the arm
    is `Static`, by computation and with no memory. The ledger after the
    join is reached in `nullMem`, whichever state `merge` keeps: the run
    holds `w`, the loan of `s` is listed with no reference, and `s` is not
    live and is possibly live. It lists the loans `merge` records. `let t
    = &mut w.x` is then a step too. -/
theorem static_join_recorded :
    Static armState.loans armState.maybeLive ∧
    Recorded world nullMem skipLedger ∧
    skipLedger.held = [heldW] ∧ skipLedger.vacant = [armS] ∧
    12 ∉ skipLedger.live ∧ 12 ∈ skipLedger.maybeLive ∧
    skipLedger.loans = mergeLoans entryLedger.loans armState.loans ∧
    Recorded world nullMem skipRightLedger ∧
    skipRightLedger.held = [heldW] ∧ skipRightLedger.vacant = [armS] ∧
    Recorded world nullMem skipTLedger ∧ skipTLedger.held = [heldT, heldW] := by
  have joined : Recorded world nullMem skipLedger :=
    Recorded.joinLeft null_entry_recorded (by decide)
  exact ⟨by decide, joined, by decide, by decide, by decide, by decide, joinLeft_loans _ _,
    Recorded.joinRight (by decide) null_entry_recorded, by decide, by decide,
    Recorded.borrow heldW [Proj.field 1] 13 true cellX joined (Or.inl (by decide)) (by decide)
      (by decide) rfl,
    by decide⟩

theorem skipT_no_descent : ¬ skipTLedger.path 0 13 none := by
  intro descends
  have unfolded : 0 = 13 ∧ (none : Option RetiredLoan) = none := descends
  exact absurd unfolded.1 (by decide)

/-- `w.y = 1` after that join and `let t = &mut w.x`. The test admits the
    write against every loan the kernel holds. It touches the cell of
    `w.y`, `t` covers the cell of `w.x`, and `recorded_access_untouched`
    gives that the write touches no cell `t` covers: `w` descends from no
    loan of `t` on the path the run took. -/
theorem static_join_untouched :
    skipTLedger.loans.any (fun g => refuses g (wholeW.place [Proj.field 2]) true) = false ∧
    Touches nullMem wholeW [Proj.field 2] cellY ∧ Covers nullMem heldT.holder cellX ∧
    ∀ d, Touches nullMem wholeW [Proj.field 2] d → ¬ Covers nullMem heldT.holder d :=
  ⟨by decide, Or.inr ⟨[], rfl⟩, ⟨[], owned_nil, rfl⟩,
    fun d touched covered =>
      skipT_no_descent
        (recorded_access_untouched (unique_of_no_exclusive nullMem_no_exclusive) nullMem_lent
          (stable_refl _ _) static_join_recorded.2.2.2.2.2.2.2.2.2.2.1 (g := heldT) (h := heldW)
          (rest := [Proj.field 2]) (write := true) (by decide) (by decide) (by decide) rfl
          (by decide) d touched covered)⟩

/-- The loan of `s` recorded with no cut on `*w.r`. -/
def uncutS : Loan := { armS with sources := [forgetCut referentName] }

/-- The loan of `s` with a live link to holder 1, which has no loan in the
    state of the arm. -/
def danglingS : Loan := { armS with parents := [linkE] }

/-- `Static` is not vacuous, and the join needs each thing it asks. Four
    states of the arm, each failing one of them: a source of the loan of
    `s` without its cut, a live link of it to a holder with no loan, two
    loans for `s`, and `s` not possibly live. `Static` refuses each. The
    join of the run with each of them is a ledger without what the join
    theorems conclude: the first two are not `Kept`, and the last two are
    not `Tracked`, with two loans for one holder and with a holder that
    has a loan and that `put` would take as a destination. -/
theorem unstatic_join_countermodel :
    ¬ Static [uncutS, heldW.loan] [12, 0] ∧
    ¬ Kept world nullMem
        (entryLedger.joinLeft (Ledger.untaken [uncutS, heldW.loan] [12, 0] [12, 0])) ∧
    ¬ Static [danglingS, heldW.loan] [12, 0] ∧
    ¬ Kept world nullMem
        (entryLedger.joinLeft (Ledger.untaken [danglingS, heldW.loan] [12, 0] [12, 0])) ∧
    ¬ Static [armS, armS, heldW.loan] [12, 0] ∧
    ¬ Tracked (entryLedger.joinLeft (Ledger.untaken [armS, armS, heldW.loan] [12, 0] [12, 0])) ∧
    ¬ Static [armS, heldW.loan] [0] ∧
    ¬ Tracked (entryLedger.joinLeft (Ledger.untaken [armS, heldW.loan] [12, 0] [0])) := by
  refine ⟨by decide, ?_, by decide, ?_, by decide, ?_, by decide, ?_⟩
  · intro kept
    exact absurd (kept.cuts uncutS (by decide) (forgetCut referentName) (by decide)) (by decide)
  · intro kept
    exact absurd (kept.live danglingS (by decide) linkE (by decide) rfl) (by decide)
  · intro tracked
    exact absurd tracked.distinct (by decide)
  · intro tracked
    exact absurd (tracked.owned 12 (by decide)) (by decide)

end Vva.ReferentCut
