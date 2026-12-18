import InvariantEven

/-! Decode the complete emitted Even fixture without assuming that its constructor
    checks the half, selects the argument, or uses the same field as the model.
    Unknown straight-line shapes decline. Production typing precedes this replay. -/
namespace Vva.Sealed.Invariant.EvenIR

private abbrev Ops := List (List String)

private def block (rows : List String) (header : String) : Option (List Nat × Ops) := do
  let h :: tail := rows | none
  guard (h == header)
  let (ls, ops) := tail.span (fun l => (Bundle.localType l).isSome)
  return (← ls.mapM Bundle.localType, ← ops.mapM Bundle.opWords)

private def word (s : String) : Option Word := do
  let .lit _ w ← Input.instruction 1 ("@1:1 int 0 " ++ s) | none
  return w

private def field (s : String) (arity : Nat) : Option Nat := do
  let i ← Input.decimal s.toList
  guard (i < arity)
  return i

private def first : List String → Option Source
  | ["read","1","copy","0"] => some .input
  | ["int","1",n] => Source.int <$> word n
  | _ => none

private def factory (arity : Nat) (rows : List String) : Option Factory := do
  let head ← rows.head?
  guard (Bundle.memberHeader head "make" " 1 20")
  match arity, ← block rows head with
  | 1, ([3,3,3,3,20], [["read","1","copy","0"], ["read","2","copy","0"],
      ["binary","3",op,"1","2"], ["struct","4","3"], ["drop","0"], ["return","4"]]) =>
    guard (Calls.checkedOperator op == some .add)
    return .value
  | 2, ([3,3,3,3,3,20], [src, ["read","2","copy","0"], ["read","3","copy","0"],
      ["binary","4",op,"2","3"], ["struct","5","1","4"], ["drop","0"], ["return","5"]]) =>
    guard (Calls.checkedOperator op == some .add)
    return .checkedPair (← first src)
  | 2, ([3,3,3,20], [["read","1","copy","0"], ["int","2",n],
      ["struct","3","1","2"], ["drop","0"], ["return","3"]]) =>
    return .literalPair (← word n)
  | _, _ => none

private def view (arity : Nat) (name : String) (rows : List String) : Option View := do
  let head ← rows.head?
  guard (Bundle.memberHeader head name " 1 3")
  match ← block rows head with
  | ([21,3], [["read","1","copy","0","deref","field",i], ["drop","0"], ["return","1"]]) =>
    return .field (← field i arity)
  | ([21,3,3,3], [["read","1","copy","0","deref","field",i],
      ["read","2","copy","0","deref","field",j], ["binary","3",op,"1","2"],
      ["drop","0"], ["return","3"]]) =>
    guard (Calls.checkedOperator op == some .add)
    return .plus (← field i arity) (← field j arity)
  | _ => none

/-- The core client uses two templates derived from the actual numeric call,
    argument and result slots. The second template drops the object unread. -/
private def probe (rows : List String) : Option Code := do
  match ← block rows "fn \"probe\" 0 3" with
  | ([3,20,20,21,3], [["int","0",n], ["call","1","5","0"], ["assign","1","2"],
      ["borrow","3","shared","2"], ["call","4","3","3"], ["drop","2"], ["return","4"]]) =>
    return .make (.literal (← word n)) (.read .left 0 (.ret (.reg 0)))
  | ([3,20,20,3], [["int","0",n], ["call","1","5","0"], ["assign","1","2"],
      ["int","3",k], ["drop","2"], ["return","3"]]) =>
    return .make (.literal (← word n)) (.ret (.literal (← word k)))
  | _ => none

structure File where
  owner : Owner
  client : Code

def parse (rows : List String) : Option File := do
  let table ← Bundle.parse rows
  guard (table.types.length == 22 && table.types[21]? == some "type \"&t20\" ref shared 20")
  let arity ← match table.types[20]? with
    | some "type \"Even\" struct sealed move \"value\" 3" => some 1
    | some "type \"Even\" struct sealed move \"half\" 3 \"spare\" 3" => some 2
    | _ => none
  let [readExport, modelExport, app, rd, mdl, mk] := table.bodies | none
  guard (table.members == [(20,[3,4,5])] &&
    Bundle.wordViewForwarder readExport "read" 3 && Bundle.wordViewForwarder modelExport "model" 4)
  return ⟨⟨← factory arity mk, ← view arity "read" rd, ← view arity "model" mdl⟩, ← probe app⟩

end Vva.Sealed.Invariant.EvenIR
