import GenericOwnerFiles

namespace GenericOwnerControls
open GenericOwnerRows GenericOwners UnitSealRows
set_option maxRecDepth 32768
set_option maxHeartbeats 0

private def rows (name : String) : List String :=
  (GenericOwnerFiles.files.lookup name).getD []

private def owner := rows "owner"
private def adapter := rows "adapter"

theorem whole_files_admitted :
    checked "owner" "client" owner adapter = true := by decide +kernel

/-- The owner-looking adapter name still binds as a client definition. The
three actual call rows bind owner::read, owner::make, and the client adapter. -/
theorem decoded_call_targets :
    calls "owner" "client" owner adapter =
      some [⟨2,0,"@30",1,⟨"owner","owner::read"⟩⟩,
            ⟨3,0,"@40",0,⟨"owner","owner::make"⟩⟩,
            ⟨3,3,"@43",2,⟨"client","owner::adapt<u8>"⟩⟩] := by decide +kernel

theorem third_instantiator :
    calls "owner" "third" owner adapter =
      some [⟨2,0,"@30",1,⟨"owner","owner::read"⟩⟩,
            ⟨3,0,"@40",0,⟨"owner","owner::make"⟩⟩,
            ⟨3,3,"@43",2,⟨"third","owner::adapt<u8>"⟩⟩] := by decide +kernel

theorem reexport_preserves_original :
    forwarded "owner" "facade" owner adapter [1] =
      some [⟨"owner","owner::read"⟩] := by decide +kernel

theorem forged_owner_is_local :
    (table "owner" "client" owner (rows "forged-owner")).bind (fun t => resolve t 2) =
      some ⟨"client","owner::adapt<u8>"⟩ := by decide +kernel

theorem forged_owner_denied :
    verdict "owner" "client" owner (rows "forged-owner") =
      .denied ⟨2,0,"@30"⟩ ⟨.project,7⟩ ⟨"owner",7⟩ := by decide +kernel

theorem forged_target_denied :
    calls "owner" "client" owner (rows "forged-target") = none := by decide +kernel

theorem abstract_exact_twin :
    checked "owner" "client" (rows "abstract-owner") (rows "abstract-client") = true := by decide +kernel

theorem abstract_concrete_substitution_refused :
    (UnitSealRows.pair "owner" "client" (rows "abstract-owner") (rows "abstract-substitution")).isNone = true := by decide +kernel

theorem forged_construction_denied :
    verdict "owner" "client" owner (rows "forged-construct") =
      .denied ⟨2,1,"@40"⟩ ⟨.construct,7⟩ ⟨"owner",7⟩ := by decide +kernel

theorem forged_destructure_denied :
    verdict "owner" "client" owner (rows "forged-destructure") =
      .denied ⟨2,1,"@41"⟩ ⟨.destructure,7⟩ ⟨"owner",7⟩ := by decide +kernel

theorem forged_match_denied :
    verdict "owner" "client" (rows "enum-owner") (rows "forged-match") =
      .denied ⟨2,1,"@89"⟩ ⟨.matchTag,9⟩ ⟨"owner",9⟩ := by decide +kernel

theorem bound_callable_selects_original :
    calls "owner" "client" owner (rows "bound-adapter") =
      some [⟨2,0,"@50",0,⟨"owner","owner::make"⟩⟩,
            ⟨2,2,"@52",1,⟨"owner","owner::read"⟩⟩] := by decide +kernel

private def adapterTable : BindingTable :=
  (table "owner" "client" owner adapter).getD ⟨"",[],[]⟩

theorem decoded_read_origin :
    resolve adapterTable 1 = some ⟨"owner","owner::read"⟩ := by decide +kernel

theorem decoded_frame_entry (frame : Frame) :
    enter adapterTable 1 frame = some ⟨"owner",frame.executing :: frame.callers⟩ :=
  enter_original decoded_read_origin

theorem decoded_frame_return (frame : Frame) :
    (enter adapterTable 1 frame).bind leave = some frame :=
  return_restores_caller decoded_read_origin

/-- Apply the universal access result to these exact decoded files, rather
than asserting that a caller of an owner operation inherits its privilege. -/
theorem decoded_adapter_no_access
    (decoded : UnitSealRows.pair "owner" "client" owner adapter = some image)
    (unitIn : u ∈ image) (bodyIn : f ∈ u.definitions) (rowIn : r ∈ f.rows)
    (sealedAt : u.scope.owner use.ty = some decl)
    (foreign : u.scope.principal ≠ decl.principal) :
    ¬ UnitSeal.Accesses u.scope r.op use := by
  intro access
  exact foreign (file_owner_only whole_files_admitted decoded unitIn bodyIn rowIn access sealedAt)

/-- Quote and account for the complete executed case inventory as well. -/
theorem inventory :
    GenericOwnerCases.rows = [
      "owner adapter pass 42",
      "owner forged-owner seal @30",
      "owner forged-target target @30",
      "abstract-owner abstract-client pass 42",
      "abstract-owner abstract-substitution import none",
      "owner forged-construct seal @40",
      "owner forged-destructure seal @41",
      "enum-owner forged-match seal @89",
      "owner bound-adapter pass 42"] := by decide +kernel

#print axioms whole_files_admitted
#print axioms decoded_call_targets
#print axioms third_instantiator
#print axioms reexport_preserves_original
#print axioms forged_owner_is_local
#print axioms forged_owner_denied
#print axioms forged_target_denied
#print axioms abstract_exact_twin
#print axioms abstract_concrete_substitution_refused
#print axioms forged_construction_denied
#print axioms forged_destructure_denied
#print axioms forged_match_denied
#print axioms bound_callable_selects_original
#print axioms decoded_read_origin
#print axioms decoded_frame_entry
#print axioms decoded_frame_return
#print axioms decoded_adapter_no_access
#print axioms inventory
end GenericOwnerControls
