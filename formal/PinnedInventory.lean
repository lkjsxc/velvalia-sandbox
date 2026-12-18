import InstructionCoverage

/-!
The local runner supplies the measured UnitKeys and the complete printable
ASCII files, including each LF. It runs the stored checker on private copies.
We assume stable bytes from that check through SHA-256 and faithful quotation,
and an independently authorized expected principal and digest. The principal
labels here are fixture conventions. The IR does not attest them.

The lookup is closed over these measurements. Lean neither computes SHA-256 nor
authenticates the caller, filesystem, checker, or manifest. Within this domain
the comparison uses the entire text, including metadata outside the projections.
It needs no inference from equality of hashes to equality of arbitrary files.
-/
namespace Vva.UnitEffects.Pinned
open Coverage

/-- One closed table for lookup and for properties of all measured files. -/
def files : List (UnitKey × String) :=
  [(directScope, directText), (fieldScope, fieldText), (optionalScope, optionalText),
   (reemittedScope, reemittedText), (twoLevelScope, twoLevelText), (gridScope, gridText),
   (mixedScope, mixedText), (packetScope, packetText), (twinScope, twinText),
   (arrayFirstScope, arrayFirstText), (arraySecondScope, arraySecondText),
   (arrayEmptyScope, arrayEmptyText), (arrayFirstIfScope, arrayFirstIfText),
   (inferredScope, inferredText), (inferredIfScope, inferredIfText),
   (spareIfScope, spareIfText), (spareOffScope, spareOffText),
   (spareOffEmptyScope, spareOffEmptyText)]

theorem distinct_files : (files.map Prod.fst).Nodup := by decide +kernel

/-- Look up the independent measurement before inspecting any candidate data. -/
def checkedText (expected : UnitKey) : Option String :=
  (files.find? fun item => decide (expected = item.1)).map Prod.snd

/-- The candidate cannot supply a separate decoding, type table or L1 graph.
A missing result refuses identity or coverage. A false result refuses the
typed comparison or the effect check. -/
def check (expected : UnitKey) (text : String) (c : Inventory) (cs : List FieldDrop.Claim)
    (g : Graph) (a : Assignment) : Option Bool :=
  if checkedText expected = some text then
    let lines := linesOf text
    gate expected lines c fun inv => compareSites lines cs g inv && checkEffects g a
  else none

variable {expected : UnitKey} {text : String} {c : Inventory} {cs : List FieldDrop.Claim}
  {g : Graph} {a : Assignment}

/-- Includes coordinated changes to the candidate, graph, claims and assignment. -/
theorem changed_bytes {original : String} (known : checkedText expected = some original)
    (changed : text ≠ original) :
    check expected text c cs g a = none := by
  simp [check, known, Ne.symm changed]

/-- Every accepted graph is L1-valid for the assigned rows. Its call and drop
relations consume the same covered inventory and the same measured type section.
Use Direct.Exact.decoded_edge with Valid.checked, and TypedDrop.Exact.typed_cleanup
or FieldDrop.Exact.site for the selected extraction. -/
theorem accepted (h : check expected text c cs g a = some true) :
    checkedText expected = some text ∧ c.scope = expected ∧ Covered (linesOf text) c ∧
    Valid g a ∧ Direct.Exact (calls c) g ∧
    ∃ d, extract (linesOf text) c = some d ∧ d.Exact cs g := by
  unfold check at h
  split at h
  case isFalse => contradiction
  rename_i bound
  obtain ⟨scope, result, covered⟩ := coverage h
  obtain ⟨sites, effects⟩ := Bool.and_eq_true_iff.mp result
  obtain ⟨d, types, ok⟩ := any_some sites
  obtain ⟨direct, cleanup⟩ := of_decide_eq_true ok
  exact ⟨bound, scope, covered, check_effects_sound effects, direct, d, types, cleanup⟩

/-- Start at the numeric instruction in the measured body, without taking
membership in the candidate's call list as a premise. -/
theorem call_edge (h : check expected text c cs g a = some true)
    {raw : List (Block String)} {b : Block String} {i j dst k arg : Nat}
    {line loc target : String} (read : readBodies (linesOf text) = some raw)
    (body : raw[i]? = some b) (slot : b.code[j]? = some line)
    (call : parseLine (raw.map Block.name) line = some (loc, .call dst k arg target)) :
    ∃ n ∈ g.nodes, n.key = ⟨expected, b.name, .function⟩ ∧ ∃ ref child,
      Direct.CallsAt n j ref ∧ (.function, ref) ∈ n.edges ∧ Resolves g ref child ∧
      child.key = ⟨expected, target, .function⟩ := by
  obtain ⟨_, scope, ⟨_, parsed, _, covered⟩, valid, direct, _⟩ := accepted h
  cases Option.some.inj (read.symm.trans parsed)
  obtain ⟨d, present, name, _, _, _, _, code⟩ := covered i b body
  obtain ⟨_, entry, op⟩ := code j line slot
  cases Option.some.inj (call.symm.trans op)
  let site : Direct.Call := ⟨⟨expected, b.name, .function⟩, j, ⟨expected, target, .function⟩⟩
  have member : site ∈ calls c := by
    refine List.mem_flatMap.mpr ⟨d, List.mem_of_getElem? present, ?_⟩
    refine List.mem_filterMap.mpr ⟨_, List.mem_of_getElem? entry, ?_⟩
    simp only [scope, name, site]
  exact direct.decoded_edge valid.checked member

namespace Fixture
open Coverage.Fixture Direct.Fixture FieldDrop.Fixture

-- Expectations are supplied independently of CoverageInput and the candidate.
def directPin : UnitKey :=
  ⟨"fixture/direct.vvair",
   "sha256:f2631fcde17b7b6255b55c72ffee9ad4ede306337311f4d5dd59dd946994c838"⟩
def inferredPin : UnitKey :=
  ⟨"fixture/direct.vvair",
   "sha256:eb11257a760047b1e1412d217c4c05b3b33029ee1af3e575b63ac03f6f90b417"⟩
def inferredIfPin : UnitKey :=
  ⟨"fixture/direct.vvair",
   "sha256:91ab2a337d84cfc979f42e3c7e83ff2aaef88c15d3d6c9ad2f320b246246ad83"⟩
def spareIfPin : UnitKey :=
  ⟨"fixture/direct.vvair",
   "sha256:9fc642fcbb4a543f8ac2bf32df1e391390113c49116c369cb51b12486e1b7b98"⟩
def spareOffPin : UnitKey :=
  ⟨"fixture/direct.vvair",
   "sha256:a955ea726b8ca0d21098c1ebc482e9ebfc459611fce912e99ede44dbc264fa72"⟩
def spareOffEmptyPin : UnitKey :=
  ⟨"fixture/direct.vvair",
   "sha256:6298a4552116def98ce41af20f1b29bc6ac5c2e602b62cde6a701ff08adf2da0"⟩

def fieldPin : UnitKey :=
  ⟨"fixture/field-drop.vvair",
   "sha256:0855b02dee581d36648cfd52d23f0d59e84039f59f98aa4574a206f8dafc3d15"⟩

def twoLevelPin : UnitKey :=
  ⟨"fixture/two-level.vvair",
   "sha256:c93b9a40243387838c8797d50f8a098365181bbd63aee61e79c97737a3b02971"⟩
def gridPin : UnitKey :=
  ⟨"fixture/grid-same.vvair",
   "sha256:f50e5939e831e0c5cf8f0c0c0b3d6f88d53070eb17c17c132f9cc5ff6e11acd9"⟩
def mixedPin : UnitKey :=
  ⟨"fixture/grid-mixed.vvair",
   "sha256:22a77355d12bc74f98f26bf0651f4b16475e77368b98f66a55e9c1d0ce8c0a0e"⟩

def packetPin : UnitKey :=
  ⟨"fixture/language__check__tests__payload_moves_and_field_writes_preserve_the_enclosing_enum_tag_0002.vvair",
   "sha256:618ab4103f731afccb225c836a7d714245b0aab6f9b22274245c719eee562605"⟩
def twinPin : UnitKey :=
  ⟨"fixture/packet-twin.vvair",
   "sha256:9de4c218d2c13d318317bc16890b85a29a244d8aece500d14ae0c9eb130fb058"⟩

def arrayFirstPin : UnitKey :=
  ⟨"fixture/array-first.vvair",
   "sha256:5a3b44d31bfd897f8a9eb918b8ffce7946094e668eaec92df3c164b7d2ee215d"⟩
def arraySecondPin : UnitKey :=
  ⟨"fixture/array-second.vvair",
   "sha256:b4de5245987cecf1025864dd4be635c01cc171351854dd9892e9a5731944668d"⟩
def arrayEmptyPin : UnitKey :=
  ⟨"fixture/array-empty.vvair",
   "sha256:33ef85a9927178b7bc81b9345b83eba8b169ee01e7381e13eaeb02da15adc186"⟩
-- One opcode changes under the same fixture principal.
def arrayFirstIfPin : UnitKey :=
  ⟨"fixture/array-first.vvair",
   "sha256:de5ad557e3cf87974494d36595b4b535ec0bd90f53181665447bb921bd665af0"⟩

def optionalPin : UnitKey :=
  ⟨"fixture/optional-ceilings.vvair",
   "sha256:a44c131efde7b4aba2c7e67d67f2a35fd23d05c032e00e7f51428bb2886a9d30"⟩

theorem pins :
    checkedText directPin = some directText ∧ checkedText fieldPin = some fieldText := by
  decide +kernel

-- Compare the actual computed tables and places to the two hand transcriptions.
-- Reduction under equality traverses the entire file before comparing slots.
set_option maxRecDepth 4096 in
theorem extraction :
    extract directLines direct = some (.roots TypedDrop.Fixture.decoded) ∧
    extract fieldLines field = some (.fields FieldDrop.Fixture.decoded) := by
  constructor <;> rfl

theorem original :
    check directPin directText direct [] (fixture release) Direct.Fixture.rows = some true ∧
    check fieldPin fieldText field originalClaims originalGraph FieldDrop.Fixture.rows =
      some true := by
  decide +kernel

-- Re-emission keeps the function and type order. It quotes the operation
-- and adds column one to every location. Update all candidate locations.
def canonical (unit : UnitKey) : Inventory :=
  ⟨unit, direct.bodies.map fun b =>
    { b with code := b.code.map fun ((loc, op), i) => ((loc ++ ":1", op), i) }⟩

theorem reemission (inv : Inventory) (claims : List FieldDrop.Claim)
    (graph : Graph) (rows : Assignment) :
    check directPin reemittedText inv claims graph rows = none :=
  changed_bytes pins.1 (by decide +kernel)

-- With the original identity copied onto both sides, the old comparison
-- succeeds on the changed text. Re-keying every graph and row entry instead
-- succeeds under the new measurement. Neither change satisfies the old pin.
theorem common_substitution :
    let stale := canonical directPin
    let fresh := canonical reemittedScope
    let relabeled := { direct with scope := reemittedScope }
    let graph := graphFor reemittedScope { release with scope := reemittedScope }
    let rows := rowsFor reemittedScope
    reemittedScope.principal = directPin.principal ∧ reemittedScope.identity ≠ directPin.identity ∧
    gate directPin (linesOf reemittedText) stale
      (compareSites (linesOf reemittedText) [] (fixture release)) = some true ∧
    check directPin reemittedText stale [] (fixture release) Direct.Fixture.rows = none ∧
    gate reemittedScope directLines relabeled (compareSites directLines [] graph) = some true ∧
    check reemittedScope directText relabeled [] graph rows = none ∧
    check reemittedScope reemittedText fresh [] graph rows = some true ∧
    check directPin reemittedText fresh [] graph rows = none := by
  decide +kernel

theorem wrong_principal :
    let other := { directPin with principal := fieldPin.principal }
    let claim := { direct with scope := other }
    let graph := graphFor other { release with scope := other }
    let rows := rowsFor other
    gate other directLines claim (compareSites directLines [] graph) = some true ∧
    checkEffects graph rows = true ∧
    check other directText claim [] graph rows = none ∧
    check directPin directText claim [] graph rows = none := by
  decide +kernel

-- Vary the input type section below the pin check. Both body scans still
-- succeed. The original graph has a File cleanup and field order [7,7,8].
theorem type_changes :
    let scalar := directLines.set 9 "type \"File\" int 64 unsigned"
    let changed := fieldLines.set 11 "type \"Handles\" struct move \"left\" 7 \"right\" 8 \"input\" 7"
    (extract scalar direct).isSome = true ∧ (extract changed field).isSome = true ∧
    gate directPin scalar direct (compareSites scalar [] (fixture release)) = some false ∧
    gate fieldPin changed field (compareSites changed originalClaims originalGraph) =
      some false := by
  decide +kernel

-- A missing unit leaves both drops intact. A redirected call keeps the
-- same effect row. The two failures occur on opposite sides of coverage.
theorem inventory_and_sites :
    let missing := { field with bodies := field.bodies.map fun b => { b with code := b.code.tail } }
    let self := fixture ⟨directPin, "app::close", .function⟩
    compareSites fieldLines originalClaims originalGraph missing = true ∧
    check fieldPin fieldText missing originalClaims originalGraph FieldDrop.Fixture.rows = none ∧
    checkEffects self Direct.Fixture.rows = true ∧
    check directPin directText direct [] self Direct.Fixture.rows = some false := by
  decide +kernel

-- The same sites still match after tightening the caller's ceiling.
-- L1 success for the original graph cannot validate this one.
theorem same_graph :
    let good := fixture release
    let bad := { good with nodes := good.nodes.modify 1 fun n =>
      match n.body with
      | .defined sig _ sites => { n with body := .defined sig (some []) sites }
      | _ => n }
    compareSites directLines [] bad direct = true ∧
    checkEffects good Direct.Fixture.rows = true ∧
    checkEffects bad Direct.Fixture.rows = false ∧
    check directPin directText direct [] bad Direct.Fixture.rows = some false := by
  decide +kernel

end Fixture
end Vva.UnitEffects.Pinned
