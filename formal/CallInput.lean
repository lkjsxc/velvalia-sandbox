import Bundle
import Calls

namespace Vva.Calls
open Input

def checkedOperator : String → Option CheckedOp
  | "\"+\"" => some .add
  | "\"-\"" => some .sub
  | "\"*\"" => some .mul
  | "\"/\"" => some .div
  | "\"%\"" => some .rem
  | _ => none

def readSite (fn row : Nat) (line : String) : Option RowSite := do
  let source :: _ := words line | none
  guard (location source)
  return ⟨fn, row, source⟩

private def stmt (fn n row : Nat) (line : String) : Option (Stmt n) := do
  let site ← readSite fn row line
  match ← Bundle.opWords line with
  | "call" :: dst :: callee :: args =>
    guard (args.length ≤ 2)
    return .call (← slot n dst) (← decimal callee.toList) (← args.mapM (slot n))
  | ["binary", dst, op, a, b] =>
    match checkedOperator op with
    | some checked => return .checked site (← slot n dst) checked (some (← slot n a)) (← slot n b)
    | none => return .scalar (← instruction n line)
  | ["unary", dst, "\"-\"", a] =>
    return .checked site (← slot n dst) .sub none (← slot n a)
  | _ => return .scalar (← instruction n line)

private def function (idx : Nat) (block : List String) : Option Function := do
  let header :: body := block | none
  let ["fn", name, params, "3"] := words header | none
  let arity ← decimal params.toList
  let (locals, rows) := body.span (fun s => (Bundle.localType s).isSome)
  guard (arity ≤ 2 && arity ≤ locals.length && locals.all (fun l => Bundle.localType l == some 3))
  let ret :: earlier := rows.reverse | none
  let ["return", r] ← Bundle.opWords ret | none
  return ⟨name, arity, locals.length, ← earlier.reverse.zipIdx.mapM (fun (line, row) => stmt idx locals.length row line), ← slot locals.length r⟩

def parseFunctions (lines : List String) : Option (List Function) := do
  (← Bundle.parse lines).bodies.zipIdx.mapM (fun (block, idx) => function idx block)

def parseProgram (lines : List String) : Option (List Function) := do
  let fs ← parseFunctions lines
  if closedGraph fs then some fs else none

/-- Check the asserted symbolic result on the whole parsed file and selected
    function. Failing to parse or execute never validates a contract. -/
def certifies (lines : List String) (idx : Nat) (args : List Expr) (wanted : Expr) : Bool :=
  match parseProgram lines with
  | none => false
  | some fs => run Expr.lit Expr.bin fs fs.length idx args == some wanted

theorem file_result (lines : List String) (idx : Nat) (xs : List Expr) (expected : Expr)
    (ok : certifies lines idx xs expected = true) :
    ∃ fs, parseProgram lines = some fs ∧ ∀ ρ : Nat → Word,
      run id Bin.eval fs fs.length idx (xs.map (Expr.eval ρ)) = some (expected.eval ρ) := by
  unfold certifies at ok
  cases h : parseProgram lines with
  | none => simp [h] at ok
  | some fs =>
    simp only [h, beq_iff_eq] at ok
    exact ⟨fs, rfl, fun ρ => by rw [← result_agreement, ok]; rfl⟩

def Expr.toChecked : Expr → CheckedExpr
  | .arg i => .arg i
  | .lit v => .lit v
  | .bin op a b => .bin op a.toChecked b.toChecked

theorem Expr.eval_toChecked (ρ : Nat → Word) (e : Expr) :
    e.toChecked.eval (fun i => .ok (ρ i)) = .ok (e.eval ρ) := by
  induction e with
  | arg i => rfl
  | lit v => rfl
  | bin op a b ha hb => simp [toChecked, CheckedExpr.eval, Expr.eval, ha, hb, liftBinary, Except.bind]

/-- Entry arguments are total words. The checked result certificate also
    accounts for every possibly trapping row in the admitted call tree. -/
def certifiesChecked (lines : List String) (idx : Nat) (args : List Expr) (wanted : CheckedExpr) : Bool :=
  match parseProgram lines with
  | none => false
  | some fs => runWith symbolicChecked fs fs.length idx (args.map Expr.toChecked) == some wanted

theorem file_located_result (lines : List String) (idx : Nat) (xs : List Expr) (expected : CheckedExpr)
    (ok : certifiesChecked lines idx xs expected = true) :
    ∃ fs, parseProgram lines = some fs ∧ ∀ ρ : Nat → Word,
      runWith concreteChecked fs fs.length idx (xs.map fun e => Except.ok (e.eval ρ)) =
        some (expected.eval (fun i => .ok (ρ i))) := by
  unfold certifiesChecked at ok
  cases h : parseProgram lines with
  | none => simp [h] at ok
  | some fs =>
    simp only [h, beq_iff_eq] at ok
    refine ⟨fs, rfl, fun ρ => ?_⟩
    have eq := checked_result_agreement (fun i => .ok (ρ i)) fs fs.length idx (xs.map Expr.toChecked)
    rw [ok] at eq
    simpa [List.map_map, Function.comp_def, Expr.eval_toChecked] using eq.symm

/-- The old value/failure theorem is the erasure of the located certificate. -/
theorem file_checked_result (lines : List String) (idx : Nat) (xs : List Expr) (expected : CheckedExpr)
    (ok : certifiesChecked lines idx xs expected = true) :
    ∃ fs, parseProgram lines = some fs ∧ ∀ ρ : Nat → Word,
      (runWith concreteChecked fs fs.length idx (xs.map fun e => Except.ok (e.eval ρ))).map Except.toOption =
        some ((expected.eval (fun i => .ok (ρ i))).toOption) := by
  obtain ⟨fs, hp, result⟩ := file_located_result lines idx xs expected ok
  exact ⟨fs, hp, fun ρ => by rw [result ρ]; rfl⟩

#print axioms file_located_result
#print axioms file_checked_result
#print axioms file_result
end Vva.Calls
