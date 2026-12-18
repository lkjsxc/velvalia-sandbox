import ReferentCutGhost

/-!
# Soundness of the cut of a stored shared reference

Under the three facts, with exclusive storage a tree and with the link
invariant:

- `cut_separation`: the overlap the cut removes is no overlap in memory;
- `admitted_access_untouched`: an access the kernel test admits touches no
  cell that a live exclusive loan covers, unless the accessing reference
  descends from that loan;
- `admitted_write_unread`: a write the kernel test admits changes no cell
  that a live loan may read, with the same exception;
- `retired_access_untouched`, `retired_write_unread`: the same for an ended
  loan whose footprint a live loan retains;
- `pruned_access_untouched`, `pruned_write_unread`: the loop rule keeps the
  restriction of the link it drops;
- `boundCovers_sound`, `covers_permits`, `coveredRetired_inside`: covering
  is containment in memory, for the excuse and for the loop rule;
- `stepped_link_sound`: one step of the walk gathers no definite link that
  can excuse but to the loan of the holder it steps through or to a loan
  that holder's reference descends from (`ReferentCutLinks` carries this to
  the loans the kernel records);
- `copied_link_sound`: the same for the step of a shared borrow that copies
  the reference in a shared holder, where the copied footprint excuses
  nothing;
- `joinParents_covers_left`, `joinParents_covers_right`: `join_parents` read
  on names. A joined link that `Parent::covers` calls proven for a source
  of one alternative names the loan of a link that alternative had, proven
  for that source. No memory is read, so the source may name a referent;
- `walkPaths_from`, `place_link_sound`: the walk through a holder with
  several sources follows one path for each and `finish_path` joins their
  links. A link of the place that can excuse and is proven for the end of
  the path the reference came by names the holder's loan or a loan the
  reference descends from. The access theorems take the place with every
  source and assume `Holder.Sourced` of the holder;
- `shared_link_sound`: the same for the walk of a shared borrow form
  through such a holder, whether its step copies the reference or not;
- `external_write_same`, `body_stable`: fact 2 follows from
  `check_external_write`.
-/

namespace Vva.ReferentCut

/-! ## Paths -/

theorem owned_nil : Owned [] := by
  intro h
  cases h

theorem owned_head {p : Proj} {rest : Path} (h : Owned (p :: rest)) :
    p ≠ Proj.deref true := by
  intro e
  apply h
  rw [e]
  exact List.Mem.head _

theorem owned_tail {p : Proj} {rest : Path} (h : Owned (p :: rest)) : Owned rest :=
  fun inside => h (List.Mem.tail _ inside)

theorem owned_cons {p : Proj} {rest : Path} (hp : p ≠ Proj.deref true)
    (hr : Owned rest) : Owned (p :: rest) := by
  intro h
  cases h with
  | head => exact hp rfl
  | tail _ inside => exact hr inside

theorem owned_append_left {a b : Path} (h : Owned (a ++ b)) : Owned a :=
  fun inside => h (List.mem_append.mpr (Or.inl inside))

theorem owned_append_right {a b : Path} (h : Owned (a ++ b)) : Owned b :=
  fun inside => h (List.mem_append.mpr (Or.inr inside))

theorem owned_append {a b : Path} (ha : Owned a) (hb : Owned b) : Owned (a ++ b) :=
  fun inside => (List.mem_append.mp inside).elim ha hb

theorem not_owned_shared (s t : Path) : ¬ Owned (s ++ Proj.deref true :: t) :=
  fun h => h (List.mem_append.mpr (Or.inr (List.Mem.head _)))

/-- A path stays in the storage, or has a first shared dereference. -/
theorem split_shared :
    ∀ p : Path, Owned p ∨ ∃ s t, p = s ++ Proj.deref true :: t ∧ Owned s
  | [] => Or.inl owned_nil
  | x :: rest =>
      if hx : x = Proj.deref true then
        Or.inr ⟨[], rest, by rw [hx]; rfl, owned_nil⟩
      else
        match split_shared rest with
        | Or.inl h => Or.inl (owned_cons hx h)
        | Or.inr ⟨s, t, e, hs⟩ =>
            Or.inr ⟨x :: s, t, by rw [e]; rfl, owned_cons hx hs⟩

/-- An owned prefix of a path ends before its first shared dereference. -/
theorem owned_prefix_of_split :
    ∀ (n : Path) {z s t : Path}, Owned n →
      n ++ z = s ++ Proj.deref true :: t → ∃ u, s = n ++ u
  | [], _, s, _, _, _ => ⟨s, rfl⟩
  | x :: n, z, [], t, hn, e => by
      have e' : x :: (n ++ z) = Proj.deref true :: t := e
      injection e' with hx _
      exact absurd hx (owned_head hn)
  | x :: n, z, y :: s, t, hn, e => by
      have e' : x :: (n ++ z) = y :: (s ++ Proj.deref true :: t) := e
      injection e' with hxy hrest
      obtain ⟨u, hu⟩ := owned_prefix_of_split n (owned_tail hn) hrest
      exact ⟨u, by rw [hu, hxy]; rfl⟩

theorem prefix_of_length_le :
    ∀ (a : Path) {z s y : Path}, a ++ z = s ++ y → a.length ≤ s.length →
      ∃ u, s = a ++ u
  | [], _, s, _, _, _ => ⟨s, rfl⟩
  | x :: a, z, [], y, _, hl => by
      exact absurd hl (Nat.not_succ_le_zero _)
  | x :: a, z, v :: s, y, e, hl => by
      have e' : x :: (a ++ z) = v :: (s ++ y) := e
      injection e' with hxv hrest
      obtain ⟨u, hu⟩ := prefix_of_length_le a hrest (Nat.le_of_succ_le_succ hl)
      exact ⟨u, by rw [hu, hxv]; rfl⟩

theorem cutOf_owned : ∀ {p : Path}, Owned p → cutOf p = 0
  | [], _ => rfl
  | x :: rest, h => by
      have hx : x ≠ Proj.deref true := owned_head h
      have ih : cutOf rest = 0 := cutOf_owned (owned_tail h)
      simp [cutOf, hx, ih]

theorem cutOf_shared :
    ∀ (s : Path) {t : Path}, Owned s →
      cutOf (s ++ Proj.deref true :: t) = s.length + 1
  | [], _, _ => by simp [cutOf]
  | x :: s, t, h => by
      have hx : x ≠ Proj.deref true := owned_head h
      have ih : cutOf (s ++ Proj.deref true :: t) = s.length + 1 :=
        cutOf_shared s (owned_tail h)
      simp [cutOf, hx, ih]

/-- The cut lies on the path. -/
theorem cutOf_le : ∀ p : Path, cutOf p ≤ p.length
  | [] => Nat.le_refl 0
  | x :: rest => by
      have ih := cutOf_le rest
      by_cases hx : x = Proj.deref true
      · simp [cutOf, hx]
      · cases found : cutOf rest with
        | zero => simp [cutOf, hx, found]
        | succ k =>
            rw [found] at ih
            simp only [cutOf, hx, if_false, found, List.length_cons]
            omega

/-- A longer path keeps the cut of a prefix that has one. A prefix that
    stays in the storage leaves the cut behind it, if there is one. -/
theorem cutOf_append (a t : Path) :
    cutOf (a ++ t) = cutOf a ∨ (cutOf (a ++ t) = 0 ∨ a.length < cutOf (a ++ t)) := by
  cases split_shared a with
  | inr h =>
      obtain ⟨s, u, e, hs⟩ := h
      refine Or.inl ?_
      rw [e, List.append_assoc]
      show cutOf (s ++ Proj.deref true :: (u ++ t)) = cutOf (s ++ Proj.deref true :: u)
      rw [cutOf_shared s hs, cutOf_shared s hs]
  | inl owned =>
      cases split_shared t with
      | inl ht => exact Or.inr (Or.inl (cutOf_owned (owned_append owned ht)))
      | inr h =>
          obtain ⟨s, u, e, hs⟩ := h
          refine Or.inr (Or.inr ?_)
          rw [e, ← List.append_assoc, cutOf_shared (a ++ s) (owned_append owned hs),
            List.length_append]
          omega

/-! ## The kernel test on names -/

theorem isPrefix_iff {a b : Path} : isPrefix a b = true ↔ ∃ t, b = a ++ t := by
  constructor
  · intro h
    simp only [isPrefix, Bool.and_eq_true, decide_eq_true_eq] at h
    refine ⟨b.drop a.length, ?_⟩
    have split := (List.take_append_drop a.length b).symm
    rw [← h.2] at split
    exact split
  · intro h
    obtain ⟨t, e⟩ := h
    rw [e]
    simp [isPrefix]

theorem pathOverlaps_of_append_eq :
    ∀ (a c : Path) {b d : Path}, a ++ b = c ++ d → pathOverlaps a c = true
  | [], c, _, _, _ => by cases c <;> rfl
  | _ :: _, [], _, _, _ => rfl
  | x :: a, y :: c, b, d, e => by
      have e' : x :: (a ++ b) = y :: (c ++ d) := e
      injection e' with hxy hrest
      simp [pathOverlaps, hxy, pathOverlaps_of_append_eq a c hrest]

/-- Two storage names that are prefixes of one path overlap. -/
theorem overlapsBound_storage {a g : SourceBound} (ha : a.cut = 0) (hg : g.cut = 0)
    (root : a.root = g.root) (paths : pathOverlaps a.path g.path = true) :
    overlapsBound a [g] = true := by
  simp [overlapsBound, overlaps, holdsReference, ha, hg, root, paths]

theorem overlapsBound_mem {a x : SourceBound} {xs : List SourceBound} (held : x ∈ xs)
    (hit : overlapsBound a [x] = true) : overlapsBound a xs = true := by
  simp only [overlapsBound, List.any_cons, List.any_nil, Bool.or_false] at hit
  simp only [overlapsBound, List.any_eq_true]
  exact ⟨x, held, hit⟩

/-- `holds_reference` says what its comment says: the storage name is a
    prefix of the storage of the first shared reference on the referent's
    path. -/
theorem holdsReference_storage {a b : SourceBound} (wb : WellCut b)
    (held : holdsReference a b = true) :
    ∃ s t u, b.path = s ++ Proj.deref true :: t ∧ Owned s ∧ s = a.path ++ u := by
  simp only [holdsReference, Bool.and_eq_true, decide_eq_true_eq] at held
  obtain ⟨short, pre⟩ := held
  obtain ⟨z, hz⟩ := isPrefix_iff.mp pre
  cases split_shared b.path with
  | inl owned =>
      rw [wb, cutOf_owned owned] at short
      exact absurd short (Nat.not_lt_zero _)
  | inr h =>
      obtain ⟨s, t, e, hs⟩ := h
      rw [wb, e, cutOf_shared s hs] at short
      have le : a.path.length ≤ s.length := Nat.le_of_lt_succ short
      obtain ⟨u, hu⟩ := prefix_of_length_le a.path (hz.symm.trans e) le
      exact ⟨s, t, u, e, hs, hu⟩

/-! ## `name_cut` -/

theorem scan_cut {source : SourceBound} (hcut : source.cut ≠ 0) :
    ∀ (todo : Path) (index : Nat) (read : Bool) (storage : Option SourceBound),
      (nameCutScan source index todo read storage).source = source ∧
        (nameCutScan source index todo read storage).storage = storage
  | [], _, _, _ => ⟨rfl, rfl⟩
  | p :: rest, index, read, storage => by
      by_cases hp : p = Proj.deref true
      · simp only [nameCutScan, hp, if_true, hcut, if_false]
        exact scan_cut hcut rest (index + 1) true storage
      · simp only [nameCutScan, hp, if_false]
        exact scan_cut hcut rest (index + 1) read storage

theorem scan_owned (source : SourceBound) :
    ∀ (todo : Path) (index : Nat) (read : Bool) (storage : Option SourceBound),
      Owned todo →
      nameCutScan source index todo read storage =
        { source := source, read := read, storage := storage }
  | [], _, _, _, _ => rfl
  | p :: rest, index, read, storage, h => by
      have hp : p ≠ Proj.deref true := owned_head h
      simp only [nameCutScan, hp, if_false]
      exact scan_owned source rest (index + 1) read storage (owned_tail h)

theorem scan_shared {source : SourceBound} (hcut : source.cut = 0) :
    ∀ (s t : Path) (index : Nat) (read : Bool) (storage : Option SourceBound),
      Owned s →
      (nameCutScan source index (s ++ Proj.deref true :: t) read storage).source =
          { source with cut := index + s.length + 1 } ∧
        (nameCutScan source index (s ++ Proj.deref true :: t) read storage).storage =
          some { root := source.root, path := source.path.take (index + s.length),
                 cut := 0 }
  | [], t, index, read, storage, _ => by
      have step :
          nameCutScan source index ([] ++ Proj.deref true :: t) read storage =
            nameCutScan { source with cut := index + 1 } (index + 1) t true
              (some { root := source.root, path := source.path.take index, cut := 0 }) := by
        simp [nameCutScan, hcut]
      rw [step]
      have named : ({ source with cut := index + 1 } : SourceBound).cut ≠ 0 :=
        Nat.succ_ne_zero index
      exact scan_cut named t (index + 1) true _
  | p :: s, t, index, read, storage, h => by
      have hp : p ≠ Proj.deref true := owned_head h
      have step :
          nameCutScan source index ((p :: s) ++ Proj.deref true :: t) read storage =
            nameCutScan source (index + 1) (s ++ Proj.deref true :: t) read storage := by
        simp [nameCutScan, hp]
      rw [step]
      have ih := scan_shared hcut s t (index + 1) read storage (owned_tail h)
      have shift : index + 1 + s.length = index + (p :: s).length := by
        simp [Nat.add_comm, Nat.add_left_comm]
      rw [shift] at ih
      exact ih

theorem written_start (holder rest : Path) :
    (holder ++ rest).length - rest.length = holder.length := by
  simp

/-- A path that stays in the storage keeps its name and crosses nothing. -/
theorem endName_owned (source : SourceBound) {rest : Path} (hrest : Owned rest) :
    endName source rest =
      { source := { source with path := source.path ++ rest }, read := false, storage := none } := by
  simp [endName, nameCut, written_start, scan_owned _ _ _ _ _ hrest]

/-- A source that already has its cut keeps it and crosses nothing. -/
theorem endName_cut {source : SourceBound} (rest : Path) (hcut : source.cut ≠ 0) :
    (endName source rest).source = { source with path := source.path ++ rest } ∧
      (endName source rest).storage = none := by
  have named : ({ source with path := source.path ++ rest } : SourceBound).cut ≠ 0 := hcut
  have scan := scan_cut named rest source.path.length false none
  simp [endName, nameCut, written_start, scan.1, scan.2]

/-- A path in the storage that reads a stored shared reference: the cut is
    that dereference and the crossed storage is the place of the reference. -/
theorem endName_shared {source : SourceBound} {s t : Path} (hcut : source.cut = 0)
    (hs : Owned s) :
    (endName source (s ++ Proj.deref true :: t)).source =
        { root := source.root, path := source.path ++ (s ++ Proj.deref true :: t),
          cut := source.path.length + s.length + 1 } ∧
      (endName source (s ++ Proj.deref true :: t)).storage =
        some { root := source.root, path := source.path ++ s, cut := 0 } := by
  have named :
      ({ source with path := source.path ++ (s ++ Proj.deref true :: t) } : SourceBound).cut = 0 :=
    hcut
  have scan := scan_shared named s t source.path.length false none hs
  have taken :
      (source.path ++ (s ++ Proj.deref true :: t)).take (source.path.length + s.length) =
        source.path ++ s := by
    rw [← List.append_assoc, ← List.length_append]
    exact List.take_left
  simp only [taken] at scan
  simp [endName, nameCut, written_start, scan.1, scan.2]

/-- The end of a path keeps the cut at the first shared dereference, and a
    storage it crossed is a storage name. -/
theorem endName_wellCut {source : SourceBound} (wellCut : WellCut source) (rest : Path) :
    WellCut (endName source rest).source ∧ (endName source rest).source.root = source.root ∧
      (endName source rest).source.path = source.path ++ rest ∧
      ∀ storage, (endName source rest).storage = some storage →
        storage.cut = 0 ∧ Owned storage.path := by
  cases split_shared source.path with
  | inr h =>
      obtain ⟨s, t, e, hs⟩ := h
      have hcut : source.cut ≠ 0 := by
        rw [wellCut, e, cutOf_shared s hs]
        exact Nat.succ_ne_zero _
      obtain ⟨named, crossed⟩ := endName_cut rest hcut
      rw [named, crossed]
      refine ⟨?_, rfl, rfl, ?_⟩
      · show source.cut = cutOf (source.path ++ rest)
        rw [wellCut, e, List.append_assoc]
        show cutOf (s ++ Proj.deref true :: t) = cutOf (s ++ Proj.deref true :: (t ++ rest))
        rw [cutOf_shared s hs, cutOf_shared s hs]
      · intro storage inside
        cases inside
  | inl owned =>
      have hcut : source.cut = 0 := by rw [wellCut]; exact cutOf_owned owned
      cases split_shared rest with
      | inl hrest =>
          rw [endName_owned source hrest]
          refine ⟨?_, rfl, rfl, ?_⟩
          · show source.cut = cutOf (source.path ++ rest)
            rw [hcut, cutOf_owned (owned_append owned hrest)]
          · intro storage inside
            cases inside
      | inr h =>
          obtain ⟨s, t, e, hs⟩ := h
          obtain ⟨named, crossed⟩ := endName_shared (t := t) hcut hs
          rw [e, named, crossed]
          refine ⟨?_, rfl, rfl, ?_⟩
          · show source.path.length + s.length + 1 =
              cutOf (source.path ++ (s ++ Proj.deref true :: t))
            rw [← List.append_assoc, cutOf_shared (source.path ++ s) (owned_append owned hs),
              List.length_append]
          · intro storage inside
            injection inside with same
            rw [← same]
            exact ⟨rfl, owned_append owned hs⟩

/-! ## Memory -/

theorem addr_append (m : Mem) :
    ∀ (p q : Path) (c : Cell),
      addr m c (p ++ q) = (addr m c p).bind (fun d => addr m d q)
  | [], _, _ => rfl
  | Proj.field index :: p, q, c => by
      show addr m (c.ext index) (p ++ q) = (addr m (c.ext index) p).bind _
      exact addr_append m p q (c.ext index)
  | Proj.deref shared :: p, q, c => by
      show (match m c with
            | Val.ref target kind => if kind = shared then addr m target (p ++ q) else none
            | Val.data => none) =
          (match m c with
            | Val.ref target kind => if kind = shared then addr m target p else none
            | Val.data => none).bind _
      cases m c with
      | data => rfl
      | ref target kind =>
          by_cases hk : kind = shared
          · simp only [hk, if_true]
            exact addr_append m p q target
          · simp only [hk, if_false]
            rfl

/-- Fact 2 at work: what a holder reaches now has the name it had at entry. -/
theorem holder_name {w : World} {entry now : Mem} {h : Holder}
    (stable : Stable w entry now) (names : Names w entry h) (x : Path) :
    addr now h.cell x = den w entry h.source.root (h.source.path ++ x) := by
  have held : addr now (w.base h.source.root) h.source.path = some h.cell := by
    have same := stable h.source.root h.source.path
    unfold den at same
    rw [same]
    exact names
  have through : den w now h.source.root (h.source.path ++ x) = addr now h.cell x := by
    unfold den
    rw [addr_append, held]
    rfl
  rw [← through]
  exact stable _ _

/-- Facts 0 and 1: a cell of the storage has its one owned name and no
    other name at all. -/
theorem storage_name_unique {w : World} {m : Mem} (unique : Unique w m)
    (lent : Lent w m) {r₁ r₂ : Nat} {x y : Path} {d : Cell} (hx : Owned x)
    (dx : den w m r₁ x = some d) (dy : den w m r₂ y = some d) :
    r₁ = r₂ ∧ x = y := by
  cases split_shared y with
  | inl hy => exact unique r₁ r₂ x y d hx hy dx dy
  | inr h =>
      obtain ⟨s, t, e, hs⟩ := h
      rw [e] at dy
      exact absurd dx (lent r₂ r₁ s t x d hs hx dy)

/-! ## The removed overlap -/

/-- The overlap the cut removes is no overlap in memory: a storage name that
    `holds_reference` separates from a referent name shares no cell with it,
    whatever is reached from the referent. Facts 1 and 2 carry it. -/
theorem cut_separation {w : World} {entry now : Mem} (lent : Lent w entry)
    (stable : Stable w entry now) {a b : SourceBound} (wb : WellCut b)
    (held : holdsReference a b = true) :
    ∀ d, (∃ e, Owned e ∧ den w now a.root (a.path ++ e) = some d) →
      ¬ (∃ e, den w now b.root (b.path ++ e) = some d) := by
  intro d storage referent
  obtain ⟨s, t, u, eb, hs, es⟩ := holdsReference_storage wb held
  obtain ⟨e, he, da⟩ := storage
  obtain ⟨e', db⟩ := referent
  rw [stable] at da db
  have ownedA : Owned a.path := by
    apply owned_append_left (b := u)
    rw [← es]
    exact hs
  rw [eb, List.append_assoc] at db
  exact lent b.root a.root s (t ++ e') (a.path ++ e) d hs (owned_append ownedA he) db da

/-! ## Covering and the excuse rule -/

theorem prefix_of_length_gt :
    ∀ (s : Path) {a z y : Path} {x : Proj}, a ++ z = s ++ x :: y → s.length < a.length →
      ∃ u, a = s ++ x :: u
  | [], [], _, _, _, _, hl => absurd hl (Nat.lt_irrefl _)
  | [], v :: a, z, y, x, e, _ => by
      have e' : v :: (a ++ z) = x :: y := e
      injection e' with hv _
      exact ⟨a, by rw [hv]; rfl⟩
  | _ :: _, [], _, _, _, _, hl => absurd hl (Nat.not_lt_zero _)
  | v :: s, c :: a, z, y, x, e, hl => by
      have e' : c :: (a ++ z) = v :: (s ++ x :: y) := e
      injection e' with hcv hrest
      obtain ⟨u, hu⟩ := prefix_of_length_gt s hrest (Nat.lt_of_succ_lt_succ hl)
      exact ⟨u, by rw [hu, hcv]; rfl⟩

/-- `bound_covers` is containment in memory: what the inner bound stands
    for, the outer bound stands for. The cut is what makes it so: storage
    that holds a stored shared reference does not stand for the referent. -/
theorem boundCovers_sound {w : World} {m : Mem} {outer inner : SourceBound}
    (wo : WellCut outer) (wi : WellCut inner)
    (covered : boundCovers outer inner = true) :
    ∀ c, Denotes w m inner c → Denotes w m outer c := by
  intro c ⟨e, he, de⟩
  simp only [boundCovers, Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at covered
  obtain ⟨⟨root, pre⟩, apart⟩ := covered
  obtain ⟨t, ht⟩ := isPrefix_iff.mp pre
  refine ⟨t ++ e, ?_, ?_⟩
  · intro ocut
    cases split_shared inner.path with
    | inl owned =>
        have icut : inner.cut = 0 := by rw [wi]; exact cutOf_owned owned
        apply owned_append _ (he icut)
        apply owned_append_right (a := outer.path)
        rw [← ht]
        exact owned
    | inr h =>
        obtain ⟨s, t', es, hs⟩ := h
        have icut : inner.cut = s.length + 1 := by rw [wi, es]; exact cutOf_shared s hs
        have long : s.length < outer.path.length := by
          apply Nat.lt_of_not_le
          intro short
          have held : holdsReference outer inner = true := by
            simp only [holdsReference, Bool.and_eq_true, decide_eq_true_eq]
            exact ⟨by rw [icut]; exact Nat.lt_succ_of_le short, pre⟩
          rw [held] at apart
          cases apart
        obtain ⟨u, hu⟩ := prefix_of_length_gt s (ht.symm.trans es) long
        have named : outer.cut = s.length + 1 := by rw [wo, hu]; exact cutOf_shared s hs
        rw [named] at ocut
        exact absurd ocut (Nat.succ_ne_zero _)
  · rw [root, ← List.append_assoc, ← ht]
    exact de

/-- The excuse rule in memory: a link that `covers` calls proven for a
    source is proven for every cell the source stands for. -/
theorem covers_permits {w : World} {m : Mem} {p : Parent} {s : SourceBound}
    (cuts : ∀ bound ∈ p.only, WellCut bound) (ws : WellCut s)
    (proven : p.covers s = true) : ∀ c, Denotes w m s c → Permits w m p c := by
  intro c dc
  simp only [Parent.covers, Bool.and_eq_true, Bool.or_eq_true, List.isEmpty_iff,
    List.any_eq_true] at proven
  obtain ⟨definite, empty | ⟨bound, inside, covered⟩⟩ := proven
  · exact ⟨definite, Or.inl empty⟩
  · exact ⟨definite,
      Or.inr ⟨bound, inside, boundCovers_sound (cuts bound inside) ws covered c dc⟩⟩

/-- The same for a holder that points into storage, where the cut plays no
    part: a bound that is a prefix of a storage name stands for its cell. -/
theorem covers_permits_storage {w : World} {m : Mem} {p : Parent} {h : Holder}
    (names : Names w m h) (owned : Owned h.source.path)
    (proven : p.covers h.source = true) : Permits w m p h.cell := by
  simp only [Parent.covers, Bool.and_eq_true, Bool.or_eq_true, List.isEmpty_iff,
    List.any_eq_true] at proven
  obtain ⟨definite, empty | ⟨bound, inside, covered⟩⟩ := proven
  · exact ⟨definite, Or.inl empty⟩
  · simp only [boundCovers, Bool.and_eq_true, decide_eq_true_eq] at covered
    obtain ⟨⟨root, pre⟩, _⟩ := covered
    obtain ⟨t, ht⟩ := isPrefix_iff.mp pre
    refine ⟨definite, Or.inr ⟨bound, inside, t, fun _ => ?_, ?_⟩⟩
    · apply owned_append_right (a := bound.path)
      rw [← ht]
      exact owned
    · rw [root, ← ht]
      exact names

/-- The loop rule in memory: a retired link that `covered_retired` prunes
    has its footprint inside the carrier's own sources, held as strongly. -/
theorem coveredRetired_inside {w : World} {m : Mem} {loan : Loan} {parent : Parent}
    {old : RetiredLoan} (retired : parent.retired = some old)
    (cuts : ∀ s ∈ loan.sources, WellCut s) (oldCuts : ∀ s ∈ old.sources, WellCut s)
    (covered : coveredRetired loan parent = true) :
    (old.mutable = true → loan.mutable = true) ∧
      ∀ inner ∈ old.sources, ∀ c, Denotes w m inner c →
        ∃ outer ∈ loan.sources, Denotes w m outer c := by
  simp only [coveredRetired, retired, Bool.and_eq_true, Bool.or_eq_true, List.all_eq_true,
    List.any_eq_true, Bool.not_eq_true'] at covered
  obtain ⟨strong, inside⟩ := covered
  refine ⟨?_, ?_⟩
  · intro exclusive
    cases strong with
    | inl h => exact h
    | inr h =>
        rw [exclusive] at h
        cases h
  · intro inner member c dc
    obtain ⟨outer, held, bound⟩ := inside inner member
    exact ⟨outer, held,
      boundCovers_sound (cuts outer held) (oldCuts inner member) bound c dc⟩

/-! ## One step of the walk -/

theorem mergeLink_only {joined parent : Parent} (hj : joined.only = [])
    (hp : parent.only = []) : (mergeLink joined parent).only = [] := by
  simp [mergeLink, extendBounds, hj, hp]

/-- A link of the list `inherit_parent` leaves was there, is the new link,
    or is the new link joined to one for the same loan. -/
theorem inheritParent_from :
    ∀ (parents : List Parent) {parent x : Parent}, x ∈ inheritParent parents parent →
      x ∈ parents ∨ x = parent ∨
        ∃ joined ∈ parents, joined.sameLoan parent = true ∧ x = mergeLink joined parent
  | [], parent, x, inside => by
      have listed : x ∈ [parent] := inside
      simp only [List.mem_singleton] at listed
      exact Or.inr (Or.inl listed)
  | first :: rest, parent, x, inside => by
      by_cases same : first.sameLoan parent = true
      · have unfolded :
            inheritParent (first :: rest) parent = mergeLink first parent :: rest := by
          simp [inheritParent, same]
        rw [unfolded] at inside
        cases inside with
        | head => exact Or.inr (Or.inr ⟨first, List.Mem.head _, same, rfl⟩)
        | tail _ later => exact Or.inl (List.Mem.tail _ later)
      · have unfolded :
            inheritParent (first :: rest) parent = first :: inheritParent rest parent := by
          simp [inheritParent, same]
        rw [unfolded] at inside
        cases inside with
        | head => exact Or.inl (List.Mem.head _)
        | tail _ later =>
            cases inheritParent_from rest later with
            | inl h => exact Or.inl (List.Mem.tail _ h)
            | inr h =>
                cases h with
                | inl e => exact Or.inr (Or.inl e)
                | inr m =>
                    obtain ⟨joined, held, sameLoan, e⟩ := m
                    exact Or.inr (Or.inr ⟨joined, List.Mem.tail _ held, sameLoan, e⟩)

/-- Along one path any proven link grants access, and nothing else does. A
    link of the joined list names a loan that a link before joining named,
    and where it is definite, that link was. -/
theorem joined_from :
    ∀ (more init : List Parent) {x : Parent},
      (∀ q ∈ init, q.only = []) → (∀ q ∈ more, q.only = []) →
      x ∈ more.foldl inheritParent init →
      x.only = [] ∧
        ∃ q, (q ∈ init ∨ q ∈ more) ∧ q.holder = x.holder ∧ q.retired = x.retired ∧
          (x.definite = true → q.definite = true)
  | [], _, x, plain, _, inside => ⟨plain x inside, x, Or.inl inside, rfl, rfl, id⟩
  | p :: more, init, x, plain, plainMore, inside => by
      have plainNext : ∀ q ∈ inheritParent init p, q.only = [] := by
        intro q member
        cases inheritParent_from init member with
        | inl h => exact plain q h
        | inr h =>
            cases h with
            | inl e =>
                rw [e]
                exact plainMore p (List.Mem.head _)
            | inr m =>
                obtain ⟨joined, held, _, e⟩ := m
                rw [e]
                exact mergeLink_only (plain joined held) (plainMore p (List.Mem.head _))
      have step : x ∈ more.foldl inheritParent (inheritParent init p) := inside
      obtain ⟨only, q, member, holder, retired, definite⟩ :=
        joined_from more (inheritParent init p) plainNext
          (fun q h => plainMore q (List.Mem.tail _ h)) step
      refine ⟨only, ?_⟩
      cases member with
      | inr later => exact ⟨q, Or.inr (List.Mem.tail _ later), holder, retired, definite⟩
      | inl merged =>
          cases inheritParent_from init merged with
          | inl h => exact ⟨q, Or.inl h, holder, retired, definite⟩
          | inr h =>
              cases h with
              | inl e =>
                  exact ⟨q, Or.inr (by rw [e]; exact List.Mem.head _), holder, retired, definite⟩
              | inr m =>
                  obtain ⟨joined, held, same, e⟩ := m
                  simp only [Parent.sameLoan, Bool.and_eq_true, decide_eq_true_eq] at same
                  rw [e] at holder retired definite
                  cases strong : joined.definite with
                  | true => exact ⟨joined, Or.inl held, holder, retired, fun _ => strong⟩
                  | false =>
                      refine ⟨p, Or.inr (List.Mem.head _), same.1.symm.trans holder,
                        same.2.symm.trans retired, ?_⟩
                      intro proven
                      have either : (joined.definite || p.definite) = true := definite proven
                      rw [strong] at either
                      exact either

/-- The links a step gathers from `first` on: each has an empty `only`, and
    names the loan `first` names or a loan that a link of the stepped
    holder's loan names. Where it is definite, that link is proven for the
    holder's source. -/
theorem gathered_from {first : Parent} {source : SourceBound} {links : List Parent} {x : Parent}
    (plainFirst : first.only = [])
    (inside : x ∈ (links.map (fun p => p.along source)).foldl inheritParent [first]) :
    x.only = [] ∧
      ((x.holder = first.holder ∧ x.retired = first.retired) ∨
        ∃ q ∈ links, q.holder = x.holder ∧ q.retired = x.retired ∧
          (x.definite = true → q.covers source = true)) := by
  have plain : ∀ q ∈ [first], q.only = [] := by
    intro q member
    simp only [List.mem_singleton] at member
    rw [member]
    exact plainFirst
  have plainMore : ∀ q ∈ links.map (fun p => p.along source), q.only = [] := by
    intro q member
    obtain ⟨r, _, e⟩ := List.mem_map.mp member
    rw [← e]
    rfl
  obtain ⟨only, q, member, sameHolder, sameRetired, definite⟩ :=
    joined_from _ _ plain plainMore inside
  refine ⟨only, ?_⟩
  cases member with
  | inl own =>
      simp only [List.mem_singleton] at own
      rw [own] at sameHolder sameRetired
      exact Or.inl ⟨sameHolder.symm, sameRetired.symm⟩
  | inr inherited =>
      obtain ⟨r, hr, e⟩ := List.mem_map.mp inherited
      rw [← e] at sameHolder sameRetired definite
      exact Or.inr ⟨r, hr, sameHolder, sameRetired, definite⟩

/-- The links one step of the walk gathers: each has an empty `only`, and
    names the holder it stepped through or a loan that a link of that
    holder's loan names. Where it is definite, that link is proven for the
    holder's source. -/
theorem stepped_from {holder : Nat} {source : SourceBound} {links : List Parent} {x : Parent}
    (inside : x ∈ steppedLinks holder source links) :
    x.only = [] ∧
      ((x.holder = holder ∧ x.retired = none) ∨
        ∃ q ∈ links, q.holder = x.holder ∧ q.retired = x.retired ∧
          (x.definite = true → q.covers source = true)) :=
  gathered_from (first := { holder := holder, retired := none, definite := true, only := [] })
    rfl inside

/-- The links a shared borrow has after it copied the reference in a shared
    holder: the copied footprint, which has no instruction, or a loan that a
    link of the copied loan names. -/
theorem copied_from {holder : Nat} {sources : List SourceBound} {source : SourceBound}
    {links : List Parent} {x : Parent} (inside : x ∈ copiedLinks holder sources source links) :
    x.only = [] ∧
      ((x.holder = holder ∧
          x.retired = some { instruction := none, sources := sources, mutable := false }) ∨
        ∃ q ∈ links, q.holder = x.holder ∧ q.retired = x.retired ∧
          (x.definite = true → q.covers source = true)) :=
  gathered_from
    (first :=
      { holder := holder
        retired := some { instruction := none, sources := sources, mutable := false }
        definite := true
        only := [] })
    rfl inside

/-- One step of the walk keeps the link invariant. A definite link that can
    excuse among the links gathered through a holder names that holder's
    loan, or a loan the reference in that holder descends from. -/
theorem stepped_link_sound {w : World} {m : Mem} {anc : Ancestry} {h : Holder}
    (links : LinkSound w m anc h) (names : Names w m h) (owned : Owned h.source.path)
    {p : Parent} (inside : p ∈ steppedLinks h.id h.source h.links)
    (excuses : p.excuses = true) (definite : p.definite = true) :
    anc h.id p.holder p.retired := by
  cases (stepped_from inside).2 with
  | inl own =>
      rw [own.1, own.2]
      exact links.self
  | inr inherited =>
      obtain ⟨q, hq, holder, retired, proven⟩ := inherited
      have same : q.excuses = true := by
        unfold Parent.excuses
        rw [retired]
        exact excuses
      have descends :=
        links.proven q hq same owned (covers_permits_storage names owned (proven definite))
      rw [holder, retired] at descends
      exact descends

/-- The step that copies keeps the link invariant too. The copy is the
    reference in the holder, so it descends from what that reference
    descends from. A definite link that can excuse among the links of the
    copy names such a loan: the copied footprint has no instruction and
    excuses nothing, whatever sources it lists. `source` is the source the
    copied reference came by. -/
theorem copied_link_sound {w : World} {m : Mem} {anc : Ancestry} {h : Holder}
    (links : LinkSound w m anc h) (names : Names w m h) (owned : Owned h.source.path)
    {sources : List SourceBound} {p : Parent}
    (inside : p ∈ copiedLinks h.id sources h.source h.links)
    (excuses : p.excuses = true) (definite : p.definite = true) :
    anc h.id p.holder p.retired := by
  cases (copied_from inside).2 with
  | inl own =>
      unfold Parent.excuses at excuses
      rw [own.2] at excuses
      cases excuses
  | inr inherited =>
      obtain ⟨q, hq, holder, retired, proven⟩ := inherited
      have same : q.excuses = true := by
        unfold Parent.excuses
        rw [retired]
        exact excuses
      have descends :=
        links.proven q hq same owned (covers_permits_storage names owned (proven definite))
      rw [holder, retired] at descends
      exact descends

/-! ## A join on names -/

/-- `bound_covers` is transitive where the inner bounds have their cut. -/
theorem boundCovers_trans {outer mid inner : SourceBound} (wm : WellCut mid)
    (wi : WellCut inner) (first : boundCovers outer mid = true)
    (second : boundCovers mid inner = true) : boundCovers outer inner = true := by
  simp only [boundCovers, Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at first second
  obtain ⟨⟨rootA, preA⟩, apartA⟩ := first
  obtain ⟨⟨rootB, preB⟩, apartB⟩ := second
  obtain ⟨u, hu⟩ := isPrefix_iff.mp preA
  obtain ⟨v, hv⟩ := isPrefix_iff.mp preB
  have pre : isPrefix outer.path inner.path = true :=
    isPrefix_iff.mpr ⟨u ++ v, by rw [hv, hu, List.append_assoc]⟩
  have innerLow : ¬ mid.path.length < inner.cut := by
    intro short
    have held : holdsReference mid inner = true := by
      simp only [holdsReference, Bool.and_eq_true, decide_eq_true_eq]
      exact ⟨short, preB⟩
    rw [held] at apartB
    cases apartB
  have midLow : ¬ outer.path.length < mid.cut := by
    intro short
    have held : holdsReference outer mid = true := by
      simp only [holdsReference, Bool.and_eq_true, decide_eq_true_eq]
      exact ⟨short, preA⟩
    rw [held] at apartA
    cases apartA
  have innerCut : inner.cut = cutOf (mid.path ++ v) := by rw [wi, hv]
  have midCut : mid.cut = cutOf mid.path := wm
  have apart : holdsReference outer inner = false := by
    cases held : holdsReference outer inner with
    | false => rfl
    | true =>
        simp only [holdsReference, Bool.and_eq_true, decide_eq_true_eq] at held
        have short := held.1
        cases cutOf_append mid.path v with
        | inl same =>
            rw [innerCut, same, ← midCut] at short
            exact absurd short midLow
        | inr behind =>
            cases behind with
            | inl zero =>
                rw [innerCut, zero] at short
                exact absurd short (Nat.not_lt_zero _)
            | inr long =>
                rw [← innerCut] at long
                exact absurd long innerLow
  simp only [boundCovers, Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true']
  exact ⟨⟨rootA.trans rootB, pre⟩, apart⟩

/-- A bound overlaps what it covers, as `overlaps_bound` reads them. -/
theorem boundCovers_overlaps {outer inner : SourceBound} (wo : WellCut outer)
    (covered : boundCovers outer inner = true) : overlapsBound outer [inner] = true := by
  simp only [boundCovers, Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at covered
  obtain ⟨⟨root, pre⟩, apart⟩ := covered
  obtain ⟨t, ht⟩ := isPrefix_iff.mp pre
  have paths : pathOverlaps outer.path inner.path = true := by
    apply pathOverlaps_of_append_eq outer.path inner.path (b := t) (d := [])
    rw [List.append_nil]
    exact ht.symm
  have back : holdsReference inner outer = false := by
    cases held : holdsReference inner outer with
    | false => rfl
    | true =>
        simp only [holdsReference, Bool.and_eq_true, decide_eq_true_eq] at held
        have low : outer.cut ≤ outer.path.length := by
          have cut : outer.cut = cutOf outer.path := wo
          rw [cut]
          exact cutOf_le outer.path
        have long : outer.path.length ≤ inner.path.length := by
          rw [ht, List.length_append]
          exact Nat.le_add_right _ _
        exact absurd held.1 (Nat.not_lt.mpr (Nat.le_trans low long))
  simp [overlapsBound, overlaps, root, paths, apart, back]

/-- A link proven for a bound is proven for what the bound covers. -/
theorem covers_of_covered {p : Parent} {bound s : SourceBound} (wb : WellCut bound)
    (ws : WellCut s) (proven : p.covers bound = true) (covered : boundCovers bound s = true) :
    p.covers s = true := by
  simp only [Parent.covers, Bool.and_eq_true, Bool.or_eq_true, List.isEmpty_iff,
    List.any_eq_true] at proven ⊢
  obtain ⟨definite, empty | ⟨outer, inside, first⟩⟩ := proven
  · exact ⟨definite, Or.inl empty⟩
  · exact ⟨definite, Or.inr ⟨outer, inside, boundCovers_trans wb ws first covered⟩⟩

/-- A bound that `exclusive_bounds` keeps overlaps none of the others. -/
theorem exclusive_apart {bound s : SourceBound} {bounds others : List SourceBound}
    (inside : bound ∈ exclusiveBounds bounds others) (held : s ∈ others)
    (hit : overlapsBound bound [s] = true) : False := by
  have apart := (List.mem_filter.mp inside).2
  rw [overlapsBound_mem held hit] at apart
  exact absurd apart (by decide)

theorem joinProven_loan (link : Parent) (left : Option Parent) (sources : List SourceBound)
    (right : Option Parent) (others : List SourceBound) :
    (joinProven link left sources right others).holder = link.holder ∧
      (joinProven link left sources right others).retired = link.retired := by
  unfold joinProven
  dsimp only
  split <;> exact ⟨rfl, rfl⟩

theorem joinParent_loan (p : Parent) (right : Option Parent)
    (sources others : List SourceBound) :
    (joinParent p (some p) sources right others).holder = p.holder ∧
      (joinParent p (some p) sources right others).retired = p.retired := by
  cases right with
  | none => exact joinProven_loan p (some p) sources none others
  | some r =>
      have unfolded :
          joinParent p (some p) sources (some r) others =
            if p = r ∧ sources = others then p
            else joinProven p (some p) sources (some r) others := rfl
      rw [unfolded]
      by_cases same : p = r ∧ sources = others
      · rw [if_pos same]
        exact ⟨rfl, rfl⟩
      · rw [if_neg same]
        exact joinProven_loan p (some p) sources (some r) others

/-- A source of an alternative is proven by its link or is among the
    unproven. -/
theorem proven_or_unproven (parent : Option Parent) {sources : List SourceBound}
    {s : SourceBound} (held : s ∈ sources) :
    provenFor parent s = true ∨ s ∈ (splitProven parent sources).2 := by
  cases proven : provenFor parent s with
  | true => exact Or.inl rfl
  | false =>
      refine Or.inr (List.mem_filter.mpr ⟨held, ?_⟩)
      rw [proven]
      rfl

/-- What a joined link is proven for, read on names: every source, where
    both alternatives proved it for all of theirs, and otherwise what the
    bounds cover that `exclusive_bounds` keeps of what either proved. -/
theorem joinProven_covers {link : Parent} {left right : Option Parent}
    {sources others : List SourceBound} {s : SourceBound}
    (proven : (joinProven link left sources right others).covers s = true) :
    ((splitProven left sources).2 = [] ∧ (splitProven right others).2 = []) ∨
      ∃ bound, boundCovers bound s = true ∧
        (bound ∈ exclusiveBounds (splitProven left sources).1 (splitProven right others).2 ∨
          bound ∈ exclusiveBounds (splitProven right others).1 (splitProven left sources).2) := by
  unfold joinProven at proven
  by_cases all :
      ((splitProven left sources).2.isEmpty && (splitProven right others).2.isEmpty) = true
  · simp only [Bool.and_eq_true, List.isEmpty_iff] at all
    exact Or.inl all
  · simp only [all] at proven
    simp only [Parent.covers, Bool.and_eq_true, Bool.or_eq_true, List.any_eq_true] at proven
    obtain ⟨definite, empty | ⟨bound, inside, covered⟩⟩ := proven
    · have filled :
          (!(extendBounds
              (exclusiveBounds (splitProven left sources).1 (splitProven right others).2)
              (exclusiveBounds (splitProven right others).1
                (splitProven left sources).2)).isEmpty) = true := definite
      have none :
          (extendBounds
              (exclusiveBounds (splitProven left sources).1 (splitProven right others).2)
              (exclusiveBounds (splitProven right others).1
                (splitProven left sources).2)).isEmpty = true := empty
      rw [none] at filled
      cases filled
    · have member :
          bound ∈
            exclusiveBounds (splitProven left sources).1 (splitProven right others).2 ++
              exclusiveBounds (splitProven right others).1 (splitProven left sources).2 :=
        inside
      exact Or.inr ⟨bound, covered, List.mem_append.mp member⟩

/-- A joined link that is proven for a source of one alternative: that
    alternative proved it for the source. A bound the other alternative
    proved covers the source and so overlaps it, and `exclusive_bounds` kept
    it only where this alternative proved every source it overlaps. -/
theorem alternative_covers {mine theirs : Option Parent} {sources others : List SourceBound}
    (cutsMine : ∀ t ∈ sources, WellCut t) (cutsTheirs : ∀ t ∈ others, WellCut t)
    {s : SourceBound} (held : s ∈ sources)
    (sides :
      (splitProven mine sources).2 = [] ∨
        ∃ bound, boundCovers bound s = true ∧
          (bound ∈ exclusiveBounds (splitProven mine sources).1 (splitProven theirs others).2 ∨
            bound ∈ exclusiveBounds (splitProven theirs others).1 (splitProven mine sources).2)) :
    provenFor mine s = true := by
  cases proven_or_unproven mine held with
  | inl proven => exact proven
  | inr unproven =>
      cases sides with
      | inl none =>
          rw [none] at unproven
          cases unproven
      | inr some =>
          obtain ⟨bound, covered, side⟩ := some
          cases side with
          | inl own =>
              have member : bound ∈ (splitProven mine sources).1 := (List.mem_filter.mp own).1
              obtain ⟨listed, proven⟩ := List.mem_filter.mp member
              cases mine with
              | none => cases proven
              | some l =>
                  exact covers_of_covered (cutsMine bound listed) (cutsMine s held) proven covered
          | inr other =>
              have member : bound ∈ (splitProven theirs others).1 :=
                (List.mem_filter.mp other).1
              have boundCut : WellCut bound := cutsTheirs bound (List.mem_filter.mp member).1
              exact (exclusive_apart other unproven (boundCovers_overlaps boundCut covered)).elim

theorem joinProven_covers_left {link : Parent} {left right : Option Parent}
    {sources others : List SourceBound} (cutsLeft : ∀ t ∈ sources, WellCut t)
    (cutsRight : ∀ t ∈ others, WellCut t) {s : SourceBound} (held : s ∈ sources)
    (proven : (joinProven link left sources right others).covers s = true) :
    provenFor left s = true := by
  apply alternative_covers (theirs := right) cutsLeft cutsRight held
  cases joinProven_covers proven with
  | inl all => exact Or.inl all.1
  | inr some => exact Or.inr some

theorem joinProven_covers_right {link : Parent} {left right : Option Parent}
    {sources others : List SourceBound} (cutsLeft : ∀ t ∈ sources, WellCut t)
    (cutsRight : ∀ t ∈ others, WellCut t) {s : SourceBound} (held : s ∈ others)
    (proven : (joinProven link left sources right others).covers s = true) :
    provenFor right s = true := by
  apply alternative_covers (theirs := left) cutsRight cutsLeft held
  cases joinProven_covers proven with
  | inl all => exact Or.inl all.2
  | inr some =>
      obtain ⟨bound, covered, side⟩ := some
      exact Or.inr ⟨bound, covered, side.symm⟩

/-- A joined link proven for a source of the left alternative: the left
    alternative's link is proven for that source. -/
theorem joinParent_covers_left {link l : Parent} {right : Option Parent}
    {sources others : List SourceBound} (cutsLeft : ∀ t ∈ sources, WellCut t)
    (cutsRight : ∀ t ∈ others, WellCut t) {s : SourceBound} (held : s ∈ sources)
    (proven : (joinParent link (some l) sources right others).covers s = true) :
    l.covers s = true := by
  have core :
      (joinProven link (some l) sources right others).covers s = true → l.covers s = true :=
    fun joined => joinProven_covers_left cutsLeft cutsRight held joined
  cases right with
  | none => exact core proven
  | some r =>
      have unfolded :
          joinParent link (some l) sources (some r) others =
            if l = r ∧ sources = others then l
            else joinProven link (some l) sources (some r) others := rfl
      rw [unfolded] at proven
      by_cases same : l = r ∧ sources = others
      · rw [if_pos same] at proven
        exact proven
      · rw [if_neg same] at proven
        exact core proven

/-- A link the left alternative lacks is proven for none of its sources. -/
theorem joinParent_covers_left_none {link : Parent} {right : Option Parent}
    {sources others : List SourceBound} (cutsLeft : ∀ t ∈ sources, WellCut t)
    (cutsRight : ∀ t ∈ others, WellCut t) {s : SourceBound} (held : s ∈ sources)
    (proven : (joinParent link none sources right others).covers s = true) : False := by
  have unfolded :
      joinParent link none sources right others = joinProven link none sources right others := by
    cases right <;> rfl
  rw [unfolded] at proven
  have impossible := joinProven_covers_left cutsLeft cutsRight held proven
  cases impossible

/-- A joined link proven for a source of the right alternative: the right
    alternative's link is proven for that source. -/
theorem joinParent_covers_right {link r : Parent} {left : Option Parent}
    {sources others : List SourceBound} (cutsLeft : ∀ t ∈ sources, WellCut t)
    (cutsRight : ∀ t ∈ others, WellCut t) {s : SourceBound} (held : s ∈ others)
    (proven : (joinParent link left sources (some r) others).covers s = true) :
    r.covers s = true := by
  have core :
      (joinProven link left sources (some r) others).covers s = true → r.covers s = true :=
    fun joined => joinProven_covers_right cutsLeft cutsRight held joined
  cases left with
  | none => exact core proven
  | some l =>
      have unfolded :
          joinParent link (some l) sources (some r) others =
            if l = r ∧ sources = others then l
            else joinProven link (some l) sources (some r) others := rfl
      rw [unfolded] at proven
      by_cases same : l = r ∧ sources = others
      · rw [if_pos same, same.1] at proven
        exact proven
      · rw [if_neg same] at proven
        exact core proven

/-- A link the right alternative lacks is proven for none of its sources. -/
theorem joinParent_covers_right_none {link : Parent} {left : Option Parent}
    {sources others : List SourceBound} (cutsLeft : ∀ t ∈ sources, WellCut t)
    (cutsRight : ∀ t ∈ others, WellCut t) {s : SourceBound} (held : s ∈ others)
    (proven : (joinParent link left sources none others).covers s = true) : False := by
  have unfolded :
      joinParent link left sources none others = joinProven link left sources none others := by
    cases left <;> rfl
  rw [unfolded] at proven
  have impossible := joinProven_covers_right cutsLeft cutsRight held proven
  cases impossible

/-- Across alternatives a link grants access only to sources that come from
    alternatives which proved it. A joined link that is proven for a source
    of the left alternative names the loan of a link the left alternative
    had, proven for that source. This reads names and no memory: the test of
    `access` asks `covers` of a source, which may name a referent. -/
theorem joinParents_covers_left {parents other : List Parent}
    {sources others : List SourceBound} (cutsLeft : ∀ t ∈ sources, WellCut t)
    (cutsRight : ∀ t ∈ others, WellCut t) {s : SourceBound} (held : s ∈ sources)
    {x : Parent} (inside : x ∈ joinParents parents sources other others)
    (proven : x.covers s = true) :
    ∃ q ∈ parents, q.holder = x.holder ∧ q.retired = x.retired ∧ q.covers s = true := by
  unfold joinParents at inside
  cases List.mem_append.mp inside with
  | inl first =>
      obtain ⟨p, hp, e⟩ := List.mem_map.mp first
      have loan := joinParent_loan p (other.find? (fun candidate => candidate.sameLoan p))
        sources others
      rw [e] at loan
      rw [← e] at proven
      exact ⟨p, hp, loan.1.symm, loan.2.symm,
        joinParent_covers_left cutsLeft cutsRight held proven⟩
  | inr second =>
      obtain ⟨p, _, e⟩ := List.mem_map.mp second
      rw [← e] at proven
      exact (joinParent_covers_left_none cutsLeft cutsRight held proven).elim

/-- The same for the right alternative. -/
theorem joinParents_covers_right {parents other : List Parent}
    {sources others : List SourceBound} (cutsLeft : ∀ t ∈ sources, WellCut t)
    (cutsRight : ∀ t ∈ others, WellCut t) {s : SourceBound} (held : s ∈ others)
    {x : Parent} (inside : x ∈ joinParents parents sources other others)
    (proven : x.covers s = true) :
    ∃ q ∈ other, q.holder = x.holder ∧ q.retired = x.retired ∧ q.covers s = true := by
  unfold joinParents at inside
  cases List.mem_append.mp inside with
  | inl first =>
      obtain ⟨p, hp, e⟩ := List.mem_map.mp first
      have loan := joinParent_loan p (other.find? (fun candidate => candidate.sameLoan p))
        sources others
      rw [e] at loan
      rw [← e] at proven
      cases peer : other.find? (fun candidate => candidate.sameLoan p) with
      | none =>
          rw [peer] at proven
          exact (joinParent_covers_right_none cutsLeft cutsRight held proven).elim
      | some r =>
          rw [peer] at proven
          have same := List.find?_some peer
          simp only [Parent.sameLoan, Bool.and_eq_true, decide_eq_true_eq] at same
          exact ⟨r, List.mem_of_find?_eq_some peer, same.1.trans loan.1.symm,
            same.2.trans loan.2.symm,
            joinParent_covers_right cutsLeft cutsRight held proven⟩
  | inr second =>
      obtain ⟨p, hp, e⟩ := List.mem_map.mp second
      have loan := joinProven_loan p none sources (some p) others
      have unfolded :
          joinParent p none sources (some p) others =
            joinProven p none sources (some p) others := rfl
      rw [← unfolded, e] at loan
      rw [← e] at proven
      exact ⟨p, (List.mem_filter.mp hp).1, loan.1.symm, loan.2.symm,
        joinParent_covers_right cutsLeft cutsRight held proven⟩

/-! ## `normalize_sources` -/

theorem normalizeSources_sub :
    ∀ (sources : List SourceBound) {s : SourceBound}, s ∈ normalizeSources sources → s ∈ sources
  | [], _, inside => inside
  | first :: rest, s, inside => by
      have listed :
          s ∈ first ::
            (normalizeSources rest).filter
              (fun later => !(decide (later.root = first.root) && decide (later.path = first.path))) :=
        inside
      cases listed with
      | head => exact List.Mem.head _
      | tail _ later =>
          exact List.Mem.tail _ (normalizeSources_sub rest (List.mem_filter.mp later).1)

/-- Every origin keeps one source. -/
theorem normalizeSources_keeps :
    ∀ (sources : List SourceBound) {s : SourceBound}, s ∈ sources →
      ∃ t ∈ normalizeSources sources, t.root = s.root ∧ t.path = s.path
  | [], _, inside => by cases inside
  | first :: rest, s, inside => by
      have unfolded :
          normalizeSources (first :: rest) =
            first ::
              (normalizeSources rest).filter
                (fun later =>
                  !(decide (later.root = first.root) && decide (later.path = first.path))) := rfl
      rw [unfolded]
      cases inside with
      | head => exact ⟨first, List.Mem.head _, rfl, rfl⟩
      | tail _ later =>
          obtain ⟨t, ht, root, path⟩ := normalizeSources_keeps rest later
          by_cases same : t.root = first.root ∧ t.path = first.path
          · exact ⟨first, List.Mem.head _, same.1.symm.trans root, same.2.symm.trans path⟩
          · refine ⟨t, List.Mem.tail _ (List.mem_filter.mpr ⟨ht, ?_⟩), root, path⟩
            simp only [Bool.not_eq_true', Bool.and_eq_false_iff, decide_eq_false_iff_not]
            by_cases sameRoot : t.root = first.root
            · exact Or.inr (fun samePath => same ⟨sameRoot, samePath⟩)
            · exact Or.inl sameRoot

/-- No source is kept twice. -/
theorem normalizeSources_distinct : ∀ sources : List SourceBound, (normalizeSources sources).Nodup
  | [] => List.nodup_nil
  | first :: rest => by
      have unfolded :
          normalizeSources (first :: rest) =
            first ::
              (normalizeSources rest).filter
                (fun later =>
                  !(decide (later.root = first.root) && decide (later.path = first.path))) := rfl
      rw [unfolded]
      refine List.nodup_cons.mpr ⟨?_, List.Pairwise.filter _ (normalizeSources_distinct rest)⟩
      intro again
      have kept := (List.mem_filter.mp again).2
      simp at kept

/-- Two sources with one origin and the cut of their path are one source. -/
theorem wellCut_eq {a b : SourceBound} (wa : WellCut a) (wb : WellCut b) (root : a.root = b.root)
    (path : a.path = b.path) : a = b := by
  cases a with
  | mk aRoot aPath aCut =>
      cases b with
      | mk bRoot bPath bCut =>
          have cuts : aCut = bCut := by
            have ea : aCut = cutOf aPath := wa
            have eb : bCut = cutOf bPath := wb
            have same : aPath = bPath := path
            rw [ea, eb, same]
          have roots : aRoot = bRoot := root
          have paths : aPath = bPath := path
          rw [cuts, roots, paths]

/-! ## The walk through a holder with several sources -/

theorem walkPaths_cons (pending : SourceBound → List Parent) (borrow : Bool) (rest : Path)
    (source : SourceBound) (later : List SourceBound) :
    walkPaths pending borrow rest (source :: later) =
      { sources := (walkPaths pending borrow rest later).sources ++ [(endName source rest).source]
        parents :=
          if (walkPaths pending borrow rest later).sources.isEmpty then
            if borrow && (endName source rest).read then [] else pending source
          else
            joinParents (walkPaths pending borrow rest later).parents
              (walkPaths pending borrow rest later).sources
              (if borrow && (endName source rest).read then [] else pending source)
              [(endName source rest).source]
        crossed :=
          (walkPaths pending borrow rest later).crossed ++
            if borrow && (endName source rest).read then []
            else
              match (endName source rest).storage with
              | some storage => [((endName source rest).source, storage)]
              | none => [] } := rfl

/-- The walk ends one path for each source of the stepped loan, whatever
    links the paths carry. -/
theorem walkPaths_sources (pending : SourceBound → List Parent) (borrow : Bool) (rest : Path) :
    ∀ (sources : List SourceBound) {t : SourceBound},
      t ∈ (walkPaths pending borrow rest sources).sources ↔
        ∃ b ∈ sources, t = (endName b rest).source
  | [], t => by
      constructor
      · intro inside
        cases inside
      · intro ⟨b, hb, _⟩
        cases hb
  | source :: later, t => by
      rw [walkPaths_cons]
      show t ∈ (walkPaths pending borrow rest later).sources ++ [(endName source rest).source] ↔ _
      rw [List.mem_append, walkPaths_sources pending borrow rest later]
      constructor
      · intro inside
        cases inside with
        | inl old =>
            obtain ⟨b, hb, e⟩ := old
            exact ⟨b, List.Mem.tail _ hb, e⟩
        | inr new =>
            simp only [List.mem_singleton] at new
            exact ⟨source, List.Mem.head _, new⟩
      · intro ⟨b, hb, e⟩
        cases hb with
        | head =>
            refine Or.inr ?_
            rw [e]
            exact List.Mem.head _
        | tail _ behind => exact Or.inl ⟨b, behind, e⟩

/-- The ends are the same list for every walk: a shared borrow form names
    the sources an access of the same place names. -/
theorem walkPaths_ends (pending other : SourceBound → List Parent) (borrow : Bool)
    (rest : Path) :
    ∀ sources : List SourceBound,
      (walkPaths pending borrow rest sources).sources =
        (walkPaths other false rest sources).sources
  | [] => rfl
  | source :: later => by
      rw [walkPaths_cons, walkPaths_cons]
      show (walkPaths pending borrow rest later).sources ++ [(endName source rest).source] =
        (walkPaths other false rest later).sources ++ [(endName source rest).source]
      rw [walkPaths_ends pending other borrow rest later]

/-- A walk with no borrow line lists the storage each path crossed, with the
    end of that path. -/
theorem walkPaths_crossed (pending : SourceBound → List Parent) (rest : Path) :
    ∀ (sources : List SourceBound) {entry : SourceBound × SourceBound},
      entry ∈ (walkPaths pending false rest sources).crossed ↔
        ∃ b ∈ sources, entry.1 = (endName b rest).source ∧
          (endName b rest).storage = some entry.2
  | [], entry => by
      constructor
      · intro inside
        cases inside
      · intro ⟨b, hb, _⟩
        cases hb
  | source :: later, entry => by
      rw [walkPaths_cons]
      show
        entry ∈
            (walkPaths pending false rest later).crossed ++
              (match (endName source rest).storage with
              | some storage => [((endName source rest).source, storage)]
              | none => []) ↔ _
      rw [List.mem_append, walkPaths_crossed pending rest later]
      constructor
      · intro inside
        cases inside with
        | inl old =>
            obtain ⟨b, hb, e⟩ := old
            exact ⟨b, List.Mem.tail _ hb, e⟩
        | inr new =>
            cases found : (endName source rest).storage with
            | none =>
                rw [found] at new
                cases new
            | some storage =>
                rw [found] at new
                simp only [List.mem_singleton] at new
                refine ⟨source, List.Mem.head _, ?_, ?_⟩
                · rw [new]
                · rw [new]
                  exact found
      · intro ⟨b, hb, first, second⟩
        cases hb with
        | head =>
            refine Or.inr ?_
            rw [second, ← first]
            exact List.Mem.head _
        | tail _ behind => exact Or.inl ⟨b, behind, first, second⟩

/-- A link a path ends with: the path kept its links, and the link is one
    the step left pending on it. -/
theorem ended_from {borrow : Bool} {named : Named} {path : List Parent} {q : Parent}
    (inside : q ∈ (if (borrow && named.read) = true then [] else path)) :
    (borrow && named.read) = false ∧ q ∈ path := by
  by_cases dropped : (borrow && named.read) = true
  · rw [if_pos dropped] at inside
    cases inside
  · rw [if_neg dropped] at inside
    exact ⟨Bool.eq_false_iff.mpr dropped, inside⟩

/-- `finish_path` across the paths of a walk. A link of the result that is
    proven for the end of one path names the loan of a link the step left
    pending on that path, proven there, and the path kept its links: a link
    that only other paths proved is proven for none of the sources this
    path may bring. This holds of every walk: of an access, and of a shared
    borrow form whether its step copied or not. -/
theorem walkPaths_from (pending : SourceBound → List Parent) (borrow : Bool) (rest : Path) :
    ∀ (sources : List SourceBound), (∀ t ∈ sources, WellCut t) →
      ∀ {b : SourceBound} {x : Parent}, b ∈ sources →
        x ∈ (walkPaths pending borrow rest sources).parents →
        x.covers (endName b rest).source = true →
        (borrow && (endName b rest).read) = false ∧
          ∃ q ∈ pending b, q.holder = x.holder ∧ q.retired = x.retired ∧
            q.covers (endName b rest).source = true
  | [], _, _, _, member, _, _ => by cases member
  | source :: later, cuts, b, x, member, inside, proven => by
      have laterCuts : ∀ t ∈ later, WellCut t := fun t ht => cuts t (List.Mem.tail _ ht)
      have doneCuts : ∀ t ∈ (walkPaths pending borrow rest later).sources, WellCut t := by
        intro t ht
        obtain ⟨c, hc, e⟩ := (walkPaths_sources pending borrow rest later).mp ht
        rw [e]
        exact (endName_wellCut (laterCuts c hc) rest).1
      have leafCuts : ∀ t ∈ [(endName source rest).source], WellCut t := by
        intro t ht
        simp only [List.mem_singleton] at ht
        rw [ht]
        exact (endName_wellCut (cuts source (List.Mem.head _)) rest).1
      rw [walkPaths_cons] at inside
      have listed :
          x ∈
            (if (walkPaths pending borrow rest later).sources.isEmpty = true then
              if (borrow && (endName source rest).read) = true then [] else pending source
            else
              joinParents (walkPaths pending borrow rest later).parents
                (walkPaths pending borrow rest later).sources
                (if (borrow && (endName source rest).read) = true then [] else pending source)
                [(endName source rest).source]) := inside
      by_cases first : (walkPaths pending borrow rest later).sources.isEmpty = true
      · rw [if_pos first] at listed
        cases member with
        | head =>
            obtain ⟨kept, gathered⟩ := ended_from listed
            exact ⟨kept, x, gathered, rfl, rfl, proven⟩
        | tail _ behind =>
            have there :
                (endName b rest).source ∈ (walkPaths pending borrow rest later).sources :=
              (walkPaths_sources pending borrow rest later).mpr ⟨b, behind, rfl⟩
            rw [List.isEmpty_iff] at first
            rw [first] at there
            cases there
      · rw [if_neg first] at listed
        cases member with
        | head =>
            obtain ⟨q, hq, sameHolder, sameRetired, covered⟩ :=
              joinParents_covers_right doneCuts leafCuts (List.Mem.head _) listed proven
            obtain ⟨kept, gathered⟩ := ended_from hq
            exact ⟨kept, q, gathered, sameHolder, sameRetired, covered⟩
        | tail _ behind =>
            have there :
                (endName b rest).source ∈ (walkPaths pending borrow rest later).sources :=
              (walkPaths_sources pending borrow rest later).mpr ⟨b, behind, rfl⟩
            obtain ⟨q, hq, sameHolder, sameRetired, covered⟩ :=
              joinParents_covers_left doneCuts leafCuts there listed proven
            obtain ⟨kept, r, hr, holderBefore, retiredBefore, coveredBefore⟩ :=
              walkPaths_from pending borrow rest later laterCuts behind hq covered
            exact ⟨kept, r, hr, holderBefore.trans sameHolder, retiredBefore.trans sameRetired,
              coveredBefore⟩

/-- The walk through a holder with one source is its one path. -/
theorem resolvePlace_single (holder : Nat) (source : SourceBound) (links : List Parent)
    (rest : Path) :
    resolvePlace holder [source] links rest =
      { sources := [(endName source rest).source]
        parents := steppedLinks holder source links
        crossed :=
          match (endName source rest).storage with
          | some storage => [((endName source rest).source, storage)]
          | none => [] } := rfl

/-- The walk of a shared borrow form through a holder with one source is
    its one path: it keeps no links where it read a stored shared reference,
    the links of a step through an exclusive holder, and those of a copy
    through a shared one. -/
theorem resolveSharedBorrow_single (holder : Nat) (source : SourceBound) (links : List Parent)
    (exclusive : Bool) (rest : Path) :
    resolveSharedBorrow holder [source] links exclusive rest =
      { sources := [(endName source rest).source]
        parents :=
          if (endName source rest).read then []
          else if exclusive then steppedLinks holder source links
          else copiedLinks holder [source] source links
        crossed :=
          if (endName source rest).read then []
          else
            match (endName source rest).storage with
            | some storage => [((endName source rest).source, storage)]
            | none => [] } := rfl

/-- A shared borrow form names the sources an access of the place names. -/
theorem resolveSharedBorrow_sources (holder : Nat) (sources : List SourceBound)
    (links : List Parent) (exclusive : Bool) (rest : Path) :
    (resolveSharedBorrow holder sources links exclusive rest).sources =
      (resolvePlace holder sources links rest).sources :=
  congrArg normalizeSources (walkPaths_ends _ _ true rest sources)

/-- The typed walk keeps the cut at the first shared dereference of every
    path, and a crossed storage is a storage name. -/
theorem resolvePlace_wellCut (holder : Nat) {sources : List SourceBound} (links : List Parent)
    (cuts : ∀ b ∈ sources, WellCut b) (rest : Path) :
    (∀ named ∈ (resolvePlace holder sources links rest).sources,
        WellCut named ∧ ∃ b ∈ sources, named.root = b.root ∧ named.path = b.path ++ rest) ∧
      (∀ entry ∈ (resolvePlace holder sources links rest).crossed,
        entry.2.cut = 0 ∧ Owned entry.2.path) := by
  refine ⟨?_, ?_⟩
  · intro named inside
    have walked :
        named ∈
          (walkPaths (fun source => steppedLinks holder source links) false rest sources).sources :=
      normalizeSources_sub _ inside
    obtain ⟨b, hb, e⟩ := (walkPaths_sources _ false rest sources).mp walked
    obtain ⟨cut, root, path, _⟩ := endName_wellCut (cuts b hb) rest
    rw [e]
    exact ⟨cut, b, hb, root, path⟩
  · intro entry inside
    have walked :
        entry ∈
          (walkPaths (fun source => steppedLinks holder source links) false rest sources).crossed :=
      inside
    obtain ⟨b, hb, _, crossed⟩ := (walkPaths_crossed _ rest sources).mp walked
    exact (endName_wellCut (cuts b hb) rest).2.2.2 entry.2 crossed

/-- The end of every path is a source of the place: `normalize_sources`
    keeps one source for each origin, and the cut is the cut of the path. -/
theorem resolvePlace_source (holder : Nat) {sources : List SourceBound} (links : List Parent)
    (cuts : ∀ b ∈ sources, WellCut b) (rest : Path) {b : SourceBound} (held : b ∈ sources) :
    (endName b rest).source ∈ (resolvePlace holder sources links rest).sources := by
  have walked :
      (endName b rest).source ∈
        (walkPaths (fun source => steppedLinks holder source links) false rest sources).sources :=
    (walkPaths_sources _ false rest sources).mpr ⟨b, held, rfl⟩
  obtain ⟨t, ht, root, path⟩ := normalizeSources_keeps _ walked
  have kept : WellCut t := by
    obtain ⟨c, hc, e⟩ :=
      (walkPaths_sources _ false rest sources).mp (normalizeSources_sub _ ht)
    rw [e]
    exact (endName_wellCut (cuts c hc) rest).1
  have same : t = (endName b rest).source :=
    wellCut_eq kept (endName_wellCut (cuts b held) rest).1 root path
  rw [← same]
  exact ht

/-- A holder with one source, as every path but a join leaves it. -/
theorem sourced_single {h : Holder} (single : h.sources = [h.source])
    (cut : WellCut h.source) : h.Sourced := by
  refine ⟨?_, ?_⟩
  · rw [single]
    exact List.Mem.head _
  · intro s inside
    rw [single] at inside
    simp only [List.mem_singleton] at inside
    rw [inside]
    exact cut

/-- The walk through a holder with several sources keeps the link
    invariant. Of the links of the place, one that can excuse and is proven
    for the end of the path the reference came by names the holder's loan,
    or a loan the reference in it descends from. -/
theorem place_link_sound {w : World} {m : Mem} {anc : Ancestry} {h : Holder}
    (links : LinkSound w m anc h) (names : Names w m h) (owned : Owned h.source.path)
    (sourced : h.Sourced) {rest : Path} {p : Parent} (inside : p ∈ (h.place rest).parents)
    (excuses : p.excuses = true) (proven : p.covers (endName h.source rest).source = true) :
    anc h.id p.holder p.retired := by
  obtain ⟨_, q, hq, holder, retired, covered⟩ :=
    walkPaths_from _ false rest h.sources sourced.cuts sourced.held inside proven
  have same : q.excuses = true := by
    unfold Parent.excuses
    rw [retired]
    exact excuses
  simp only [Parent.covers, Bool.and_eq_true] at covered
  have descends := stepped_link_sound links names owned hq same covered.1
  rw [holder, retired] at descends
  exact descends

/-- The walk of a shared borrow form through a holder with several sources
    keeps the link invariant, whether its step copies or not. Of the links
    it gives the new loan, one that can excuse and is proven for the end of
    the path the reference came by names the holder's loan or a loan the
    reference in it descends from. Through an exclusive holder the path
    gathered the link by a step. Through a shared holder the step copied
    the reference: the path has the links of the copied loan along its
    source and the copied footprint, which excuses nothing. A path that read
    a stored shared reference kept no links, and `finish_path` leaves none
    proven for its end. -/
theorem shared_link_sound {w : World} {m : Mem} {anc : Ancestry} {h : Holder}
    (links : LinkSound w m anc h) (names : Names w m h) (owned : Owned h.source.path)
    (sourced : h.Sourced) (exclusive : Bool) {rest : Path} {p : Parent}
    (inside : p ∈ (resolveSharedBorrow h.id h.sources h.links exclusive rest).parents)
    (excuses : p.excuses = true) (proven : p.covers (endName h.source rest).source = true) :
    anc h.id p.holder p.retired := by
  obtain ⟨_, q, hq, holder, retired, covered⟩ :=
    walkPaths_from _ true rest h.sources sourced.cuts sourced.held inside proven
  have same : q.excuses = true := by
    unfold Parent.excuses
    rw [retired]
    exact excuses
  simp only [Parent.covers, Bool.and_eq_true] at covered
  have descends : anc h.id q.holder q.retired := by
    cases exclusive with
    | true => exact stepped_link_sound links names owned hq same covered.1
    | false => exact copied_link_sound links names owned hq same covered.1
  rw [holder, retired] at descends
  exact descends

/-- A proven live link among the links of an access names a loan the
    accessing reference descends from. -/
theorem live_excuse_sound {w : World} {m : Mem} {anc : Ancestry} {h : Holder}
    (links : LinkSound w m anc h) (names : Names w m h) (owned : Owned h.source.path)
    (sourced : h.Sourced) {rest : Path} {p : Parent} {holder : Nat}
    (inside : p ∈ (h.place rest).parents) (live : p.live holder = true)
    (proven : p.covers (endName h.source rest).source = true) :
    anc h.id holder none := by
  simp only [Parent.live, Bool.and_eq_true, decide_eq_true_eq,
    Option.isNone_iff_eq_none] at live
  have excuses : p.excuses = true := by
    unfold Parent.excuses
    rw [live.1]
  have descends := place_link_sound links names owned sourced inside excuses proven
  rw [live.1, live.2] at descends
  exact descends

/-- A proven link to the same ended loan among the links of an access names
    a loan the accessing reference descends from. The test takes the link as
    an excuse only where the footprint has an instruction, and so names an
    ended loan. -/
theorem retired_excuse_sound {w : World} {m : Mem} {anc : Ancestry} {h : Holder}
    (links : LinkSound w m anc h) (names : Names w m h) (owned : Owned h.source.path)
    (sourced : h.Sourced) {rest : Path} {p q : Parent} {old : RetiredLoan}
    (inside : p ∈ (h.place rest).parents)
    (retired : q.retired = some old) (named : old.instruction.isSome = true)
    (same : p.sameLoan q = true) (proven : p.covers (endName h.source rest).source = true) :
    anc h.id q.holder q.retired := by
  simp only [Parent.sameLoan, Bool.and_eq_true, decide_eq_true_eq] at same
  have excuses : p.excuses = true := by
    unfold Parent.excuses
    rw [same.2, retired]
    exact named
  have descends := place_link_sound links names owned sourced inside excuses proven
  rw [same.1, same.2] at descends
  exact descends

/-! ## The access test -/

/-- The end of the path the reference came by is a source of the place. -/
theorem place_source {h : Holder} (sourced : h.Sourced) (rest : Path) :
    (endName h.source rest).source ∈ (h.place rest).sources :=
  resolvePlace_source h.id h.links sourced.cuts rest sourced.held

/-- What the walk hands the conflict test for a name of the storage on the
    accessed path: the end of the path the reference came by if the place
    stays in the storage, the storage that path crossed if it reads a stored
    shared reference. Either overlaps a storage name of the same cell. -/
theorem touched_name_checked {h : Holder} {x : SourceBound} {rest a e' : Path}
    (sourced : h.Sourced) (xcut : x.cut = 0) (root : h.source.root = x.root)
    (owned : Owned (h.source.path ++ a)) (same : h.source.path ++ a = x.path ++ e')
    (along : (∃ z, rest = a ++ z) ∨ (∃ e, a = rest ++ e)) :
    ∃ storage,
      (storage = (endName h.source rest).source ∨
        ((endName h.source rest).source, storage) ∈ (h.place rest).crossed) ∧
      overlapsBound storage [x] = true := by
  have wellCut : WellCut h.source := sourced.cuts h.source sourced.held
  have ownedHolder : Owned h.source.path := owned_append_left owned
  have ownedA : Owned a := owned_append_right owned
  have hcut : h.source.cut = 0 := by rw [wellCut]; exact cutOf_owned ownedHolder
  cases split_shared rest with
  | inl hrest =>
      have paths : pathOverlaps (h.source.path ++ rest) x.path = true := by
        cases along with
        | inl hz =>
            obtain ⟨z, hz⟩ := hz
            apply pathOverlaps_of_append_eq (h.source.path ++ rest) x.path (b := []) (d := e' ++ z)
            rw [hz, List.append_nil, ← List.append_assoc, same, List.append_assoc]
        | inr he =>
            obtain ⟨e, he⟩ := he
            apply pathOverlaps_of_append_eq (h.source.path ++ rest) x.path (b := e) (d := e')
            rw [List.append_assoc, ← he, same]
      refine ⟨{ h.source with path := h.source.path ++ rest }, Or.inl ?_, ?_⟩
      · rw [endName_owned h.source hrest]
      · exact overlapsBound_storage
          (a := { h.source with path := h.source.path ++ rest }) (g := x) hcut xcut root paths
  | inr hsplit =>
      obtain ⟨s, t, hrest, hs⟩ := hsplit
      have before : ∃ u, s = a ++ u := by
        cases along with
        | inl hz =>
            obtain ⟨z, hz⟩ := hz
            exact owned_prefix_of_split a ownedA (hz.symm.trans hrest)
        | inr he =>
            obtain ⟨e, he⟩ := he
            apply absurd ownedA
            rw [he, hrest, List.append_assoc]
            exact not_owned_shared s (t ++ e)
      obtain ⟨u, hu⟩ := before
      have paths : pathOverlaps (h.source.path ++ s) x.path = true := by
        apply pathOverlaps_of_append_eq (h.source.path ++ s) x.path (b := []) (d := e' ++ u)
        rw [hu, List.append_nil, ← List.append_assoc, same, List.append_assoc]
      refine ⟨{ root := h.source.root, path := h.source.path ++ s, cut := 0 }, Or.inr ?_, ?_⟩
      · show
          ((endName h.source rest).source,
              ({ root := h.source.root, path := h.source.path ++ s, cut := 0 } : SourceBound)) ∈
            (walkPaths (fun source => steppedLinks h.id source h.links) false rest
              h.sources).crossed
        refine (walkPaths_crossed _ rest h.sources).mpr ⟨h.source, sourced.held, rfl, ?_⟩
        rw [hrest]
        exact (endName_shared (t := t) hcut hs).2
      · exact overlapsBound_storage
          (a := { root := h.source.root, path := h.source.path ++ s, cut := 0 }) (g := x)
          rfl xcut root paths

/-- The test refuses where a source that no proven live link excuses
    clashes with the loan, by itself or by a storage its path crossed. The
    place may have other sources; each is tested. -/
theorem refused_of_clash {loan : Loan} {resolved : Resolved} {source storage : SourceBound}
    {write : Bool} (listed : source ∈ resolved.sources)
    (checked : storage = source ∨ (source, storage) ∈ resolved.crossed)
    (pending :
      resolved.parents.any (fun p => p.live loan.holder && p.covers source) = false)
    (clash : conflictsAt loan resolved.parents source storage write = true) :
    refuses loan resolved write = true := by
  have listedPending : source ∈ unexcused resolved.parents loan.holder resolved.sources :=
    List.mem_filter.mpr ⟨listed, by rw [pending]; rfl⟩
  have some : (unexcused resolved.parents loan.holder resolved.sources).isEmpty = false := by
    cases found : unexcused resolved.parents loan.holder resolved.sources with
    | nil =>
        rw [found] at listedPending
        cases listedPending
    | cons _ _ => rfl
  cases checked with
  | inl e =>
      rw [e] at clash
      have hit :
          conflicts loan resolved.parents
            (unexcused resolved.parents loan.holder resolved.sources) write = true :=
        List.any_eq_true.mpr ⟨source, listedPending, clash⟩
      simp [refuses, some, hit]
  | inr e =>
      have hit : crossedConflicts loan resolved.parents resolved.crossed write = true := by
        refine List.any_eq_true.mpr ⟨(source, storage), e, ?_⟩
        show
          (!resolved.parents.any (fun p => p.live loan.holder && p.covers source) &&
            conflictsAt loan resolved.parents source storage write) = true
        rw [pending, clash]
        rfl
      simp [refuses, some, hit]

/-- The test against a loan's own sources: it refuses a checked name that
    overlaps one of them, unless the access carries a live link to the
    loan's holder that is proven for the source the name came with. -/
theorem own_refused_or_excused {loan : Loan} {resolved : Resolved}
    {source storage x : SourceBound} {write : Bool}
    (listed : source ∈ resolved.sources)
    (checked : storage = source ∨ (source, storage) ∈ resolved.crossed)
    (hit : overlapsBound storage [x] = true)
    (held : x ∈ loan.sources) (active : (write || loan.mutable) = true)
    (admitted : refuses loan resolved write = false) :
    ∃ p ∈ resolved.parents, p.live loan.holder = true ∧ p.covers source = true := by
  cases excused : resolved.parents.any (fun p => p.live loan.holder && p.covers source) with
  | true =>
      simp only [List.any_eq_true, Bool.and_eq_true] at excused
      exact excused
  | false =>
      have clash : conflictsAt loan resolved.parents source storage write = true := by
        simp [conflictsAt, active, overlapsBound_mem held hit]
      rw [refused_of_clash listed checked excused clash] at admitted
      cases admitted

/-- The test against a retired footprint of the loan: it refuses a checked
    name that overlaps the footprint, unless the access carries a proven live
    link to the loan's holder or a proven link to the same ended loan. -/
theorem retired_refused_or_excused {loan : Loan} {resolved : Resolved}
    {source storage x : SourceBound} {write : Bool} {q : Parent} {old : RetiredLoan}
    (listed : source ∈ resolved.sources)
    (checked : storage = source ∨ (source, storage) ∈ resolved.crossed)
    (hit : overlapsBound storage [x] = true)
    (link : q ∈ loan.parents) (retired : q.retired = some old)
    (held : x ∈ old.sources) (active : (write || old.mutable) = true)
    (admitted : refuses loan resolved write = false) :
    (∃ p ∈ resolved.parents, p.live loan.holder = true ∧ p.covers source = true) ∨
      (old.instruction.isSome = true ∧
        ∃ p ∈ resolved.parents, p.sameLoan q = true ∧ p.covers source = true) := by
  cases excused : resolved.parents.any (fun p => p.live loan.holder && p.covers source) with
  | true =>
      simp only [List.any_eq_true, Bool.and_eq_true] at excused
      exact Or.inl excused
  | false =>
      cases shared : (old.instruction.isSome &&
          resolved.parents.any (fun p => p.sameLoan q && p.covers source)) with
      | true =>
          simp only [Bool.and_eq_true, List.any_eq_true] at shared
          exact Or.inr shared
      | false =>
          have clash : conflictsAt loan resolved.parents source storage write = true := by
            unfold conflictsAt
            rw [Bool.or_eq_true]
            refine Or.inr (List.any_eq_true.mpr ⟨q, link, ?_⟩)
            simp only [retired]
            rw [active, overlapsBound_mem held hit, shared]
            rfl
          rw [refused_of_clash listed checked excused clash] at admitted
          cases admitted

/-- A cell that the access touches and an exclusive loan covers is a cell of
    the storage, and the storage names it once: by a path of the access and
    by a path of the loan. Facts 1 and 2 and the tree carry it. -/
theorem touched_covered_name {w : World} {entry now : Mem}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {g h : Holder} {rest : Path} (gNames : Names w entry g) (hNames : Names w entry h)
    (gOwned : Owned g.source.path) {d : Cell}
    (touched : Touches now h rest d) (covered : Covers now g d) :
    ∃ a e', h.source.root = g.source.root ∧
      h.source.path ++ a = g.source.path ++ e' ∧ Owned (h.source.path ++ a) ∧
      ((∃ z, rest = a ++ z) ∨ (∃ e, a = rest ++ e)) := by
  obtain ⟨e', he', dg⟩ := covered
  rw [holder_name stable gNames] at dg
  have gName : Owned (g.source.path ++ e') := owned_append gOwned he'
  have key : ∀ a, den w entry h.source.root (h.source.path ++ a) = some d →
      ((∃ z, rest = a ++ z) ∨ (∃ e, a = rest ++ e)) →
      ∃ a e', h.source.root = g.source.root ∧
        h.source.path ++ a = g.source.path ++ e' ∧ Owned (h.source.path ++ a) ∧
        ((∃ z, rest = a ++ z) ∨ (∃ e, a = rest ++ e)) := by
    intro a da along
    obtain ⟨root, same⟩ := storage_name_unique unique lent gName dg da
    exact ⟨a, e', root.symm, same.symm, by rw [← same]; exact gName, along⟩
  cases touched with
  | inl t =>
      obtain ⟨a, kind, b, hrest, da⟩ := t
      rw [holder_name stable hNames] at da
      exact key a da (Or.inl ⟨_, hrest⟩)
  | inr t =>
      obtain ⟨e, da⟩ := t
      rw [holder_name stable hNames] at da
      exact key (rest ++ e) da (Or.inr ⟨e, rfl⟩)

/-- A cell that a write to storage changes and a loan may read is a cell of
    the storage, named once. -/
theorem written_read_name {w : World} {entry now : Mem}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {g h : Holder} {rest : Path} (gNames : Names w entry g) (hNames : Names w entry h)
    (target : Owned (h.source.path ++ rest)) {d : Cell}
    (written : Writes now h rest d) (read : Reads now g d) :
    ∃ a e', h.source.root = g.source.root ∧
      h.source.path ++ a = g.source.path ++ e' ∧ Owned (h.source.path ++ a) ∧
      ((∃ z, rest = a ++ z) ∨ (∃ e, a = rest ++ e)) := by
  obtain ⟨e, he, dh⟩ := written
  obtain ⟨e', dg⟩ := read
  rw [holder_name stable hNames] at dh
  rw [holder_name stable gNames] at dg
  have hName : Owned (h.source.path ++ (rest ++ e)) := by
    rw [← List.append_assoc]
    exact owned_append target he
  obtain ⟨root, same⟩ := storage_name_unique unique lent hName dh dg
  exact ⟨rest ++ e, e', root, same, hName, Or.inr ⟨e, rfl⟩⟩

/-- An access through a holder that points into a referent touches no cell
    an exclusive loan covers. Facts 1 and 2 carry it; no test and no link is
    asked. -/
theorem referent_access_untouched {w : World} {entry now : Mem}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {g h : Holder} {rest : Path} (gNames : Names w entry g) (hNames : Names w entry h)
    (gOwned : Owned g.source.path) (referent : ¬ Owned h.source.path) :
    ∀ d, Touches now h rest d → ¬ Covers now g d := by
  intro d touched covered
  obtain ⟨a, e', _, _, owned, _⟩ :=
    touched_covered_name unique lent stable gNames hNames gOwned touched covered
  exact referent (owned_append_left owned)

/-- An access the kernel test admits touches no cell that a live exclusive
    loan covers, unless the accessing reference descends from that loan. `g`
    holds the loan, and its source names storage; the access is to
    `h.* ++ rest`, a read or a write. -/
theorem admitted_access_untouched {w : World} {entry now : Mem} {anc : Ancestry}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {g h : Holder} {loan : Loan} {rest : Path} {write : Bool}
    (gNames : Names w entry g) (hNames : Names w entry h)
    (gCut : WellCut g.source) (hSources : h.Sourced)
    (gOwned : Owned g.source.path)
    (held : g.source ∈ loan.sources) (exclusive : loan.mutable = true)
    (links : LinkSound w entry anc h)
    (admitted : refuses loan (h.place rest) write = false) :
    ∀ d, Touches now h rest d → Covers now g d → anc h.id loan.holder none := by
  intro d touched covered
  obtain ⟨a, e', root, same, owned, along⟩ :=
    touched_covered_name unique lent stable gNames hNames gOwned touched covered
  have gcut : g.source.cut = 0 := by rw [gCut]; exact cutOf_owned gOwned
  obtain ⟨storage, checked, hit⟩ :=
    touched_name_checked hSources gcut root owned same along
  obtain ⟨p, inside, live, proven⟩ :=
    own_refused_or_excused (place_source hSources rest) checked hit held (by rw [exclusive, Bool.or_true]) admitted
  exact live_excuse_sound links hNames (owned_append_left owned) hSources inside live proven

/-- A write, a move or an exclusive borrow the kernel test admits changes no
    cell that a live loan may read, unless the writing reference descends
    from that loan. The written place names storage. -/
theorem admitted_write_unread {w : World} {entry now : Mem} {anc : Ancestry}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {g h : Holder} {loan : Loan} {rest : Path}
    (gNames : Names w entry g) (hNames : Names w entry h)
    (gCut : WellCut g.source) (hSources : h.Sourced)
    (target : Owned (h.source.path ++ rest))
    (held : g.source ∈ loan.sources)
    (links : LinkSound w entry anc h)
    (admitted : refuses loan (h.place rest) true = false) :
    ∀ d, Writes now h rest d → Reads now g d → anc h.id loan.holder none := by
  intro d written read
  obtain ⟨a, e', root, same, owned, along⟩ :=
    written_read_name unique lent stable gNames hNames target written read
  have gOwned : Owned g.source.path := by
    apply owned_append_left (b := e')
    rw [← same]
    exact owned
  have gcut : g.source.cut = 0 := by rw [gCut]; exact cutOf_owned gOwned
  obtain ⟨storage, checked, hit⟩ :=
    touched_name_checked hSources gcut root owned same along
  obtain ⟨p, inside, live, proven⟩ :=
    own_refused_or_excused (place_source hSources rest) checked hit held (by rw [Bool.true_or]) admitted
  exact live_excuse_sound links hNames (owned_append_left owned) hSources inside live proven

/-! ## Retired footprints -/

/-- An access the kernel test admits touches no cell that an ended exclusive
    loan covered and a live loan still retains, unless the accessing
    reference descends from the live loan or from the ended one. `k` held the
    ended loan; `q` is the retired link that carries its footprint. -/
theorem retired_access_untouched {w : World} {entry now : Mem} {anc : Ancestry}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {k h : Holder} {loan : Loan} {q : Parent} {old : RetiredLoan} {rest : Path}
    {write : Bool}
    (kNames : Names w entry k) (hNames : Names w entry h)
    (kCut : WellCut k.source) (hSources : h.Sourced)
    (kOwned : Owned k.source.path)
    (link : q ∈ loan.parents) (retired : q.retired = some old)
    (held : k.source ∈ old.sources) (exclusive : old.mutable = true)
    (links : LinkSound w entry anc h)
    (admitted : refuses loan (h.place rest) write = false) :
    ∀ d, Touches now h rest d → Covers now k d →
      anc h.id loan.holder none ∨ anc h.id q.holder q.retired := by
  intro d touched covered
  obtain ⟨a, e', root, same, owned, along⟩ :=
    touched_covered_name unique lent stable kNames hNames kOwned touched covered
  have kcut : k.source.cut = 0 := by rw [kCut]; exact cutOf_owned kOwned
  obtain ⟨storage, checked, hit⟩ :=
    touched_name_checked hSources kcut root owned same along
  have hOwned : Owned h.source.path := owned_append_left owned
  cases retired_refused_or_excused (place_source hSources rest) checked hit link retired held
      (by rw [exclusive, Bool.or_true]) admitted with
  | inl excused =>
      obtain ⟨p, inside, live, proven⟩ := excused
      exact Or.inl (live_excuse_sound links hNames hOwned hSources inside live proven)
  | inr excused =>
      obtain ⟨named, p, inside, sameLoan, proven⟩ := excused
      exact Or.inr
        (retired_excuse_sound links hNames hOwned hSources inside retired named sameLoan proven)

/-- A write the kernel test admits changes no cell that an ended loan could
    read and a live loan still retains, with the same exception. -/
theorem retired_write_unread {w : World} {entry now : Mem} {anc : Ancestry}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {k h : Holder} {loan : Loan} {q : Parent} {old : RetiredLoan} {rest : Path}
    (kNames : Names w entry k) (hNames : Names w entry h)
    (kCut : WellCut k.source) (hSources : h.Sourced)
    (target : Owned (h.source.path ++ rest))
    (link : q ∈ loan.parents) (retired : q.retired = some old)
    (held : k.source ∈ old.sources)
    (links : LinkSound w entry anc h)
    (admitted : refuses loan (h.place rest) true = false) :
    ∀ d, Writes now h rest d → Reads now k d →
      anc h.id loan.holder none ∨ anc h.id q.holder q.retired := by
  intro d written read
  obtain ⟨a, e', root, same, owned, along⟩ :=
    written_read_name unique lent stable kNames hNames target written read
  have kOwned : Owned k.source.path := by
    apply owned_append_left (b := e')
    rw [← same]
    exact owned
  have kcut : k.source.cut = 0 := by rw [kCut]; exact cutOf_owned kOwned
  obtain ⟨storage, checked, hit⟩ :=
    touched_name_checked hSources kcut root owned same along
  have hOwned : Owned h.source.path := owned_append_left owned
  cases retired_refused_or_excused (place_source hSources rest) checked hit link retired held
      (by rw [Bool.true_or]) admitted with
  | inl excused =>
      obtain ⟨p, inside, live, proven⟩ := excused
      exact Or.inl (live_excuse_sound links hNames hOwned hSources inside live proven)
  | inr excused =>
      obtain ⟨named, p, inside, sameLoan, proven⟩ := excused
      exact Or.inr
        (retired_excuse_sound links hNames hOwned hSources inside retired named sameLoan proven)

/-! ## The loop rule -/

/-- A holder for the storage name `outer`, a prefix of the name of `k`: its
    cell, and what `k` reaches from it. -/
theorem outer_holder {w : World} {entry now : Mem} (stable : Stable w entry now)
    {k : Holder} {outer : SourceBound} {t : Path} (kNames : Names w entry k)
    (root : outer.root = k.source.root) (path : k.source.path = outer.path ++ t) :
    ∃ g : Holder, g.source = outer ∧ Names w entry g ∧
      ∀ x, addr now g.cell (t ++ x) = addr now k.cell x := by
  have named : den w entry outer.root (outer.path ++ t) = some k.cell := by
    rw [root, ← path]
    exact kNames
  unfold den at named
  rw [addr_append] at named
  cases found : addr entry (w.base outer.root) outer.path with
  | none =>
      rw [found] at named
      cases named
  | some cell =>
      refine ⟨{ id := 0, source := outer, links := [], cell := cell }, rfl, found, ?_⟩
      intro x
      have gNames : Names w entry { id := 0, source := outer, links := [], cell := cell } :=
        found
      rw [holder_name stable gNames, holder_name stable kNames]
      show den w entry outer.root (outer.path ++ (t ++ x)) = _
      rw [root, ← List.append_assoc, ← path]

/-- The footprint of an exclusive loan that lies inside a source of an
    exclusive loan is protected by that source alone. -/
theorem covered_access_untouched {w : World} {entry now : Mem} {anc : Ancestry}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {k h : Holder} {loan : Loan} {outer : SourceBound} {rest : Path} {write : Bool}
    (kNames : Names w entry k) (hNames : Names w entry h)
    (hSources : h.Sourced) (kOwned : Owned k.source.path)
    (inside : outer ∈ loan.sources) (outerCut : WellCut outer)
    (root : outer.root = k.source.root) (pre : isPrefix outer.path k.source.path = true)
    (exclusive : loan.mutable = true)
    (links : LinkSound w entry anc h)
    (admitted : refuses loan (h.place rest) write = false) :
    ∀ d, Touches now h rest d → Covers now k d → anc h.id loan.holder none := by
  intro d touched covered
  obtain ⟨t, path⟩ := isPrefix_iff.mp pre
  obtain ⟨g, source, gNames, reach⟩ := outer_holder stable kNames root path
  have ownedPath : Owned (outer.path ++ t) := by rw [← path]; exact kOwned
  obtain ⟨e', he', dk⟩ := covered
  have gCovers : Covers now g d :=
    ⟨t ++ e', owned_append (owned_append_right ownedPath) he', by rw [reach]; exact dk⟩
  exact admitted_access_untouched unique lent stable gNames hNames
    (by rw [source]; exact outerCut) hSources (by rw [source]; exact owned_append_left ownedPath)
    (by rw [source]; exact inside) exclusive links admitted d touched gCovers

/-- The footprint of a loan that lies inside a source of another loan is
    protected against writes by that source alone. -/
theorem covered_write_unread {w : World} {entry now : Mem} {anc : Ancestry}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {k h : Holder} {loan : Loan} {outer : SourceBound} {rest : Path}
    (kNames : Names w entry k) (hNames : Names w entry h)
    (hSources : h.Sourced) (target : Owned (h.source.path ++ rest))
    (inside : outer ∈ loan.sources) (outerCut : WellCut outer)
    (root : outer.root = k.source.root) (pre : isPrefix outer.path k.source.path = true)
    (links : LinkSound w entry anc h)
    (admitted : refuses loan (h.place rest) true = false) :
    ∀ d, Writes now h rest d → Reads now k d → anc h.id loan.holder none := by
  intro d written read
  obtain ⟨t, path⟩ := isPrefix_iff.mp pre
  obtain ⟨g, source, gNames, reach⟩ := outer_holder stable kNames root path
  obtain ⟨e', dk⟩ := read
  have gReads : Reads now g d := ⟨t ++ e', by rw [reach]; exact dk⟩
  exact admitted_write_unread unique lent stable gNames hNames
    (by rw [source]; exact outerCut) hSources target (by rw [source]; exact inside) links
    admitted d written gReads

theorem coveredRetired_prefix {loan : Loan} {q : Parent} {old : RetiredLoan}
    (retired : q.retired = some old) (pruned : coveredRetired loan q = true) :
    (old.mutable = true → loan.mutable = true) ∧
      ∀ inner ∈ old.sources, ∃ outer ∈ loan.sources,
        outer.root = inner.root ∧ isPrefix outer.path inner.path = true := by
  simp only [coveredRetired, retired, Bool.and_eq_true, Bool.or_eq_true, List.all_eq_true,
    List.any_eq_true, Bool.not_eq_true', boundCovers, decide_eq_true_eq] at pruned
  obtain ⟨strong, inside⟩ := pruned
  refine ⟨?_, ?_⟩
  · intro exclusive
    cases strong with
    | inl h => exact h
    | inr h =>
        rw [exclusive] at h
        cases h
  · intro inner member
    obtain ⟨outer, held, ⟨root, pre⟩, _⟩ := inside inner member
    exact ⟨outer, held, root, pre⟩

/-- The loop rule keeps the restriction it drops. After `prune_covered` has
    removed a retired link, an access the test admits still touches no cell
    that the ended exclusive loan covered, unless the accessing reference
    descends from the carrier: the carrier's own sources stand in. -/
theorem pruned_access_untouched {w : World} {entry now : Mem} {anc : Ancestry}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {k h : Holder} {loan : Loan} {q : Parent} {old : RetiredLoan} {rest : Path}
    {write : Bool}
    (kNames : Names w entry k) (hNames : Names w entry h)
    (hSources : h.Sourced) (kOwned : Owned k.source.path)
    (cuts : ∀ s ∈ loan.sources, WellCut s)
    (retired : q.retired = some old) (pruned : coveredRetired loan q = true)
    (held : k.source ∈ old.sources) (exclusive : old.mutable = true)
    (links : LinkSound w entry anc h)
    (admitted : refuses (pruneCovered loan) (h.place rest) write = false) :
    ∀ d, Touches now h rest d → Covers now k d → anc h.id loan.holder none := by
  obtain ⟨strong, inside⟩ := coveredRetired_prefix retired pruned
  obtain ⟨outer, member, root, pre⟩ := inside k.source held
  exact covered_access_untouched (loan := pruneCovered loan) unique lent stable kNames hNames
    hSources kOwned member (cuts outer member) root pre (strong exclusive) links admitted

/-- The same for writes: what the ended loan could read stays unwritten. -/
theorem pruned_write_unread {w : World} {entry now : Mem} {anc : Ancestry}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {k h : Holder} {loan : Loan} {q : Parent} {old : RetiredLoan} {rest : Path}
    (kNames : Names w entry k) (hNames : Names w entry h)
    (hSources : h.Sourced) (target : Owned (h.source.path ++ rest))
    (cuts : ∀ s ∈ loan.sources, WellCut s)
    (retired : q.retired = some old) (pruned : coveredRetired loan q = true)
    (held : k.source ∈ old.sources)
    (links : LinkSound w entry anc h)
    (admitted : refuses (pruneCovered loan) (h.place rest) true = false) :
    ∀ d, Writes now h rest d → Reads now k d → anc h.id loan.holder none := by
  obtain ⟨_, inside⟩ := coveredRetired_prefix retired pruned
  obtain ⟨outer, member, root, pre⟩ := inside k.source held
  exact covered_write_unread (loan := pruneCovered loan) unique lent stable kNames hNames
    hSources target member (cuts outer member) root pre links admitted

/-! ## Without links -/

/-- With no link on the accessing holder, only a holder's own loan excuses
    it: the reference descends from nothing else. -/
theorem linkSound_of_no_links {w : World} {m : Mem} {h : Holder} (none : h.links = []) :
    LinkSound w m (fun a b _ => a = b) h :=
  ⟨rfl, fun p inside => by rw [none] at inside; cases inside⟩

/-- The statement without links: an access the test admits through a holder
    whose loan has no links touches no cell that another holder's live
    exclusive loan covers. -/
theorem unlinked_access_untouched {w : World} {entry now : Mem}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {g h : Holder} {rest : Path} {write : Bool}
    (gNames : Names w entry g) (hNames : Names w entry h)
    (gCut : WellCut g.source) (gHeld : g.source ∈ g.sources) (hSources : h.Sourced)
    (gOwned : Owned g.source.path)
    (none : h.links = []) (apart : h.id ≠ g.id)
    (admitted : refuses (g.loan true) (h.place rest) write = false) :
    ∀ d, Touches now h rest d → ¬ Covers now g d := fun d touched covered =>
  apart (admitted_access_untouched unique lent stable gNames hNames gCut hSources gOwned
    gHeld rfl (linkSound_of_no_links none) admitted d touched covered)

/-- The same for a write beside another holder's live loan, shared or
    exclusive. -/
theorem unlinked_write_unread {w : World} {entry now : Mem}
    (unique : Unique w entry) (lent : Lent w entry) (stable : Stable w entry now)
    {g h : Holder} {rest : Path} {mutable : Bool}
    (gNames : Names w entry g) (hNames : Names w entry h)
    (gCut : WellCut g.source) (gHeld : g.source ∈ g.sources) (hSources : h.Sourced)
    (target : Owned (h.source.path ++ rest))
    (none : h.links = []) (apart : h.id ≠ g.id)
    (admitted : refuses (g.loan mutable) (h.place rest) true = false) :
    ∀ d, Writes now h rest d → ¬ Reads now g d := fun d written read =>
  apart (admitted_write_unread unique lent stable gNames hNames gCut hSources target
    gHeld (linkSound_of_no_links none) admitted d written read)

/-! ## Fact 2 from `check_external_write` -/

/-- A reference write that `check_external_write` accepts writes back what
    the slot already holds. -/
theorem external_write_same {w : World} {entry now : Mem}
    (stable : Stable w entry now) {target : SourceBound} {slot : Cell}
    {shared : Bool} {value : Holder}
    (named : den w now target.root target.path = some slot)
    (names : Names w entry value)
    (accepted : checkExternalWrite target shared [value.source] = true) :
    update now slot (Val.ref value.cell shared) = now := by
  simp only [checkExternalWrite, Bool.and_eq_true, decide_eq_true_eq] at accepted
  obtain ⟨hroot, hpath⟩ := accepted
  have referent :
      den w now target.root (target.path ++ [Proj.deref shared]) = some value.cell := by
    rw [stable, ← hroot, ← hpath]
    exact names
  unfold den at referent named
  rw [addr_append, named] at referent
  have read : addr now slot [Proj.deref shared] = some value.cell := referent
  have holds : now slot = Val.ref value.cell shared := by
    have unfolded :
        (match now slot with
          | Val.ref target kind => if kind = shared then addr now target [] else none
          | Val.data => none) = some value.cell := read
    cases hm : now slot with
    | data =>
        rw [hm] at unfolded
        cases unfolded
    | ref cell kind =>
        rw [hm] at unfolded
        by_cases hk : kind = shared
        · simp only [hk, if_true] at unfolded
          have same : cell = value.cell := by
            injection unfolded
          rw [hk, same]
        · simp only [hk, if_false] at unfolded
          cases unfolded
  funext d
  unfold update
  by_cases hd : d = slot
  · rw [if_pos hd, hd, holds]
  · rw [if_neg hd]

/-- Fact 2: a body whose reference writes into parameter storage pass
    `check_external_write` leaves every name with its entry meaning. -/
theorem body_stable {w : World} {entry now : Mem} (body : Body w entry now) :
    Stable w entry now := by
  induction body with
  | start =>
      intro _ _
      rfl
  | write target slot shared value _ named names accepted ih =>
      rw [external_write_same ih named names accepted]
      exact ih

/-- A reference read now from a named place is the one its name meant at
    entry: a copy made anywhere in the body satisfies `Names` at entry. -/
theorem names_at_entry {w : World} {entry now : Mem} (stable : Stable w entry now)
    {h : Holder} (names : Names w now h) : Names w entry h := by
  unfold Names at names
  rw [stable] at names
  exact names

/-- `admitted_access_untouched` with fact 2 discharged by the kernel: in a
    body whose reference writes pass `check_external_write`, an access the
    test admits touches no cell that a live exclusive loan covers, unless the
    accessing reference descends from that loan. -/
theorem body_access_untouched {w : World} {entry now : Mem} {anc : Ancestry}
    (unique : Unique w entry) (lent : Lent w entry) (body : Body w entry now)
    {g h : Holder} {loan : Loan} {rest : Path} {write : Bool}
    (gNames : Names w entry g) (hNames : Names w entry h)
    (gCut : WellCut g.source) (hSources : h.Sourced)
    (gOwned : Owned g.source.path)
    (held : g.source ∈ loan.sources) (exclusive : loan.mutable = true)
    (links : LinkSound w entry anc h)
    (admitted : refuses loan (h.place rest) write = false) :
    ∀ d, Touches now h rest d → Covers now g d → anc h.id loan.holder none :=
  admitted_access_untouched unique lent (body_stable body) gNames hNames gCut hSources
    gOwned held exclusive links admitted

end Vva.ReferentCut
