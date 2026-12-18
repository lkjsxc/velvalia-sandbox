import ScopedDeclarations

/-!
Controls for Scoped.ceiling. These use checked velvalia IR files, local
signature conventions and the same external premises as ScopedDeclarations.
Run with LEAN set to Lean 4.19.0 and sh formal/check-direct-call-refinement.sh.
-/
namespace Vva.UnitEffects.Scoped.Ceilings
open Coverage Pinned.Fixture Coverage.Fixture Direct.Fixture FieldDrop.Fixture Scoped.Fixture

-- Replace only the graph declaration. Leave all sites and assigned rows fixed.
def replace (g : Graph) (i : Nat) (bound : Option Row) : Graph :=
  { g with nodes := g.nodes.modify i fun n =>
    match n.body with
    | .defined sig _ sites => { n with body := .defined sig bound sites }
    | _ => n }

private def readOp : Operation := .hostOp "file_read" (by decide)
private def wide : Row := [.close "file_close" (by decide), readOp]

-- All three removals pass the preceding checker, including L1.
theorem removal :
    let providerLost := replace (fixture release) 0 none
    let appLost := replace (fixture release) 1 none
    let fieldLost := replace originalGraph 0 none
    Pinned.check directPin directText direct [] providerLost Direct.Fixture.rows = some true ∧
    Pinned.check directPin directText direct [] appLost Direct.Fixture.rows = some true ∧
    Pinned.check fieldPin fieldText field originalClaims fieldLost FieldDrop.Fixture.rows =
      some true ∧
    directCheck [provider, app] providerLost = false ∧
    directCheck [provider, app] appLost = false ∧ fieldCheck [handles] fieldLost = false := by
  decide +kernel

-- Widening an uncalled definition preserves containment of the raw row.
-- Widening the provider alone also changes the charge at its caller.
theorem widening :
    let caller := replace (fixture release) 1 (some wide)
    let standalone := replace originalGraph 0 (some wide)
    checkEffects (replace (fixture release) 0 (some wide)) Direct.Fixture.rows = false ∧
    Pinned.check directPin directText direct [] caller Direct.Fixture.rows = some true ∧
    Pinned.check fieldPin fieldText field originalClaims standalone FieldDrop.Fixture.rows =
      some true ∧
    directCheck [provider, app] caller = false ∧ fieldCheck [handles] standalone = false := by
  decide +kernel

-- A different label or empty set already fails L1 on the effectful
-- specimens. Check the independent declaration test without that premise.
private def rejects (row : Row) : Prop :=
  let gd := replace (fixture release) 0 (some row)
  let gf := replace originalGraph 0 (some row)
  ¬ Exact directPin Framing.direct.types (Framing.direct.functions.map Framing.Function.block)
    [provider, app] gd ∧
  ¬ Exact fieldPin Framing.field.types (Framing.field.functions.map Framing.Function.block)
    [handles] gf ∧
  directCheck [provider, app] gd = false ∧ fieldCheck [handles] gf = false

theorem substitution : rejects [readOp] ∧ rejects [] := by
  unfold rejects
  decide +kernel

theorem spelling :
    readCeiling [] = some none ∧ readCeiling ["authority @1"] = some (some []) ∧
    readCeiling ["authority @1:3 file_read \"file_close\" file_read"] = some (some wide) ∧
    readCeiling ["authority @1 file_close", "authority @2"] = none ∧
    readCeiling ["authority @0/1:2 str_len"] = none ∧
    readCeiling ["authority @1 unknown_operation"] = none ∧
    readCeiling ["authority @1 \"file_close"] = none ∧ readCeiling ["authority @"] = none := by
  decide +kernel

-- Three identical signatures and empty raw rows. Each definition is uncalled.
private def decl (i : Nat) (name : String) : Decl :=
  ⟨i, ⟨optionalPin, name, .function⟩, "(t0:())->t0:()"⟩

private def ds := [decl 0 "unbounded", decl 1 "pure", decl 2 "wide"]
private def assignment : Assignment := ds.map fun d => (d.key, [])
private def inv : Inventory :=
  ⟨optionalPin,
    [⟨"unbounded", 0, none, [0], [(("@1:1", .ret 0), 0)]⟩,
     ⟨"pure", 0, some [], [0], [(("@2:1", .ret 0), 0)]⟩,
     ⟨"wide", 0, some wide, [0], [(("@3:1", .ret 0), 0)]⟩]⟩

private def graph : Graph :=
  initial (ds.zipWith (fun d bound => ⟨d.key, .defined d.signature bound []⟩)
    [none, some [], some wide])

private def accepts (candidate : Inventory) (g : Graph) :=
  check optionalPin optionalText candidate [] ds g assignment

-- An empty callable promise can select the pure function without changing
-- any row. None of the three returns constructs that callable.
theorem no_bindings :
    let target := (decl 1 "pure").key
    let w : Witness := ⟨(optionalPin, 0), .bind ⟨"extra", .callable, []⟩ target⟩
    let extra := { graph with witnesses := [w] }
    accepts inv graph = true ∧
    Pinned.check optionalPin optionalText inv [] extra assignment = some true ∧
    accepts inv extra = false := by
  decide +kernel

-- The explicitly pure function has a valid contract, even when both
-- the effective row and the written ceiling are empty.
theorem no_publications :
    let target := decl 1 "pure"
    let slot : Binding := ⟨optionalPin, "pure"⟩
    let p : Publication := ⟨slot, target.key, ⟨slot, target.signature, some [], []⟩⟩
    let extra := { graph with publications := [p] }
    accepts inv graph = true ∧
    Pinned.check optionalPin optionalText inv [] extra assignment = some true ∧
    accepts inv extra = false := by
  decide +kernel

-- This scalar-only descriptor has no cleanup table. Even a real type
-- slot cannot justify injecting a cleanup node into it.
theorem no_cleanups :
    let key : Id := ⟨optionalPin, "t0", .cleanup⟩
    let extra := initial (⟨key, .cleanup [] .scalar⟩ :: graph.nodes)
    let rows := (key, []) :: assignment
    Cleanup.expanded Framing.optional.types = false ∧
    accepts inv graph = true ∧
    Pinned.check optionalPin optionalText inv [] extra rows = some true ∧
    check optionalPin optionalText inv [] ds extra rows = false := by
  decide +kernel

theorem presence :
    let added := replace graph 0 (some [])
    let removed := replace graph 1 none
    let changed := replace graph 2 (some [readOp])
    effective none [] = effective (some []) [] ∧
    accepts inv graph = true ∧
    Pinned.check optionalPin optionalText inv [] added assignment = some true ∧
    Pinned.check optionalPin optionalText inv [] removed assignment = some true ∧
    Pinned.check optionalPin optionalText inv [] changed assignment = some true ∧
    accepts inv added = false ∧ accepts inv removed = false ∧ accepts inv changed = false := by
  decide +kernel

-- Swap the absent and empty ceilings in the inventory and graph, preserving
-- the multiset of declarations. The measured order is independent of both.
theorem coordinated :
    let swapped := replace (replace graph 0 (some [])) 1 none
    let bodies := inv.bodies.modify 0 fun b => { b with declared := some [] }
    let candidate := { inv with bodies := bodies.modify 1 fun b => { b with declared := none } }
    checkEffects swapped assignment = true ∧
    compareSites (linesOf optionalText) [] swapped candidate = true ∧
    accepts inv swapped = false ∧ accepts candidate swapped = false := by
  decide +kernel

end Vva.UnitEffects.Scoped.Ceilings
