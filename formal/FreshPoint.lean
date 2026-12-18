import PointBinding

/-! Replay-only companion for real library code. Unlike the bounded-sum
    contract, this rule re-observes the current descriptor length on each
    iteration. The tail is abstracted by an arbitrary next header state.
    It authorizes NO native omission; the emitter experiment is restricted
    to the separately checked bounded-sum images. -/
namespace Vva.FreshPoint
open Bounds PointFacts PointBinding Bundle Input

structure Prefix where
  head : Nat
  access : Nat
  descriptor : Nat
  index : Nat
  lhs : Nat
  rhs : Nat
  before : List Transfer
  after : List Transfer
  deriving Repr

def Full (p : Prefix) := p.before ++ p.after
def Start (p : Prefix) (pc : Nat) (_ : Frame) : Prop := pc = p.head
def InBounds (p : Prefix) (s : Frame) : Prop :=
  (s p.index).toNat < (s p.descriptor).toNat

inductive Edge (p : Prefix) : Nat → Frame → Nat → Frame → Prop where
  | guarded : Runs p.before s m → (m p.lhs).toNat < (m p.rhs).toNat →
      Runs p.after m t → Edge p p.head s p.access t
  | next : Edge p p.access s p.head t

def Cert (p : Prefix) : Prop :=
  p.head ≠ p.access ∧
  (origin p.before p.lhs).isSome = true ∧
  (origin p.before p.rhs).isSome = true ∧
  origin p.before p.lhs = origin (Full p) p.index ∧
  origin p.before p.rhs = origin (Full p) p.descriptor

instance (p : Prefix) : Decidable (Cert p) := by unfold Cert; infer_instance

theorem fresh_bounds (p : Prefix) (h : Cert p) :
    Holds (Start p) (Edge p) p.access (InBounds p) := by
  rcases h with ⟨different, left, right, ix, desc⟩
  let inv := fun pc s => pc = p.access → InBounds p s
  have all : ∀ pc, Holds (Start p) (Edge p) pc (inv pc) := by
    apply invariant
    · intro pc s h eq
      exact False.elim (different (h.symm.trans eq))
    · intro pc s q t _ _ e
      cases e with
      | guarded before test after =>
        intro _
        have full := before.append after
        cases hl : origin p.before p.lhs with
        | none => simp [hl] at left
        | some a =>
          cases hr : origin p.before p.rhs with
          | none => simp [hr] at right
          | some b =>
            have hi := ix.symm.trans hl
            have hd := desc.symm.trans hr
            rw [before.tracks _ _ hl, before.tracks _ _ hr] at test
            unfold InBounds
            rw [full.tracks _ _ hi, full.tracks _ _ hd]
            exact test
      | next => exact fun eq => False.elim (different eq)
  exact fun s path => all _ s path rfl

private def num (s : String) := decimal s.toList

private def byteSlice (table : Table) (ty : Nat) : Option Unit := do
  let ["ref", "shared", inner] ← typeWords (← table.types[ty]?) | none
  let ["slice", "shared", "5"] ← typeWords (← table.types[← num inner]?) | none

private def atType (tys : List Nat) (s : String) (ty : Nat) : Bool :=
  (num s >>= fun i => tys[i]?) == some ty

-- Only whole usize-slot edits can intervene between the guard and first read.
private def indexEdit (tys : List Nat) : List String → Option Transfer
  | ["read", d, "copy", s] => do
    guard (atType tys d 4 && atType tys s 4)
    return .copy (← num d) (← num s)
  | ["assign", s, d] => do
    guard (atType tys d 4 && atType tys s 4)
    return .move (← num d) (← num s)
  | ["drop", d] => do
    guard (atType tys d 4)
    return .forget [← num d]
  | _ => none

/-- The first loop must be at top level. Earlier structured ifs may return;
    arbitrary earlier values are subsumed by Start. No edge in checked
    structured IR can jump into the middle of this straight prefix. -/
private def preDepth : Nat → List (List String) → Option Nat
  | n, [] => some n
  | n, row :: tail => do
    let d ← match row with
      | ["if", _] => some (n + 1)
      | ["else"] => if n > 0 then some n else none
      | ["end"] => if n > 0 then some (n - 1) else none
      | ["loop"] | ["break"] | ["continue"] => none
      | _ => some n
    preDepth d tail

private def isRead : List String → Bool
  | ["read", _, "copy", _, "deref", "index", _] => true
  | _ => false

private inductive GuardRow where
  | copy (d a : Nat)
  | borrow (d a : Nat)
  | len (d a : Nat)
  | cmp (d a b : Nat)
  | drop (a : Nat)
  | neg (d a : Nat)
  | branch (a : Nat)
  | loop | brk | close

private def guardRow (table : Table) (tys : List Nat) : List String → Option GuardRow
  | ["read", d, "copy", a] => do
    guard (atType tys d 4 && atType tys a 4)
    return .copy (← num d) (← num a)
  | ["borrow", d, "shared", a, "deref"] => do
    let ty ← tys[← num a]?
    byteSlice table ty
    guard (atType tys d ty)
    return .borrow (← num d) (← num a)
  | ["intrinsic", d, "\"vec_len\"", a] => do
    byteSlice table (← tys[← num a]?)
    guard (atType tys d 4)
    return .len (← num d) (← num a)
  | ["binary", d, "\"<\"", a, b] => do
    guard (atType tys d 1 && atType tys a 4 && atType tys b 4)
    return .cmp (← num d) (← num a) (← num b)
  | ["drop", a] => do
    guard (atType tys a 4)
    return .drop (← num a)
  | ["unary", d, "\"!\"", a] => do
    guard (atType tys d 1 && atType tys a 1)
    return .neg (← num d) (← num a)
  | ["if", a] => do
    guard (atType tys a 1)
    return .branch (← num a)
  | ["loop"] => some .loop
  | ["break"] => some .brk
  | ["end"] => some .close
  | _ => none

private structure GuardPrefix where
  before : List Transfer
  after : List Transfer
  lhs : Nat
  rhs : Nat

private def guardPrefix : List GuardRow → Option GuardPrefix
  | [.loop, .copy a k, .borrow b s, .len len ref, .copy r size,
     .cmp c lhs rhs, .drop dead, .neg n flag, .branch branch, .brk, .close] => do
    guard (b == ref && len == size && len == dead && a == lhs && r == rhs && c == flag && n == branch)
    return ⟨[.copy a k, .copy b s, .move len ref, .copy r size],
      [.forget [c,lhs,rhs], .forget [dead], .forget [n,flag], .forget [branch]], lhs, rhs⟩
  | _ => none

private def readRow (table : Table) (tys : List Nat) : List String → Option (Nat × Nat)
  | ["read", out, "copy", desc, "deref", "index", ix] => do
    byteSlice table (← tys[← num desc]?)
    guard (atType tys out 5 && atType tys ix 4)
    return (← num desc, ← num ix)
  | _ => none

/-- Guard shape from the real lowered library loop. A shared reborrow of a
    slice preserves its element count; vec_len consumes that reference and
    produces the count as usize. Here only their numerical observations
    propagate, NOT a typed reference or its referent identity. -/
def parse (rows : List String) (fn : Nat) : Option Prefix := do
  let table ← Bundle.parse rows
  let _ :: body ← table.bodies[fn]? | none
  let (decls, code) := body.span (fun row => (words row).head? == some "local")
  let tys ← decls.mapM localType
  let ops ← code.mapM opWords
  let (pre, rest) := ops.span (· != ["loop"])
  guard (preDepth 0 pre == some 0)
  let gp ← guardPrefix (← (rest.take 11).mapM (guardRow table tys))
  let (edits, remaining) := (rest.drop 11).span (fun op => !isRead op)
  let (desc,ix) ← readRow table tys (← remaining.head?)
  let post ← edits.mapM (indexEdit tys)
  return {
    head := pre.length + 1, access := pre.length + 11 + edits.length
    descriptor := desc, index := ix, lhs := gp.lhs, rhs := gp.rhs
    before := gp.before, after := gp.after ++ post
  }

def siteMatches (p : Prefix) (site : Site) : Prop :=
  p.access = site.pc ∧ p.descriptor = site.descriptor ∧ p.index = site.index
instance (p : Prefix) (site : Site) : Decidable (siteMatches p site) := by
  unfold siteMatches; infer_instance

def bind (cert : Certificate) (rows : List String) (site : Site) : Bool :=
  decide (cert.rows = rows ∧ cert.site = site) &&
  match parse rows site.function with
  | none => false
  | some p => decide (siteMatches p site ∧ Cert p)

theorem bound (cert : Certificate) (rows : List String) (site : Site)
    (ok : bind cert rows site = true) :
    cert.rows = rows ∧ cert.site = site ∧
    ∃ p, parse rows site.function = some p ∧ siteMatches p site ∧
      Holds (Start p) (Edge p) site.pc
        (fun s => (s site.index).toNat < (s site.descriptor).toNat) := by
  unfold bind at ok
  have both := Bool.and_eq_true_iff.mp ok
  have eqs : cert.rows = rows ∧ cert.site = site := of_decide_eq_true both.1
  cases hp : parse rows site.function with
  | none => simp [hp] at both
  | some p =>
    have h : siteMatches p site ∧ Cert p := of_decide_eq_true (by simpa [hp] using both.2)
    refine ⟨eqs.1, eqs.2, p, rfl, h.1, ?_⟩
    rcases h.1 with ⟨pc, d, i⟩
    simpa [← pc, ← d, ← i, InBounds] using fresh_bounds p h.2

#print axioms fresh_bounds
#print axioms bound
end Vva.FreshPoint
