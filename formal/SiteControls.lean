import ScopedDeclarations

/-!
Kernel controls for Scoped.actions. Keep the measured text, declaration
claims and assigned rows fixed. Check Scoped.Exact separately wherever an
earlier projection or L1 might independently reject the changed sites.
-/
namespace Vva.UnitEffects.Scoped.SiteControls
open Coverage Pinned.Fixture Coverage.Fixture Direct.Fixture FieldDrop.Fixture Scoped.Fixture

private def edit (graph : Graph) (i : Nat) (change : List Site → List Site) : Graph :=
  { graph with nodes := graph.nodes.modify i fun n =>
    match n.body with
    | .defined sig declared sites =>
      { n with body := .defined sig declared (change sites) }
    | _ => n }

private def extra (graph : Graph) (i j : Nat) : Graph :=
  edit graph i fun sites => sites ++ [⟨j, .invoke ⟨"extra", .callable, []⟩⟩]

private def rejectsDirect (g : Graph) : Prop :=
  ¬ Exact directPin Framing.direct.types (Framing.direct.functions.map Framing.Function.block)
    [provider, app] g ∧ directCheck [provider, app] g = false

private def rejectsField (g : Graph) : Prop :=
  ¬ Exact fieldPin Framing.field.types (Framing.field.functions.map Framing.Function.block)
    [handles] g ∧ fieldCheck [handles] g = false

-- An indirect invocation with an empty promise at a physical return
-- survives the earlier independent call and drop projections.
theorem returns :
    let caller := extra (fixture release) 1 1
    let standalone := extra originalGraph 0 3
    Framing.direct.functions[1]?.bind (fun f => f.code[1]?) = some "@19 return 1" ∧
    Framing.field.functions[0]?.bind (fun f => f.code[3]?) = some "@14:1 return 1" ∧
    Pinned.check directPin directText direct [] caller Direct.Fixture.rows = some true ∧
    Pinned.check fieldPin fieldText field originalClaims standalone FieldDrop.Fixture.rows =
      some true ∧
    rejectsDirect caller ∧ rejectsField standalone := by
  unfold rejectsDirect rejectsField
  decide +kernel

-- Delete the sole call, the provider's root drop, and each of the two
-- drops in the field specimen independently.
theorem missing :
    rejectsDirect (edit (fixture release) 1 (fun _ => [])) ∧
    rejectsDirect (edit (fixture release) 0 (fun _ => [])) ∧
    rejectsField (edit originalGraph 0 List.tail) ∧
    rejectsField (edit originalGraph 0 (List.take 1)) := by
  unfold rejectsDirect rejectsField
  decide +kernel

-- Try a silent unit, a second action at a call, a duplicate drop and the
-- first ordinal past the end. A per-instruction test alone misses the last.
theorem surplus :
    rejectsField (extra originalGraph 0 0) ∧
    rejectsDirect (extra (fixture release) 1 0) ∧
    rejectsField (edit originalGraph 0 fun ss => ss ++ ss.take 1) ∧
    rejectsDirect (extra (fixture release) 1 2) := by
  unfold rejectsDirect rejectsField
  decide +kernel

-- Resolve aliases before matching. A changed call destination, a guarded
-- drop and a different cleanup with the same close row all fail.
theorem targets :
    let alias : Id := ⟨directPin, "alias", .function⟩
    let base := fixture alias
    let t7 : Id := ⟨fieldPin, "t7", .cleanup⟩
    let t8 : Id := ⟨fieldPin, "t8", .cleanup⟩
    directCheck [provider, app] { base with aliases := (alias, release) :: base.aliases } =
      true ∧
    rejectsDirect { base with aliases := (alias, app.key) :: base.aliases } ∧
    rejectsField (edit originalGraph 0 fun ss => ⟨1, .dropIf t7⟩ :: ss.tail) ∧
    rejectsField (edit originalGraph 0 fun ss => ⟨1, .drop t8⟩ :: ss.tail) := by
  unfold rejectsDirect rejectsField
  decide +kernel

end Vva.UnitEffects.Scoped.SiteControls
