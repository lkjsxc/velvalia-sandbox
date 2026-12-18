import HttpNameControl

namespace Vva.HttpRejection.PrefixOwners
open Vva.Input

private def typeRows (file : List String) (ty : Nat) : Option (String × List String) := do
  let (_, start) ← (file.zipIdx.filter (·.1.startsWith "type "))[ty]?
  let header ← file[start]?
  let variants := (file.drop (start + 1)).takeWhile (·.startsWith "variant ")
  return (header, variants)

private def fieldTypes : List String → Option (List Nat)
  | [] => some []
  | label :: ty :: rest => do
    guard (label.startsWith "\"" && label.endsWith "\"")
    return (← decimal ty.toList) :: (← fieldTypes rest)
  | _ => none

/-- Structural cleanup can release byte vectors. Reject custom destructors,
    unknown layouts and ownership cycles. Shared references do not own their
    referents. This audit leaves the runtime's byte-vector free as a premise. -/
def simpleDrop (file : List String) (destructors : List Nat) : Nat → Nat → Bool
  | 0, _ => false
  | fuel + 1, ty => Id.run do
    if destructors.contains ty then return false
    let some (header, variants) := typeRows file ty | return false
    let "type " :: _ :: tail := splitChar '"' header | return false
    let decl := (words (String.intercalate "\"" tail)).drop 1
    let children : Option (List Nat) := match decl with
      | ["unit"] | ["bool"] | ["int", _, _] | ["ref", "shared", _] => some []
      | ["vec", "5"] => some [5]
      | "struct" :: _ :: fields => fieldTypes fields
      | ["enum", _] => (variants.mapM (fun row => fieldTypes ((words row).drop 2))).map List.flatten
      | _ => none
    return children.any (·.all (simpleDrop file destructors fuel))

end Vva.HttpRejection.PrefixOwners
