import Calls

namespace Vva.Lending
open Calls

/-- The runtime referent is an allocation incarnation and a path relative to it.
    Natural path components in this fragment are array/slice element indices. -/
structure Storage where
  allocation : Nat
  generation : Nat
  deriving DecidableEq, Repr

inductive Permission where
  | shared | exclusive
  deriving DecidableEq, Repr

structure Ref where
  storage : Storage
  path : List Nat
  permission : Permission
  expires : Nat
  deriving DecidableEq, Repr

structure Origin where
  parameter : Nat
  suffix : List Nat
  deriving DecidableEq, Repr

inductive Mode where
  | exact | bound
  deriving DecidableEq, Repr

structure Contract where
  mode : Mode
  parameter : Nat
  deriving DecidableEq, Repr

def fits (c : Contract) (o : Origin) : Bool :=
  c.parameter == o.parameter && (c.mode == .bound || o.suffix.isEmpty)

def Origin.child (o : Origin) (i : Nat) : Origin := { o with suffix := o.suffix ++ [i] }
def Ref.child (r : Ref) (i : Nat) : Ref := { r with path := r.path ++ [i] }

def instantiate (actual : Nat → Ref) (o : Origin) : Ref :=
  { actual o.parameter with path := (actual o.parameter).path ++ o.suffix }

private theorem child_substitution (actual : Nat → Ref) (o : Origin) (i : Nat) :
    instantiate actual (o.child i) = (instantiate actual o).child i := by
  simp [instantiate, Origin.child, Ref.child, List.append_assoc]

inductive Value (α : Type) where
  | ref (r : α)
  | index (i : Nat)
  deriving Repr, DecidableEq

def Value.subst (f : α → β) : Value α → Value β
  | .ref r => .ref (f r)
  | .index i => .index i

/-- Ref-only formals, local usize literals, shared deref/index reborrows.
    No address of local storage, static data, joins, captures or external bodies. -/
inductive Op (n : Nat) where
  | copy (dst src : Fin n)
  | move (dst src : Fin n)
  | assign (src dst : Fin n)
  | index (dst : Fin n) (i : Nat)
  | child (dst src idx : Fin n)
  | drop (src : Fin n)

def stepLoan (child : α → Nat → α) (s : Slots n (Value α)) :
    Op n → Option (Slots n (Value α))
  | .copy d a => do put s d (← s a)
  | .move d a => do put (setSlot s a none) d (← s a)
  | .assign a d => do
    if a = d then none else put (setSlot s a none) d (← s a)
  | .index d i => put s d (.index i)
  | .child d a k => do
    let .ref r ← s a | none
    let .index i ← s k | none
    put s d (.ref (child r i))
  | .drop a => do
    let _ ← s a
    return setSlot s a none

def exec (child : α → Nat → α) (r : Fin n) (s : Slots n (Value α)) :
    List (Op n) → Option α
  | [] => do
    let .ref v ← finish r s | none
    return v
  | i :: is => do exec child r (← stepLoan child s i) is

private theorem step_subst (actual : Nat → Ref) (s : Slots n (Value Origin)) (i : Op n) :
    (stepLoan Origin.child s i).map (mapFrame (Value.subst (instantiate actual))) =
      stepLoan Ref.child (mapFrame (Value.subst (instantiate actual)) s) i := by
  cases i with
  | copy d a => cases h : s a <;> simp [stepLoan, mapFrame, h, map_put]
  | move d a => cases h : s a <;> simp [stepLoan, mapFrame, h, map_put, map_set]
  | assign a d =>
    by_cases eq : a = d
    · simp [stepLoan, eq]
    · cases h : s a <;> simp [stepLoan, mapFrame, eq, h, map_put, map_set]
  | index d k => exact map_put _ _ _ _
  | drop a => cases h : s a <;> simp [stepLoan, mapFrame, h, map_set]
  | child d a k =>
    cases ha : s a with
    | none => simp [stepLoan, mapFrame, ha]
    | some v =>
      cases v with
      | index x => simp [stepLoan, mapFrame, ha, Value.subst]
      | ref r =>
        cases hk : s k with
        | none => simp [stepLoan, mapFrame, ha, hk, Value.subst]
        | some v =>
          cases v <;> simp [stepLoan, mapFrame, ha, hk, map_put, Value.subst, child_substitution]

theorem exec_substitution (actual : Nat → Ref) (r : Fin n) (s : Slots n (Value Origin))
    (code : List (Op n)) :
    (exec Origin.child r s code).map (instantiate actual) =
      exec Ref.child r (mapFrame (Value.subst (instantiate actual)) s) code := by
  induction code generalizing s with
  | nil =>
    have hc : cleanReturn (mapFrame (Value.subst (instantiate actual)) s) r = cleanReturn s r := by
      unfold cleanReturn
      congr 1
      funext i
      cases h : s i <;> simp [mapFrame, h]
    simp only [exec, finish, hc]
    split
    · cases h : s r with
      | none => simp [mapFrame, h]
      | some v => cases v <;> simp [mapFrame, h, Value.subst]
    · rfl
  | cons i code ih =>
    simp only [exec, ← step_subst]
    cases stepLoan Origin.child s i with
    | none => rfl
    | some rest => exact ih rest

structure Body where
  arity : Nat
  size : Nat
  code : List (Op size)
  result : Fin size
  contract : Contract

def inputs (n arity : Nat) (parameter : Nat → α) : Slots n (Value α) :=
  fun i => if i.val < arity then some (.ref (parameter i.val)) else none

def infer (p : Body) : Option Origin :=
  exec Origin.child p.result (inputs p.size p.arity (fun i => ⟨i, []⟩)) p.code

def executeRefs (p : Body) (actual : Nat → Ref) : Option Ref :=
  exec Ref.child p.result (inputs p.size p.arity actual) p.code

theorem callee_substitution (p : Body) (actual : Nat → Ref) :
    (infer p).map (instantiate actual) = executeRefs p actual := by
  apply Eq.trans (exec_substitution actual _ _ _)
  congr 1
  funext i
  by_cases h : i.val < p.arity <;> simp [inputs, mapFrame, h, Value.subst, instantiate]

/-- Caller-requested half-open loan window. The caller supplies the end of the
    live allocation incarnation and its actual operand references in call order. -/
def issue (storageEnd : Storage → Nat) (now deadline : Nat) (r : Ref) : Option Ref :=
  if r.permission = .shared ∧ now < deadline ∧ deadline ≤ r.expires ∧ deadline ≤ storageEnd r.storage
  then some { r with expires := deadline } else none

def lend (p : Body) (actual : Nat → Ref) (storageEnd : Storage → Nat)
    (now deadline : Nat) : Option Ref := do
  let o ← infer p
  guard (fits p.contract o)
  issue storageEnd now deadline (← executeRefs p actual)

/-- A checked symbolic result and live shared input are enough to produce
    the concrete result, for arbitrary caller storage identities and paths. -/
theorem lend_of_inferred (p : Body) (o : Origin) (actual : Nat → Ref) (ends : Storage → Nat)
    (now deadline : Nat) (hi : infer p = some o) (hf : fits p.contract o = true)
    (permission : (actual o.parameter).permission = .shared)
    (window : now < deadline) (parent : deadline ≤ (actual o.parameter).expires)
    (live : deadline ≤ ends (actual o.parameter).storage) :
    lend p actual ends now deadline = some { instantiate actual o with expires := deadline } := by
  have hd := callee_substitution p actual
  rw [hi] at hd
  change some (instantiate actual o) = executeRefs p actual at hd
  simp [lend, hi, hf, guard, ← hd, issue, instantiate, permission, window, parent, live]


/-- The declaration is checked against the symbolic body before actuals are
    substituted. The ordinary frame run provides the result used at the caller.
    Every use inside its issued time window precedes both underlying deadlines. -/
theorem origin_preservation (p : Body) (actual : Nat → Ref) (storageEnd : Storage → Nat)
    (now deadline : Nat) (out : Ref) (ok : lend p actual storageEnd now deadline = some out) :
    ∃ tail, (p.contract.mode = .exact → tail = []) ∧
      out.storage = (actual p.contract.parameter).storage ∧
      out.path = (actual p.contract.parameter).path ++ tail ∧
      out.permission = .shared ∧ out.expires = deadline ∧ now < deadline ∧
      ∀ t, now ≤ t → t < out.expires →
        t < (actual p.contract.parameter).expires ∧ t < storageEnd out.storage := by
  unfold lend at ok
  cases hi : infer p with
  | none => simp [hi] at ok
  | some o =>
    have hd := callee_substitution p actual
    rw [hi] at hd
    change some (instantiate actual o) = executeRefs p actual at hd
    by_cases hf : fits p.contract o = true
    · simp [hi, hf, guard, ← hd, issue] at ok
      obtain ⟨⟨hs, hnow, hre, hst⟩, rfl⟩ := ok
      simp [fits] at hf
      obtain ⟨heq, hmode⟩ := hf
      rw [heq]
      refine ⟨o.suffix, ?_, rfl, rfl, hs, rfl, hnow, ?_⟩
      · intro he
        rcases hmode with hb | hn
        · simp [he] at hb
        · exact hn
      · intro t _ ht
        exact ⟨Nat.lt_of_lt_of_le ht hre, Nat.lt_of_lt_of_le ht hst⟩
    · simp [hi, hf, guard, failure] at ok

#print axioms origin_preservation
end Vva.Lending
