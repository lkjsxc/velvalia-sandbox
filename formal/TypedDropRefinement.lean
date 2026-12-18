import UnitEffects
import UnitEffectsCheck
import DirectCallRefinement

/-!
Root-local drops in one independently decoded artifact. The decoder must supply
the correct scope and function symbols, ordered type and local tables, and every
Drop and DropIf with its root local and zero-based ordinal among *all* body
instructions. Only the primitive kinds below without destructors are supported.
Reject projections and other types in the decoder. L1 erases the local operand,
so matching its cleanup edge cannot distinguish two locals of the same type.
No byte decoding, authentication, ownership, liveness or execution proof.
-/
namespace Vva.UnitEffects.TypedDrop

inductive Ty where
  | unit | bool | int (width : Nat) (signed : Bool) | f64 | file

def Ty.shape : Ty → Shape
  | .file => .resource .file
  | .unit | .bool | .int .. | .f64 => .scalar

-- Test the entire supported cleanup body, including its empty destructor list.
private def matchesBody : Ty → Body → Bool
  | .file, .cleanup [] (.resource .file) => true
  | .file, _ => false
  | _, .cleanup [] .scalar => true
  | _, _ => false

private instance (b : Body) (t : Ty) : Decidable (b = .cleanup [] t.shape) :=
  decidable_of_iff (matchesBody t b = true) (by
    constructor
    · cases t <;> unfold matchesBody <;> split <;> intro h <;> first | rfl | contradiction
    · rintro rfl
      cases t <;> rfl)

structure Drop where
  owner : String
  ordinal : Nat
  root : Nat
  conditional : Bool

structure Decoded where
  scope : UnitKey
  types : List Ty
  locals : List (String × List Nat)
  drops : List Drop

def Decoded.position (d : Decoded) (s : Drop) : Id × Nat :=
  (⟨d.scope, s.owner, .function⟩, s.ordinal)

def Decoded.cleanup (d : Decoded) (i : Nat) : Id :=
  ⟨d.scope, "t" ++ toString i, .cleanup⟩

structure Entry where
  position : Id × Nat
  conditional : Bool
  ref : Id
  deriving DecidableEq

def entries (n : Node) : List Entry :=
  match n.body with
  | .defined _ _ sites => sites.filterMap fun s =>
    match s.action with
    | .drop ref => some ⟨(n.key, s.ordinal), false, ref⟩
    | .dropIf ref => some ⟨(n.key, s.ordinal), true, ref⟩
    | _ => none
  | _ => []

def inventory (g : Graph) := g.nodes.flatMap entries

/-- Recover the expected key and shape from the operand and both tables.
Both inventories have unique positions. Neither supplies an effect row. -/
def Exact (d : Decoded) (g : Graph) :=
  (d.locals.map Prod.fst).Nodup ∧
  (d.drops.map d.position).Nodup ∧
  ((inventory g).map Entry.position).Nodup ∧
  (∀ e ∈ inventory g, e.position ∈ d.drops.map d.position) ∧
  ∀ s ∈ d.drops, ∃ ls ∈ d.locals.lookup s.owner, ∃ i ∈ ls[s.root]?, ∃ t ∈ d.types[i]?,
    ∃ e ∈ inventory g, e.position = d.position s ∧ e.conditional = s.conditional ∧
      g.resolve e.ref = some (d.cleanup i) ∧
      ∃ child ∈ g.node (d.cleanup i), child.body = .cleanup [] t.shape

instance (d : Decoded) (g : Graph) : Decidable (Exact d g) := by
  unfold Exact
  infer_instance

def DropsAt (n : Node) (i : Nat) (cond : Bool) (ref : Id) : Prop :=
  ∃ sig declared sites, n.body = .defined sig declared sites ∧
    ⟨i, if cond then .dropIf ref else .drop ref⟩ ∈ sites

variable {d : Decoded} {g : Graph} {s : Drop} {n : Node} {i : Nat} {cond : Bool} {ref : Id}

theorem DropsAt.edge (h : DropsAt n i cond ref) : (.cleanup, ref) ∈ n.edges := by
  obtain ⟨_, _, _, body, member⟩ := h
  unfold Node.edges
  rw [body]
  exact List.mem_filterMap.mpr ⟨_, member, by cases cond <;> rfl⟩

theorem site_of_entry {e : Entry} (h : e ∈ entries n) :
    n.key = e.position.1 ∧ DropsAt n e.position.2 e.conditional e.ref := by
  cases hb : n.body with
  | imported _ | cleanup _ _ => simp [entries, hb] at h
  | defined sig declared sites =>
    simp only [entries, hb, List.mem_filterMap] at h
    obtain ⟨⟨j, action⟩, member, eq⟩ := h
    cases action <;> try contradiction
    all_goals
      cases Option.some.inj eq
      exact ⟨rfl, sig, declared, sites, hb, member⟩

/-- Each decoded place reaches its own scoped type node via the exact action
and L1 edge. The alias and child are the ones selected by graph lookup. -/
theorem Exact.typed_cleanup (h : Exact d g) (member : s ∈ d.drops) :
    ∃ ls i t, d.locals.lookup s.owner = some ls ∧ ls[s.root]? = some i ∧
      d.types[i]? = some t ∧ ∃ n ∈ g.nodes, n.key = (d.position s).1 ∧
      ∃ ref child, DropsAt n s.ordinal s.conditional ref ∧ (.cleanup, ref) ∈ n.edges ∧
        g.resolve ref = some (d.cleanup i) ∧ g.node (d.cleanup i) = some child ∧
        Resolves g ref child ∧ child.key = d.cleanup i ∧ child.body = .cleanup [] t.shape := by
  obtain ⟨ls, locals, i, slot, t, ty, e, hit, pos, action, resolved, child, found, body⟩ :=
    h.2.2.2.2 s member
  obtain ⟨n, present, entry⟩ := List.mem_flatMap.mp hit
  obtain ⟨owner, site⟩ := site_of_entry entry
  rw [pos] at owner site
  rw [action] at site
  obtain ⟨inside, key⟩ := node_found found
  refine ⟨ls, i, t, locals, slot, ty, n, present, owner, e.ref, child,
    site, site.edge, resolved, found, ⟨inside, ?_⟩, key, body⟩
  rw [key]
  exact resolve_found resolved

/-- L1 closure then bounds this File's abstract cleanup event in the owner's
summary, even for dormant or conditional sites. No execution is asserted. -/
theorem Exact.file_charge {a : Assignment} {ls : List Nat} (h : Exact d g)
    (checked : checkEffects g a = true) (member : s ∈ d.drops)
    (locals : d.locals.lookup s.owner = some ls) (slot : ls[s.root]? = some i)
    (file : d.types[i]? = some .file) :
    ∃ n ∈ g.nodes, n.key = (d.position s).1 ∧ ∃ r, (n.key, r) ∈ a ∧
      .close "file_close" (by decide +kernel) ∈ host (n.summary r).effects := by
  obtain ⟨ls', i', t, hl, hi, ht, n, present, key, ref, child, _, edge, _, _, target, _, body⟩ :=
    h.typed_cleanup member
  cases Option.some.inj (hl.symm.trans locals)
  cases Option.some.inj (hi.symm.trans slot)
  cases Option.some.inj (ht.symm.trans file)
  have walk : Trace g false n [.close "file_close" (by decide +kernel)] := by
    refine .descend present edge target (.emit target.1 ?_ rfl)
    unfold Node.immediate
    rw [body]
    exact List.mem_cons_self
  have valid := check_effects_sound checked
  obtain ⟨r, row, _⟩ := valid.closed.nodes n present
  exact ⟨n, present, key, r, row,
    walk_effects_bounded valid.shape valid.closed walk row _ List.mem_cons_self⟩

namespace Fixture

open Direct.Fixture

/-! Hand transcription of tests/fixtures/authority_ceiling/direct.vvair.
At @8, instruction 0 of provider::release is drop 0. Look up local 0 in
that function, then type 7 in the artifact. No target or shape is recorded
on the decoded instruction. The scope label and t-index keys are conventions. -/
private def drop0 : Drop := ⟨"provider::release", 0, 0, false⟩

def decoded : Decoded :=
  ⟨⟨"fixture/direct.vvair",
    "sha256:f2631fcde17b7b6255b55c72ffee9ad4ede306337311f4d5dd59dd946994c838"⟩,
   [.unit, .bool, .int 32 true, .int 64 true, .int 64 false, .int 8 false, .f64, .file],
   [("provider::release", [7, 0]), ("app::close", [7, 0])], [drop0]⟩

private def change (key : Id) (f : Body → Body) : Graph :=
  let g := fixture release
  { g with nodes := g.nodes.map fun n =>
      if n.key = key then { n with body := f n.body } else n }

private def withSites (sites : List Site) := change release fun
  | .defined sig declared _ => .defined sig declared sites
  | b => b

private def dropType (i : Nat) := withSites [⟨0, .drop (decoded.cleanup i)⟩]

private def withShape (shape : Shape) :=
  change (decoded.cleanup 7) fun _ => .cleanup [] shape

theorem original :
    Exact decoded (fixture release) ∧ Direct.Exact decodedCalls (fixture release) ∧
    checkEffects (fixture release) rows = true := by
  decide +kernel

-- Each substitution preserves the direct calls and passes L1 with unchanged rows.
theorem wrong_key :
    ¬ Exact decoded (dropType 6) ∧ Direct.Exact decodedCalls (dropType 6) ∧
    checkEffects (dropType 6) rows = true := by
  decide +kernel

theorem wrong_shape :
    ¬ Exact decoded (withShape .scalar) ∧ Direct.Exact decodedCalls (withShape .scalar) ∧
    checkEffects (withShape .scalar) rows = true ∧
    ¬ Exact decoded (withShape (.resource .readFile)) ∧
    checkEffects (withShape (.resource .readFile)) rows = true := by
  decide +kernel

-- Local 1 has type 0. Its scalar shape alone would also allow type 6.
theorem place_controls :
    let other := { decoded with drops := [{ drop0 with root := 1 }] }
    let scalar := { decoded with types := decoded.types.set 7 .f64 }
    Exact other (dropType 0) ∧ ¬ Exact other (dropType 6) ∧
    ¬ Exact other (fixture release) ∧
    Exact scalar (withShape .scalar) ∧ ¬ Exact scalar (fixture release) ∧
    ¬ Exact { decoded with drops := [{ drop0 with root := 2 }] } (fixture release) ∧
    ¬ Exact { decoded with types := decoded.types.take 7 } (fixture release) ∧
    ¬ Exact { decoded with locals := [] } (fixture release) := by
  decide +kernel

theorem inventory_controls :
    let site : Site := ⟨0, .drop (decoded.cleanup 7)⟩
    let cond := withSites [⟨0, .dropIf (decoded.cleanup 7)⟩]
    ¬ Exact decoded cond ∧
    Exact { decoded with drops := [{ drop0 with conditional := true }] } cond ∧
    ¬ Exact decoded (withSites []) ∧ ¬ Exact decoded (withSites [site, site]) ∧
    ¬ Exact decoded (withSites [{ site with ordinal := 1 }]) ∧
    ¬ Exact { decoded with drops := [] } (fixture release) ∧
    ¬ Exact { decoded with drops := [{ drop0 with owner := "app::close" }] } (fixture release) ∧
    ¬ Exact { decoded with drops := [drop0, drop0] } (fixture release) ∧
    ¬ Exact decoded (change (decoded.cleanup 7) fun _ => .cleanup [release] (.resource .file)) := by
  decide +kernel

private def alias (i : Nat) : Graph :=
  let ref : Id := ⟨decoded.scope, "alias", .cleanup⟩
  let g := withSites [⟨0, .drop ref⟩]
  { g with aliases := (ref, decoded.cleanup i) :: g.aliases }

theorem alias_target :
    let g := fixture release
    Exact decoded (alias 7) ∧ ¬ Exact decoded (alias 6) ∧
    ¬ Exact decoded { g with aliases := [] } ∧
    ¬ Exact decoded { g with nodes := g.nodes.filter (fun n => decide (n.key ≠ decoded.cleanup 7)) } ∧
    checkEffects (alias 7) rows = true ∧ checkEffects (alias 6) rows = true := by
  decide +kernel

end Fixture
end Vva.UnitEffects.TypedDrop
