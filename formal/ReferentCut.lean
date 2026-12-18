/-!
# The cut of a stored shared reference: the kernel test, transcribed

The referent of a `&T` stored in parameter storage has a root of its own
(`docs/ir.md`, "A `&T` stored behind a parameter"). These definitions
transcribe the part of `src/check/kernel.vva` at a3d1f352 that decides it:
`is_prefix`, `path_overlaps` (`src/facts/scalar.vva`), `holds_reference`,
`overlaps_bound`, `bound_covers`, the links of a loan (`Parent` with `live`,
`same_loan`, `covers` and `along`), `unexcused`, `covered_retired`,
`prune_covered`, `conflicts_at`, `conflicts`, `crossed_conflicts`, `name_cut`,
one step of `walk_origin` through a holder, the end of each of its paths and
`finish_path`, which joins them, as `resolve_place` and
`resolve_shared_borrow` use them, the conflict test of `access` against one
loan, and `check_external_write` for one reference.

How a loan comes by its links is transcribed too: `inherit_parent` with
`extend_bounds`, the loan `Op::Borrow` records through `Loans::push`, also
where a shared borrow copies the reference in a shared holder, and what
`Loans::remove_place` leaves of the loans that outlive an ended one
(`retire_parent`, `drop_parent`, `overlaps_sources`).

So is what a join of two paths makes of the loans: `merge` with
`vacuous_parents`, `join_parents`, `join_parent`, `split_proven`,
`exclusive_bounds` and `normalize_sources`, for one holder and for every
loan of the two states, and the equality of loans that `validate_merge`
asks at a backedge (`same_set`).

So is the root index the conflict test of `access` selects its loans by:
what `Loans::push` indexes through `index_sources`, `for_target`, and the
candidates `access` takes for the roots of the place (`source_origins`).
Whether the index lists exactly the loans the checker holds is not
modeled.

The fragment: parameter roots, `Field` and `Deref` projections, exact sources
and no partitions. The loan of a holder has any number of sources, for
`resolve_place` and for `resolve_shared_borrow`. A dereference carries the
kind of the reference it reads; the kernel takes that kind from the type of
the place (`shared_reference`). A holder is a place of the function; the
model names it by a number. Nothing in this file is a trusted declaration.
-/

namespace Vva.ReferentCut

inductive Proj where
  | field (index : Nat)
  | deref (shared : Bool)
  deriving DecidableEq, Repr

abbrev Path := List Proj

/-- `SourceBound` with `origin.root = Root::Parameter(root)`, `exact` and no
    partitions. -/
structure SourceBound where
  root : Nat
  path : Path
  cut : Nat
  deriving DecidableEq, Repr

/-- `is_prefix`: `a.len() <= b.len() && a == &b[..a.len()]`. -/
def isPrefix (a b : Path) : Bool :=
  decide (a.length ≤ b.length) && decide (a = b.take a.length)

/-- `path_overlaps`: the first difference decides; two different fields are
    disjoint, anything else overlaps. -/
def pathOverlaps : Path → Path → Bool
  | a :: as, b :: bs =>
      if a = b then pathOverlaps as bs
      else
        match a, b with
        | .field _, .field _ => false
        | _, _ => true
  | _, _ => true

/-- `Origin::overlaps`. -/
def overlaps (a b : SourceBound) : Bool :=
  decide (a.root = b.root) && pathOverlaps a.path b.path

/-- `holds_reference`: `storage` stops short of the cut of `referent`. -/
def holdsReference (storage referent : SourceBound) : Bool :=
  decide (storage.path.length < referent.cut) && isPrefix storage.path referent.path

/-- `overlaps_bound`. With no partitions `disjoint_partitions` is false. -/
def overlapsBound (a : SourceBound) (bs : List SourceBound) : Bool :=
  bs.any (fun b => overlaps a b && !holdsReference a b && !holdsReference b a)

/-- `bound_covers`. With no partitions its last two clauses hold. Storage
    that holds a stored shared reference does not cover the referent. -/
def boundCovers (outer inner : SourceBound) : Bool :=
  decide (outer.root = inner.root) && isPrefix outer.path inner.path &&
    !holdsReference outer inner

/-- `RetiredLoan`: what an ended loan retired with. A footprint that a shared
    borrow copied names no ended loan and has no instruction. -/
structure RetiredLoan where
  instruction : Option Nat
  sources : List SourceBound
  mutable : Bool
  deriving DecidableEq, Repr

/-- `Parent`: a link of a loan to the loan it was derived through. -/
structure Parent where
  holder : Nat
  retired : Option RetiredLoan
  definite : Bool
  only : List SourceBound
  deriving DecidableEq, Repr

/-- `Parent::live`. -/
def Parent.live (p : Parent) (holder : Nat) : Bool :=
  p.retired.isNone && decide (p.holder = holder)

/-- `Parent::same_loan`. -/
def Parent.sameLoan (p other : Parent) : Bool :=
  decide (p.holder = other.holder) && decide (p.retired = other.retired)

/-- `Parent::covers`: the link is proven for `source`. -/
def Parent.covers (p : Parent) (source : SourceBound) : Bool :=
  p.definite && (p.only.isEmpty || p.only.any (fun bound => boundCovers bound source))

/-- `Parent::along`: the link specialized to one source of its carrier. -/
def Parent.along (p : Parent) (source : SourceBound) : Parent :=
  { p with definite := p.covers source, only := [] }

/-- `extend_bounds`. The kernel also sorts the result and drops adjacent
    duplicates, so that equal sets of bounds are equal lists. The readers
    modeled here ask only which bounds are in it. -/
def extendBounds (bounds more : List SourceBound) : List SourceBound := bounds ++ more

/-- The body of `inherit_parent` for the link `joined` to the same loan: the
    merged link is proven where either was. -/
def mergeLink (joined parent : Parent) : Parent :=
  { joined with
    only :=
      if !joined.definite || (parent.definite && parent.only.isEmpty) then parent.only
      else if parent.definite && !joined.only.isEmpty then extendBounds joined.only parent.only
      else joined.only
    definite := joined.definite || parent.definite }

/-- `inherit_parent`: along one path any proven link grants access. The link
    joins the first link to the same loan, or is added. -/
def inheritParent : List Parent → Parent → List Parent
  | [], parent => [parent]
  | first :: rest, parent =>
      if first.sameLoan parent then mergeLink first parent :: rest
      else first :: inheritParent rest parent

/-- `unexcused`: the sources no proven live link to `holder` excuses. -/
def unexcused (parents : List Parent) (holder : Nat) (sources : List SourceBound) :
    List SourceBound :=
  sources.filter (fun source => !parents.any (fun p => p.live holder && p.covers source))

structure Loan where
  holder : Nat
  sources : List SourceBound
  mutable : Bool
  parents : List Parent
  deriving DecidableEq, Repr

/-- `covered_retired`: the footprint of a retired link lies inside the
    carrier's own sources, held at least as strongly. -/
def coveredRetired (loan : Loan) (parent : Parent) : Bool :=
  match parent.retired with
  | some old =>
      (loan.mutable || !old.mutable) &&
        old.sources.all (fun inner => loan.sources.any (fun outer => boundCovers outer inner))
  | none => false

/-- `prune_covered`, which `Loans::push` applies to every loan it records. -/
def pruneCovered (loan : Loan) : Loan :=
  { loan with parents := loan.parents.filter (fun parent => !coveredRetired loan parent) }

/-- What a loan retires with when it ends at `instruction`. -/
def Loan.record (loan : Loan) (instruction : Nat) : RetiredLoan :=
  { instruction := some instruction, sources := loan.sources, mutable := loan.mutable }

/-- `retire_parent`: every live link to the holder of the ended `loan` names
    from now on what that loan retired with. -/
def retireParent (parents : List Parent) (loan : Loan) (instruction : Nat) : List Parent :=
  parents.map (fun p =>
    if p.live loan.holder then { p with retired := some (loan.record instruction) } else p)

/-- `drop_parent`. -/
def dropParent (parents : List Parent) (holder : Nat) : List Parent :=
  parents.filter (fun p => !p.live holder)

/-- `overlaps_sources`. -/
def overlapsSources (a b : List SourceBound) : Bool :=
  a.any (fun source => overlapsBound source b)

/-- What `Loans::remove_place` leaves of the loan `child` when the loan `old`
    ends at `instruction`. It visits the loans with a live link into the
    ended local. Where the ended loan was exclusive or its sources overlap
    the child's, the child's live links to it are retired; otherwise they are
    dropped. `Loans::push` prunes what it records again. -/
def endChild (old : Loan) (instruction : Nat) (child : Loan) : Loan :=
  if child.parents.any (fun p => p.live old.holder) then
    pruneCovered
      { child with
        parents :=
          if old.mutable || overlapsSources old.sources child.sources then
            retireParent child.parents old instruction
          else dropParent child.parents old.holder }
  else child

/-- `conflicts_at`. `parents` are the links of the access, `storage` is what
    the access touches for `source`: the source itself, or the storage of a
    reference it was read through. A retired footprint of the loan restricts
    like the loan's own sources, unless the access carries a proven link to
    the same ended loan. -/
def conflictsAt (loan : Loan) (parents : List Parent) (source storage : SourceBound)
    (write : Bool) : Bool :=
  ((write || loan.mutable) && overlapsBound storage loan.sources) ||
    loan.parents.any (fun parent =>
      match parent.retired with
      | some old =>
          (write || old.mutable) && overlapsBound storage old.sources &&
            !(old.instruction.isSome &&
              parents.any (fun p => p.sameLoan parent && p.covers source))
      | none => false)

/-- `conflicts`. -/
def conflicts (loan : Loan) (parents : List Parent) (sources : List SourceBound)
    (write : Bool) : Bool :=
  sources.any (fun source => conflictsAt loan parents source source write)

/-- `crossed_conflicts`: the storage of a stored reference the access read,
    for the sources that no proven live link to the loan excuses. -/
def crossedConflicts (loan : Loan) (parents : List Parent)
    (crossed : List (SourceBound × SourceBound)) (write : Bool) : Bool :=
  crossed.any (fun entry =>
    !parents.any (fun p => p.live loan.holder && p.covers entry.1) &&
      conflictsAt loan parents entry.1 entry.2 write)

structure Named where
  source : SourceBound
  read : Bool
  storage : Option SourceBound
  deriving DecidableEq, Repr

/-- The loop of `name_cut` from `index` on. `todo` are the projections of the
    source from `index` to its end. -/
def nameCutScan : SourceBound → Nat → Path → Bool → Option SourceBound → Named
  | source, _, [], read, storage => { source := source, read := read, storage := storage }
  | source, index, p :: rest, read, storage =>
      if p = Proj.deref true then
        if source.cut = 0 then
          nameCutScan { source with cut := index + 1 } (index + 1) rest true
            (some { root := source.root, path := source.path.take index, cut := 0 })
        else nameCutScan source (index + 1) rest true storage
      else nameCutScan source (index + 1) rest read storage

/-- `name_cut`: among the `written` trailing projections, the first
    dereference of a `&T` is the cut, unless the source already has one. -/
def nameCut (source : SourceBound) (written : Nat) : Named :=
  nameCutScan source (source.path.length - written)
    (source.path.drop (source.path.length - written)) false none

structure Resolved where
  sources : List SourceBound
  parents : List Parent
  crossed : List (SourceBound × SourceBound)
  deriving DecidableEq, Repr

/-! ## Links across alternatives -/

/-- Whether an alternative proved a link for one of its sources: the test
    `split_proven` splits by. An alternative without the link proved it for
    none. -/
def provenFor (parent : Option Parent) (source : SourceBound) : Bool :=
  match parent with
  | some p => p.covers source
  | none => false

/-- `split_proven`: the sources of one alternative for which a link is
    proven, and the rest. -/
def splitProven (parent : Option Parent) (sources : List SourceBound) :
    List SourceBound × List SourceBound :=
  (sources.filter (fun source => provenFor parent source),
    sources.filter (fun source => !provenFor parent source))

/-- `exclusive_bounds`. -/
def exclusiveBounds (bounds others : List SourceBound) : List SourceBound :=
  bounds.filter (fun bound => !overlapsBound bound others)

/-- `join_parent` past its first test: the joined link is proven for every
    source when both alternatives proved it for all of theirs. Otherwise it
    is proven for the sources an alternative proved it for that overlap no
    source the other alternative did not. -/
def joinProven (link : Parent) (left : Option Parent) (sources : List SourceBound)
    (right : Option Parent) (others : List SourceBound) : Parent :=
  let proven := (splitProven left sources).1
  let unproven := (splitProven left sources).2
  let otherProven := (splitProven right others).1
  let otherUnproven := (splitProven right others).2
  if unproven.isEmpty && otherUnproven.isEmpty then { link with definite := true, only := [] }
  else
    let only :=
      extendBounds (exclusiveBounds proven otherUnproven) (exclusiveBounds otherProven unproven)
    { link with definite := !only.isEmpty, only := only }

/-- `join_parent`. Joining a value with itself keeps its links unchanged. -/
def joinParent (link : Parent) (left : Option Parent) (sources : List SourceBound)
    (right : Option Parent) (others : List SourceBound) : Parent :=
  match left, right with
  | some l, some r =>
      if l = r ∧ sources = others then l else joinProven link left sources right others
  | _, _ => joinProven link left sources right others

/-- `join_parents`: across alternatives a link grants access only to sources
    that come from alternatives which proved it. -/
def joinParents (parents : List Parent) (sources : List SourceBound) (other : List Parent)
    (others : List SourceBound) : List Parent :=
  parents.map (fun parent =>
      joinParent parent (some parent) sources
        (other.find? (fun candidate => candidate.sameLoan parent)) others) ++
    (other.filter (fun parent => !parents.any (fun p => p.sameLoan parent))).map
      (fun parent => joinParent parent none sources (some parent) others)

/-- `normalize_sources`: one source for each origin. The kernel sorts first
    and keeps the first of each run; this keeps the first of each origin in
    the order given. The readers modeled here ask only which sources are in
    the result. -/
def normalizeSources : List SourceBound → List SourceBound
  | [] => []
  | source :: rest =>
      source ::
        (normalizeSources rest).filter
          (fun later => !(decide (later.root = source.root) && decide (later.path = source.path)))

/-! ## The walk -/

/-- The links `walk_origin` gathers on the path that follows `source`, one
    source of the loan of `holder`, when it steps through that holder. The
    loan has the links `links`. The path has a proven live link to the
    holder, and each link of its loan along that source, joined by
    `inherit_parent`. -/
def steppedLinks (holder : Nat) (source : SourceBound) (links : List Parent) : List Parent :=
  (links.map (fun p => p.along source)).foldl inheritParent
    (inheritParent [] { holder := holder, retired := none, definite := true, only := [] })

/-- The end of one path of the walk: `rest`, the written projections, after
    the source of the stepped loan that the path follows, as `name_cut`
    names it. -/
def endName (source : SourceBound) (rest : Path) : Named :=
  nameCut { source with path := source.path ++ rest } rest.length

/-- `finish_path`: one finished path of a walk joins the result with its
    source and links. The first path gives the result its links; each later
    one is an alternative, joined by `join_parents`. -/
def finishPath (sources : List SourceBound) (parents : List Parent) (source : SourceBound)
    (path : List Parent) : List SourceBound × List Parent :=
  (sources ++ [source],
    if sources.isEmpty then path else joinParents parents sources path [source])

/-- The links the path that follows `source` has after a shared borrow form
    copied the reference in the shared `holder`, whose loan has the sources
    `sources` and the links `links`. `copies_reference` holds there: the
    borrow wrote the dereference, the reference and its loan are shared, and
    the fragment has no loan that refuses a read of the holder itself. The
    step drops the links gathered before it and keeps the copied loan's
    footprint, every source of it, as one retired link with no instruction;
    then the path takes the links of the copied loan along its source, as
    after every step. -/
def copiedLinks (holder : Nat) (sources : List SourceBound) (source : SourceBound)
    (links : List Parent) : List Parent :=
  (links.map (fun p => p.along source)).foldl inheritParent
    [{ holder := holder
       retired := some { instruction := none, sources := sources, mutable := false }
       definite := true
       only := [] }]

/-- The paths of `walk_origin` after it stepped through a holder, one path
    for each source of that holder's loan. `pending` are the links the step
    left on the path of a source, and `borrow` says that the walk has a
    borrow line: it is the walk of a shared borrow form
    (`resolve_shared_borrow`). The walk pushes the paths in the order of the
    sources and pops the last one first, so the path of a source is finished
    after the paths of the sources behind it. Each path ends in parameter
    storage, and `name_cut` names its cut. A path of a shared borrow form
    that read a shared reference stored there is that reference: it keeps no
    links and crosses nothing. On any other path a storage it crossed is
    listed. `finish_path` joins the path to the result. -/
def walkPaths (pending : SourceBound → List Parent) (borrow : Bool) (rest : Path) :
    List SourceBound → Resolved
  | [] => { sources := [], parents := [], crossed := [] }
  | source :: later =>
      let done := walkPaths pending borrow rest later
      let named := endName source rest
      let finished :=
        finishPath done.sources done.parents named.source
          (if borrow && named.read then [] else pending source)
      { sources := finished.1
        parents := finished.2
        crossed :=
          done.crossed ++
            if borrow && named.read then []
            else
              match named.storage with
              | some storage => [(named.source, storage)]
              | none => [] }

/-- `resolve_place` for the place `holder.* ++ rest`, where the loan of
    `holder` has the exact sources `sources` and the links `links`: the walk
    has no borrow line, steps through the holder, follows each source,
    appends `rest`, which are the written projections, names the cut and
    joins the paths. It ends with `normalize_sources`. -/
def resolvePlace (holder : Nat) (sources : List SourceBound) (links : List Parent)
    (rest : Path) : Resolved :=
  let walked := walkPaths (fun source => steppedLinks holder source links) false rest sources
  { walked with sources := normalizeSources walked.sources }

/-- The source a copy of a stored `&T` takes (`resolve_copied_reference`),
    and a shared borrow form through it (`resolve_shared_borrow`): the name
    of the referent, as `name_cut` gives it. That the copy keeps no links is
    decided in the branch of `walk_origin` for a stored copy, which is
    outside the model; the links a shared borrow form keeps are in
    `walkPaths`. -/
def copiedSource (holder : SourceBound) (rest : Path) : SourceBound :=
  (nameCut { holder with path := holder.path ++ rest } rest.length).source

/-- `resolve_shared_borrow` for the place `holder.* ++ rest`, where the loan
    of `holder` has the exact sources `sources` and the links `links`.
    `exclusive` is the kind of that loan. The walk has a borrow line and
    decides at the step, once for the loan, whether it copies. Through an
    exclusive holder it copies no reference (`copies_reference` is false for
    an exclusive loan) and each path gathers the links `resolve_place`
    gathers. Through a shared holder it copies the reference, and each path
    has `copiedLinks`. Each path then ends by itself: one that read a shared
    reference stored in parameter storage keeps no links (`walkPaths`). The
    paths are joined as those of `resolve_place` are. -/
def resolveSharedBorrow (holder : Nat) (sources : List SourceBound) (links : List Parent)
    (exclusive : Bool) (rest : Path) : Resolved :=
  let walked :=
    walkPaths
      (fun source =>
        if exclusive then steppedLinks holder source links
        else copiedLinks holder sources source links)
      true rest sources
  { walked with sources := normalizeSources walked.sources }

/-- `Op::Borrow` of the place `holder.* ++ rest` into `dst`: the loan that
    `Loans::push` records. The loan of `holder` has the sources `sources`,
    the links `links` and the kind `exclusive`. An exclusive borrow takes
    its sources and links from `resolve_place`, a shared one from
    `resolve_shared_borrow`. -/
def borrowLoan (holder : Nat) (sources : List SourceBound) (links : List Parent)
    (exclusive : Bool) (rest : Path) (dst : Nat) (mutable : Bool) : Loan :=
  let resolved :=
    if mutable then resolvePlace holder sources links rest
    else resolveSharedBorrow holder sources links exclusive rest
  pruneCovered
    { holder := dst, sources := resolved.sources, mutable := mutable, parents := resolved.parents }

/-! ## A join of two paths -/

/-- `vacuous_parents`: on an incoming path where a linked holder has no
    active loan the link has nothing to excuse, so it is added as proven.
    `active` are the holders with an active loan on that path. -/
def vacuousParents (parents other : List Parent) (active : List Nat) : List Parent :=
  other.foldl
    (fun padded parent =>
      if parent.retired.isNone && !decide (parent.holder ∈ active) &&
          !padded.any (fun p => p.sameLoan parent) then
        padded ++ [{ parent with definite := true, only := [] }]
      else padded)
    parents

/-- The body of the loop of `merge` for a holder with a loan on both paths.
    `left` is the loan of the state the merge keeps and `right` the loan of
    the other; `activeLeft` and `activeRight` are the holders with an active
    loan on each path. `Loans::push` prunes what it records. -/
def joinLoan (left right : Loan) (activeLeft activeRight : List Nat) : Loan :=
  let rightParents := vacuousParents right.parents left.parents activeRight
  let leftParents := vacuousParents left.parents right.parents activeLeft
  pruneCovered
    { left with
      sources := normalizeSources (left.sources ++ right.sources)
      parents := joinParents leftParents left.sources rightParents right.sources }

/-- What `merge` leaves a holder: the loan of the kept state where the other
    path has none, the other path's loan pushed again where the kept state
    has none, and `joinLoan` where both have one. The fragment has no
    `VariantField`, so every loan is active and no reference is absent. -/
def mergeLoan (left right : Option Loan) (activeLeft activeRight : List Nat) : Option Loan :=
  match left, right with
  | some l, some r => some (joinLoan l r activeLeft activeRight)
  | some l, none => some l
  | none, some r =>
      some (pruneCovered { r with sources := normalizeSources (r.sources ++ r.sources) })
  | none, none => none

/-- The loop of `merge` over the loans of the other path: the loans the kept
    state holds after it. `left` are the loans of the kept state and `right`
    those of the other. A loan of the kept state is joined with the other
    path's loan of its holder, or stays where that path has none; a loan of
    the other path whose holder has none in the kept state is pushed again.
    The kernel keeps the loans in a map by holder; this lists those of the
    kept state first. -/
def mergeLoans (left right : List Loan) : List Loan :=
  left.filterMap (fun l =>
      mergeLoan (some l) (right.find? (fun r => decide (r.holder = l.holder)))
        (left.map (fun loan => loan.holder)) (right.map (fun loan => loan.holder))) ++
    (right.filter
        (fun r => (left.find? (fun l => decide (l.holder = r.holder))).isNone)).filterMap
      (fun r =>
        mergeLoan none (some r) (left.map (fun loan => loan.holder))
          (right.map (fun loan => loan.holder)))

/-- `same_set`. -/
def sameSet {α : Type} [DecidableEq α] (a b : List α) : Bool :=
  decide (a.length = b.length) && a.all (fun item => decide (item ∈ b))

/-- `Loan::eq`, which `validate_merge` asks of the loans of the loop entry
    and of the backedge. The fragment has no effects. -/
def Loan.same (loan other : Loan) : Bool :=
  decide (loan.holder = other.holder) && sameSet loan.sources other.sources &&
    decide (loan.mutable = other.mutable) && sameSet loan.parents other.parents

/-- The conflict test of `access` against one loan: nothing is checked when
    a proven live link to the loan's holder excuses every source. -/
def refuses (loan : Loan) (resolved : Resolved) (write : Bool) : Bool :=
  let pending := unexcused resolved.parents loan.holder resolved.sources
  !pending.isEmpty &&
    (conflicts loan resolved.parents pending write ||
      crossedConflicts loan resolved.parents resolved.crossed write)

/-! ## The root index -/

/-- What `Loans::push` hands to `index_sources` for one loan: the loan's own
    sources with its kind, and the footprint of each retired link with the
    kind it retired with. `index_sources` lists the holder in `targets` under
    the root of every source, and in `mutable_targets` too where the kind is
    exclusive. `push` lists a live link in the map by the local of its holder
    instead; the fragment has no local root, so no access reads that map. -/
def Loan.footprints (loan : Loan) : List (List SourceBound × Bool) :=
  (loan.sources, loan.mutable) ::
    loan.parents.filterMap (fun parent =>
      parent.retired.map (fun old => (old.sources, old.mutable)))

/-- `for_target(root, mutable_only)` lists the holder of `loan` where `push`
    indexed it so: some footprint has a source on `root`, and it is
    exclusive where `mutable_only` asks for that. -/
def Loan.indexed (loan : Loan) (root : Nat) (mutableOnly : Bool) : Bool :=
  loan.footprints.any (fun footprint =>
    (!mutableOnly || footprint.2) && footprint.1.any (fun s => decide (s.root = root)))

/-- The candidates of `access`: the holders `for_target` lists for the root
    of some source of the place (`source_origins`), only the exclusive
    entries for a read. The kernel runs the test of `refuses` against these
    loans alone. -/
def Loan.candidate (loan : Loan) (resolved : Resolved) (write : Bool) : Bool :=
  resolved.sources.any (fun s => loan.indexed s.root !write)

/-- `check_external_write` for one reference written to the slot `target`
    of parameter storage. `value` are the sources of the written reference
    and `shared` is the kind of the slot. -/
def checkExternalWrite (target : SourceBound) (shared : Bool)
    (value : List SourceBound) : Bool :=
  match value with
  | [source] =>
      decide (source.root = target.root) &&
        decide (source.path = target.path ++ [Proj.deref shared])
  | _ => false

end Vva.ReferentCut
