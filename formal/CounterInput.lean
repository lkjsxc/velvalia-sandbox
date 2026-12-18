import CallInput

/-! A deliberately small input language for the actual counter file. All
    blocks and both arms are decoded, including rows following a trap. -/
namespace Vva.CounterIR
open Calls Input

inductive Op where
  | literal (dst value : Nat)
  | unit (dst : Nat)
  | copy (dst src : Nat)
  | move (dst src : Nat)
  | assign (src dst : Nat)
  | field (dst ref field : Nat)
  | storeField (src ref field : Nat)
  | borrow (dst : Nat) (exclusive : Bool) (src : Nat) (reborrow : Bool)
  | binary (dst : Nat) (op : String) (left right : Nat)
  | cast (dst src : Nat)
  | build (dst low carry cache : Nat)
  | replace (dst ref candidate : Nat)
  | call (dst target arg : Nat)
  | drop (src : Nat)
  | branch (cond : Nat)
  | otherwise | endIf
  | panic (msg : String)
  | ret (src : Nat)
  deriving Repr, DecidableEq

structure Row where
  site : RowSite
  op : Op
  deriving Repr, DecidableEq

structure Function where
  types : Array Nat
  code : List Row
  deriving Repr, DecidableEq

abbrev Program := Array Function
def probeSlot := 0
def makeSlot := 1
def readSlot := 2
def incrementSlot := 3
def resultType (id : Nat) : Option Nat := [3,20,3,0][id]?

private def readOp (n : Nat) (ws : List String) : Option Op := do
  let idx := fun s => (slot n s).map Fin.val
  let num := fun (s : String) => decimal s.toList
  match ws with
  | ["int",d,x] => return .literal (← idx d) (← num x)
  | ["unit",d] => return .unit (← idx d)
  | ["read",d,"copy",a] => return .copy (← idx d) (← idx a)
  | ["read",d,"move",a] => return .move (← idx d) (← idx a)
  | ["assign",a,d] => return .assign (← idx a) (← idx d)
  | ["read",d,"copy",r,"deref","field",k] => return .field (← idx d) (← idx r) (← num k)
  | ["assign",a,r,"deref","field",k] => return .storeField (← idx a) (← idx r) (← num k)
  | ["borrow",d,"shared",a] => return .borrow (← idx d) false (← idx a) false
  | ["borrow",d,"mut",a] => return .borrow (← idx d) true (← idx a) false
  | ["borrow",d,"mut",a,"deref"] => return .borrow (← idx d) true (← idx a) true
  | ["binary",d,op,a,b] =>
    guard (["\"<\"", "\">\"", "\"==\"", "\"+\"", "\"-\"", "\"%\""].contains op)
    return .binary (← idx d) op (← idx a) (← idx b)
  | ["intrinsic",d,"\"cast\"",a] => return .cast (← idx d) (← idx a)
  | ["struct",d,a,b,c] => return .build (← idx d) (← idx a) (← idx b) (← idx c)
  | ["intrinsic",d,"\"replace\"",r,v] => return .replace (← idx d) (← idx r) (← idx v)
  | ["call",d,t,a] => return .call (← idx d) (← num t) (← idx a)
  | ["drop",a] => return .drop (← idx a)
  | ["if",a] => return .branch (← idx a)
  | ["else"] => return .otherwise
  | ["end"] => return .endIf
  | ["trap","\"counter","full\""] => return .panic "counter full"
  | ["trap","\"counter","input","out","of","range\""] => return .panic "counter input out of range"
  | ["return",a] => return .ret (← idx a)
  | _ => none

/-- Reject unsupported operand types and projections even in dormant arms.
    Ordinary IR admission supplies ownership and declaration mutability. -/
private def typed (id : Nat) (types : Array Nat) : Op → Bool
  | .literal d x => (types[d]? == some 3 && x < 2^63) ||
      (types[d]? == some 1 && x < 2) || (types[d]? == some 5 && x < 256)
  | .unit d => types[d]? == some 0
  | .copy d a => types[d]? == types[a]? && [1,3,5].contains (types[a]?.getD 0)
  | .move d a => types[d]? == some 20 && types[a]? == some 20
  | .assign a d => types[d]? == types[a]? && [0,1,3,5,20].contains (types[a]?.getD 21)
  | .field d r k => (id == incrementSlot || id == readSlot) && r == 0 && k < 3 && types[d]? == [5,1,3][k]?
  | .storeField a r k => id == incrementSlot && r == 0 && k == 0 && types[a]? == some 5
  | .borrow d ex a again =>
    types[d]? == some (if ex then 22 else 21) &&
    (if again then id == incrementSlot && a == 0 && ex else id == probeSlot && a == 2 && types[a]? == some 20)
  | .binary d op a b => types[a]? == some 3 && types[b]? == some 3 &&
      types[d]? == some (if (checkedOperator op).isSome then 3 else 1)
  | .cast d a => (types[a]? == some 5 && types[d]? == some 3) ||
      (types[a]? == some 3 && types[d]? == some 5)
  | .build d a b c => types[d]? == some 20 && types[a]? == some 5 &&
      types[b]? == some 1 && types[c]? == some 3
  | .replace d r a => id == incrementSlot && types[d]? == some 20 && types[r]? == some 22 && types[a]? == some 20
  | .call d t a => ((id == probeSlot && t > 0 && t <= 3) || (id == incrementSlot && t == makeSlot)) &&
      types[d]? == resultType t && types[a]? == [0,3,21,22][t]?
  | .drop _ | .otherwise | .endIf | .panic _ => true
  | .branch a => types[a]? == some 1
  | .ret a => types[a]? == resultType id

private def balanced (ops : List Row) : Bool := Id.run do
  let mut arms : List Bool := []
  for row in ops do
    match row.op with
    | .branch _ => arms := false :: arms
    | .otherwise =>
      let false :: rest := arms | return false
      arms := true :: rest
    | .endIf =>
      let true :: rest := arms | return false
      arms := rest
    | .ret _ => return false
    | _ => pure ()
  return arms.isEmpty

private def readFunction (id : Nat) (header : String → Bool) (param : Option Nat)
    (block : List String) : Option Function := do
  let h :: tail := block | none
  guard (header h)
  let (decls, instructions) := tail.span (fun s => (Bundle.localType s).isSome)
  let types ← decls.mapM Bundle.localType
  guard (types.all ([0,1,3,5,20,21,22].contains ·))
  if let some ty := param then guard (types.head? == some ty)
  let code ← instructions.zipIdx.mapM fun (line, ordinal) => do
    let site ← Calls.readSite id ordinal line
    return Row.mk site (← readOp types.length (← Bundle.opWords line))
  guard (code.all (fun r => typed id types.toArray r.op) && balanced code.dropLast)
  let some ⟨_, .ret _⟩ := code.getLast? | none
  return ⟨types.toArray, code⟩

/-- Resolve every direct call in this four-function image at its real numeric
    index. Bundle.parse allows no global destructor or other trailing directive.
    The location grammar accepts only source 0. Unused library type rows are
    inert under ordinary whole-file IR admission. -/
def decode (lines : List String) : Option Program := do
  let some firstSource := lines[1]? | none
  let ["source ",path,""] := splitChar '"' firstSource | none
  guard (!path.isEmpty)
  let t ← Bundle.parse lines
  guard (t.types[20]? == some "type \"Counter\" struct sealed move \"low\" 5 \"carry\" 1 \"cache\" 3" &&
    t.types[21]? == some "type \"&t20\" ref shared 20" && t.types[22]? == some "type \"&mut t20\" ref mut 20")
  let [probe, make, read, incr] := t.bodies | none
  guard (t.members == [(20,[makeSlot,readSlot,incrementSlot])])
  return #[← readFunction probeSlot (· == "fn \"probe\" 0 3") none probe,
           ← readFunction makeSlot (Bundle.memberHeader · "make" " 1 20") (some 3) make,
           ← readFunction readSlot (Bundle.memberHeader · "read" " 1 3") (some 21) read,
           ← readFunction incrementSlot (Bundle.memberHeader · "increment" " 1 0") (some 22) incr]

end Vva.CounterIR
