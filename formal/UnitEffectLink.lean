import UnitEffects
import UnitEffectsCheck

/-!
Exact unit composition. The finite aliases are the interpretation of all scoped
references. Consequently a redirect reaches direct calls, opaque and ordinary
destructors, constructions and publications at once. A provider keeps its raw row.
Only the summary, including its full exported row, must equal the import contract.
-/
namespace Vva.UnitEffects

structure Package where
  graph : Graph
  rows : Assignment

abbrev Package.Valid (x : Package) := UnitEffects.Valid x.graph x.rows

def Preserves (x y : Package) : Prop :=
  ∀ ref s, Provides x.graph x.rows ref s → Provides y.graph y.rows ref s

variable {x y z : Package}

private theorem Preserves.requires (h : Preserves x y) {ref : Id} {p : Summary → Prop}
    (req : Requires x.graph x.rows ref p) : Requires y.graph y.rows ref p := by
  obtain ⟨s, hs, hp⟩ := req
  exact ⟨s, h ref s hs, hp⟩

private theorem Preserves.charged (h : Preserves x y) {project : Row → Row} {n : Node} {r : Row}
    (facts : Charged project x.graph x.rows n r) : Charged project y.graph y.rows n r :=
  ⟨facts.1, facts.2.1, fun e he => h.requires (facts.2.2 e he)⟩

/-- Each obligation has a checked source, possibly different for each entry.
Full summaries transport its dependencies even when target bodies have changed. -/
private def Origin (y : Package) (p : Package → Prop) : Prop :=
  ∃ x, x.Valid ∧ Preserves x y ∧ p x

private theorem assemble
    (keys : UniqueKeys y.graph y.rows)
    (nodes : ∀ n ∈ y.graph.nodes, (n.key, n.key) ∈ y.graph.aliases ∧
      Origin y fun x => n ∈ x.graph.nodes ∧ ∀ r, (n.key, r) ∈ x.rows → (n.key, r) ∈ y.rows)
    (rows : ∀ e ∈ y.rows, ∃ n ∈ y.graph.nodes, n.key = e.1)
    (aliases : ∀ e ∈ y.graph.aliases, Origin y fun x => ∃ k, (e.1, k) ∈ x.graph.aliases)
    (witnesses : ∀ w ∈ y.graph.witnesses, Origin y fun x => w ∈ x.graph.witnesses)
    (pubs : ∀ p ∈ y.graph.publications, Origin y fun x => p ∈ x.graph.publications) :
    y.Valid := by
  refine ⟨⟨keys, ?_, rows, ?_, ?_, ?_⟩, ⟨?_, ?_⟩, ?_⟩
  · intro n hn
    obtain ⟨self, src, v, keep, member, liftRow⟩ := nodes n hn
    obtain ⟨_, refs, r, hr, legal⟩ := v.shape.nodes n member
    exact ⟨self, fun e he => keep.requires (refs e he), r, liftRow r hr, legal⟩
  · intro e he
    obtain ⟨src, v, keep, k, old⟩ := aliases e he
    have h := v.shape.aliases (e.1, k) old
    exact ⟨h.1, keep.requires h.2⟩
  · intro w hw
    obtain ⟨src, v, keep, member⟩ := witnesses w hw
    have h := v.shape.witnesses w member
    exact ⟨h.1, h.2.1, fun b hb => keep.requires (h.2.2 b hb)⟩
  · intro p hp
    obtain ⟨src, v, keep, member⟩ := pubs p hp
    have h := v.shape.publications p member
    exact ⟨h.1, h.2.1, h.2.2.1, keep _ _ h.2.2.2⟩
  · intro n hn
    obtain ⟨_, src, v, keep, member, liftRow⟩ := nodes n hn
    obtain ⟨r, hr, charged, ceiling⟩ := v.closed.nodes n member
    exact ⟨r, liftRow r hr, keep.charged charged, ceiling⟩
  · intro w hw b hb
    obtain ⟨src, v, keep, member⟩ := witnesses w hw
    exact keep.requires (v.closed.witnesses w member b hb)
  · intro n hn
    obtain ⟨_, src, v, keep, member, liftRow⟩ := nodes n hn
    obtain ⟨r, hr, charged⟩ := v.metadata n member
    exact ⟨r, liftRow r hr, keep.charged charged⟩

structure EffectUnit where
  key : UnitKey
  rank : Nat
  dependencies : List UnitKey
  nodes : List Node
  rows : Assignment
  witnesses : List Witness
  publications : List Publication

/-- Unit inputs have only the identity interpretation of their own keys.
There is no opportunity to supply a prelinked alias or borrow another unit's row. -/
def EffectUnit.pack (u : EffectUnit) : Package :=
  ⟨initial u.nodes u.witnesses u.publications, u.rows⟩

abbrev EffectUnit.Scoped (u : EffectUnit) :=
  u.key.WellFormed ∧ (∀ n ∈ u.nodes, n.key.scope = u.key) ∧
  (∀ w ∈ u.witnesses, w.origin.1 = u.key) ∧
  (∀ p ∈ u.publications, p.slot.owner = u.key)

def checkUnit (u : EffectUnit) : Bool :=
  decide u.Scoped && checkEffects u.pack.graph u.rows

def combine (us : List EffectUnit) : Package :=
  ⟨⟨us.flatMap EffectUnit.nodes, us.flatMap (fun u => u.pack.graph.aliases),
    us.flatMap EffectUnit.witnesses, us.flatMap EffectUnit.publications⟩,
    us.flatMap EffectUnit.rows⟩

/-- The union check compares keys alone. All semantic checks run on each unit
independently. Duplicate principals include two versions of one principal. -/
abbrev Disjoint (us : List EffectUnit) :=
  (us.map fun u => u.key.principal).Nodup ∧ UniqueKeys (combine us).graph (combine us).rows

variable {us : List EffectUnit} {u : EffectUnit}

private theorem unit_valid (checked : us.all checkUnit = true) (member : u ∈ us) :
    u.pack.Valid := by
  have h := List.all_eq_true.mp checked u member
  exact check_effects_sound ((Bool.and_eq_true _ _).mp h).2

private theorem in_union (member : u ∈ us) : Preserves u.pack (combine us) := by
  intro ref s provided
  obtain ⟨n, r, ⟨hn, alias⟩, hr, eq⟩ := provided
  exact ⟨n, r, ⟨List.mem_flatMap.mpr ⟨u, member, hn⟩, List.mem_flatMap.mpr ⟨u, member, alias⟩⟩,
    List.mem_flatMap.mpr ⟨u, member, hr⟩, eq⟩

/-- Disjoint union transports internal edges. Any new cross-unit dispatch must
match an exact promise and a construction already checked in its source unit. -/
theorem disjoint_union_closed (checked : us.all checkUnit = true) (disjoint : Disjoint us) :
    (combine us).Valid := by
  apply assemble disjoint.2
  · intro n hn
    obtain ⟨unit, hu, member⟩ := List.mem_flatMap.mp hn
    have v := unit_valid checked hu
    have self := (v.shape.nodes n member).1
    exact ⟨List.mem_flatMap.mpr ⟨unit, hu, self⟩, unit.pack, v, in_union hu, member,
      fun _ hr => List.mem_flatMap.mpr ⟨unit, hu, hr⟩⟩
  · intro e he
    obtain ⟨unit, hu, member⟩ := List.mem_flatMap.mp he
    obtain ⟨n, hn, key⟩ := (unit_valid checked hu).shape.rows e member
    exact ⟨n, List.mem_flatMap.mpr ⟨unit, hu, hn⟩, key⟩
  · intro e he
    obtain ⟨unit, hu, member⟩ := List.mem_flatMap.mp he
    exact ⟨unit.pack, unit_valid checked hu, in_union hu, e.2, member⟩
  · intro w hw
    obtain ⟨unit, hu, member⟩ := List.mem_flatMap.mp hw
    exact ⟨unit.pack, unit_valid checked hu, in_union hu, member⟩
  · intro p hp
    obtain ⟨unit, hu, member⟩ := List.mem_flatMap.mp hp
    exact ⟨unit.pack, unit_valid checked hu, in_union hu, member⟩

/-! One exact substitution on an already combined graph. -/

def Node.defined (n : Node) : Bool :=
  match n.body with
  | .defined .. => true
  | _ => false

private theorem defined_local {n : Node} (d : n.defined = true) : n.expected = none := by
  obtain ⟨key, body⟩ := n
  cases body <;> simp [Node.defined, Node.expected] at d ⊢

/-- A provider must be the original defining local function with a publication
of that exact contract. An import-only wrapper cannot be its own provider. -/
def Designated (x : Package) (c : Contract) : Prop :=
  (∃ n ∈ x.graph.nodes, n.key = c.binding.function ∧ n.defined = true ∧
    ∃ r, (n.key, r) ∈ x.rows ∧ n.summary r = c.summary) ∧
  ∃ p ∈ x.graph.publications, p.root = c.binding.function ∧
    p.slot.owner = c.binding.owner ∧ p.claim = c

def Matched (x : Package) (i p : Id) (c : Contract) : Prop :=
  i ≠ p ∧ p = c.binding.function ∧
  (∃ n ∈ x.graph.nodes, n.key = i ∧ n.expected = some c) ∧ Designated x c

def checkPair (x : Package) (i p : Id) : Bool :=
  decide (i ≠ p) &&
  (x.graph.node i).any fun n => n.expected.any fun c =>
    decide (p = c.binding.function) &&
    ((x.graph.node p).any fun provider =>
      provider.defined && (rowAt x.rows provider.key).any fun r =>
        decide (provider.summary r = c.summary)) &&
    x.graph.publications.any fun pub =>
      decide (pub.root = p ∧ pub.slot.owner = c.binding.owner ∧ pub.claim = c)

variable {i p : Id} {c : Contract}

private theorem pair_sound (checked : checkPair x i p = true) : ∃ c, Matched x i p c := by
  unfold checkPair at checked
  rw [Bool.and_eq_true, decide_eq_true_eq] at checked
  obtain ⟨n, hn, imp⟩ := any_some checked.2
  obtain ⟨contract, hc, obligations⟩ := any_some imp
  simp only [Bool.and_eq_true, decide_eq_true_eq, List.any_eq_true] at obligations
  obtain ⟨⟨key, provider⟩, pub, found, root, owner, claim⟩ := obligations
  obtain ⟨m, hm, body⟩ := any_some provider
  rw [Bool.and_eq_true] at body
  obtain ⟨r, hr, exactRow⟩ := any_some body.2
  exact ⟨contract, checked.1, key, ⟨n, (node_found hn).1, (node_found hn).2, hc⟩,
    ⟨m, (node_found hm).1, (node_found hm).2.trans key, body.1, r, row_found hr,
      of_decide_eq_true exactRow⟩, pub, found, root.trans key, owner, claim⟩

private def redirect (i p : Id) (e : Id × Id) : Id × Id :=
  (e.1, if e.2 = i then p else e.2)

private def removeImport (x : Package) (i p : Id) : Package :=
  ⟨{ x.graph with nodes := x.graph.nodes.filter (fun n => decide (n.key ≠ i))
                  aliases := x.graph.aliases.map (redirect i p) },
    x.rows.filter fun e => decide (e.1 ≠ i)⟩

def replaceImport (x : Package) (i p : Id) : Option Package :=
  if checkPair x i p then some (removeImport x i p) else none

private theorem alias_same {ref target : Id} (old : (ref, target) ∈ x.graph.aliases)
    (other : target ≠ i) : (ref, target) ∈ (removeImport x i p).graph.aliases :=
  List.mem_map.mpr ⟨(ref, target), old, by simp [redirect, other]⟩

private theorem alias_changed {ref : Id} (old : (ref, i) ∈ x.graph.aliases) :
    (ref, p) ∈ (removeImport x i p).graph.aliases :=
  List.mem_map.mpr ⟨(ref, i), old, by simp [redirect]⟩

private theorem keep_node {n : Node} (old : n ∈ x.graph.nodes) (other : n.key ≠ i) :
    n ∈ (removeImport x i p).graph.nodes :=
  List.mem_filter.mpr ⟨old, decide_eq_true other⟩

private theorem keep_row {k : Id} {r : Row} (old : (k, r) ∈ x.rows) (other : k ≠ i) :
    (k, r) ∈ (removeImport x i p).rows :=
  List.mem_filter.mpr ⟨old, decide_eq_true other⟩

private theorem original_import (valid : x.Valid) (matchPair : Matched x i p c) :
    Provides x.graph x.rows i c.summary := by
  obtain ⟨n, hn, eq, imp⟩ := matchPair.2.2.1
  obtain ⟨r, hr, facts, _⟩ := valid.closed.nodes n hn
  have self := (valid.shape.nodes n hn).1
  exact ⟨n, r, ⟨hn, eq ▸ self⟩, hr, (facts.1 c (Option.mem_def.mpr imp)).2⟩

private theorem redirect_preserves (valid : x.Valid) (matchPair : Matched x i p c) :
    Preserves x (removeImport x i p) := by
  intro ref s old
  obtain ⟨n, r, ⟨hn, alias⟩, hr, eq⟩ := old
  by_cases changed : n.key = i
  · obtain ⟨m, hm, key, _, row, found, same⟩ := matchPair.2.2.2.1
    have dest := key.trans matchPair.2.1.symm
    have survives : m.key ≠ i := fun he => matchPair.1 (he.symm.trans dest)
    obtain ⟨src, hs, origin, imp⟩ := matchPair.2.2.1
    have unique := unique_key valid.shape.unique.1 hs hn (origin.trans changed.symm)
    subst src
    obtain ⟨raw, entry, facts, _⟩ := valid.closed.nodes n hn
    have rawEq := valid.shape.row_unique entry hr
    subst raw
    have contract := (facts.1 c (Option.mem_def.mpr imp)).2
    refine ⟨m, row, ⟨keep_node hm survives, ?_⟩, keep_row found survives,
      same.trans (contract.symm.trans eq)⟩
    rw [dest]
    rw [changed] at alias
    exact alias_changed alias
  · exact ⟨n, r, ⟨keep_node hn changed, alias_same alias changed⟩, keep_row hr changed, eq⟩

private theorem redirect_valid (valid : x.Valid) (matchPair : Matched x i p c) :
    (removeImport x i p).Valid := by
  have keep := redirect_preserves valid matchPair
  apply assemble
  · obtain ⟨nodes, rows, aliases, ws, pubs⟩ := valid.shape.unique
    refine ⟨nodes.sublist (List.Sublist.map Node.key List.filter_sublist),
      rows.sublist (List.Sublist.map Prod.fst List.filter_sublist), ?_, ws, pubs⟩
    change ((x.graph.aliases.map (redirect i p)).map Prod.fst).Nodup
    rw [List.map_map]
    exact aliases
  · intro n hn
    obtain ⟨old, other⟩ := List.mem_filter.mp hn
    have ne : n.key ≠ i := of_decide_eq_true other
    exact ⟨alias_same (valid.shape.nodes n old).1 ne, x, valid, keep, old,
      fun _ hr => keep_row hr ne⟩
  · intro e he
    obtain ⟨old, other⟩ := List.mem_filter.mp he
    obtain ⟨n, hn, key⟩ := valid.shape.rows e old
    have ne : e.1 ≠ i := of_decide_eq_true other
    exact ⟨n, keep_node hn (key ▸ ne), key⟩
  · intro e he
    obtain ⟨old, member, eq⟩ := List.mem_map.mp he
    subst e
    exact ⟨x, valid, keep, old.2, member⟩
  · exact fun _ hw => ⟨x, valid, keep, hw⟩
  · exact fun _ hp => ⟨x, valid, keep, hp⟩

/-- Local nodes, their raw rows and aliases to them persist across every step. -/
structure Retains (x y : Package) : Prop where
  locals : ∀ n ∈ x.graph.nodes, n.expected = none →
    n ∈ y.graph.nodes ∧ (∀ r, (n.key, r) ∈ x.rows → (n.key, r) ∈ y.rows) ∧
    ∀ ref, (ref, n.key) ∈ x.graph.aliases → (ref, n.key) ∈ y.graph.aliases
  witnesses : y.graph.witnesses = x.graph.witnesses
  publications : y.graph.publications = x.graph.publications

def ResolvedImport (y : Package) (i : Id) (c : Contract) : Prop :=
  (i, c.binding.function) ∈ y.graph.aliases ∧ Designated y c

private theorem Retains.designation (h : Retains x y) (d : Designated x c) : Designated y c := by
  obtain ⟨⟨n, hn, key, body, r, hr, eq⟩, published⟩ := d
  obtain ⟨kept, rows, _⟩ := h.locals n hn (defined_local body)
  exact ⟨⟨n, kept, key, body, r, rows r hr, eq⟩, h.publications.symm ▸ published⟩

private theorem Retains.resolution (h : Retains x y) (old : ResolvedImport x i c) :
    ResolvedImport y i c := by
  obtain ⟨n, hn, key, body, _⟩ := old.2.1
  have alias := (h.locals n hn (defined_local body)).2.2
  rw [key] at alias
  exact ⟨alias i old.1, h.designation old.2⟩

private theorem Retains.trans (h : Retains x y) (k : Retains y z) : Retains x z := by
  refine ⟨?_, k.witnesses.trans h.witnesses, k.publications.trans h.publications⟩
  intro n hn localBody
  obtain ⟨member, rows, aliases⟩ := h.locals n hn localBody
  obtain ⟨member', rows', aliases'⟩ := k.locals n member localBody
  exact ⟨member', fun r hr => rows' r (rows r hr), fun ref ha => aliases' ref (aliases ref ha)⟩

/-- During linking an original placeholder is either still present, or has
already reached its designated defining publication under the original key. -/
structure Progress (x y : Package) : Prop where
  valid : y.Valid
  preserves : Preserves x y
  retained : Retains x y
  imports : ∀ n ∈ x.graph.nodes, ∀ c ∈ n.expected,
    n ∈ y.graph.nodes ∨ ResolvedImport y n.key c

private theorem Progress.trans (h : Progress x y) (k : Progress y z) : Progress x z := by
  refine ⟨k.valid, fun ref s hs => k.preserves ref s (h.preserves ref s hs),
    h.retained.trans k.retained, ?_⟩
  intro n hn contract hc
  rcases h.imports n hn contract hc with member | done
  · exact k.imports n member contract hc
  · exact Or.inr (k.retained.resolution done)

private theorem redirect_retains (valid : x.Valid) (matched : Matched x i p c) :
    Retains x (removeImport x i p) := by
  refine ⟨?_, rfl, rfl⟩
  intro n hn localBody
  have ne : n.key ≠ i := by
    intro eq
    obtain ⟨m, hm, key, imp⟩ := matched.2.2.1
    have same := unique_key valid.shape.unique.1 hm hn (key.trans eq.symm)
    subst m
    rw [localBody] at imp
    contradiction
  exact ⟨keep_node hn ne, fun _ hr => keep_row hr ne, fun _ ha => alias_same ha ne⟩

structure Substituted (x y : Package) (i p : Id) : Prop where
  progress : Progress x y
  survivors : ∀ n, n ∈ y.graph.nodes ↔ n ∈ x.graph.nodes ∧ n.key ≠ i
  raw : ∀ e, e ∈ y.rows ↔ e ∈ x.rows ∧ e.1 ≠ i
  exactAlias : ∃ c, Matched x i p c ∧ (i, p) ∈ y.graph.aliases ∧
    Provides y.graph y.rows i c.summary ∧ Designated y c

private theorem substitute_valid (valid : x.Valid) (result : replaceImport x i p = some y) :
    Substituted x y i p := by
  unfold replaceImport at result
  split at result
  next checked =>
    have eq := Option.some.inj result
    subst y
    obtain ⟨contract, matched⟩ := pair_sound checked
    have retained := redirect_retains valid matched
    have keep := redirect_preserves valid matched
    have designated := retained.designation matched.2.2.2
    obtain ⟨src, hs, key, imp⟩ := matched.2.2.1
    have alias : (i, p) ∈ (removeImport x i p).graph.aliases := by
      apply alias_changed
      rw [← key]
      exact (valid.shape.nodes src hs).1
    refine ⟨⟨redirect_valid valid matched, keep, retained, ?_⟩, ?_, ?_,
      contract, matched, alias, keep _ _ (original_import valid matched), designated⟩
    · intro n hn expected hc
      by_cases changed : n.key = i
      · have same := unique_key valid.shape.unique.1 hs hn (key.trans changed.symm)
        subst src
        have eqc := Option.some.inj (imp.symm.trans (Option.mem_def.mp hc))
        subst expected
        refine Or.inr ⟨?_, designated⟩
        rw [changed, ← matched.2.1]
        exact alias
      · exact Or.inl (keep_node hn changed)
    · intro n
      exact List.mem_filter.trans (and_congr_right fun _ => decide_eq_true_iff)
    · intro e
      exact List.mem_filter.trans (and_congr_right fun _ => decide_eq_true_iff)
  next => contradiction

/-- The import and only its raw row disappear. Every surviving node has its
original descriptor and row. All references preserve their complete summaries,
including the declaration and non-host projection of the removed import. -/
theorem exact_import_substitution (accepted : checkEffects x.graph x.rows = true)
    (result : replaceImport x i p = some y) : Substituted x y i p :=
  substitute_valid (check_effects_sound accepted) result

/-! Independent-unit selection. An immediate dependency can be a wrapper, but
the selected slot must publish the original exact contract. Unit ranks constrain
interface dependencies only. Recursive function and type edges are unrestricted. -/

structure Selection where
  source : Id
  via : Binding

abbrev DependenciesValid (us : List EffectUnit) :=
  ∀ consumer ∈ us, ∀ dep ∈ consumer.dependencies,
    dep.principal ≠ consumer.key.principal ∧
    ∃ provider ∈ us, provider.key = dep ∧ provider.rank < consumer.rank

abbrev Chosen (us : List EffectUnit) (sel : Selection) :=
  ∃ consumer ∈ us, sel.via.owner ∈ consumer.dependencies ∧
    ∃ n ∈ consumer.nodes, n.key = sel.source ∧
      ∃ c ∈ n.expected, ∃ provider ∈ us, provider.key = sel.via.owner ∧
        ∃ pub ∈ provider.publications, pub.slot = sel.via ∧ pub.claim = c

abbrev SelectionValid (us : List EffectUnit) (choices : List Selection) :=
  DependenciesValid us ∧ (choices.map Selection.source).Nodup ∧
  (∀ sel ∈ choices, Chosen us sel) ∧
  (∀ n ∈ (combine us).graph.nodes, n.expected.isSome = true → n.key ∈ choices.map Selection.source)

/-- There is exactly one task per placeholder. Redirection goes directly to
the original defining key even when the immediate publisher is a re-exporter. -/
def requests (x : Package) : List (Id × Id) :=
  x.graph.nodes.filterMap fun n => n.expected.map fun c => (n.key, c.binding.function)

private def resolveAll : List (Id × Id) → Package → Option Package
  | [], pack => some pack
  | (src, dest) :: todo, pack =>
    match replaceImport pack src dest with
    | some next => resolveAll todo next
    | none => none

def linkUnits (us : List EffectUnit) (choices : List Selection) : Option Package :=
  if us.all checkUnit && decide (Disjoint us) && decide (SelectionValid us choices) then
    resolveAll (requests (combine us)) (combine us)
  else none

private theorem resolve_all_sound {todo : List (Id × Id)} (valid : x.Valid)
    (result : resolveAll todo x = some y) :
    Progress x y ∧ ∀ n ∈ y.graph.nodes, n ∈ x.graph.nodes ∧ ∀ key, (n.key, key) ∉ todo := by
  induction todo generalizing x with
  | nil =>
    have eq : x = y := Option.some.inj result
    subst y
    exact ⟨⟨valid, fun _ _ h => h, ⟨fun _ hn _ => ⟨hn, fun _ h => h, fun _ h => h⟩, rfl, rfl⟩,
      fun _ hn _ _ => Or.inl hn⟩, fun _ hn => ⟨hn, by simp⟩⟩
  | cons task todo ih =>
    obtain ⟨src, dest⟩ := task
    cases step : replaceImport x src dest with
    | none => simp [resolveAll, step] at result
    | some mid =>
      have first := substitute_valid valid step
      have rest : resolveAll todo mid = some y := by simpa [resolveAll, step] using result
      obtain ⟨later, subset⟩ := ih first.progress.valid rest
      refine ⟨first.progress.trans later, ?_⟩
      intro n hn
      obtain ⟨member, remaining⟩ := subset n hn
      obtain ⟨old, ne⟩ := (first.survivors n).mp member
      refine ⟨old, ?_⟩
      intro k found
      rcases List.mem_cons.mp found with head | tail
      · exact ne (Prod.mk.inj head).1
      · exact remaining k tail

structure Linked (us : List EffectUnit) (choices : List Selection) (y : Package) : Prop where
  selected : SelectionValid us choices
  disjoint : Disjoint us
  inputs : ∀ u ∈ us, u.Scoped ∧ u.pack.Valid
  valid : y.Valid
  checked : checkEffects y.graph y.rows = true
  concrete : ∀ n ∈ y.graph.nodes, n.expected = none
  retained : Retains (combine us) y
  originals : ∀ u ∈ us, ∀ n ∈ u.nodes, ∀ r, (n.key, r) ∈ u.rows →
    summaryAt y.graph y.rows n.key = some (n.summary r)
  imports : ∀ u ∈ us, ∀ n ∈ u.nodes, ∀ c ∈ n.expected, ResolvedImport y n.key c
  records : ∀ u ∈ us, ∀ p ∈ u.publications,
    p ∈ y.graph.publications ∧ Published y.graph y.rows p

variable {choices : List Selection}

/-- The proof composes open-unit validation and exact substitutions. The link
does not check the combined graph a second time, even for the no-import result. -/
theorem linked_effect_closure (result : linkUnits us choices = some y) :
    Linked us choices y := by
  unfold linkUnits at result
  split at result
  next checks =>
    simp only [Bool.and_eq_true, decide_eq_true_eq] at checks
    obtain ⟨⟨independent, disjoint⟩, selected⟩ := checks
    have joined := disjoint_union_closed independent disjoint
    obtain ⟨progress, remaining⟩ := resolve_all_sound joined result
    have concrete : ∀ n ∈ y.graph.nodes, n.expected = none := by
      intro n hn
      cases expected : n.expected with
      | none => rfl
      | some contract =>
        obtain ⟨member, absent⟩ := remaining n hn
        exact False.elim (absent contract.binding.function
          (List.mem_filterMap.mpr ⟨n, member, by simp [expected]⟩))
    refine ⟨selected, disjoint, ?_, progress.valid, progress.valid.checked, concrete,
      progress.retained, ?_, ?_, ?_⟩
    · intro unit hu
      have accepted := List.all_eq_true.mp independent unit hu
      exact ⟨of_decide_eq_true ((Bool.and_eq_true _ _).mp accepted).1,
        unit_valid independent hu⟩
    · intro unit hu n hn r hr
      have self := ((unit_valid independent hu).shape.nodes n hn).1
      exact progress.valid.shape.summary_at.mpr
        (progress.preserves _ _ (in_union hu _ _ ⟨n, r, ⟨hn, self⟩, hr, rfl⟩))
    · intro unit hu n hn contract hc
      have old : n ∈ (combine us).graph.nodes := List.mem_flatMap.mpr ⟨unit, hu, hn⟩
      rcases progress.imports n old contract hc with present | resolved
      · have eq := Option.mem_def.mp hc
        rw [concrete n present] at eq
        contradiction
      · exact resolved
    · intro unit hu pub hp
      have member : pub ∈ y.graph.publications := by
        rw [progress.retained.publications]
        exact List.mem_flatMap.mpr ⟨unit, hu, hp⟩
      exact ⟨member, progress.valid.shape.publications pub member⟩
  next => contradiction

/-- A linked trace is bounded by the *original* root, including an import or
re-export that now denotes a different node. With boundary false this excludes
open promises and observations as well as the import leaves eliminated by linking. -/
theorem linked_trace_bounded {root target : Node} {r es : Row} {boundary : Bool}
    (result : linkUnits us choices = some y) (member : u ∈ us)
    (original : root ∈ u.nodes) (hr : (root.key, r) ∈ u.rows)
    (mapped : Resolves y.graph root.key target) (walk : Trace y.graph boundary target es) :
    Included es (host (root.summary r).effects) ∧ ∀ bound ∈ root.declared, Included es bound := by
  have linked := linked_effect_closure result
  obtain ⟨n, row, hit, found, same⟩ :=
    summary_found (linked.originals u member root original r hr)
  have unique := linked.valid.shape.target_unique hit mapped
  subst n
  have bounded := walk_effects_bounded linked.valid.shape linked.valid.closed walk found
  rw [same] at bounded
  refine ⟨bounded, ?_⟩
  intro bound declared op emitted
  obtain ⟨_, _, _, _, legal⟩ := (linked.inputs u member).2.shape.nodes root original
  have hostOnly := legal.2.2.2.1 bound declared
  have h := bounded op emitted
  change op ∈ host (effective root.declared r) at h
  rw [Option.mem_def.mp declared] at h
  exact (host_ceiling hostOnly).mp h

end Vva.UnitEffects
