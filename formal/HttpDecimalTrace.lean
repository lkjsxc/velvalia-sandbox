import HttpFramingPaths

namespace Vva.HttpRejection.Decimal
open Framing Vva.Input

private def consume (slots : Framing.Slots) (key : String) : Option (Value × Framing.Slots) := do
  return (← slots.lookup key, slots.eraseP (·.1 == key))

private def store (slots : Framing.Slots) (key : String) (v : Value) : Option Framing.Slots := do
  guard ((decimal key.toList).map toString == some key && (slots.lookup key).isNone)
  return (key, v) :: slots

/-- The caller checks the selected empty body, cast widths and the width of
    both multiplication operands. Return the potentially trapping expression
    so it remains on the path even if its result is discarded. -/
private def decimalEffect (pc empty : Nat) (row : List String) (s : Framing.Slots) :
    Option (Framing.Slots × Option Value) := do
  match row with
  | ["call", d, target, a] =>
    guard (pc == 1 && decimal target.toList == some empty)
    let (arg, s) ← consume s a
    return (← store s d (.binary "\"==\"" (.len arg) (.lit 0)), none)
  | ["intrinsic", d, "\"cast\"", a] =>
    guard (pc == 30)
    let (v, s) ← consume s a
    return (← store s d v, none)
  | ["binary", d, "\"*\"", a, b] =>
    guard (pc == 83 || pc == 134)
    let (x, s) ← consume s a
    let (y, s) ← consume s b
    let v := Value.binary "\"*\"" x y
    return (← store s d v, some v)
  | _ => none

/-- Resume the shared tracer after each of the decimal-specific instructions.
    A path can traverse each special site at most once before a boundary.
    Fuel exhaustion fails the audit. -/
def walk (rows : Array (List String)) (edges : List (Nat × Nat))
    (empty stop : Nat) (boundary : Framing.Slots → Option Path) :
    Nat → Nat → Framing.Slots → Option Path
  | 0, _, _ => none
  | fuel+1, start, initial =>
    let cut (pc : Nat) : Option (Framing.Slots → Option Path) :=
      if pc == stop then some boundary
      else if [1,30,83,134].contains pc then some (fun s => do
        let (slots, obligation) ← decimalEffect pc empty (← rows[pc]?) s
        let tail ← walk rows edges empty stop boundary fuel (pc+1) slots
        return obligation.elim tail (fun v => .requireValue v tail))
      else none
    trace {cut := cut} rows edges [] "" rows.size start initial

end Vva.HttpRejection.Decimal
