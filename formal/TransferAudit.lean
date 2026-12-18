import BoundsFacts

/-! Compare the optional decoder against an external oracle. The oracle parses
the same checked file with the production reader and runs the checker-private
fact transfer on sentinel bounds. The proof tests below use ordinary reduction;
no oracle output is assumed by the bounds theorems. -/
namespace Vva.Bounds.Audit
open Bundle

inductive Shape where
  | readCopy (dst src : Nat)
  | readMove (dst src : Nat)
  | assign (src dst : Nat)
  | forget (tag : String)
  | cmp (op : Cmp) (dst lhs rhs : Nat)
  | neg (dst src : Nat)
  | branch (cond : Nat)
  | indexed (dst descriptor index : Nat)
  | loop | brk | close | cont
  | ret (src : Nat)
  | other
  deriving DecidableEq, Repr

structure OracleRow where
  shape : Shape
  writes : List Nat
  deriving Repr

private def writes : Transfer → List Nat
  | .copy d _ => [d]
  | .move d a => [d, a]
  | .forget slots => slots

private def covers (expected : OracleRow) (actual : Transfer) : Bool :=
  expected.writes.all (fun i => (writes actual).contains i)

private def plain : Shape → Bool
  | .readCopy .. | .readMove .. | .assign .. | .forget .. => true
  | _ => false

-- The set alone cannot distinguish reversed assign or read operands.
private def plainAgreement (row : OracleRow) (op : Transfer) : Bool :=
  covers row op && match row.shape, op with
  | .readCopy d a, .copy d' a' => d == d' && a == a'
  | .readMove d a, .move d' a' | .assign a d, .move d' a' => d == d' && a == a'
  | .forget _, .forget _ => true
  | _, _ => false

private def forgetAgreement (row : OracleRow) (op : Transfer) : Bool :=
  match op with
  | .forget _ => covers row op
  | _ => false

private def pairwise (p : OracleRow → Transfer → Bool)
    (oracle : List OracleRow) (actual : List Transfer) : Bool :=
  oracle.length == actual.length && (oracle.zip actual).all (fun (o, t) => p o t)

private def fnBody (rows : List String) (fn : Nat) : Option (List String) := do
  let table ← Bundle.parse rows
  table.bodies[fn]?

-- Every emitted instruction is considered, including unsupported rows.
-- The move fixture has an owned local, outside the bounded-loop type fragment;
-- it exercises the standalone move decoder on an admitted real row.
def auditRows (rows : List String) (fn : Nat) (oracle : List OracleRow) : Bool :=
  match fnBody rows fn with
  | none => false
  | some body =>
    let ops := body.filterMap Bundle.opWords
    ops.length == oracle.length &&
      (oracle.zip ops).all fun (o, r) =>
        match transfer r with
        | none => !plain o.shape
        | some t => plainAgreement o t

private def isCmp (row : OracleRow) : Bool :=
  match row.shape with | .cmp .. => true | _ => false
private def isIndexed (row : OracleRow) : Bool :=
  match row.shape with | .indexed .. => true | _ => false

private def guardAgreement (p : Loop) (ops : List OracleRow) : Option (List OracleRow) := do
  let (preCmp, rest) := ops.span (fun o => !isCmp o)
  let cmp :: neg :: branch :: brk :: close :: tail := rest | none
  let .cmp relation dst lhs rhs := cmp.shape | none
  let .neg n c := neg.shape | none
  guard (p.cmp == relation && p.lhs == lhs && p.rhs == rhs &&
    p.cmpDst == dst && p.negDst == n && c == dst && branch.shape == .branch n)
  guard (brk.shape == .brk && close.shape == .close &&
    brk.writes.isEmpty && close.writes.isEmpty)
  guard (pairwise plainAgreement preCmp p.toCmp)
  guard (pairwise forgetAgreement [cmp, neg, branch] p.guardEffects)
  return tail

private def accessAgreement (p : Loop) (ops : List OracleRow) : Option (List OracleRow) := do
  let (before, rest) := ops.span (fun o => !isIndexed o)
  let read :: after := rest | none
  let .indexed d s i := read.shape | none
  guard (p.access == p.head + p.toCmp.length + 5 + before.length &&
    p.slice == s && p.idx == i)
  guard (pairwise plainAgreement before p.afterGuard)
  let (back, rest) := after.span (fun o => o.shape != .cont)
  let cont :: close :: epilogue := rest | none
  guard (cont.shape == .cont && close.shape == .close &&
    cont.writes.isEmpty && close.writes.isEmpty)
  let access :: backOps := p.back | none
  -- The selected read must forget its destination, not transport the
  -- descriptor extent or its index as the result.
  guard (forgetAgreement read access && (writes access).contains d)
  guard (pairwise plainAgreement back backOps)
  return epilogue

private def exitAgreement (rows : List String) (fn : Nat)
    (epilogue : List OracleRow) : Option Unit := do
  let ret :: exit := epilogue.reverse | none
  guard (exit.all (fun o => plain o.shape))
  let .ret result := ret.shape | none
  let body ← fnBody rows fn
  let tys ← (body.filter (fun r => (Input.words r).head? == some "local")).mapM Bundle.localType
  let row ← (body.filterMap Bundle.opWords).getLast?
  let op ← exitTransfer tys row
  -- Return consumes the result but supplies no edge to another visit.
  guard (op == .forget [result] && covers ret op)
  return ()

private def loopAgreement (rows : List String) (fn : Nat)
    (oracle : List OracleRow) : Option Unit := do
  let p ← parseLoop rows fn
  let (pre, rest) := oracle.span (fun o => o.shape != .loop)
  let loop :: body := rest | none
  guard (loop.shape == .loop && loop.writes.isEmpty && p.head == pre.length + 1)
  guard (pairwise plainAgreement pre p.initOps)
  let tail ← guardAgreement p body
  let epilogue ← accessAgreement p tail
  exitAgreement rows fn epilogue

def auditLoop (rows : List String) (fn : Nat) (oracle : List OracleRow) : Bool :=
  (loopAgreement rows fn oracle).isSome

private def kind : Shape → String
  | .readCopy .. => "copy"
  | .readMove .. => "move"
  | .assign .. => "assign"
  | .forget tag => tag
  | .cmp .lt .. => "lt"
  | .cmp .le .. => "le"
  | .neg .. => "not"
  | .branch .. => "if"
  | .indexed .. => "indexed"
  | .loop => "loop"
  | .brk => "break"
  | .close => "end"
  | .cont => "continue"
  | .ret .. => "return"
  | .other => "other"

/-- Missing any shape in the current decoder's grammar fails the gate. -/
def coverage (oracle : List OracleRow) : Bool :=
  let kinds := oracle.map (fun row => kind row.shape)
  ["copy", "move", "assign", "int", "unit", "drop", "add", "borrow", "range",
    "lt", "le", "not", "if", "indexed", "loop", "break", "end", "continue", "return",
    "other"].all (fun name => kinds.contains name)

end Vva.Bounds.Audit
