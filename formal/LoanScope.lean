import LendingInput

/-! A post-call trace for one returned descriptor and the caller-owned storage
    found by following its actual argument. Alias creation in this suffix is
    outside the trace grammar. All file instructions after the call must match. -/
namespace Vva.Lending.Scope
open Input Calls

inductive Phase where
  | held | storageOnly | retired
  deriving DecidableEq, Repr

inductive Event where
  | use | release | retire | otherDrop
  deriving DecidableEq, Repr

def step : Phase → Event → Option Phase
  | .held, .use => some .held
  | .held, .release => some .storageOnly
  | .storageOnly, .retire => some .retired
  | s, .otherDrop => some s
  | _, _ => none

def trace (phase : Phase) : List Event → Option Phase
  | [] => some phase
  | e :: es => do trace (← step phase e) es

theorem premature_retirement (rest : List Event) : trace .held (.retire :: rest) = none := rfl

theorem no_read_after_retirement (before after : List Event) :
    trace .retired (before ++ .use :: after) = none := by
  induction before with
  | nil => rfl
  | cons e es ih => cases e <;> first | rfl | exact ih

theorem no_read_after_release (before after : List Event) :
    trace .storageOnly (before ++ .use :: after) = none := by
  induction before with
  | nil => rfl
  | cons e es ih => cases e <;> first | rfl | exact ih | exact no_read_after_retirement _ _

private def refTo (types : List String) (ty target : Nat) : Bool :=
  match types[ty]?.bind Bundle.typeWords with
  | some ["ref", "shared", dest] => decimal dest.toList == some target
  | _ => false

private def owned (types : List String) (ty : Nat) : Bool :=
  match types[ty]?.bind Bundle.typeWords with
  | some ("struct" :: "copy" :: []) => true
  | some ["array", "3", _] => true
  | _ => ty == 3

/-- Follow the known caller origins established by the contiguous argument
    setup. An unmodeled operation forgets all carriers. A whole-local shared
    borrow creates a root only for a plain owning local of the right type. -/
private def setup (types locals : List String) (roots : Slots locals.length (Fin locals.length))
    (line : String) : Slots locals.length (Fin locals.length) := Id.run do
  let empty := fun _ => none
  let some ops := Bundle.opWords line | return empty
  match ops with
  | ["borrow", d, "shared", a] =>
    let some d := slot locals.length d | return empty
    let some a := slot locals.length a | return empty
    let some atype := Bundle.localType locals[a] | return empty
    let some dtype := Bundle.localType locals[d] | return empty
    if owned types atype && refTo types dtype atype then return setSlot roots d (some a)
    return empty
  | ["slice-borrow", d, "shared", a, "deref"] | ["read", d, "copy", a] =>
    let some d := slot locals.length d | return empty
    let some a := slot locals.length a | return empty
    return setSlot roots d (roots a)
  | ["drop", a] =>
    let some a := slot locals.length a | return empty
    return fun i => if i = a || roots i == some a then none else roots i
  | _ => return empty

/-- Only dereference of the result, whole-local drops, and one final return
    are in the protected suffix. The result and owner cannot be overwritten. -/
private def event (types locals : List String) (owner result : Nat) (line : String) : Option Event := do
  match ← Bundle.opWords line with
  | ["read", d, "copy", s, "deref"] =>
    let d ← slot locals.length d
    let s ← slot locals.length s
    guard (s.val == result && d.val != result && d.val != owner)
    return .use
  | ["drop", a] =>
    let a ← slot locals.length a
    if a.val == owner then return .retire
    if a.val == result then return .release
    guard (owned types (← Bundle.localType locals[a]))
    return .otherDrop
  | _ => none

def events (lines : List String) (caller pc : Nat) : Option (Nat × List Event) := do
  let s ← selectSite lines caller pc
  let o ← infer s.body
  guard (fits s.body.contract o)
  let table ← Bundle.parse lines
  let _ :: rows ← table.bodies[caller]? | none
  let (locals, code) := rows.span (fun l => (Bundle.localType l).isSome)
  let roots := (code.take pc).foldl (setup table.types locals) (fun _ => none)
  let selected := if o.parameter == 0 then s.first.val else s.second.val
  let some owner := (if h : selected < locals.length then roots ⟨selected, h⟩ else none) | none
  guard (owner.val != s.dst.val)
  let ret :: rev := (code.drop (pc + 1)).reverse | none
  let ["return", r] ← Bundle.opWords ret | none
  let r ← slot locals.length r
  guard (r.val != owner.val && r.val != s.dst.val)
  return (owner.val, ← rev.reverse.mapM (event table.types locals owner.val s.dst.val))

def withinScope (lines : List String) (caller pc : Nat) : Bool :=
  match events lines caller pc with
  | some (_, es) => trace .held es == some .retired
  | none => false

structure Window where
  owner : Nat
  release : Nat
  retire : Nat
  deriving Repr, DecidableEq

/-- Instruction positions form a clock for a straight-line caller. Resolve the
    two deadlines from actual release/retirement events, after trace admission. -/
def window (lines : List String) (caller pc : Nat) : Option Window := do
  let (root, es) ← events lines caller pc
  guard (trace .held es == some .retired)
  let release := pc + 1 + es.idxOf .release
  let retire := pc + 1 + es.idxOf .retire
  guard (release < retire)
  return ⟨root, release, retire⟩

/-- Each allocation incarnation in the active caller frame has a runtime
    identity. An explicit equality binds the inferred source to that identity.
    For this one storage the file supplies the death time. -/
def scopedLoan (lines : List String) (caller pc : Nat) (ownerAt : Nat → Storage)
    (actual : Nat → Ref) : Option Ref := do
  let s ← selectSite lines caller pc
  let w ← window lines caller pc
  let r := actual s.body.contract.parameter
  guard (r.storage == ownerAt w.owner)
  lend s.body actual (fun _ => w.retire) pc w.release

theorem scoped_origin (lines : List String) (caller pc : Nat) (ownerAt : Nat → Storage)
    (actual : Nat → Ref) (out : Ref) (ok : scopedLoan lines caller pc ownerAt actual = some out) :
    ∃ s w, selectSite lines caller pc = some s ∧ window lines caller pc = some w ∧
      out.storage = ownerAt w.owner ∧ out.expires = w.release ∧
      ∀ t, pc ≤ t → t < out.expires → t < (actual s.body.contract.parameter).expires ∧ t < w.retire := by
  cases hs : selectSite lines caller pc with
  | none => simp [scopedLoan, hs] at ok
  | some s =>
    cases hw : window lines caller pc with
    | none => simp [scopedLoan, hs, hw] at ok
    | some w =>
      by_cases eq : (actual s.body.contract.parameter).storage = ownerAt w.owner
      · simp [scopedLoan, hs, hw, eq, guard] at ok
        obtain ⟨_, _, hstorage, _, _, hexpires, _, huse⟩ := origin_preservation _ _ _ _ _ _ ok
        exact ⟨s, w, rfl, rfl, hstorage.trans eq, hexpires, huse⟩
      · simp [scopedLoan, hs, hw, eq, guard, failure] at ok

#print axioms scoped_origin

end Vva.Lending.Scope
