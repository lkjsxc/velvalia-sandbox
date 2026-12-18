import ScopedDrop

/-!
Static fixed-array cleanup. Vary the literal slot or the opcode at ordinal
1 independently. The whole drop at ordinal 2 shares its source location.
The leading unit counts towards the ordinal. The empty array has only a
whole drop and an explicitly empty host ceiling.
-/
namespace Vva.UnitEffects.Scoped.Arrays
open Coverage Pinned.Fixture

private def closeRow := Resource.labels .file
private def slotLine (j : Nat) (conditional : Bool) :=
  (if conditional then "@12:1 drop-if 0 field " else "@12:1 drop 0 field ") ++ toString j

private def release (slot : Option Nat) (conditional : Bool := false) : Framing.Function :=
  let bound := if slot.isSome then ("@0/7:3 \"file_close\"", closeRow) else ("@0/7:3", [])
  ⟨"release", 0, false, some bound, [("slots", 8), ("done", 0)],
    ["@11:1 unit 1"] ++ (slot.toList.map fun j => slotLine j conditional) ++
      ["@12:1 drop 0", "@14:1 return 1"]⟩

def layout (len : Nat) (slot : Option Nat) (conditional : Bool := false) : Framing.Layout :=
  ⟨"source \"array-drop.vva\"", Framing.direct.types ++
    ["type \"Slots\" array 7 " ++ toString len], [release slot conditional]⟩

set_option maxRecDepth 4096 in
theorem measurements :
    Framing.Measured arrayFirstPin (layout 2 (some 0)) ∧
    Framing.Measured arraySecondPin (layout 2 (some 1)) ∧
    Framing.Measured arrayEmptyPin (layout 0 none) := by
  exact ⟨⟨by decide +kernel, rfl, rfl, rfl⟩, ⟨by decide +kernel, rfl, rfl, rfl⟩,
    ⟨by decide +kernel, rfl, rfl, rfl⟩⟩

-- The supplied inventory, claims and graph are independent of the reader.
private def owner (p : UnitKey) : Decl :=
  ⟨0, ⟨p, "release", .function⟩, "(t8:Slots)->t0:()"⟩

private def inventory (p : UnitKey) (slot : Option Nat) (conditional : Bool := false) : Inventory :=
  let code : List Instruction := [("@11:1", .unit 1)] ++
    (slot.toList.map fun j => ("@12:1", .drop conditional 0 [.field j])) ++
    [("@12:1", .drop false 0 []), ("@14:1", .ret 1)]
  ⟨p, [⟨"release", 0, some (if slot.isSome then closeRow else []), [8, 0], code.zipIdx⟩]⟩

private def claims (p : UnitKey) (slot : Option Nat) (conditional : Bool := false) :
    List FieldDrop.Claim :=
  match slot with
  | some j => [⟨⟨"release", 1, conditional, 0, [.field j]⟩, Cleanup.key p 7⟩,
               ⟨⟨"release", 2, false, 0, []⟩, Cleanup.key p 8⟩]
  | none => [⟨⟨"release", 1, false, 0, []⟩, Cleanup.key p 8⟩]

private def graph (p : UnitKey) (projected : Bool) (len : Nat) (element : Id)
    (conditional : Bool := false) : Graph :=
  let t := Cleanup.key p
  let sites : List Site := if projected then
      [⟨1, if conditional then .dropIf (t 7) else .drop (t 7)⟩, ⟨2, .drop (t 8)⟩]
    else [⟨1, .drop (t 8)⟩]
  let ceiling := if projected then closeRow else []
  initial ([⟨(owner p).key, .defined (owner p).signature (some ceiling) sites⟩] ++
    ((List.range 7).map fun i => ⟨t i, .cleanup [] .scalar⟩) ++
    [⟨t 7, .cleanup [] (.resource .file)⟩, ⟨t 8, .cleanup [] (.array len element)⟩])

private def rows (p : UnitKey) (projected : Bool) : Assignment :=
  let charged := if projected then closeRow else []
  [((owner p).key, charged)] ++ ((List.range 7).map fun i => (Cleanup.key p i, [])) ++
    [(Cleanup.key p 7, closeRow), (Cleanup.key p 8, charged)]

private def accepts (p : UnitKey) (text : String) (slot : Option Nat) (g : Graph) :=
  check p text (inventory p slot) (claims p slot) [owner p] g (rows p slot.isSome)

private def projectedGraph (p : UnitKey) (len : Nat) (conditional : Bool := false) :=
  graph p true len (Cleanup.key p 7) conditional

theorem originals :
    accepts arrayFirstPin arrayFirstText (some 0) (projectedGraph arrayFirstPin 2) = true ∧
    accepts arraySecondPin arraySecondText (some 1) (projectedGraph arraySecondPin 2) = true ∧
    accepts arrayEmptyPin arrayEmptyText none
      (graph arrayEmptyPin false 0 (Cleanup.key arrayEmptyPin 7)) = true := by
  decide +kernel

private def selected (len j : Nat) :=
  dropIndex (layout len (some j)).types [8, 0] 0 [.field j]

-- Both claims erase to the same actions. An inventory changed to match
-- the wrong claim passes the typed comparison alone, then fails the scan.
private def sibling (p : UnitKey) (text : String) (j other : Nat) : Prop :=
  let g := projectedGraph p 2
  let inv := inventory p (some j)
  let changed := inventory p (some other)
  let cs := claims p (some other)
  cs.map (FieldDrop.Claim.erase p) = TypedDrop.inventory g ∧
  compareSites (linesOf text) cs g changed = true ∧
  Pinned.check p text inv cs g (rows p true) = some false ∧
  Pinned.check p text changed cs g (rows p true) = none ∧
  check p text inv cs [owner p] g (rows p true) = false ∧
  check p text changed cs [owner p] g (rows p true) = false

theorem siblings :
    selected 2 0 = some 7 ∧ selected 2 1 = some 7 ∧
    sibling arrayFirstPin arrayFirstText 0 1 ∧ sibling arraySecondPin arraySecondText 1 0 := by
  unfold sibling
  decide +kernel

-- Keep field 0 legal when shrinking and growing. Match the changed text
-- and descriptor in isolation before testing them against the fixed input.
theorem extents :
    let p := arrayFirstPin
    let inv := inventory p (some 0)
    let cs := claims p (some 0)
    let base := projectedGraph p 2
    ∀ len ∈ [1, 3],
      let g := projectedGraph p len
      let edit := layout len (some 0)
      selected len 0 = some 7 ∧
      g.nodes.map Node.edges = base.nodes.map Node.edges ∧
      TypedDrop.inventory g = TypedDrop.inventory base ∧ checkEffects g (rows p true) = true ∧
      Cleanup.Exact p edit.types g ∧ ¬ Cleanup.Exact p (layout 2 (some 0)).types g ∧
      gate p edit.rows inv (compareSites edit.rows cs g) = some true ∧
      Pinned.check p arrayFirstText inv cs g (rows p true) = some false ∧
      Pinned.check p (Framing.render edit.rows) inv cs g (rows p true) = none ∧
      accepts p arrayFirstText (some 0) g = false := by
  decide +kernel

variable {p : UnitKey} {text : String} {c : Inventory} {cs : List FieldDrop.Claim}
  {ds : List Decl} {g : Graph} {a : Assignment}

/-- Bind the opcode and literal at ordinal 1 and the whole array at ordinal 2
to the same owner and exact descriptor. The two raw File references may
be different aliases. -/
def SlotBound (p : UnitKey) (text : String) (j : Nat) (cs : List FieldDrop.Claim) (g : Graph)
    (conditional : Bool := false) :=
  (linesOf text)[10]? = some "type \"Slots\" array 7 2" ∧
  (linesOf text)[16]? = some (slotLine j conditional) ∧
  (linesOf text)[17]? = some "@12:1 drop 0" ∧ j < 2 ∧
  ∃ n ∈ g.nodes, n.key = (owner p).key ∧ ∃ act whole parent edge child,
    (∀ mode ref, TypedDrop.DropsAt n 1 mode ref ↔ mode = conditional ∧ ref = act) ∧
    TypedDrop.DropsAt n 2 false whole ∧
    (∀ claim, claim ∈ cs ∧ claim.drop.position = ("release", 1) ↔
      claim = ⟨⟨"release", 1, conditional, 0, [.field j]⟩, act⟩) ∧
    g.node (Cleanup.key p 8) = some parent ∧ Resolves g whole parent ∧
    parent.body = .cleanup [] (.array 2 edge) ∧ parent.edges = [(.cleanup, edge)] ∧
    g.node (Cleanup.key p 7) = some child ∧ Resolves g act child ∧ Resolves g edge child ∧
    child.body = .cleanup [] (.resource .file)

private theorem at_slot {j : Nat} {conditional : Bool}
    (m : Framing.Measured p (layout 2 (some j) conditional))
    (op : parseLine ["release"] (slotLine j conditional) =
      some ("@12:1", .drop conditional 0 [.field j]))
    (h : check p text c cs ds g a = true) : SlotBound p text j cs g conditional := by
  obtain ⟨line, _, n, member, key, act, name, idx, parent, k, child, row, site, retained,
      pos, walk, _, reaches, _, bound⟩ :=
    ordered_drop m h (i := 0) (f := release (some j) conditional) (j := 1)
      (line := slotLine j conditional) (loc := "@12:1") (root := 0) (path := [.field j]) rfl rfl op
  have localSlot : some ("slots", 8) = some (name, idx) := pos
  cases Option.some.inj localSlot
  obtain ⟨_, _, root⟩ := walk.start
  obtain ⟨inside, edge, _, shape, edges, _, toFile, finish⟩ :=
    walk.arrayStep (len := 2) (next := 7) rfl
  cases finish
  obtain ⟨later, _, other, whole, i, _, again, ownerBound, sel, _, all, _, _, _, toArray, _,
    arrayBound⟩ := drop m h (i := 0) (f := release (some j) conditional) (j := 2)
      (line := "@12:1 drop 0") (loc := "@12:1") (conditional := false)
      (root := 0) (path := []) rfl rfl rfl
  have ty : some 8 = some i := sel
  cases Option.some.inj ty
  have same := ownerBound.only n member (key.trans ownerBound.key.symm)
  have sameArray := root.only again arrayBound.present arrayBound.target
  subst other again
  refine ⟨?_, line, later, inside, n, member, key, act, whole, parent, edge, child,
    site, all, retained.resolve_left (by simp), root.found, toArray,
    shape, edges, bound.found, reaches, toFile, shape_at bound (ty := .leaf .file) rfl⟩
  rw [(measured m h).1]
  rfl

theorem first_binding (h : check arrayFirstPin arrayFirstText c cs ds g a = true) :
    SlotBound arrayFirstPin arrayFirstText 0 cs g := at_slot measurements.1 rfl h

theorem second_binding (h : check arraySecondPin arraySecondText c cs ds g a = true) :
    SlotBound arraySecondPin arraySecondText 1 cs g := at_slot measurements.2.1 rfl h

set_option maxRecDepth 4096 in
theorem conditional_measurement :
    Framing.Measured arrayFirstIfPin (layout 2 (some 0) true) ∧
    arrayFirstPin.principal = arrayFirstIfPin.principal ∧
    arrayFirstPin.identity ≠ arrayFirstIfPin.identity ∧
    linesOf arrayFirstIfText = (linesOf arrayFirstText).set 16 "@12:1 drop-if 0 field 0" := by
  exact ⟨⟨by decide +kernel, rfl, rfl, rfl⟩, rfl, by decide +kernel, rfl⟩

theorem conditional_binding (h : check arrayFirstIfPin arrayFirstIfText c cs ds g a = true) :
    SlotBound arrayFirstIfPin arrayFirstIfText 0 cs g true :=
  at_slot conditional_measurement.1 rfl h

-- Hold the pin and the entire text fixed in each direction. The mode is
-- still visible in the typed action even when every edge and effect agrees.
-- Changing the inventory too defeats the isolated comparison, then fails
-- the scan. Check the declaration's own action comparison independently.
private def changeMode (p : UnitKey) (text : String) (conditional : Bool) : Prop :=
  let l := layout 2 (some 0) conditional
  let inv := inventory p (some 0) conditional
  let cs := claims p (some 0) conditional
  let g := projectedGraph p 2 conditional
  let changed := inventory p (some 0) (!conditional)
  let flipped := claims p (some 0) (!conditional)
  let other := projectedGraph p 2 (!conditional)
  let a := rows p true
  check p text inv cs [owner p] g a = true ∧
  g.nodes.map Node.edges = other.nodes.map Node.edges ∧ checkEffects other a = true ∧
  (TypedDrop.inventory g).map TypedDrop.Entry.conditional = [conditional, false] ∧
  (TypedDrop.inventory other).map TypedDrop.Entry.conditional = [!conditional, false] ∧
  ¬ Exact p l.types (l.functions.map Framing.Function.block) [owner p] other ∧
  Pinned.check p text inv cs other a = some false ∧
  Pinned.check p text inv flipped g a = some false ∧
  Pinned.check p text inv flipped other a = some false ∧
  compareSites (linesOf text) flipped other changed = true ∧
  Pinned.check p text changed flipped other a = none ∧
  check p text inv flipped [owner p] other a = false ∧
  check p text changed flipped [owner p] other a = false

theorem mode_pair :
    changeMode arrayFirstPin arrayFirstText false ∧
    changeMode arrayFirstIfPin arrayFirstIfText true := by
  unfold changeMode
  decide +kernel

-- Both source locations are @12:1. A misplaced conditional action preserves
-- the count and both targets. A second action at ordinal 1 also fails.
theorem mode_positions :
    let p := arrayFirstIfPin
    let fits := Sites.check p (layout 2 (some 0) true).types ["release"]
      (release (some 0) true).block (projectedGraph p 2 true)
    let elem := Cleanup.key p 7
    let array := Cleanup.key p 8
    fits [⟨1, .dropIf elem⟩, ⟨2, .drop array⟩] = true ∧
    fits [⟨1, .drop elem⟩, ⟨2, .dropIf array⟩] = false ∧
    fits [⟨1, .dropIf elem⟩, ⟨1, .drop elem⟩, ⟨2, .drop array⟩] = false := by
  decide +kernel

/-- Even with no element edge and no projected instruction, the raw
reference must resolve to the unique measured File. -/
theorem empty_binding (h : check arrayEmptyPin arrayEmptyText c cs ds g a = true) :
    (linesOf arrayEmptyText)[10]? = some "type \"Slots\" array 7 0" ∧
    (linesOf arrayEmptyText)[16]? = some "@12:1 drop 0" ∧
    ∃ n ∈ g.nodes, n.key = (owner arrayEmptyPin).key ∧ ∃ whole parent ref child,
      TypedDrop.DropsAt n 1 false whole ∧ Resolves g whole parent ∧
      g.node (Cleanup.key arrayEmptyPin 8) = some parent ∧
      parent.body = .cleanup [] (.array 0 ref) ∧ parent.edges = [] ∧
      parent.references = [(.cleanup, ref)] ∧ Resolves g ref child ∧
      g.node (Cleanup.key arrayEmptyPin 7) = some child ∧
      child.body = .cleanup [] (.resource .file) := by
  obtain ⟨line, _, n, whole, i, _, parent, ownerBound, sel, _, site, _, _, _, reaches, _, bound⟩ :=
    drop measurements.2.2 h (i := 0) (f := release none) (j := 1) (line := "@12:1 drop 0")
      (loc := "@12:1") (conditional := false) (root := 0) (path := []) rfl rfl rfl
  have ty : some 8 = some i := sel
  cases Option.some.inj ty
  obtain ⟨ref, child, shape, refs, edges, _, toFile, _, element⟩ :=
    array_binding measurements.2.2 h bound (len := 0) (k := 7)
      (element := "type \"File\" file") rfl rfl
  refine ⟨?_, line, n, ownerBound.present, ownerBound.target.trans ownerBound.key,
    whole, parent, ref, child, site, reaches, bound.found, shape, edges, refs, toFile,
    element.found, shape_at element (ty := .leaf .file) rfl⟩
  rw [(measured measurements.2.2 h).1]
  rfl

-- Crossing zero changes the edge list. The type comparison must also
-- reject it directly, before comparing any assigned host effects.
theorem crossing_zero :
    let p := arrayFirstPin
    let z := arrayEmptyPin
    let gone := projectedGraph p 0
    let added := graph z false 1 (Cleanup.key z 7)
    let original := graph z false 0 (Cleanup.key z 7)
    gone.nodes.map Node.edges ≠ (projectedGraph p 2).nodes.map Node.edges ∧
    checkEffects gone (rows p true) = true ∧
    ¬ Cleanup.Exact p (layout 2 (some 0)).types gone ∧
    accepts p arrayFirstText (some 0) gone = false ∧
    added.nodes.map Node.edges ≠ original.nodes.map Node.edges ∧
    ¬ Cleanup.Exact z (layout 0 none).types added ∧
    compareSites (linesOf arrayEmptyText) (claims z none) added (inventory z none) = false ∧
    checkEffects added (rows z false) = false ∧
    accepts z arrayEmptyText none added = false := by
  decide +kernel

private def alias (p : UnitKey) : Id := ⟨p, "element", .cleanup⟩

private def via (p : UnitKey) (projected : Bool) (len target : Nat) :=
  let base := graph p projected len (alias p)
  { base with aliases := (alias p, Cleanup.key p target) :: base.aliases }

-- The action uses t7 directly. The descriptor uses an independent alias.
-- At zero a wrong but resolvable alias passes L1, a missing alias does not.
theorem aliases :
    let p := arraySecondPin
    let z := arrayEmptyPin
    let good := via p true 2 7
    let wrong := via p true 2 6
    let empty := via z false 0 7
    let changed := via z false 0 6
    let missing := graph z false 0 (alias z)
    let duplicate := { empty with aliases := empty.aliases ++ [(alias z, Cleanup.key z 6)] }
    accepts p arraySecondText (some 1) good = true ∧
    good.nodes.map Node.edges = wrong.nodes.map Node.edges ∧
    checkEffects wrong (rows p true) = true ∧
    ¬ Cleanup.Exact p (layout 2 (some 1)).types wrong ∧
    accepts p arraySecondText (some 1) wrong = false ∧
    accepts z arrayEmptyText none empty = true ∧
    checkEffects changed (rows z false) = true ∧
    checkEffects missing (rows z false) = false ∧
    checkEffects duplicate (rows z false) = false ∧
    Cleanup.Exact z (layout 0 none).types duplicate ∧
    accepts z arrayEmptyText none duplicate = false ∧
    ∀ g ∈ [changed, missing],
      g.nodes.map Node.edges = empty.nodes.map Node.edges ∧
      ¬ Cleanup.Exact z (layout 0 none).types g ∧ accepts z arrayEmptyText none g = false := by
  decide +kernel

-- These well-spelled out-of-range operands reach the typed comparison
-- with their own coordinated claims and graph. No pin mismatch is needed.
theorem bounds :
    let p := arrayFirstPin
    let max := 18446744073709551615
    (∀ pair ∈ [(1, 0), (3, 2), (max, max - 1)],
      let slot := some pair.2
      let edit := layout pair.1 slot
      let g := projectedGraph p pair.1
      selected pair.1 pair.2 = some 7 ∧
      gate p edit.rows (inventory p slot) (compareSites edit.rows (claims p slot) g) =
        some true) ∧
    ∀ pair ∈ [(0, 0), (1, 1), (2, 2), (2, max), (max, max)],
      let slot := some pair.2
      let edit := layout pair.1 slot
      let g := projectedGraph p pair.1
      selected pair.1 pair.2 = none ∧
      Cleanup.Exact p edit.types g ∧ checkEffects g (rows p true) = true ∧
      gate p edit.rows (inventory p slot) (compareSites edit.rows (claims p slot) g) =
        some false := by
  decide +kernel

theorem grammar :
    cleanupType "type \"Slots\" array 7 2" = some (.array 7 2) ∧
    cleanupType "type \"Slots\" array 7 0" = some (.array 7 0) ∧
    (∀ suffix ∈ ["7", "7 2 1", "7 -1", "x 0", "7 18446744073709551616",
        "18446744073709551616 0"],
      cleanupType ("type \"Slots\" array " ++ suffix) = none) ∧
    parseLine [] "@12:1 drop-if 0 field 0" = some ("@12:1", .drop true 0 [.field 0]) ∧
    parseLine [] "@12:1 drop-if 0" = some ("@12:1", .drop true 0 []) ∧
    (∀ op ∈ ["drop-if", "drop-if 0 field", "drop-if 0 field 0 trailing", "drop-if 0 index 1",
        "drop-if 0 field 18446744073709551616", "drop 0 index 1", "drop 0 field", "drop 0 field x",
        "drop 0 field 18446744073709551616"],
      parseLine [] ("@12:1 " ++ op) = none) ∧
    dropIndex (layout 2 (some 0)).types [8] 0 [.variant 0 0] = none ∧
    dropIndex (layout 2 (some 0)).types [8] 0 [.field 1, .field 0] = none ∧
    let nested := Framing.field.types ++ ["type \"Batch\" array 9 2"]
    dropIndex nested [10] 0 [.field 1, .field 2] = some 8 ∧
    dropIndex nested [10] 0 [.field 2, .field 0] = none ∧
    dropIndex nested [10] 0 [.field 0, .field 3] = none := by
  decide +kernel

end Vva.UnitEffects.Scoped.Arrays
