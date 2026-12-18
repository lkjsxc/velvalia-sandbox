import UnitSealFiles

open UnitSealRows Vva.Input
namespace UnitSealControls

set_option maxRecDepth 32768
set_option maxHeartbeats 0

private structure Expected where
  provider : String
  client : String
  result : Verdict
  deriving DecidableEq

private def observed (manifest : List String) (files : List (String × List String)) : Option (List Expected) := do
  let mut findings := []
  for line in manifest do
    if line.toList.head? == some '#' then continue
    let cols := (words (String.mk (line.toList.map (fun c => if c == '\t' then ' ' else c)))).filter (· != "")
    let [owner,client,lineNumber] := cols | none
    let sourceLine ← decimal lineNumber.toList
    let a ← files.lookup owner
    let b ← files.lookup client
    let result := verdict owner "client" a b
    match result with
    | .malformed => none
    | .admitted => guard (sourceLine == 0 && checked owner "client" a b)
    | .denied site use _ =>
      if use.action == .contract then guard (sourceLine == 1)
      else
        let '@' :: pos := site.token.toList | none
        guard (sourceLine > 0 && decimal (← (splitChar ':' (String.mk pos)).head?).toList == some sourceLine)
      guard (!checked owner "client" a b)
    findings := ⟨owner,client,result⟩ :: findings
  return findings

private def expected : List Expected := [
  ⟨"even","honest",.admitted⟩,
  ⟨"even","foreign_construct",.denied ⟨3,1,"@12:11"⟩ ⟨.construct,7⟩ ⟨"even",7⟩⟩,
  ⟨"sealed_pair","foreign_split",.denied ⟨1,6,"@7:1"⟩ ⟨.intrinsic,18⟩ ⟨"sealed_pair",18⟩⟩,
  ⟨"obligation","honest_discharge",.admitted⟩,
  ⟨"obligation","foreign_extract",.denied ⟨2,1,"@21:2"⟩ ⟨.destructure,8⟩ ⟨"obligation",8⟩⟩,
  ⟨"obligation","foreign_issuance",.denied ⟨2,1,"@32:2"⟩ ⟨.construct,8⟩ ⟨"obligation",8⟩⟩,
  ⟨"vault","nested_whole",.admitted⟩,
  ⟨"vault","nested_read",.denied ⟨2,2,"@32"⟩ ⟨.project,7⟩ ⟨"vault",7⟩⟩,
  ⟨"vault","nested_borrow",.denied ⟨2,2,"@35"⟩ ⟨.borrow,7⟩ ⟨"vault",7⟩⟩,
  ⟨"vault","nested_image",.denied ⟨2,0,"@40"⟩ ⟨.initialize,7⟩ ⟨"vault",7⟩⟩,
  ⟨"vault","bound_owner",.admitted⟩,
  ⟨"vault","bound_client",.denied ⟨2,0,"@61"⟩ ⟨.project,7⟩ ⟨"vault",7⟩⟩,
  ⟨"vault","dyn_owner",.admitted⟩,
  ⟨"vault","dyn_client",.denied ⟨2,0,"@61"⟩ ⟨.project,7⟩ ⟨"vault",7⟩⟩,
  ⟨"choices","choice_owner",.admitted⟩,
  ⟨"choices","choice_construct",.denied ⟨2,0,"@85"⟩ ⟨.construct,9⟩ ⟨"choices",9⟩⟩,
  ⟨"choices","choice_tag",.denied ⟨2,1,"@89"⟩ ⟨.matchTag,9⟩ ⟨"choices",9⟩⟩,
  ⟨"choices","choice_test",.denied ⟨2,2,"@93"⟩ ⟨.matchTag,9⟩ ⟨"choices",9⟩⟩,
  ⟨"choices","choice_intrinsic",.denied ⟨2,1,"@99"⟩ ⟨.intrinsic,9⟩ ⟨"choices",9⟩⟩,
  ⟨"views","origin_leaves",.denied ⟨1,1,"return-leaf 0 exact 0 field 0"⟩ ⟨.contract,9⟩ ⟨"views",9⟩⟩,
  ⟨"views","origin_shorthand",.denied ⟨1,1,"fn \"hidden\" 1 8 from 0"⟩ ⟨.contract,9⟩ ⟨"views",9⟩⟩,
  ⟨"views","whole_view_relay",.admitted⟩,
  ⟨"views","whole_view_repack",.denied ⟨3,0,"@30"⟩ ⟨.project,9⟩ ⟨"views",9⟩⟩]

/-- Any omitted, extra, stale, duplicated or differently located case fails the equality.
Permuting manifest rows preserves the certificate. -/
private def accounted : Bool := Id.run do
  let some xs := observed UnitSealCases.rows UnitSealCases.files | return false
  return xs.length == expected.length && xs.all expected.contains && expected.all xs.contains

theorem all_manifest_cases : accounted = true := by decide +kernel

theorem no_self_import :
    (do let a ← UnitSealCases.files.lookup "even"; let b ← UnitSealCases.files.lookup "honest"
        return verdict "even" "even" a b) = some .malformed := by decide +kernel

private def swapped (row : String) : String :=
  if row == "@20:2 read 1 copy 0 deref field 0" then "@30:2 int 1 42"
  else if row == "@30:2 int 1 42" then "@20:2 read 1 copy 0 deref field 0"
  else row

theorem member_and_sibling :
    standaloneVerdict "member" UnitSealFile_membership.rows = .admitted ∧
    standaloneVerdict "member" (UnitSealFile_membership.rows.map swapped) =
      .denied ⟨2,0,"@20:2"⟩ ⟨.project,7⟩ ⟨"member",7⟩ := by decide +kernel

/-- Production loan checking rejects the returned second parameter. A whole-root
transfer with that unrelated origin has no instruction-level field access. -/
theorem wrong_origin_is_a_distinct_check :
    (do let a ← UnitSealCases.files.lookup "views"; let b ← UnitSealCases.files.lookup "wrong_view_root"
        return verdict "views" "client" a b) = some .admitted := by decide +kernel

#print axioms wrong_origin_is_a_distinct_check
#print axioms all_manifest_cases
#print axioms member_and_sibling
#print axioms no_self_import
end UnitSealControls
