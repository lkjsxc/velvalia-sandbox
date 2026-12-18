import HttpFieldTree
import HttpNameControl

namespace Vva.HttpRejection.EarlierField
open Vva.Input

abbrev State := Nat × Slots

structure Body where
  rows : Array (List String)
  targets : Array (List Nat)
  initial : List Nat
  /-- Each ordinal has been recovered from the corresponding full-file reader. -/
  calls : List (Nat × Nat)
  name : Nat
  trimmed : Nat

def Body.entry (b : Body) : State := (675, b.initial.map fun i => (i,.original i))

private def readSlot (s : Slots) (slot : String) : Option Value := do
  s.lookup (← decimal slot.toList)

private def remove (s : Slots) (slot : String) : Option Slots := do
  let i ← decimal slot.toList
  guard ((s.lookup i).isSome)
  return s.eraseP (·.1 == i)

private def writeSlot (s : Slots) (slot : String) (v : Value) : Option Slots := do
  let i ← decimal slot.toList
  return (i,v) :: s.eraseP (·.1 == i)

private def observe (s : Slots) (dst src : String) (f : Value → Value := id) : Option Slots := do
  writeSlot s dst (f (← readSlot s src))

private def literalBool (v : Value) : Option Bool :=
  match v with
  | .word 0 => some false
  | .word 1 => some true
  | _ => none

private def ordinary (s : Slots) (row : List String) : Option Slots := do
  match row with
  | ["int",d,n] => writeSlot s d (.word (← decimal n.toList))
  | ["unit",d] => writeSlot s d .unit
  | ["text",d,txt] => writeSlot s d (.literal txt)
  | ["read",d,"copy",a] => observe s d a
  | ["borrow",d,"shared",a] | ["slice-borrow",d,"shared",a,"deref"] =>
    observe s d a Value.shared
  | ["borrow",d,"shared",a,"deref"] => observe s d a
  | ["assign",a,d] => writeSlot (← remove s a) d (← readSlot s a)
  | ["drop",a] | ["drop-if",a] => remove s a
  | ["variant",d,tag,a] => writeSlot (← remove s a) d (.variant (← decimal tag.toList) (← readSlot s a))
  | ["end"] | ["else"] => return s
  | _ => none

private def projected (s : Slots) (row : List String) : Option Slots := do
  match row with
  | ["tag-test-place",d,t,a] =>
    let .variant tag _ ← readSlot s a | none
    writeSlot s d (.word (if tag == (← decimal t.toList) then 1 else 0))
  | ["read",d,mode,a,"variant",t,"0"] =>
    let .variant tag child ← readSlot s a | none
    guard (tag == (← decimal t.toList))
    let rest ← match mode with
      | "copy" => some s
      | "move" => writeSlot s a .shell
      | _ => none
    writeSlot rest d child
  | ["read",d,"copy",a,"field",t] =>
    let .payload 1172 ← readSlot s a | none
    let field ← decimal t.toList
    guard (field < 2)
    writeSlot s d (.field 1172 field)
  | ["unary",d,"\"!\"",a] =>
    let value ← readSlot s a
    let negated : Value ← match value with
      | .predicate q positive => some (.predicate q (!positive))
      | _ => (literalBool value).map fun b => Value.word (if b then 0 else 1)
    writeSlot (← remove s a) d negated
  | _ => none

private def branch (s : Slots) (pred : String) (targets : List Nat) : Option (Step State) := do
  let [yes,no] := targets | none
  let before ← readSlot s pred
  let rest ← remove s pred
  match before with
  | .predicate q true => return .ask q (yes,rest) (no,rest)
  | .predicate q false => return .ask q (no,rest) (yes,rest)
  | .original slot =>
    guard ([197,211,213].contains slot)
    return .ask (.stored slot) (yes,rest) (no,rest)
  | _ => return .next ((if ← literalBool before then yes else no),rest)

private def observerSlot : Nat → Option Nat
  | 743 => some 199 | 869 => some 205 | 970 => some 207 | 1071 => some 209 | _ => none

private def compareLiteral : Nat → Option String
  | 679 => some "\"686f7374\"" | 740 => some "\"636f6e74656e742d6c656e677468\""
  | 840 => some "\"7472616e736665722d656e636f64696e67\"" | 853 => some "\"657870656374\""
  | 866 => some "\"617574686f72697a6174696f6e\"" | 967 => some "\"782d6465736b\""
  | 1068 => some "\"6c6173742d6576656e742d6964\"" | 1169 => some "\"636f6e6e656374696f6e\""
  | _ => none

private def call (b : Body) (s : Slots) (pc dest : Nat) (d target : String) (args : List String) :
    Option (Step State) := do
  guard (b.calls.lookup pc == some (← decimal target.toList))
  let actual ← args.mapM (readSlot s)
  let rest ← args.foldlM remove s
  let result : Value → Option State := fun v => (writeSlot rest d v).map (dest, ·)
  if let some bytes := compareLiteral pc then
    guard (actual == [.original b.name,.shared (.literal bytes)])
    return .next (← result (.predicate (.matched pc) true))
  if let some slot := observerSlot pc then
    guard (actual == [.shared (.original slot)])
    return .next (← result (.predicate (.occupied slot) true))
  if [909,1010,1111].contains pc then
    guard (actual == [.original b.trimmed])
    return .next (← result (.payload pc))
  if [910,1011,1112].contains pc then guard (actual == [.payload (pc-1)])
  else guard (actual == [.original b.trimmed])
  if pc == 687 then return .next (← result (.predicate (.accepted pc) true))
  guard ([783,910,1011,1112,1172].contains pc)
  return .ask (.accepted pc) (← result (.variant 0 (.payload pc))) (← result (.variant 1 (.word 400)))

private def resume (b : Body) (s : Slots) : Option (Step State) := do
  guard (s.length == b.initial.length)
  let mut changed := []
  for i in b.initial do
    let v ← s.lookup i
    if v != .original i then changed := (i,v) :: changed
  return .done (.resume (changed.mergeSort fun a c => a.1 ≤ c.1))

/-- The owner audit separately proves typed initialization and admissibility
    of whole-slot assignments, partial moves and deallocation on these edges. -/
def step (b : Body) (state : State) : Option (Step State) := do
  let (pc,s) := state
  if pc == 1267 then return ← resume b s
  guard (pc ≥ 675 && pc < 1267)
  let row ← b.rows[pc]?
  let targets ← b.targets[pc]?
  guard (targets.all fun t => pc < t && t ≤ 1267)
  match row with
  | ["return",a] =>
    guard (targets.isEmpty && s.length == 1 && (← readSlot s a) == .variant 1 (.word 400))
    return .done (.error400 pc)
  | ["if",a] => branch s a targets
  | _ =>
    let [dest] := targets | none
    match row with
    | "call" :: d :: target :: args => call b s pc dest d target args
    | _ => return .next (dest, ← ordinary s row <|> projected s row)

end Vva.HttpRejection.EarlierField
