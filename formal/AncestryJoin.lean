import Std

/-!
# Ancestry join: normalized finite model and executable validator

Slice 1 of the Velvalia ancestry-join proof. These definitions transcribe the
supported fragment of the production join (`src/check/kernel.vva`, pinned at
d1d80ee6): literal struct-field paths of local roots, no partitions, no scoped
effects, no enum activity, no loops or calls. The validator recomputes the
whole normalized candidate. Nothing in this file is a trusted declaration.
-/

namespace Vva.AncestryJoin

abbrev FieldPath := List Nat

def eqb {α : Type} [DecidableEq α] (a b : α) : Bool :=
  decide (a = b)

structure Place where
  localId : Nat
  fields : FieldPath
  deriving DecidableEq, Repr

structure SourceBound where
  origin : Place
  exact : Bool
  deriving DecidableEq, Repr

structure RetiredLoan where
  instruction : Nat
  sources : List SourceBound
  mutable : Bool
  deriving DecidableEq, Repr

structure ParentKey where
  holder : Place
  retired : Option RetiredLoan
  deriving DecidableEq, Repr

structure Parent where
  key : ParentKey
  definite : Bool
  only : List SourceBound
  deriving DecidableEq, Repr

structure Loan where
  holder : Place
  sources : List SourceBound
  mutable : Bool
  parents : List Parent
  deriving DecidableEq, Repr

structure AState where
  reachable : Bool
  loans : List Loan
  active : List Place
  absentReferences : List Place
  deriving DecidableEq, Repr

structure HolderDecl where
  holder : Place
  mutable : Bool
  deriving DecidableEq, Repr

structure Context where
  holders : List HolderDecl
  origins : List Place
  deriving DecidableEq, Repr

structure JoinSite where
  functionIndex : Nat
  instructionIndex : Nat
  leftEdge : Nat
  rightEdge : Nat
  deriving DecidableEq, Repr

structure JoinInput where
  site : JoinSite
  left : AState
  right : AState
  deriving DecidableEq, Repr

structure JoinCertificate where
  site : JoinSite
  candidate : AState
  deriving DecidableEq, Repr

/-! ## Prefix, overlap, sorting and source normalization -/

def prefixB : FieldPath → FieldPath → Bool
  | [], _ => true
  | _ :: _, [] => false
  | a :: as, b :: bs => eqb a b && prefixB as bs

def pathLE : FieldPath → FieldPath → Bool
  | [], _ => true
  | _ :: _, [] => false
  | a :: as, b :: bs =>
      if a < b then true else if b < a then false else pathLE as bs

def placeLE (a b : Place) : Bool :=
  if a.localId < b.localId then true
  else if b.localId < a.localId then false
  else pathLE a.fields b.fields

def sourceLE (a b : SourceBound) : Bool :=
  if eqb a.origin b.origin then (!a.exact || b.exact)
  else placeLE a.origin b.origin

def insertBy {α : Type} (le : α → α → Bool) (a : α) : List α → List α
  | [] => [a]
  | b :: bs =>
      if le a b then a :: b :: bs else b :: insertBy le a bs

def sortBy {α : Type} (le : α → α → Bool) : List α → List α
  | [] => []
  | a :: as => insertBy le a (sortBy le as)

def distinctB {α : Type} [DecidableEq α] : List α → Bool
  | [] => true
  | a :: as => !(as.any (eqb a)) && distinctB as

def uniq {α : Type} [DecidableEq α] (xs : List α) : List α :=
  xs.foldl (fun acc x =>
    if acc.any (eqb x) then acc else acc ++ [x]) []

def extendBounds (xs ys : List SourceBound) : List SourceBound :=
  uniq (sortBy sourceLE (xs ++ ys))

def normalizeSources (xs : List SourceBound) : List SourceBound :=
  (sortBy sourceLE xs).foldl (fun acc x =>
    if acc.any (fun y => eqb y.origin x.origin) then acc
    else acc ++ [x]) []

def normalizePlaces (xs : List Place) : List Place :=
  uniq (sortBy placeLE xs)

def containsOrigin (bound source : SourceBound) : Bool :=
  eqb bound.origin.localId source.origin.localId &&
    prefixB bound.origin.fields source.origin.fields

def overlapsB (a b : SourceBound) : Bool :=
  eqb a.origin.localId b.origin.localId &&
    (prefixB a.origin.fields b.origin.fields ||
     prefixB b.origin.fields a.origin.fields)

def overlapsAny (a : SourceBound) (bs : List SourceBound) : Bool :=
  bs.any (overlapsB a)

/-! ## Parent operations (production shortcut and padding order preserved) -/

def covers (p : Parent) (s : SourceBound) : Bool :=
  p.definite && (p.only.isEmpty || p.only.any (fun b => containsOrigin b s))

def along (p : Parent) (s : SourceBound) : Parent :=
  { p with definite := covers p s, only := [] }

def findParent (ps : List Parent) (k : ParentKey) : Option Parent :=
  ps.find? (fun p => eqb p.key k)

def supported (p : Option Parent) (s : SourceBound) : Bool :=
  match p with
  | none => false
  | some p => covers p s

def splitProven (p : Option Parent) (ss : List SourceBound) :
    List SourceBound × List SourceBound :=
  (ss.filter (supported p), ss.filter (fun s => !(supported p s)))

def exclusiveBounds (bs other : List SourceBound) : List SourceBound :=
  bs.filter (fun b => !(overlapsAny b other))

def joinParentCore (link : Parent) (left : Option Parent)
    (sources : List SourceBound) (right : Option Parent)
    (others : List SourceBound) : Parent :=
  let (proven, unproven) := splitProven left sources
  let (otherProven, otherUnproven) := splitProven right others
  if unproven.isEmpty && otherUnproven.isEmpty then
    { link with definite := true, only := [] }
  else
    let only := extendBounds
      (exclusiveBounds proven otherUnproven)
      (exclusiveBounds otherProven unproven)
    { link with definite := !only.isEmpty, only := only }

def joinParent (link : Parent) (left : Option Parent)
    (sources : List SourceBound) (right : Option Parent)
    (others : List SourceBound) : Parent :=
  match left, right with
  | some l, some r =>
      if eqb l r && eqb sources others then l
      else joinParentCore link left sources right others
  | _, _ => joinParentCore link left sources right others

def joinParents (left : List Parent) (sources : List SourceBound)
    (right : List Parent) (others : List SourceBound) : List Parent :=
  left.map (fun p =>
    joinParent p (some p) sources (findParent right p.key) others) ++
  (right.filter (fun p => (findParent left p.key).isNone)).map
    (fun p => joinParent p none sources (some p) others)

def vacuousParents (parents other : List Parent)
    (active : List Place) : List Parent :=
  other.foldl (fun acc p =>
    if p.key.retired.isNone &&
       !(active.any (eqb p.key.holder)) &&
       (findParent acc p.key).isNone then
      acc ++ [{ p with definite := true, only := [] }]
    else acc) parents

def joinLoan (left right : Loan) (activeLeft activeRight : List Place) : Loan :=
  let rightParents := vacuousParents right.parents left.parents activeRight
  let leftParents := vacuousParents left.parents right.parents activeLeft
  { left with
    sources := normalizeSources (left.sources ++ right.sources)
    parents := joinParents leftParents left.sources rightParents right.sources }

/-! ## State merge and shape validator -/

def findLoan (ls : List Loan) (h : Place) : Option Loan :=
  ls.find? (fun l => eqb l.holder h)

def putLoan (ls : List Loan) (l : Loan) : List Loan :=
  sortBy (fun a b => placeLE a.holder b.holder)
    ((ls.filter (fun old => !(eqb old.holder l.holder))) ++ [l])

def joinState (left right : AState) : AState :=
  if !left.reachable then right
  else if !right.reachable then left
  else
    let loans := right.loans.foldl (fun acc r =>
      let joined := match findLoan acc r.holder with
        | none => { r with sources := normalizeSources (r.sources ++ r.sources) }
        | some l => joinLoan l r left.active right.active
      putLoan acc joined) left.loans
    { reachable := true
      loans := loans
      active := loans.map Loan.holder
      absentReferences := normalizePlaces
        (left.absentReferences ++ right.absentReferences) }

def hasHolder (g : Context) (h : Place) : Bool :=
  g.holders.any (fun d => eqb d.holder h)

def boundOK (g : Context) (s : SourceBound) : Bool :=
  g.origins.any (eqb s.origin)

def keyOK (g : Context) (k : ParentKey) : Bool :=
  hasHolder g k.holder &&
    match k.retired with
    | none => true
    | some old => !old.sources.isEmpty && old.sources.all (boundOK g)

def parentOK (g : Context) (p : Parent) : Bool :=
  keyOK g p.key && p.only.all (boundOK g)

def loanOK (g : Context) (l : Loan) : Bool :=
  g.holders.any (fun d => eqb d.holder l.holder && eqb d.mutable l.mutable) &&
  !l.sources.isEmpty && l.sources.all (boundOK g) &&
  distinctB (l.parents.map Parent.key) && l.parents.all (parentOK g)

def stateOK (g : Context) (a : AState) : Bool :=
  distinctB (g.holders.map HolderDecl.holder) &&
  distinctB (a.loans.map Loan.holder) && a.loans.all (loanOK g) &&
  eqb a.active (a.loans.map Loan.holder) &&
  a.absentReferences.all (hasHolder g) && distinctB a.absentReferences

def compatible (a b : AState) : Bool :=
  a.loans.all (fun l => match findLoan b.loans l.holder with
    | none => true
    | some r => eqb l.mutable r.mutable)

def validateJoin (g : Context) (input : JoinInput)
    (cert : JoinCertificate) : Bool :=
  eqb input.site cert.site &&
  stateOK g input.left && stateOK g input.right &&
  compatible input.left input.right &&
  stateOK g cert.candidate &&
  eqb cert.candidate (joinState input.left input.right)

end Vva.AncestryJoin
