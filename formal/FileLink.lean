import UnitEffectLink
import DirectCallRefinement
import TypedDropRefinement

/-!
A direct call through a bodyless import to a provider-local File drop.
The two units have different scopes. An exported slot has both a local
root and an original binding, which differ for the client's re-export.
-/
namespace Vva.UnitEffects.FileLink

/-- A small closed descriptor language for the measured split. Reject
extra actions, custom destructors and unobserved kinds of cleanup. -/
inductive Form where
  | call (signature : String) (bound : Option Row) (ordinal : Nat) (target : Id)
  | drop (signature : String) (bound : Option Row) (ordinal : Nat) (target : Id)
  | stub (claim : Contract)
  | scalar
  | file
  deriving DecidableEq

def Form.body : Form → Body
  | .call sig d i k => .defined sig d [⟨i, .call k⟩]
  | .drop sig d i k => .defined sig d [⟨i, .drop k⟩]
  | .stub c => .imported c
  | .scalar => .cleanup [] .scalar
  | .file => .cleanup [] (.resource .file)

private def read : Body → Option Form
  | .defined sig d [⟨i, .call k⟩] => some (.call sig d i k)
  | .defined sig d [⟨i, .drop k⟩] => some (.drop sig d i k)
  | .imported c => some (.stub c)
  | .cleanup [] .scalar => some .scalar
  | .cleanup [] (.resource .file) => some .file
  | _ => none

private theorem read_body {b : Body} {f : Form} (h : read b = some f) : b = f.body := by
  unfold read at h
  split at h <;> cases h <;> rfl

abbrev Slot := Binding × Id × Contract
def publish (s : Slot) : Publication := ⟨s.1, s.2.1, s.2.2⟩

/-- Table order here is the order in the measurement. Function slots
precede the complete type inventory. The publication order can differ. -/
structure View where
  key : UnitKey
  rank : Nat
  dependencies : List UnitKey
  entries : List (Id × Form)
  rows : Assignment
  slots : List Slot
  deriving DecidableEq

def View.unit (v : View) : EffectUnit :=
  ⟨v.key, v.rank, v.dependencies, v.entries.map (fun e => ⟨e.1, e.2.body⟩),
    v.rows, [], v.slots.map publish⟩

def agrees (u : EffectUnit) (v : View) : Bool :=
  decide (u.key = v.key ∧ u.rank = v.rank ∧ u.dependencies = v.dependencies ∧
    u.nodes.map (fun n => (n.key, read n.body)) = v.entries.map (fun e => (e.1, some e.2)) ∧
    u.rows = v.rows ∧ u.witnesses.isEmpty = true ∧
    u.publications.map (fun s => (s.slot, s.root, s.claim)) = v.slots)

private theorem entries {ns : List Node} {es : List (Id × Form)}
    (h : ns.map (fun n => (n.key, read n.body)) = es.map (fun e => (e.1, some e.2))) :
    ns = es.map (fun e => ⟨e.1, e.2.body⟩) := by
  induction ns generalizing es with
  | nil => cases es <;> first | rfl | contradiction
  | cons n ns ih =>
    cases es with
    | nil => contradiction
    | cons e es =>
      obtain ⟨eq, rest⟩ := List.cons.inj h
      obtain ⟨key, body⟩ := Prod.mk.inj eq
      change (⟨n.key, n.body⟩ : Node) :: ns = _
      rw [key, read_body body, ih rest]
      rfl

/-- Check the exact units passed to linkUnits, including unused rows.
A matching effect contract alone cannot establish descriptor identity. -/
theorem agrees_iff {u : EffectUnit} {v : View} : agrees u v = true ↔ u = v.unit := by
  constructor
  · intro h
    obtain ⟨key, rank, deps, ns, rows, ws, ps⟩ := of_decide_eq_true h
    have pubs := congrArg (List.map publish) ps
    rw [List.map_map] at pubs
    change u.publications.map id = v.slots.map publish at pubs
    rw [List.map_id] at pubs
    change (⟨u.key, u.rank, u.dependencies, u.nodes, u.rows, u.witnesses, u.publications⟩ :
      EffectUnit) = _
    rw [key, rank, deps, entries ns, rows, List.isEmpty_iff.mp ws, pubs]
    rfl
  · rintro rfl
    have back (f : Form) : read f.body = some f := by cases f <;> rfl
    simp [agrees, View.unit, publish, List.map_map, Function.comp_def, back]

/-- Keep the alias for the node's own key so that the next edge in the
linked graph reaches the original site. -/
private theorem local_node {us : List EffectUnit} {choices : List Selection} {y : Package}
    (linked : Linked us choices y) {u : EffectUnit} (member : u ∈ us) {n : Node}
    (inside : n ∈ u.nodes) (own : n.expected = none) : Resolves y.graph n.key n := by
  have self := ((linked.inputs u member).2.shape.nodes n inside).1
  have keep := linked.retained.locals n (List.mem_flatMap.mpr ⟨u, member, inside⟩) own
  exact ⟨keep.1, keep.2.2 _ (List.mem_flatMap.mpr ⟨u, member, self⟩)⟩

/-- The call operand denotes the consumer stub before linking. Follow its
redirect to the measured definition, then the definition's own drop to its
own File. The closed trace uses no open import event. -/
theorem transport {us : List EffectUnit} {choices : List Selection} {y : Package}
    {p a : EffectUnit} {caller stub owner file : Node} {contract : Contract}
    {callAt dropAt : Nat} {raw : Row}
    (result : linkUnits us choices = some y) (provider : p ∈ us) (app : a ∈ us)
    (localCall : caller ∈ a.nodes) (call : Direct.CallsAt caller callAt stub.key)
    (row : (caller.key, raw) ∈ a.rows)
    (placeholder : stub ∈ a.nodes) (expected : stub.expected = some contract)
    (definition : owner ∈ p.nodes) (key : owner.key = contract.binding.function)
    (drop : TypedDrop.DropsAt owner dropAt false file.key)
    (cleanup : file ∈ p.nodes) (shape : file.body = .cleanup [] (.resource .file)) :
    Resolves y.graph caller.key caller ∧ Resolves y.graph stub.key owner ∧
    (∀ other, Resolves y.graph stub.key other → other = owner) ∧
    Resolves y.graph file.key file ∧ Designated y contract ∧
    Trace y.graph false caller (Resource.labels .file) ∧
    Included (Resource.labels .file) (host (caller.summary raw).effects) ∧
    ∀ bound ∈ caller.declared, Included (Resource.labels .file) bound := by
  have linked := linked_effect_closure result
  have callEdge := call.edge
  have dropEdge := drop.edge
  obtain ⟨_, _, _, callerBody, _⟩ := call
  obtain ⟨_, _, _, ownerBody, _⟩ := drop
  have root := local_node linked app localCall (by simp [Node.expected, callerBody])
  have kept := local_node linked provider definition (by simp [Node.expected, ownerBody])
  have leaf := local_node linked provider cleanup (by simp [Node.expected, shape])
  have selected := linked.imports a app stub placeholder contract (Option.mem_def.mpr expected)
  have target : Resolves y.graph stub.key owner := ⟨kept.1, by rw [key]; exact selected.1⟩
  have walk : Trace y.graph false caller (Resource.labels .file) := by
    refine .descend root.1 callEdge target (.descend kept.1 dropEdge leaf (.emit leaf.1 ?_ rfl))
    unfold Node.immediate
    rw [shape]
    exact List.mem_cons_self
  exact ⟨root, target, fun _ other => linked.valid.shape.target_unique other target, leaf,
    selected.2, walk, linked_trace_bounded result app localCall row root walk⟩

end Vva.UnitEffects.FileLink
