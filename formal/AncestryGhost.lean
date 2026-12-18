import AncestryJoin

/-!
# Independent ghost model for the ancestry join

Concrete states are logical typed storage cells, historical tokens, borrow
edges and retained obligations. None of these objects is computed from the
checker Booleans in `AncestryJoin`; `Prefix` is an independent propositional
relation. `Represents` is the cell-wise representation invariant of the
Slice 1 blueprint (Section 4.3).
-/

namespace Vva.AncestryJoin

structure Cell where
  allocation : Nat
  fields : FieldPath
  deriving DecidableEq, Repr

/-- `allocOf` interprets distinct local roots as distinct concrete owners.
    This is the local-storage model; it is never applied to parameter roots,
    which the fragment refuses. -/
structure World where
  allocOf : Nat → Nat
  allocInjective : ∀ {a b}, allocOf a = allocOf b → a = b
  cells : List Cell

/-- Independent propositional prefix relation; no checker Bool occurs here. -/
def Prefix : FieldPath → FieldPath → Prop
  | [], _ => True
  | _ :: _, [] => False
  | a :: as, b :: bs => a = b ∧ Prefix as bs

def Denote (w : World) (s : SourceBound) (c : Cell) : Prop :=
  c ∈ w.cells ∧ c.allocation = w.allocOf s.origin.localId ∧
    Prefix s.origin.fields c.fields

def SourceMatches (w : World) (s : SourceBound) (address : Cell) : Prop :=
  address.allocation = w.allocOf s.origin.localId ∧
    if s.exact then address.fields = s.origin.fields
    else Prefix s.origin.fields address.fields

structure ConcreteRef where
  holder : Place
  token : Nat
  address : Cell
  mutable : Bool
  deriving DecidableEq, Repr

def ActualCell (w : World) (r : ConcreteRef) (c : Cell) : Prop :=
  c ∈ w.cells ∧ c.allocation = r.address.allocation ∧
    Prefix r.address.fields c.fields

inductive Phase where
  | live (holder : Place)
  | retired (holder : Place) (endingInstruction : Nat)
  deriving DecidableEq, Repr

structure Blocker where
  token : Nat
  phase : Phase
  cells : List Cell
  mutable : Bool
  deriving DecidableEq, Repr

/-- One concrete ghost state. `borrowEdges` and `needs` are independently
    supplied history, not decoded from abstract permission bits. -/
structure Sigma where
  refs : List ConcreteRef
  blockers : List Blocker
  borrowEdges : List (Nat × Nat)  -- child token, parent token
  needs : List (Nat × Nat)        -- live descendant, retained blocker
  deriving DecidableEq, Repr

inductive Ancestor (edges : List (Nat × Nat)) : Nat → Nat → Prop
  | direct {child parent} :
      (child, parent) ∈ edges → Ancestor edges child parent
  | step {child middle parent} :
      (child, middle) ∈ edges → Ancestor edges middle parent →
      Ancestor edges child parent

def phaseOf (k : ParentKey) : Phase :=
  match k.retired with
  | none => .live k.holder
  | some old => .retired k.holder old.instruction

/-- Binds a production key to a historical event by phase, holder and site.
    The retired payload is deliberately not compared here: payload adequacy is
    `RestrictionCovers`, so a narrowed payload exposes an unsound restriction
    instead of hiding the blocker. -/
def MatchesKey (k : ParentKey) (b : Blocker) : Prop :=
  phaseOf k = b.phase

def Needed (s : Sigma) (r : ConcreteRef) (b : Blocker) : Prop :=
  (r.token, b.token) ∈ s.needs

def UniqueBy {α β : Type} (key : α → β) (xs : List α) : Prop :=
  ∀ a ∈ xs, ∀ b ∈ xs, key a = key b → a = b

structure GhostWF (w : World) (s : Sigma) : Prop where
  holderUnique : UniqueBy ConcreteRef.holder s.refs
  refTokenUnique : UniqueBy ConcreteRef.token s.refs
  blockerTokenUnique : UniqueBy Blocker.token s.blockers
  phaseUnique : UniqueBy Blocker.phase s.blockers
  addressValid : ∀ r ∈ s.refs, r.address ∈ w.cells
  cellsValid : ∀ b ∈ s.blockers, ∀ c ∈ b.cells, c ∈ w.cells
  edgeOrder : ∀ e ∈ s.borrowEdges, e.2 < e.1
  liveRef : ∀ r ∈ s.refs, ∃ b ∈ s.blockers,
    b.token = r.token ∧ b.phase = .live r.holder ∧
    b.mutable = r.mutable ∧ (∀ c, c ∈ b.cells ↔ ActualCell w r c)
  liveOwner : ∀ b ∈ s.blockers, ∀ h, b.phase = .live h →
    ∃ r ∈ s.refs, r.holder = h ∧ r.token = b.token ∧
      r.mutable = b.mutable ∧ (∀ c, c ∈ b.cells ↔ ActualCell w r c)
  needAncestry : ∀ r ∈ s.refs, ∀ b ∈ s.blockers, Needed s r b →
    Ancestor s.borrowEdges r.token b.token
  retiredKept : ∀ b ∈ s.blockers, ∀ h i, b.phase = .retired h i →
    ∃ r ∈ s.refs, Needed s r b

def PermitCell (w : World) (p : Parent) (c : Cell) : Prop :=
  p.definite = true ∧
    (p.only = [] ∨ ∃ bound ∈ p.only, Denote w bound c)

def CoversCells (w : World) (ss : List SourceBound) (cs : List Cell) : Prop :=
  ∀ c ∈ cs, ∃ bound ∈ ss, Denote w bound c

def RestrictionCovers (w : World) (a : AState)
    (k : ParentKey) (b : Blocker) : Prop :=
  match k.retired with
  | none => ∃ l ∈ a.loans, l.holder = k.holder ∧
      CoversCells w l.sources b.cells ∧
      (b.mutable = true → l.mutable = true)
  | some old => CoversCells w old.sources b.cells ∧
      (b.mutable = true → old.mutable = true)

structure Represents (g : Context) (w : World) (a : AState) (s : Sigma) : Prop where
  feasible : a.reachable = true
  shape : stateOK g a = true
  ghost : GhostWF w s
  sources : ∀ r ∈ s.refs, ∃ l ∈ a.loans,
    l.holder = r.holder ∧ l.mutable = r.mutable ∧
    ∃ bound ∈ l.sources, SourceMatches w bound r.address
  permissions : ∀ r ∈ s.refs, ∀ l ∈ a.loans, l.holder = r.holder →
    ∀ p ∈ l.parents, ∀ c, ActualCell w r c → PermitCell w p c →
    ∀ b ∈ s.blockers, MatchesKey p.key b →
    Ancestor s.borrowEdges r.token b.token
  restrictions : ∀ r ∈ s.refs, ∀ b ∈ s.blockers, Needed s r b →
    ∃ l ∈ a.loans, l.holder = r.holder ∧
      ∃ p ∈ l.parents, MatchesKey p.key b ∧ RestrictionCovers w a p.key b

/-! ## Exact public propositions (blueprint Section 5.1) -/

def SourceWidened (before after : SourceBound) : Prop :=
  before.origin = after.origin ∧ (after.exact = true → before.exact = true)

def RestrictionsLE (before after : AState) : Prop :=
  ∀ l ∈ before.loans, ∃ j ∈ after.loans,
    j.holder = l.holder ∧ j.mutable = l.mutable ∧
    (∀ s ∈ l.sources, ∃ t ∈ j.sources, SourceWidened s t) ∧
    (∀ p ∈ l.parents, ∃ q ∈ j.parents, q.key = p.key)

def JoinCertificateSound : Prop :=
  ∀ (g : Context) (w : World) (i : JoinInput) (c : JoinCertificate),
    validateJoin g i c = true →
    ∀ s, (Represents g w i.left s ∨ Represents g w i.right s) →
      Represents g w c.candidate s

def ParentExemptionSound : Prop :=
  ∀ (g : Context) (w : World) (a : AState) (s : Sigma),
    Represents g w a s →
    ∀ r ∈ s.refs, ∀ l ∈ a.loans, l.holder = r.holder →
    ∀ p ∈ l.parents, ∀ source,
    covers p source = true →
    ∀ cell, ActualCell w r cell → Denote w source cell →
    ∀ b ∈ s.blockers, MatchesKey p.key b →
      Ancestor s.borrowEdges r.token b.token

def IncomingRestrictionsPreserved : Prop :=
  ∀ (g : Context) (w : World) (i : JoinInput) (c : JoinCertificate),
    validateJoin g i c = true →
    (i.left.reachable = true → RestrictionsLE i.left c.candidate) ∧
    (i.right.reachable = true → RestrictionsLE i.right c.candidate) ∧
    (∀ s, (Represents g w i.left s ∨ Represents g w i.right s) →
      ∀ r ∈ s.refs, ∀ b ∈ s.blockers, Needed s r b →
        ∃ l ∈ c.candidate.loans, l.holder = r.holder ∧
          ∃ p ∈ l.parents, MatchesKey p.key b ∧
            RestrictionCovers w c.candidate p.key b)

/-- Permission safety of one abstract parent for one concrete reference: every
    permitted actual cell implies ancestry to every matching concrete blocker. -/
def SafeFor (w : World) (s : Sigma) (r : ConcreteRef) (p : Parent) : Prop :=
  ∀ c, ActualCell w r c → PermitCell w p c →
    ∀ b ∈ s.blockers, MatchesKey p.key b → Ancestor s.borrowEdges r.token b.token

def OptionalKey (k : ParentKey) (value : Option Parent) : Prop :=
  ∀ p, value = some p → p.key = k

end Vva.AncestryJoin
