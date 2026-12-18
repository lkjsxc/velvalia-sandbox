import Bundle
import StructuredControl
import HttpRejection

namespace Vva.HttpRejection
open Vva.Input

inductive Compare where
  | eq | le | ge

inductive ByteBits where
  | xor | or

inductive ClassifierOp where
  | literal (dst value : Nat)
  | copy (dst src : Nat)
  | assign (src dst : Nat)
  | compare (dst : Nat) (op : Compare) (left right : Nat)
  | bits (dst : Nat) (op : ByteBits) (left right : Nat)
  | drop (src : Nat)
  | branch (src : Nat)
  | otherwise | endIf
  | ret (src : Nat)

private def decodeOp (row : List String) : Option ClassifierOp := do
  let n := fun (s : String) => decimal s.toList
  match row with
  | ["int", dst, value] => return .literal (← n dst) (← n value)
  | ["read", dst, "copy", src] => return .copy (← n dst) (← n src)
  | ["assign", src, dst] => return .assign (← n src) (← n dst)
  | ["binary", dst, "\"^\"", a, b] => return .bits (← n dst) .xor (← n a) (← n b)
  | ["binary", dst, "\"|\"", a, b] => return .bits (← n dst) .or (← n a) (← n b)
  | ["binary", dst, op, a, b] =>
    let cmp ← match op with
      | "\"==\"" => some Compare.eq
      | "\"<=\"" => some Compare.le
      | "\">=\"" => some Compare.ge
      | _ => none
    return .compare (← n dst) cmp (← n a) (← n b)
  | ["drop", src] => return .drop (← n src)
  | ["if", src] => return .branch (← n src)
  | ["else"] => return .otherwise
  | ["end"] => return .endIf
  | ["return", src] => return .ret (← n src)
  | _ => none

private def control : ClassifierOp → StructuredControl.Op
  | .branch _ => .if_
  | .otherwise => .else_
  | .endIf => .end
  | .ret _ => .stop
  | _ => .plain

structure Classifier where
  target : Nat
  resultType : Nat
  types : Array Nat
  code : Array ClassifierOp
  jumps : Array (Option Nat)

private def body (block : List String) : List String × List String :=
  block.drop 1 |>.span (fun row => (Bundle.localType row).isSome)

private def callTarget (block : List String) (pc : Nat) : Option Nat := do
  let (decls, ops) := body block
  let ["call", dst, slot, arg] ← Bundle.opWords (← ops[pc]?) | none
  let dstId ← decimal dst.toList
  let argId ← decimal arg.toList
  guard ((decls[dstId]?.bind Bundle.localType) == some 1)
  guard ((decls[argId]?.bind Bundle.localType) == some 5)
  decimal slot.toList

def decodeByteFunction (target resultType : Nat) (block : List String) : Option Classifier := do
  let "fn" :: _ :: "1" :: result :: metadata ← words <$> block.head? | none
  guard ([1, 5].contains resultType && result == toString resultType)
  let hasKnownMetadata : Bool := match metadata with
    | [] => true
    | ["file", ordinal] => (decimal ordinal.toList).isSome
    | _ => false
  guard hasKnownMetadata
  let (decls, insns) := body block
  let types ← decls.mapM Bundle.localType
  guard (types.head? == some 5 && types.all (fun t => t == 1 || t == 5))
  let ops ← insns.mapM (fun s => (Bundle.opWords s).bind decodeOp)
  let edges ← StructuredControl.edges (ops.map control)
  let jumps := edges.foldl (fun a (src, dst) => a.set! src (some dst))
    (Array.replicate ops.length none)
  return ⟨target, resultType, types.toArray, ops.toArray, jumps⟩

def decodeClassifier (target : Nat) := decodeByteFunction target 1

/-- Follow the actual numeric target at the selected call, preserving the table
    order from the complete file. The caller checker owns whole-file admission. -/
def classifierBlockAt (rows : List String) (caller pc : Nat) : Option (Nat × List String) := do
  let functions ← Bundle.functionSection rows
  let target ← callTarget (← Bundle.functionAt caller functions) pc
  return (target, ← Bundle.functionAt target functions)

private abbrev Locals := List (Nat × Nat)

private def take (locals : Locals) (slot : Nat) : Option (Nat × Locals) := do
  let value ← locals.lookup slot
  return (value, locals.eraseP (fun entry => entry.1 == slot))

private def put (locals : Locals) (slot value : Nat) : Option Locals := do
  guard ((locals.lookup slot).isNone)
  return (slot, value) :: locals

private inductive Step where
  | next (pc : Nat) (locals : Locals)
  | returned (value : Nat)

private def step (fn : Classifier) (pc : Nat) (locals : Locals) : Option Step := do
  let next := Step.next (pc + 1)
  let op ← fn.code[pc]?
  let ty := fun n => fn.types[n]?
  match op with
  | .literal d value =>
    guard ((ty d == some 1 && value < 2) || (ty d == some 5 && value < 256))
    return next (← put locals d value)
  | .copy d s =>
    guard (ty d == ty s)
    let value ← locals.lookup s
    return next (← put locals d value)
  | .assign s d =>
    guard (ty d == ty s)
    let (value, updated) ← take locals s
    return next (← put updated d value)
  | .compare d cmp a b =>
    guard (ty d == some 1 && ty a == some 5 && ty b == some 5)
    let (x, updated) ← take locals a
    let (y, updated) ← take updated b
    let result : Bool := match cmp with
      | .eq => x == y
      | .le => x ≤ y
      | .ge => y ≤ x
    return next (← put updated d (if result then 1 else 0))
  | .bits d op a b =>
    guard (ty d == some 5 && ty a == some 5 && ty b == some 5)
    let (x, updated) ← take locals a
    let (y, updated) ← take updated b
    let result := match op with
      | .xor => x ^^^ y
      | .or => x ||| y
    return next (← put updated d result)
  | .drop s => return next (← take locals s).2
  | .branch s =>
    guard (ty s == some 1)
    let (cond, updated) ← take locals s
    if cond == 1 then return next updated
    return .next (← fn.jumps[pc]?.join) updated
  | .otherwise => return .next (← fn.jumps[pc]?.join) locals
  | .endIf => return next locals
  | .ret s =>
    guard (ty s == some fn.resultType)
    let (value, updated) ← take locals s
    guard (updated.isEmpty && ((fn.resultType == 1 && value < 2) || (fn.resultType == 5 && value < 256)))
    return .returned value

private def run (fn : Classifier) : Nat → Nat → Locals → Option Nat
  | 0, _, _ => none
  | fuel + 1, pc, locals => do
    match ← step fn pc locals with
    | .next dest updated => run fn fuel dest updated
    | .returned value => return value

/-- All control transfers are forward. A result at this budget records a
    successful return and cleanup. Refusals and exhausted fuel return `none`. -/
def Classifier.evalWord (fn : Classifier) (byte : UInt8) : Option Nat :=
  run fn fn.code.size 0 [(0, byte.toNat)]

def Classifier.eval (fn : Classifier) (byte : UInt8) : Option Bool := do
  guard (fn.resultType == 1)
  return (← fn.evalWord byte) == 1

def Classifier.matchesToken (fn : Classifier) : Bool :=
  (List.range 256).all fun n =>
    let byte := UInt8.ofNat n
    fn.eval byte == some (token byte)

theorem Classifier.tokenOnByte (fn : Classifier) (admitted : fn.matchesToken = true)
    (byte : UInt8) : fn.eval byte = some (token byte) := by
  change (List.range 256).all (fun n =>
    fn.eval (UInt8.ofNat n) == some (token (UInt8.ofNat n))) = true at admitted
  have tested := List.all_eq_true.mp admitted _ (List.mem_range.mpr byte.toFin.isLt)
  change (fn.eval (UInt8.ofNat byte.toNat) == some (token (UInt8.ofNat byte.toNat))) = true at tested
  rw [UInt8.ofNat_toNat] at tested
  exact beq_iff_eq.mp tested

def checkClassifier (target : Nat) (block : List String) : Bool :=
  ((decodeClassifier target block).map Classifier.matchesToken).getD false

theorem classifier_token (checked : checkClassifier target block = true) :
    ∃ fn, decodeClassifier target block = some fn ∧ ∀ byte, fn.eval byte = some (token byte) := by
  unfold checkClassifier at checked
  cases decoded : decodeClassifier target block with
  | none =>
    rw [decoded] at checked
    exact Bool.noConfusion checked
  | some fn =>
    rw [decoded] at checked
    exact ⟨fn, rfl, fn.tokenOnByte checked⟩

#print axioms classifier_token

end Vva.HttpRejection
