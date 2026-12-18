import ScopedDrop

/-!
Keep the calls and assigned rows valid when changing a cleanup. Test the
site and cleanup comparisons separately, since either can fail first.
The scalar control is checked as a standalone file by the runner, outside
the accepted pin set. It exercises both comparisons below that boundary.
-/
namespace Vva.UnitEffects.Scoped.DropControls
open Coverage Coverage.Fixture Direct.Fixture Pinned.Fixture Scoped.Fixture

private def t6 := Cleanup.key directPin 6
private def t7 := Cleanup.key directPin 7
private def dropRef : Id := ⟨directPin, "cleanup-alias", .cleanup⟩
private def callRef : Id := ⟨directPin, "call-alias", .function⟩

-- Hold both raw references fixed. Only the first alias destination varies.
private def via (dest : Id) : Graph :=
  let base := fixture callRef
  let nodes := base.nodes.modify 0 fun n =>
    { n with body := .defined provider.signature (some (Resource.labels .file)) [⟨0, .drop dropRef⟩] }
  { base with nodes, aliases := (dropRef, dest) :: (callRef, release) :: base.aliases }

private def sites (g : Graph) : Bool :=
  (g.node provider.key).any fun n =>
    match n.body with
    | .defined _ _ ss => Sites.check directPin Framing.direct.types
        (Framing.direct.functions.map Framing.Function.name) Framing.direct.functions[0].block g ss
    | _ => false

private def refused (g : Graph) : Prop :=
  Direct.Exact (calls direct) g ∧ checkEffects g rows = true ∧
  Pinned.check directPin directText direct [] g rows = some false ∧
  ¬ Exact directPin Framing.direct.types (Framing.direct.functions.map Framing.Function.block)
    [provider, app] g ∧ directCheck [provider, app] g = false

theorem target :
    t6 ≠ t7 ∧ (via t7).resolve dropRef = some t7 ∧ (via t6).resolve dropRef = some t6 ∧
    sites (via t7) = true ∧ sites (via t6) = false ∧
    Cleanup.Exact directPin Framing.direct.types (via t6) ∧
    directCheck [provider, app] (via t7) = true ∧ refused (via t6) := by
  unfold refused
  decide +kernel

private def changeFile (s : Shape) : Graph :=
  let g := via t7
  { g with nodes := g.nodes.map fun n =>
      if n.key = t7 then { n with body := .cleanup [] s } else n }

-- A scalar emits no close. ReadFile emits the same label as File.
-- Both keep the same type key and the same valid instruction sites.
theorem shape :
    Resource.labels .file = Resource.labels .readFile ∧
    sites (changeFile .scalar) = true ∧ sites (changeFile (.resource .readFile)) = true ∧
    ¬ Cleanup.Exact directPin Framing.direct.types (changeFile .scalar) ∧
    ¬ Cleanup.Exact directPin Framing.direct.types (changeFile (.resource .readFile)) ∧
    refused (changeFile .scalar) ∧ refused (changeFile (.resource .readFile)) := by
  unfold refused
  decide +kernel

-- Change just the two parameter slots in direct.vvair. Both definitions
-- still declare file_close. The t7 File node remains in the type inventory.
private def scalar : Framing.Layout :=
  { Framing.direct with functions := Framing.direct.functions.map fun f =>
      { f with locals := f.locals.set 0 ("owned", 6) } }

private def scalarPin : UnitKey :=
  ⟨"fixture/direct.vvair",
   "sha256:f0a40747b6fa9825c680c02ff04a9dedaa092c7a94bcf0cfab2cbc20d329e1db"⟩
private def sig := "(t6:f64)->t0:()"
private def decls := [provider, app].map fun d =>
  { d with key := { d.key with scope := scalarPin }, signature := sig }
private def inv : Inventory :=
  ⟨scalarPin, direct.bodies.map fun b => { b with locals := [6, 0] }⟩

private def scalarGraph (k : Nat) : Graph :=
  let callee := { release with scope := scalarPin }
  let base := graphFor scalarPin callee
  { base with nodes := base.nodes.map fun n =>
    match n.body with
    | .defined _ bound ss =>
      let actions := if n.key = callee then [⟨0, .drop (Cleanup.key scalarPin k)⟩] else ss
      { n with body := .defined sig bound actions }
    | _ => n }

theorem scalar_pair :
    let good := scalarGraph 6
    let bad := scalarGraph 7
    let raw := scalar.functions.map Framing.Function.block
    let compare := fun g => gate scalarPin scalar.rows inv (compareSites scalar.rows [] g)
    scalarControlScope = scalarPin ∧ scalarControlText = Framing.render scalar.rows ∧
    Pinned.checkedText scalarPin = none ∧
    linesOf (Framing.render scalar.rows) = scalar.rows ∧ readBodies scalar.rows = some raw ∧
    scalar.types[6]?.bind cleanupType = some (.leaf .scalar) ∧
    scalar.types[7]?.bind cleanupType = some (.leaf .file) ∧
    compare good = some true ∧ Exact scalarPin scalar.types raw decls good ∧
    checkEffects good (rowsFor scalarPin) = true ∧
    Direct.Exact (calls inv) bad ∧ checkEffects bad (rowsFor scalarPin) = true ∧
    Cleanup.Exact scalarPin scalar.types bad ∧
    compare bad = some false ∧ ¬ Exact scalarPin scalar.types raw decls bad := by
  decide +kernel

open FieldDrop.Fixture

-- The two File fields have the same type. Even changing the supplied
-- inventory and claim together must fail on the original checked text.
theorem sibling :
    let left := originalClaims.modify 0 fun c =>
      { c with drop := { c.drop with path := [.field 0] } }
    let forged := { field with bodies := field.bodies.map fun b =>
      { b with code := b.code.set 1 (("@12:1", .drop false 0 [.field 0]), 1) } }
    let compare := compareSites fieldLines left originalGraph
    let rows := FieldDrop.Fixture.rows
    left.map (FieldDrop.Claim.erase fieldPin) = TypedDrop.inventory originalGraph ∧
    checkEffects originalGraph rows = true ∧
    fieldCheck [handles] originalGraph = true ∧
    compare field = false ∧ compare forged = true ∧
    Pinned.check fieldPin fieldText field left originalGraph rows = some false ∧
    Pinned.check fieldPin fieldText forged left originalGraph rows = none ∧
    check fieldPin fieldText field left [handles] originalGraph rows = false ∧
    check fieldPin fieldText forged left [handles] originalGraph rows = false := by
  decide +kernel

end Vva.UnitEffects.Scoped.DropControls
