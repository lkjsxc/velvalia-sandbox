import ScopedDeclarations

/-!
Controls for the empty construction inventory. Keep every node, site and
assignment fixed. The pinned comparison, including L1, accepts these witnesses.
-/
namespace Vva.UnitEffects.Scoped.ConstructionControls
open Coverage Pinned.Fixture Coverage.Fixture Direct.Fixture FieldDrop.Fixture Scoped.Fixture

private def bind (target : Id) (i : Nat) : Witness :=
  ⟨(target.scope, i), .bind ⟨"extra", .callable, Resource.labels .file⟩ target⟩

theorem surplus :
    let d := { fixture release with witnesses := [bind release 100] }
    let f := { originalGraph with witnesses := [bind handles.key 100] }
    Pinned.check directPin directText direct [] d Direct.Fixture.rows = some true ∧
    Pinned.check fieldPin fieldText field originalClaims f FieldDrop.Fixture.rows = some true ∧
    directCheck [provider, app] d = false ∧ fieldCheck [handles] f = false := by
  decide +kernel

-- Reuse the actual call's zero-based file row and target. The call does
-- not construct a callable. A dyn witness can even have no entries.
theorem occupied :
    let d := { fixture release with witnesses := [bind release 22] }
    let dyn : Witness := ⟨(directPin, 0), .dyn "extra" [] [] false [] none⟩
    let f := { fixture release with witnesses := [dyn] }
    (linesOf directText)[22]? = some "@18 call 1 0 0" ∧
    Pinned.check directPin directText direct [] d Direct.Fixture.rows = some true ∧
    directCheck [provider, app] d = false ∧ dyn.entries = [] ∧
    Pinned.check directPin directText direct [] f Direct.Fixture.rows = some true ∧
    directCheck [provider, app] f = false := by
  decide +kernel

-- Re-key the declarations, inventory, graph and assignment together.
theorem reemitted :
    let key := { release with scope := reemittedScope }
    let g := graphFor reemittedScope key
    let ds := [provider, app].map fun d => { d with key := { d.key with scope := reemittedScope } }
    let inv := canonical reemittedScope
    let rows := rowsFor reemittedScope
    let extra := { g with witnesses := [bind key 100] }
    check reemittedScope reemittedText inv [] ds g rows = true ∧
    Pinned.check reemittedScope reemittedText inv [] extra rows = some true ∧
    check reemittedScope reemittedText inv [] ds extra rows = false := by
  decide +kernel

end Vva.UnitEffects.Scoped.ConstructionControls
