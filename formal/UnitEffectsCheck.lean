import UnitEffects

/-! Reflection over finite tables. Check a conservative assignment directly,
including recursive components. No fixed-point iteration or leastness premise. -/
namespace Vva.UnitEffects

def meets (g : Graph) (a : Assignment) (ref : Id)
    (test : Summary → Prop) [DecidablePred test] : Bool :=
  (summaryAt g a ref).any fun s => decide (test s)

private def checkNode (g : Graph) (a : Assignment) (n : Node) : Bool :=
  decide ((n.key, n.key) ∈ g.aliases) &&
  (n.references.all fun e => meets g a e.2 (fun s => s.kind = e.1)) &&
  (rowAt a n.key).any fun r =>
    decide (n.Legal r) && decide (ImportExact n r) &&
    decide (Included n.charges r) &&
    decide (∀ c ∈ n.declared, Included (host r) c) &&
    n.edges.all fun e => meets g a e.2 (fun s => Included s.effects r)

private def checkWitness (g : Graph) (a : Assignment) (w : Witness) : Bool :=
  decide w.origin.1.WellFormed && decide w.construction.Legal &&
  w.entries.all fun b => meets g a b.2 fun s =>
    s.kind = b.1.targetKind ∧ Included (host s.effects) b.1.allowed

private def checkPublication (g : Graph) (a : Assignment) (p : Publication) : Bool :=
  decide (p.slot.WellFormed ∧ p.root.scope = p.slot.owner ∧ p.claim.WellFormed) &&
    meets g a p.root (fun s => s = p.claim.summary)

def checkEffects (g : Graph) (a : Assignment) : Bool :=
  decide (UniqueKeys g a) &&
  g.nodes.all (checkNode g a) &&
  (a.all fun e => (g.node e.1).isSome) &&
  (g.aliases.all fun x =>
    decide x.1.WellFormed && meets g a x.1 (fun s => s.kind = x.1.kind)) &&
  g.witnesses.all (checkWitness g a) &&
  g.publications.all (checkPublication g a)

variable {g : Graph} {a : Assignment} {k i : Id} {n : Node} {r : Row} {s : Summary}

theorem any_some {α : Type} {x : Option α} {p : α → Bool} (h : x.any p = true) :
    ∃ z, x = some z ∧ p z = true := by
  cases x with
  | none => contradiction
  | some z => exact ⟨z, rfl, h⟩

theorem node_found (h : g.node k = some n) : n ∈ g.nodes ∧ n.key = k := by
  unfold Graph.node at h
  have found := List.find?_some h
  exact ⟨List.mem_of_find?_eq_some h, of_decide_eq_true found⟩

private theorem pair_found {α : Type} {xs : List (Id × α)} {x : α}
    (h : (xs.find? fun e => decide (e.1 = k)).map Prod.snd = some x) :
    (k, x) ∈ xs := by
  cases he : xs.find? (fun e => decide (e.1 = k)) with
  | none => rw [he] at h; contradiction
  | some e =>
    rw [he] at h
    have test := List.find?_some he
    have hk : e.1 = k := of_decide_eq_true test
    have hx : e.2 = x := Option.some.inj h
    rw [← hk, ← hx]
    exact List.mem_of_find?_eq_some he

theorem row_found (h : rowAt a k = some r) : (k, r) ∈ a := pair_found h

theorem resolve_found (h : g.resolve i = some k) : (i, k) ∈ g.aliases := pair_found h

theorem summary_found (h : summaryAt g a i = some s) : Provides g a i s := by
  cases hk : g.resolve i with
  | none => simp [summaryAt, hk] at h
  | some k =>
    cases hn : g.node k with
    | none => simp [summaryAt, hk, hn] at h
    | some node =>
      cases hr : rowAt a k with
      | none => simp [summaryAt, hk, hn, hr] at h
      | some row =>
        have key := (node_found hn).2
        refine ⟨node, row, ⟨(node_found hn).1, ?_⟩, ?_, ?_⟩
        · rw [key]; exact resolve_found hk
        · rw [key]; exact row_found hr
        · simpa [summaryAt, hk, hn, hr] using h

theorem meets_sound {p : Summary → Prop} [DecidablePred p] (h : meets g a i p = true) :
    Requires g a i p := by
  obtain ⟨s, hs, hp⟩ := any_some h
  exact ⟨s, summary_found hs, of_decide_eq_true hp⟩

private theorem project_included (f : Row → Row) (sub : ∀ x, Included (f x) x)
    (g : Graph) (a : Assignment) (n : Node) (r : Row) (imp : ImportExact n r)
    (direct : Included n.charges r)
    (edges : ∀ e ∈ n.edges, meets g a e.2 (fun t => Included t.effects r) = true) :
    Charged f g a n r := by
  refine ⟨imp, fun op h => direct op (sub _ op h), ?_⟩
  intro e he
  obtain ⟨t, ht, h⟩ := meets_sound (edges e he)
  exact ⟨t, ht, fun op ho => h op (sub _ op ho)⟩

private theorem node_sound (h : checkNode g a n = true) :
    (n.key, n.key) ∈ g.aliases ∧ ReferenceValid g a n ∧
    ∃ row, (n.key, row) ∈ a ∧ n.Legal row ∧ Charged host g a n row ∧
      Charged nonhost g a n row ∧ ∀ c ∈ n.declared, Included (host row) c := by
  simp only [checkNode, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  obtain ⟨⟨self, refs⟩, row⟩ := h
  obtain ⟨r, found, checks⟩ := any_some row
  simp only [Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at checks
  obtain ⟨⟨⟨⟨legal, imp⟩, direct⟩, ceiling⟩, edges⟩ := checks
  refine ⟨self, fun e he => meets_sound (refs e he), r, row_found found, legal, ?_, ?_, ceiling⟩
  · exact project_included host (fun _ _ h => (List.mem_filter.mp h).1) g a n r imp direct edges
  · exact project_included nonhost (fun _ _ h => (List.mem_filter.mp h).1) g a n r imp direct edges

private theorem witness_sound {w : Witness} (h : checkWitness g a w = true) :
    WitnessValid g a w ∧ ∀ b ∈ w.entries,
      Requires g a b.2 (fun t => Included (host t.effects) b.1.allowed) := by
  simp only [checkWitness, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  refine ⟨⟨h.1.1, h.1.2, ?_⟩, ?_⟩
  · intro b hb
    obtain ⟨t, ht, hp⟩ := meets_sound (h.2 b hb)
    exact ⟨t, ht, hp.1⟩
  · intro b hb
    obtain ⟨t, ht, hp⟩ := meets_sound (h.2 b hb)
    exact ⟨t, ht, hp.2⟩

/-- Acceptance proves shape, host closure and exposed metadata consistency.
No well-formedness of the supplied graph or assignment is assumed. -/
theorem check_effects_sound (h : checkEffects g a = true) : Valid g a := by
  simp only [checkEffects, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  obtain ⟨⟨⟨⟨⟨keys, nodes⟩, rows⟩, aliases⟩, witnesses⟩, pubs⟩ := h
  refine ⟨⟨keys, ?_, ?_, ?_, ?_, ?_⟩, ⟨?_, ?_⟩, ?_⟩
  · intro node hn
    obtain ⟨self, refs, row, hr, legal, _⟩ := node_sound (nodes node hn)
    exact ⟨self, refs, row, hr, legal⟩
  · intro e he
    obtain ⟨node, hn⟩ := Option.isSome_iff_exists.mp (rows e he)
    exact ⟨node, node_found hn⟩
  · intro x hx
    exact ⟨(aliases x hx).1, meets_sound (aliases x hx).2⟩
  · exact fun w hw => (witness_sound (witnesses w hw)).1
  · intro p hp
    have h := pubs p hp
    simp only [checkPublication, Bool.and_eq_true, decide_eq_true_eq] at h
    obtain ⟨t, ht, eq⟩ := meets_sound h.2
    exact ⟨h.1.1, h.1.2.1, h.1.2.2, eq ▸ ht⟩
  · intro node hn
    obtain ⟨_, _, row, hr, _, closed, _, bound⟩ := node_sound (nodes node hn)
    exact ⟨row, hr, closed, bound⟩
  · exact fun w hw => (witness_sound (witnesses w hw)).2
  · intro node hn
    obtain ⟨_, _, row, hr, _, _, meta, _⟩ := node_sound (nodes node hn)
    exact ⟨row, hr, meta⟩

/-! Lookup determinacy is needed when a trace picks its own target independently
of the witness used to prove a local containment obligation. -/

theorem unique_key {α β : Type} {f : α → β} {xs : List α} {x y : α}
    (unique : (xs.map f).Nodup) (hx : x ∈ xs) (hy : y ∈ xs) (same : f x = f y) : x = y := by
  induction xs with
  | nil => contradiction
  | cons z zs ih =>
    rw [List.map_cons, List.nodup_cons] at unique
    rcases List.mem_cons.mp hx with xe | xm <;> rcases List.mem_cons.mp hy with ye | ym
    · exact xe.trans ye.symm
    · exact False.elim (unique.1 (List.mem_map.mpr ⟨y, ym, same.symm.trans (congrArg f xe)⟩))
    · exact False.elim (unique.1 (List.mem_map.mpr ⟨x, xm, same.trans (congrArg f ye)⟩))
    · exact ih unique.2 xm ym

private theorem find_key {α : Type} {xs : List α} {f : α → Id} {x : α}
    (unique : (xs.map f).Nodup) (member : x ∈ xs) :
    (xs.find? fun y => decide (f y = f x)) = some x := by
  have found : (xs.find? fun y => decide (f y = f x)).isSome = true :=
    List.find?_isSome.mpr ⟨x, member, decide_eq_true rfl⟩
  obtain ⟨y, hy⟩ := Option.isSome_iff_exists.mp found
  have test := List.find?_some hy
  have same := unique_key unique (List.mem_of_find?_eq_some hy) member
    (of_decide_eq_true test)
  exact hy.trans (congrArg some same)

/-- In a valid shape the relational summary used for preservation is precisely
what the executable lookup returns, including through a redirected alias. -/
theorem ShapeValid.summary_at (shape : ShapeValid g a) :
    summaryAt g a i = some s ↔ Provides g a i s := by
  refine ⟨summary_found, ?_⟩
  rintro ⟨node, row, ⟨member, alias⟩, hr, eq⟩
  have halias : g.resolve i = some node.key :=
    congrArg (Option.map Prod.snd) (find_key shape.unique.2.2.1 alias)
  have hnode : g.node node.key = some node := find_key shape.unique.1 member
  have hrow : rowAt a node.key = some row :=
    congrArg (Option.map Prod.snd) (find_key shape.unique.2.1 hr)
  simp [summaryAt, halias, hnode, hrow, eq]

theorem ShapeValid.row_unique {r' : Row} (shape : ShapeValid g a)
    (h : (k, r) ∈ a) (h' : (k, r') ∈ a) : r = r' :=
  (Prod.mk.inj (unique_key shape.unique.2.1 h h' rfl)).2

theorem ShapeValid.target_unique {m : Node} (shape : ShapeValid g a)
    (x : Resolves g k n) (y : Resolves g k m) : n = m := by
  have eq := unique_key shape.unique.2.2.1 x.2 y.2 rfl
  exact unique_key shape.unique.1 x.1 y.1 (Prod.mk.inj eq).2

/-! Conversely, the proof of preservation suffices to know that a subsequent
independent check would succeed. Linking does not need to run that check. -/

private theorem meets_complete {p : Summary → Prop} [DecidablePred p]
    (shape : ShapeValid g a) (req : Requires g a i p) :
    meets g a i p = true := by
  obtain ⟨t, ht, hp⟩ := req
  unfold meets
  rw [shape.summary_at.mpr ht]
  exact decide_eq_true hp

private theorem same_target {p q : Summary → Prop} (shape : ShapeValid g a)
    (left : Requires g a i p) (right : Requires g a i q) :
    Requires g a i (fun t => p t ∧ q t) := by
  obtain ⟨t, ht, hp⟩ := left
  obtain ⟨u, hu, hq⟩ := right
  have eq := Option.some.inj ((shape.summary_at.mpr ht).symm.trans (shape.summary_at.mpr hu))
  subst u
  exact ⟨t, ht, hp, hq⟩

private theorem from_projections {x : Row}
    (h : Included (host x) r) (m : Included (nonhost x) r) : Included x r := by
  intro op hop
  cases tag : op.host with
  | true => exact h op (List.mem_filter.mpr ⟨hop, tag⟩)
  | false => exact m op (List.mem_filter.mpr ⟨hop, by simp [tag]⟩)

theorem Valid.checked (v : Valid g a) : checkEffects g a = true := by
  simp only [checkEffects, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq]
  refine ⟨⟨⟨⟨⟨v.shape.unique, ?_⟩, ?_⟩, ?_⟩, ?_⟩, ?_⟩
  · intro node hn
    obtain ⟨self, refs, raw, hr, legal⟩ := v.shape.nodes node hn
    obtain ⟨r₁, h₁, hosts, ceiling⟩ := v.closed.nodes node hn
    obtain ⟨r₂, h₂, metaFacts⟩ := v.metadata node hn
    have eq₁ := v.shape.row_unique h₁ hr
    have eq₂ := v.shape.row_unique h₂ hr
    subst r₁ r₂
    have row : rowAt a node.key = some raw :=
      congrArg (Option.map Prod.snd) (find_key v.shape.unique.2.1 hr)
    simp only [checkNode, row, Option.any_some, Bool.and_eq_true, List.all_eq_true,
      decide_eq_true_eq]
    refine ⟨⟨self, fun e he => meets_complete v.shape (refs e he)⟩,
      ⟨⟨⟨⟨legal, hosts.1⟩, from_projections hosts.2.1 metaFacts.2.1⟩, ceiling⟩, ?_⟩⟩
    intro e he
    obtain ⟨t, ht, h, m⟩ := same_target v.shape (hosts.2.2 e he) (metaFacts.2.2 e he)
    exact meets_complete v.shape ⟨t, ht, from_projections h m⟩
  · intro e he
    obtain ⟨node, member, key⟩ := v.shape.rows e he
    rw [← key]
    exact Option.isSome_iff_exists.mpr ⟨node, find_key v.shape.unique.1 member⟩
  · intro e he
    exact ⟨(v.shape.aliases e he).1, meets_complete v.shape (v.shape.aliases e he).2⟩
  · intro w hw
    obtain ⟨origin, legal, refs⟩ := v.shape.witnesses w hw
    simp only [checkWitness, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq]
    exact ⟨⟨origin, legal⟩, fun b hb => meets_complete v.shape
      (same_target v.shape (refs b hb) (v.closed.witnesses w hw b hb))⟩
  · intro p hp
    obtain ⟨slot, owner, claim, provides⟩ := v.shape.publications p hp
    simp only [checkPublication, Bool.and_eq_true, decide_eq_true_eq]
    exact ⟨⟨slot, owner, claim⟩, meets_complete v.shape ⟨p.claim.summary, provides, rfl⟩⟩

theorem Requires.at_target {p : Summary → Prop} (req : Requires g a k p)
    (shape : ShapeValid g a) (hit : Resolves g k n) :
    ∃ row, (n.key, row) ∈ a ∧ p (n.summary row) := by
  obtain ⟨t, ⟨m, row, resolved, hr, eq⟩, hp⟩ := req
  have same := shape.target_unique resolved hit
  subst m
  exact ⟨row, hr, eq.symm ▸ hp⟩

private theorem mem_insert {op x : Operation} {xs : Row} :
    op ∈ insertOp x xs ↔ op = x ∨ op ∈ xs := by
  induction xs with
  | nil => simp [insertOp]
  | cons y ys ih =>
    by_cases eq : x = y
    · subst x
      simp [insertOp]
    · by_cases lt : x.name < y.name
      · simp [insertOp, eq, lt]
      · simp only [insertOp, if_neg eq, if_neg lt, List.mem_cons, ih]
        exact or_left_comm

theorem mem_join {op : Operation} {x y : Row} : op ∈ join x y ↔ op ∈ x ∨ op ∈ y := by
  induction x with
  | nil => simp [join]
  | cons a rest ih => simp only [join, mem_insert, ih, List.mem_cons, or_assoc]

theorem mem_top (op : Operation) : op ∈ top := by
  unfold top
  rw [mem_join, mem_join]
  cases op with
  | hostOp name h => exact Or.inl (List.mem_map.mpr ⟨⟨name, h⟩, List.mem_attach _ _, rfl⟩)
  | computation name h =>
    exact Or.inr (Or.inl (List.mem_map.mpr ⟨⟨name, h⟩, List.mem_attach _ _, rfl⟩))
  | close name h =>
    exact Or.inr (Or.inr (List.mem_map.mpr ⟨⟨name, h⟩, List.mem_attach _ _, rfl⟩))

theorem host_ceiling {op : Operation} {c : Row} (bound : HostRow c) :
    op ∈ host (effective (some c) r) ↔ op ∈ c := by
  constructor
  · intro h
    obtain ⟨mem, tag⟩ := List.mem_filter.mp h
    rcases mem_join.mp mem with hc | pure
    · exact hc
    · have impossible := (List.mem_filter.mp pure).2
      simp [tag] at impossible
  · intro h
    exact List.mem_filter.mpr ⟨mem_join.mpr (Or.inl h), bound.2 op h⟩

theorem nonhost_ceiling {op : Operation} {c : Row} (bound : HostRow c) :
    op ∈ nonhost (effective (some c) r) ↔ op ∈ nonhost r := by
  constructor
  · intro h
    obtain ⟨mem, tag⟩ := List.mem_filter.mp h
    rcases mem_join.mp mem with hc | pure
    · simp [bound.2 op hc] at tag
    · exact pure
  · intro h
    exact List.mem_filter.mpr ⟨mem_join.mpr (Or.inr h), (List.mem_filter.mp h).2⟩

private theorem charge_at (shape : ShapeValid g a) (closed : HostEffectClosed g a)
    (present : n ∈ g.nodes) (hr : (n.key, r) ∈ a) :
    Charged host g a n r ∧ Included (host r) (host (n.summary r).effects) := by
  obtain ⟨row, found, charged, bound⟩ := closed.nodes n present
  have same := shape.row_unique found hr
  subst row
  refine ⟨charged, ?_⟩
  change Included (host r) (host (effective n.declared r))
  cases hd : n.declared with
  | none => exact fun _ h => h
  | some c =>
    intro op hop
    have hc := bound c (Option.mem_def.mpr hd) op hop
    exact List.mem_filter.mpr ⟨mem_join.mpr (Or.inl hc), (List.mem_filter.mp hop).2⟩

private theorem charged_op {op : Operation} {row : Row}
    (facts : Charged host g a n row ∧ Included (host row) (host (n.summary row).effects))
    (mem : op ∈ n.charges) (tag : op.host = true) :
    op ∈ host (n.summary row).effects :=
  facts.2 op (List.mem_filter.mpr ⟨facts.1.2.1 op (List.mem_filter.mpr ⟨mem, tag⟩), tag⟩)

private theorem promised_charge {op : Operation} {p : Promise}
    (use : p ∈ n.promises) (mem : op ∈ p.allowed) : op ∈ n.charges :=
  List.mem_append.mpr (Or.inr (List.mem_flatMap.mpr ⟨p, use, mem⟩))

theorem Trace.present {boundary : Bool} {es : Row} (t : Trace g boundary n es) :
    n ∈ g.nodes := by
  induction t with
  | append _ _ left _ => exact left
  | _ => assumption

/-- Every finite prefix is bounded, including dispatch across a newly combined
witness inventory. The induction is on trace evidence, never the call graph. -/
theorem walk_effects_bounded {boundary : Bool} {es : Row}
    (shape : ShapeValid g a) (closed : HostEffectClosed g a)
    (walk : Trace g boundary n es) (hr : (n.key, r) ∈ a) :
    Included es (host (n.summary r).effects) := by
  induction walk generalizing r with
  | nil _ => intro op h; contradiction
  | emit present source tag =>
    intro op hop
    rw [List.mem_singleton.mp hop]
    exact charged_op (charge_at shape closed present hr)
      (List.mem_append.mpr (Or.inl (List.mem_append.mpr (Or.inl source)))) tag
  | observed _ present source tag =>
    intro op hop
    rw [List.mem_singleton.mp hop]
    exact charged_op (charge_at shape closed present hr)
      (List.mem_append.mpr (Or.inl (List.mem_append.mpr (Or.inr source)))) tag
  | append _ _ left right =>
    intro op hop
    exact (List.mem_append.mp hop).elim (left hr op) (right hr op)
  | descend present edge target _ ih =>
    have facts := charge_at shape closed present hr
    obtain ⟨row, found, inherited⟩ := (facts.1.2.2 _ edge).at_target shape target
    intro op hop
    have child := ih found op hop
    exact facts.2 op (List.mem_filter.mpr ⟨inherited op child, (List.mem_filter.mp child).2⟩)
  | dispatch present use registered selected target _ ih =>
    have req := closed.witnesses _ registered _ selected
    obtain ⟨row, found, permitted⟩ := req.at_target shape target
    intro op hop
    have child := ih found op hop
    exact charged_op (charge_at shape closed present hr)
      (promised_charge use (permitted op child)) (List.mem_filter.mp child).2
  | promised _ present use source tag =>
    intro op hop
    rw [List.mem_singleton.mp hop]
    exact charged_op (charge_at shape closed present hr) (promised_charge use source) tag
  | imported _ present leaf source tag =>
    intro op hop
    rw [List.mem_singleton.mp hop]
    have facts := charge_at shape closed present hr
    rw [(facts.1.1 _ (Option.mem_def.mpr leaf)).2]
    exact List.mem_filter.mpr ⟨source, tag⟩

theorem declared_ceiling_preserved {boundary : Bool} {es c : Row}
    (accepted : checkEffects g a = true) (decl : n.declared = some c)
    (walk : Trace g boundary n es) : Included es c := by
  have v := check_effects_sound accepted
  obtain ⟨r, hr, legal⟩ := (v.shape.nodes n walk.present).2.2
  have bound := legal.2.2.2.1 c (Option.mem_def.mpr decl)
  intro op hop
  have h := walk_effects_bounded v.shape v.closed walk hr op hop
  change op ∈ host (effective n.declared r) at h
  rw [decl] at h
  exact (host_ceiling bound).mp h

end Vva.UnitEffects
