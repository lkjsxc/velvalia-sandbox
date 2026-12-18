import Input

namespace Vva.HttpRejection.Operands
open Vva.Input

/-- A role beginning with % is a local. A role beginning with $ is a
    function ordinal. Keep both numbering spaces distinct and require a
    one-to-one assignment within each. All other tokens are literal IR. -/
abbrev Roles := List (String × String)

private def bindToken (roles : Roles) (pattern actual : String) : Option Roles := do
  let kind := pattern.toList.head?
  if kind != some '%' && kind != some '$' then
    guard (pattern == actual)
    return roles
  let number ← decimal actual.toList
  guard (actual == toString number)
  if let some old := roles.lookup pattern then
    guard (old == actual)
    return roles
  guard (!roles.any fun (role, value) => role.toList.head? == kind && value == actual)
  return (pattern, actual) :: roles

def bindRows (roles : Roles) (input : List (List String)) (patterns : List String) :
    Option Roles := do
  guard (input.length == patterns.length)
  let mut result := roles
  for (row, pattern) in input.zip patterns do
    let tokens := words pattern
    guard (tokens.length == row.length)
    for (p, value) in tokens.zip row do
      result ← bindToken result p value
  return result

def dropSlots (rows : List (List String)) : Option (List String) := do
  let slots ← rows.mapM fun row => do
    let ["drop", slot] := row | none
    let number ← decimal slot.toList
    guard (slot == toString number)
    return slot
  guard (decide slots.Nodup)
  return slots

def typeOf (locals : List Nat) (slot : String) : Option Nat := do
  locals[← decimal slot.toList]?

/-- Assignments and new local values in the request prefix. Other than
    initialization, allow only observations of the saved descriptors. Full
    IR admission supplies initialization and shared-loan validity. -/
def preservesLocal (slot : String) (rows : List (List String)) : Bool :=
  rows.all fun row => match row with
    | ["assign", _, dst] => dst != slot
    | "read" :: dst :: "copy" :: _ | "borrow" :: dst :: "shared" :: _
    | "slice-borrow" :: dst :: "shared" :: _ | "view-range" :: dst :: "shared" :: _
    | "tag-test-place" :: dst :: _ | "unit" :: dst :: _ | "int" :: dst :: _
    | "text" :: dst :: _ | "call" :: dst :: _ | "intrinsic" :: dst :: _
    | "binary" :: dst :: _ | "unary" :: dst :: _ | "variant" :: dst :: _ => dst != slot
    | ["drop", _] | ["drop-if", _] | ["return", _] | ["if", _] | ["end"] | ["else"]
    | ["loop"] | ["continue"] | ["break"] | "trap" :: _ => true
    | _ => false

end Vva.HttpRejection.Operands
