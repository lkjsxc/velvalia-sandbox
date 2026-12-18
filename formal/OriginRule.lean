import AncestryGhost

/-!
# The proposed root rule for `resolve_origin`, decided in a model

A model of the rule, not of the production function. It reuses the unlanded,
audited Slice 1 ancestry model unchanged: `Place`, `SourceBound`, `Parent`,
`Loan`, `AState`, `covers`, `along`, `joinParents` from `AncestryJoin` and
`Cell` from `AncestryGhost`. Places are literal field paths of local roots; an
index is written as a field. Kernel line numbers are `src/check/kernel.vva` at
a6f34d86. Nothing in this file is a trusted declaration.
-/

namespace Vva.OriginRule
open Vva.AncestryJoin

/-! ## The walk (kernel 909-996), with and without the rule -/

/-- `inherit_parent` (kernel 446-461). -/
def mergeParent (q p : Parent) : Parent :=
  let only :=
    if !q.definite || (p.definite && p.only.isEmpty) then p.only
    else if p.definite && !q.only.isEmpty then extendBounds q.only p.only
    else q.only
  { q with definite := q.definite || p.definite, only := only }

def inheritParent : List Parent → Parent → List Parent
  | [], p => [p]
  | q :: qs, p =>
      if eqb q.key p.key then mergeParent q p :: qs else q :: inheritParent qs p

def linkTo (h : Place) : Parent :=
  { key := { holder := h, retired := none }, definite := true, only := [] }

def exactB (p : Place) : SourceBound := { origin := p, exact := true }

def project (b : SourceBound) (rest : FieldPath) : SourceBound :=
  if b.exact then
    { b with origin := { b.origin with fields := b.origin.fields ++ rest } }
  else b

structure Leaf where
  source : SourceBound
  links : List Parent
  deriving DecidableEq, Repr

/-- The stored loan's own parents, specialised to one of its sources. -/
def carry (l : Loan) (b : SourceBound) (start : List Parent) : List Parent :=
  l.parents.foldl (fun acc p => inheritParent acc (along p b)) start

def collect {α β : Type} (f : α → Option (List β)) : List α → Option (List β)
  | [] => some []
  | x :: xs =>
      match f x, collect f xs with
      | some ys, some zs => some (ys ++ zs)
      | _, _ => none

/-- Condition 2 of the rule: the holder's stored loan is shared. Condition 1
    (the borrow itself is shared) is applied by `borrow`. Condition 3 (a
    copying read of the holder is accepted) is `copyLoan` below. -/
def applies (rule : Bool) (l : Loan) : Bool := rule && !l.mutable

/-- A borrowed place is a holder followed by the field suffix after each
    dereference. Each step consumes one dereference, so the recursion is
    structural and needs no cycle guard in this fragment. `none` means a
    dereferenced holder has no loan, which the fragment does not model. -/
def walk (a : AState) (rule : Bool) :
    List Parent → SourceBound → List FieldPath → Option (List Leaf)
  | visited, src, [] => some [{ source := src, links := visited }]
  | visited, src, rest :: more =>
      if !src.exact then some [{ source := src, links := visited }]
      else
        match findLoan a.loans src.origin with
        | none => none
        | some l =>
            let start :=
              if applies rule l then [] else inheritParent visited (linkTo l.holder)
            collect (fun b => walk a rule (carry l b start) (project b rest) more)
              l.sources.reverse

def joinLeaves (leaves : List Leaf) : List SourceBound × List Parent :=
  leaves.foldl (fun acc leaf =>
    if acc.1.isEmpty then ([leaf.source], leaf.links)
    else (acc.1 ++ [leaf.source], joinParents acc.2 acc.1 leaf.links [leaf.source]))
    ([], [])

def row (dst : Place) (mutable : Bool) (leaves : List Leaf) : Loan :=
  let joined := joinLeaves leaves
  { holder := dst, sources := normalizeSources joined.1, mutable := mutable,
    parents := joined.2 }

/-- The loan a `borrow` instruction records (kernel 3599-3609). -/
def borrow (a : AState) (rule : Bool) (dst : Place) (mutable : Bool)
    (holder : Place) (path : List FieldPath) : Option Loan :=
  (walk a (rule && !mutable) [] (exactB holder) path).map (row dst mutable)

/-! ## One step, in general -/

theorem today_step {a : AState} {l : Loan} (v : List Parent) (src : SourceBound)
    (rest : FieldPath) (more : List FieldPath) (hx : src.exact = true)
    (hl : findLoan a.loans src.origin = some l) :
    walk a false v src (rest :: more) =
      collect (fun b => walk a false
        (carry l b (inheritParent v (linkTo l.holder))) (project b rest) more)
        l.sources.reverse := by
  simp [walk, hx, hl, applies]

/-- Through a shared stored reference the rule starts again from nothing. -/
theorem rule_step_shared {a : AState} {l : Loan} (v : List Parent)
    (src : SourceBound) (rest : FieldPath) (more : List FieldPath)
    (hx : src.exact = true) (hl : findLoan a.loans src.origin = some l)
    (hs : l.mutable = false) :
    walk a true v src (rest :: more) =
      collect (fun b => walk a true (carry l b []) (project b rest) more)
        l.sources.reverse := by
  simp [walk, hx, hl, applies, hs]

/-- Every link gathered before a shared stored reference is discarded. -/
theorem rule_forgets_path {a : AState} {l : Loan} (v w : List Parent)
    (src : SourceBound) (rest : FieldPath) (more : List FieldPath)
    (hx : src.exact = true) (hl : findLoan a.loans src.origin = some l)
    (hs : l.mutable = false) :
    walk a true v src (rest :: more) = walk a true w src (rest :: more) := by
  rw [rule_step_shared v src rest more hx hl hs, rule_step_shared w src rest more hx hl hs]

/-- Through an exclusive stored reference the rule changes nothing at that
    step: the link to the holder and the path before it are kept. -/
theorem rule_step_exclusive {a : AState} {l : Loan} (v : List Parent)
    (src : SourceBound) (rest : FieldPath) (more : List FieldPath)
    (hx : src.exact = true) (hl : findLoan a.loans src.origin = some l)
    (hm : l.mutable = true) :
    walk a true v src (rest :: more) =
      collect (fun b => walk a true
        (carry l b (inheritParent v (linkTo l.holder))) (project b rest) more)
        l.sources.reverse := by
  simp [walk, hx, hl, applies, hm]

/-- The copy form: a temporary that holds a copy of the stored loan seeds the
    same continuation with exactly one link, the link to the temporary. -/
theorem copy_step {a : AState} {l : Loan} (t : Place) (rest : FieldPath)
    (more : List FieldPath)
    (hl : findLoan a.loans t = some { l with holder := t }) :
    walk a false [] (exactB t) (rest :: more) =
      collect (fun b => walk a false (carry l b [linkTo t]) (project b rest) more)
        l.sources.reverse := by
  simp [walk, exactB, hl, applies, carry, inheritParent]

/-! ## The copy form exists only for a shared reference -/

/-- Kernel 1387-1390 copies a stored loan with its own parents. A `&mut`
    is not copyable, so condition 3 fails there. -/
def copyLoan (a : AState) (h t : Place) : Option Loan :=
  match findLoan a.loans h with
  | none => none
  | some l => if l.mutable then none else some { l with holder := t }

theorem no_copy_form_for_exclusive {a : AState} {l : Loan} (h t : Place)
    (hl : findLoan a.loans h = some l) (hm : l.mutable = true) :
    copyLoan a h t = none := by
  simp [copyLoan, hl, hm]

def dropLink (t : Place) (l : Loan) : Loan :=
  { l with parents := l.parents.filter (fun p => !(eqb p.key (linkTo t).key)) }

/-! ## What a link does afterwards (kernel 538-545, 706-726, 1705-1723) -/

def sourcesOverlap (xs ys : List SourceBound) : Bool :=
  xs.any (fun x => overlapsAny x ys)

def excused (parents : List Parent) (holder : Place) (s : SourceBound) : Bool :=
  parents.any (fun p => eqb p.key (linkTo holder).key && covers p s)

/-- `loan_use`: a use of `x` beside the exclusive loan `other` is refused
    unless a proven live link to `other` excuses every source. -/
def useRefused (x other : Loan) : Bool :=
  other.mutable && sourcesOverlap other.sources x.sources &&
    x.sources.any (fun s => !(excused x.parents other.holder s))

/-- `remove_place`: when `old` ends, a child keeps its whole footprint as a
    retired link if `old` was exclusive or overlaps the child, else drops it. -/
def retiredKey (old : Loan) (pc : Nat) : ParentKey :=
  { holder := old.holder,
    retired := some { instruction := pc, sources := old.sources, mutable := old.mutable } }

def retireLink (old : Loan) (pc : Nat) (p : Parent) : Parent :=
  if eqb p.key (linkTo old.holder).key then { p with key := retiredKey old pc } else p

def endLink (old : Loan) (pc : Nat) (child : Loan) : Loan :=
  if old.mutable || sourcesOverlap old.sources child.sources then
    { child with parents := child.parents.map (retireLink old pc) }
  else dropLink old.holder child

/-- `conflicts` for a write by a place with no links of its own. -/
def writeRefused (x : Loan) (target : SourceBound) : Bool :=
  overlapsAny target x.sources ||
    x.parents.any (fun p =>
      match p.key.retired with
      | none => false
      | some old => overlapsAny target old.sources)

/-! ## The quoted borrows

Locals are numbered as in the emitted IR of `gap-copy.vva` (`v` 7, `it` 11,
`s` 13, the copy `items` 17, the item 19) and `sibling-direct-quiet.vva` (`p` 3, the
first borrow 4, `h` 6, the item 7). `gap-direct` and `stored-mut` are refused,
so their states are written from source with the same numbers. -/

def pl (localId : Nat) (fields : FieldPath) : Place := { localId := localId, fields := fields }

def shared (holder source : Place) : Loan :=
  { holder := holder, sources := [exactB source], mutable := false, parents := [] }

def state (loans : List Loan) : AState :=
  { reachable := true, loans := loans, active := loans.map Loan.holder,
    absentReferences := [] }

/-- `it.items` holds a shared slice of `v`; `s` is `&mut it`. -/
def gapState : AState :=
  state [shared (pl 11 [0]) (pl 7 []), { shared (pl 13 []) (pl 11 []) with mutable := true }]

/-- `let items = s.items`: the same state with the copied loan in local 17. -/
def gapCopied : AState :=
  state (gapState.loans ++ [shared (pl 17 []) (pl 7 [])])

def item (links : List Parent) : Loan :=
  { holder := pl 19 [], sources := [exactB (pl 7 [0])], mutable := false, parents := links }

/-- Today `&s.items[0]` is linked to `s` and to the storage of `it.items`. -/
theorem gap_direct_today :
    borrow gapState false (pl 19 []) false (pl 13 []) [[0], [0]] =
      some (item [linkTo (pl 13 []), linkTo (pl 11 [0])]) := by decide

theorem gap_copy_today :
    copyLoan gapState (pl 11 [0]) (pl 17 []) = some (shared (pl 17 []) (pl 7 [])) ∧
    borrow gapCopied false (pl 19 []) false (pl 17 []) [[0]] =
      some (item [linkTo (pl 17 [])]) := by decide

/-- The rule on the direct form is the copy form without the temporary. -/
theorem gap_rule_is_copy_form :
    borrow gapState true (pl 19 []) false (pl 13 []) [[0], [0]] = some (item []) ∧
    (borrow gapCopied false (pl 19 []) false (pl 17 []) [[0]]).map (dropLink (pl 17 [])) =
      some (item []) := by decide

/-- Condition 1: an exclusive borrow of the same place is resolved as today. -/
theorem gap_rule_spares_exclusive_borrow :
    borrow gapState true (pl 19 []) true (pl 13 []) [[0], [0]] =
      borrow gapState false (pl 19 []) true (pl 13 []) [[0], [0]] := by decide

/-- `stored-mut`: `m.items` (local 11 field 0) holds an exclusive slice. -/
def mutState : AState :=
  state [{ shared (pl 11 [0]) (pl 7 []) with mutable := true }]

def mutHolder : Loan := { shared (pl 11 [0]) (pl 7 []) with mutable := true }

/-- Condition 2: the rule leaves a borrow through `&mut` as it is today, and
    no copy form exists to reduce it to. -/
theorem stored_mut_rule_keeps_link :
    borrow mutState true (pl 19 []) false (pl 11 [0]) [[0]] =
      some (item [linkTo (pl 11 [0])]) ∧
    borrow mutState false (pl 19 []) false (pl 11 [0]) [[0]] =
      some (item [linkTo (pl 11 [0])]) ∧
    copyLoan mutState (pl 11 [0]) (pl 17 []) = none := by decide

/-- Applying the rule to the exclusive holder anyway yields the unlinked item.
    The link was its only exemption, so its first use beside its own lender is
    refused, while the item the checker records today is admitted. -/
theorem exclusive_holder_refuted :
    useRefused (item []) mutHolder = true ∧
    useRefused (item [linkTo (pl 11 [0])]) mutHolder = false := by decide

/-- `sibling-*`: `h.r` (local 6 field 0) holds `&p`; the item is `&h.r.a`. -/
def siblingState : AState := state [shared (pl 6 [0]) (pl 3 [])]

def siblingItem (links : List Parent) : Loan :=
  { holder := pl 7 [], sources := [exactB (pl 3 [0])], mutable := false, parents := links }

theorem sibling_rows :
    borrow siblingState false (pl 7 []) false (pl 6 [0]) [[0]] =
      some (siblingItem [linkTo (pl 6 [0])]) ∧
    borrow siblingState true (pl 7 []) false (pl 6 [0]) [[0]] = some (siblingItem []) := by
  decide

/-- The dropped link is not vacuous. When the holder ends, today's item keeps
    the whole of `p` as a retired footprint and a write to `p.b` is refused.
    The rule's item is bounded by `p.a` alone and the same write is admitted. -/
theorem dropped_link_not_vacuous :
    writeRefused
      (endLink (shared (pl 6 [0]) (pl 3 [])) 9 (siblingItem [linkTo (pl 6 [0])]))
      (exactB (pl 3 [1])) = true ∧
    writeRefused (endLink (shared (pl 6 [0]) (pl 3 [])) 9 (siblingItem []))
      (exactB (pl 3 [1])) = false ∧
    writeRefused (siblingItem []) (exactB (pl 3 [0])) = true := by decide

/-! ## A store: why the shared case is sound and the exclusive case is not -/

inductive Val where
  | int (n : Int)
  | ref (target : Cell) (mutable : Bool)
  deriving DecidableEq, Repr

abbrev Store := Cell → Val

def ext (c : Cell) (rest : FieldPath) : Cell := { c with fields := c.fields ++ rest }

/-- Address of `holder.*rest₀.*rest₁…` in a store. -/
def addr (m : Store) : Cell → List FieldPath → Option Cell
  | c, [] => some c
  | c, rest :: more =>
      match m c with
      | .ref target _ => addr m (ext target rest) more
      | .int _ => none

def update (m : Store) (c : Cell) (v : Val) : Store :=
  fun d => if d = c then v else m d

/-- The borrow through a holder and the borrow through a copy of its
    reference name the same cell. -/
theorem copy_form_address (m : Store) (h t target : Cell) (mh mt : Bool)
    (rest : FieldPath) (more : List FieldPath)
    (hh : m h = .ref target mh) (ht : m t = .ref target mt) :
    addr m h (rest :: more) = addr m t (rest :: more) := by
  simp [addr, hh, ht]

/-- After the borrow the item does not depend on the holder's storage. -/
theorem item_survives_holder_write (m : Store) (h x : Cell) (v : Val)
    (hx : h ≠ x) : update m h v x = m x := by
  have : x ≠ h := fun e => hx e.symm
  simp [update, this]

/-- A write through a reference needs the reference to be exclusive. -/
def writeThrough (m : Store) (h : Cell) (rest : FieldPath) (v : Val) : Option Store :=
  match m h with
  | .ref target true => some (update m (ext target rest) v)
  | _ => none

/-- A shared holder gives nobody a write to the item. -/
theorem shared_holder_cannot_write (m : Store) (h target : Cell)
    (rest : FieldPath) (v : Val) (hh : m h = .ref target false) :
    writeThrough m h rest v = none := by
  simp [writeThrough, hh]

/-- An exclusive holder does: the write it is entitled to lands on the item.
    An item that is not tied to that holder would observe it. -/
theorem exclusive_holder_writes_item (m : Store) (h target : Cell)
    (rest : FieldPath) (v : Val) (hh : m h = .ref target true) :
    ∃ x m', addr m h [rest] = some x ∧ writeThrough m h rest v = some m' ∧ m' x = v := by
  refine ⟨ext target rest, update m (ext target rest) v, ?_, ?_, ?_⟩
  · simp [addr, hh]
  · simp [writeThrough, hh]
  · simp [update]

/-! ## Termination once links are discarded -/

/-- Loan sources that contain a dereference let the walk return to a holder.
    `next` is the holder reached through a holder's source; `guard` consults a
    visited set that the rule does not clear. `none` is exhausted fuel. -/
def chase (next : Nat → Option Nat) (guard : Bool) :
    Nat → List Nat → Nat → Option Nat
  | 0, _, _ => none
  | fuel + 1, visited, h =>
      if guard && visited.contains h then some h
      else
        match next h with
        | none => some h
        | some h' => chase next guard fuel (h :: visited) h'

def twoCycle : Nat → Option Nat
  | 0 => some 1
  | 1 => some 0
  | _ => none

/-- Without a visited set no amount of fuel ends the walk on a cycle. -/
theorem unguarded_cycle_never_ends (fuel : Nat) :
    ∀ (visited : List Nat) (h : Nat), h = 0 ∨ h = 1 →
      chase twoCycle false fuel visited h = none := by
  induction fuel with
  | zero => intro visited h _; rfl
  | succ n ih =>
      intro visited h hh
      cases hh with
      | inl h0 => subst h0; simp [chase, twoCycle, ih]
      | inr h1 => subst h1; simp [chase, twoCycle, ih]

theorem guarded_cycle_ends : chase twoCycle true 3 [] 0 = some 0 := by decide

end Vva.OriginRule
