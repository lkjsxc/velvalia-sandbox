import SplitPartitions

namespace SplitPartitions.Controls

def root : Footprint := bounded 3

def first : Event := ⟨7, 0, flatSplit (0 : Fin 3) 1 (by decide)⟩
def again : Event := ⟨7, 1, flatSplit (1 : Fin 3) 0 (by decide)⟩
def other : Event := ⟨8, 0, flatSplit (0 : Fin 3) 2 (by decide)⟩
def low (e : Event) : Edge := ⟨e, false⟩
def high (e : Event) : Edge := ⟨e, true⟩

theorem empty_fresh (site : Nat) : Fresh [] site := by
  intro e he
  obtain ⟨p, hp, _⟩ := he
  simp at hp

theorem different_site_fresh (a b : Event) (h : a.site ≠ b.site) :
    Fresh (mint [] [] a) b.site := by
  intro e he
  rcases mint_occurs (Or.inl rfl) he with ho | hnew
  · obtain ⟨p, hp, _⟩ := ho
    simp at hp
  · simpa [hnew] using h

theorem first_live (guarded : Bool) : Reachable root guarded (mint [] [] first) :=
  .execute first .empty (Or.inl rfl) (fun _ h => h) (fun _ => empty_fresh _)

-- Larger element regions are allowed by the abstract model. They are useful
-- for testing genuine nested paths and changes of a site's input layout.
-- This is not a claim that the current flat slice operation returns intervals.
def cutSplit (input : Footprint) (cut : Nat) : Split :=
  ⟨input, fun c => input c ∧ c < cut, fun c => input c ∧ cut ≤ c,
    fun _ h => h.1, fun _ h => h.1,
    fun _ h₁ h₂ => Nat.not_lt_of_ge h₂.2 h₁.2⟩

def group : Event := ⟨10, 0, cutSplit root 2⟩
def nested : Event := ⟨11, 0, flatSplit (0 : Fin 2) 1 (by decide)⟩
def nestedLive : Live := mint (mint [] [] group) [low group] nested

theorem nested_live : Reachable root true nestedLive := by
  apply Reachable.execute nested
  · exact .execute group .empty (Or.inl rfl) (fun _ h => h) (fun _ => empty_fresh _)
  · exact Or.inr (by simp [mint, low])
  · intro c hc
    change c < 2 at hc
    change c < 3 ∧ (c < 3 ∧ c < 2)
    exact ⟨Nat.lt_trans hc (by decide), Nat.lt_trans hc (by decide), hc⟩
  · intro _
    exact different_site_fresh group nested (by decide)

-- Genuine nonempty ancestor prefix: both denote cell 0.
theorem prefix_counterexample :
    Reachable root true nestedLive ∧
    [low group] ∈ nestedLive ∧ [low group, low nested] ∈ nestedLive ∧
    disjoint_partitions (keys [low group]) (keys [low group, low nested]) = false ∧
    ¬ Separate (denote root [low group]) (denote root [low group, low nested]) := by
  refine ⟨nested_live, by simp [nestedLive, mint, low], by simp [nestedLive, mint, low],
    rfl, ?_⟩
  intro h
  exact h 0 (by change 0 < 3 ∧ (0 < 3 ∧ 0 < 2); decide)
    (by change (0 < 3 ∧ (0 < 3 ∧ 0 < 2)) ∧ 0 = 0; decide)

theorem empty_prefix_counterexample :
    disjoint_partitions [] (keys [low first]) = false ∧
    ¬ Separate (denote root []) (denote root [low first]) := by
  refine ⟨rfl, ?_⟩
  intro h
  exact h 0 (by change 0 < 3; decide) (by change 0 < 3 ∧ 0 = 0; decide)

theorem nested_siblings_positive :
    disjoint_partitions (keys [low group, low nested]) (keys [low group, high nested]) = true ∧
    Separate (denote root [low group, low nested]) (denote root [low group, high nested]) := by
  refine ⟨rfl, reachable_sound nested_live ?_ ?_ rfl⟩ <;> simp [nestedLive, mint, low, high]

-- Distinct sites are not disjointness evidence: each successful selection
-- may include cell 0. This is an overapproximation before exclusive-access
-- checking, not a claim that the production checker admits both loans.
theorem unrelated_counterexample :
    disjoint_partitions (keys [low first]) (keys [low other]) = false ∧
    ¬ Separate (denote root [low first]) (denote root [low other]) := by
  refine ⟨rfl, ?_⟩
  intro h
  exact h 0 (by change 0 < 3 ∧ 0 = 0; decide)
    (by change 0 < 3 ∧ 0 = 0; decide)

-- Even a later same-site mismatch is irrelevant after unrelated sites differ.
theorem unrelated_first_mismatch :
    disjoint_partitions [(4, 0), (5, 0)] [(6, 0), (5, 1)] = false := rfl

def old : Live := mint [] [] first
def reused : Live := mint old [] again

-- A real pair of flat, distinct, in-bounds selections with reversed order.
-- With the guard removed, the old left and new right share logical cell 0,
-- yet the checker keys say that they are opposite sides of one split.
theorem flat_reuse_counterexample :
    Reachable root false reused ∧
    [low first] ∈ reused ∧ [low again] ∈ reused ∧ [high again] ∈ reused ∧
    ¬ Fresh old again.site ∧
    keys [low first] = keys [low again] ∧
    denote root [low first] ≠ denote root [low again] ∧
    disjoint_partitions (keys [low first]) (keys [high again]) = true ∧
    ¬ Separate (denote root [low first]) (denote root [high again]) := by
  refine ⟨?_, by simp [reused, old, mint, low], by simp [reused, old, mint, low],
    by simp [reused, mint, high], ?_, rfl, ?_, rfl, ?_⟩
  · exact .execute again (first_live false) (Or.inl rfl) (fun _ h => h)
      (fun h => Bool.noConfusion h)
  · intro h
    exact h (low first) ⟨[low first], by simp [old, mint, low], by simp⟩ rfl
  · intro h
    have hc : denote root [low first] 0 := by change 0 < 3 ∧ 0 = 0; decide
    have hd : denote root [low again] 0 := h ▸ hc
    change 0 < 3 ∧ 0 = 1 at hd
    exact (by decide : ¬ (0 = 1)) hd.2
  · intro h
    exact h 0 (by change 0 < 3 ∧ 0 = 0; decide)
      (by change 0 < 3 ∧ 0 = 0; decide)

theorem flat_reuse_rejected : ¬ Reachable root true reused := by
  intro hr
  obtain ⟨_, ha, _, hb, _, _, _, hd, hov⟩ := flat_reuse_counterexample
  exact hov (reachable_sound hr ha hb hd)

-- Different singleton footprints cannot intersect. The actual flat mutation
-- therefore has same-key ambiguity and a false *opposite*-key certificate,
-- rather than different overlapping same-side singletons.
theorem singleton_overlap_eq {i j : Nat}
    (h : ¬ Separate (singleton i) (singleton j)) :
    singleton i = singleton j := by
  by_cases he : i = j
  · rw [he]
  · exact False.elim (h (fun _ a b => he (a.symm.trans b)))

def narrow : Event := ⟨12, 0, cutSplit root 1⟩
def wide : Event := ⟨12, 1, cutSplit root 2⟩
def regionReuse : Live := mint (mint [] [] narrow) [] wide

-- For the general region model, identical complete static paths may denote
-- different AND overlapping sets: {0} versus {0,1}. Each individual
-- split still has disjoint children; only freshness was removed.
theorem region_reuse_counterexample :
    Reachable root false regionReuse ∧
    [low narrow] ∈ regionReuse ∧ [low wide] ∈ regionReuse ∧
    keys [low narrow] = keys [low wide] ∧
    denote root [low narrow] ≠ denote root [low wide] ∧
    ¬ Separate (denote root [low narrow]) (denote root [low wide]) := by
  refine ⟨?_, by simp [regionReuse, mint, low], by simp [regionReuse, mint, low],
    rfl, ?_, ?_⟩
  · exact .execute wide
      (.execute narrow .empty (Or.inl rfl) (fun _ h => h) (fun h => Bool.noConfusion h))
      (Or.inl rfl) (fun _ h => h) (fun h => Bool.noConfusion h)
  · intro h
    have hc : denote root [low wide] 1 := by change 1 < 3 ∧ (1 < 3 ∧ 1 < 2); decide
    have hd : denote root [low narrow] 1 := h.symm ▸ hc
    change 1 < 3 ∧ (1 < 3 ∧ 1 < 1) at hd
    exact (by decide : ¬ (1 < 1)) hd.2.2
  · intro h
    exact h 0 (by change 0 < 3 ∧ (0 < 3 ∧ 0 < 1); decide)
      (by change 0 < 3 ∧ (0 < 3 ∧ 0 < 2); decide)

theorem region_reuse_rejected : ¬ Reachable root true regionReuse := by
  intro hr
  obtain ⟨_, ha, hb, hk, hne, _⟩ := region_reuse_counterexample
  exact hne (unique_live_prefix (a := []) (b := []) (c := []) (d := [])
    hr ha hb (by simpa only [keys, List.map_cons, List.map_nil, List.cons.injEq, and_true] using hk))

-- Dropping the direct descriptor but retaining a descendant/effect does
-- not make the earlier site fresh.
theorem descendant_blocks_reuse :
    Reachable root true [[low group, low nested]] ∧
    ¬ Fresh [[low group, low nested]] group.site := by
  refine ⟨.retain nested_live ?_, ?_⟩
  · intro p hp
    have he := List.mem_singleton.mp hp
    subst p
    exact Or.inr (by simp [nestedLive, mint, low])
  · intro h
    exact h (low group) ⟨[low group, low nested], by simp, by simp⟩ rfl

theorem reuse_after_retirement :
    Reachable root true (mint [] [] again) :=
  .execute again (.retain (first_live true) (by simp)) (Or.inl rfl)
    (fun _ h => h) (fun _ => empty_fresh _)

end SplitPartitions.Controls
