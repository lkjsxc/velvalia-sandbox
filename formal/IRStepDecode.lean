import Bundle

/-! Independent decoder for the union of the selected point/vector bodies.
    Numeric slots and types are read from the file; no instruction ordinal,
    local name, loop bound or fixture-specific operand pattern is supplied.
    The entire selected function, including unreachable rows, is decoded. -/
namespace Vva.IRStep
open Input Bundle

inductive Mode where | point | vector deriving DecidableEq, Repr
inductive Ty where
  | unit | flag | i64 | usize | slice | item | vec | sharedVec | mutVec | sharedItem
  deriving DecidableEq, Repr

structure Decl where
  id : Nat
  ty : Ty
  mutable : Bool
  deriving DecidableEq, Repr

inductive Arith where | add | sub | mul deriving DecidableEq, Repr
inductive Comparison where | lt | le deriving DecidableEq, Repr

inductive Op where
  | literal (d n : Nat)
  | unit (d : Nat)
  | copy (d a : Nat)
  | move (d a : Nat) (assign : Bool)
  | drop (a : Nat)
  | arith (d a b : Nat) (op : Arith)
  | cmp (d a b : Nat) (op : Comparison)
  | not (d a : Nat)
  | readSlice (d base ix : Nat)
  | newVec (d : Nat)
  | item (d a : Nat)
  | borrow (d base : Nat) (exclusive : Bool) (ix : Option Nat)
  | len (d a : Nat)
  | push (d receiver item : Nat)
  | readVec (d base ix : Nat)
  | readLoan (d a : Nat)
  deriving DecidableEq, Repr

inductive Raw where
  | op (o : Op) | branch (a : Nat) | loop | close | otherwise | leave | again | ret (a : Nat)
  deriving DecidableEq, Repr

inductive EdgeKind where | normal | yes | no | back | leave | trap | returned
  deriving DecidableEq, Repr

inductive Instr where
  | op (o : Op)
  | branch (a yes no : Nat)
  | jump (kind : EdgeKind) (target : Nat)
  | ret (a : Nat)
  deriving DecidableEq, Repr

structure Program where
  mode : Mode
  locals : List Decl
  code : List Instr
  deriving DecidableEq, Repr

private def num (s : String) := decimal s.toList

private def typed (t : Table) (id : Nat) (item : Option Nat) : Option Ty := do
  match id with
  | 0 => return .unit
  | 1 => return .flag
  | 3 => return .i64
  | 4 => return .usize
  | k =>
    if item == some k then return .item
    let ty ← typeWords (← t.types[k]?)
    match ty with
    | ["vec", i] =>
      guard (item.isSome && num i == item)
      return .vec
    | ["ref", mode, i] =>
      let inner ← num i
      if item == some inner then
        guard (mode == "shared")
        return .sharedItem
      let target ← typeWords (← t.types[inner]?)
      match target with
      | ["slice", "shared", "3"] =>
        guard (mode == "shared")
        return .slice
      | ["vec", i] =>
        guard (item.isSome && num i == item)
        if mode == "shared" then return .sharedVec
        else if mode == "mut" then return .mutVec else none
      | _ => none
    | _ => none

/-- The only admitted owned resource is a move-only, one-word item with an
    empty destructor. Its numeric type and function are recovered from the
    destructor row, not assumed to be 20 and 1. -/
private def table (rows : List String) : Option (Table × Option Nat) := do
  let "velvalia-ir 1" :: rest := rows | none
  let (sources, rest) := rest.span (fun r => (words r).head? == some "source")
  let (tys, rest) := rest.span (fun r => (words r).head? == some "type")
  if let row :: tail := rest then
    if let ["destructor", i, f] := words row then
      let id ← num i
      let fn ← num f
      let ["type", _, "struct", "move", _, "3"] := words (← tys[id]?) | none
      guard (id ≥ 7)
      let t ← Bundle.parse (["velvalia-ir 1"] ++ sources ++ tys ++ tail)
      let [header,self,u,a,b,c] ← t.bodies[fn]? | none
      let ["fn", _, "1", "0"] := words header | none
      let selfTy ← localType self
      let ["ref", "mut", target] ← typeWords (← t.types[selfTy]?) | none
      guard (num target == some id && localType u == some 0)
      guard ((← [a,b,c].mapM opWords) == [["unit","1"],["drop","0"],["return","1"]])
      return (t, some id)
  return (← Bundle.parse rows, none)

private def decl (t : Table) (item : Option Nat) (row : String) : Option Decl := do
  let id ← localType row
  let ty ← typed t id item
  return ⟨id, ty, (words row)[3]? == some "mut"⟩

def Ty.scalar (t : Ty) : Bool := t == .i64 || t == .usize
def Ty.copyable (t : Ty) : Bool :=
  [Ty.unit,.flag,.i64,.usize,.slice,.sharedVec,.sharedItem].contains t

private def slot (ds : List Decl) (s : String) : Option Nat := do
  let i ← num s
  let _ ← ds[i]?
  return i

private def ofType (ds : List Decl) (s : String) (ty : Ty) : Option Nat := do
  let i ← slot ds s
  guard ((ds[i]?).map Decl.ty == some ty)
  return i

private def same (ds : List Decl) (a b : Nat) : Bool :=
  (ds[a]?).map Decl.id == (ds[b]?).map Decl.id

def decodeRow (ds : List Decl) (row : List String) : Option Raw := do
  let s := slot ds
  let t := ofType ds
  match row with
  | ["int", d, n] =>
    let d ← s d
    let ty ← ds[d]?
    let n ← num n
    guard (ty.ty.scalar && n < 2^63)
    return .op (.literal d n)
  | ["unit", d] => return .op (.unit (← t d .unit))
  | ["read", d, "copy", a] =>
    let d ← s d
    let a ← s a
    guard (same ds d a && (← ds[a]?).ty.copyable)
    return .op (.copy d a)
  | ["read", d, "move", a] | ["assign", a, d] =>
    let d ← s d
    let a ← s a
    guard (same ds d a)
    return .op (.move d a (row.head? == some "assign"))
  | ["drop", a] => return .op (.drop (← s a))
  | ["binary", d, op, a, b] =>
    let a ← s a
    let b ← s b
    let ty ← ds[a]?
    guard (ty.ty.scalar && same ds a b)
    if op == "\"<\"" || op == "\"<=\"" then
      return .op (.cmp (← t d .flag) a b (if op == "\"<\"" then .lt else .le))
    let d ← s d
    guard (same ds d a)
    let o ← match op with
      | "\"+\"" => some Arith.add
      | "\"-\"" => some Arith.sub
      | "\"*\"" => some Arith.mul
      | _ => none
    return .op (.arith d a b o)
  | ["unary", d, "\"!\"", a] => return .op (.not (← t d .flag) (← t a .flag))
  | ["read", d, "copy", base, "deref", "index", ix] =>
    return .op (.readSlice (← t d .i64) (← t base .slice) (← t ix .usize))
  | ["intrinsic", d, "\"vec_new\""] => return .op (.newVec (← t d .vec))
  | ["struct", d, a] => return .op (.item (← t d .item) (← t a .i64))
  | ["borrow", d, "mut", base] =>
    return .op (.borrow (← t d .mutVec) (← t base .vec) true none)
  | ["borrow", d, "shared", base] =>
    return .op (.borrow (← t d .sharedVec) (← t base .vec) false none)
  | ["borrow", d, "shared", base, "index", ix] =>
    return .op (.borrow (← t d .sharedItem) (← t base .vec) false (some (← t ix .usize)))
  | ["intrinsic", d, "\"vec_len\"", a] =>
    return .op (.len (← t d .usize) (← t a .sharedVec))
  | ["intrinsic", d, "\"vec_push\"", a, b] =>
    return .op (.push (← t d .unit) (← t a .mutVec) (← t b .item))
  | ["read", d, "copy", base, "index", ix, "field", "0"] =>
    return .op (.readVec (← t d .i64) (← t base .vec) (← t ix .usize))
  | ["read", d, "copy", a, "deref", "field", "0"] =>
    return .op (.readLoan (← t d .i64) (← t a .sharedItem))
  | ["if", a] => return .branch (← t a .flag)
  | ["loop"] => return .loop
  | ["end"] => return .close
  | ["else"] => return .otherwise
  | ["break"] => return .leave
  | ["continue"] => return .again
  | ["return", a] => return .ret (← t a .i64)
  | _ => none

private def matchingEnd (pc depth : Nat) : List Raw → Option Nat
  | [] => none
  | .close :: rest =>
    if depth == 0 then some pc else matchingEnd (pc+1) (depth-1) rest
  | .loop :: rest | .branch _ :: rest => matchingEnd (pc+1) (depth+1) rest
  | _ :: rest => matchingEnd (pc+1) depth rest

private def matchingElse (pc depth : Nat) : List Raw → Option Nat
  | [] => none
  | .close :: rest =>
    if depth == 0 then none else matchingElse (pc+1) (depth-1) rest
  | .otherwise :: rest =>
    if depth == 0 then some pc else matchingElse (pc+1) depth rest
  | .loop :: rest | .branch _ :: rest => matchingElse (pc+1) (depth+1) rest
  | _ :: rest => matchingElse (pc+1) depth rest

private structure Block where
  head : Nat
  finish : Nat
  loop : Bool
  otherwise : Option Nat

/-- Every edge is resolved from structured syntax. No guessed jump target,
    absent end, out-of-range successor, or branch into an enclosing block. -/
private def resolve (size pc : Nat) (stack : List Block) : List Raw → Option (List Instr)
  | [] => if stack.isEmpty then some [] else none
  | row :: rest => do
    let result : Instr × List Block ← match row with
      | .op o => some (Instr.op o, stack)
      | .ret a => some (.ret a, stack)
      | .branch a => do
        let e ← matchingEnd (pc+1) 0 rest
        let other := matchingElse (pc+1) 0 rest
        pure (Instr.branch a (pc+1) (other.getD e+1), ⟨pc,e,false,other⟩ :: stack)
      | .loop => do
        let e ← matchingEnd (pc+1) 0 rest
        pure (Instr.jump .normal (pc+1), ⟨pc,e,true,none⟩ :: stack)
      | .otherwise => do
        let b :: bs := stack | none
        guard (!b.loop && b.otherwise == some pc)
        pure (Instr.jump .normal (b.finish+1), {b with otherwise := none} :: bs)
      | .close => do
        let b :: bs := stack | none
        guard (b.finish == pc && b.otherwise.isNone)
        pure (Instr.jump (if b.loop then .back else .normal) (if b.loop then b.head+1 else pc+1), bs)
      | .leave | .again => do
        let b ← stack.find? (·.loop)
        if row == .leave then pure (Instr.jump .leave (b.finish+1),stack)
        else pure (Instr.jump .back (b.head+1),stack)
    let (i, blocks) := result
    let valid : Bool := match i with
      | .ret _ => true
      | .op _ => decide (pc+1 < size)
      | .branch _ a b => a < size && b < size
      | .jump _ q => decide (q < size)
    guard valid
    return i :: (← resolve size (pc+1) blocks rest)

/-- Whole-body decoding is also used by the independent row/edge audit. -/
def decodeRows (ds : List Decl) (rows : List (List String)) : Option (List Instr) := do
  let rs ← rows.mapM (decodeRow ds)
  guard (!rs.isEmpty)
  resolve rs.length 0 [] rs

/-- Point mode recognizes the actual entry requirement, not an assumed
    numerical ceiling. Vector mode starts with no parameters or owned storage.
    Other functions are outside this selected-function relation: there are no
    admitted general calls. The move-only destructor is checked above. -/
def decodeProgram (rows : List String) (fn : Nat) : Option Program := do
  let (t,item) ← table rows
  let header :: rest ← t.bodies[fn]? | none
  let ["fn", _, params, "3"] := words header | none
  let parsed : Mode × List String ←
    if params == "2" && item.isNone then do
      let contract :: body := rest | none
      let ["requires", _, "param:1", "param_len:0", "binary:<=:0:1"] := words contract | none
      pure (Mode.point, body)
    else if params == "0" && item.isSome then some (Mode.vector, rest)
    else none
  let (mode, body) := parsed
  let (locals, code) := body.span (fun r => (words r).head? == some "local")
  let ds ← locals.mapM (decl t item)
  let valid : Bool := match mode with
    | .point => (ds[0]?).map Decl.ty == some .slice && (ds[1]?).map Decl.ty == some .usize &&
        ds.all (fun d => [Ty.unit,.flag,.i64,.usize,.slice].contains d.ty)
    | .vector => ds.all (fun d => d.ty != .slice)
  guard valid
  let rs ← code.mapM opWords
  let instrs ← decodeRows ds rs
  return ⟨mode,ds,instrs⟩

end Vva.IRStep
