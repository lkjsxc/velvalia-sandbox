import UnitEffectLink
import TypedDropRefinement
import OwnerMapFixture

/-!
For this measured split the only parameter of the effect graph that
changes between candidates is the function selected by Owner cleanup.
The import itself stays present in both graphs. A checked map is a
separate obligation from conservative effect closure.
-/
namespace Vva.UnitEffects.OwnerMap.Link
open Fixture

def ty (u : UnitKey) (i : Nat) : Id := ⟨u, "t" ++ toString i, .cleanup⟩
def localKey (name : String) : Id := ⟨app, name, .function⟩
def publication (u : UnitKey) (c : Contract) : Publication :=
  let b : Binding := ⟨u, c.binding.name⟩
  ⟨b, b.function, c⟩
def dropping (c : Contract) (target : Id) : Node :=
  ⟨c.binding.function, .defined c.signature c.declared [⟨0, .drop target⟩]⟩
private def scalars (u : UnitKey) : List Node :=
  (List.range 7).map fun i => ⟨ty u i, .cleanup [] .scalar⟩
private def emptyRows (u : UnitKey) : Assignment :=
  (List.range 7).map fun i => (ty u i, [])

def definition := dropping drop (ty provider 8)
def reference : Node := ⟨ty provider 8, .cleanup [] (.ref (ty provider 7))⟩
def providerUnit : EffectUnit :=
  ⟨provider, 0, [], [definition] ++ scalars provider ++
    [⟨ty provider 7, .cleanup [definition.key] (.struct [ty provider 3])⟩, reference],
    [(definition.key, [])] ++ emptyRows provider ++ [(ty provider 7, writes), (reference.key, [])],
    [], [publication provider drop]⟩

def stub : Node := ⟨localKey drop.binding.name, .imported drop⟩
def other (r : Route) := dropping decoy (ty app r.receiver)
def caller (r : Route) := dropping dispose (ty app r.owner)
def cleanup (r : Route) : Node :=
  ⟨ty app r.owner, .cleanup [localKey r.name] (.struct [ty app r.field])⟩
def appUnit (r : Route) : EffectUnit :=
  ⟨app, 1, [provider], [other r, stub, caller r] ++ scalars app ++
    [⟨ty app r.receiver, .cleanup [] (.ref (ty app r.owner))⟩, cleanup r],
    [((other r).key, []), (stub.key, drop.row), ((caller r).key, writes)] ++
    emptyRows app ++ [(ty app r.receiver, []), ((cleanup r).key, writes)], [],
    [publication app decoy, publication app dispose, publication app drop]⟩

abbrev Pick := Route × Id × Binding

/-- The mapped function must be the provider's parameter-only stub.
Look it up independently from the destructor the client actually chose. -/
def pick (s : Split) (t : Table) : Option Pick := do
  let [(i, j)] := s.transfer.functions | none
  let hdr ← s.interface.bodies[i]?
  let target ← t.bodies[j]?
  let name ← symbol hdr
  let param ← Bundle.localType (← hdr[2]?)
  let translated ← s.transfer.types.lookup param
  guard (target == hdr.set 2 ("local \"self\" " ++ toString translated ++ " let"))
  return (← route t, localKey (← symbol target), ⟨provider, name⟩)

def observed (r : Route) : Pick := (r, stub.key, drop.binding)

def checked (s : Split) (t : Table) : Option Pick := do
  let chosen ← pick s t
  guard (checkMap s t)
  guard (decide (Preserved s.definition s.interface s.left ∧ Preserved t s.reexport s.right))
  return chosen

def raw (x : Pick) : Option Package :=
  linkUnits [providerUnit, appUnit x.1] [⟨x.2.1, x.2.2⟩]

def link (candidate : Split → Table) : Option Package := do
  let s ← read Capture.rows
  raw (← checked s (candidate s))

set_option maxRecDepth 8192

theorem selections :
    pick sample sample.accepted = some (observed intended) ∧
    pick sample sample.refused = some (observed alternate) ∧
    checked sample sample.accepted = some (observed intended) ∧
    checked sample sample.refused = none := by decide +kernel

theorem results :
    link Split.accepted = raw (observed intended) ∧ link Split.refused = none := by
  simp only [link, decoded, Option.bind_eq_bind, Option.bind,
    selections.2.2.1, selections.2.2.2, true_and]

/-- The changed descriptor has the same rows, signatures, declarations and
import selection. The ordinary effect check and its linker accept it too. -/
theorem same_row :
    drop.signature = decoy.signature ∧ drop.declared = decoy.declared ∧
    drop.row = decoy.row ∧ drop.binding ≠ decoy.binding ∧
    (definition.summary []).effects = ((other alternate).summary []).effects ∧
    (appUnit intended).rows = (appUnit alternate).rows ∧
    (cleanup intended).edges = [(.function, stub.key), (.cleanup, ty app 3)] ∧
    (cleanup alternate).edges = [(.function, decoy.binding.function), (.cleanup, ty app 3)] ∧
    checkUnit (appUnit alternate) = true ∧ (raw (observed alternate)).isSome = true := by
  decide +kernel

-- Open-world charging goes through the imported promise. No definition
-- in this particular closed graph actually contains a host operation.
theorem open_charge : Trace (appUnit intended).pack.graph true (caller intended) writes := by
  have call : caller intended ∈ (appUnit intended).pack.graph.nodes :=
    List.mem_of_getElem? (i := 2) rfl
  have node : Resolves (appUnit intended).pack.graph (ty app 8) (cleanup intended) :=
    ⟨List.mem_of_getElem? (i := 11) rfl, List.mem_of_getElem? (i := 11) rfl⟩
  have imp : Resolves (appUnit intended).pack.graph stub.key stub :=
    ⟨List.mem_of_getElem? (i := 1) rfl, List.mem_of_getElem? (i := 1) rfl⟩
  exact .descend (e := (.cleanup, ty app 8)) call List.mem_cons_self node
    (.descend (e := (.function, stub.key)) node.1 List.mem_cons_self imp
      (.imported (c := drop) rfl imp.1 rfl List.mem_cons_self rfl))

theorem accepted :
    (link Split.accepted).any (fun y => y.graph.nodes.all (·.immediate.isEmpty)) = true := by
  rw [results.1]
  decide +kernel

private theorem silent {g : Graph} {n : Node} {es : Row}
    (empty : ∀ m ∈ g.nodes, m.immediate = []) (walk : Trace g false n es) : es = [] := by
  induction walk with
  | nil => rfl
  | emit present op _ => rw [empty _ present] at op; contradiction
  | append _ _ left right => rw [left, right]; rfl
  | descend _ _ _ _ ih => exact ih
  | dispatch _ _ _ _ _ _ ih => exact ih
  | observed | promised | imported => contradiction

theorem closed_trace {y : Package} (ok : link Split.accepted = some y)
    {n : Node} {es : Row} (walk : Trace y.graph false n es) : es = [] := by
  have none := accepted
  rw [ok] at none
  change y.graph.nodes.all (·.immediate.isEmpty) = true at none
  exact silent (fun m h => List.isEmpty_iff.mp (List.all_eq_true.mp none m h)) walk

private theorem local_node {us : List EffectUnit} {choices : List Selection} {y : Package}
    (linked : Linked us choices y) {u : EffectUnit} (member : u ∈ us) {n : Node}
    (inside : n ∈ u.nodes) (own : n.expected = none) : Resolves y.graph n.key n := by
  have self := ((linked.inputs u member).2.shape.nodes n inside).1
  have keep := linked.retained.locals n (List.mem_flatMap.mpr ⟨u, member, inside⟩) own
  exact ⟨keep.1, keep.2.2 _ (List.mem_flatMap.mpr ⟨u, member, self⟩)⟩

/-- The same linked image keeps the selected definition, the local decoy
and the re-export. The receiver's referent is borrowed, with no owning edge. -/
theorem linked {y : Package} (ok : link Split.accepted = some y) :
    Preserved exposed (client 1) imports ∧
    Resolves y.graph dispose.binding.function (caller intended) ∧
    TypedDrop.DropsAt (caller intended) 0 false (ty app 8) ∧
    Resolves y.graph (ty app 8) (cleanup intended) ∧
    (cleanup intended).edges = [(.function, stub.key), (.cleanup, ty app 3)] ∧
    Resolves y.graph stub.key definition ∧
    (∀ n, Resolves y.graph stub.key n → n = definition) ∧
    Resolves y.graph decoy.binding.function (other intended) ∧
    ¬ Resolves y.graph stub.key (other intended) ∧
    Designated y drop ∧ summaryAt y.graph y.rows stub.key = some drop.summary ∧
    (definition.key, []) ∈ y.rows ∧ (dispose.binding.function, writes) ∈ y.rows ∧
    TypedDrop.DropsAt definition 0 false (ty provider 8) ∧
    Resolves y.graph (ty provider 8) reference ∧ reference.edges = [] ∧
    Published y.graph y.rows (publication provider drop) ∧
    Published y.graph y.rows (publication app drop) := by
  rw [results.1] at ok
  unfold raw at ok
  have closure := linked_effect_closure ok
  have hp : providerUnit ∈ [providerUnit, appUnit intended] := List.mem_cons_self
  have ha : appUnit intended ∈ [providerUnit, appUnit intended] :=
    List.mem_cons_of_mem _ List.mem_cons_self
  have callerMem : caller intended ∈ (appUnit intended).nodes := List.mem_of_getElem? (i := 2) rfl
  have stubMem : stub ∈ (appUnit intended).nodes := List.mem_of_getElem? (i := 1) rfl
  have defined : definition ∈ providerUnit.nodes := List.mem_cons_self
  have keep := local_node closure hp defined rfl
  have entry := closure.imports _ ha stub stubMem drop (Option.mem_def.mpr rfl)
  have selected : Resolves y.graph stub.key definition := ⟨keep.1, entry.1⟩
  have unique := fun n h => closure.valid.shape.target_unique (m := definition) (n := n) h selected
  have noDecoy : ¬ Resolves y.graph stub.key (other intended) := by
    intro h
    exact same_row.2.2.2.1 (congrArg (fun n => Binding.mk n.key.scope n.key.symbol) (unique _ h).symm)
  have rawRow := closure.retained.locals definition
    (List.mem_flatMap.mpr ⟨_, hp, defined⟩) rfl
  have callerRow := closure.retained.locals (caller intended)
    (List.mem_flatMap.mpr ⟨_, ha, callerMem⟩) rfl
  exact ⟨(single_target 1).mpr rfl, local_node closure ha callerMem rfl,
    ⟨_, _, _, rfl, List.mem_cons_self⟩,
    local_node closure ha (n := cleanup intended) (List.mem_of_getElem? (i := 11) rfl) rfl,
    rfl, selected, unique, local_node closure ha (n := other intended) List.mem_cons_self rfl,
    noDecoy, entry.2, closure.originals _ ha stub stubMem drop.row (List.mem_of_getElem? (i := 1) rfl),
    rawRow.2.1 [] (List.mem_flatMap.mpr ⟨_, hp, List.mem_cons_self⟩),
    callerRow.2.1 writes (List.mem_flatMap.mpr ⟨_, ha, List.mem_of_getElem? (i := 2) rfl⟩),
    ⟨_, _, _, rfl, List.mem_cons_self⟩,
    local_node closure hp (n := reference) (List.mem_of_getElem? (i := 9) rfl) rfl,
    rfl, (closure.records _ hp _ List.mem_cons_self).2,
    (closure.records _ ha _ (List.mem_of_getElem? (i := 2) rfl)).2⟩

-- The admitted client of both units. Its one stub carries the provider's
-- contract, whichever publication offers it.
def clientStub : Node := ⟨⟨consumer, drop.binding.name, .function⟩, .imported drop⟩
def finisher := dropping finish (ty consumer 8)
def clientCleanup : Node :=
  ⟨ty consumer 8, .cleanup [clientStub.key] (.struct [ty consumer 3])⟩
def clientUnit : EffectUnit :=
  ⟨consumer, 2, [provider, app], [clientStub, finisher] ++ scalars consumer ++
    [⟨ty consumer 7, .cleanup [] (.ref (ty consumer 8))⟩, clientCleanup],
    [(clientStub.key, drop.row), (finisher.key, writes)] ++ emptyRows consumer ++
    [(ty consumer 7, []), (clientCleanup.key, writes)], [],
    [publication consumer finish, publication consumer drop]⟩

/-- Select the client's import through the publication of either unit. -/
def tie (via : UnitKey) : Option Package :=
  linkUnits [providerUnit, appUnit intended, clientUnit]
    [⟨stub.key, drop.binding⟩, ⟨clientStub.key, ⟨via, drop.binding.name⟩⟩]

theorem ties : (tie provider).isSome = true ∧ (tie app).isSome = true := by decide +kernel

/-- Through the provider or through the re-export, the client's stub and
the app's stub resolve only to the provider definition. -/
theorem tied {via : UnitKey} {y : Package} (ok : tie via = some y) :
    Resolves y.graph finish.binding.function finisher ∧
    TypedDrop.DropsAt finisher 0 false (ty consumer 8) ∧
    Resolves y.graph (ty consumer 8) clientCleanup ∧
    clientCleanup.edges = [(.function, clientStub.key), (.cleanup, ty consumer 3)] ∧
    Resolves y.graph clientStub.key definition ∧
    (∀ n, Resolves y.graph clientStub.key n → n = definition) ∧
    Resolves y.graph stub.key definition ∧
    ¬ Resolves y.graph clientStub.key (other intended) ∧
    Designated y drop ∧ Published y.graph y.rows (publication consumer drop) := by
  unfold tie at ok
  have closure := linked_effect_closure ok
  have hp : providerUnit ∈ [providerUnit, appUnit intended, clientUnit] := List.mem_cons_self
  have ha : appUnit intended ∈ [providerUnit, appUnit intended, clientUnit] :=
    List.mem_cons_of_mem _ List.mem_cons_self
  have hc : clientUnit ∈ [providerUnit, appUnit intended, clientUnit] :=
    List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self)
  have keep := local_node closure hp (n := definition) List.mem_cons_self rfl
  have entry := closure.imports _ hc clientStub List.mem_cons_self drop (Option.mem_def.mpr rfl)
  have inner := closure.imports _ ha stub (List.mem_of_getElem? (i := 1) rfl) drop
    (Option.mem_def.mpr rfl)
  have selected : Resolves y.graph clientStub.key definition := ⟨keep.1, entry.1⟩
  have unique := fun n h =>
    closure.valid.shape.target_unique (m := definition) (n := n) h selected
  have noDecoy : ¬ Resolves y.graph clientStub.key (other intended) := by
    intro h
    exact same_row.2.2.2.1
      (congrArg (fun n => Binding.mk n.key.scope n.key.symbol) (unique _ h).symm)
  exact ⟨local_node closure hc (n := finisher) (List.mem_of_getElem? (i := 1) rfl) rfl,
    ⟨_, _, _, rfl, List.mem_cons_self⟩,
    local_node closure hc (n := clientCleanup) (List.mem_of_getElem? (i := 10) rfl) rfl,
    rfl, selected, unique, ⟨keep.1, inner.1⟩, noDecoy, entry.2,
    (closure.records _ hc _ (List.mem_of_getElem? (i := 1) rfl)).2⟩

end Vva.UnitEffects.OwnerMap.Link
