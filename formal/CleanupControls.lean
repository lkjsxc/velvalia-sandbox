import ScopedDeclarations

/-!
Controls for Scoped.cleanups. The pinned comparison already checks L1
and every measured drop. Change unused nodes together with their rows
so those checks continue to pass. Exercise the inventory separately too.
-/
namespace Vva.UnitEffects.Scoped.CleanupControls
open Coverage Pinned.Fixture Coverage.Fixture Direct.Fixture FieldDrop.Fixture Scoped.Fixture

private def refusedDirect (g : Graph) (a : Assignment) : Prop :=
  Pinned.check directPin directText direct [] g a = some true ∧
  ¬ Cleanup.Exact directPin Framing.direct.types g ∧
  check directPin directText direct [] [provider, app] g a = false

private def extend (g : Graph) (a : Assignment) (pin : UnitKey) : Graph × Assignment :=
  let spare : Id := ⟨pin, "t100", .cleanup⟩
  (initial (⟨spare, .cleanup [] .scalar⟩ :: g.nodes), (spare, []) :: a)

theorem surplus :
    let d := extend (fixture release) Direct.Fixture.rows directPin
    let f := extend originalGraph FieldDrop.Fixture.rows fieldPin
    Framing.direct.types[100]? = none ∧ Framing.field.types[100]? = none ∧
    refusedDirect d.1 d.2 ∧
    Pinned.check fieldPin fieldText field originalClaims f.1 f.2 = some true ∧
    ¬ Cleanup.Exact fieldPin Framing.field.types f.1 ∧
    check fieldPin fieldText field originalClaims [handles] f.1 f.2 = false := by
  unfold refusedDirect
  decide +kernel

-- The unused f64 is t6, after the two definitions in this descriptor.
-- Reordering preserves identity. Removing the node or changing its pin
-- while keeping the same symbol and scalar shape loses that identity.
theorem identity :
    let nodes := (fixture release).nodes
    let rows := Direct.Fixture.rows
    let foreign : Id := ⟨fieldPin, "t6", .cleanup⟩
    directCheck [provider, app] (initial nodes.reverse) = true ∧
    refusedDirect (initial (nodes.eraseIdx 8)) (rows.eraseIdx 8) ∧
    refusedDirect (initial (nodes.set 8 ⟨foreign, .cleanup [] .scalar⟩))
      (rows.set 8 (foreign, [])) := by
  unfold refusedDirect
  decide +kernel

-- A borrowed reference charges nothing. A hidden destructor can also
-- satisfy L1 if the candidate supplies the corresponding close row.
theorem shape :
    let nodes := (fixture release).nodes
    let rows := Direct.Fixture.rows
    let scalar : Id := ⟨directPin, "t6", .cleanup⟩
    let file : Id := ⟨directPin, "t7", .cleanup⟩
    refusedDirect (initial (nodes.set 8 ⟨scalar, .cleanup [] (.ref file)⟩)) rows ∧
    refusedDirect (initial (nodes.set 8 ⟨scalar, .cleanup [release] .scalar⟩))
      (rows.set 8 (scalar, Resource.labels .file)) := by
  unfold refusedDirect
  decide +kernel

private def children (refs : List Id) : Graph :=
  { originalGraph with nodes := originalGraph.nodes.modify 10 fun n =>
      { n with body := .cleanup [] (.struct refs) } }

-- Preserve two separate File positions followed by a ReadFile. Both
-- resource kinds have the same close label.
theorem fields :
    let file : Id := ⟨fieldPin, "t7", .cleanup⟩
    let input : Id := ⟨fieldPin, "t8", .cleanup⟩
    let alias : Id := ⟨fieldPin, "right", .cleanup⟩
    let via := children [file, alias, input]
    let redirect := fun target => { via with aliases := (alias, target) :: via.aliases }
    fieldCheck [handles] (redirect file) = true ∧
    ¬ Cleanup.Exact fieldPin Framing.field.types (redirect input) ∧
    ¬ Cleanup.Exact fieldPin Framing.field.types (children [file, input]) ∧
    ¬ Cleanup.Exact fieldPin Framing.field.types (children [input, file, file]) := by
  decide +kernel

end Vva.UnitEffects.Scoped.CleanupControls
