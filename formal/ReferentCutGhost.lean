import ReferentCut

/-!
# Ghost memory for the cut of a stored shared reference

Logical cells, a memory that says which cells hold a reference, and the
meaning of a name in that memory. None of these objects is computed from the
checker Booleans in `ReferentCut`. The three facts of the soundness argument
(`docs/ir.md`) are stated here about memory:

1. `Lent`: the caller lent the storage while the stored loan was live, so no
   name through a stored shared reference denotes a cell of the storage.
2. `Stable`: a callee cannot make a stored reference point elsewhere, so every
   name means what it meant at entry.
3. `Touches`: an access that reads a stored reference reads the cell that
   holds it.

`Unique` is not one of the three. It is what prefix overlap rested on before
the cut: exclusive storage is a tree, so each of its cells has one name.

Links add a fourth independent object: `Ancestry`, which loans a reference
was derived from. `LinkSound` is the invariant the excuse rule needs: a link
that can excuse and is proven for the cell a holder points to names a loan
the holder descends from. `LoanSound` is the same invariant for a loan with
any number of sources, as a join leaves it.

A `Holder` has the sources of its loan and the one among them that the
reference came by. `Names` and `LinkSound` speak of that one source and the
cell; the walk and the test read them all.

The history moves with the program, not with the checker. `borrowedHistory`
is what a borrow through a holder adds and `endedHistory` what the end of a
holder renames; neither reads a link. `joinedHistory` is the history on one
path into a join: a holder that holds no reference on that path has no loan
there to descend from.

A `Ledger` lists the references a run holds, each with its loan, and the
loans that hold no reference, which a join leaves a holder that had a loan
on the other path only. It also lists the holders the kernel has as live
and as possibly live. `Recorded` are the loan states the kernel reaches
from the loans of the parameters by a borrow, the end of a holder and a
join of two paths. Its borrow step asks what the kernel asks: the holder
the place goes through is live, and the destination is not possibly live.

A join asks a run of the path the run came by alone. Of the other path it
asks `Static`: a statement about the loans the kernel has there and the
locals it has as possibly live, with no world, no memory and no cell. The
kernel merges that state whether or not this memory could run that path.
-/

namespace Vva.ReferentCut

structure Cell where
  allocation : Nat
  fields : List Nat
  deriving DecidableEq, Repr

/-- What a cell holds. The payload of plain data plays no part in aliasing. -/
inductive Val where
  | data
  | ref (target : Cell) (shared : Bool)
  deriving DecidableEq, Repr

abbrev Mem := Cell → Val

def Cell.ext (c : Cell) (index : Nat) : Cell :=
  { c with fields := c.fields ++ [index] }

/-- The cell a path leads to. A dereference reads the reference in the
    current cell; its kind must be the kind the path was typed with. -/
def addr (m : Mem) : Cell → Path → Option Cell
  | c, [] => some c
  | c, Proj.field index :: rest => addr m (c.ext index) rest
  | c, Proj.deref shared :: rest =>
      match m c with
      | Val.ref target kind => if kind = shared then addr m target rest else none
      | Val.data => none

def update (m : Mem) (c : Cell) (v : Val) : Mem :=
  fun d => if d = c then v else m d

/-- A path that crosses no shared dereference: it stays in the storage. -/
def Owned (p : Path) : Prop := Proj.deref true ∉ p

instance (p : Path) : Decidable (Owned p) :=
  inferInstanceAs (Decidable (Proj.deref true ∉ p))

/-- Where the storage of each parameter root begins. Every root of the model
    is storage the caller lent exclusively or moved in. -/
structure World where
  base : Nat → Cell

/-- The cell a name denotes. -/
def den (w : World) (m : Mem) (root : Nat) (p : Path) : Option Cell :=
  addr m (w.base root) p

/-- Exclusive storage is a tree: a cell of the storage has one owned name. -/
def Unique (w : World) (m : Mem) : Prop :=
  ∀ (r₁ r₂ : Nat) (p q : Path) (c : Cell), Owned p → Owned q →
    den w m r₁ p = some c → den w m r₂ q = some c → r₁ = r₂ ∧ p = q

/-- Fact 1. A name through a shared reference stored in the storage denotes
    no cell of the storage: the referent, and whatever is reached from it,
    lies outside. -/
def Lent (w : World) (m : Mem) : Prop :=
  ∀ (r₁ r₂ : Nat) (s t x : Path) (c : Cell), Owned s → Owned x →
    den w m r₁ (s ++ Proj.deref true :: t) = some c → den w m r₂ x ≠ some c

/-- Fact 2. Every name means what it meant at entry. -/
def Stable (w : World) (entry now : Mem) : Prop :=
  ∀ (root : Nat) (p : Path), den w now root p = den w entry root p

/-- The first shared dereference of a path, counted from one; zero if none. -/
def cutOf : Path → Nat
  | [] => 0
  | p :: rest =>
      if p = Proj.deref true then 1
      else
        match cutOf rest with
        | 0 => 0
        | k + 1 => k + 2

/-- The cut of a source is the first shared dereference on its path. -/
def WellCut (s : SourceBound) : Prop := s.cut = cutOf s.path

instance (s : SourceBound) : Decidable (WellCut s) :=
  inferInstanceAs (Decidable (s.cut = cutOf s.path))

/-- A local that holds a reference: its place, the sources and the links
    the checker recorded for its loan, the cell it points to, and the source
    the reference came by. One path leaves the loan that source alone. A
    join leaves it the sources the holder has on every path; the run took
    one of them, and `source` is the source of that path. -/
structure Holder where
  id : Nat
  source : SourceBound
  links : List Parent
  cell : Cell
  sources : List SourceBound := [source]
  deriving DecidableEq, Repr

/-- The loan has the source the reference came by, and the cut of each of
    its sources is the first shared dereference. -/
structure Holder.Sourced (h : Holder) : Prop where
  held : h.source ∈ h.sources
  cuts : ∀ s ∈ h.sources, WellCut s

/-- The loan the checker holds for a holder. -/
def Holder.loan (h : Holder) (mutable : Bool) : Loan :=
  { holder := h.id, sources := h.sources, mutable := mutable, parents := h.links }

/-- The place `h.* ++ rest` as `resolve_place` names it. -/
def Holder.place (h : Holder) (rest : Path) : Resolved :=
  resolvePlace h.id h.sources h.links rest

/-- The holder a join leaves: the sources and the links of the loan `merge`
    records, and the reference the run brought. -/
def Holder.joined (h : Holder) (loan : Loan) : Holder :=
  { h with sources := loan.sources, links := loan.parents }

/-- The source the reference came by named, in memory `m`, the cell the
    holder points to. -/
def Names (w : World) (m : Mem) (h : Holder) : Prop :=
  den w m h.source.root h.source.path = some h.cell

/-- Fact 3, as memory has it. The access to `holder.* ++ rest` touches the
    cell of every reference it dereferences on the way, the cell it ends at
    and every cell reached from there. -/
def Touches (m : Mem) (h : Holder) (rest : Path) (d : Cell) : Prop :=
  (∃ (a : Path) (kind : Bool) (b : Path),
      rest = a ++ Proj.deref kind :: b ∧ addr m h.cell a = some d) ∨
    (∃ e : Path, addr m h.cell (rest ++ e) = some d)

/-- The cells an exclusive loan covers: the storage of its referent. -/
def Covers (m : Mem) (g : Holder) (d : Cell) : Prop :=
  ∃ e : Path, Owned e ∧ addr m g.cell e = some d

/-- The cells a loan may read: everything reached from its referent. -/
def Reads (m : Mem) (g : Holder) (d : Cell) : Prop :=
  ∃ e : Path, addr m g.cell e = some d

/-- The cells a write, a move or an exclusive borrow of `holder.* ++ rest`
    may change: the storage of the place. -/
def Writes (m : Mem) (h : Holder) (rest : Path) (d : Cell) : Prop :=
  ∃ e : Path, Owned e ∧ addr m h.cell (rest ++ e) = some d

/-- The cells a source bound stands for. A storage name stands for the
    storage it names and stops at a stored shared reference; a referent name
    stands for everything reached from the referent. -/
def Denotes (w : World) (m : Mem) (s : SourceBound) (c : Cell) : Prop :=
  ∃ e : Path, (s.cut = 0 → Owned e) ∧ den w m s.root (s.path ++ e) = some c

/-- A link is proven for a cell: it is definite, and it is proven for every
    source of its carrier or one of the bounds it is proven for stands for
    the cell. -/
def Permits (w : World) (m : Mem) (p : Parent) (c : Cell) : Prop :=
  p.definite = true ∧ (p.only = [] ∨ ∃ bound ∈ p.only, Denotes w m bound c)

/-- Which loans the reference in a holder was derived from. A loan is named
    as a link names it: by its holder, and for an ended loan by what it
    retired with. This is history, supplied apart from the checker. -/
abbrev Ancestry := Nat → Nat → Option RetiredLoan → Prop

/-- A link that can excuse: a live link, or a retired link that names an
    ended loan. The footprint a shared borrow keeps of a reference it copied
    has no instruction and names no loan: two borrows may share the name
    (`RetiredLoan`), and `conflicts_at` never takes it as an excuse. -/
def Parent.excuses (p : Parent) : Bool :=
  match p.retired with
  | none => true
  | some old => old.instruction.isSome

/-- The link invariant. The reference in a holder descends from its own loan,
    and from every loan that a link of its loan names, where the link can
    excuse and is proven for the cell the holder points to. It is asked of a
    holder that points into storage: an access through a holder that points
    into a referent touches no cell of the storage, whatever its links say. -/
structure LinkSound (w : World) (m : Mem) (anc : Ancestry) (h : Holder) : Prop where
  self : anc h.id h.id none
  proven : ∀ p ∈ h.links, p.excuses = true → Owned h.source.path → Permits w m p h.cell →
    anc h.id p.holder p.retired

/-- The link invariant of a loan with any number of sources, as a join
    leaves it, for the cell of the storage that the reference in its holder
    points to. For the loan of a `Holder` that points into storage it is
    `LinkSound` (`loanSound_iff`). -/
structure LoanSound (w : World) (m : Mem) (anc : Ancestry) (loan : Loan) (cell : Cell) :
    Prop where
  self : anc loan.holder loan.holder none
  proven : ∀ p ∈ loan.parents, p.excuses = true → Permits w m p cell →
    anc loan.holder p.holder p.retired

/-- The memories a body reaches by writing references into parameter storage
    that `check_external_write` accepts. `slot` is the cell `target` names and
    `value` the written reference. -/
inductive Body (w : World) (entry : Mem) : Mem → Prop
  | start : Body w entry entry
  | write {m : Mem} (target : SourceBound) (slot : Cell) (shared : Bool) (value : Holder) :
      Body w entry m →
      den w m target.root target.path = some slot →
      Names w entry value →
      checkExternalWrite target shared [value.source] = true →
      Body w entry (update m slot (Val.ref value.cell shared))

/-! ## How the loans and the history move -/

/-- A holder with the mutability of its loan. -/
structure Held where
  holder : Holder
  mutable : Bool
  deriving DecidableEq, Repr

/-- The loan the checker holds for it. -/
def Held.loan (g : Held) : Loan := g.holder.loan g.mutable

/-- `let dst = &mut h.* ++ rest`, or the shared form, through a holder with
    any number of sources: the new holder, with the loan the kernel records,
    the cell the place names, and the end of the path the reference in `h`
    came by. `exclusive` is the kind of the loan of `h` and `mutable` the
    kind of the borrow. A shared borrow through a shared holder copies its
    reference. -/
def Holder.reborrow (h : Holder) (exclusive : Bool) (rest : Path) (dst : Nat) (mutable : Bool)
    (cell : Cell) : Holder :=
  { id := dst
    source := (endName h.source rest).source
    links := (borrowLoan h.id h.sources h.links exclusive rest dst mutable).parents
    cell := cell
    sources := (borrowLoan h.id h.sources h.links exclusive rest dst mutable).sources }

/-- That borrow through a held reference: the kind of its loan is the kind
    of the holder. -/
def Held.borrow (h : Held) (rest : Path) (dst : Nat) (mutable : Bool) (cell : Cell) : Held :=
  { holder := h.holder.reborrow h.mutable rest dst mutable cell, mutable := mutable }

/-- A holder that outlives the loan `old`, with the links `remove_place`
    leaves it. -/
def Held.outlive (old : Loan) (instruction : Nat) (g : Held) : Held :=
  { g with holder := { g.holder with links := (endChild old instruction g.loan).parents } }

/-- The history after a borrow through the holder `through` into `dst`. The
    new reference descends from its own loan and from every loan the
    reference it was borrowed through descends from, and from no other. No
    other reference changes. This is what the borrow does; it reads no link
    of the checker. -/
def borrowedHistory (anc : Ancestry) (dst through : Nat) : Ancestry :=
  fun child holder retired =>
    if child = dst then (holder = dst ∧ retired = none) ∨ anc through holder retired
    else anc child holder retired

/-- The history after the loan of `ended` ended with the record `old`. The
    loan is named by that record from now on, and no reference descends from
    a live loan of that holder: a loan it holds later is another loan. -/
def endedHistory (anc : Ancestry) (ended : Nat) (old : RetiredLoan) : Ancestry :=
  fun child holder retired =>
    if holder = ended then
      match retired with
      | none => False
      | some record => anc child ended (some record) ∨ (record = old ∧ anc child ended none)
    else anc child holder retired

/-- The history on one path into a join. It is the history of that path,
    and one thing more. A holder in `vacant` holds a loan after the join that
    the other path left it, and held no reference on this path: here it has
    no loan, an access can wrong none, and every reference counts as
    descending from it. `vacuous_parents` reads the links this way. The
    history reads no link: it reads which holders hold a loan on each
    path. -/
def joinedHistory (anc : Ancestry) (vacant : Nat → Prop) : Ancestry :=
  fun child holder retired => anc child holder retired ∨ (retired = none ∧ vacant holder)

/-- A reference the run brought to a join, with the loan `merge` leaves
    its holder: the sources, the links and the kind of that loan. -/
def Held.joined (g : Held) (merged : Option Loan) : Held :=
  match merged with
  | some loan => { holder := g.holder.joined loan, mutable := loan.mutable }
  | none => g

/-- The loans the checker holds, and the history beside them.

    `held` are the references the run holds, each with its loan. `vacant`
    are the loans of holders that hold no reference: a holder that had a
    loan only on the other path into a join keeps that loan after it, and
    on the path the run took it holds nothing.

    `anc` is the history the links are read by. A join widens it as
    `vacuous_parents` reads a link (`joinedHistory`). `path` is the history
    of the path the run took, which a borrow and an end move and a join
    leaves alone.

    `live` are the holders the kernel has as live, and `maybeLive` those it
    has as possibly live (`live` and `maybe_live` of its state). The kernel
    keeps a bit for each local. The model lists the holders whose bit is
    set and reads membership alone. At entry every parameter is both. -/
structure Ledger where
  held : List Held
  anc : Ancestry
  vacant : List Loan := []
  path : Ancestry := anc
  live : List Nat := held.map (fun g => g.holder.id)
  maybeLive : List Nat := live

/-- Every loan the checker holds. -/
def Ledger.loans (l : Ledger) : List Loan := l.held.map Held.loan ++ l.vacant

/-- The holders with a loan (`active_a` and `active_b` in `merge`; every
    loan of the fragment is active). -/
def Ledger.active (l : Ledger) : List Nat := l.loans.map (fun loan => loan.holder)

/-- The loan the checker holds for a holder, if it holds one. -/
def Ledger.loanOf (l : Ledger) (holder : Nat) : Option Loan :=
  l.loans.find? (fun loan => decide (loan.holder = holder))

/-- The ledger after `Op::Borrow`. `put` makes the destination live and
    possibly live. -/
def Ledger.borrow (l : Ledger) (h : Held) (rest : Path) (dst : Nat) (mutable : Bool)
    (cell : Cell) : Ledger :=
  { l with
    held := h.borrow rest dst mutable cell :: l.held
    anc := borrowedHistory l.anc dst h.holder.id
    path := borrowedHistory l.path dst h.holder.id
    live := dst :: l.live
    maybeLive := dst :: l.maybeLive }

/-- The ledger after the holder of the loan `old` ended at `instruction`,
    whether it held a reference or not. `forget` clears both of its bits
    and ends its loan (`Loans::remove_place`). Every other loan outlives
    it. -/
def Ledger.finish (l : Ledger) (old : Loan) (instruction : Nat) : Ledger :=
  { held :=
      (l.held.filter (fun g => decide (g.holder.id ≠ old.holder))).map
        (Held.outlive old instruction)
    vacant :=
      (l.vacant.filter (fun v => decide (v.holder ≠ old.holder))).map (endChild old instruction)
    anc := endedHistory l.anc old.holder (old.record instruction)
    path := endedHistory l.path old.holder (old.record instruction)
    live := l.live.filter (fun k => decide (k ≠ old.holder))
    maybeLive := l.maybeLive.filter (fun k => decide (k ≠ old.holder)) }

/-- The ledger after `merge` for a run that came by the path whose state
    `merge` keeps. `a` is that state and `b` the other. The run holds the
    references it held, each with the loan `merge` leaves its holder. A
    loan of `b` whose holder has no loan in `a` is pushed again; the run
    holds no reference for it, so it is listed as vacant. The history of
    the path is unchanged. A holder is live after the join where both
    paths left it live, and possibly live where either left it so. -/
def Ledger.joinLeft (a b : Ledger) : Ledger :=
  { held :=
      a.held.map (fun g =>
        g.joined (mergeLoan (some g.loan) (b.loanOf g.holder.id) a.active b.active))
    vacant :=
      a.vacant.filterMap (fun v => mergeLoan (some v) (b.loanOf v.holder) a.active b.active) ++
        (b.loans.filter (fun r => (a.loanOf r.holder).isNone)).filterMap
          (fun r => mergeLoan none (some r) a.active b.active)
    anc := joinedHistory a.anc (fun k => k ∉ a.active ∧ k ∈ b.active)
    path := a.path
    live := a.live.filter (fun k => decide (k ∈ b.live))
    maybeLive := a.maybeLive ++ b.maybeLive }

/-- The same join for a run that came by the other path, `b`. It holds the
    references of `b`. A loan of `a` whose holder holds no reference in `b`
    is vacant after the join, and so is a vacant loan of `b` that `a` has no
    loan for. The kernel has one state after the join, so the live and the
    possibly live holders are those of `joinLeft`. -/
def Ledger.joinRight (a b : Ledger) : Ledger :=
  { held :=
      b.held.map (fun g =>
        g.joined (mergeLoan (a.loanOf g.holder.id) (some g.loan) a.active b.active))
    vacant :=
      (a.loans.filter (fun l => !b.held.any (fun g => decide (g.holder.id = l.holder)))).filterMap
          (fun l => mergeLoan (some l) (b.loanOf l.holder) a.active b.active) ++
        (b.vacant.filter (fun v => (a.loanOf v.holder).isNone)).filterMap
          (fun v => mergeLoan none (some v) a.active b.active)
    anc := joinedHistory b.anc (fun k => k ∉ b.active ∧ k ∈ a.active)
    path := b.path
    live := a.live.filter (fun k => decide (k ∈ b.live))
    maybeLive := a.maybeLive ++ b.maybeLive }

/-- What a join asks of the state of the path the run did not come by. It
    is stated of the loans the kernel has there and of the locals it has as
    possibly live, and of nothing else: no world, no memory, no cell, no
    reference a run holds and no history. So it is asked of a kernel state
    whether or not this memory could run that path.

    The first two are what `Kept` says of the loans, and the last two what
    `Tracked` says of the kernel's bookkeeping. Every state of `Recorded`
    has all four (`recorded_static`). The join also reads which locals are
    live on that path, and asks nothing of them: a local is live after the
    join only where the path the run came by left it live too. -/
structure Static (loans : List Loan) (maybeLive : List Nat) : Prop where
  /-- The cut of every source of every loan is the first shared
      dereference. -/
  cuts : ∀ x ∈ loans, ∀ s ∈ x.sources, WellCut s
  /-- A live link names a holder that holds a loan. -/
  linked : ∀ x ∈ loans, ∀ p ∈ x.parents, p.retired = none →
    p.holder ∈ loans.map (fun loan => loan.holder)
  /-- One loan for a holder, as the kernel's map by holder has. -/
  distinct : (loans.map (fun loan => loan.holder)).Nodup
  /-- A holder with a loan is possibly live. -/
  owned : ∀ k ∈ loans.map (fun loan => loan.holder), k ∈ maybeLive

/-- `Static` reads lists alone, so it is decided by computation. -/
instance (loans : List Loan) (maybeLive : List Nat) : Decidable (Static loans maybeLive) :=
  decidable_of_iff
    ((∀ x ∈ loans, ∀ s ∈ x.sources, WellCut s) ∧
      (∀ x ∈ loans, ∀ p ∈ x.parents, p.retired = none →
        p.holder ∈ loans.map (fun loan => loan.holder)) ∧
      (loans.map (fun loan => loan.holder)).Nodup ∧
      (∀ k ∈ loans.map (fun loan => loan.holder), k ∈ maybeLive))
    ⟨fun ⟨cuts, linked, distinct, owned⟩ => ⟨cuts, linked, distinct, owned⟩,
      fun static => ⟨static.cuts, static.linked, static.distinct, static.owned⟩⟩

/-- The state of a path as a ledger with no reference: its loans, each
    listed with no cell, and its two sets of locals. A join reads no more
    of the other path (`joinLeft_reads`, `joinRight_reads`), so this ledger
    stands for a kernel state that no run of this memory reaches. -/
def Ledger.untaken (loans : List Loan) (live maybeLive : List Nat) : Ledger :=
  { held := [], anc := fun _ _ _ => False, vacant := loans, live := live,
    maybeLive := maybeLive }

/-- The loan states of the fragment. At entry each parameter holds a loan
    with one source and no links, its reference descends from that loan
    alone, and no two of them are one holder: the kernel keeps the loans in
    a map by holder.

    A borrow reads a place through a holder. The step asks what the kernel
    asks. `access` refuses a place whose local is not live, and `put`
    refuses a destination that is possibly live. The step does not ask that
    the run holds a reference in that holder. Either it holds `h` there, or
    the holder is vacant and `h` is whatever a read of it finds: the kernel
    walks the loan it has for the holder, and nothing is said of the cell.
    `recorded_live_held` shows that the second case never passes the
    liveness test. A shared borrow through a shared holder copies its
    reference.

    A holder may end, with or without a reference. Two paths may meet:
    `merge` joins their loans, and the run goes on with the references of
    the path it came by. The step asks a run of that path alone. The state
    of the other path is `Static`, which says nothing of this memory: the
    kernel merges it whether or not a run of this memory reaches it. In
    `joinLeft` the run came by `a`, the state `merge` keeps, and in
    `joinRight` by `b`. -/
inductive Recorded (w : World) (m : Mem) : Ledger → Prop
  | entry (held : List Held) :
      (held.map (fun g => g.holder.id)).Nodup →
      (∀ g ∈ held, g.holder.links = [] ∧ Names w m g.holder ∧ WellCut g.holder.source ∧
        g.holder.sources = [g.holder.source]) →
      Recorded w m
        { held := held, anc := fun child holder retired => child = holder ∧ retired = none }
  | borrow {l : Ledger} (h : Held) (rest : Path) (dst : Nat) (mutable : Bool) (cell : Cell) :
      Recorded w m l → (h ∈ l.held ∨ h.loan ∈ l.vacant) →
      h.holder.id ∈ l.live →
      dst ∉ l.maybeLive →
      den w m h.holder.source.root (h.holder.source.path ++ rest) = some cell →
      Recorded w m (l.borrow h rest dst mutable cell)
  | finish {l : Ledger} (old : Loan) (instruction : Nat) :
      Recorded w m l → old ∈ l.loans →
      Recorded w m (l.finish old instruction)
  | joinLeft {a b : Ledger} :
      Recorded w m a → Static b.loans b.maybeLive → Recorded w m (a.joinLeft b)
  | joinRight {a b : Ledger} :
      Static a.loans a.maybeLive → Recorded w m b → Recorded w m (a.joinRight b)

end Vva.ReferentCut
