import AncestryGhost

/-!
# Soundness of the ancestry join validator

Constructive proofs, in dependency order, of the Slice 1 obligations: Boolean
reflection and geometry, normalization, parent-level permission preservation,
vacuity, structural retention, well-formedness of the computed join, and the
three public results `join_certificate_sound`, `parent_exemption_sound` and
`incoming_restrictions_preserved`.
-/

namespace Vva.AncestryJoin

theorem eqb_iff {α : Type} [DecidableEq α] {a b : α} : eqb a b = true ↔ a = b := by
  simp [eqb]

@[simp] theorem eqb_self {α : Type} [DecidableEq α] (a : α) : eqb a a = true := by
  simp [eqb]

theorem eqb_false {α : Type} [DecidableEq α] {a b : α} : eqb a b = false ↔ a ≠ b := by
  simp [eqb]

/-! ## Prefix geometry -/

theorem prefixB_iff : ∀ (xs ys : FieldPath), prefixB xs ys = true ↔ Prefix xs ys
  | [], _ => by simp [prefixB, Prefix]
  | _ :: _, [] => by simp [prefixB, Prefix]
  | a :: as, b :: bs => by simp [prefixB, Prefix, eqb, prefixB_iff as bs]

theorem prefix_refl : ∀ xs : FieldPath, Prefix xs xs
  | [] => trivial
  | _ :: as => ⟨rfl, prefix_refl as⟩

theorem prefix_trans : ∀ {a b c : FieldPath}, Prefix a b → Prefix b c → Prefix a c
  | [], _, _, _, _ => trivial
  | _ :: _, [], _, h, _ => h.elim
  | _ :: _, _ :: _, [], _, h => h.elim
  | _ :: _, _ :: _, _ :: _, ⟨e1, h1⟩, ⟨e2, h2⟩ => ⟨e1.trans e2, prefix_trans h1 h2⟩

theorem prefixes_comparable : ∀ {a b c : FieldPath},
    Prefix a c → Prefix b c → Prefix a b ∨ Prefix b a
  | [], _, _, _, _ => Or.inl trivial
  | _ :: _, [], _, _, _ => Or.inr trivial
  | _ :: _, _ :: _, [], h, _ => h.elim
  | _ :: _, _ :: _, _ :: _, ⟨e1, h1⟩, ⟨e2, h2⟩ =>
      (prefixes_comparable h1 h2).imp
        (fun h => ⟨e1.trans e2.symm, h⟩) (fun h => ⟨e2.trans e1.symm, h⟩)

theorem containsOrigin_sound {w : World} {outer inner : SourceBound} {cell : Cell}
    (contains : containsOrigin outer inner = true) :
    Denote w inner cell → Denote w outer cell := by
  intro ⟨member, alloc, pre⟩
  simp only [containsOrigin, Bool.and_eq_true, eqb_iff, prefixB_iff] at contains
  exact ⟨member, contains.1 ▸ alloc, prefix_trans contains.2 pre⟩

theorem common_cell_overlaps {w : World} {a b : SourceBound} {cell : Cell}
    (da : Denote w a cell) (db : Denote w b cell) : overlapsB a b = true := by
  have roots : a.origin.localId = b.origin.localId :=
    w.allocInjective (da.2.1.symm.trans db.2.1)
  simp only [overlapsB, Bool.and_eq_true, eqb_iff, Bool.or_eq_true, prefixB_iff]
  exact ⟨roots, prefixes_comparable da.2.2 db.2.2⟩

theorem overlapsB_false_disjoint {w : World} {a b : SourceBound} {cell : Cell}
    (separate : overlapsB a b = false) :
    Denote w a cell → Denote w b cell → False := by
  intro da db
  rw [common_cell_overlaps da db] at separate
  exact Bool.noConfusion separate

theorem source_matches_cells {w : World} {bound : SourceBound} {r : ConcreteRef}
    {cell : Cell} (sourceMatch : SourceMatches w bound r.address)
    (actual : ActualCell w r cell) : Denote w bound cell := by
  obtain ⟨member, alloc, pre⟩ := actual
  obtain ⟨root, path⟩ := sourceMatch
  refine ⟨member, alloc.trans root, ?_⟩
  cases e : bound.exact
  · simp only [e] at path
    exact prefix_trans path pre
  · simp only [e, if_true] at path
    exact path ▸ pre

theorem covers_permit_cell {w : World} {p : Parent} {source : SourceBound} {cell : Cell}
    (cov : covers p source = true) (den : Denote w source cell) : PermitCell w p cell := by
  simp only [covers, Bool.and_eq_true, Bool.or_eq_true, List.isEmpty_iff,
    List.any_eq_true] at cov
  obtain ⟨definite, empty | ⟨bound, member, contains⟩⟩ := cov
  · exact ⟨definite, Or.inl empty⟩
  · exact ⟨definite, Or.inr ⟨bound, member, containsOrigin_sound contains den⟩⟩

theorem along_key (p : Parent) (s : SourceBound) : (along p s).key = p.key := rfl

/-- `along` is sound only as a specialization: for a reference whose actual
    footprint lies inside the selected source. -/
theorem along_permission_sound {w : World} {s : Sigma} {r : ConcreteRef}
    {p : Parent} {source : SourceBound} (safe : SafeFor w s r p)
    (footprint : ∀ c, ActualCell w r c → Denote w source c) :
    SafeFor w s r (along p source) := by
  intro c actual permit b member key
  have cov : covers p source = true := permit.1
  exact safe c actual (covers_permit_cell cov (footprint c actual)) b member key

/-! ## Total orders used for normalization -/

theorem pathLE_total : ∀ (a b : FieldPath), pathLE a b = true ∨ pathLE b a = true
  | [], _ => Or.inl rfl
  | _ :: _, [] => Or.inr rfl
  | a :: as, b :: bs => by
      simp only [pathLE]
      by_cases h1 : a < b
      · simp [h1]
      · by_cases h2 : b < a
        · simp [h2]
        · simp only [h1, h2, if_false]; exact pathLE_total as bs

theorem pathLE_trans : ∀ {a b c : FieldPath},
    pathLE a b = true → pathLE b c = true → pathLE a c = true
  | [], _, _, _, _ => rfl
  | _ :: _, [], _, h, _ => by simp [pathLE] at h
  | _ :: _, _ :: _, [], _, h => by simp [pathLE] at h
  | x :: xs, y :: ys, z :: zs, h1, h2 => by
      simp only [pathLE] at h1 h2 ⊢
      by_cases a1 : x < y <;> by_cases a2 : y < x <;> by_cases b1 : y < z <;>
        by_cases b2 : z < y <;> simp_all <;>
        first
        | (have : x < z := by omega
           simp [this])
        | (have e1 : x = y := by omega
           have e2 : y = z := by omega
           subst e1; subst e2; simp [Nat.lt_irrefl]; exact pathLE_trans h1 h2)
        | (have e1 : x = y := by omega
           subst e1; have : ¬ z < x := by omega
           simp [b1, this])
        | (have e2 : y = z := by omega
           subst e2; simp [a1])
        | omega

theorem pathLE_antisymm : ∀ {a b : FieldPath},
    pathLE a b = true → pathLE b a = true → a = b
  | [], [], _, _ => rfl
  | [], _ :: _, _, h => by simp [pathLE] at h
  | _ :: _, [], h, _ => by simp [pathLE] at h
  | x :: xs, y :: ys, h1, h2 => by
      simp only [pathLE] at h1 h2
      by_cases a1 : x < y
      · have : ¬ y < x := by omega
        simp [a1, this] at h2
      · by_cases a2 : y < x
        · simp [a1, a2] at h1
        · have e : x = y := by omega
          subst e
          simp only [a1, if_false] at h1 h2
          rw [pathLE_antisymm h1 h2]

theorem placeLE_total (a b : Place) : placeLE a b = true ∨ placeLE b a = true := by
  simp only [placeLE]
  by_cases h1 : a.localId < b.localId
  · simp [h1]
  · by_cases h2 : b.localId < a.localId
    · simp [h2]
    · simp only [h1, h2, if_false]; exact pathLE_total _ _

theorem placeLE_trans {a b c : Place} (h1 : placeLE a b = true)
    (h2 : placeLE b c = true) : placeLE a c = true := by
  unfold placeLE at *
  by_cases a1 : a.localId < b.localId
  · by_cases b1 : b.localId < c.localId
    · rw [if_pos (by omega : a.localId < c.localId)]
    · by_cases b2 : c.localId < b.localId
      · rw [if_neg b1, if_pos b2] at h2; exact absurd h2 (by simp)
      · rw [if_pos (by omega : a.localId < c.localId)]
  · by_cases a2 : b.localId < a.localId
    · rw [if_neg a1, if_pos a2] at h1; exact absurd h1 (by simp)
    · rw [if_neg a1, if_neg a2] at h1
      by_cases b1 : b.localId < c.localId
      · rw [if_pos (by omega : a.localId < c.localId)]
      · by_cases b2 : c.localId < b.localId
        · rw [if_neg b1, if_pos b2] at h2; exact absurd h2 (by simp)
        · rw [if_neg b1, if_neg b2] at h2
          rw [if_neg (by omega), if_neg (by omega)]; exact pathLE_trans h1 h2

theorem placeLE_antisymm {a b : Place} (h1 : placeLE a b = true)
    (h2 : placeLE b a = true) : a = b := by
  simp only [placeLE] at h1 h2
  by_cases a1 : a.localId < b.localId
  · have : ¬ b.localId < a.localId := by omega
    simp [a1, this] at h2
  · by_cases a2 : b.localId < a.localId
    · simp [a1, a2] at h1
    · simp only [a1, a2, if_false] at h1 h2
      have e : a.localId = b.localId := by omega
      have f := pathLE_antisymm h1 h2
      cases a; cases b; simp_all

theorem sourceLE_total (a b : SourceBound) : sourceLE a b = true ∨ sourceLE b a = true := by
  simp only [sourceLE]
  by_cases e : a.origin = b.origin
  · simp only [eqb, e, decide_true, if_true]
    cases a.exact <;> cases b.exact <;> simp
  · have e' : ¬ b.origin = a.origin := fun h => e h.symm
    simp only [eqb, e, e', decide_false, if_false, Bool.false_eq_true]
    exact placeLE_total _ _

theorem sourceLE_trans {a b c : SourceBound} (h1 : sourceLE a b = true)
    (h2 : sourceLE b c = true) : sourceLE a c = true := by
  unfold sourceLE at *
  by_cases ab : a.origin = b.origin
  · by_cases bc : b.origin = c.origin
    · have ac : a.origin = c.origin := ab.trans bc
      rw [if_pos (eqb_iff.2 ab)] at h1
      rw [if_pos (eqb_iff.2 bc)] at h2
      rw [if_pos (eqb_iff.2 ac)]
      cases ha : a.exact <;> cases hb : b.exact <;> cases hc : c.exact <;> simp_all
    · have ac : a.origin ≠ c.origin := fun h => bc (ab.symm.trans h)
      rw [if_neg (by simpa [eqb] using bc)] at h2
      rw [if_neg (by simpa [eqb] using ac), ab]
      exact h2
  · rw [if_neg (by simpa [eqb] using ab)] at h1
    by_cases bc : b.origin = c.origin
    · have ac : a.origin ≠ c.origin := fun h => ab (h.trans bc.symm)
      rw [if_neg (by simpa [eqb] using ac), ← bc]
      exact h1
    · rw [if_neg (by simpa [eqb] using bc)] at h2
      by_cases ac : a.origin = c.origin
      · exact absurd (placeLE_antisymm h1 (by rw [ac]; exact h2)) ab
      · rw [if_neg (by simpa [eqb] using ac)]
        exact placeLE_trans h1 h2


/-! ## Sorting, deduplication and source normalization -/

theorem insertBy_perm {α : Type} (le : α → α → Bool) (a : α) :
    ∀ xs, (insertBy le a xs).Perm (a :: xs)
  | [] => List.Perm.refl _
  | b :: bs => by
      unfold insertBy
      split
      · exact List.Perm.refl _
      · exact ((insertBy_perm le a bs).cons b).trans (List.Perm.swap a b bs)

theorem sortBy_perm {α : Type} (le : α → α → Bool) : ∀ xs, (sortBy le xs).Perm xs
  | [] => List.Perm.refl _
  | a :: as => (insertBy_perm le a _).trans ((sortBy_perm le as).cons a)

theorem mem_sortBy {α : Type} {le : α → α → Bool} {xs : List α} {x : α} :
    x ∈ sortBy le xs ↔ x ∈ xs := (sortBy_perm le xs).mem_iff

theorem insertBy_sorted {α : Type} {le : α → α → Bool}
    (total : ∀ a b, le a b = true ∨ le b a = true)
    (trans : ∀ {a b c}, le a b = true → le b c = true → le a c = true) (a : α) :
    ∀ {xs : List α}, xs.Pairwise (fun x y => le x y = true) →
      (insertBy le a xs).Pairwise (fun x y => le x y = true)
  | [], _ => List.pairwise_singleton _ _
  | b :: bs, sorted => by
      unfold insertBy
      rw [List.pairwise_cons] at sorted
      split
      next hab =>
        refine List.Pairwise.cons ?_ (List.Pairwise.cons sorted.1 sorted.2)
        intro x hx
        rcases List.mem_cons.1 hx with e | hx
        · subst e; exact hab
        · exact trans hab (sorted.1 x hx)
      next hab =>
        refine List.Pairwise.cons ?_ (insertBy_sorted total trans a sorted.2)
        intro x hx
        rcases List.mem_cons.1 ((insertBy_perm le a bs).mem_iff.1 hx) with e | hx
        · subst e; exact (total _ _).resolve_left hab
        · exact sorted.1 x hx

theorem sortBy_sorted {α : Type} {le : α → α → Bool}
    (total : ∀ a b, le a b = true ∨ le b a = true)
    (trans : ∀ {a b c}, le a b = true → le b c = true → le a c = true) :
    ∀ xs : List α, (sortBy le xs).Pairwise (fun x y => le x y = true)
  | [] => List.Pairwise.nil
  | a :: as => insertBy_sorted total trans a (sortBy_sorted total trans as)

def uniqStep {α : Type} [DecidableEq α] (acc : List α) (x : α) : List α :=
  if acc.any (eqb x) then acc else acc ++ [x]

theorem uniq_eq {α : Type} [DecidableEq α] (xs : List α) :
    uniq xs = xs.foldl uniqStep [] := rfl

theorem mem_foldl_uniqStep {α : Type} [DecidableEq α] :
    ∀ (xs acc : List α) (x : α), x ∈ xs.foldl uniqStep acc ↔ x ∈ acc ∨ x ∈ xs
  | [], acc, x => by simp
  | y :: ys, acc, x => by
      simp only [List.foldl, uniqStep]
      split
      next h =>
        have hy : y ∈ acc := by
          obtain ⟨z, hz, e⟩ := List.any_eq_true.1 h
          exact (eqb_iff.1 e) ▸ hz
        rw [mem_foldl_uniqStep ys acc x, List.mem_cons]
        constructor
        · rintro (h | h)
          · exact Or.inl h
          · exact Or.inr (Or.inr h)
        · rintro (h | h | h)
          · exact Or.inl h
          · exact Or.inl (h ▸ hy)
          · exact Or.inr h
      next =>
        rw [mem_foldl_uniqStep ys (acc ++ [y]) x, List.mem_append, List.mem_singleton,
          List.mem_cons]
        constructor
        · rintro ((h | h) | h)
          · exact Or.inl h
          · exact Or.inr (Or.inl h)
          · exact Or.inr (Or.inr h)
        · rintro (h | h | h)
          · exact Or.inl (Or.inl h)
          · exact Or.inl (Or.inr h)
          · exact Or.inr h

theorem nodup_foldl_uniqStep {α : Type} [DecidableEq α] :
    ∀ (xs acc : List α), acc.Nodup → (xs.foldl uniqStep acc).Nodup
  | [], _, h => h
  | y :: ys, acc, h => by
      simp only [List.foldl, uniqStep]
      split
      next => exact nodup_foldl_uniqStep ys acc h
      next hy =>
        apply nodup_foldl_uniqStep
        refine List.pairwise_append.2 ⟨h, List.pairwise_singleton _ _, ?_⟩
        intro a ha b hb e
        rw [List.mem_singleton] at hb
        subst hb; subst e
        exact hy (List.any_eq_true.2 ⟨a, ha, eqb_self a⟩)

theorem mem_uniq {α : Type} [DecidableEq α] {xs : List α} {x : α} :
    x ∈ uniq xs ↔ x ∈ xs := by
  rw [uniq_eq, mem_foldl_uniqStep]; simp

theorem nodup_uniq {α : Type} [DecidableEq α] (xs : List α) : (uniq xs).Nodup := by
  rw [uniq_eq]; exact nodup_foldl_uniqStep xs [] List.nodup_nil

theorem distinctB_iff {α : Type} [DecidableEq α] :
    ∀ xs : List α, distinctB xs = true ↔ xs.Nodup
  | [] => by simp [distinctB]
  | a :: as => by
      simp only [distinctB, Bool.and_eq_true, Bool.not_eq_true', List.any_eq_false,
        List.nodup_cons, distinctB_iff as, eqb, decide_eq_true_eq]
      constructor
      · rintro ⟨h1, h2⟩; exact ⟨fun m => h1 a m rfl, h2⟩
      · rintro ⟨h1, h2⟩; exact ⟨fun x m e => h1 (e ▸ m), h2⟩

theorem mem_extendBounds {xs ys : List SourceBound} {x : SourceBound} :
    x ∈ extendBounds xs ys ↔ x ∈ xs ∨ x ∈ ys := by
  simp only [extendBounds, mem_uniq, mem_sortBy, List.mem_append]

theorem mem_normalizePlaces {xs : List Place} {x : Place} :
    x ∈ normalizePlaces xs ↔ x ∈ xs := by
  simp only [normalizePlaces, mem_uniq, mem_sortBy]

theorem nodup_normalizePlaces (xs : List Place) : (normalizePlaces xs).Nodup :=
  nodup_uniq _

def keepFirst (acc : List SourceBound) (x : SourceBound) : List SourceBound :=
  if acc.any (fun y => eqb y.origin x.origin) then acc else acc ++ [x]

theorem normalizeSources_eq (xs : List SourceBound) :
    normalizeSources xs = (sortBy sourceLE xs).foldl keepFirst [] := rfl

theorem mem_foldl_keepFirst :
    ∀ (xs acc : List SourceBound) (x : SourceBound),
      x ∈ xs.foldl keepFirst acc → x ∈ acc ∨ x ∈ xs
  | [], acc, x, h => Or.inl h
  | y :: ys, acc, x, h => by
      simp only [List.foldl, keepFirst] at h
      split at h
      · rcases mem_foldl_keepFirst ys acc x h with h | h
        · exact Or.inl h
        · exact Or.inr (List.mem_cons_of_mem _ h)
      · rcases mem_foldl_keepFirst ys _ x h with h | h
        · rcases List.mem_append.1 h with h | h
          · exact Or.inl h
          · exact Or.inr (List.mem_singleton.1 h ▸ List.mem_cons_self)
        · exact Or.inr (List.mem_cons_of_mem _ h)

theorem sourceWidened_refl (s : SourceBound) : SourceWidened s s := ⟨rfl, id⟩

theorem sourceWidened_trans {a b c : SourceBound} (h1 : SourceWidened a b)
    (h2 : SourceWidened b c) : SourceWidened a c :=
  ⟨h1.1.trans h2.1, fun e => h1.2 (h2.2 e)⟩

def ExactOrder (a b : SourceBound) : Prop :=
  a.origin = b.origin → a.exact = true → b.exact = true

theorem foldl_keepFirst_widens :
    ∀ (xs acc : List SourceBound), (acc ++ xs).Pairwise ExactOrder →
      ∀ s ∈ acc ++ xs, ∃ t ∈ xs.foldl keepFirst acc, SourceWidened s t
  | [], acc, _, s, hs => ⟨s, by simpa using hs, sourceWidened_refl s⟩
  | x :: xs, acc, order, s, hs => by
      simp only [List.foldl, keepFirst]
      split
      next found =>
        have sub : (acc ++ xs).Sublist (acc ++ x :: xs) :=
          (List.sublist_cons_self x xs).append_left acc
        have order' := order.sublist sub
        rcases List.mem_append.1 hs with hs | hs
        · exact foldl_keepFirst_widens xs acc order' s (List.mem_append_left _ hs)
        rcases List.mem_cons.1 hs with e | hs
        · subst e
          obtain ⟨y, hy, ey⟩ := List.any_eq_true.1 found
          have ey := eqb_iff.1 ey
          have qyx : ExactOrder y s :=
            (List.pairwise_append.1 order).2.2 y hy s (List.mem_cons_self)
          obtain ⟨t, ht, wt⟩ :=
            foldl_keepFirst_widens xs acc order' y (List.mem_append_left _ hy)
          exact ⟨t, ht, sourceWidened_trans ⟨ey.symm, qyx ey⟩ wt⟩
        · exact foldl_keepFirst_widens xs acc order' s (List.mem_append_right _ hs)
      next =>
        have e : (acc ++ [x]) ++ xs = acc ++ x :: xs := by simp
        exact foldl_keepFirst_widens xs (acc ++ [x]) (e ▸ order) s (e ▸ hs)

theorem sorted_exactOrder (xs : List SourceBound) :
    (sortBy sourceLE xs).Pairwise ExactOrder := by
  refine (sortBy_sorted sourceLE_total sourceLE_trans xs).imp ?_
  intro a b le same ea
  simp only [sourceLE, same, eqb_self, if_true, ea, Bool.not_true, Bool.false_or] at le
  exact le

/-- Every source has a same-origin representative that is no more exact. -/
theorem normalize_sources_widens {xs : List SourceBound} :
    ∀ s ∈ xs, ∃ t ∈ normalizeSources xs, SourceWidened s t := by
  intro s hs
  rw [normalizeSources_eq]
  exact foldl_keepFirst_widens _ [] (by simpa using sorted_exactOrder xs) s
    (by simpa [mem_sortBy] using hs)

theorem normalize_sources_subset {xs : List SourceBound} {t : SourceBound}
    (ht : t ∈ normalizeSources xs) : t ∈ xs := by
  rw [normalizeSources_eq] at ht
  rcases mem_foldl_keepFirst _ [] t ht with h | h
  · simp at h
  · exact mem_sortBy.1 h

theorem source_widened_matches {w : World} {s t : SourceBound} {address : Cell}
    (widened : SourceWidened s t) (sm : SourceMatches w s address) :
    SourceMatches w t address := by
  obtain ⟨origin, exactness⟩ := widened
  obtain ⟨root, path⟩ := sm
  refine ⟨origin ▸ root, ?_⟩
  cases et : t.exact
  · simp only [Bool.false_eq_true, if_false]
    cases es : s.exact
    · simp only [es, Bool.false_eq_true, if_false] at path; exact origin ▸ path
    · simp only [es, if_true] at path; rw [← origin, path]; exact prefix_refl _
  · simp only [if_true]
    have es := exactness et
    simp only [es, if_true] at path; exact origin ▸ path

theorem denote_same_origin {w : World} {s t : SourceBound} {c : Cell}
    (origin : s.origin = t.origin) (d : Denote w s c) : Denote w t c := by
  unfold Denote at *; rw [← origin]; exact d


/-! ## Lookup, shape and activity facts -/

theorem findParent_some {ps : List Parent} {k : ParentKey} {p : Parent}
    (h : findParent ps k = some p) : p.key = k ∧ p ∈ ps := by
  unfold findParent at h
  have e := List.find?_some h
  exact ⟨eqb_iff.1 e, List.mem_of_find?_eq_some h⟩

theorem findParent_none {ps : List Parent} {k : ParentKey} :
    findParent ps k = none ↔ ∀ p ∈ ps, p.key ≠ k := by
  simp only [findParent, List.find?_eq_none, eqb_iff]

theorem findParent_optionalKey (ps : List Parent) (k : ParentKey) :
    OptionalKey k (findParent ps k) :=
  fun _ h => (findParent_some h).1

theorem findLoan_some {ls : List Loan} {h : Place} {l : Loan}
    (e : findLoan ls h = some l) : l.holder = h ∧ l ∈ ls := by
  unfold findLoan at e
  have e' := List.find?_some e
  exact ⟨eqb_iff.1 e', List.mem_of_find?_eq_some e⟩

theorem findLoan_none {ls : List Loan} {h : Place} :
    findLoan ls h = none ↔ ∀ l ∈ ls, l.holder ≠ h := by
  simp only [findLoan, List.find?_eq_none, eqb_iff]

theorem nodup_map_unique {α β : Type} {f : α → β} :
    ∀ {xs : List α}, (xs.map f).Nodup → ∀ a ∈ xs, ∀ b ∈ xs, f a = f b → a = b
  | [], _, a, ha, _, _, _ => absurd ha (List.not_mem_nil)
  | x :: xs, nd, a, ha, b, hb, e => by
      rw [List.map_cons, List.nodup_cons] at nd
      rcases List.mem_cons.1 ha with ea | ta <;> rcases List.mem_cons.1 hb with eb | tb
      · rw [ea, eb]
      · rw [ea] at e; exact (nd.1 (List.mem_map.2 ⟨b, tb, e.symm⟩)).elim
      · rw [eb] at e; exact (nd.1 (List.mem_map.2 ⟨a, ta, e⟩)).elim
      · exact nodup_map_unique nd.2 a ta b tb e

theorem findLoan_of_mem {ls : List Loan} {l : Loan} (nd : (ls.map Loan.holder).Nodup)
    (hl : l ∈ ls) : findLoan ls l.holder = some l := by
  cases e : findLoan ls l.holder with
  | none => exact absurd rfl (findLoan_none.1 e l hl)
  | some l' =>
      obtain ⟨hk, hm⟩ := findLoan_some e
      rw [nodup_map_unique nd l' hm l hl hk]

theorem stateOK_parts {g : Context} {a : AState} (h : stateOK g a = true) :
    (g.holders.map HolderDecl.holder).Nodup ∧ (a.loans.map Loan.holder).Nodup ∧
    (∀ l ∈ a.loans, loanOK g l = true) ∧ a.active = a.loans.map Loan.holder ∧
    (∀ x ∈ a.absentReferences, hasHolder g x = true) ∧ a.absentReferences.Nodup := by
  simp only [stateOK, Bool.and_eq_true, List.all_eq_true, eqb_iff, distinctB_iff] at h
  exact ⟨h.1.1.1.1.1, h.1.1.1.1.2, h.1.1.1.2, h.1.1.2, h.1.2, h.2⟩

theorem loanOK_parts {g : Context} {l : Loan} (h : loanOK g l = true) :
    (∃ d ∈ g.holders, d.holder = l.holder ∧ d.mutable = l.mutable) ∧
    l.sources ≠ [] ∧ (∀ s ∈ l.sources, boundOK g s = true) ∧
    (l.parents.map Parent.key).Nodup ∧ (∀ p ∈ l.parents, parentOK g p = true) := by
  simp only [loanOK, Bool.and_eq_true, List.all_eq_true, distinctB_iff, List.any_eq_true,
    eqb_iff, Bool.not_eq_true', List.isEmpty_eq_false_iff] at h
  exact ⟨h.1.1.1.1, h.1.1.1.2, h.1.1.2, h.1.2, h.2⟩

/-- A concretely active live blocker's holder is in the complete may-active
    inventory. There is deliberately no converse. -/
theorem rep_live_activity {g : Context} {w : World} {a : AState} {s : Sigma}
    (rep : Represents g w a s) {b : Blocker} (hb : b ∈ s.blockers) {h : Place}
    (phase : b.phase = .live h) : a.active.any (eqb h) = true := by
  obtain ⟨r, hr, holder, -, -, -⟩ := rep.ghost.liveOwner b hb h phase
  obtain ⟨l, hl, lh, -, -⟩ := rep.sources r hr
  rw [(stateOK_parts rep.shape).2.2.2.1]
  exact List.any_eq_true.2 ⟨l.holder, List.mem_map.2 ⟨l, hl, rfl⟩, eqb_iff.2 (lh.trans holder).symm⟩

/-! ## Parent-level permission preservation -/

theorem joinParentCore_eq (link : Parent) (A : Option Parent) (sa : List SourceBound)
    (B : Option Parent) (sb : List SourceBound) :
    joinParentCore link A sa B sb =
      if (sa.filter (fun x => !supported A x)).isEmpty &&
          (sb.filter (fun x => !supported B x)).isEmpty then
        { link with definite := true, only := [] }
      else
        { link with
          definite := !(extendBounds
            (exclusiveBounds (sa.filter (supported A)) (sb.filter (fun x => !supported B x)))
            (exclusiveBounds (sb.filter (supported B)) (sa.filter (fun x => !supported A x)))).isEmpty
          only := extendBounds
            (exclusiveBounds (sa.filter (supported A)) (sb.filter (fun x => !supported B x)))
            (exclusiveBounds (sb.filter (supported B)) (sa.filter (fun x => !supported A x))) } :=
  rfl

theorem joinParentCore_key (link : Parent) (A : Option Parent) (sa : List SourceBound)
    (B : Option Parent) (sb : List SourceBound) :
    (joinParentCore link A sa B sb).key = link.key := by
  rw [joinParentCore_eq]; split <;> rfl

theorem mem_exclusiveBounds {bs other : List SourceBound} {b : SourceBound} :
    b ∈ exclusiveBounds bs other ↔ b ∈ bs ∧ ∀ o ∈ other, overlapsB b o = false := by
  simp only [exclusiveBounds, List.mem_filter, overlapsAny, Bool.not_eq_true',
    List.any_eq_false, Bool.not_eq_true]

/-- Constructive replacement for `List.filter_eq_nil_iff`, whose library proof
    uses `Classical.choice`. -/
theorem filter_nil_false {α : Type} {p : α → Bool} :
    ∀ {l : List α}, l.filter p = [] → ∀ a ∈ l, p a = false
  | [], _, a, ha => absurd ha List.not_mem_nil
  | x :: xs, h, a, ha => by
      cases px : p x
      · rw [List.filter_cons_of_neg (by simp [px])] at h
        rcases List.mem_cons.1 ha with e | ha
        · rw [e]; exact px
        · exact filter_nil_false h a ha
      · rw [List.filter_cons_of_pos px] at h; exact List.noConfusion h

/-- The three ways a core-joined parent can permit a cell. -/
theorem permit_core_cases {w : World} {link : Parent} {A B : Option Parent}
    {sa sb : List SourceBound} {c : Cell}
    (permit : PermitCell w (joinParentCore link A sa B sb) c) :
    ((∀ x ∈ sa, supported A x = true) ∧ (∀ y ∈ sb, supported B y = true)) ∨
    (∃ bound ∈ sa, supported A bound = true ∧ Denote w bound c ∧
      ∀ y ∈ sb, supported B y = false → overlapsB bound y = false) ∨
    (∃ bound ∈ sb, supported B bound = true ∧ Denote w bound c ∧
      ∀ x ∈ sa, supported A x = false → overlapsB bound x = false) := by
  rw [joinParentCore_eq] at permit
  split at permit
  next both =>
    rw [Bool.and_eq_true, List.isEmpty_iff, List.isEmpty_iff] at both
    left
    constructor
    · intro x hx
      have := filter_nil_false both.1 x hx
      cases h : supported A x
      · rw [h] at this; exact absurd this (by decide)
      · rfl
    · intro y hy
      have := filter_nil_false both.2 y hy
      cases h : supported B y
      · rw [h] at this; exact absurd this (by decide)
      · rfl
  next =>
    obtain ⟨definite, empty | ⟨bound, member, den⟩⟩ := permit
    · simp only at definite empty
      rw [empty] at definite
      exact absurd definite (by decide)
    · simp only at member
      right
      rcases mem_extendBounds.1 member with m | m
      · obtain ⟨m, apart⟩ := mem_exclusiveBounds.1 m
        obtain ⟨m, sup⟩ := List.mem_filter.1 m
        refine Or.inl ⟨bound, m, sup, den, fun y hy ny => apart y ?_⟩
        exact List.mem_filter.2 ⟨hy, by rw [ny]; rfl⟩
      · obtain ⟨m, apart⟩ := mem_exclusiveBounds.1 m
        obtain ⟨m, sup⟩ := List.mem_filter.1 m
        refine Or.inr ⟨bound, m, sup, den, fun x hx nx => apart x ?_⟩
        exact List.mem_filter.2 ⟨hx, by rw [nx]; rfl⟩

theorem supported_permit {w : World} {P : Option Parent} {x : SourceBound} {c : Cell}
    (sup : supported P x = true) (den : Denote w x c) :
    ∃ q, P = some q ∧ PermitCell w q c := by
  cases P with
  | none => exact absurd sup (by simp [supported])
  | some q => exact ⟨q, rfl, covers_permit_cell sup den⟩

theorem supported_of_overlap {P : Option Parent} {bound x : SourceBound}
    (apart : supported P x = false → overlapsB bound x = false)
    (overlap : overlapsB bound x = true) : supported P x = true := by
  cases e : supported P x
  · rw [apart e] at overlap; exact absurd overlap (by simp)
  · rfl

/-- Same-side witness: completeness of one side's sources pins the permitted
    cell to a parent that side already had. -/
theorem core_side_left {w : World} {link : Parent} {A B : Option Parent}
    {sa sb : List SourceBound} {c : Cell}
    (complete : ∃ src ∈ sa, Denote w src c)
    (permit : PermitCell w (joinParentCore link A sa B sb) c) :
    ∃ q, A = some q ∧ PermitCell w q c := by
  obtain ⟨src, hsrc, dsrc⟩ := complete
  rcases permit_core_cases permit with ⟨allA, -⟩ | ⟨bound, -, sup, den, -⟩ |
      ⟨bound, -, -, den, apart⟩
  · exact supported_permit (allA src hsrc) dsrc
  · exact supported_permit sup den
  · exact supported_permit (supported_of_overlap (apart src hsrc)
      (common_cell_overlaps den dsrc)) dsrc

theorem core_side_right {w : World} {link : Parent} {A B : Option Parent}
    {sa sb : List SourceBound} {c : Cell}
    (complete : ∃ src ∈ sb, Denote w src c)
    (permit : PermitCell w (joinParentCore link A sa B sb) c) :
    ∃ q, B = some q ∧ PermitCell w q c := by
  obtain ⟨src, hsrc, dsrc⟩ := complete
  rcases permit_core_cases permit with ⟨-, allB⟩ | ⟨bound, -, -, den, apart⟩ |
      ⟨bound, -, sup, den, -⟩
  · exact supported_permit (allB src hsrc) dsrc
  · exact supported_permit (supported_of_overlap (apart src hsrc)
      (common_cell_overlaps den dsrc)) dsrc
  · exact supported_permit sup den

theorem join_parent_key {link : Parent} {left right : Option Parent}
    {sources others : List SourceBound} (leftKey : OptionalKey link.key left) :
    (joinParent link left sources right others).key = link.key := by
  unfold joinParent
  split
  next l r' =>
    split
    · exact leftKey l rfl
    · exact joinParentCore_key _ _ _ _ _
  next => exact joinParentCore_key _ _ _ _ _

/-- Left-represented direction: only the left optional parent is assumed safe
    in this concrete execution. -/
theorem join_parent_left_sound {w : World} {s : Sigma} {r : ConcreteRef}
    {link : Parent} {left right : Option Parent} {sources others : List SourceBound}
    (leftKey : OptionalKey link.key left)
    (complete : ∀ c, ActualCell w r c → ∃ src ∈ sources, Denote w src c)
    (leftSafe : ∀ q, left = some q → SafeFor w s r q) :
    SafeFor w s r (joinParent link left sources right others) := by
  have core : SafeFor w s r (joinParentCore link left sources right others) := by
    intro c actual permit b hb key
    obtain ⟨q, hq, pq⟩ := core_side_left (complete c actual) permit
    rw [joinParentCore_key] at key
    exact leftSafe q hq c actual pq b hb (by rw [leftKey q hq]; exact key)
  unfold joinParent
  split
  next l r' =>
    split
    · exact leftSafe l rfl
    · exact core
  next => exact core

/-- Right-represented direction: only the right optional parent is assumed
    safe; the identity shortcut returns a record equal to it. -/
theorem join_parent_right_sound {w : World} {s : Sigma} {r : ConcreteRef}
    {link : Parent} {left right : Option Parent} {sources others : List SourceBound}
    (rightKey : OptionalKey link.key right)
    (complete : ∀ c, ActualCell w r c → ∃ src ∈ others, Denote w src c)
    (rightSafe : ∀ q, right = some q → SafeFor w s r q) :
    SafeFor w s r (joinParent link left sources right others) := by
  have core : SafeFor w s r (joinParentCore link left sources right others) := by
    intro c actual permit b hb key
    obtain ⟨q, hq, pq⟩ := core_side_right (complete c actual) permit
    rw [joinParentCore_key] at key
    exact rightSafe q hq c actual pq b hb (by rw [rightKey q hq]; exact key)
  unfold joinParent
  split
  next l r' =>
    split
    next same =>
      simp only [Bool.and_eq_true, eqb_iff] at same
      rw [same.1]; exact rightSafe r' rfl
    next => exact core
  next => exact core

/-! ## Vacuous padding -/

def vacuousStep (active : List Place) (acc : List Parent) (p : Parent) : List Parent :=
  if p.key.retired.isNone && !(active.any (eqb p.key.holder)) &&
     (findParent acc p.key).isNone then
    acc ++ [{ p with definite := true, only := [] }]
  else acc

theorem vacuousParents_eq (parents other : List Parent) (active : List Place) :
    vacuousParents parents other active = other.foldl (vacuousStep active) parents := rfl

theorem mem_foldl_vacuous (active : List Place) :
    ∀ (other acc : List Parent) (q : Parent), q ∈ other.foldl (vacuousStep active) acc →
      q ∈ acc ∨ ∃ o ∈ other, q = { o with definite := true, only := [] } ∧
        o.key.retired = none ∧ active.any (eqb o.key.holder) = false
  | [], acc, q, h => Or.inl h
  | o :: os, acc, q, h => by
      simp only [List.foldl, vacuousStep] at h
      split at h
      next cond =>
        simp only [Bool.and_eq_true, Option.isNone_iff_eq_none, Bool.not_eq_true'] at cond
        rcases mem_foldl_vacuous active os _ q h with h | ⟨o', ho', e⟩
        · rcases List.mem_append.1 h with h | h
          · exact Or.inl h
          · exact Or.inr ⟨o, List.mem_cons_self, List.mem_singleton.1 h, cond.1.1, cond.1.2⟩
        · exact Or.inr ⟨o', List.mem_cons_of_mem _ ho', e⟩
      next =>
        rcases mem_foldl_vacuous active os acc q h with h | ⟨o', ho', e⟩
        · exact Or.inl h
        · exact Or.inr ⟨o', List.mem_cons_of_mem _ ho', e⟩

theorem foldl_vacuous_keeps (active : List Place) :
    ∀ (other acc : List Parent) (q : Parent), q ∈ acc → q ∈ other.foldl (vacuousStep active) acc
  | [], _, _, h => h
  | o :: os, acc, q, h => by
      simp only [List.foldl, vacuousStep]
      apply foldl_vacuous_keeps active os
      split
      · exact List.mem_append_left _ h
      · exact h

theorem foldl_vacuous_nodup (active : List Place) :
    ∀ (other acc : List Parent), (acc.map Parent.key).Nodup →
      ((other.foldl (vacuousStep active) acc).map Parent.key).Nodup
  | [], _, h => h
  | o :: os, acc, h => by
      simp only [List.foldl, vacuousStep]
      apply foldl_vacuous_nodup active os
      split
      next cond =>
        simp only [Bool.and_eq_true, Option.isNone_iff_eq_none] at cond
        rw [List.map_append]
        refine List.pairwise_append.2 ⟨h, List.pairwise_singleton _ _, ?_⟩
        intro a ha b hb e
        simp only [List.map_cons, List.map_nil, List.mem_singleton] at hb
        subst hb; subst e
        obtain ⟨p, hp, pk⟩ := List.mem_map.1 ha
        exact findParent_none.1 cond.2 p hp pk
      next => exact h

theorem mem_vacuousParents {parents other : List Parent} {active : List Place} {q : Parent}
    (h : q ∈ vacuousParents parents other active) :
    q ∈ parents ∨ ∃ o ∈ other, q = { o with definite := true, only := [] } ∧
      o.key.retired = none ∧ active.any (eqb o.key.holder) = false :=
  mem_foldl_vacuous active other parents q h

theorem vacuousParents_keeps {parents other : List Parent} {active : List Place} {q : Parent}
    (h : q ∈ parents) : q ∈ vacuousParents parents other active :=
  foldl_vacuous_keeps active other parents q h

theorem vacuousParents_nodup {parents other : List Parent} {active : List Place}
    (h : (parents.map Parent.key).Nodup) :
    ((vacuousParents parents other active).map Parent.key).Nodup :=
  foldl_vacuous_nodup active other parents h

/-- Padding is sound because a live key whose holder is outside the complete
    may-active inventory has no matching concrete blocker. Retired keys are
    never padded. -/
theorem vacuous_parents_sound {w : World} {s : Sigma} {r : ConcreteRef}
    {parents other : List Parent} {active : List Place}
    (safe : ∀ p ∈ parents, SafeFor w s r p)
    (inactive : ∀ b ∈ s.blockers, ∀ h, b.phase = .live h → active.any (eqb h) = true) :
    ∀ p ∈ vacuousParents parents other active, SafeFor w s r p := by
  intro p hp
  rcases mem_vacuousParents hp with hp | ⟨o, -, rfl, live, absent⟩
  · exact safe p hp
  · intro c _ _ b hb key
    have phase : b.phase = .live o.key.holder := by
      rw [← key]; simp only [phaseOf, live]
    rw [inactive b hb _ phase] at absent
    exact absurd absent (by simp)


/-! ## Parent lists and loans -/

theorem mem_joinParents {L R : List Parent} {sa sb : List SourceBound} {q : Parent} :
    q ∈ joinParents L sa R sb ↔
      (∃ p ∈ L, q = joinParent p (some p) sa (findParent R p.key) sb) ∨
      (∃ p ∈ R, findParent L p.key = none ∧ q = joinParent p none sa (some p) sb) := by
  simp only [joinParents, List.mem_append, List.mem_map, List.mem_filter,
    Option.isNone_iff_eq_none]
  constructor
  · rintro (⟨p, hp, e⟩ | ⟨p, ⟨hp, n⟩, e⟩)
    · exact Or.inl ⟨p, hp, e.symm⟩
    · exact Or.inr ⟨p, hp, n, e.symm⟩
  · rintro (⟨p, hp, e⟩ | ⟨p, hp, n, e⟩)
    · exact Or.inl ⟨p, hp, e.symm⟩
    · exact Or.inr ⟨p, ⟨hp, n⟩, e.symm⟩

theorem join_parents_left_sound {w : World} {s : Sigma} {r : ConcreteRef}
    {L R : List Parent} {sa sb : List SourceBound}
    (complete : ∀ c, ActualCell w r c → ∃ src ∈ sa, Denote w src c)
    (safe : ∀ p ∈ L, SafeFor w s r p) :
    ∀ q ∈ joinParents L sa R sb, SafeFor w s r q := by
  intro q hq
  rcases mem_joinParents.1 hq with ⟨p, hp, rfl⟩ | ⟨p, -, -, rfl⟩
  · exact join_parent_left_sound (fun _ e => by cases e; rfl) complete
      (fun _ e => by cases e; exact safe p hp)
  · exact join_parent_left_sound (fun _ e => by cases e) complete (fun _ e => by cases e)

theorem join_parents_right_sound {w : World} {s : Sigma} {r : ConcreteRef}
    {L R : List Parent} {sa sb : List SourceBound}
    (complete : ∀ c, ActualCell w r c → ∃ src ∈ sb, Denote w src c)
    (safe : ∀ p ∈ R, SafeFor w s r p) :
    ∀ q ∈ joinParents L sa R sb, SafeFor w s r q := by
  intro q hq
  rcases mem_joinParents.1 hq with ⟨p, -, rfl⟩ | ⟨p, hp, -, rfl⟩
  · exact join_parent_right_sound (findParent_optionalKey R p.key) complete
      (fun q e => safe q (findParent_some e).2)
  · exact join_parent_right_sound (fun _ e => by cases e; rfl) complete
      (fun _ e => by cases e; exact safe p hp)

theorem joinParents_covers_left {L R : List Parent} {sa sb : List SourceBound}
    {p : Parent} (hp : p ∈ L) : ∃ q ∈ joinParents L sa R sb, q.key = p.key :=
  ⟨_, mem_joinParents.2 (Or.inl ⟨p, hp, rfl⟩), join_parent_key (fun _ e => by cases e; rfl)⟩

theorem joinParents_covers_right {L R : List Parent} {sa sb : List SourceBound}
    {p : Parent} (hp : p ∈ R) : ∃ q ∈ joinParents L sa R sb, q.key = p.key := by
  cases e : findParent L p.key with
  | none =>
      exact ⟨_, mem_joinParents.2 (Or.inr ⟨p, hp, e, rfl⟩),
        join_parent_key (fun _ e => by cases e)⟩
  | some l =>
      obtain ⟨lk, hl⟩ := findParent_some e
      exact ⟨_, mem_joinParents.2 (Or.inl ⟨l, hl, rfl⟩),
        (join_parent_key (fun _ e => by cases e; rfl)).trans lk⟩

theorem joinParents_nodup {L R : List Parent} {sa sb : List SourceBound}
    (ndL : (L.map Parent.key).Nodup) (ndR : (R.map Parent.key).Nodup) :
    ((joinParents L sa R sb).map Parent.key).Nodup := by
  have leftKeys : (L.map (fun p => joinParent p (some p) sa (findParent R p.key) sb)).map
      Parent.key = L.map Parent.key := by
    rw [List.map_map]; congr 1; funext p
    exact join_parent_key (fun _ e => by cases e; rfl)
  have rightKeys : ((R.filter (fun p => (findParent L p.key).isNone)).map
      (fun p => joinParent p none sa (some p) sb)).map Parent.key =
      (R.filter (fun p => (findParent L p.key).isNone)).map Parent.key := by
    rw [List.map_map]; congr 1; funext p
    exact join_parent_key (fun _ e => by cases e)
  simp only [joinParents, List.map_append]
  rw [leftKeys, rightKeys]
  refine List.pairwise_append.2 ⟨ndL, ?_, ?_⟩
  · exact (ndR.sublist (List.Sublist.map _ List.filter_sublist))
  · intro a ha b hb e
    subst e
    obtain ⟨p, hp, pk⟩ := List.mem_map.1 ha
    obtain ⟨q, hq, qk⟩ := List.mem_map.1 hb
    obtain ⟨-, n⟩ := List.mem_filter.1 hq
    simp only [Option.isNone_iff_eq_none] at n
    exact findParent_none.1 n p hp (pk.trans qk.symm)

theorem join_loan_left_sound {w : World} {s : Sigma} {r : ConcreteRef}
    {lL lR : Loan} {activeL activeR : List Place}
    (complete : ∀ c, ActualCell w r c → ∃ src ∈ lL.sources, Denote w src c)
    (safe : ∀ p ∈ lL.parents, SafeFor w s r p)
    (inactive : ∀ b ∈ s.blockers, ∀ h, b.phase = .live h → activeL.any (eqb h) = true) :
    ∀ p ∈ (joinLoan lL lR activeL activeR).parents, SafeFor w s r p :=
  join_parents_left_sound complete (vacuous_parents_sound safe inactive)

theorem join_loan_right_sound {w : World} {s : Sigma} {r : ConcreteRef}
    {lL lR : Loan} {activeL activeR : List Place}
    (complete : ∀ c, ActualCell w r c → ∃ src ∈ lR.sources, Denote w src c)
    (safe : ∀ p ∈ lR.parents, SafeFor w s r p)
    (inactive : ∀ b ∈ s.blockers, ∀ h, b.phase = .live h → activeR.any (eqb h) = true) :
    ∀ p ∈ (joinLoan lL lR activeL activeR).parents, SafeFor w s r p :=
  join_parents_right_sound complete (vacuous_parents_sound safe inactive)

/-! ## The merge fold -/

def rightCopy (r : Loan) : Loan :=
  { r with sources := normalizeSources (r.sources ++ r.sources) }

def rowFor (left right : AState) (r : Loan) : Loan :=
  match findLoan left.loans r.holder with
  | none => rightCopy r
  | some l => joinLoan l r left.active right.active

def joinStep (left right : AState) (acc : List Loan) (r : Loan) : List Loan :=
  putLoan acc (match findLoan acc r.holder with
    | none => { r with sources := normalizeSources (r.sources ++ r.sources) }
    | some l => joinLoan l r left.active right.active)

theorem joinState_both {L R : AState} (hL : L.reachable = true) (hR : R.reachable = true) :
    joinState L R =
      { reachable := true
        loans := R.loans.foldl (joinStep L R) L.loans
        active := (R.loans.foldl (joinStep L R) L.loans).map Loan.holder
        absentReferences := normalizePlaces (L.absentReferences ++ R.absentReferences) } := by
  unfold joinState
  rw [if_neg (by simp [hL]), if_neg (by simp [hR])]
  rfl

theorem joinState_left_unreachable {L R : AState} (hL : L.reachable = false) :
    joinState L R = R := by
  unfold joinState; rw [if_pos (by simp [hL])]

theorem joinState_right_unreachable {L R : AState} (hL : L.reachable = true)
    (hR : R.reachable = false) : joinState L R = L := by
  unfold joinState; rw [if_neg (by simp [hL]), if_pos (by simp [hR])]

theorem mem_putLoan {ls : List Loan} {l x : Loan} :
    x ∈ putLoan ls l ↔ (x ∈ ls ∧ x.holder ≠ l.holder) ∨ x = l := by
  simp only [putLoan, mem_sortBy, List.mem_append, List.mem_filter, List.mem_singleton,
    Bool.not_eq_true', eqb_false]

theorem putLoan_nodup {ls : List Loan} {l : Loan} (nd : (ls.map Loan.holder).Nodup) :
    ((putLoan ls l).map Loan.holder).Nodup := by
  unfold putLoan
  rw [((sortBy_perm _ _).map Loan.holder).nodup_iff, List.map_append]
  refine List.pairwise_append.2
    ⟨nd.sublist (List.Sublist.map _ List.filter_sublist), List.pairwise_singleton _ _, ?_⟩
  intro a ha b hb e
  simp only [List.map_cons, List.map_nil, List.mem_singleton] at hb
  subst hb; subst e
  obtain ⟨x, hx, xk⟩ := List.mem_map.1 ha
  obtain ⟨-, n⟩ := List.mem_filter.1 hx
  simp only [Bool.not_eq_true', eqb_false] at n
  exact n xk

theorem joinLoan_holder (l r : Loan) (al ar : List Place) :
    (joinLoan l r al ar).holder = l.holder := rfl

theorem joinLoan_mutable (l r : Loan) (al ar : List Place) :
    (joinLoan l r al ar).mutable = l.mutable := rfl

theorem rowFor_holder {L R : AState} {r : Loan} : (rowFor L R r).holder = r.holder := by
  unfold rowFor
  split
  · rfl
  · next l e => exact (findLoan_some e).1

def FoldInv (L R : AState) (done acc : List Loan) : Prop :=
  (acc.map Loan.holder).Nodup ∧
  ∀ x, x ∈ acc ↔ (x ∈ L.loans ∧ ∀ r ∈ done, r.holder ≠ x.holder) ∨
    (∃ r ∈ done, x = rowFor L R r)

theorem foldInv_step {L R : AState} {done acc : List Loan} {r : Loan}
    (fresh : ∀ r' ∈ done, r'.holder ≠ r.holder) (inv : FoldInv L R done acc) :
    FoldInv L R (done ++ [r]) (joinStep L R acc r) := by
  obtain ⟨nd, mem⟩ := inv
  have same : findLoan acc r.holder = findLoan L.loans r.holder := by
    cases e : findLoan L.loans r.holder with
    | some l =>
        obtain ⟨lh, hl⟩ := findLoan_some e
        have hacc : l ∈ acc := (mem l).2 (Or.inl ⟨hl, fun r' hr' => lh ▸ fresh r' hr'⟩)
        rw [← lh]; exact findLoan_of_mem nd hacc
    | none =>
        apply findLoan_none.2
        intro x hx
        rcases (mem x).1 hx with ⟨hxL, -⟩ | ⟨r', hr', rfl⟩
        · exact findLoan_none.1 e x hxL
        · rw [rowFor_holder]; exact fresh r' hr'
  have step : joinStep L R acc r = putLoan acc (rowFor L R r) := by
    unfold joinStep rowFor; rw [same]; rfl
  rw [step]
  refine ⟨putLoan_nodup nd, fun x => ?_⟩
  rw [mem_putLoan, mem x, rowFor_holder]
  simp only [List.mem_append, List.mem_singleton]
  constructor
  · rintro (⟨⟨hxL, away⟩ | ⟨r', hr', e⟩, ne⟩ | e)
    · refine Or.inl ⟨hxL, fun r' hr' => ?_⟩
      rcases hr' with hr' | rfl
      · exact away r' hr'
      · exact fun h => ne h.symm
    · exact Or.inr ⟨r', Or.inl hr', e⟩
    · exact Or.inr ⟨r, Or.inr rfl, e⟩
  · rintro (⟨hxL, away⟩ | ⟨r', hr' | rfl, e⟩)
    · exact Or.inl ⟨Or.inl ⟨hxL, fun r' hr' => away r' (Or.inl hr')⟩,
        fun h => away r (Or.inr rfl) h.symm⟩
    · refine Or.inl ⟨Or.inr ⟨r', hr', e⟩, ?_⟩
      rw [e, rowFor_holder]; exact fresh r' hr'
    · exact Or.inr e

theorem foldInv_all {L R : AState} :
    ∀ (todo done acc : List Loan), ((done ++ todo).map Loan.holder).Nodup →
      FoldInv L R done acc → FoldInv L R (done ++ todo) (todo.foldl (joinStep L R) acc)
  | [], done, acc, _, inv => by simpa using inv
  | r :: rest, done, acc, nd, inv => by
      have fresh : ∀ r' ∈ done, r'.holder ≠ r.holder := by
        intro r' hr' e
        rw [List.map_append, List.map_cons] at nd
        exact (List.pairwise_append.1 nd).2.2 _ (List.mem_map.2 ⟨r', hr', rfl⟩) _
          List.mem_cons_self e
      have e : done ++ r :: rest = (done ++ [r]) ++ rest := by simp
      rw [e] at nd ⊢
      exact foldInv_all rest (done ++ [r]) _ nd (foldInv_step fresh inv)

theorem joinState_fold {L R : AState} (ndL : (L.loans.map Loan.holder).Nodup)
    (ndR : (R.loans.map Loan.holder).Nodup) :
    FoldInv L R R.loans (R.loans.foldl (joinStep L R) L.loans) := by
  have := foldInv_all (L := L) (R := R) R.loans [] L.loans (by simpa using ndR)
    ⟨ndL, fun x => by simp⟩
  simpa using this

theorem mem_joinState_loans {L R : AState} (hL : L.reachable = true) (hR : R.reachable = true)
    (ndL : (L.loans.map Loan.holder).Nodup) (ndR : (R.loans.map Loan.holder).Nodup)
    {x : Loan} :
    x ∈ (joinState L R).loans ↔ (x ∈ L.loans ∧ findLoan R.loans x.holder = none) ∨
      ∃ r ∈ R.loans, x = rowFor L R r := by
  rw [joinState_both hL hR]
  simp only
  rw [((joinState_fold ndL ndR).2 x), findLoan_none]

theorem joinState_nodup {L R : AState} (hL : L.reachable = true) (hR : R.reachable = true)
    (ndL : (L.loans.map Loan.holder).Nodup) (ndR : (R.loans.map Loan.holder).Nodup) :
    ((joinState L R).loans.map Loan.holder).Nodup := by
  rw [joinState_both hL hR]; exact (joinState_fold ndL ndR).1

theorem rowFor_common {L R : AState} {l r : Loan} (ndL : (L.loans.map Loan.holder).Nodup)
    (hl : l ∈ L.loans) (holder : r.holder = l.holder) :
    rowFor L R r = joinLoan l r L.active R.active := by
  unfold rowFor; rw [holder, findLoan_of_mem ndL hl]

theorem rowFor_fresh {L R : AState} {r : Loan} (e : findLoan L.loans r.holder = none) :
    rowFor L R r = rightCopy r := by
  unfold rowFor; rw [e]


/-! ## Structural retention -/

theorem restrictionsLE_refl (a : AState) : RestrictionsLE a a :=
  fun l hl => ⟨l, hl, rfl, rfl, fun s hs => ⟨s, hs, sourceWidened_refl s⟩,
    fun p hp => ⟨p, hp, rfl⟩⟩

theorem compatible_common {L R : AState} (compat : compatible L R = true)
    (ndR : (R.loans.map Loan.holder).Nodup) {l r : Loan} (hl : l ∈ L.loans)
    (hr : r ∈ R.loans) (holder : r.holder = l.holder) : l.mutable = r.mutable := by
  unfold compatible at compat
  have := List.all_eq_true.1 compat l hl
  rw [← holder, findLoan_of_mem ndR hr] at this
  exact eqb_iff.1 this

theorem joinLoan_sources_widen (l r : Loan) (al ar : List Place) :
    (∀ s ∈ l.sources, ∃ t ∈ (joinLoan l r al ar).sources, SourceWidened s t) ∧
    (∀ s ∈ r.sources, ∃ t ∈ (joinLoan l r al ar).sources, SourceWidened s t) :=
  ⟨fun s hs => normalize_sources_widens s (List.mem_append_left _ hs),
   fun s hs => normalize_sources_widens s (List.mem_append_right _ hs)⟩

/-- Each reachable input keeps every row, mode, widened source and complete
    parent key, including untouched retired payloads, in the computed join. -/
theorem join_restrictions_le {g : Context} {L R : AState}
    (okL : stateOK g L = true) (okR : stateOK g R = true) (compat : compatible L R = true) :
    (L.reachable = true → RestrictionsLE L (joinState L R)) ∧
    (R.reachable = true → RestrictionsLE R (joinState L R)) := by
  have ndL := (stateOK_parts okL).2.1
  have ndR := (stateOK_parts okR).2.1
  cases hL : L.reachable
  · rw [joinState_left_unreachable hL]
    exact ⟨fun h => absurd h (by simp), fun _ => restrictionsLE_refl R⟩
  cases hR : R.reachable
  · rw [joinState_right_unreachable hL hR]
    exact ⟨fun _ => restrictionsLE_refl L, fun h => absurd h (by simp)⟩
  refine ⟨fun _ l hl => ?_, fun _ r hr => ?_⟩
  · cases e : findLoan R.loans l.holder with
    | none =>
        exact ⟨l, (mem_joinState_loans hL hR ndL ndR).2 (Or.inl ⟨hl, e⟩), rfl, rfl,
          fun s hs => ⟨s, hs, sourceWidened_refl s⟩, fun p hp => ⟨p, hp, rfl⟩⟩
    | some r =>
        obtain ⟨rh, hr⟩ := findLoan_some e
        refine ⟨joinLoan l r L.active R.active,
          (mem_joinState_loans hL hR ndL ndR).2
            (Or.inr ⟨r, hr, (rowFor_common ndL hl rh).symm⟩), rfl, rfl,
          (joinLoan_sources_widen l r _ _).1, fun p hp => ?_⟩
        exact joinParents_covers_left (vacuousParents_keeps hp)
  · cases e : findLoan L.loans r.holder with
    | none =>
        refine ⟨rightCopy r, (mem_joinState_loans hL hR ndL ndR).2
          (Or.inr ⟨r, hr, (rowFor_fresh e).symm⟩), rfl, rfl,
          fun s hs => normalize_sources_widens s (List.mem_append_left _ hs),
          fun p hp => ⟨p, hp, rfl⟩⟩
    | some l =>
        obtain ⟨lh, hl⟩ := findLoan_some e
        refine ⟨joinLoan l r L.active R.active,
          (mem_joinState_loans hL hR ndL ndR).2
            (Or.inr ⟨r, hr, (rowFor_common ndL hl lh.symm).symm⟩), lh,
          (compatible_common (l := l) compat ndR hl hr lh.symm : l.mutable = r.mutable),
          (joinLoan_sources_widen l r _ _).2, fun p hp => ?_⟩
        exact joinParents_covers_right (vacuousParents_keeps hp)

theorem restriction_covers_le {w : World} {A B : AState} (le : RestrictionsLE A B)
    {k : ParentKey} {b : Blocker} (cov : RestrictionCovers w A k b) :
    RestrictionCovers w B k b := by
  unfold RestrictionCovers at *
  split at cov
  next =>
    obtain ⟨l, hl, holder, cells, mode⟩ := cov
    obtain ⟨j, hj, jh, jm, widen, -⟩ := le l hl
    refine ⟨j, hj, jh.trans holder, fun c hc => ?_, fun m => jm ▸ mode m⟩
    obtain ⟨bound, hbound, den⟩ := cells c hc
    obtain ⟨t, ht, wt⟩ := widen bound hbound
    exact ⟨t, ht, denote_same_origin wt.1 den⟩
  next => exact cov

/-! ## Well-formedness of the computed join -/

theorem boundOK_sublist {g : Context} {xs ys : List SourceBound}
    (sub : ∀ x ∈ xs, x ∈ ys) (ok : ∀ y ∈ ys, boundOK g y = true) :
    ∀ x ∈ xs, boundOK g x = true := fun x hx => ok x (sub x hx)

theorem joinParent_parentOK {g : Context} {link : Parent} {left right : Option Parent}
    {sources others : List SourceBound} (linkOK : parentOK g link = true)
    (leftOK : ∀ q, left = some q → parentOK g q = true)
    (srcOK : ∀ x ∈ sources, boundOK g x = true) (othOK : ∀ x ∈ others, boundOK g x = true) :
    parentOK g (joinParent link left sources right others) = true := by
  have keyLink : keyOK g link.key = true := by
    simp only [parentOK, Bool.and_eq_true] at linkOK; exact linkOK.1
  have core : parentOK g (joinParentCore link left sources right others) = true := by
    rw [joinParentCore_eq]
    split
    · simp [parentOK, keyLink]
    · simp only [parentOK, keyLink, Bool.true_and, List.all_eq_true]
      intro x hx
      rcases mem_extendBounds.1 hx with m | m
      · exact srcOK x (List.mem_filter.1 (mem_exclusiveBounds.1 m).1).1
      · exact othOK x (List.mem_filter.1 (mem_exclusiveBounds.1 m).1).1
  unfold joinParent
  split
  next l r' =>
    split
    · exact leftOK l rfl
    · exact core
  next => exact core

theorem vacuous_parentOK {g : Context} {parents other : List Parent} {active : List Place}
    (okP : ∀ p ∈ parents, parentOK g p = true) (okO : ∀ p ∈ other, parentOK g p = true) :
    ∀ p ∈ vacuousParents parents other active, parentOK g p = true := by
  intro p hp
  rcases mem_vacuousParents hp with hp | ⟨o, ho, rfl, -, -⟩
  · exact okP p hp
  · have := okO o ho
    simp only [parentOK, Bool.and_eq_true] at this
    simp [parentOK, this.1]

theorem joinParents_parentOK {g : Context} {L R : List Parent} {sa sb : List SourceBound}
    (okL : ∀ p ∈ L, parentOK g p = true) (okR : ∀ p ∈ R, parentOK g p = true)
    (okA : ∀ x ∈ sa, boundOK g x = true) (okB : ∀ x ∈ sb, boundOK g x = true) :
    ∀ q ∈ joinParents L sa R sb, parentOK g q = true := by
  intro q hq
  rcases mem_joinParents.1 hq with ⟨p, hp, rfl⟩ | ⟨p, hp, -, rfl⟩
  · exact joinParent_parentOK (okL p hp) (fun _ e => by cases e; exact okL p hp) okA okB
  · exact joinParent_parentOK (okR p hp) (fun _ e => by cases e) okA okB

theorem normalizeSources_ne_nil {xs : List SourceBound} (h : xs ≠ []) :
    normalizeSources xs ≠ [] := by
  obtain ⟨x, hx⟩ := List.exists_mem_of_ne_nil xs h
  obtain ⟨t, ht, -⟩ := normalize_sources_widens x hx
  exact List.ne_nil_of_mem ht

theorem loanOK_intro {g : Context} {l : Loan}
    (decl : ∃ d ∈ g.holders, d.holder = l.holder ∧ d.mutable = l.mutable)
    (nonempty : l.sources ≠ []) (bounds : ∀ s ∈ l.sources, boundOK g s = true)
    (keys : (l.parents.map Parent.key).Nodup) (parents : ∀ p ∈ l.parents, parentOK g p = true) :
    loanOK g l = true := by
  simp only [loanOK, Bool.and_eq_true, List.all_eq_true, distinctB_iff, List.any_eq_true,
    eqb_iff, Bool.not_eq_true', List.isEmpty_eq_false_iff]
  exact ⟨⟨⟨⟨decl, nonempty⟩, bounds⟩, keys⟩, parents⟩

/-- The computed join of supported inputs passes the shape guard, so the
    validator's `stateOK` check is not a reject-all implementation. -/
theorem join_state_ok {g : Context} {L R : AState}
    (okL : stateOK g L = true) (okR : stateOK g R = true) :
    stateOK g (joinState L R) = true := by
  cases hL : L.reachable
  · rw [joinState_left_unreachable hL]; exact okR
  cases hR : R.reachable
  · rw [joinState_right_unreachable hL hR]; exact okL
  obtain ⟨ctx, ndL, rowsL, -, absL, absNdL⟩ := stateOK_parts okL
  obtain ⟨-, ndR, rowsR, -, absR, -⟩ := stateOK_parts okR
  have rows : ∀ j ∈ (joinState L R).loans, loanOK g j = true := by
    intro j hj
    rcases (mem_joinState_loans hL hR ndL ndR).1 hj with ⟨hjL, -⟩ | ⟨r, hr, rfl⟩
    · exact rowsL j hjL
    · obtain ⟨declR, neR, bR, kR, pR⟩ := loanOK_parts (rowsR r hr)
      cases e : findLoan L.loans r.holder with
      | none =>
          rw [rowFor_fresh e]
          exact loanOK_intro declR (normalizeSources_ne_nil (by simp [neR]))
            (boundOK_sublist (fun x hx => by
              rcases List.mem_append.1 (normalize_sources_subset hx) with h | h <;> exact h) bR)
            kR pR
      | some l =>
          obtain ⟨lh, hl⟩ := findLoan_some e
          rw [rowFor_common ndL hl lh.symm]
          obtain ⟨declL, neL, bL, kL, pL⟩ := loanOK_parts (rowsL l hl)
          refine loanOK_intro declL (normalizeSources_ne_nil (by simp [neL])) ?_ ?_ ?_
          · intro x hx
            rcases List.mem_append.1 (normalize_sources_subset hx) with h | h
            · exact bL x h
            · exact bR x h
          · exact joinParents_nodup (vacuousParents_nodup kL) (vacuousParents_nodup kR)
          · exact joinParents_parentOK (vacuous_parentOK pL pR) (vacuous_parentOK pR pL) bL bR
  rw [joinState_both hL hR]
  rw [joinState_both hL hR] at rows
  simp only [stateOK, Bool.and_eq_true, List.all_eq_true, distinctB_iff, eqb_self, and_true]
  refine ⟨⟨⟨⟨ctx, (joinState_fold ndL ndR).1⟩, rows⟩, fun x hx => ?_⟩,
    nodup_normalizePlaces _⟩
  rcases List.mem_append.1 (mem_normalizePlaces.1 hx) with h | h
  · exact absL x h
  · exact absR x h

/-! ## Representation preservation -/

theorem rep_complete {g : Context} {w : World} {a : AState} {s : Sigma}
    (rep : Represents g w a s) {r : ConcreteRef} (hr : r ∈ s.refs) {l : Loan}
    (hl : l ∈ a.loans) (holder : l.holder = r.holder) :
    ∀ c, ActualCell w r c → ∃ src ∈ l.sources, Denote w src c := by
  obtain ⟨l', hl', lh', -, bound, hb, sm⟩ := rep.sources r hr
  have : l' = l := nodup_map_unique (stateOK_parts rep.shape).2.1 l' hl' l hl (lh'.trans holder.symm)
  subst this
  exact fun c actual => ⟨bound, hb, source_matches_cells sm actual⟩

theorem rep_transfer_le {g : Context} {w : World} {A B : AState} {s : Sigma}
    (rep : Represents g w A s) (le : RestrictionsLE A B) :
    (∀ r ∈ s.refs, ∃ l ∈ B.loans, l.holder = r.holder ∧ l.mutable = r.mutable ∧
      ∃ bound ∈ l.sources, SourceMatches w bound r.address) ∧
    (∀ r ∈ s.refs, ∀ b ∈ s.blockers, Needed s r b →
      ∃ l ∈ B.loans, l.holder = r.holder ∧
        ∃ p ∈ l.parents, MatchesKey p.key b ∧ RestrictionCovers w B p.key b) := by
  constructor
  · intro r hr
    obtain ⟨l, hl, lh, lm, bound, hb, sm⟩ := rep.sources r hr
    obtain ⟨j, hj, jh, jm, widen, -⟩ := le l hl
    obtain ⟨t, ht, wt⟩ := widen bound hb
    exact ⟨j, hj, jh.trans lh, jm.trans lm, t, ht, source_widened_matches wt sm⟩
  · intro r hr b hb need
    obtain ⟨l, hl, lh, p, hp, key, cov⟩ := rep.restrictions r hr b hb need
    obtain ⟨j, hj, jh, -, -, keys⟩ := le l hl
    obtain ⟨q, hq, qk⟩ := keys p hp
    exact ⟨j, hj, jh.trans lh, q, hq, qk ▸ key, qk ▸ restriction_covers_le le cov⟩

theorem join_preserves_left {g : Context} {w : World} {L R : AState} {s : Sigma}
    (okR : stateOK g R = true) (compat : compatible L R = true)
    (okJ : stateOK g (joinState L R) = true) (rep : Represents g w L s) :
    Represents g w (joinState L R) s := by
  have okL := rep.shape
  have hL := rep.feasible
  cases hR : R.reachable
  · rw [joinState_right_unreachable hL hR]; exact rep
  have ndL := (stateOK_parts okL).2.1
  have ndR := (stateOK_parts okR).2.1
  have le := (join_restrictions_le okL okR compat).1 hL
  obtain ⟨srcs, rest⟩ := rep_transfer_le rep le
  refine ⟨by rw [joinState_both hL hR], okJ, rep.ghost, srcs, ?_, rest⟩
  intro r hr j hj jh p hp
  rcases (mem_joinState_loans hL hR ndL ndR).1 hj with ⟨hjL, -⟩ | ⟨r', hr', rfl⟩
  · exact rep.permissions r hr j hjL jh p hp
  · rw [rowFor_holder] at jh
    cases e : findLoan L.loans r'.holder with
    | none =>
        obtain ⟨l, hl, lh, -⟩ := rep.sources r hr
        exact absurd (lh.trans jh.symm) (findLoan_none.1 e l hl)
    | some l =>
        obtain ⟨lh, hl⟩ := findLoan_some e
        rw [rowFor_common ndL hl lh.symm] at hp
        exact join_loan_left_sound (rep_complete rep hr hl (lh.trans jh))
          (rep.permissions r hr l hl (lh.trans jh))
          (fun b hb h phase => rep_live_activity rep hb phase) p hp

theorem join_preserves_right {g : Context} {w : World} {L R : AState} {s : Sigma}
    (okL : stateOK g L = true) (compat : compatible L R = true)
    (okJ : stateOK g (joinState L R) = true) (rep : Represents g w R s) :
    Represents g w (joinState L R) s := by
  have okR := rep.shape
  have hR := rep.feasible
  cases hL : L.reachable
  · rw [joinState_left_unreachable hL]; exact rep
  have ndL := (stateOK_parts okL).2.1
  have ndR := (stateOK_parts okR).2.1
  have le := (join_restrictions_le okL okR compat).2 hR
  obtain ⟨srcs, rest⟩ := rep_transfer_le rep le
  refine ⟨by rw [joinState_both hL hR], okJ, rep.ghost, srcs, ?_, rest⟩
  intro r hr j hj jh p hp
  rcases (mem_joinState_loans hL hR ndL ndR).1 hj with ⟨-, none⟩ | ⟨r', hr', rfl⟩
  · obtain ⟨l, hl, lh, -⟩ := rep.sources r hr
    exact absurd (lh.trans jh.symm) (findLoan_none.1 none l hl)
  · rw [rowFor_holder] at jh
    cases e : findLoan L.loans r'.holder with
    | none =>
        rw [rowFor_fresh e] at hp
        exact rep.permissions r hr r' hr' jh p hp
    | some l =>
        obtain ⟨lh, hl⟩ := findLoan_some e
        rw [rowFor_common ndL hl lh.symm] at hp
        exact join_loan_right_sound (rep_complete rep hr hr' jh)
          (rep.permissions r hr r' hr' jh)
          (fun b hb h phase => rep_live_activity rep hb phase) p hp

theorem validateJoin_parts {g : Context} {i : JoinInput} {c : JoinCertificate}
    (h : validateJoin g i c = true) :
    i.site = c.site ∧ stateOK g i.left = true ∧ stateOK g i.right = true ∧
    compatible i.left i.right = true ∧ stateOK g c.candidate = true ∧
    c.candidate = joinState i.left i.right := by
  simp only [validateJoin, Bool.and_eq_true, eqb_iff] at h
  exact ⟨h.1.1.1.1.1, h.1.1.1.1.2, h.1.1.1.2, h.1.1.2, h.1.2, h.2⟩

/-- Main result: an accepted certificate represents every unchanged concrete
    ghost state represented by either predecessor. -/
theorem join_certificate_sound : JoinCertificateSound := by
  intro g w i c valid s rep
  obtain ⟨-, okL, okR, compat, okC, eq⟩ := validateJoin_parts valid
  rw [eq] at okC ⊢
  rcases rep with rep | rep
  · exact join_preserves_left okR compat okC rep
  · exact join_preserves_right okL compat okC rep

theorem parent_exemption_sound : ParentExemptionSound := by
  intro g w a s rep r hr l hl lh p hp source cov cell actual den b hb key
  exact rep.permissions r hr l hl lh p hp cell actual (covers_permit_cell cov den) b hb key

theorem incoming_restrictions_preserved : IncomingRestrictionsPreserved := by
  intro g w i c valid
  obtain ⟨-, okL, okR, compat, -, eq⟩ := validateJoin_parts valid
  have le := join_restrictions_le okL okR compat
  rw [eq]
  refine ⟨le.1, le.2, fun s rep => ?_⟩
  rw [← eq]
  exact (join_certificate_sound g w i c valid s rep).restrictions

end Vva.AncestryJoin
