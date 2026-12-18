import UnitEffects
import UnitEffectsCheck

/-!
Direct calls in a supplied decoding of one artifact. The decoder must independently
enumerate every direct call, including dormant sites, number *all* instructions
from zero within each body, and map the caller and resolved callee to faithful
scoped function keys. The scope carries the artifact identity. This proof does
not establish the decoding, identity mapping, signature, cleanup or dispatch
inventory, or correspondence with execution.
-/
namespace Vva.UnitEffects.Direct

structure Call where
  caller : Id
  ordinal : Nat
  target : Id

def Call.position (c : Call) := (c.caller, c.ordinal)

-- Node.edges erases ordinals and includes destructor calls. Start at .call
-- sites and retain unresolved references so no broken call can disappear.
abbrev Entry := (Id × Nat) × Option Id

def entries (g : Graph) (n : Node) : List Entry :=
  match n.body with
  | .defined _ _ sites => sites.filterMap fun s =>
    match s.action with
    | .call ref => some ((n.key, s.ordinal), g.resolve ref)
    | _ => none
  | _ => []

def inventory (g : Graph) := g.nodes.flatMap (entries g)

/-- Compare both inventories independently of table order. Check unique
positions on both sides so repeated sites cannot hide in the membership tests.
No effect row is an input. -/
def Exact (decoded : List Call) (g : Graph) :=
  (decoded.map Call.position).Nodup ∧
  ((inventory g).map Prod.fst).Nodup ∧
  (∀ e ∈ inventory g, e ∈ decoded.map fun c => (c.position, some c.target)) ∧
  (∀ c ∈ decoded, (c.position, some c.target) ∈ inventory g)

instance (decoded : List Call) (g : Graph) : Decidable (Exact decoded g) := by
  unfold Exact
  infer_instance

def CallsAt (n : Node) (i : Nat) (ref : Id) : Prop :=
  ∃ sig declared sites, n.body = .defined sig declared sites ∧ ⟨i, .call ref⟩ ∈ sites

variable {g : Graph} {decoded : List Call} {n : Node} {i : Nat} {ref : Id} {c : Call}

theorem CallsAt.edge (site : CallsAt n i ref) : (.function, ref) ∈ n.edges := by
  obtain ⟨_, _, _, body, member⟩ := site
  unfold Node.edges
  rw [body]
  exact List.mem_filterMap.mpr ⟨_, member, rfl⟩

private theorem mem_entries {p : Id × Nat} {dest : Option Id} :
    (p, dest) ∈ entries g n ↔
      ∃ i ref, CallsAt n i ref ∧ (n.key, i) = p ∧ g.resolve ref = dest := by
  cases body : n.body with
  | imported _ | cleanup _ _ => simp [entries, CallsAt, body]
  | defined sig d sites =>
    simp only [entries, body, List.mem_filterMap]
    constructor
    · rintro ⟨⟨i, action⟩, member, eq⟩
      cases action <;> try contradiction
      exact ⟨i, _, ⟨sig, d, sites, body, member⟩, Prod.mk.inj (Option.some.inj eq)⟩
    · rintro ⟨i, ref, ⟨_, _, _, eq, member⟩, rfl, rfl⟩
      rw [body] at eq
      cases eq
      exact ⟨_, member, rfl⟩

/-- A graph call at a decoded position must resolve to that exact scoped key,
even before checking effects. -/
theorem Exact.preserves_target (h : Exact decoded g) (d : c ∈ decoded)
    (present : n ∈ g.nodes) (caller : n.key = c.caller) (site : CallsAt n c.ordinal ref) :
    g.resolve ref = some c.target := by
  have hit : (c.position, g.resolve ref) ∈ inventory g :=
    List.mem_flatMap.mpr ⟨n, present,
      mem_entries.mpr ⟨_, ref, site, by simp [caller, Call.position], rfl⟩⟩
  obtain ⟨other, member, eq⟩ := List.mem_map.mp (h.2.2.1 _ hit)
  have same := unique_key h.1 member d (Prod.mk.inj eq).1
  subst other
  exact (Prod.mk.inj eq).2.symm

/-- Each decoded call has a matching site and full edge. L1 supplies existence
and uniqueness of the node reached by that edge through its alias. -/
theorem Exact.decoded_edge {a : Assignment} (h : Exact decoded g)
    (checked : checkEffects g a = true) (d : c ∈ decoded) :
    ∃ n ∈ g.nodes, n.key = c.caller ∧ ∃ ref child, CallsAt n c.ordinal ref ∧
      (.function, ref) ∈ n.edges ∧ Resolves g ref child ∧ child.key = c.target := by
  have shape := (check_effects_sound checked).shape
  obtain ⟨n, present, hit⟩ := List.mem_flatMap.mp (h.2.2.2 c d)
  obtain ⟨i, ref, site, pos, resolved⟩ := mem_entries.mp hit
  obtain ⟨caller, rfl⟩ := Prod.mk.inj pos
  have refs := (shape.nodes n present).2.1
  obtain ⟨_, ⟨child, _, reaches, _, _⟩, _⟩ :=
    refs (.function, ref) (List.mem_append_left _ site.edge)
  have same := unique_key shape.unique.2.2.1 reaches.2 (resolve_found resolved) rfl
  exact ⟨n, present, caller, ref, child, site, site.edge, reaches, (Prod.mk.inj same).2⟩

namespace Fixture

/-! Hand transcription of tests/fixtures/authority_ceiling/direct.vvair.
At @18, instruction 0 of function 1 is `call 1 0 0`. Its destination local
is 1 and the callee index is 0. The digest and signature token below are
fixture conventions, with both functions in one scope. -/
private def scope : UnitKey :=
  ⟨"fixture/direct.vvair",
   "sha256:f2631fcde17b7b6255b55c72ffee9ad4ede306337311f4d5dd59dd946994c838"⟩

def decodedCalls : List Call :=
  [⟨⟨scope, "app::close", .function⟩, 0, ⟨scope, "provider::release", .function⟩⟩]

def release : Id := ⟨scope, "provider::release", .function⟩
private def app : Id := ⟨scope, "app::close", .function⟩
private def ty (unit : UnitKey) (i : Nat) : Id := ⟨unit, "t" ++ toString i, .cleanup⟩
private def fileRow : Row := [.close "file_close" (by decide +kernel)]
private def sig : String := "(t7:File)->t0:()"

-- Reuse the same graph at a different artifact identity for the re-emission control.
def graphFor (unit : UnitKey) (callee : Id) : Graph :=
  initial ([
    ⟨{ release with scope := unit }, .defined sig (some fileRow) [⟨0, .drop (ty unit 7)⟩]⟩,
    ⟨{ app with scope := unit }, .defined sig (some fileRow) [⟨0, .call callee⟩]⟩] ++
    ((List.range 7).map fun i => ⟨ty unit i, .cleanup [] .scalar⟩) ++
    [⟨ty unit 7, .cleanup [] (.resource .file)⟩])

def rowsFor (unit : UnitKey) : Assignment :=
  [({ release with scope := unit }, fileRow), ({ app with scope := unit }, fileRow)] ++
  ((List.range 7).map fun i => (ty unit i, [])) ++ [(ty unit 7, fileRow)]

def fixture := graphFor scope
def rows := rowsFor scope

-- Preserve both declarations, the ten rows and the independently supplied
-- call. Change only the graph operand from provider::release to app::close.
theorem original :
    Exact decodedCalls (fixture release) ∧ checkEffects (fixture release) rows = true := by
  decide +kernel

theorem same_row_swap :
    release ≠ app ∧
    (summaryAt (fixture app) rows release).map Summary.effects = some fileRow ∧
    (summaryAt (fixture app) rows app).map Summary.effects = some fileRow ∧
    checkEffects (fixture app) rows = true ∧ ¬ Exact decodedCalls (fixture app) := by
  decide +kernel

theorem inventory_controls :
    ¬ Exact [] (fixture release) ∧
    ¬ Exact decodedCalls (initial []) ∧
    ¬ Exact [⟨app, 1, release⟩] (fixture release) ∧
    ¬ Exact [⟨release, 0, release⟩] (fixture release) ∧
    ¬ Exact [⟨app, 0, { release with scope := ⟨scope.principal, "other"⟩ }⟩] (fixture release) ∧
    ¬ Exact (decodedCalls ++ decodedCalls) (fixture release) ∧
    ¬ Exact decodedCalls { fixture release with nodes := (fixture release).nodes ++
      (fixture release).nodes } ∧
    ¬ Exact [] { fixture release with aliases := [] } := by
  decide +kernel

-- Synthetic alias control. The reference stays fixed while its destination changes.
private def aliased (dest : Id) : Graph :=
  let ref : Id := ⟨scope, "alias", .function⟩
  let g := fixture ref
  { g with aliases := (ref, dest) :: g.aliases }

theorem alias_target :
    Exact decodedCalls (aliased release) ∧ ¬ Exact decodedCalls (aliased app) ∧
    checkEffects (aliased release) rows = true ∧ checkEffects (aliased app) rows = true := by
  decide +kernel

end Fixture
end Vva.UnitEffects.Direct
