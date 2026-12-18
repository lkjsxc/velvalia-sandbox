import InstructionCoverage

/-!
Cleanup inventory for the measured velvalia IR layouts. In these descriptors
a scalar-only table has no cleanup nodes. A table with any non-scalar
type has one for every type slot, including unused scalars. This is a
fixture convention, independent of which drops the graph claims. Unknown
rows cannot qualify for the scalar-only case or pass the full comparison.

The checked text fixes type order. The graph can reorder nodes and use
aliases for references. Preserve field order, payload boundaries, array
extents and multiplicity after resolution. Require empty destructor lists.
-/
namespace Vva.UnitEffects.Cleanup
open Coverage

def key (pin : UnitKey) (i : Nat) : Id := ⟨pin, "t" ++ toString i, .cleanup⟩

def expanded (types : List String) : Bool :=
  types.any fun row => decide (cleanupType row ≠ some (.leaf .scalar))

private def slots (types : List String) :=
  if expanded types then types.zipIdx else []

abbrev Matches (pin : UnitKey) := FieldDrop.Matches (key pin)

-- L1 on the same graph supplies uniqueness of node keys. Check uniqueness
-- of the generated keys too, to bind each to a single numeric type slot.
def Exact (pin : UnitKey) (types : List String) (g : Graph) :=
  ((slots types).map fun x => key pin x.2).Nodup ∧
  (∀ x ∈ slots types, ∃ t ∈ cleanupType x.1, ∃ n ∈ g.node (key pin x.2),
    FieldDrop.fits (key pin) g t n.body = true) ∧
  ∀ n ∈ g.nodes, n.key.kind = .cleanup →
    n.key ∈ (slots types).map fun x => key pin x.2

instance (pin : UnitKey) (types : List String) (g : Graph) :
    Decidable (Exact pin types g) := by
  unfold Exact
  infer_instance

structure Bound (pin : UnitKey) (types : List String) (g : Graph)
    (i : Nat) (row : String) (n : Node) : Prop where
  required : expanded types = true
  slot : types[i]? = some row
  found : g.node (key pin i) = some n
  present : n ∈ g.nodes
  target : n.key = key pin i
  shape : ∃ t, cleanupType row = some t ∧ Matches pin g t n.body
  only : ∀ m ∈ g.nodes, m.key = key pin i → m = n
  index : ∀ j other, types[j]? = some other → key pin j = n.key → j = i

variable {pin : UnitKey} {types : List String} {g : Graph} {a : Assignment}
  {i : Nat} {row : String} {n : Node}

private theorem mem_slots :
    (row, i) ∈ slots types ↔ expanded types = true ∧ types[i]? = some row := by
  unfold slots
  split
  · rename_i active
    exact ⟨fun h => ⟨active, List.mk_mem_zipIdx_iff_getElem?.mp h⟩,
      fun h => List.mk_mem_zipIdx_iff_getElem?.mpr h.2⟩
  · rename_i empty
    exact ⟨fun h => by contradiction, fun h => False.elim (empty h.1)⟩

theorem Exact.typeSlot (h : Exact pin types g) (v : Valid g a)
    (active : expanded types = true) (pos : types[i]? = some row) :
    ∃ n, Bound pin types g i row n := by
  have member := mem_slots.mpr ⟨active, pos⟩
  obtain ⟨t, read, node, found, ok⟩ := h.2.1 (row, i) member
  obtain ⟨inside, id⟩ := node_found found
  refine ⟨node, active, pos, found, inside, id, ⟨t, read, FieldDrop.fits_sound ok⟩, ?_, ?_⟩
  · intro m hm same
    exact unique_key v.shape.unique.1 hm inside (same.trans id.symm)
  · intro j other slot same
    have eq := unique_key h.1 (mem_slots.mpr ⟨active, slot⟩) member (same.trans id)
    exact (Prod.mk.inj eq).2

theorem Exact.node (h : Exact pin types g) (v : Valid g a)
    (present : n ∈ g.nodes) (kind : n.key.kind = .cleanup) :
    ∃ i row, Bound pin types g i row n := by
  obtain ⟨⟨row, i⟩, member, id⟩ := List.mem_map.mp (h.2.2 n present kind)
  obtain ⟨active, slot⟩ := mem_slots.mp member
  obtain ⟨m, bound⟩ := h.typeSlot v active slot
  cases bound.only n present id.symm
  exact ⟨i, row, bound⟩

end Vva.UnitEffects.Cleanup
