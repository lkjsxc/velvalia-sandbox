import HttpFramingRun
import HttpFieldCallees

namespace Vva.HttpRejection.Authority
open Framing

inductive HostForm where | bracket | plain | port deriving DecidableEq, Repr
inductive Choice where | reject | leave | advance deriving DecidableEq, Repr

def choice (form : HostForm) (b : UInt8) : Choice :=
  match form with
  | .bracket =>
    if b == 93 then .leave
    else if (48 ≤ b && b ≤ 57) || (97 ≤ b && b ≤ 102) || b == 58 || b == 46 then .advance
    else .reject
  | .plain =>
    if b == 58 then .leave
    else if (97 ≤ b && b ≤ 122) || (65 ≤ b && b ≤ 90) || (48 ≤ b && b ≤ 57) ||
        b == 46 || b == 45 || b == 95 then .advance
    else .reject
  | .port => if b < 48 || 57 < b then .reject else .advance

def first : Value := .byte .bytes (.lit 0)
def failPath : Path := .returned (.lit 0)
def passPath : Path := .returned (.lit 1)
def enter (tag : Nat) (cursor : Value) : Path := .returned (.variant tag cursor)
def entryPath : Path :=
  .test (.binary "\"<\"" size (.lit 1)) failPath (.requireValue first
    (.test (.binary "\"==\"" first (.lit 91)) (enter 0 (.lit 1)) (enter 1 (.lit 0))))

def headPath : Path := .test exhausted (enter 1 .index) (.requireValue here (enter 0 here))
def advancePath : Path := .requireValue (succ .index) (.again (succ .index))
def endTest (v : Value) : Value := .binary "\">=\"" v size

def exitPath : HostForm → Path
  | .bracket => .test (.binary "\"==\"" .index (.lit 1)) failPath
      (.test (endTest .index) failPath (.requireValue (succ .index) (enter 2 (succ .index))))
  | .plain => .test (.binary "\"==\"" .index (.lit 0)) failPath (enter 2 .index)
  | .port => passPath

def suffixPath : Path :=
  .test (endTest .index) passPath (.requireValue here
    (.test (.binary "\"!=\"" here (.lit 58)) failPath
      (.requireValue (succ .index) (.test (endTest (succ .index)) failPath
        (.returned (.pair .index (succ .index)))))))

/-- A byte fragment contains only scalar tests. The IR represents immediate
    booleans as 0 and 1. Convert only those immediates in condition position. -/
private def condition (wire : Bytes) (b : Nat) : Value → Option Bool
  | .neg v => return !(← condition wire b v)
  | v => do
    match ← v.evalOn wire [] b 0 with
    | .flag f => return f
    | .word 0 => return false
    | .word 1 => return true
    | _ => none

/-- Refuse any expression that inspects an index, a view or a saved colon.
    The only domain of a byte fragment is its single actual byte. -/
private def scalar : Value → Bool
  | .parameter | .lit _ => true
  | .neg v => scalar v
  | .binary op a b => ["\"==\"","\"!=\"","\"<\"","\"<=\"","\">\"","\">=\""].contains op &&
      scalar a && scalar b
  | _ => false

def evalChoice (b : UInt8) : Path → Option Choice
  | .returned (.lit 0) => some .reject
  | .returned (.variant 1 (.lit 0)) => some .leave
  | .returned (.variant 2 (.lit 0)) => some .advance
  | .test v yes no => do
    guard (scalar v)
    if ← condition [] b.toNat v then evalChoice b yes else evalChoice b no
  | _ => none

def agrees (p : Path) (form : HostForm) : Bool :=
  (List.range 256).all fun n => evalChoice (UInt8.ofNat n) p == some (choice form (UInt8.ofNat n))

theorem choice_on_byte (checked : agrees p form = true) (b : UInt8) :
    evalChoice b p = some (choice form b) := by
  have h := List.all_eq_true.mp checked b.toNat (List.mem_range.mpr b.toFin.isLt)
  change (evalChoice (UInt8.ofNat b.toNat) p == some (choice form (UInt8.ofNat b.toNat))) = true at h
  simpa only [UInt8.ofNat_toNat, beq_iff_eq] using h

end Vva.HttpRejection.Authority
