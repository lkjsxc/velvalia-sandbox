import PointFacts

/-! A closed, finite control for the three refusals. Evaluate the actual
wrapper, checked entry guard and loop with small nonnegative values. This
observer returns the first failing element access, with its live operands.
Unmodeled rows, other unsuccessful operations and fuel exhaustion give none.
Its finite runs are independent of the universal bounds checker. -/
namespace Vva.PointTrace
open Input

private inductive Op where
  | int (d k : Nat) | unit (d : Nat) | copy (d a : Nat) | assign (a d : Nat)
  | drop (a : Nat) | array (d a b : Nat) | shared (d a : Nat)
  | subview (d lo hi a : Nat) | read (d a i : Nat)
  | add (d a b : Nat) | cmp (strict : Bool) (d a b : Nat) | neg (d a : Nat)
  | loop | ite (a : Nat) | endBlock | leave | again
  | call (d target x y : Nat) | ret (a : Nat)
  deriving Repr

private def op (row : String) : Option Op := do
  let n := fun (s : String) => decimal s.toList
  match ← Bundle.opWords row with
  | ["int",d,k] => return .int (← n d) (← n k)
  | ["unit",d] => return .unit (← n d)
  | ["read",d,"copy",a] => return .copy (← n d) (← n a)
  | ["assign",a,d] => return .assign (← n a) (← n d)
  | ["drop",a] => return .drop (← n a)
  | ["array",d,a,b] => return .array (← n d) (← n a) (← n b)
  | ["borrow",d,"shared",a] | ["borrow",d,"shared",a,"deref"]
  | ["slice-borrow",d,"shared",a,"deref"] => return .shared (← n d) (← n a)
  | ["view-range",d,"shared","exclusive",lo,hi,a,"deref"] =>
    return .subview (← n d) (← n lo) (← n hi) (← n a)
  | ["read",d,"copy",a,"deref","index",i] => return .read (← n d) (← n a) (← n i)
  | ["binary",d,"\"+\"",a,b] => return .add (← n d) (← n a) (← n b)
  | ["binary",d,"\"<\"",a,b] => return .cmp true (← n d) (← n a) (← n b)
  | ["binary",d,"\"<=\"",a,b] => return .cmp false (← n d) (← n a) (← n b)
  | ["unary",d,"\"!\"",a] => return .neg (← n d) (← n a)
  | ["loop"] => return .loop
  | ["if",a] => return .ite (← n a)
  | ["end"] => return .endBlock
  | ["break"] => return .leave
  | ["continue"] => return .again
  | ["call",d,g,x,y] => return .call (← n d) (← n g) (← n x) (← n y)
  | ["return",a] => return .ret (← n a)
  | _ => none

private structure Fn where
  name : String
  params : Nat
  locals : Nat
  guarded : Bool
  code : List Op

private def body (rows : List String) : Option Fn := do
  let header :: tail := rows | none
  let ["fn",name,arity,"3"] := words header | none
  let params ← decimal arity.toList
  let (specs, tail) := tail.span (fun s => (words s).head? == some "requires")
  let guarded ← match specs with
    | [] => some false
    | [spec] => do
      let ["requires",_, "param:1","param_len:0","binary:<=:0:1"] := words spec | none
      guard (params == 2)
      pure true
    | _ => none
  let (locals, code) := tail.span (fun s => (Bundle.localType s).isSome)
  guard (params ≤ locals.length)
  return ⟨name,params,locals.length,guarded,← code.mapM op⟩

private inductive Val where
  | num (n : Nat) | flag (b : Bool) | slice (xs : List Nat) | unit

private abbrev Locals := List (Option Val)
private def readVal (s : Locals) (i : Nat) : Option Val := (s[i]?).join
private def num (s : Locals) (i : Nat) : Option Nat := do
  let .num v ← readVal s i | none
  return v
private def slice (s : Locals) (i : Nat) : Option (List Nat) := do
  let .slice v ← readVal s i | none
  return v
private def fresh (f : Fn) (args : List Val) : Option Locals := do
  guard (args.length == f.params)
  let s := args.map some ++ List.replicate (f.locals - args.length) none
  if f.guarded then guard ((← num s 1) ≤ (← slice s 0).length)
  return s

private def closeBlock (first depth : Nat) : List Op → Option Nat
  | [] => none
  | .endBlock :: tail => if depth == 0 then some first else closeBlock (first+1) (depth-1) tail
  | .loop :: tail | .ite _ :: tail => closeBlock (first+1) (depth+1) tail
  | _ :: tail => closeBlock (first+1) depth tail

inductive Observation where
  | returned (word : Nat)
  | bounds (fn pc index extent : Nat)
  deriving DecidableEq, Repr

private def execute (fs : List Fn) (fid : Nat) (f : Fn) (pc : Nat) (s : Locals)
    (loops : List (Nat × Nat)) : Nat → Option Observation
  | 0 => none
  | fuel+1 => do
    let next := fun (t : Locals) => execute fs fid f (pc+1) t loops fuel
    let write := fun (t : Locals) (d : Nat) (v : Val) => do
      guard (d < t.length)
      next (t.set d (some v))
    let two := fun (a b : Nat) => (s.set a none).set b none
    let close := fun (_ : Unit) => closeBlock (pc+1) 0 (f.code.drop (pc+1))
    match ← f.code[pc]? with
    | .int d k => guard (k < 2^63); write s d (.num k)
    | .unit d => write s d .unit
    | .copy d a => write s d (← readVal s a)
    | .assign a d => write (s.set a none) d (← readVal s a)
    | .drop a => let _ ← readVal s a; next (s.set a none)
    | .array d a b => write (two a b) d (.slice [← num s a, ← num s b])
    | .shared d a => write s d (.slice (← slice s a))
    | .subview d lo hi a =>
      let l ← num s lo
      let h ← num s hi
      let xs ← slice s a
      guard (l ≤ h && h ≤ xs.length)
      write (two lo hi) d (.slice ((xs.drop l).take (h-l)))
    | .read d a i =>
      let k ← num s i
      let xs ← slice s a
      match xs[k]? with
      | none => return .bounds fid pc k xs.length
      | some v => write s d (.num v)
    | .add d a b =>
      let v := (← num s a) + (← num s b)
      guard (v < 2^63)
      write (two a b) d (.num v)
    | .cmp strict d a b =>
      let x ← num s a
      let y ← num s b
      write (two a b) d (.flag (if strict then x < y else x ≤ y))
    | .neg d a =>
      let .flag b ← readVal s a | none
      write (s.set a none) d (.flag (!b))
    | .loop => execute fs fid f (pc+1) s ((pc,← close ())::loops) fuel
    | .ite a =>
      let .flag b ← readVal s a | none
      let q ← if b then pure (pc+1) else pure ((← close ())+1)
      execute fs fid f q (s.set a none) loops fuel
    | .endBlock =>
      if let (head,last) :: _ := loops then
        if last == pc then return ← execute fs fid f (head+1) s loops fuel
      next s
    | .leave =>
      let (_,last) :: rest := loops | none
      execute fs fid f (last+1) s rest fuel
    | .again =>
      let (head,_) :: _ := loops | none
      execute fs fid f (head+1) s loops fuel
    | .call d g x y =>
      let callee ← fs[g]?
      let frame ← fresh callee [← readVal s x, ← readVal s y]
      match ← execute fs g callee 0 frame [] fuel with
      | .returned v => write (two x y) d (.num v)
      | fault => return fault
    | .ret a => return .returned (← num s a)

/-- Only the no-argument public probe supplies the initial values. No index
or descriptor extents enter from a separate certificate. -/
def probe (rows : List String) (fuel : Nat) : Option Observation := do
  let table ← Bundle.parse rows
  let fs ← table.bodies.mapM body
  let [(entry,i)] := fs.zipIdx.filter (fun pair => pair.1.name == "\"probe\"") | none
  execute fs i entry 0 (← fresh entry []) [] fuel

end Vva.PointTrace
