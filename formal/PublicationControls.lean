import ScopedDeclarations

/-!
Keep the measured definitions and assignments. Each supplied publication
matches a real definition's complete L1 contract, including its binding.
-/
namespace Vva.UnitEffects.Scoped.PublicationControls
open Coverage Pinned.Fixture Coverage.Fixture Direct.Fixture FieldDrop.Fixture Scoped.Fixture

private def fileExport (target : Decl) (slot : String) : Publication :=
  let row := Resource.labels .file
  let claim : Contract := ⟨⟨target.key.scope, target.key.symbol⟩, target.signature, some row, row⟩
  ⟨⟨target.key.scope, slot⟩, target.key, claim⟩

theorem surplus :
    let d := { fixture release with publications := [fileExport provider "unused-export"] }
    let f := { originalGraph with publications := [fileExport handles "unused-export"] }
    Pinned.check directPin directText direct [] d Direct.Fixture.rows = some true ∧
    Pinned.check fieldPin fieldText field originalClaims f FieldDrop.Fixture.rows = some true ∧
    directCheck [provider, app] d = false ∧ fieldCheck [handles] f = false := by
  decide +kernel

-- Treating every function as a provider export also changes the inventory,
-- even with the original names, roots and contracts.
theorem definitions :
    let ps := [provider, app].map fun d => fileExport d d.key.symbol
    let g := { fixture release with publications := ps }
    Pinned.check directPin directText direct [] g Direct.Fixture.rows = some true ∧
    directCheck [provider, app] g = false := by
  decide +kernel

-- Use an alias as the publication root under the new pin. L1 resolves
-- the alias to the correct definition. This still adds an export.
theorem reemitted :
    let key := { release with scope := reemittedScope }
    let g := graphFor reemittedScope key
    let root := { key with symbol := "alias" }
    let p := fileExport { provider with key := key } "unused-export"
    let extra := { g with aliases := (root, key) :: g.aliases, publications := [{ p with root }] }
    let ds := [provider, app].map fun d => { d with key := { d.key with scope := reemittedScope } }
    let inv := canonical reemittedScope
    let rows := rowsFor reemittedScope
    Pinned.check reemittedScope reemittedText inv [] extra rows = some true ∧
    check reemittedScope reemittedText inv [] ds extra rows = false := by
  decide +kernel

end Vva.UnitEffects.Scoped.PublicationControls
