import ScopedDrop

/-!
Nested record drops. The three independent layouts must render the complete
checked files. The inventories, claims, cleanup descriptors and effect rows
below are supplied separately. Ordinals include the leading unit instruction.
These are static descriptors with no execution or close-count assumption.
-/
namespace Vva.UnitEffects.Scoped.Ordered
open Coverage Pinned.Fixture

private def closeRow := Resource.labels .file

private def pair (handles : String) (code : List String) : Framing.Layout :=
  ⟨"source \"field-drop.vva\"", Framing.field.types.take 9 ++
    [handles, "type \"Pair\" struct move \"first\" 9 \"second\" 9"],
    [⟨"release", 0, false, some ("@0/7:3 \"file_close\"", closeRow), [("handles", 10), ("done", 0)],
      ["@11:1 unit 1"] ++ code ++ ["@13:1 drop 0", "@14:1 return 1"]⟩]⟩

private def gridCode := ["@12:1 drop 0 field 0 field 0", "@12:2 drop 0 field 0 field 1",
  "@12:3 drop 0 field 1 field 0", "@12:4 drop 0 field 1 field 1"]

def twoLevel := pair "type \"Handles\" struct move \"left\" 7 \"right\" 7 \"input\" 8"
  ["@12:1 drop 0 field 1 field 1"]
def grid := pair "type \"Handles\" struct move \"left\" 7 \"right\" 7" gridCode
def mixed := pair "type \"Handles\" struct move \"left\" 7 \"right\" 8" gridCode

set_option maxRecDepth 4096 in
theorem measurements :
    Framing.Measured twoLevelPin twoLevel ∧ Framing.Measured gridPin grid ∧
    Framing.Measured mixedPin mixed := by
  exact ⟨⟨by decide +kernel, rfl, rfl, rfl⟩, ⟨by decide +kernel, rfl, rfl, rfl⟩,
    ⟨by decide +kernel, rfl, rfl, rfl⟩⟩

private abbrev Paths := List (List Nat)

private def owner (p : UnitKey) : Decl :=
  ⟨0, ⟨p, "release", .function⟩, "(t10:Pair)->t0:()"⟩

private def inventory (p : UnitKey) (paths : Paths) : Inventory :=
  let drops : List Entry := (paths.zipIdx 1).map fun (path, j) =>
    (("@12:" ++ toString j, .drop false 0 (path.map FieldDrop.Step.field)), j)
  ⟨p, [⟨"release", 0, some closeRow, [10, 0], [(("@11:1", .unit 1), 0)] ++ drops ++
    [(("@13:1", .drop false 0 []), paths.length + 1), (("@14:1", .ret 1), paths.length + 2)]⟩]⟩

private def claims (p : UnitKey) (paths : Paths) (targets : List Nat) : List FieldDrop.Claim :=
  ((paths.zip targets).zipIdx 1).map (fun ((path, k), j) =>
    ⟨⟨"release", j, false, 0, path.map FieldDrop.Step.field⟩, Cleanup.key p k⟩) ++
    [⟨⟨"release", paths.length + 1, false, 0, []⟩, Cleanup.key p 10⟩]

private def withSites (p : UnitKey) (fields : List Nat) (sites : List Site) : Graph :=
  let t := Cleanup.key p
  initial ([⟨(owner p).key, .defined (owner p).signature (some closeRow) sites⟩] ++
    ((List.range 7).map fun i => ⟨t i, .cleanup [] .scalar⟩) ++
    [⟨t 7, .cleanup [] (.resource .file)⟩, ⟨t 8, .cleanup [] (.resource .readFile)⟩,
     ⟨t 9, .cleanup [] (.struct (fields.map t))⟩, ⟨t 10, .cleanup [] (.struct [t 9, t 9])⟩])

private def graph (p : UnitKey) (fields targets : List Nat) : Graph :=
  withSites p fields (((targets ++ [10]).zipIdx 1).map fun (k, j) => ⟨j, .drop (Cleanup.key p k)⟩)

private def rows (p : UnitKey) : Assignment :=
  [((owner p).key, closeRow)] ++ ((List.range 7).map fun i => (Cleanup.key p i, [])) ++
    [7, 8, 9, 10].map fun i => (Cleanup.key p i, closeRow)

private def allPaths : Paths := [[0, 0], [0, 1], [1, 0], [1, 1]]
private def files := [7, 7, 7, 7]
private def resources := [7, 8, 7, 8]

private def valid (p : UnitKey) (text : String) (fields : List Nat) (paths : Paths)
    (targets : List Nat) :=
  check p text (inventory p paths) (claims p paths targets) [owner p]
    (graph p fields targets) (rows p)

theorem originals :
    valid twoLevelPin twoLevelText [7, 7, 8] [[1, 1]] [7] = true ∧
    valid gridPin gridText [7, 7] allPaths files = true ∧
    valid mixedPin mixedText [7, 8] allPaths resources = true := by
  decide +kernel

-- Isolate the whole t10 drop at ordinal 2. Its immediate children are
-- records. The inner check accepts them only with the right field order.
-- Omitting ordinal 1 from the supplied inventory still fails coverage.
theorem whole_only :
    let p := twoLevelPin
    let t := Cleanup.key p 10
    let c := inventory p [[1, 1]]
    let reduced := { c with bodies := c.bodies.map fun b => { b with code := b.code.eraseIdx 1 } }
    let cs : List FieldDrop.Claim := [⟨⟨"release", 2, false, 0, []⟩, t⟩]
    let only := fun fields => withSites p fields [⟨2, .drop t⟩]
    let good := only [7, 7, 8]
    let bad := only [7, 8, 7]
    checkEffects good (rows p) = true ∧ checkEffects bad (rows p) = true ∧
    compareSites (linesOf twoLevelText) cs good reduced = true ∧
    compareSites (linesOf twoLevelText) cs bad reduced = false ∧
    Pinned.check p twoLevelText reduced cs good (rows p) = none := by
  decide +kernel

-- The claims erase to the supplied graph. The edited paths and targets
-- are well typed together. A claim edit fails after coverage (some false).
-- Editing the inventory too passes that inner comparison but fails the
-- independent scan (none). The independent declaration and site check
-- notices the swap exactly when the target list changes.
private def substitution (p : UnitKey) (text : String) (l : Framing.Layout)
    (fields : List Nat) (original changed : Paths) (before targets : List Nat) : Prop :=
  let correct := inventory p original
  let forged := inventory p changed
  let cs := claims p changed targets
  let g := graph p fields targets
  cs.map (FieldDrop.Claim.erase p) = TypedDrop.inventory g ∧
  checkEffects g (rows p) = true ∧ Cleanup.Exact p l.types g ∧
  decide (Exact p l.types (l.functions.map Framing.Function.block) [owner p] g) =
    decide (before = targets) ∧
  compareSites (linesOf text) cs g correct = false ∧
  compareSites (linesOf text) cs g forged = true ∧
  Pinned.check p text correct cs g (rows p) = some false ∧
  Pinned.check p text forged cs g (rows p) = none ∧
  check p text correct cs [owner p] g (rows p) = false ∧
  check p text forged cs [owner p] g (rows p) = false

theorem two_level :
    substitution twoLevelPin twoLevelText twoLevel [7, 7, 8] [[1, 1]] [[0, 1]] [7] [7] ∧
    substitution twoLevelPin twoLevelText twoLevel [7, 7, 8] [[1, 1]] [[1, 0]] [7] [7] := by
  unfold substitution
  decide +kernel

-- Swap just the inner index at ordinals 1 and 2. Every action stays t7.
theorem grid_inner :
    substitution gridPin gridText grid [7, 7] allPaths
      [[0, 1], [0, 0], [1, 0], [1, 1]] files files := by
  unfold substitution
  decide +kernel

-- Swap just the outer index at ordinals 1 and 3.
theorem grid_outer :
    substitution gridPin gridText grid [7, 7] allPaths
      [[1, 0], [0, 1], [0, 0], [1, 1]] files files := by
  unfold substitution
  decide +kernel

-- Sorting each path or the inventory cannot distinguish this transposition.
theorem grid_transpose :
    substitution gridPin gridText grid [7, 7] allPaths
      [[0, 0], [1, 0], [0, 1], [1, 1]] files files := by
  unfold substitution
  decide +kernel

-- Swap both paths and references at 1 and 2, including in the graph.
-- The same targets occur, but their order changes. L1 still sees file_close.
theorem mixed_inner_both :
    let swapped := [8, 7, 7, 8]
    let original := TypedDrop.inventory (graph mixedPin [7, 8] resources)
    let changed := TypedDrop.inventory (graph mixedPin [7, 8] swapped)
    original ≠ changed ∧
    original.map TypedDrop.Entry.ref = [7, 8, 7, 8, 10].map (Cleanup.key mixedPin) ∧
    changed.map TypedDrop.Entry.ref = [8, 7, 7, 8, 10].map (Cleanup.key mixedPin) ∧
    substitution mixedPin mixedText mixed [7, 8] allPaths
      [[0, 1], [0, 0], [1, 0], [1, 1]] resources swapped := by
  unfold substitution
  decide +kernel

-- Fail at the malformed suffix, the absent field, or the non-record parent.
-- A shorter but valid path selects the intermediate record instead of File.
theorem invalid_steps :
    let select := fun xs : List Nat => dropIndex grid.types [10, 0] 0 (xs.map FieldDrop.Step.field)
    parseLine ["release"] "@12:1 drop 0 field 1 field" = none ∧
    parseLine ["release"] "@12:1 drop 0 field 1 field x" = none ∧
    parseLine ["release"] "@12:1 drop 0 field 1 index 0" = none ∧
    parseLine ["release"] "@12:1 drop-if 0 field 1 field 0" =
      some ("@12:1", .drop true 0 [.field 1, .field 0]) ∧
    parseLine ["release"] "@12:1 drop-if 0 field 1 index 0" = none ∧
    select [2, 0] = none ∧ select [0, 2] = none ∧ select [1, 1, 0] = none ∧
    select [1] = some 9 ∧ select [] = some 10 ∧
    dropIndex twoLevel.types [10, 0] 0 [.field 1, .field 2] = some 8 ∧
    (∀ paths ∈ [[[1]], [[2, 0]], [[1, 3]], [[1, 1, 0]], [[1, 2]]],
      compareSites (linesOf twoLevelText) (claims twoLevelPin paths [7])
        (graph twoLevelPin [7, 7, 8] [7]) (inventory twoLevelPin paths) = false) := by
  decide +kernel

private def via (outer inner : Nat) : Graph :=
  let t := Cleanup.key mixedPin
  let a : Id := ⟨mixedPin, "first", .cleanup⟩
  let b : Id := ⟨mixedPin, "right", .cleanup⟩
  let g := graph mixedPin [7, 8] resources
  let nodes := g.nodes.map fun n =>
    if n.key = t 10 then { n with body := .cleanup [] (.struct [a, t 9]) }
    else if n.key = t 9 then { n with body := .cleanup [] (.struct [t 7, b]) }
    else n
  { g with nodes, aliases := (a, t outer) :: (b, t inner) :: g.aliases }

-- The direct drop references, declared types and assigned rows stay fixed.
-- Only the destination of one of the two indexed aliases changes.
theorem aliases :
    let verify := fun g => check mixedPin mixedText (inventory mixedPin allPaths)
      (claims mixedPin allPaths resources) [owner mixedPin] g (rows mixedPin)
    verify (via 9 8) = true ∧
    ∀ g ∈ [via 7 8, via 9 7], checkEffects g (rows mixedPin) = true ∧
      ¬ Cleanup.Exact mixedPin mixed.types g ∧ verify g = false := by
  decide +kernel

/-- Any accepting graph must follow t10[0] to t9 and then t9[1] to t8.
The drop action can use a different alias from that second edge. -/
theorem mixed_binding {c : Inventory} {cs : List FieldDrop.Claim} {ds : List Decl}
    {g : Graph} {a : Assignment} (h : check mixedPin mixedText c cs ds g a = true) :
    (linesOf mixedText)[19]? = some "@12:2 drop 0 field 0 field 1" ∧
    ∃ n ∈ g.nodes, n.key = ⟨mixedPin, "release", .function⟩ ∧ ∃ act parent outer mid inner last,
      TypedDrop.DropsAt n 2 false act ∧
      (∀ claim, claim ∈ cs ∧ claim.drop.position = ("release", 2) ↔
        claim = ⟨⟨"release", 2, false, 0, [.field 0, .field 1]⟩, act⟩) ∧
      g.node (Cleanup.key mixedPin 10) = some parent ∧
      parent.edges[0]? = some (.cleanup, outer) ∧ Resolves g outer mid ∧
      g.node (Cleanup.key mixedPin 9) = some mid ∧
      mid.edges[1]? = some (.cleanup, inner) ∧ Resolves g inner last ∧ Resolves g act last ∧
      g.node (Cleanup.key mixedPin 8) = some last ∧ last.body = .cleanup [] (.resource .readFile) := by
  obtain ⟨physical, _, n, member, key, act, name, idx, parent, k, last, row, site, retained,
      pos, walk, _, reaches, _, bound⟩ :=
    ordered_drop measurements.2.2 h (i := 0) (f := mixed.functions[0]) (j := 2)
      (line := "@12:2 drop 0 field 0 field 1") (loc := "@12:2") (conditional := false) (root := 0)
      (path := [.field 0, .field 1]) rfl rfl rfl
  have localSlot : some ("handles", 10) = some (name, idx) := pos
  cases Option.some.inj localSlot
  obtain ⟨_, _, root⟩ := walk.start
  obtain ⟨outer, mid, edge₁, _, toMid, tail⟩ := walk.step (fs := [9, 9]) (next := 9) rfl rfl
  obtain ⟨_, _, middle⟩ := tail.start
  obtain ⟨inner, child, edge₂, _, toChild, finish⟩ := tail.step (fs := [7, 8]) (next := 8) rfl rfl
  cases finish
  have ty : some "type \"ReadFile\" read_file" = some row := bound.slot
  cases Option.some.inj ty
  obtain ⟨t, read, shape⟩ := bound.shape
  have exactType : some (.leaf .readFile : FieldDrop.Ty) = some t := read
  cases Option.some.inj exactType
  exact ⟨physical, n, member, key, act, parent, outer, mid, inner, last,
    (site false act).mpr ⟨rfl, rfl⟩, retained.resolve_left (by simp), root.found,
    edge₁, toMid, middle.found, edge₂, toChild, reaches, bound.found, shape⟩

end Vva.UnitEffects.Scoped.Ordered
