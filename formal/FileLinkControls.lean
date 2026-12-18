import FileLinkFixture

namespace Vva.UnitEffects.FileLink.Controls
open Fixture

set_option maxRecDepth 4096

def original := (providerView .current).unit
def twin := (providerView .late).unit
def client := appView.unit

theorem real_split :
    (link (providerIR .current) original client [selection]).isSome = true := by
  have matchesInput : corresponds (providerIR .current) original client [selection] = true :=
    correspondence.mpr ⟨measured, rfl, rfl, rfl, rfl⟩
  rw [link, if_pos matchesInput]
  decide +kernel

theorem same_row_twin :
    (owner .late).summary fileRow = release.summary ∧
    TypedDrop.DropsAt (owner .late) 1 false file.key ∧
    checkUnit twin = true ∧ (linkUnits [twin, client] [selection]).isSome = true := by
  refine ⟨?_, ⟨_, _, _, rfl, List.mem_cons_self⟩, ?_⟩
  · decide +kernel
  decide +kernel

def wrongBody := corresponds (providerIR .current) twin client [selection]
theorem different_body :
    wrongBody = false ∧
    corresponds (providerIR .late) original client [selection] = false ∧
    corresponds (providerIR .late) twin client [selection] = false := by
  simp only [wrongBody, corresponds, measured_slots]
  decide +kernel

-- These alternative graphs pass the same abstract effect linker.
-- The measurement fixes slot order, coverage, origin and File's shape.
private def reordered := {client with publications := client.publications.reverse}
private def missing := {client with publications := client.publications.take 1}
private def redirected := {client with
  publications := [publish (slot app close), publish (origin app release, root, close)]}
private def otherFile :=
  {original with nodes := original.nodes.set 8 ⟨file.key, .cleanup [] (.resource .readFile)⟩}

theorem publications :
    (linkUnits [original, reordered] [selection]).isSome = true ∧
    (linkUnits [original, missing] [selection]).isSome = true ∧
    (linkUnits [original, redirected] [selection]).isSome = true ∧
    corresponds (providerIR .current) original reordered [selection] = false ∧
    corresponds (providerIR .current) original missing [selection] = false ∧
    corresponds (providerIR .current) original redirected [selection] = false := by
  simp only [corresponds, measured_slots]
  decide +kernel

theorem cleanup_shape :
    Resource.labels .readFile = fileRow ∧
    (linkUnits [otherFile, client] [selection]).isSome = true ∧
    corresponds (providerIR .current) otherFile client [selection] = false := by
  simp only [corresponds, measured_slots]
  decide +kernel

theorem wrong_mapping :
    corresponds (providerIR .current) original client [⟨root, release.binding⟩] = false ∧
    corresponds (providerIR .current) original client [⟨imported, origin app release⟩] = false := by
  simp only [corresponds, measured_slots]
  decide +kernel

-- Probe the reader itself, independently of the whole-capture equality.
-- Keep the public symbol and row, changing just the recorded owner.
theorem changed_input :
    extract (Capture.rows.set 51 "import-function 0 1") .current = none ∧
    extract (Capture.rows.set 65 ("public 1 false app " ++ app.identity ++
      " provider::release file_close")) .current = none := by decide +kernel

end Vva.UnitEffects.FileLink.Controls
