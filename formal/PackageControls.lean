import PackageFiles

namespace PackageControls
open PackageRule PackageRows
set_option maxRecDepth 32768
set_option maxHeartbeats 0

private def rows (name : String) : List String := (PackageFiles.files.lookup name).getD []
private def emptyBody : Body := ⟨0,0,[],[],[]⟩
private def emptyDescriptor : Descriptor := ⟨"",⟨"",""⟩,"",0,0,0,none⟩
private def desc (index : Nat) : Descriptor :=
  ((PackageDescriptors.rows[index]?).bind descriptor).getD emptyDescriptor
private def makeTemplateDesc := desc 0
private def takeTemplateDesc := desc 1
private def makeDesc (name : String) : Descriptor :=
  { (if name == "client-i64" || name == "wrong-instruction" || ("foreign-".toList.isPrefixOf name.toList) then desc 2 else desc 4) with file := name }
private def takeDesc (name : String) : Descriptor :=
  { (if name == "client-i64" || name == "wrong-instruction" || ("foreign-".toList.isPrefixOf name.toList) then desc 3 else desc 5) with file := name }

private def makeT : Template :=
  (template (rows "template-make") makeTemplateDesc).getD ⟨⟨"",""⟩,"",0,0,emptyBody⟩
private def takeT : Template :=
  (template (rows "template-take") takeTemplateDesc).getD ⟨⟨"",""⟩,"",0,0,emptyBody⟩
private def instanceFor (templateFile clientFile : String) (td id : Descriptor) : Instance :=
  ((candidate (rows templateFile) (rows clientFile) td id "client").map
    (fun (_,_,i) => i)).getD ⟨⟨"",""⟩,"",0,0,[],emptyBody⟩
private def makeI : Instance :=
  instanceFor "template-make" "client-i64" makeTemplateDesc (makeDesc "client-i64")
private def i64Actual : Actual := ⟨true,none,false,false,[]⟩

/-- These propositions bind the universal model to complete decoded files and
explicitly quoted API descriptors, including the type-map substitutions. -/
theorem descriptors_complete :
    PackageDescriptors.rows.length = 6 ∧
    PackageDescriptors.rows.all (fun s => (descriptor s).isSome) = true := by decide +kernel

theorem templates_checked :
    template (rows "template-make") makeTemplateDesc = some makeT ∧
    template (rows "template-take") takeTemplateDesc = some takeT ∧
    abstractRows makeT = true ∧ abstractRows takeT = true := by decide +kernel

theorem decoded_make_instance :
    candidate (rows "template-make") (rows "client-i64") makeTemplateDesc
      (makeDesc "client-i64") "client" = some (makeT,i64Actual,makeI) := by decide +kernel

private def certificate : Certificate :=
  ⟨makeT,i64Actual,makeI,by decide +kernel,by decide +kernel⟩

theorem i64_item_copy_drop_admitted :
    ["client-i64","client-item","client-copy","client-drop"].all (fun name =>
      admitted (rows "template-make") (rows name) makeTemplateDesc (makeDesc name) "client" &&
      admitted (rows "template-take") (rows name) takeTemplateDesc (takeDesc name) "client") = true := by decide +kernel

theorem certified_family_only (member : row ∈ certificate.candidate.body.rows)
    (access : row.op.access = some brand) : brand = ⟨"owner","Vault"⟩ :=
  certified_access certificate member access

/-- Give each index a valid alternative so only the descriptor selects the pair. -/
private def makeWithAlternatives : List String :=
  let (decls,code) := (rows "template-make").dropLast.span (fun s => (Vva.Input.words s).head? != some "fn")
  decls ++ ["type \"Other<T>\" struct sealed move \"value\" 7"] ++ code ++
    ["fn \"helper\" 0 0","local \"$\" 0 let","@13:1 unit 0","@14:1 return 0","endfn"]

theorem exact_template_member_required :
    (template (makeWithAlternatives ++ ["seal-members 8 0"]) makeTemplateDesc).isSome = true ∧
    (template makeWithAlternatives makeTemplateDesc).isNone = true ∧
    ["seal-members 9 0","seal-members 8 1"].all (fun row =>
      let input := makeWithAlternatives ++ [row]
      (program input).isSome && (template input makeTemplateDesc).isNone) = true := by decide +kernel

theorem invalid_members_refused :
    [["seal-members 7 0"],["seal-members 8 2"],["seal-members 8"],["seal-members 8 0 1"],
     ["fn \"empty\" 0 0","endfn","seal-members 8 2"],
     ["seal-members 8 0","seal-members 8 0"]].all (fun suffix =>
      (program (makeWithAlternatives ++ suffix)).isNone) = true := by decide +kernel

theorem client_member_refused :
    let input := rows "client-i64" ++ ["seal-members 7 2"]
    (program input).isSome = true ∧
    (candidate (rows "template-make") input makeTemplateDesc (makeDesc "client-i64") "client").isNone = true ∧
    (client input (makeDesc "client-i64") 2).isNone = true := by decide +kernel

/-- Exact-brand permissions distinguish two families of the same principal. -/
theorem same_principal_other_family_refused :
    clientBodyOK [⟨"owner","Vault"⟩]
      [⟨"@1:1",.make ⟨"owner","Other"⟩ 0 1⟩] = false := by decide +kernel

theorem changed_instruction_decodes :
    (candidate (rows "template-make-edited") (rows "wrong-instruction") makeTemplateDesc (makeDesc "wrong-instruction") "client").isSome = true := by decide +kernel

theorem changed_instruction_refused :
    admitted (rows "template-make-edited") (rows "wrong-instruction") makeTemplateDesc (makeDesc "wrong-instruction") "client" = false := by decide +kernel

/-- A same-shaped extra scalar declaration is not a canonical primitive slot. -/
private def duplicatePrimitiveRows : List String :=
  (rows "client-i64").take 9 ++ ["type \"i64_duplicate\" int 64 signed"] ++
    (rows "client-i64").drop 9

theorem noncanonical_primitive_refused :
    (program duplicatePrimitiveRows).isSome = true ∧
    (candidate (rows "template-make") duplicatePrimitiveRows makeTemplateDesc
      {(makeDesc "client-i64") with mapping := some [0,1,2,8,4,5,6,3,7]} "client").isNone = true := by
  decide +kernel

/-- Descriptor consistency only: production obtains this brand by authenticated lookup. -/
theorem mismatched_declared_family_refused :
    admitted (rows "template-make") (rows "client-i64") makeTemplateDesc
      {(makeDesc "client-i64") with brand := ⟨"owner","OtherVault"⟩} "client" = false := by decide +kernel

theorem mismatched_declared_owner_refused :
    admitted (rows "template-make") (rows "client-i64") makeTemplateDesc
      {(makeDesc "client-i64") with brand := ⟨"client","Vault"⟩} "client" = false := by decide +kernel

theorem consumer_calls_allowed :
    clientAdmitted (rows "client-i64") (makeDesc "client-i64") 2 [] = true := by decide +kernel

theorem foreign_access_refused :
    ["foreign-construct","foreign-project","foreign-match"].all (fun name =>
      (client (rows name) (makeDesc name) 2).isSome &&
      !clientAdmitted (rows name) (makeDesc name) 2 []) = true := by decide +kernel

/-- Both templates carry one opaque token; take cleans only its moved shell. -/
theorem decoded_make_actions :
    actions makeT.body.rows = some [.move 0 1,.wrap 1 2,.ret 2 .wrapped] := by decide +kernel

theorem decoded_take_actions :
    actions takeT.body.rows = some [.unwrap 0 1,.dispose 0 false,.ret 1 .payload] := by decide +kernel

theorem decoded_make_run :
    run (entry .payload) [.move 0 1,.wrap 1 2,.ret 2 .wrapped] =
      some ⟨none,.wrapped,[],true,0⟩ := by decide +kernel

theorem decoded_take_run :
    run (entry .wrapped) [.unwrap 0 1,.dispose 0 false,.ret 1 .payload] =
      some ⟨none,.payload,[],true,0⟩ := by decide +kernel

theorem make_ownership_preserved :
    (State.mk none .wrapped [] true 0).carrier = none ∧
    (State.mk none .wrapped [] true 0).destroyed = 0 :=
  normal_return_preserves_payload decoded_make_run rfl

theorem take_ownership_preserved :
    (State.mk none .payload [] true 0).carrier = none ∧
    (State.mk none .payload [] true 0).destroyed = 0 :=
  normal_return_preserves_payload decoded_take_run rfl

theorem duplicate_abstract_parameter_refused :
    (template (rows "template-double") makeTemplateDesc).isNone = true := by decide +kernel

private def doubled : Template :=
  ((program (rows "template-double")).bind (fun p =>
    (body p 0 7 8 ⟨"owner","Vault"⟩ true).map (fun b => {makeT with body := b}))).getD makeT

theorem duplicate_refusal_is_ownership :
    (program (rows "template-double")).isSome = true ∧
    abstractRows doubled = true ∧ flow doubled = none := by decide +kernel

private def dropActual : Actual :=
  ((program (rows "client-drop")).bind (fun p => actual p "client" 7)).getD ⟨false,none,false,false,[]⟩
private def copyActual : Actual :=
  ((program (rows "client-copy")).bind (fun p => actual p "client" 7)).getD ⟨false,none,false,false,[]⟩

theorem client_destructor_bound :
    dropActual.owned = true ∧ dropActual.copy = false ∧
    cleanupTarget dropActual true = some "client/7/3/Item::drop" ∧
    cleanupTarget dropActual false = none := by decide +kernel

theorem client_copy_contract :
    copyActual.owned = true ∧ copyActual.copy = true ∧ copyActual.drop = none := by decide +kernel

theorem caller_drop_once :
    run (entry .payload) [.dispose 0 false] = some ⟨none,.payload,[],false,1⟩ ∧
    run (entry .payload) [.dispose 0 false,.dispose 0 false] = none := by decide +kernel

private def ordinary : Body :=
  (client (rows "client-i64") (makeDesc "client-i64") 2).getD emptyBody

theorem decoded_client_has_no_family_access (member : row ∈ ordinary.rows)
    (access : row.op.access = some brand) : False :=
  client_no_privilege (by decide +kernel : clientBodyOK [] ordinary.rows = true)
    member access (by simp)

private def editedT : Template :=
  (template (rows "template-make-edited") makeTemplateDesc).getD ⟨⟨"",""⟩,"",0,0,emptyBody⟩
private def editedI : Instance :=
  ((candidate (rows "template-make-edited") (rows "client-i64-edited") makeTemplateDesc (makeDesc "client-i64") "client").map
    (fun (_,_,i) => i)).getD ⟨⟨"",""⟩,"",0,0,[],emptyBody⟩
private def editedCertificate : Certificate :=
  ⟨editedT,i64Actual,editedI,by decide +kernel,by decide +kernel⟩

theorem private_edit_admitted :
    admitted (rows "template-make-edited") (rows "client-i64-edited") makeTemplateDesc
      (makeDesc "client-i64") "client" = true := by decide +kernel

theorem stale_instance_refused :
    admitted (rows "template-make-edited") (rows "client-i64") makeTemplateDesc
      (makeDesc "client-i64") "client" = false := by decide +kernel

theorem private_edit_changes_code :
    certificate.candidate.body.rows ≠ editedCertificate.candidate.body.rows := by decide +kernel

theorem decoded_cleanup_bounds :
    makeT.cleanupBound = false ∧ editedT.cleanupBound = false ∧
    takeT.cleanupBound = true := by decide +kernel

theorem private_edit_preserves_exposure :
    expose certificate = expose editedCertificate := by decide +kernel

/-- Equality bookkeeping, not a production cache-adequacy theorem. -/
theorem private_edit_exposure_transport (judgment : Exposure → Prop) :
    judgment (expose certificate) ↔ judgment (expose editedCertificate) :=
  exposure_judgment_transport certificate editedCertificate private_edit_preserves_exposure judgment

private def itemActual : Actual :=
  ((program (rows "client-item")).bind (fun p => actual p "client" 7)).getD ⟨false,none,false,false,[]⟩
private def takeI : Instance :=
  instanceFor "template-take" "client-i64" takeTemplateDesc (takeDesc "client-i64")
private def takeCertificate : Certificate :=
  ⟨takeT,i64Actual,takeI,by decide +kernel,by decide +kernel⟩
private def itemMakeI : Instance :=
  instanceFor "template-make" "client-item" makeTemplateDesc (makeDesc "client-item")
private def itemMakeCertificate : Certificate :=
  ⟨makeT,itemActual,itemMakeI,by decide +kernel,by decide +kernel⟩
private def itemTakeI : Instance :=
  instanceFor "template-take" "client-item" takeTemplateDesc (takeDesc "client-item")
private def itemTakeCertificate : Certificate :=
  ⟨takeT,itemActual,itemTakeI,by decide +kernel,by decide +kernel⟩
private def dropMakeI : Instance :=
  instanceFor "template-make" "client-drop" makeTemplateDesc (makeDesc "client-drop")
private def dropMakeCertificate : Certificate :=
  ⟨makeT,dropActual,dropMakeI,by decide +kernel,by decide +kernel⟩
private def dropTakeI : Instance :=
  instanceFor "template-take" "client-drop" takeTemplateDesc (takeDesc "client-drop")
private def dropTakeCertificate : Certificate :=
  ⟨takeT,dropActual,dropTakeI,by decide +kernel,by decide +kernel⟩
theorem decoded_additional_instances :
    candidate (rows "template-take") (rows "client-i64") takeTemplateDesc
      (takeDesc "client-i64") "client" = some (takeT,i64Actual,takeI) ∧
    candidate (rows "template-make") (rows "client-item") makeTemplateDesc
      (makeDesc "client-item") "client" = some (makeT,itemActual,itemMakeI) ∧
    candidate (rows "template-take") (rows "client-item") takeTemplateDesc
      (takeDesc "client-item") "client" = some (takeT,itemActual,itemTakeI) ∧
    candidate (rows "template-make") (rows "client-drop") makeTemplateDesc
      (makeDesc "client-drop") "client" = some (makeT,dropActual,dropMakeI) ∧
    candidate (rows "template-take") (rows "client-drop") takeTemplateDesc
      (takeDesc "client-drop") "client" = some (takeT,dropActual,dropTakeI) := by decide +kernel

theorem affine_actual_facts :
    itemActual.copy = false ∧ itemActual.drop = none ∧
    dropActual.copy = false ∧ dropActual.drop = some "client/7/3/Item::drop" := by
  decide +kernel

private def makeAdmission : Admission :=
  ⟨certificate,.payload,[.move 0 1,.wrap 1 2,.ret 2 .wrapped],
    ⟨none,.wrapped,[],true,0⟩,by decide +kernel,decoded_make_actions,decoded_make_run,rfl⟩

private def takeAdmission : Admission :=
  ⟨takeCertificate,.wrapped,[.unwrap 0 1,.dispose 0 false,.ret 1 .payload],
    ⟨none,.payload,[],true,0⟩,by decide +kernel,decoded_take_actions,decoded_take_run,rfl⟩

private def itemMakeAdmission : Admission :=
  ⟨itemMakeCertificate,.payload,[.move 0 1,.wrap 1 2,.ret 2 .wrapped],
    ⟨none,.wrapped,[],true,0⟩,by decide +kernel,decoded_make_actions,decoded_make_run,rfl⟩

private def itemTakeAdmission : Admission :=
  ⟨itemTakeCertificate,.wrapped,[.unwrap 0 1,.dispose 0 false,.ret 1 .payload],
    ⟨none,.payload,[],true,0⟩,by decide +kernel,decoded_take_actions,decoded_take_run,rfl⟩

private def dropMakeAdmission : Admission :=
  ⟨dropMakeCertificate,.payload,[.move 0 1,.wrap 1 2,.ret 2 .wrapped],
    ⟨none,.wrapped,[],true,0⟩,by decide +kernel,decoded_make_actions,decoded_make_run,rfl⟩

private def dropTakeAdmission : Admission :=
  ⟨dropTakeCertificate,.wrapped,[.unwrap 0 1,.dispose 0 false,.ret 1 .payload],
    ⟨none,.payload,[],true,0⟩,by decide +kernel,decoded_take_actions,decoded_take_run,rfl⟩

private def editedAdmission : Admission :=
  ⟨editedCertificate,.payload,[.nop,.nop,.move 0 1,.wrap 1 2,.ret 2 .wrapped],
    ⟨none,.wrapped,[],true,0⟩,by decide +kernel,by decide +kernel,by decide +kernel,rfl⟩

/-- Template checking and concrete correspondence jointly establish both the
frame boundary and transfer of the same single opaque payload account. -/
theorem decoded_package_judgment :
    (∀ r ∈ makeAdmission.certificate.candidate.body.rows, ∀ b,
      r.op.access = some b → b = makeAdmission.certificate.template.brand) ∧
    actions makeAdmission.certificate.candidate.body.rows = some makeAdmission.code ∧
    makeAdmission.result.carrier = none ∧ makeAdmission.result.destroyed = 0 :=
  admitted_package_sound makeAdmission

theorem edited_package_judgment :
    (∀ r ∈ editedAdmission.certificate.candidate.body.rows, ∀ b,
      r.op.access = some b → b = editedAdmission.certificate.template.brand) ∧
    actions editedAdmission.certificate.candidate.body.rows = some editedAdmission.code ∧
    editedAdmission.result.carrier = none ∧ editedAdmission.result.destroyed = 0 :=
  admitted_package_sound editedAdmission

theorem take_package_judgment :
    (∀ r ∈ takeAdmission.certificate.candidate.body.rows, ∀ b,
      r.op.access = some b → b = takeAdmission.certificate.template.brand) ∧
    actions takeAdmission.certificate.candidate.body.rows = some takeAdmission.code ∧
    takeAdmission.result.carrier = none ∧ takeAdmission.result.destroyed = 0 :=
  admitted_package_sound takeAdmission

theorem affine_make_package_judgment :
    (∀ r ∈ itemMakeAdmission.certificate.candidate.body.rows, ∀ b,
      r.op.access = some b → b = itemMakeAdmission.certificate.template.brand) ∧
    actions itemMakeAdmission.certificate.candidate.body.rows = some itemMakeAdmission.code ∧
    itemMakeAdmission.result.carrier = none ∧ itemMakeAdmission.result.destroyed = 0 :=
  admitted_package_sound itemMakeAdmission

theorem affine_take_package_judgment :
    (∀ r ∈ itemTakeAdmission.certificate.candidate.body.rows, ∀ b,
      r.op.access = some b → b = itemTakeAdmission.certificate.template.brand) ∧
    actions itemTakeAdmission.certificate.candidate.body.rows = some itemTakeAdmission.code ∧
    itemTakeAdmission.result.carrier = none ∧ itemTakeAdmission.result.destroyed = 0 :=
  admitted_package_sound itemTakeAdmission

theorem drop_make_package_judgment :
    (∀ r ∈ dropMakeAdmission.certificate.candidate.body.rows, ∀ b,
      r.op.access = some b → b = dropMakeAdmission.certificate.template.brand) ∧
    actions dropMakeAdmission.certificate.candidate.body.rows = some dropMakeAdmission.code ∧
    dropMakeAdmission.result.carrier = none ∧ dropMakeAdmission.result.destroyed = 0 :=
  admitted_package_sound dropMakeAdmission

theorem drop_take_package_judgment :
    (∀ r ∈ dropTakeAdmission.certificate.candidate.body.rows, ∀ b,
      r.op.access = some b → b = dropTakeAdmission.certificate.template.brand) ∧
    actions dropTakeAdmission.certificate.candidate.body.rows = some dropTakeAdmission.code ∧
    dropTakeAdmission.result.carrier = none ∧ dropTakeAdmission.result.destroyed = 0 :=
  admitted_package_sound dropTakeAdmission

#print axioms take_package_judgment
#print axioms affine_make_package_judgment
#print axioms affine_take_package_judgment
#print axioms drop_make_package_judgment
#print axioms drop_take_package_judgment
#print axioms decoded_additional_instances
#print axioms affine_actual_facts
#print axioms decoded_package_judgment
#print axioms edited_package_judgment
#print axioms descriptors_complete
#print axioms templates_checked
#print axioms decoded_make_instance
#print axioms i64_item_copy_drop_admitted
#print axioms certified_family_only
#print axioms exact_template_member_required
#print axioms invalid_members_refused
#print axioms client_member_refused
#print axioms same_principal_other_family_refused
#print axioms changed_instruction_decodes
#print axioms changed_instruction_refused
#print axioms noncanonical_primitive_refused
#print axioms mismatched_declared_family_refused
#print axioms mismatched_declared_owner_refused
#print axioms foreign_access_refused
#print axioms decoded_make_actions
#print axioms decoded_take_actions
#print axioms make_ownership_preserved
#print axioms take_ownership_preserved
#print axioms duplicate_refusal_is_ownership
#print axioms duplicate_abstract_parameter_refused
#print axioms client_destructor_bound
#print axioms client_copy_contract
#print axioms caller_drop_once
#print axioms decoded_client_has_no_family_access
#print axioms private_edit_admitted
#print axioms stale_instance_refused
#print axioms private_edit_changes_code
#print axioms decoded_cleanup_bounds
#print axioms private_edit_preserves_exposure
#print axioms private_edit_exposure_transport
end PackageControls
