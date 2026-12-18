import ScopedDeclarations

/-!
Drop correspondence for the measured standalone velvalia IR layouts.
Start at the physical instruction, before L1 erases the place. A complete
cleanup table alone does not tell us which entry that instruction uses.
The same scoped check supplies the owner, exact action, alias resolution,
type row and unique cleanup body. No supplied effect row selects a type.

The stored checker supplies well-typed input. The authorized pin, stable
private file, hashing and faithful quotation remain external. This reader
covers drop and drop-if on roots, records, fixed arrays and variants in the
measured fragment. The conditional bit identifies the opcode. An L1 trace
is static evidence, with no claim about execution or liveness.
-/
namespace Vva.UnitEffects.Coverage

/-- A successful scan fixes even operands that disappear in the graph.
The independently checked scope is separate from this list equality. -/
theorem Covered.bodies_eq {lines : List String} {c d : Inventory}
    (left : Covered lines c) (right : Covered lines d) : c.bodies = d.bodies := by
  obtain ⟨raw, read, len, cover⟩ := left
  obtain ⟨_, other, size, matchBody⟩ := right
  cases Option.some.inj (read.symm.trans other)
  apply List.ext_getElem (len.trans size.symm)
  intro i ci di
  have bound : i < raw.length := len ▸ ci
  have hit := List.getElem?_eq_getElem bound
  obtain ⟨⟨_, _, _, _, xs⟩, x, xn, xr, xd, xl, xc, xcAt⟩ := cover i _ hit
  obtain ⟨⟨_, _, _, _, ys⟩, y, yn, yr, yd, yl, yc, ycAt⟩ := matchBody i _ hit
  rw [Option.some.inj ((List.getElem?_eq_getElem ci).symm.trans x),
    Option.some.inj ((List.getElem?_eq_getElem di).symm.trans y)]
  rw [Block.mk.injEq]
  refine ⟨xn.trans yn.symm, xr.trans yr.symm, xd.trans yd.symm, xl.trans yl.symm, ?_⟩
  apply List.ext_getElem (xc.trans yc.symm)
  intro j xj yj
  have inside : j < raw[i].code.length := xc ▸ xj
  have slot := List.getElem?_eq_getElem inside
  obtain ⟨_, a, pa⟩ := xcAt j _ slot
  obtain ⟨_, b, pb⟩ := ycAt j _ slot
  cases Option.some.inj (pa.symm.trans pb)
  exact Option.some.inj ((List.getElem?_eq_getElem xj).symm.trans
    (a.trans (b.symm.trans (List.getElem?_eq_getElem yj))))

end Vva.UnitEffects.Coverage

namespace Vva.UnitEffects.Scoped
open Coverage

/-- A field index is relative to its own parent row. Keep repeated type
slots and stop only at an existing type, including for a whole drop. -/
inductive Selection (types : List String) : Nat → List FieldDrop.Step → Nat → Prop where
  | root {i row} (pos : types[i]? = some row) : Selection types i [] i
  | field {i row fs j next rest k} (pos : types[i]? = some row)
      (record : cleanupType row = some (.record fs)) (slot : fs[j]? = some next)
      (tail : Selection types next rest k) : Selection types i (.field j :: rest) k
  | array {i row j next len rest k} (pos : types[i]? = some row)
      (arrayType : cleanupType row = some (.array next len)) (inside : j < len)
      (tail : Selection types next rest k) : Selection types i (.field j :: rest) k
  | variant {i row vs tag fs j next rest k} (pos : types[i]? = some row)
      (enum : cleanupType row = some (.enumeration vs)) (payload : vs[tag]? = some fs)
      (slot : fs[j]? = some next) (tail : Selection types next rest k) :
      Selection types i (.variant tag j :: rest) k

def Place (types : List String) (f : Framing.Function) (root : Nat)
    (path : List FieldDrop.Step) (k : Nat) : Prop :=
  ∃ name i, f.locals[root]? = some (name, i) ∧ Selection types i path k

variable {types : List String} {f : Framing.Function} {root i j k : Nat} {path : List FieldDrop.Step}

private theorem selection_type
    (chosen : FieldDrop.select (fun n => types[n]?.bind cleanupType) i path = some k) :
    Selection types i path k ∧ ∃ row, types[k]? = some row := by
  induction path generalizing i with
  | nil =>
    rw [FieldDrop.select] at chosen
    obtain ⟨_, read, rfl⟩ := Option.map_eq_some'.mp chosen
    obtain ⟨row, pos, _⟩ := Option.bind_eq_some.mp read
    exact ⟨.root pos, row, pos⟩
  | cons projection rest ih =>
    cases projection with
    | field j =>
      rw [FieldDrop.select] at chosen
      obtain ⟨ty, read, step⟩ := Option.bind_eq_some.mp chosen
      obtain ⟨_, pos, parsed⟩ := Option.bind_eq_some.mp read
      obtain ⟨_, slot, tail⟩ := Option.bind_eq_some.mp step
      obtain ⟨walk, endpoint⟩ := ih tail
      rcases FieldDrop.Ty.field_cases slot with ⟨_, rfl, index⟩ | ⟨_, rfl, inside⟩
      · exact ⟨.field pos parsed index walk, endpoint⟩
      · exact ⟨.array pos parsed inside walk, endpoint⟩
    | variant tag j =>
      rw [FieldDrop.select] at chosen
      obtain ⟨ty, read, step⟩ := Option.bind_eq_some.mp chosen
      obtain ⟨_, pos, parsed⟩ := Option.bind_eq_some.mp read
      cases ty with
      | enumeration vs =>
        obtain ⟨_, payload, fields⟩ := Option.bind_eq_some.mp step
        obtain ⟨_, slot, tail⟩ := Option.bind_eq_some.mp fields
        obtain ⟨walk, endpoint⟩ := ih tail
        exact ⟨.variant pos parsed payload slot walk, endpoint⟩
      | _ => contradiction

theorem place_type (selected : dropIndex types f.block.locals root path = some k) :
    Place types f root path k ∧ ∃ row, types[k]? = some row := by
  obtain ⟨idx, localType, rest⟩ := Option.bind_eq_some.mp selected
  change (f.locals.map Prod.snd)[root]? = some idx at localType
  rw [List.getElem?_map] at localType
  obtain ⟨⟨name, n⟩, pos, rfl⟩ := Option.map_eq_some'.mp localType
  obtain ⟨walk, endpoint⟩ := selection_type rest
  exact ⟨⟨name, n, pos, walk⟩, endpoint⟩

variable {pin : UnitKey} {text line loc : String} {l : Framing.Layout} {conditional : Bool}
  {c : Inventory} {cs : List FieldDrop.Claim} {ds : List Decl} {g : Graph} {a : Assignment}

/-- The single action at this ordinal fixes both the opcode and the raw
reference. That reference may be an alias. It resolves to the unique node
for the selected type slot, with a body fixed by Cleanup.Bound.shape. -/
theorem drop (m : Framing.Measured pin l) (h : check pin text c cs ds g a = true)
    (fn : l.functions[i]? = some f) (slot : f.code[j]? = some line)
    (op : parseLine (l.functions.map Framing.Function.name) line =
      some (loc, .drop conditional root path)) :
    (linesOf text)[(l.beforeCode i f).length + j]? = some line ∧
    ∃ d n ref k row child,
      Bound pin l.types (l.functions.map Framing.Function.name) ds g i f.block d n ∧
      dropIndex l.types f.block.locals root path = some k ∧ Place l.types f root path k ∧
      TypedDrop.DropsAt n j conditional ref ∧ (.cleanup, ref) ∈ n.edges ∧
      (∀ mode other, TypedDrop.DropsAt n j mode other → mode = conditional ∧ other = ref) ∧
      g.resolve ref = some (Cleanup.key pin k) ∧ Resolves g ref child ∧
      Framing.TypeAt (linesOf text) l.types k row ∧ Cleanup.Bound pin l.types g k row child := by
  obtain ⟨d, n, sites, owner, body, forward, _⟩ := actions m h fn
  obtain ⟨physical, _, _, parsed, atSite⟩ := forward j line slot
  cases Option.some.inj (parsed.symm.trans op)
  obtain ⟨ref, k, single, selected, resolved⟩ := atSite
  obtain ⟨place, ty, pos⟩ := place_type (f := f) selected
  have site : TypedDrop.DropsAt n j conditional ref := by
    have hit : (⟨j, if conditional then .dropIf ref else .drop ref⟩ : Site) ∈
        Sites.atOrdinal sites j := by
      rw [single]
      exact List.mem_cons_self
    exact ⟨_, _, _, body, (List.mem_filter.mp hit).1⟩
  have shape := (measured m h).2.1.shape
  obtain ⟨_, ⟨child, _, reaches, _, _⟩, _⟩ :=
    (shape.nodes n owner.present).2.1 (.cleanup, ref) (List.mem_append_left _ site.edge)
  have key : child.key = Cleanup.key pin k :=
    (Prod.mk.inj (unique_key shape.unique.2.2.1 reaches.2 (resolve_found resolved) rfl)).2
  obtain ⟨idx, row, actual, bound⟩ :=
    (cleanups m h).2 child reaches.1 (by rw [key]; rfl)
  cases bound.index k ty pos key.symm
  refine ⟨physical, d, n, ref, k, row, child, owner, selected, place, site, site.edge,
    ?_, resolved, reaches, actual, bound⟩
  rintro mode other ⟨_, _, _, eq, member⟩
  rw [body] at eq
  cases eq
  have hit : (⟨j, if mode then .dropIf other else .drop other⟩ : Site) ∈
      Sites.atOrdinal sites j :=
    List.mem_filter.mpr ⟨member, by simp⟩
  rw [single, List.mem_singleton] at hit
  cases mode <;> cases conditional <;> cases hit <;> exact ⟨rfl, rfl⟩

/-- Fix the exact body from the decoded type at a known table slot. -/
theorem shape_at {n : Node} {row : String} {ty : FieldDrop.Ty}
    (bound : Cleanup.Bound pin types g k row n) (decoded : types[k]?.bind cleanupType = some ty) :
    Cleanup.Matches pin g ty n.body := by
  obtain ⟨t, read, shape⟩ := bound.shape
  have parsed : types[k]?.bind cleanupType = some t :=
    Option.bind_eq_some.mpr ⟨row, bound.slot, read⟩
  cases Option.some.inj (parsed.symm.trans decoded)
  exact shape

/-- A whole array has the measured extent and element even at length zero.
The non-owning reference then still reaches the measured element node. -/
theorem array_binding (m : Framing.Measured pin l) (h : check pin text c cs ds g a = true)
    {parent : Node} {row element : String} {len : Nat}
    (bound : Cleanup.Bound pin l.types g i row parent)
    (read : l.types[i]?.bind cleanupType = some (.array k len))
    (slot : l.types[k]? = some element) :
    ∃ ref child, parent.body = .cleanup [] (.array len ref) ∧
      parent.references = [(.cleanup, ref)] ∧
      parent.edges = (if len = 0 then [] else [(.cleanup, ref)]) ∧
      g.resolve ref = some (Cleanup.key pin k) ∧ Resolves g ref child ∧
      Framing.TypeAt (linesOf text) l.types k element ∧
      Cleanup.Bound pin l.types g k element child := by
  obtain ⟨ref, shape, resolved, refs, edges⟩ :=
    FieldDrop.Matches.array (parent := parent) (shape_at bound read)
  obtain ⟨child, target⟩ := (cleanups m h).1 _ _ bound.required slot
  refine ⟨ref, child, shape, refs, edges, resolved, ⟨target.present, ?_⟩, ?_, target⟩
  · rw [target.target]
    exact resolve_found resolved
  · rw [(measured m h).1]
    exact Framing.type_row slot

/-- Each step names its own physical type row and selected edge. A tail
starts at the very node reached by that edge. The empty path leaves the
node unchanged, so the last node is also the drop action's target. -/
inductive Walk (pin : UnitKey) (text : String) (types : List String) (g : Graph) :
    Nat → Node → List FieldDrop.Step → Nat → Node → Prop where
  | root {i row n} (physical : Framing.TypeAt (linesOf text) types i row)
      (bound : Cleanup.Bound pin types g i row n) : Walk pin text types g i n [] i n
  | field {i row parent fs j next ref child rest k last}
      (physical : Framing.TypeAt (linesOf text) types i row)
      (bound : Cleanup.Bound pin types g i row parent)
      (record : cleanupType row = some (.record fs)) (slot : fs[j]? = some next)
      (indexed : parent.edges[j]? = some (.cleanup, ref))
      (resolved : g.resolve ref = some (Cleanup.key pin next)) (reaches : Resolves g ref child)
      (tail : Walk pin text types g next child rest k last) :
      Walk pin text types g i parent (.field j :: rest) k last
  | array {i row parent j next len ref child rest k last}
      (physical : Framing.TypeAt (linesOf text) types i row)
      (bound : Cleanup.Bound pin types g i row parent)
      (arrayType : cleanupType row = some (.array next len)) (inside : j < len)
      (shape : parent.body = .cleanup [] (.array len ref))
      (sole : parent.edges = [(.cleanup, ref)])
      (resolved : g.resolve ref = some (Cleanup.key pin next)) (reaches : Resolves g ref child)
      (tail : Walk pin text types g next child rest k last) :
      Walk pin text types g i parent (.field j :: rest) k last
  | variant {i row parent vs tag fs j next refs payload ref child rest k last}
      (physical : Framing.TypeAt (linesOf text) types i row)
      (bound : Cleanup.Bound pin types g i row parent)
      (enum : cleanupType row = some (.enumeration vs)) (tagged : vs[tag]? = some fs)
      (slot : fs[j]? = some next)
      (shape : parent.body = .cleanup [] (.enumeration refs))
      (rawTag : refs[tag]? = some payload) (rawSlot : payload[j]? = some ref)
      (indexed : parent.edges[FieldDrop.offset vs tag j]? = some (.cleanup, ref))
      (resolved : g.resolve ref = some (Cleanup.key pin next)) (reaches : Resolves g ref child)
      (tail : Walk pin text types g next child rest k last) :
      Walk pin text types g i parent (.variant tag j :: rest) k last

theorem Walk.start {first last : Node} (w : Walk pin text types g i first path k last) :
    ∃ row, Framing.TypeAt (linesOf text) types i row ∧ Cleanup.Bound pin types g i row first := by
  cases w with
  | root physical bound
  | field physical bound _ _ _ _ _ _
  | array physical bound _ _ _ _ _ _ _
  | variant physical bound _ _ _ _ _ _ _ _ _ _ => exact ⟨_, physical, bound⟩

/-- Expose a step at a known numeric type and field position. -/
theorem Walk.step {first last : Node} {fs : List Nat} {next : Nat}
    (w : Walk pin text types g i first (.field j :: path) k last)
    (read : types[i]?.bind cleanupType = some (.record fs)) (slot : fs[j]? = some next) :
    ∃ ref child, first.edges[j]? = some (.cleanup, ref) ∧
      g.resolve ref = some (Cleanup.key pin next) ∧ Resolves g ref child ∧
      Walk pin text types g next child path k last := by
  cases w with
  | field _ bound parsed pos indexed resolved reaches tail =>
    rw [bound.slot] at read
    cases Option.some.inj (parsed.symm.trans read)
    cases Option.some.inj (pos.symm.trans slot)
    exact ⟨_, _, indexed, resolved, reaches, tail⟩
  | array _ bound parsed _ _ _ _ _ _ =>
    rw [bound.slot] at read
    cases Option.some.inj (parsed.symm.trans read)

/-- The slot ordinal stays in the operand. All in-range slots traverse
the sole element edge, even when j is greater than zero. -/
theorem Walk.arrayStep {first last : Node} {len next : Nat}
    (w : Walk pin text types g i first (.field j :: path) k last)
    (read : types[i]?.bind cleanupType = some (.array next len)) :
    j < len ∧ ∃ ref child, first.body = .cleanup [] (.array len ref) ∧
      first.edges = [(.cleanup, ref)] ∧ g.resolve ref = some (Cleanup.key pin next) ∧
      Resolves g ref child ∧ Walk pin text types g next child path k last := by
  cases w with
  | field _ bound parsed _ _ _ _ _ =>
    rw [bound.slot] at read
    cases Option.some.inj (parsed.symm.trans read)
  | array _ bound parsed inside shape sole resolved reaches tail =>
    rw [bound.slot] at read
    cases Option.some.inj (parsed.symm.trans read)
    exact ⟨inside, _, _, shape, sole, resolved, reaches, tail⟩

/-- The tag and field remain observable even when two fields resolve
to the same type. Recover the physical nested reference and its L1 edge. -/
theorem Walk.variantStep {first last : Node} {vs : List (List Nat)} {fs : List Nat}
    {tag next : Nat} (w : Walk pin text types g i first (.variant tag j :: path) k last)
    (read : types[i]?.bind cleanupType = some (.enumeration vs))
    (tagged : vs[tag]? = some fs) (slot : fs[j]? = some next) :
    ∃ refs payload ref child, first.body = .cleanup [] (.enumeration refs) ∧
      refs[tag]? = some payload ∧ payload[j]? = some ref ∧
      first.edges[FieldDrop.offset vs tag j]? = some (.cleanup, ref) ∧
      g.resolve ref = some (Cleanup.key pin next) ∧ Resolves g ref child ∧
      Walk pin text types g next child path k last := by
  cases w with
  | variant _ bound parsed tagPos pos shape rawTag rawSlot indexed resolved reaches tail =>
    rw [bound.slot] at read
    cases Option.some.inj (parsed.symm.trans read)
    cases Option.some.inj (tagPos.symm.trans tagged)
    cases Option.some.inj (pos.symm.trans slot)
    exact ⟨_, _, _, _, shape, rawTag, rawSlot, indexed, resolved, reaches, tail⟩

/-- Build the walk backwards from the already identified endpoint. Its
binding supplies the expanded-table fact for every preceding row. -/
theorem Selection.walk (m : Framing.Measured pin l) (h : check pin text c cs ds g a = true)
    {last : Node} {row : String} (s : Selection l.types i path k)
    (endpoint : Cleanup.Bound pin l.types g k row last) :
    ∃ first, Walk pin text l.types g i first path k last := by
  have lines := (measured m h).1
  induction s with
  | root pos =>
    exact ⟨last, .root (by rw [lines]; exact Framing.type_row endpoint.slot) endpoint⟩
  | field pos record slot _ ih =>
    obtain ⟨child, tail⟩ := ih endpoint
    obtain ⟨_, _, bound⟩ := tail.start
    obtain ⟨parent, initial⟩ := (cleanups m h).1 _ _ endpoint.required pos
    have shape := shape_at initial (Option.bind_eq_some.mpr ⟨_, pos, record⟩)
    obtain ⟨ref, indexed, resolved⟩ := FieldDrop.Matches.edge (parent := parent) shape slot
    refine ⟨parent, .field ?_ initial record slot indexed resolved ⟨bound.present, ?_⟩ tail⟩
    · rw [lines]
      exact Framing.type_row pos
    · rw [bound.target]
      exact resolve_found resolved
  | array pos arrayType inside _ ih =>
    obtain ⟨child, tail⟩ := ih endpoint
    obtain ⟨_, _, bound⟩ := tail.start
    obtain ⟨parent, initial⟩ := (cleanups m h).1 _ _ endpoint.required pos
    have shape := shape_at initial (Option.bind_eq_some.mpr ⟨_, pos, arrayType⟩)
    obtain ⟨ref, body, edges, resolved⟩ :=
      FieldDrop.Matches.array_slot (parent := parent) shape inside
    refine ⟨parent, .array ?_ initial arrayType inside body edges resolved
      ⟨bound.present, ?_⟩ tail⟩
    · rw [lines]
      exact Framing.type_row pos
    · rw [bound.target]
      exact resolve_found resolved
  | variant pos enum tagged slot _ ih =>
    obtain ⟨child, tail⟩ := ih endpoint
    obtain ⟨_, _, bound⟩ := tail.start
    obtain ⟨parent, initial⟩ := (cleanups m h).1 _ _ endpoint.required pos
    have shape := shape_at initial (Option.bind_eq_some.mpr ⟨_, pos, enum⟩)
    obtain ⟨_, _, ref, body, rawTag, rawSlot, indexed, resolved⟩ :=
      FieldDrop.Matches.variant (parent := parent) shape tagged slot
    refine ⟨parent, .variant ?_ initial enum tagged slot body rawTag rawSlot
      indexed resolved ⟨bound.present, ?_⟩ tail⟩
    · rw [lines]
      exact Framing.type_row pos
    · rw [bound.target]
      exact resolve_found resolved

/-- Start at the measured instruction. The scanned ordinal fixes the
complete retained operand and the actual reference, even for repeated
fields of one type. Only a primitive root can bypass the claim list.
Every indexed edge leads to the next measured cleanup, all the way to
the unique node reached by this instruction's own reference. -/
theorem ordered_drop (m : Framing.Measured pin l) (h : check pin text c cs ds g a = true)
    (fn : l.functions[i]? = some f) (slot : f.code[j]? = some line)
    (op : parseLine (l.functions.map Framing.Function.name) line =
      some (loc, .drop conditional root path)) :
    (linesOf text)[(l.beforeCode i f).length + j]? = some line ∧
    (∃ b, c.bodies[i]? = some b ∧ b.code[j]? = some ((loc, .drop conditional root path), j)) ∧
    ∃ n ∈ g.nodes, n.key = ⟨pin, f.name, .function⟩ ∧ ∃ ref name idx first k last row,
      (∀ mode other, TypedDrop.DropsAt n j mode other ↔ mode = conditional ∧ other = ref) ∧
      ((path = [] ∧ cs = [] ∧ ∃ roots, extract (linesOf text) c = some (.roots roots)) ∨
        ∀ claim, claim ∈ cs ∧ claim.drop.position = (f.name, j) ↔
          claim = ⟨⟨f.name, j, conditional, root, path⟩, ref⟩) ∧
      f.locals[root]? = some (name, idx) ∧ Walk pin text l.types g idx first path k last ∧
      g.resolve ref = some (Cleanup.key pin k) ∧ Resolves g ref last ∧
      Framing.TypeAt (linesOf text) l.types k row ∧ Cleanup.Bound pin l.types g k row last := by
  obtain ⟨physical, d, n, ref, k, row, last, owner, _, ⟨name, idx, pos, selected⟩,
      site, _, only, resolved, reaches, actual, bound⟩ := drop m h fn slot op
  obtain ⟨first, walk⟩ := selected.walk m h bound
  have pinned := (accepted h).1
  obtain ⟨_, scope, _, _, _, _, read, ok⟩ := Pinned.accepted pinned
  obtain ⟨_, _, _, _, bodies⟩ := Framing.accepted m pinned
  obtain ⟨b, present, same, _, _, _, _, code⟩ := bodies i f fn
  obtain ⟨_, _, entry, parsed⟩ := code j line slot
  cases Option.some.inj (parsed.symm.trans op)
  refine ⟨physical, ⟨b, present, entry⟩, n, owner.present, owner.target.trans owner.key, ref,
    name, idx, first, k, last, row,
    fun mode r => ⟨only mode r, by rintro ⟨rfl, rfl⟩; exact site⟩, ?_,
    pos, walk, resolved, reaches, actual, bound⟩
  rcases retained read ok (List.mem_of_getElem? present) entry with
    ⟨rootOnly, empty, roots, rfl⟩ | ⟨claim, inside, operand, unique, other, member, key, action⟩
  · exact .inl ⟨rootOnly, empty, roots, read⟩
  rw [scope, same] at key
  rw [same] at operand unique
  have eq := owner.only other member (key.trans owner.key.symm)
  subst other
  have fixed : claim = ⟨⟨f.name, j, conditional, root, path⟩, ref⟩ := by
    cases claim
    exact congr (congrArg FieldDrop.Claim.mk operand) (only _ _ action).2
  right
  intro candidate
  rw [← fixed]
  exact ⟨fun hit => unique candidate hit.1 hit.2, by rintro rfl; exact ⟨inside, by rw [operand]; rfl⟩⟩

namespace Fixture
open Pinned.Fixture

/-- The drop in provider::release is instruction zero at @8. Its local is
owned, type 7. Recover the exact File body for any passing descriptor,
including descriptors that reorder the nodes or use a cleanup alias. -/
theorem direct_drop (h : check directPin directText c cs ds g a = true) :
    (linesOf directText)[14]? = some "@8 drop 0" ∧
    (linesOf directText)[12]? = some "local \"owned\" 7 let" ∧
    (linesOf directText)[9]? = some "type \"File\" file" ∧
    ∃ owner ref child, g.node provider.key = some owner ∧
      (∀ r, TypedDrop.DropsAt owner 0 false r ↔ r = ref) ∧
      g.resolve ref = some (Cleanup.key directPin 7) ∧ Resolves g ref child ∧
      g.node (Cleanup.key directPin 7) = some child ∧
      child.key = Cleanup.key directPin 7 ∧ child.body = .cleanup [] (.resource .file) := by
  let f := Framing.direct.functions[0]
  obtain ⟨line, d, n, ref, k, row, child, owner, selected, _, site, _, only,
      resolved, reaches, physical, bound⟩ :=
    drop Framing.originals.1 h (i := 0) (f := f) (j := 0) (line := "@8 drop 0")
      (loc := "@8") (conditional := false) (root := 0) (path := []) rfl rfl rfl
  have slot : some 7 = some k := selected
  cases Option.some.inj slot
  have ty : some "type \"File\" file" = some row := bound.slot
  cases Option.some.inj ty
  have shape := shape_at bound (ty := .leaf .file) rfl
  have key : d.key = provider.key := owner.key
  refine ⟨line, ?_, physical 0 _ rfl, n, ref, child, key ▸ owner.found,
    fun r => ⟨fun hit => (only false r hit).2, fun eq => eq.symm ▸ site⟩, resolved, reaches,
    bound.found, bound.target, shape⟩
  rw [(measured Framing.originals.1 h).1]
  rfl

/-- A mismatched target or cleanup body cannot be repaired by changing
the supplied inventory, declaration list, claims or effect assignment. -/
theorem mismatch {n : Node} {ref : Id} (owner : g.node provider.key = some n)
    (site : TypedDrop.DropsAt n 0 false ref)
    (bad : g.resolve ref ≠ some (Cleanup.key directPin 7) ∨
      ¬ ∃ child, g.node (Cleanup.key directPin 7) = some child ∧
        child.body = .cleanup [] (.resource .file)) :
    check directPin directText c cs ds g a = false := by
  cases ok : check directPin directText c cs ds g a with
  | false => rfl
  | true =>
    obtain ⟨_, _, _, _, _, child, found, only, resolved, _, node, _, body⟩ := direct_drop ok
    cases Option.some.inj (found.symm.trans owner)
    cases (only ref).mp site
    rcases bad with wrong | wrong
    · exact False.elim (wrong resolved)
    · exact False.elim (wrong ⟨child, node, body⟩)

/-- Compose the measured call and drop at the same provider node. Even
with different aliases at both sites, the closed L1 path contributes
file_close to the caller's effective host row. -/
theorem direct_path (h : check directPin directText c cs ds g a = true) :
    (linesOf directText)[22]? = some "@18 call 1 0 0" ∧
    (linesOf directText)[14]? = some "@8 drop 0" ∧
    ∃ caller owner child callRef dropRef,
      caller.key = app.key ∧ Direct.CallsAt caller 0 callRef ∧ Resolves g callRef owner ∧
      owner.key = provider.key ∧ TypedDrop.DropsAt owner 0 false dropRef ∧
      Resolves g dropRef child ∧ child.key = Cleanup.key directPin 7 ∧
      child.body = .cleanup [] (.resource .file) ∧ Trace g false caller (Resource.labels .file) ∧
      ∃ r, (caller.key, r) ∈ a ∧ Included (Resource.labels .file) (host (caller.summary r).effects) := by
  let f := Framing.direct.functions[1]
  obtain ⟨line, _, _, d, owner, _, name, _, _, _, bound, caller, present, appKey,
      callRef, callSite, edge, target⟩ :=
    call Framing.originals.1 h (i := 1) (f := f) (j := 0) (line := "@18 call 1 0 0")
      (loc := "@18") (dst := 1) (k := 0) (arg := 0) (name := "provider::release") rfl rfl rfl
  obtain ⟨dropLine, _, _, other, dropRef, child, found, only, _, reached, _, key, file⟩ :=
    direct_drop h
  have id : d.key = provider.key := by
    rw [bound.key, Framing.Function.block]
    simp only [name]
    rfl
  rw [← id, bound.found] at found
  cases Option.some.inj found
  have site := (only dropRef).mpr rfl
  have walk : Trace g false caller (Resource.labels .file) := by
    refine .descend present edge target (.descend target.1 site.edge reached
      (.emit reached.1 ?_ rfl))
    unfold Node.immediate
    rw [file]
    exact List.mem_cons_self
  have valid := (measured Framing.originals.1 h).2.1
  obtain ⟨r, row, _⟩ := valid.closed.nodes caller present
  exact ⟨line, dropLine, caller, owner, child, callRef, dropRef, appKey, callSite, target,
    bound.target.trans id, site, reached, key, file, walk, r, row,
    walk_effects_bounded valid.shape valid.closed walk row⟩

/-- Recover the retained operands before erasure from the same measured
file. A change to field 0 fails even when the candidate and claim agree
and the graph stays identical. -/
theorem field_claims (h : check fieldPin fieldText c cs ds g a = true) :
    c = Coverage.Fixture.field ∧
    cs.map FieldDrop.Claim.drop = [⟨"release", 1, false, 0, [.field 1]⟩, ⟨"release", 2, false, 0, []⟩] := by
  obtain ⟨_, scope, covered, _, _, d, read, ok⟩ := Pinned.accepted (accepted h).1
  have same : c = Coverage.Fixture.field := by
    have bodies := covered.bodies_eq (Pinned.accepted Pinned.Fixture.original.2).2.2.1
    cases c
    exact congr (congrArg Inventory.mk scope) bodies
  rw [same] at read
  cases Option.some.inj (read.symm.trans Pinned.Fixture.extraction.2)
  exact ⟨same, ok.2.1⟩

/-- The projected drop and edge 1 of the whole record reach the same File
node, even though field 0 also has type 7. These static edges say nothing
about the number of dynamic closes. -/
theorem field_drop (h : check fieldPin fieldText c cs ds g a = true) :
    (linesOf fieldText)[17]? = some "@12:1 drop 0 field 1" ∧
    (linesOf fieldText)[18]? = some "@13:1 drop 0" ∧
    ∃ owner parent child act whole edge,
      owner ∈ g.nodes ∧ owner.key = handles.key ∧
      TypedDrop.DropsAt owner 1 false act ∧ TypedDrop.DropsAt owner 2 false whole ∧
      Resolves g whole parent ∧ parent.key = Cleanup.key fieldPin 9 ∧
      parent.edges[1]? = some (.cleanup, edge) ∧ Resolves g act child ∧ Resolves g edge child ∧
      child.key = Cleanup.key fieldPin 7 ∧ child.body = .cleanup [] (.resource .file) := by
  let f := Framing.field.functions[0]
  obtain ⟨proj, _, owner, act, k, _, child, b, selected, _, site, _, _, _, reach, _, bound⟩ :=
    drop Framing.originals.2 h (i := 0) (f := f) (j := 1) (line := "@12:1 drop 0 field 1")
      (loc := "@12:1") (conditional := false) (root := 0) (path := [.field 1]) rfl rfl rfl
  obtain ⟨all, _, other, whole, idx, _, parent, o, sel, _, move, _, _, _, agg, _, record⟩ :=
    drop Framing.originals.2 h (i := 0) (f := f) (j := 2) (line := "@13:1 drop 0")
      (loc := "@13:1") (conditional := false) (root := 0) (path := []) rfl rfl rfl
  have same := b.only other o.present (o.target.trans (o.key.trans b.key.symm))
  subst other
  have seven : some 7 = some k := selected
  have nine : some 9 = some idx := sel
  cases Option.some.inj seven
  cases Option.some.inj nine
  have file := shape_at bound (ty := .leaf .file) rfl
  have shape := shape_at record (ty := .record [7, 7, 8]) rfl
  obtain ⟨ref, indexed, resolved⟩ :=
    FieldDrop.Matches.edge (parent := parent) shape (j := 1) (k := 7) rfl
  refine ⟨proj, all, owner, parent, child, act, whole, ref, b.present, b.target.trans b.key,
    site, move, agg, record.target, indexed, reach, ⟨reach.1, ?_⟩, bound.target, file⟩
  rw [bound.target]
  exact resolve_found resolved

end Fixture
end Vva.UnitEffects.Scoped
