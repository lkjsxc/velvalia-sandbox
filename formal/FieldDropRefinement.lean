import UnitEffects
import UnitEffectsCheck
import TypedDropRefinement

/-!
Each function drops whole locals or follows an ordered path through records,
literal array slots and enum payloads. An independent decoder supplies the
artifact's scope, ordered local tables by owner, type and payload order, and
every Drop/DropIf in body order, numbered from zero among *all* instructions.
Include dormant sites. Reject destructors, other places and unsupported
field types. The graph covers that same domain.

L1 retains a cleanup reference but erases the place. An untrusted claim must
therefore retain the operand before erasure. Compare it to the decoded operand
and its erasure to the actual graph inventory. This proves correspondence of
the supplied data, not decoding, authentication, ownership, or execution.
Require L1 separately on this same graph for unique aliases and effect closure.
-/
namespace Vva.UnitEffects.FieldDrop

inductive Leaf where
  | scalar | file | readFile
  deriving DecidableEq

def Leaf.shape : Leaf → Shape
  | .scalar => .scalar
  | .file => .resource .file
  | .readFile => .resource .readFile

inductive Ty where
  | leaf (kind : Leaf)
  | record (fields : List Nat)
  | array (element extent : Nat)
  | enumeration (variants : List (List Nat))
  | box (element : Nat)
  | ref (referent : Nat)
  deriving DecidableEq

inductive Step where
  | field (index : Nat)
  | variant (tag index : Nat)
  deriving DecidableEq

structure Drop where
  owner : String
  ordinal : Nat
  conditional : Bool
  root : Nat
  path : List Step
  deriving DecidableEq

def Drop.position (s : Drop) := (s.owner, s.ordinal)

structure Decoded where
  scope : UnitKey
  locals : List (String × List Nat)
  types : List Ty
  drops : List Drop

def Decoded.key (d : Decoded) (i : Nat) : Id := ⟨d.scope, "t" ++ toString i, .cleanup⟩

structure Claim where
  drop : Drop
  ref : Id

def Claim.erase (scope : UnitKey) (c : Claim) : TypedDrop.Entry :=
  ⟨(⟨scope, c.drop.owner, .function⟩, c.drop.ordinal), c.drop.conditional, c.ref⟩

-- The type inventory and the site check use the same ordered body comparison.
def Matches (key : Nat → Id) (g : Graph) (t : Ty) (body : Body) : Prop :=
  match t with
  | .leaf p => body = .cleanup [] p.shape
  | .record fs => ∃ refs, body = .cleanup [] (.struct refs) ∧
      refs.map g.resolve = fs.map (some ∘ key)
  | .array k len => ∃ ref, body = .cleanup [] (.array len ref) ∧
      g.resolve ref = some (key k)
  | .enumeration vs => ∃ refs, body = .cleanup [] (.enumeration refs) ∧
      refs.map (List.map g.resolve) = vs.map (List.map (some ∘ key))
  | .box k => ∃ ref, body = .cleanup [] (.box ref) ∧ g.resolve ref = some (key k)
  | .ref k => ∃ ref, body = .cleanup [] (.ref ref) ∧ g.resolve ref = some (key k)

def fits (key : Nat → Id) (g : Graph) : Ty → Body → Bool
  | .leaf .scalar, .cleanup [] .scalar
  | .leaf .file, .cleanup [] (.resource .file)
  | .leaf .readFile, .cleanup [] (.resource .readFile) => true
  | .record fs, .cleanup [] (.struct refs) =>
    decide (refs.map g.resolve = fs.map (some ∘ key))
  | .array k len, .cleanup [] (.array count ref) =>
    decide (len = count ∧ g.resolve ref = some (key k))
  | .enumeration vs, .cleanup [] (.enumeration refs) =>
    decide (refs.map (List.map g.resolve) = vs.map (List.map (some ∘ key)))
  | .box k, .cleanup [] (.box ref)
  | .ref k, .cleanup [] (.ref ref) => decide (g.resolve ref = some (key k))
  | _, _ => false

theorem fits_sound {key : Nat → Id} {g : Graph} {t : Ty} {body : Body} (h : fits key g t body = true) :
    Matches key g t body := by
  unfold fits at h
  split at h
  · rfl
  · rfl
  · rfl
  · exact ⟨_, rfl, of_decide_eq_true h⟩
  · obtain ⟨rfl, resolved⟩ := of_decide_eq_true h
    exact ⟨_, rfl, resolved⟩
  all_goals first | exact ⟨_, rfl, of_decide_eq_true h⟩ | contradiction

/-- The reference exists at every extent. A positive extent has one
owning edge in L1, shared by every legal literal slot. -/
theorem Matches.array {key : Nat → Id} {g : Graph} {parent : Node} {k len : Nat}
    (h : Matches key g (.array k len) parent.body) :
    ∃ ref, parent.body = .cleanup [] (.array len ref) ∧ g.resolve ref = some (key k) ∧
      parent.references = [(.cleanup, ref)] ∧
      parent.edges = (if len = 0 then [] else [(.cleanup, ref)]) := by
  obtain ⟨ref, body, resolved⟩ := h
  refine ⟨ref, body, resolved, ?_⟩
  rw [Node.references, Node.edges, body]
  cases len <;> exact ⟨rfl, rfl⟩

/-- An in-bounds projection rules out the zero-edge case. -/
theorem Matches.array_slot {key : Nat → Id} {g : Graph} {parent : Node} {k len j : Nat}
    (h : Matches key g (.array k len) parent.body) (inside : j < len) :
    ∃ ref, parent.body = .cleanup [] (.array len ref) ∧
      parent.edges = [(.cleanup, ref)] ∧ g.resolve ref = some (key k) := by
  obtain ⟨ref, shape, resolved, _, edges⟩ := h.array (parent := parent)
  rw [if_neg (Nat.ne_of_gt (Nat.zero_lt_of_lt inside))] at edges
  exact ⟨ref, shape, edges, resolved⟩

/-- Index into the actual edge list before resolving the selected alias.
The empty destructor list makes the field and edge ordinals coincide. -/
theorem Matches.edge {key : Nat → Id} {g : Graph} {parent : Node} {fs : List Nat} {j k : Nat}
    (h : Matches key g (.record fs) parent.body) (slot : fs[j]? = some k) :
    ∃ ref, parent.edges[j]? = some (.cleanup, ref) ∧ g.resolve ref = some (key k) := by
  obtain ⟨refs, body, keys⟩ := h
  have atIndex := congrArg (fun xs => xs[j]?) keys
  simp only [List.getElem?_map, slot] at atIndex
  cases pos : refs[j]? with
  | none => rw [pos] at atIndex; contradiction
  | some ref =>
    rw [pos] at atIndex
    refine ⟨ref, ?_, Option.some.inj atIndex⟩
    simp [Node.edges, body, Shape.children, List.getElem?_map, pos]

/-- Each preceding variant contributes its entire width, including zero.
The offset is derived from the measured payloads, never supplied by L1. -/
def offset {α : Type} (vs : List (List α)) (tag j : Nat) :=
  (vs.take tag).flatten.length + j

theorem flatten_slot {α : Type} {vs : List (List α)} {fs : List α}
    {tag j : Nat} {x : α} (variant : vs[tag]? = some fs) (field : fs[j]? = some x) :
    vs.flatten[offset vs tag j]? = some x := by
  have split := (List.take_append_drop tag vs).symm
  rw [List.drop_eq_getElem?_toList_append, variant] at split
  have flat := congrArg List.flatten split
  simp only [List.flatten_append, Option.toList, List.singleton_append, List.flatten_cons] at flat
  obtain ⟨inside, _⟩ := List.getElem?_eq_some_iff.mp field
  rw [flat, offset, List.getElem?_append_right (Nat.le_add_right _ _),
    Nat.add_sub_cancel_left, List.getElem?_append_left inside, field]

/-- Match both nested positions before relating the raw reference to the
flattened cleanup edge. An empty or repeated payload still owns a tag. -/
theorem Matches.variant {key : Nat → Id} {g : Graph} {parent : Node}
    {vs : List (List Nat)} {fs : List Nat} {tag j k : Nat}
    (h : Matches key g (.enumeration vs) parent.body)
    (variant : vs[tag]? = some fs) (field : fs[j]? = some k) :
    ∃ refs payload ref, parent.body = .cleanup [] (.enumeration refs) ∧
      refs[tag]? = some payload ∧ payload[j]? = some ref ∧
      parent.edges[offset vs tag j]? = some (.cleanup, ref) ∧ g.resolve ref = some (key k) := by
  obtain ⟨refs, body, keys⟩ := h
  have widths := congrArg (fun xs => (xs.take tag).flatten.length) keys
  simp only [← List.map_take, ← List.map_flatten, List.length_map] at widths
  have row := congrArg (fun xs => xs[tag]?) keys
  simp only [List.getElem?_map, variant, Option.map_some] at row
  obtain ⟨payload, pos, same⟩ := Option.map_eq_some'.mp row
  have slot := congrArg (fun xs => xs[j]?) same
  simp only [List.getElem?_map, field, Option.map_some] at slot
  obtain ⟨ref, index, resolved⟩ := Option.map_eq_some'.mp slot
  refine ⟨refs, payload, ref, body, pos, index, ?_, resolved⟩
  have flat := flatten_slot pos index
  unfold offset at flat
  rw [widths] at flat
  simp only [Node.edges, body, Shape.children, List.map_nil, List.nil_append,
    List.getElem?_map, offset, flat, Option.map_some']

/-- The site check visits the body of every selected slot, including
intermediate aggregates and the endpoint. It never follows a graph-supplied
index to choose the next type. -/
def Decoded.read (d : Decoded) (g : Graph) (i : Nat) : Option Ty :=
  match d.types[i]?, g.node (d.key i) with
  | some t, some n => if fits d.key g t n.body then some t else none
  | _, _ => none

theorem Decoded.read_sound {d : Decoded} {g : Graph} {i : Nat} {t : Ty}
    (h : d.read g i = some t) :
    d.types[i]? = some t ∧ ∃ n, g.node (d.key i) = some n ∧ Matches d.key g t n.body := by
  unfold Decoded.read at h
  split at h
  · split at h
    · cases Option.some.inj h
      exact ⟨by assumption, _, by assumption, fits_sound (by assumption)⟩
    · contradiction
  · contradiction

-- A reference and a zero-length array still require a resolved type.
def Ty.children : Ty → List Nat
  | .record fs => fs
  | .enumeration vs => vs.flatten
  | .array _ 0 => []
  | .array k _ | .box k => [k]
  | .leaf _ | .ref _ => []

/-- Check every immediate owning child, including siblings never projected. -/
def Aggregate (d : Decoded) (g : Graph) (parent : Node) (t : Ty) :=
  fits d.key g t parent.body = true ∧ ∀ k ∈ t.children, (d.read g k).isSome = true

instance (d : Decoded) (g : Graph) (parent : Node) (t : Ty) :
    Decidable (Aggregate d g parent t) := by
  unfold Aggregate
  infer_instance

/-- The wire operand is `field j` for both kinds of parent. Select from
the decoded type without expanding an array into a list of copies. -/
def Ty.field? (t : Ty) (j : Nat) : Option Nat :=
  match t with
  | .record fs => fs[j]?
  | .array k len => if j < len then some k else none
  | _ => none

theorem Ty.field_cases {t : Ty} {j k : Nat} (h : t.field? j = some k) :
    (∃ fs, t = .record fs ∧ fs[j]? = some k) ∨
    (∃ len, t = .array k len ∧ j < len) := by
  unfold Ty.field? at h
  split at h
  · exact .inl ⟨_, rfl, h⟩
  · split at h
    · cases Option.some.inj h
      exact .inr ⟨_, rfl, by assumption⟩
    · contradiction
  · contradiction

/-- Both the measured rows and the typed inventory follow the path from
the local outwards. Even an empty suffix requires a real type slot. -/
def select (read : Nat → Option Ty) (i : Nat) : List Step → Option Nat
  | [] => (read i).map fun _ => i
  | .field j :: rest => do
    let ty ← read i
    select read (← ty.field? j) rest
  | .variant tag j :: rest => do
    let .enumeration vs ← read i | none
    let fs ← vs[tag]?
    select read (← fs[j]?) rest

/-- Out-of-range literals stop before the suffix, including every literal
at length zero. An in-range slot continues at the measured element type. -/
theorem select_array {read : Nat → Option Ty} {i j k len : Nat} {rest : List Step}
    (row : read i = some (.array k len)) :
    select read i (.field j :: rest) = (if j < len then select read k rest else none) := by
  rw [select, row]
  change (if j < len then some k else none).bind (fun next => select read next rest) = _
  split <;> rfl

def Exact (d : Decoded) (cs : List Claim) (g : Graph) :=
  (d.drops.map Drop.position).Nodup ∧ cs.map Claim.drop = d.drops ∧
  cs.map (Claim.erase d.scope) = TypedDrop.inventory g ∧
  (d.locals.map Prod.fst).Nodup ∧
  ∀ c ∈ cs, ∃ locals ∈ d.locals.lookup c.drop.owner, ∃ i ∈ locals[c.drop.root]?,
    ∃ t ∈ d.types[i]?, ∃ parent ∈ g.node (d.key i), Aggregate d g parent t ∧
      ∃ k ∈ select (d.read g) i c.drop.path, g.resolve c.ref = some (d.key k)

instance (d : Decoded) (cs : List Claim) (g : Graph) : Decidable (Exact d cs g) := by
  unfold Exact
  infer_instance

variable {d : Decoded} {cs : List Claim} {g : Graph} {s : Drop} {c : Claim}
  {parent : Node} {fs : List Nat} {j k : Nat}

/-- Equality of place follows from owner and ordinal, even if sibling keys coincide. -/
theorem Exact.preserves_place (h : Exact d cs g) (member : s ∈ d.drops)
    (claim : c ∈ cs) (same : c.drop.position = s.position) : c.drop = s := by
  have hit : c.drop ∈ d.drops := h.2.1 ▸ List.mem_map_of_mem claim
  exact unique_key h.1 hit member same

/-- The j-th actual L1 edge, including alias resolution, for any field. -/
theorem Aggregate.child (h : Aggregate d g parent (.record fs)) (slot : fs[j]? = some k) :
    ∃ ref child t, parent.edges[j]? = some (.cleanup, ref) ∧
      g.resolve ref = some (d.key k) ∧ g.node (d.key k) = some child ∧
      Resolves g ref child ∧ child.key = d.key k ∧ d.types[k]? = some t ∧
      Matches d.key g t child.body := by
  obtain ⟨ref, indexed, resolved⟩ := (fits_sound h.1).edge (parent := parent) slot
  have read := (Option.some_get (h.2 k (List.mem_of_getElem? slot))).symm
  obtain ⟨ty, child, found, body⟩ := Decoded.read_sound read
  obtain ⟨inside, key⟩ := node_found found
  refine ⟨ref, child, _, indexed, resolved, found, ⟨inside, ?_⟩, key, ty, body⟩
  rw [key]
  exact resolve_found resolved

/-- Recover the original owner, local and root type before following a
path. Ordinals are local to each function. -/
theorem Exact.site (h : Exact d cs g) (member : s ∈ d.drops) :
    ∃ c ∈ cs, c.drop = s ∧ ∃ n ∈ g.nodes, n.key = ⟨d.scope, s.owner, .function⟩ ∧
    TypedDrop.DropsAt n s.ordinal s.conditional c.ref ∧ (.cleanup, c.ref) ∈ n.edges ∧
    ∃ locals i t parent k, d.locals.lookup s.owner = some locals ∧
      locals[s.root]? = some i ∧ d.types[i]? = some t ∧
      g.node (d.key i) = some parent ∧ Aggregate d g parent t ∧
      select (d.read g) i s.path = some k ∧ g.resolve c.ref = some (d.key k) := by
  rw [← h.2.1] at member
  obtain ⟨c, claim, same⟩ := List.mem_map.mp member
  have erased : Claim.erase d.scope c ∈ TypedDrop.inventory g := by
    rw [← h.2.2.1]
    exact List.mem_map_of_mem claim
  obtain ⟨n, present, entry⟩ := List.mem_flatMap.mp erased
  obtain ⟨key, site⟩ := TypedDrop.site_of_entry entry
  obtain ⟨ls, locals, i, root, t, ty, parent, found, agg, k, selected, target⟩ := h.2.2.2.2 c claim
  subst s
  exact ⟨c, claim, rfl, n, present, key, site, site.edge, ls, i, t, parent, k,
    locals, root, ty, found, agg, selected, target⟩

/-- A whole drop reaches the aggregate itself, including all payloads
of an enum in this static description. -/
theorem Exact.whole (h : Exact d cs g) (member : s ∈ d.drops) (whole : s.path = []) :
    ∃ c ∈ cs, c.drop = s ∧ ∃ n ∈ g.nodes, n.key = ⟨d.scope, s.owner, .function⟩ ∧
    TypedDrop.DropsAt n s.ordinal s.conditional c.ref ∧ (.cleanup, c.ref) ∈ n.edges ∧
    ∃ locals i t parent, d.locals.lookup s.owner = some locals ∧
      locals[s.root]? = some i ∧ d.types[i]? = some t ∧
      g.resolve c.ref = some (d.key i) ∧ g.node (d.key i) = some parent ∧
      Resolves g c.ref parent ∧ parent.key = d.key i ∧ Aggregate d g parent t := by
  obtain ⟨c, claim, same, n, present, key, site, edge, ls, i, t, parent, k, locals, root, ty,
    found, agg, selected, target⟩ := h.site member
  rw [whole, select] at selected
  obtain ⟨_, _, rfl⟩ := Option.map_eq_some'.mp selected
  obtain ⟨inside, parentKey⟩ := node_found found
  refine ⟨c, claim, same, n, present, key, site, edge, ls, i, t, parent, locals, root, ty,
    target, found, ⟨inside, ?_⟩, parentKey, agg⟩
  rw [parentKey]
  exact resolve_found target

/-- The literal field selects record edge j or the sole array edge.
The action and edge can use different aliases for the same typed node. -/
theorem Exact.projected (h : Exact d cs g) (member : s ∈ d.drops) (proj : s.path = [.field j]) :
    ∃ c ∈ cs, c.drop = s ∧ ∃ n ∈ g.nodes, n.key = ⟨d.scope, s.owner, .function⟩ ∧
    TypedDrop.DropsAt n s.ordinal s.conditional c.ref ∧ (.cleanup, c.ref) ∈ n.edges ∧
    ∃ locals i k parent ref child t, d.locals.lookup s.owner = some locals ∧
      locals[s.root]? = some i ∧ d.types[k]? = some t ∧ g.node (d.key i) = some parent ∧
      ((∃ fs, d.types[i]? = some (.record fs) ∧ fs[j]? = some k ∧
          parent.edges[j]? = some (.cleanup, ref)) ∨
        (∃ len, d.types[i]? = some (.array k len) ∧ j < len ∧
          parent.body = .cleanup [] (.array len ref) ∧ parent.edges = [(.cleanup, ref)])) ∧
      g.resolve c.ref = some (d.key k) ∧ g.resolve ref = some (d.key k) ∧
      g.node (d.key k) = some child ∧
      Resolves g c.ref child ∧ Resolves g ref child ∧ child.key = d.key k ∧
      Matches d.key g t child.body := by
  obtain ⟨c, claim, same, n, present, key, site, edge, ls, i, ty, parent, k, locals, root, row,
    found, agg, selected, target⟩ := h.site member
  rw [proj, select] at selected
  obtain ⟨t, read, tail⟩ := Option.bind_eq_some.mp selected
  cases Option.some.inj ((Decoded.read_sound read).1.symm.trans row)
  obtain ⟨idx, slot, hit⟩ := Option.bind_eq_some.mp tail
  rw [select] at hit
  obtain ⟨_, last, rfl⟩ := Option.map_eq_some'.mp hit
  obtain ⟨endpoint, child, node, body⟩ := Decoded.read_sound last
  obtain ⟨inside, childKey⟩ := node_found node
  have reaches : Resolves g c.ref child := ⟨inside, childKey.symm ▸ resolve_found target⟩
  rcases Ty.field_cases slot with ⟨fs, rfl, pos⟩ | ⟨len, rfl, bound⟩
  · obtain ⟨ref, indexed, resolved⟩ := (fits_sound agg.1).edge (parent := parent) pos
    refine ⟨c, claim, same, n, present, key, site, edge, ls, i, idx, parent, ref, child, _,
      locals, root, endpoint, found, .inl ⟨fs, row, pos, indexed⟩, target, resolved, node,
      reaches, ⟨inside, ?_⟩, childKey, body⟩
    rw [childKey]
    exact resolve_found resolved
  · obtain ⟨ref, shape, edges, resolved⟩ :=
      (fits_sound agg.1).array_slot (parent := parent) bound
    refine ⟨c, claim, same, n, present, key, site, edge, ls, i, idx, parent, ref, child, _,
      locals, root, endpoint, found, .inr ⟨len, row, bound, shape, edges⟩, target, resolved, node,
      reaches, ⟨inside, ?_⟩, childKey, body⟩
    rw [childKey]
    exact resolve_found resolved

namespace Fixture

/-! Run `velvalia check formal/fixtures/field-drop.vvair` to check the pinned
input. In release, unit precedes both drops.
Instruction 1 (@12:1) drops the right File. Instruction 2 (@13:1) drops the
record. Its static cleanup includes both File positions and the ReadFile.
The digest label and t-index keys are local conventions. -/
private def scope : UnitKey :=
  ⟨"fixture/field-drop.vvair",
   "sha256:0855b02dee581d36648cfd52d23f0d59e84039f59f98aa4574a206f8dafc3d15"⟩

def decoded : Decoded :=
  ⟨scope, [("release", [9, 0])],
    [.leaf .scalar, .leaf .scalar, .leaf .scalar, .leaf .scalar, .leaf .scalar,
     .leaf .scalar, .leaf .scalar, .leaf .file, .leaf .readFile, .record [7, 7, 8]],
    [⟨"release", 1, false, 0, [.field 1]⟩, ⟨"release", 2, false, 0, []⟩]⟩

private def owner : Id := ⟨scope, "release", .function⟩
private def ty (i : Nat) : Id := ⟨scope, "t" ++ toString i, .cleanup⟩
private def closeRow : Row := [.close "file_close" (by decide +kernel)]

private def claims (j : Nat) (ref : Id) : List Claim :=
  [⟨⟨"release", 1, false, 0, [.field j]⟩, ref⟩, ⟨⟨"release", 2, false, 0, []⟩, ty 9⟩]

private def refs := [ty 7, ty 7, ty 8]
private def file : Body := .cleanup [] (.resource .file)
private def readFile : Body := .cleanup [] (.resource .readFile)

private def graph (target : Id) (children : List Id) (files input : Body) : Graph :=
  initial ([
    ⟨owner, .defined "(t9:Handles)->t0:()" (some closeRow)
      [⟨1, .drop target⟩, ⟨2, .drop (ty 9)⟩]⟩] ++
    ((List.range 7).map fun i => ⟨ty i, .cleanup [] .scalar⟩) ++
    [⟨ty 7, files⟩, ⟨ty 8, input⟩, ⟨ty 9, .cleanup [] (.struct children)⟩])

def rows : Assignment :=
  [(owner, closeRow)] ++ ((List.range 7).map fun i => (ty i, [])) ++
    [(ty 7, closeRow), (ty 8, closeRow), (ty 9, closeRow)]

def originalGraph := graph (ty 7) refs file readFile
def originalClaims := claims 1 (ty 7)

theorem original :
    Exact decoded originalClaims originalGraph ∧ checkEffects originalGraph rows = true := by
  decide +kernel

private def withField (j : Nat) : Decoded :=
  { decoded with drops := [⟨"release", 1, false, 0, [.field j]⟩, ⟨"release", 2, false, 0, []⟩] }

/-- Same-type siblings have identical erasures. A consistent change of both
inputs passes, so an independent decoding is essential. -/
theorem swapped_index :
    (claims 0 (ty 7)).map (Claim.erase scope) = (claims 1 (ty 7)).map (Claim.erase scope) ∧
    ¬ Exact decoded (claims 0 (ty 7)) originalGraph ∧
    ¬ Exact (withField 0) (claims 1 (ty 7)) originalGraph ∧
    Exact (withField 0) (claims 0 (ty 7)) originalGraph ∧
    ¬ Exact (withField 3) (claims 3 (ty 7)) originalGraph := by
  decide +kernel

theorem wrong_resource :
    let selected := graph (ty 7) refs readFile readFile
    let sibling := graph (ty 7) refs file file
    ¬ Exact decoded (claims 1 (ty 7)) selected ∧ checkEffects selected rows = true ∧
    ¬ Exact decoded (claims 1 (ty 7)) sibling ∧ checkEffects sibling rows = true := by
  decide +kernel

theorem wrong_target :
    let changed := graph (ty 8) refs file readFile
    ¬ Exact decoded (claims 1 (ty 8)) changed ∧ checkEffects changed rows = true ∧
    ¬ Exact decoded (claims 1 (ty 7)) changed ∧
    Exact (withField 2) (claims 2 (ty 8)) changed := by
  decide +kernel

theorem child_order :
    let swapped := graph (ty 7) [ty 8, ty 7, ty 7] file readFile
    let omitted := graph (ty 7) [ty 7, ty 8] file readFile
    ¬ Exact decoded (claims 1 (ty 7)) swapped ∧ checkEffects swapped rows = true ∧
    ¬ Exact decoded (claims 1 (ty 7)) omitted ∧ checkEffects omitted rows = true := by
  decide +kernel

private def aliased (k : Nat) : Graph :=
  let ref : Id := ⟨scope, "right", .cleanup⟩
  let g := graph (ty 7) [ty 7, ref, ty 8] file readFile
  { g with aliases := (ref, ty k) :: g.aliases }

theorem child_alias :
    Exact decoded (claims 1 (ty 7)) (aliased 7) ∧ checkEffects (aliased 7) rows = true ∧
    ¬ Exact decoded (claims 1 (ty 7)) (aliased 8) ∧ checkEffects (aliased 8) rows = true := by
  decide +kernel

theorem root_identity :
    let two := { decoded with locals := [("release", [9, 9])] }
    let moved : List Claim := [⟨⟨"release", 1, false, 1, [.field 1]⟩, ty 7⟩, ⟨⟨"release", 2, false, 0, []⟩, ty 9⟩]
    Exact two (claims 1 (ty 7)) originalGraph ∧ ¬ Exact two moved originalGraph ∧
    Exact { two with drops := moved.map Claim.drop } moved originalGraph ∧
    ¬ Exact { decoded with locals := [("release", [7, 0])] } (claims 1 (ty 7)) originalGraph := by
  decide +kernel

end Fixture
end Vva.UnitEffects.FieldDrop
