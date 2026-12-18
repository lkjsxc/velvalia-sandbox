import CounterInput
import MutationCounter

namespace Vva.CounterIR
open Calls Sealed.Mutation.Counter

/-- Only the probe's single owned local 2 can be borrowed. A call transfers a
    reference to this place, never a fresh copy of the receiver. -/
structure Stamp where
  version : Nat
  read : RowSite
  deriving Repr, DecidableEq

inductive Val where
  | unit | bit (b : Bool) | byte (n : BitVec 8)
  | word (n : Word) (origin : Option Stamp := none)
  | owned (s : Cached) | home
  | ref (exclusive child : Bool)
  deriving Repr, DecidableEq

def Val.ty : Val → Nat
  | .unit => 0 | .bit _ => 1 | .byte _ => 5 | .word .. => 3
  | .owned _ | .home => 20 | .ref true _ => 22 | .ref false _ => 21

inductive Cause where
  | message (msg : String)
  | scalar (kind : TrapKind)
  deriving Repr, DecidableEq

abbrev Fault := Calls.Located Cause

def Fault.explicit (site : RowSite) (msg : String) : Fault := ⟨site,.message msg⟩
def Fault.arithmetic (t : Calls.Trap) : Fault := ⟨t.site,.scalar t.kind⟩

structure Heap where
  receiver : Option Cached := none
  version : Nat := 0
  lastWrite : Option RowSite := none
  deriving Repr, DecidableEq, Inhabited

structure Use where
  site : RowSite
  version : Nat
  left : Option Stamp
  right : Option Stamp
  deriving Repr, DecidableEq

inductive Control where
  | running | returned (v : Val) | trapped (fault : Fault)
  deriving Repr, DecidableEq

structure Frame where
  types : Array Nat
  locals : Array (Option Val)
  heap : Heap
  arms : List Bool := []
  control : Control := .running
  uses : List Use := []

structure Result where
  control : Control
  heap : Heap
  uses : List Use
  deriving Repr, DecidableEq

private abbrev Step := StateT Frame Option
private def require (b : Bool) : Step Unit := guard b
private def peek (n : Nat) : Step Val := do
  let some (some v) := (← get).locals[n]? | failure
  return v
private def take (n : Nat) : Step Val := do
  let v ← peek n
  modify fun f => {f with locals := f.locals.set! n none}
  return v
private def putVal (n : Nat) (v : Val) : Step Unit := do
  let f ← get
  require (f.types[n]? == some v.ty && f.locals[n]? == some none)
  set {f with locals := f.locals.set! n (some v)}
private def root : Step Cached := do
  let some s := (← get).heap.receiver | failure
  return s
private def writeRoot (site : RowSite) (s : Cached) : Step Unit :=
  modify fun f => {f with heap := {f.heap with receiver := some s, lastWrite := some site}}
private def loanCount (f : Frame) : Nat :=
  f.locals.foldl (fun n v => match v with | some (.ref ..) => n+1 | _ => n) 0
private def field (s : Cached) : Nat → Option Val
  | 0 => some (.byte s.low) | 1 => some (.bit s.carry) | 2 => some (.word s.cache)
  | _ => none

private def binary (site : RowSite) (dst : Nat) (op : String) (a b : Nat) : Step Unit := do
  let .word x l ← take a | failure
  let .word y r ← take b | failure
  if site.function == probeSlot then
    let f ← get
    require (f.locals[2]? == some (some .home))
    set {f with uses := ⟨site,f.heap.version,l,r⟩ :: f.uses}
  match op with
  | "\"==\"" => putVal dst (.bit (x == y))
  | "\"<\"" => putVal dst (.bit (x.toInt < y.toInt))
  | "\">\"" => putVal dst (.bit (x.toInt > y.toInt))
  | _ =>
    let some checked := checkedOperator op | failure
    match checked.atRow site x y with
    | .error t => modify fun f => {f with control := .trapped (.arithmetic t)}
    | .ok w => putVal dst (.word w)

/-- Consume the argument; lend the same heap to the callee; keep its heap on
    both exits. A trap skips the destination write and all caller cleanup. -/
private def callAt (invoke : Nat → List Val → Heap → Option Result)
    (site : RowSite) (dst target src : Nat) : Step Unit := do
  let arg ← take src
  let f ← get
  require ((site.function == probeSlot && target > 0 && target <= 3) ||
    (site.function == incrementSlot && target == makeSlot))
  match target, arg with
  | 1, .word .. => pure ()
  | 3, .ref true false | 2, .ref false false =>
    require (site.function == probeSlot && loanCount f == 0 && f.locals[2]? == some (some .home))
  | _, _ => failure
  let some out := invoke target [arg] f.heap | failure
  set {f with heap := out.heap}
  match out.control with
  | .trapped t => modify fun s => {s with control := .trapped t}
  | .returned v =>
    match target,v with
    | 1,.owned _ => putVal dst v
    | 3,.unit =>
      modify fun s => {s with heap := {s.heap with version := s.heap.version + 1}}
      putVal dst .unit
    | 2,.word w _ => putVal dst (.word w (some ⟨out.heap.version, site⟩))
    | _,_ => failure
  | .running => failure

private def execOp (invoke : Nat → List Val → Heap → Option Result)
    (site : RowSite) : Op → Step Unit
  | .literal d x => do
    match (← get).types[d]? with
    | some 3 => require (x < 2^63); putVal d (.word (BitVec.ofNat 64 x))
    | some 1 => require (x < 2); putVal d (.bit (x == 1))
    | some 5 => require (x < 256); putVal d (.byte (BitVec.ofNat 8 x))
    | _ => failure
  | .unit d => putVal d .unit
  | .copy d a => do
    let v ← peek a
    match v with
    | .word .. | .byte _ | .bit _ => putVal d v
    | _ => failure
  | .move d a => do
    let .owned s ← take a | failure
    putVal d (.owned s)
  | .assign a d => do
    let v ← take a
    if site.function == probeSlot && d == 2 then
      let .owned s := v | failure
      let f ← get
      require (f.heap.receiver.isNone && loanCount f == 0)
      set {f with heap := ⟨some s,f.heap.version + 1,none⟩}
      putVal d .home
    else putVal d v
  | .field d r k => do
    let .ref _ false ← peek r | failure
    require (loanCount (← get) == 1)
    let some v := field (← root) k | failure
    putVal d v
  | .storeField a r k => do
    let v ← take a
    let .ref true false ← peek r | failure
    require (loanCount (← get) == 1)
    let s ← root
    match k,v with
    | 0,.byte x => writeRoot site {s with low := x}
    | _,_ => failure
  | .borrow d ex a again => do
    let f ← get
    let v ← peek a
    if again then require (v == .ref true false && ex && loanCount f == 1)
    else require (v == .home && loanCount f == 0 && site.function == probeSlot && a == 2)
    let _ ← root
    putVal d (.ref ex again)
  | .binary d op a b => binary site d op a b
  | .cast d a => do
    match ← take a with
    | .byte x => putVal d (.word (BitVec.ofNat 64 x.toNat))
    | .word x _ => putVal d (.byte (BitVec.ofNat 8 x.toNat))
    | _ => failure
  | .build d a b c => do
    let .byte low ← take a | failure
    let .bit carry ← take b | failure
    let .word cache _ ← take c | failure
    putVal d (.owned ⟨low,carry,cache⟩)
  | .replace d r a => do
    let .ref true true ← take r | failure
    let .owned s ← take a | failure
    require (loanCount (← get) == 1)
    let old ← root
    writeRoot site s
    putVal d (.owned old)
  | .call d t a => callAt invoke site d t a
  | .drop a => do
    match ← take a with
    | .home =>
      require (loanCount (← get) == 0)
      modify fun f => {f with heap := {f.heap with receiver := none}}
    | .ref _ false => require (loanCount (← get) == 0)
    | _ => pure ()
  | .panic msg => modify fun f => {f with control := .trapped (.explicit site msg)}
  | .ret a => do
    let v ← take a
    let f ← get
    require (f.arms.isEmpty && f.locals.all Option.isNone &&
      resultType site.function == some v.ty)
    set {f with control := .returned v}
  | _ => failure

private def stepRow (invoke : Nat → List Val → Heap → Option Result)
    (row : Row) : Step Unit := do
  let f ← get
  let active := f.arms.all id
  match row.op with
  | .branch a =>
    let b ← if active then do
      let .bit b ← take a | failure
      pure b
    else pure false
    modify fun s => {s with arms := b :: s.arms}
  | .otherwise =>
    let b :: tail := f.arms | failure
    set {f with arms := (!b) :: tail}
  | .endIf =>
    let _ :: tail := f.arms | failure
    set {f with arms := tail}
  | op => if active then execOp invoke row.site op else pure ()

/-- Execute a suffix from an explicit frame. Symbolic proof cuts in a quoted
    body use this same row transition and retain every live slot. -/
def finishRows (invoke : Nat → List Val → Heap → Option Result) :
    List Row → Frame → Option Result
  | [], f => if f.control == .running then none else some ⟨f.control,f.heap,f.uses⟩
  | row :: rest, f => do
    if f.control != .running then return ⟨f.control,f.heap,f.uses⟩
    let (_,next) ← (stepRow invoke row).run f
    finishRows invoke rest next

/-- A symbolic cut reduces just its prefix. Equality of the entire live
    frame is the premise for resuming the remaining decoded rows. -/
def executePrefix (invoke : Nat → List Val → Heap → Option Result) :
    List Row → Frame → Option Frame
  | [],f => some f
  | r::rs,f => do
    guard (f.control == .running)
    let (_,next) ← (stepRow invoke r).run f
    executePrefix invoke rs next

theorem prefixThen (inv) (xs ys : List Row) (f g : Frame)
    (cut : executePrefix inv xs f = some g) :
    finishRows inv (xs ++ ys) f = finishRows inv ys g := by
  induction xs generalizing f with
  | nil =>
    change some f = some g at cut
    cases Option.some.inj cut
    rfl
  | cons row xs ih =>
    cases hc : f.control <;> simp [executePrefix,hc,guard, failure, Alternative.failure] at cut
    cases hs : (stepRow inv row).run f with
    | none => simp [hs] at cut
    | some pair =>
      rcases pair with ⟨u,next⟩
      cases u
      simp [hs] at cut
      simpa [finishRows,hc,hs] using ih next cut

theorem cutRows (inv) (rows : List Row) (n : Nat) (f g : Frame)
    (cut : executePrefix inv (rows.take n) f = some g) :
    finishRows inv rows f = finishRows inv (rows.drop n) g := by
  simpa using prefixThen inv (rows.take n) (rows.drop n) f g cut

def run (p : Program) : Nat → Nat → List Val → Heap → Option Result
  | 0,_,_,_ => none
  | depth+1,id,args,heap => do
    let fn ← p[id]?
    guard (args.length == (if id == probeSlot then 0 else 1))
    let init : Frame := ⟨fn.types,Array.replicate fn.types.size none,heap,[],.running,[]⟩
    let (_,f) ← (do for (v,i) in args.zipIdx do putVal i v).run init
    finishRows (run p depth) fn.code f

/-- An attached required-law claim names the actual use row and one of its
    operands, and the read call that issued its provenance. -/
def currentAt (uses : List Use) (useSite readSite : RowSite) (right : Bool) : Bool :=
  uses.any fun u => u.site == useSite &&
    (if right then u.right else u.left) == some ⟨u.version,readSite⟩

end Vva.CounterIR
