# The cut of a stored shared reference

```sh
LEAN=/absolute/path/to/lean-4.19.0/bin/lean sh formal/check-referent-cut.sh
```

Lean 4.19.0 only; no compiler is needed. The runner takes a few seconds.

The referent of a `&T` stored in parameter storage has a root of its own
([docs/ir.md](../../docs/ir.md), "A `&T` stored behind a parameter"). A loan
over the storage no longer covers the referent. The paragraph gives three
facts for that. This is a model of the rule, with the links by which the
kernel excuses an access, and a proof from those facts.

## What is modeled

`ReferentCut.lean` transcribes the kernel test at a3d1f352:

- the names: `is_prefix`, `path_overlaps`, `overlaps` with the method of
  `Storage` it calls (`Origin` is `Storage`), `holds_reference`,
  `overlaps_bound`, `bound_covers`;
- the links: `Parent` with `live`, `same_loan`, `covers` and `along`,
  `RetiredLoan`, `unexcused`, `covered_retired`, `prune_covered`;
- the test: `conflicts_at` with its retired branch, `conflicts`,
  `crossed_conflicts` with its excuse, and the conflict test of `access`
  against one loan;
- the walk: `name_cut`, one step of `walk_origin` through a holder, which
  leaves a path pending for each source of the holder's loan, the end of a
  path, and `finish_path`, which joins the links of the paths with
  `join_parents`. `resolve_place` walks with no borrow line.
  `resolve_shared_borrow` walks with one: its step copies the reference in
  a shared holder, once for the loan, and a path of it that read a stored
  shared reference keeps no links;
- `check_external_write` for one reference;
- how a loan comes by its links: `inherit_parent` with `extend_bounds`, the
  loan `Op::Borrow` records through `Loans::push`, its shared form through
  an exclusive holder (`copies_reference` refuses to copy there) and
  through a shared one, where it copies the reference
  (`resolve_shared_borrow`) and keeps the footprint of the copied loan,
  every source of it, and what `Loans::remove_place` leaves of the
  loans that outlive an ended one (`retire_parent`, `drop_parent`,
  `overlaps_sources`). `extend_bounds` is a union here; the kernel also
  sorts it and drops duplicates;
- a join: what `merge` makes of the loans one holder has on two paths, with
  `vacuous_parents`, `join_parents`, `join_parent`, `split_proven`,
  `exclusive_bounds` and `normalize_sources`, its loop over every loan of
  the two states (`mergeLoans`), and the equality of loans that
  `validate_merge` asks at a backedge (`Loan::eq`, `same_set`).
  `normalize_sources` keeps the first source of each origin here; the
  kernel sorts first. The kernel keeps the loans in a map by holder, and
  the model in a list with one loan for a holder (`recorded_distinct`);
- liveness: which holders the kernel has as live and as possibly live
  (`live` and `maybe_live` of its state). A parameter is both at entry.
  `access` refuses a place whose local is not live. `put` refuses a
  destination that is possibly live and makes it both. `forget` clears
  both and ends the loans of the local. `merge` leaves a local live where
  both paths did and possibly live where either did. The kernel keeps a
  bit for each local (`Facts`); the model lists the holders whose bit is
  set;
- the root index `access` selects its loans by: what `Loans::push` lists
  for one loan through `index_sources` (`Loan.footprints`), what
  `for_target` finds of it (`Loan.indexed`), and the candidates `access`
  takes for the roots of the place (`source_origins`, `Loan.candidate`).

[`ReferentCutIndex.lean`](../ReferentCutIndex.lean) transcribes the two
root maps and the map of loans by holder at c130e711. It follows the calls
of `push` and `remove` inside `remove_place`, including `unindex_sources`
and `remove_index`. The candidate scan reads the value through `Loans::get`.

[`ReferentCutValues.lean`](../ReferentCutValues.lean) follows the values
through the parameter pushes, borrow, end and join at 6b8dee9f. It uses
`within` on whole locals and the selections of `for_holder` and
`descendants` by their intended membership.

The runner pins the text of 62 functions and 15 blocks. Five are
inside `walk_origin` (a step through a holder, the end of a path, the
pending paths with the order the walk takes them in, what the walk
returns, and the search for the holder a path steps through, down to the
test that sends only a stored copy past the step). The rest cover the
candidates and conflict test of `access`, in `check_function_body` the empty sets of live
locals the state starts with, the loan a parameter holds at entry, its two
bits and `Op::Borrow` with the two tests it runs, the absence and loan loops of
`merge`, the test and the two bits of `put`, what
`forget` clears, and `impl PartialEq for Loan`. Eight of the functions are
the methods of `Facts` that the liveness lines call, in `src/facts.vva`.
It checks nine lines including the empty loan table at entry, each inside
its function. It also checks the comparison of two map values in
`library/ordered_map.vva`, the map by
holder that `Loans` keeps and the two maps by root of its index, and the
line that makes `Origin` a name of `Storage`. `get_or_default` and
`dedup_adjacent` are pinned as the calls through which `index_sources` and
`source_origins` do what the model reads. `overlaps` is pinned with the
method it calls, taken inside `impl Storage`: the root comparison is
there, and `path_overlaps` alone lacks it. `resolve_place` and
`resolve_shared_borrow` are pinned for the flags they walk with: no borrow
line for an access and an exclusive borrow, a borrow line for a shared
borrow form, and neither is the walk of a stored copy. `shared_reference`
is pinned as the kind a dereference carries. `widen_exact`, `loan_active`
and `disjoint_partitions` are pinned because the model reads them as doing
nothing in the fragment: every source is exact, no holder is a
`VariantField`, and no source has partitions. A kernel change there fails
the runner until the model is transcribed again.

The runner also reads the names. Every kernel function that the model or
this README names in backticks must be on a list in the runner: pinned
whole, bound in part, or named as outside the model. A new name fails the
runner until it is put on one.

The fragment has parameter roots, `Field` and `Deref` projections and exact
sources. The loan of a holder has any number of sources, for an access and
for every borrow form. A dereference carries the kind of the reference it
reads; the kernel takes it from the type of the place. A holder is a
local, named by its number: a parameter that is a reference, or the
destination of a borrow.

`ReferentCutGhost.lean` is the independent side: logical cells, a memory that
says which cells hold a reference, the cell a name denotes, and which loans a
reference was derived from. The facts are statements about that memory.

| Fact | In the model |
| --- | --- |
| 1. The caller lent the storage while the stored loan was live | `Lent`: no name through a stored shared reference denotes a cell of the storage |
| 2. A callee cannot make a stored reference point elsewhere | `Stable`: every name means what it meant at entry. `body_stable` derives it from `check_external_write` |
| 3. A path that reads the stored reference reads its storage | `Touches` counts the cell of every reference an access dereferences. The test checks it through `crossed` |

## The link invariant

A link excuses. The test skips a loan when the access carries a proven live
link to its holder, and skips a retired footprint when the access carries a
proven link to the same ended loan. The proof needs to know that such a link
is true.

`Ancestry` is the history: which loans the reference in a holder was derived
from. `LinkSound` is the invariant:

- a reference descends from its own loan;
- if a link of a holder's loan can excuse and is proven for the cell the
  holder points to, the reference descends from the loan the link names.

A link can excuse (`Parent.excuses`) if it is live, or retired with an
instruction. The footprint a shared borrow keeps of a reference it copied
has no instruction. It names no loan, since two borrows may share the name,
and `conflicts_at` never takes it as an excuse. The invariant asks nothing
of it. `copied_footprint_names_no_loan` is a loan state where asking would
fail.

"Proven for a cell" is `Permits`: the link is definite, and `only` is empty
or one of its bounds stands for the cell (`Denotes`). The invariant is stated
about cells, as [the ancestry join](../ancestry-join/README.md) states its
own. It is asked only of a holder that points into storage. A holder that
points into a referent needs no excuse: `referent_access_untouched`.

A `Holder` has the sources of its loan (`sources`) and the one among them
that the reference came by (`source`). One path leaves the loan that source
alone. A join leaves it the sources the holder has on both paths; the run
took one of them, and `source` is the source of that path. `Names` and
`LinkSound` speak of `source` and the cell, and the walk and the test read
every source. `Holder.Sourced` says that `source` is among `sources` and
that each of them has its cut.

`LoanSound` is the same invariant for a loan and the cell of the storage
its holder points to, with no holder named. The join theorems are stated
with it. For the loan of a holder the two agree (`loanSound_iff`).

The access theorems assume `LinkSound` of the accessing holder. For the
loans a borrow records and a join leaves it is proved, as follows.

## The kernel keeps the link invariant

The history moves with the program and reads no link:

- `borrowedHistory`: after a borrow through a holder, the new reference
  descends from its own loan and from every loan the reference in that
  holder descends from, and from no other;
- `endedHistory`: after a holder ends, its loan is named by the record it
  retired with, and no reference descends from a live loan of that holder.
  A loan the holder records later is another loan.

`Recorded` are the loan states the kernel reaches from the loans the
parameters hold at entry by three steps: `Op::Borrow` through a live
holder, exclusive or shared, the end of a holder (`forget`, which ends its
loan through `Loans::remove_place`), and a join of two paths (`merge`),
for a run that came by either. "A join inside `Recorded`" below is the
third, and "Distinct holders and liveness" is what the borrow step asks.
The join asks a run of the path the run came by and `Static` of the other:
"The path the run did not take".

- **`stepped_link_sound`.** One step of the walk keeps the invariant. Of the
  links `walk_origin` gathers through a holder and `inherit_parent` joins, a
  definite one that can excuse names that holder's loan or a loan the
  reference in it descends from. The holder may carry any links, also ones
  a join left proven for some bounds only.
- **`copied_link_sound`.** The same for a shared borrow through a shared
  holder. The kernel copies the reference: the new loan keeps the copied
  loan's footprint and its links, and no live link to the holder. The copy
  is the reference in the holder, so it descends from what that reference
  descends from, and `borrowedHistory` is its history unchanged.
- **`borrow_linkSound`, `borrow_frame`.** The loan a borrow records through
  a holder with one source has the invariant under `borrowedHistory`, with
  neither the tree nor fact 1, and every other holder keeps it.
  `reborrow_linkSound` below is the borrow through a holder with any number
  of sources, which is the step of `Recorded`.
- **`outlive_linkSound`.** A holder that outlives an ended loan keeps the
  invariant under `endedHistory`, whether `remove_place` retires its links to
  that loan or drops them.
- **`recorded_kept`.** Every state of `Recorded` has the invariant for every
  held reference. It has no live link to a holder without a loan, and no
  reference that descends from a live loan of such a holder. The last two
  keep a later loan of a holder apart from the one that ended there. The
  tree and fact 1 are hypotheses: the borrow through a holder with several
  sources and the join need them. The borrow step gives it a live holder
  and a destination that is not possibly live, and `recorded_tracked`
  turns those into a held reference and a holder with no loan.
- **`recorded_access_untouched`, `recorded_write_unread`.** The two access
  theorems below for those states. They assume nothing about links, and
  their exception is a descent in the history of the path the run took.

## A join keeps the link invariant

Two paths meet and `merge` joins the loans each holder has. A run took one
of the paths. On it the reference in a holder points to one cell, which a
source of that path's loan names; the joined loan has the sources of both.

- **`joinParents_left`, `joinParents_right`.** A joined link that is proven
  for the cell a path's reference points to names the loan of a link that
  path had, proven for that cell. A link only one path proved stays proven
  for the sources of that path that overlap no source of the other
  (`exclusive_bounds`). Two bounds that stand for one cell of the storage
  overlap (`denoting_overlaps`), so such a bound stands for no cell the
  other path's reference points to. Facts 1 and 2 and the tree carry this.
- **`joinLoan_left_sound`, `joinLoan_right_sound`.** The loan `merge`
  records has `LoanSound` for the reference of either path.
  `merge_left_sound` and `merge_right_sound` add the holders only one path
  has a loan for.
- **`joinLoan_sources`, `joinLoan_distinct`, `joinLoan_live`.** The joined
  loan has the sources of both paths and no other, each once, and its live
  links name holders that hold a loan after the join.
- **`joined_holder_left`, `joined_holder_right`.** The holder a join leaves
  (`Holder.joined`) has the sources and the links of the joined loan and
  the reference the run brought. It keeps `LinkSound`, and it is `Sourced`
  (`joined_sourced_left`, `joined_sourced_right`). The access theorems ask
  no more of the accessing holder, so they apply after the join with no
  link assumption, whatever sources it left. The holder may have had
  several sources before the join. Where both paths leave one source, the
  joined loan is the loan the holder had (`joinLoan_single_left`,
  `joinLoan_single_right`). `joined_write_vacuous` and
  `several_sources_descend` are such accesses.
- **`backedge_sound`, `backedge_sources`.** `validate_merge` accepts a
  backedge only where each loan of the loop entry equals the loan the
  backedge brings. Every link of the entry loan is then a link of that
  loan, so the entry loan has the invariant for the reference the backedge
  brings, and the next iteration starts from it. The two have the same
  sources where the entry's are distinct, as `normalize_sources` leaves
  them. `widen_exact` changes `exact` alone, which no modeled reader reads.

**The history at a join.** The invariant is not kept under the history of a
path alone. `vacuous_parents` takes a link to a holder that has no loan on
a path as proven there, and the joined link then stays proven for every
source. On that path the reference descends from no loan of that holder.
`vacuous_join_countermodel` is the case: `let k = &mut *w; let h = &mut
k.x;` joined with `let h = &mut w.x;`.

This is no kernel defect. On the path without a loan, the holder holds no
reference, so its loan covers no cell there, and a link to it can excuse no
access that touches one. `merge` leaves a local live only where both paths
did, so the holder cannot be read and can only end, which retires the link
(`recorded_vacant_dead`).
The join theorems are therefore stated under `joinedHistory`: the history of the path, where
in addition every reference counts as descending from the live loan of a
holder that holds a loan after the join and held none on this path. The
definition reads which holders hold a loan on each path and no link. That
a holder with no loan on a path holds no reference there is what the
ledger of `Recorded` says; the next section derives what follows from it.

## A join inside `Recorded`

A ledger lists the references the run holds, each with its loan (`held`),
and the loans that hold no reference (`vacant`). A join makes the second
kind. `merge` keeps one state and reads the other. A holder with a loan in
one of them only has that loan after the join: the kept state's loan
stays, the other state's loan is pushed again. A run that came by the path
without it holds no reference there, so its ledger lists the loan with no
cell and no source the reference came by.

`Ledger.joinLeft` is the ledger after `merge` for a run that came by the
kept state and `Ledger.joinRight` for a run that came by the other. Each
keeps the references of its path and gives every one the loan
`mergeLoan` leaves its holder. `Recorded.joinLeft` and
`Recorded.joinRight` join a reached state, the path the run came by, with
a state that is `Static`, the other path.

A ledger has two histories. `anc` is the one the links are read by: a
borrow and an end move it, and a join widens it to `joinedHistory`. `path`
is the history of the path the run took: a borrow and an end move it the
same way, and a join leaves it alone.

- **`held_merge_left`, `held_merge_right`.** What a join leaves one
  reference of the path the run came by, whether or not the other path has
  a loan for its holder. It points where it pointed, it is `Sourced`, it
  has the invariant under `joinedHistory`, and its live links name holders
  with a loan on one of the paths. They lift `joined_holder_left`,
  `joined_holder_right`, `joined_sourced_left`, `joined_sourced_right` and
  `joinLoan_live`, and add the two cases with a loan on one path only.
- **`kept_meet_left`, `kept_meet_right`.** The ledger after a join has
  all that `recorded_kept` states (`Kept`), for either run. The path the
  run came by is `Kept`, and the other is `Static`.
- **`joinLeft_widened_empty`, `joinRight_widened_empty`.** A holder with
  no loan on the path the run came by holds no reference after the join.
  The run holds the references of its path, and a ledger lists a loan for
  every reference. This was the assumption `joinedHistory` rested on.
- **`Kept.empty`.** The holder of a vacant loan holds no reference, in every
  reached state.
- **`Kept.real`.** Between two held references `anc` says no more than
  `path`. What a join adds to `anc` is a descent from the live loan of a
  holder that had none on this path. Such a holder is vacant, and a held
  reference is not. So the exception of the access theorems, which speaks
  of a loan that covers a cell, is a descent on the path.
- **`joinLeft_loans`, `joinRight_loans`.** Both ledgers list the loans
  `mergeLoans` records: there is one kernel state after a join. For the
  kept run the two lists are equal. For the other run they have the same
  loans, where the kept state is `Static` and the other is reached. Each
  then has one loan for a holder (`Static`, `recorded_distinct`), which is
  what the proof needs (`joinRight_loans_distinct`).
- **The other steps.** A borrow goes through a held reference into a
  holder with no loan (`reborrow_linkSound`). A holder ends whether or not
  it holds a reference; the links to its loan are retired or dropped as
  before (`outlive_linkSound`), and it may then be a destination again.

`joinedHistory` is no longer an assumption about the states the model
reaches. It is the reading of `anc`, and `Kept.real` shows that it adds
nothing between references the run holds.

## The path the run did not take

A run came to a join by one of its two paths. The step used to ask a run
of the other path as well: `Recorded` of its state, in this same memory,
with a cell for each borrow on it. The kernel asks no such thing. `merge`
joins the loans of the other state whether or not this memory could run
that path. Where a place on that path names no cell in this memory, no
such run exists, the ledger after the join was no state of `Recorded`, and
the access theorems said nothing of what follows.

The step now asks `Static` of the other state. It is stated of the loans
the kernel has there and of the locals it has as possibly live:

- the cut of every source of every loan is the first shared dereference;
- a live link names a holder that has a loan;
- no two loans have one holder;
- a holder with a loan is possibly live.

The first two are what `Kept` says of the loans and the last two what
`Tracked` says of the bookkeeping. `Static` names no world, no memory, no
cell, no reference a run holds and no history, and Lean decides it by
computation.

- **`kept_meet_left`, `kept_meet_right`.** `Kept` after a join from `Kept`
  of the path the run came by and `Static` of the other, in a memory that
  is `Unique` and `Lent`. They use the first two parts of `Static`.
- **`tracked_meet_left`, `tracked_meet_right`.** `Tracked` after a join
  from `Tracked` of the run's path and `Static` of the other. They use the
  last two parts. That a live holder has a loan is not asked of the other
  path: a holder that is live after the join was live on the run's path.
- **`recorded_kept`, `recorded_tracked`, `recorded_access_untouched`,
  `recorded_write_unread`.** As before, for the larger set of states.
- **`joinLeft_reads`, `joinRight_reads`.** The join reads the other path
  through its loans and its two sets of locals alone. Two ledgers that
  agree on those give one ledger after the join, whatever references and
  cells they list. `Ledger.untaken` is a state written with no reference
  and no cell (`joinLeft_untaken`, `joinRight_untaken`).
- **`recorded_static`.** Every reached state is `Static`, in any memory:
  the proof takes neither `Unique` nor `Lent` and reads no cell.
  `linked_entry`, `linked_borrow`, `linked_finish`, `linked_meet_left` and
  `linked_meet_right` are its steps for the first two parts, and
  `recorded_tracked` gives the other two. `kept_static` is the same from
  `Kept` and `Tracked`.
- **`recorded_join_left`, `recorded_join_right`.** The join of two reached
  states, which was the rule before, is a case of the new one. Nothing
  that rule reached is lost (`both_recorded`).

**What this covers today.** No program the kernel accepts that the model
did not cover before. The fragment's places are fields and dereferences,
and in a memory typed for the program each of them names a cell on every
path, so a run of the other path exists and the two rules reach the same
kernel states. The model has no types, so this is a reading and no
theorem. What changed is the model: `static_join_unreached` is a memory
where a place of one arm names no cell, the rule before reaches no state
with that arm's loan, and the new rule covers the access after the join
(`static_join_recorded`, `static_join_untouched`).

**What it is for.** Binding `Recorded` to control flow needs an induction
along one run. At a join that induction has the state of the edge the run
came by and needs the state of the other edge, which no run of this
memory gives. `Static` speaks of that state alone. The same holds once a
place may name a cell in some memories only, as the payload of a variant
or an index does.

**What stays trusted.** That the state the kernel has on the other edge is
`Static`, and that the loans the kernel holds after the join are the loans
of the run's ledger joined with that state: the model does not say which
two states meet. Of the four parts, the third holds of a kernel state by
its form: the loans are a map by holder, which the runner pins. `Static`
is decidable, so it can be checked on the two states of each `merge` of a
real program; nothing here does. The other
items are unchanged and are listed under "What the model does not cover":
the transcriptions of the kernel functions, which the runner pins as text,
that `put` admits a destination only where the model's ledger has it as
not possibly live, backedges inside `Recorded`, and `Unique`, `Lent`,
`Stable` and ownership, which are hypotheses.

## Distinct holders and liveness

A vacant holder has a loan and no reference. A read through it would find
anything, and a borrow into it would leave it two loans. The kernel refuses
both by liveness, and the model now keeps what the kernel keeps: the ledger
lists the holders the kernel has as live (`live`) and as possibly live
(`maybeLive`), and each step moves them as the kernel text does.

The borrow step of `Recorded` asks what `Op::Borrow` asks:

- the holder the place goes through is live (`access`);
- the destination is not possibly live (`put`).

It does not ask that the run holds a reference in that holder. The step
takes either a held reference, or a vacant loan with any source and any
cell for what the read finds. It does not ask that the destination has no
loan either.

`Recorded.entry` asks that no two entry loans have one holder. The kernel
has it so: its loans are a map by holder.

- **`recorded_tracked`.** Every reached state has four things (`Tracked`),
  with no memory, no link and neither the tree nor fact 1:
  no two loans have one holder; a live holder has a loan; a holder with a
  loan is possibly live; a vacant holder is not live.
- **Why a join keeps them.** A holder is vacant after a join where the
  path the run came by had no loan for it, or a vacant one. It was not
  live on that path: a live holder has a loan, and a vacant holder is not
  live. `merge` keeps a local live only where both paths did, so it is not
  live after the join. It is possibly live, since the path that had its
  loan left it so. `tracked_meet_left` and `tracked_meet_right` are the
  two runs. Of the other path they take `Static`: one loan for a holder,
  and a holder with a loan is possibly live.
- **`recorded_live_held`.** A place that passes the liveness test of
  `access` goes through a holder that holds a reference. The case of a
  vacant holder does not arise. This is what `recorded_kept` uses at a
  borrow, and it is why the accessing holder of the access theorems is a
  held reference.
- **`recorded_put_fresh`.** A destination that `put` admits has no loan,
  vacant or not.
- **`recorded_vacant_dead`.** A vacant holder is not live and is possibly
  live: it is not read, not borrowed through and no destination. It can
  only end, and `forget` then clears both bits (`vacant_reuse_recorded`).
- **`recorded_distinct`.** One loan for a holder in every reached state.
  The list of loans stands for the kernel's map, and `joinRight_loans`
  needs no hypothesis beyond a reached state and a `Static` one.

This also closes a gap on the other side. A run that came by the path
with `k` holds a reference in `k` after the join. The kernel refuses a
borrow through it all the same, and so does the step: `k` is not live in
either ledger (`vacant_dead`).

## The walk through a holder with several sources

`walk_origin` steps through a holder and leaves one pending path for each
source of its loan. Each path carries the live link to the holder and the
links of the loan as `along` reads them for that source. At the end of a
path `finish_path` joins its links into the links of the paths ended before
it, with the same `join_parents` that `merge` uses: the alternatives are
the paths, and the sources of an alternative are the ends of its paths. The
place then has the end of every path as a source, each origin once
(`normalize_sources`), and the joined links. The test of `access` takes a
link as an excuse where `Parent::covers` calls it proven for the source it
tests.

The run took one path: the reference came by one source of the holder.

- **`joinParents_covers_left`, `joinParents_covers_right`.** The join read
  on names. A joined link that `covers` calls proven for a source of one
  alternative names the loan of a link that alternative had, proven for
  that source. The proof reads no memory. It needs the cut of every source
  (`WellCut`), which makes `bound_covers` transitive
  (`boundCovers_trans`), and that a bound which covers a source overlaps
  it (`boundCovers_overlaps`): a link only one alternative proved stays
  proven for bounds that overlap no source of the other.
- **`walkPaths_from`.** `finish_path` across the paths of a walk: a link of
  the place that is proven for the end of one path names the loan of a
  link that path gathered, proven there. A link that only other paths
  proved is proven for no source this path brings. It is stated for
  whatever links the step left on each path, so it holds of an access and
  of a shared borrow form alike.
- **`place_link_sound`.** The walk through a holder with several sources
  keeps the invariant. Of the links of the place, one that can excuse and
  is proven for the end of the path the reference came by names the
  holder's loan or a loan the reference descends from. `resolvePlace_source`
  shows that this end is a source of the place, so the test asks it.
- **The access theorems** take `h.place rest` with every source of the
  holder and assume `Holder.Sourced`. A holder with one source is
  `Sourced` where the source has its cut (`sourced_single`), and its walk
  is the one path modeled before (`resolvePlace_single`).
- **`shared_link_sound`.** The walk of a shared borrow form through such a
  holder keeps the invariant too. The step decides once, for the loan,
  whether it copies. Through an exclusive holder it does not, and each
  path gathers what a path of `resolve_place` gathers. Through a shared
  holder it copies the reference: each path has the footprint of the
  copied loan, every source of it, and the links of that loan along the
  path's own source (`copiedLinks`). The copy is the reference in the
  holder, so on the path the reference came by `copied_link_sound`
  applies, and the footprint excuses nothing whatever it lists. Each path
  then ends by itself: one that read a stored shared reference keeps no
  links, and `finish_path` leaves no link proven for its end.
- **`reborrow_linkSound`.** A borrow through such a holder records a loan
  with the invariant under `borrowedHistory`, in every form: exclusive,
  shared through an exclusive holder, and shared through a shared holder.
  Its sources are the ends of every path, the same for every form
  (`borrowLoan_sources`), and its links the joined ones (`reborrow_loan`);
  the new holder is `Sourced` (`reborrow_sourced`) and points to the cell
  the place names (`reborrow_names`). `permits_covers` takes the
  invariant's "proven for the cell" to `covers` of the storage name of that
  cell. `borrow_frame` and `outlive_linkSound` were stated for any holder
  and apply as they are.
- **`reborrow_from`.** Where the links of that loan come from: a live link
  to the holder only where the borrow did not copy, the footprint only
  where it did, and otherwise a loan that a link of the holder's loan
  names. So no shared borrow form makes a live link to a shared holder.
- This borrow is the borrow step of `Recorded`, in every form.

**Why the join is read on names here.** `joinParents_left` and
`joinParents_right` speak of the cell a storage name names: two bounds that
stand for one cell of the storage overlap, by the tree. The end of a path
that reads a stored shared reference is a referent name, and the tree says
nothing of referents. `twin_referents` has `w.r` and `w.q` point to one `T`:
a link proven for `*w.r` alone is `Permits` for the cell that `*w.q` names
too, and the alternative with `*w.q` had no such link. The test never asks
that. It asks `covers` of the name `*w.q`, which is false. So the walk uses
the name reading, and the cell reading is used where the invariant is asked,
at a holder that points into storage.

This is no kernel defect: the step holds. `inherited_walk_countermodel` is
what `finish_path` is for. With the links of the paths taken together, as
`inherit_parent` takes the links along one path, a link one path gathered
would excuse the ends of the others.

Outside these steps the invariant stays a hypothesis; "What the model does
not cover" says which steps those are.

## The loans `access` tests

The access theorems ask that the test admits the access against a loan.
The kernel does not run the test against every loan. `Loans::push` lists
the holder of each loan it records in a root index (`index_sources`):
under the root of every source of the loan, and under the root of every
source of each footprint a retired link of it keeps, in `mutable_targets`
as well where the loan, or the footprint, is exclusive. A footprint is
listed at the kind it retired with, so a shared loan is listed as
exclusive for the footprint of an ended exclusive one. `access` takes the
roots of the sources of the place (`source_origins`), asks `for_target`
for the holders listed on each, the exclusive entries only for a read,
and runs the test against those candidates alone.

- **`root_filter`.** A loan the test refuses for `h.* ++ rest` has a
  footprint, its own or a retained one, exclusive unless the access
  writes, with a source on the root of a source of the place.
  `root_filter_candidate` reads it on the index: the loan is a candidate.
- **`crossed_root`.** Every storage the access crossed is on the root of a
  source of the place. `crossed_conflicts` is a test apart from the
  sources, and the index has no entry for a crossed storage. `name_cut`
  takes the storage from the path that ends in a source, on its root, and
  `normalize_sources` keeps a source of every origin. So a refusal by the
  crossed storage alone has a candidate too.
- **`candidates_admit`.** An access the test admits against every
  candidate passes it against every loan. This is the `admitted` premise of
  `recorded_access_untouched` and `recorded_write_unread`, for every held
  loan at once.

None of them takes a hypothesis: not `Unique`, `Lent`, `WellCut`,
`Sourced`, `LinkSound` or `Kept`, and no reached state. A refusal is an
overlap, an overlap is on one root (`overlapsBound_root`), and neither the
walk nor `normalize_sources` loses a root. `conflictsAt_footprint` is the
step for one source, `nameCutScan_root` and `endName_storage_root` the one
for one path.

| Part | Kernel text |
| --- | --- |
| a refusal is by a source or by a crossed storage | the conflict test of `access`: `conflicts` over the sources no live link excuses, `crossed_conflicts` over the crossed storages |
| each branch of `conflicts_at` is an overlap with the loan's sources or a retired footprint, at its kind | `conflicts_at`, `overlaps_bound`, the `overlaps` of `Storage` |
| a crossed storage is on the root of the end of its path, which is a source of the place | `name_cut`, the end of a path in `walk_origin`, `finish_path`, `normalize_sources` |
| `push` lists the holder under the root of each footprint, at its kind | `Loans::push`, `index_sources`, `get_or_default` |
| the candidates are the holders listed for the roots of the sources | `source_origins` with `dedup_adjacent`, the candidates of `access`, `for_target` |

The candidates of `access` have two more parts: under a write of a view
owner the holders with a link into the local it writes, and the holders
listed for the local root of a live link of the access. Both are local
roots, which no source of the fragment has; they add candidates and take
none away.

### Keeping the root maps in step

`Indexed` says that for every root and holder, each map lists the holder
exactly when `values` has a loan there and `Loan.indexed` holds for that
map. A map is modeled by its lookups. A set is a list read by membership.
The two independent maps can process the sources separately.

- `indexed_empty`, `Indexed.remove`, `Indexed.push` and `Indexed.removePlace`
  establish the invariant from the empty table through any sequence of
  these updates. Removal erases the holder for every footprint of the
  stored loan. Repeated erasures agree, including when a shared source
  and an exclusive retired footprint have the same root. Replacement
  removes the old entries first, then indexes the loan `prune_covered`
  leaves, the same loan that goes into `values`.
- `Indexed.candidates` identifies membership in the union of the
  `for_target` results with a stored loan satisfying `Loan.candidate`.
  `Indexed.admits` applies `candidates_admit` to each value. If the
  conflict test passes for every listed value it passes for every value.
- `indexed_ledger_admits` transfers that conclusion to a ledger given
  agreement by holder. `Along.admits` supplies both invariants.

### Following values by holder

`Agrees` compares the entire modeled loan by equality, including the
order of links and sources, for held and vacant loans. `recorded_along`
constructs a table alongside every `Recorded` ledger. `Along.sound`
proves both `Indexed` and `Agrees` for any such sequence of table steps.

- The parameter loop in `check_function_body` pushes loans with no
  parents into an empty table. `Loans.extend` models that sequence of
  pushes. The kernel also calls `extend` inside `widen_exact` on an
  existing loop entry. The proof of parameter entry uses no widening.
- At the common `Op::Borrow` and `Op::SliceBorrow` push, the source
  lookup finds the loan of the accessing holder. `recorded_put_fresh`
  rules out overwriting an existing loan. The ledger's `borrowLoan`
  already includes the pruning that `push` applies to `borrowInput`.
- For whole locals only the equal holder is within the ended place.
  `Loans.endLocal` removes it. `Loans.visitChild` visits just the
  remaining loans with a live link to it, removes each, applies
  `retire_parent` or `drop_parent` and pushes it again. The result
  after pruning equals `endChild`, also for a vacant child.
- At a reachable join `Agrees.merge` assumes both incoming sets of
  loans are active. In this fragment `loan_active` returns true because
  no holder has a variant projection. The absence pass removes nothing
  and the right loop skips nothing. Each iteration reads the evolving
  left table and pushes the joined loan. Distinct keys ensure that the
  read still sees the original left value (`values_loop`). The result
  agrees with both run directions, including loans on only one side.
  The untaken side supplies a snapshot of its `Static` loans. Rebuilding
  it with pushes could prune a covered link in a left-only loan that
  the join leaves untouched. `Static` makes no promise about pruning.

The model enumerates the map in ledger key order (`Agrees.enumerate`).
It assumes ordinary maps and sets, completed operations and correct
selection by the holder and parent indexes. It computes that selection
by scanning the values. Maintenance of those indexes and the effect
map, success of kernel unwraps, and the correspondence of checked bodies
and control flow with these steps remain outside the proof.

## What is proved

The cut:

- **`cut_separation`.** The overlap the cut removes is no overlap in memory.
  If `holds_reference(a, b)`, no cell of the storage of `a` is reached from
  `b`. Facts 1 and 2 carry it.
- **`resolvePlace_wellCut`.** The typed walk keeps the cut at the first shared
  dereference of every path, and a crossed storage is a storage name.
  `holdsReference_storage` shows that `holds_reference` then says what its
  comment says.

The test with links:

- **`admitted_access_untouched`.** An access the test admits touches no cell
  that a live exclusive loan covers, unless the accessing reference descends
  from that loan. The access is a read or a write of `holder.* ++ rest`. It
  touches the cell of every reference it dereferences, the cell it ends at
  and everything reached from there. The holder's loan may have any number
  of sources, and so may the loan it is tested against.
- **`admitted_write_unread`.** A write, a move or an exclusive borrow the test
  admits changes no cell that a live loan may read, with the same exception.
  This is the side that accepts `let t = w.r; w.r = t;`.
- **`retired_access_untouched`, `retired_write_unread`.** The same for an
  ended loan whose footprint a live loan retains. The exception is a
  reference that descends from the live loan or from the ended one.
- **`pruned_access_untouched`, `pruned_write_unread`.** The loop rule keeps
  the restriction it drops. After `prune_covered` has removed a retired link,
  the carrier's own sources stand in for its footprint.
- **`unlinked_access_untouched`, `unlinked_write_unread`.** With no links on
  the accessing holder the exception is empty. These are the statements the
  model had before it had links.
- **`external_write_same`, `body_stable`, `body_access_untouched`.** A
  reference write that `check_external_write` accepts writes back what the
  slot already holds, so fact 2 is a consequence of the kernel check.

Covering in memory:

- **`boundCovers_sound`.** `bound_covers` is containment: what the inner
  bound stands for, the outer bound stands for. The cut is what makes it so.
- **`covers_permits`.** A link that `Parent::covers` calls proven for a source
  is proven for every cell the source stands for.
- **`coveredRetired_inside`.** A retired link that `covered_retired` prunes
  has its footprint inside the carrier's own sources, held as strongly.

Every result depends on `propext` and `Quot.sound` at most.

## What the three facts do not carry

The proof needs four things the paragraph in `docs/ir.md` does not name.
None is a defect of the kernel rule.

- **`Unique`: exclusive storage is a tree.** Each cell of the storage has one
  name that crosses no shared dereference. Prefix overlap rested on this
  before the cut, and the cut does not change it. `cut_separation` does not
  use `Unique`; the access theorems do, for names that both stay in the
  storage.
- **An exclusive loan and a write name storage.** Their path crosses no shared
  dereference. velvalia's typing refuses the rest; the model takes it as a
  hypothesis (`gOwned`, `kOwned`, `target`).
- **`WellCut`: the cut is the first shared dereference.** The model proves it
  is kept by `resolve_place` and assumes it of each loan's sources.
- **`Sourced`: the reference came by a source of its loan.** It holds of a
  holder with one source, and a join and a borrow keep it
  (`joined_sourced_left`, `joined_sourced_right`, `reborrow_sourced`). It
  is proved for every held reference of `Recorded`.
- **`LinkSound`**, for loans that `Recorded` does not reach. See above.

## `bound_covers` before a3d1f352

a3d1f352 put the cut into `bound_covers`. Before it, `Parent::covers` had the
cut spelled out and `covered_retired` alone used the text without it. The
model answers what that text could do.

- **It admitted nothing wrong in this fragment.**
  `old_pruned_access_untouched` and `old_pruned_write_unread` are the two
  loop rule theorems for the old text. The two texts differ only where the
  footprint is inside a referent (`old_text_agrees_on_storage`). An exclusive
  loan names storage, and a write changes storage only, so no access that
  could conflict with such a footprint exists.
- **Its reason was false.** The loop rule says an accessor meets the
  carrier's own sources instead. `old_text_uncovered`: the old text says
  `*w` covers `*w.r`, and the referent is no cell of `*w`.
  `old_text_prunes_referent` is a link the old text dropped and the new text
  keeps.
- **It rested on typing, and the new text does not.**
  `old_text_untyped_control` drops the hypothesis that an exclusive loan
  names storage: an ended exclusive loan on `*w.r`. The old text prunes its
  link and the test then admits a read of `*w.r`; with the cut the test
  refuses. No program has such a loan. A guard holds a shared loan, and the
  borrow word supplies its exclusion.
- **The excuse needs the cut for the same reason.** `old_covers_unpermitted`:
  read with the old text, a link proven for `*w` alone would count as proven
  for `*w.r`, which none of its bounds stands for. No kernel had that reading.

## Controls

`ReferentCutControls.lean` has one parameter `w: &mut W` with
`W { r: &T, x }`. Each control drops one thing, keeps the rest, and shows an
access the test admits that touches a cell a loan covers.

| Theorem | Dropped | Program |
| --- | --- | --- |
| `fact1_countermodel` | fact 1: `w.r` points at `w.x` | `let t = w.r; let e = &mut *w;` and a read of `*t`. `fact1_old_rule_refuses`: the rule before the cut refused it |
| `fact1_write_countermodel` | fact 1 | the callee of `origin_parameter_self_reference`: `let t = w.r; w.x = 5;` and a read of `*t` |
| `fact2_countermodel` | fact 2: the body stored `&w.x` in `w.r`, which `check_external_write` refuses | a copy made after the write, read beside `let e = &mut *w` |
| `fact3_counterexample` | fact 3: the test without `crossed` | `let e = &mut w.r; let x = w.r.a;` (`origin_parameter_storage_reborrowed`). The full test refuses it by the crossed storage `w.r` alone |
| `link_countermodel` | the link invariant: a proven link to `e` on a reference that was not borrowed through `e` | a read of `w.x` through that reference beside `let e = &mut *w` |
| `retired_counterexample` | the retired branch of `conflicts_at` | `let k = &mut *w; let g = &mut k.x;`, `k` ends, and `w.r` is read through `w`. The full test refuses it by the footprint of `k` alone |
| `stale_link_countermodel` | `retire_parent` at the end of a holder: the link of `g` to the ended `k` stays live | `let k = &mut *w; let g = &mut k.x;`, `k` ends, `let e = &mut *w` takes its holder, and `*g` is written. The link now names `e`. With the link retired, as the kernel leaves it, the test refuses the write |
| `copied_footprint_names_no_loan` | the restriction of the invariant to links that can excuse | `let s = &*w; let t = &s.x;`. The footprint `t` keeps of `s` is proven and names no loan `t` descends from |
| `vacuous_join_countermodel` | `joinedHistory`: the join under the history of the path alone | `let k = &mut *w; let h = &mut k.x;` joined with `let h = &mut w.x;`. On the second path `h` carries a proven link to `k` and descends from no loan of `k` |
| `flattened_join_countermodel` | `exclusive_bounds`: a join that keeps a link proven for every source | the first path joined with `let k = &mut w.x; let h = &mut w.r;`. `k` holds a loan on both. A link proven for `w.r` is no descent on the second path |
| `sameSet_needs_distinct` | distinct sources at a backedge | `same_set` accepts `[w.x, w.x]` against `[w.x, w.r]` |
| `inherited_walk_countermodel` | the join in `finish_path`: the links of the paths of a walk taken together | `let k = &mut w.y; let h = &mut k.b;` joined with `let h = &mut w.x; let k = &mut h.a;`, and a write of `*h` on the second path. `h` has a link to `k` that only the first path proved, and `k` reads `w.x.a`. The kernel walk keeps the link proven for `w.y.b` alone and the test refuses the write |
| `twin_referents` | the join read on names: `joinParents_right` asked of a referent name | `w.r` and `w.q` point to one `T`. A link proven for `*w.r` alone is proven for the cell `*w.q` names, on an alternative that had no link. `covers` of `*w.q` is false |
| `vacant_borrow_countermodel` | the liveness test of `access` at a borrow | after the join of `join_recorded`, `let f = &mut *k` on the path that never assigned `k`. The read finds a reference to `w.r`. The state is not `Kept`, the test admits a write through `f` beside the loan of `w` by the link the loan of `k` carries, and `f` descends from no loan of `w` on the path |
| `retained_crossed_refused` | the kind a retired footprint is listed at: `push` passes the kind of the carrier where it passes `old.mutable` (`Loan.carrierIndexed`) | `let k = &mut *w; let s = &k.x;`, `k` ends, and `*w.r` is read through `w`. The test refuses the read against `s`; that index lists `s` for no root of a read, and its candidate scan admits it |
| `repeated_holder_countermodel` | distinct holders at entry | two entry loans of one holder. The lookup by holder finds the first alone, and the two ledgers after a join of that state with itself list different loans |
| `static_join_unreached` | the `Static` side of a join: the rule with a run of both paths (`RecordedBoth`) | `let s; if c { s = &*w.r }` in `nullMem`, where `w.r` holds no reference, for a run that skips the arm. `*w.r` names no cell. No state that rule reaches lists the loan of `s`, so the kernel's state after the join is none of them, nor is the state after `let t = &mut w.x` |
| `unstatic_join_countermodel` | one part of `Static` at a time | the state of that arm with a source of the loan of `s` that lacks its cut, with a live link to a holder that has no loan, with two loans for `s`, and with `s` not possibly live. `Static` refuses each. The first two joins are not `Kept`, and the last two are not `Tracked` |

The positives show the theorems are not vacuous.

- `copy_reborrow_admitted` and `storage_write_admitted` are accesses the cut
  admits and the rule before it refused.
- `reborrow_admitted` is `let f = &mut e.x` written beside `e`: the link
  excuses it, and `reborrow_descends` is the theorem saying `f` descends from
  `e`.
- `sibling_excused` is a write through one of two references that outlive the
  `k` they were borrowed through. The link each keeps to the ended loan
  excuses it. A footprint that names no ended loan, as a copied shared
  reference leaves, excuses nothing.
- `loop_rule_prunes` is a link the loop rule drops, with the read it still
  refuses.
- `borrow_records` and `finish_records`: the holders the controls write by
  hand are the ones the modeled `Op::Borrow` and `remove_place` record.
  `reuse_recorded` is the program of `stale_link_countermodel` with the
  kernel's links as a state of `Recorded`, and `reuse_history` its history.
- `copy_records` and `copy_recorded`: the same for a shared borrow that
  copies.
- `one_sided_join` and `one_sided_join_sound`: a join that leaves a link
  proven for the source of one path only. On that path the link is proven
  for the cell, the join theorem applies, and the reference descends from
  the loan.
- `joined_write_vacuous`: after the join of `vacuous_join_countermodel`, a
  write through `h` beside the loan kept for `k`. `admitted_write_unread`
  applies with no link assumption and gives the exception of
  `joinedHistory`.
- `join_recorded`: that join as a step of `Recorded`. The run that never
  assigned `k` holds `h` and `w`, and the loan of `k` is vacant. The run
  that came by the other path holds all three. Both ledgers list the loans
  `mergeLoans` records.
- `vacant_write_recorded`: the same write in that state. The test admits
  it beside the vacant loan, `anc` says `h` descends from `k`, `path` does
  not, and `k` holds no reference. Beside `w`, `recorded_write_unread`
  gives a descent on the path.
- `vacant_reuse_recorded`: the vacant loan ends at instruction 7 and `let
  e = &mut *w` takes its holder. The run holds what it holds in
  `reuse_recorded`, and the test refuses a write through `h` beside `e`.
- `vacant_dead`: liveness after that join. `k` is not live and is
  possibly live, in the ledger of either run; `h` and `w` are live. A
  borrow into `k` would leave it two loans. Once its loan ended it is no
  longer possibly live.
- `static_join_recorded`: the join of `static_join_unreached` with the
  state of the arm taken as `Static`, which Lean decides. The ledger after
  it is a state of `Recorded` in `nullMem`, whichever state `merge` keeps:
  the run holds `w`, the loan of `s` is vacant, and `s` is not live and is
  possibly live. `let t = &mut w.x` is a step after it. `arm_state` shows
  that the state is what the modeled `Op::Borrow` leaves, whatever cell a
  run of the arm would give `s`.
- `static_join_untouched`: `w.y = 1` after that. The test admits it
  against every loan, and `recorded_access_untouched` gives that it
  touches no cell `t` covers.
- `both_recorded`: every state the rule with a run of both paths reached
  is a state of `Recorded`.
- `backedge_restored`: the loan of `loop_rule_prunes` equals its entry loan
  once the link is pruned, and differs from it with the link.
- `several_sources_admitted`: `let k = &mut *w; let h = &mut *k;` joined
  with `let k = &mut *w; let h = &mut k.x;` leaves `h` the sources `*w` and
  `w.x`. A read of `h.r.a` beside the loan of `k` follows both, the link to
  `k` excuses each end, and without it the test refuses by the storage
  `w.r` that the path of `*w` crossed. `several_recorded` is that join
  and a borrow through `h` as steps of `Recorded`, and
  `several_sources_descend` is `recorded_access_untouched` for that read:
  `h` descends from the loan of `k` in the history of the path.
- `reborrow_records`: `let f = &mut h.r` through that holder records the
  ends of both paths and the links `finish_path` joined.
- `shared_reborrow_records`: `let t = &h.r` through that holder, whose loan
  is exclusive, records the loan of the exclusive borrow. `let t = &h.r.a`
  reads the stored `&T` on both paths and records no links.
- `copy_several_records`: the same holder with a shared loan
  (`shared_joined`, from `shared_recorded` and the join). `let t = &s.r`
  copies the reference: the loan has the ends of both paths, the footprint
  with both sources of the copied loan, its links, and no live link to
  `s`. `copy_several_sound` is `reborrow_linkSound` for that copy, with no
  link assumption, and the descent of the copy from `k` that its proven
  link states.
- `one_sided_copy`: a shared holder whose link to `k` only one path
  proved. `finish_path` leaves the copy that link proven for the end of
  that path alone. `let t = &*s` has the sources of the copied loan, and
  `prune_covered` drops the footprint.
- `retain_recorded`, `retained_crossed_refused`, `retained_root_filter`,
  `released_admitted`: the root filter on a refusal by a crossed slot
  alone. `let k = &mut *w; let s = &k.x;`, then `k` ends and `*w.r` is
  read through `w`, both as steps of `Recorded`. `s` is shared and keeps
  the exclusive footprint of `k`. The read crosses the slot `w.r`, which
  is inside that footprint, and the test refuses it against `s` by that
  slot alone: without the crossed storages it admits the read, since the
  cut takes the referent out of `*w`. `root_filter` and `crossed_root`
  give the root of the slot, the root of `*w.r`, the one source of the
  place, and the retained footprint, the only footprint of `s` a read asks
  for. In the twin `s` ends before the read, and no loan refuses it. The
  candidate scan refuses where the scan of every loan does, in both.
- `retained_reindexed` checks both maps after ending `k` and reinserting
  `s`, then checks that removing the last holder drops both root entries.
  `replacement_clears` reuses the holder on root 1. The read on root 0
  no longer lists it. Skipping the initial removal leaves it listed
  despite storing the same new value.
- `vacant_agreement` follows the direct borrow through a join with
  the path that borrowed through `k`. Its vacant loan survives. Ending
  `k` must rewrite the joined child. Removing `k` alone breaks agreement.
- `static_snapshot` exhibits a left-only loan with a covered link.
  The untaken map passes `Static`. The join preserves that loan, while
  pushing it into a fresh table would change it.

The runner also has Lean refute 60 weakened readings.

## What the model does not cover

- **Other ways a loan comes by links.** `Recorded` has `Op::Borrow`, the
  end of a loan and `merge`, and `backedge_sound` covers an accepted
  backedge for one loan. Moves and copies of a reference
  (`carried_provenance`, `rebase_parents`), calls, `ViewRange` and
  `DisjointMut` are outside.
- **Liveness beyond the three steps.** The model has the bits of a
  parameter at entry, of `put` at a borrow, of `forget` and of `merge`. A
  move ends a local and a write into a local sets its bits; those are
  outside with moves. `validate_merge` asks that a backedge restores both
  bits, which is outside with the backedge. `access` lets a whole local
  that is not live pass in its two cleanup modes; a borrow reads in mode
  0, and the cleanup of a holder is the end of it, which `Recorded` lets
  any holder with a loan do.
- **A holder inside a local.** The kernel keeps liveness by local. A
  reference stored in a by-value parameter is a holder at a place within
  that local, and the kernel tracks a moved or dropped place apart
  (`moved`). The model has neither: its holders are whole locals.
- **That a live holder has a loan.** `Tracked` has it for the holders of
  the ledger, and the steps of `Recorded` keep it. That the kernel records
  a loan for every reference a local comes to hold by other ways (moves,
  calls) is outside with those ways.
- **What a read of a vacant holder finds.** The borrow step lets it be any
  source and any cell with the kernel's loan. The model does not say what
  the engines hold in a local that was never assigned; it shows that the
  kernel never reads one.
- **Which two states meet.** `Recorded` joins a reached state with any
  state that is `Static`. The kernel joins the two ends of a branch; the
  model does not say which pairs those are or that the state on the edge
  the run did not take is `Static`. No induction over the
  kernel's own steps shows `Static` of a kernel state without a run, and
  no check of it on the joins of a real program is built.
- **A backedge inside `Recorded`.** `backedge_sound` speaks of one loan.
  Where the loans a backedge brings equal the entry's as lists, the next
  iteration is the run going on from its own ledger. `same_set` also
  accepts another order and, with repeats, another list; `Recorded` has no
  step for those.
- **Inactive loans.** A loan in a `VariantField` that the path's tags rule
  out is inactive, and `merge` turns two inactive loans into an absent
  reference. The fragment has no `VariantField`.
- **Whether a shared borrow may copy.** `copies_reference` also asks that
  the place is a `&T` and that a read of it is accepted. The model copies
  whenever the holder's loan is shared: its holders are locals, and no loan
  of the fragment names a local root. Where the kernel cannot copy the
  reference in a shared holder it refuses the borrow (`uncopied`); the
  model has no refused borrow.
- **Other shared borrow forms.** `Op::SliceBorrow` records the loan of
  `Op::Borrow`. `Op::ViewRange` takes its sources and links from the same
  two walks and makes every source inexact, which the fragment lacks.
- **Distinct links at a backedge.** `same_set` compares lengths and asks one
  inclusion. `backedge_sound` needs that inclusion only. `backedge_sources`
  needs distinct sources in the entry loan, which `normalize_sources`
  gives; that every recorded loan went through it is read from the kernel,
  not proved.
- **The bits as sets.** `Facts` packs the bits into words. The model
  reads a set of locals for them and does not model the words; the runner
  pins the eight methods.
- **One record, one ended loan.** `endedHistory` names an ended loan by its
  holder and its record. Two loans that ended with one record would share
  the name. On one path an instruction ends a holder's loan once. In a loop
  the same instruction ends a loan on every iteration; the kernel's reason
  that the record cannot meet itself is the comment on `RetiredLoan` (the
  backedge restores the entry loans). `backedge_sound` keeps the invariant
  across the backedge and does not show that.
- **What a descent licenses.** The theorems end at "the reference descends
  from that loan". That a descendant may use what its ancestor covers is the
  borrow discipline itself; nothing here relates it to the interpreter.
- **A retained loan in memory.** An ended loan that a live reference retains
  still covers its cells. That is the kernel's rule (`RetiredLoan`), and the
  model takes it as the meaning of a retired link. It does not derive the
  rule from memory.
- **Repeated links.** `join_parents` pairs a link with the first link of
  the other alternative that names its loan. The join theorems hold
  whatever the lists repeat. That no recorded loan and no place repeats a
  link is not proved; `same_set` at a backedge is where it would matter.
- **The rest of `access`.** The "uses reference storage frozen by" check
  and the view owner check concern local roots. The model also leaves
  `loan_active` and `loan_use` outside.
- **The walk.** `walk_origin` is modeled for one step through one holder
  with exact sources: a path for each source, each ending in parameter
  storage. Chains of local holders, where a pending path steps through a
  second holder, a copy at a later step of a path, the cycle guard
  (`Copied::stepped`) and absent references are outside. So is the branch
  for a stored copy (`stored`), which also ends its paths through
  `finish_path`; the runner pins the test that keeps the two modeled walks
  out of it. Of what the walk returns the model reads the sources, the
  links and the crossed storages, and not `effects`, `absent` or the
  uncopied loan. The model has the source a stored copy takes
  (`copiedSource`) and not the choice to drop its links.
- **Other source forms.** Inexact call bounds, partitions, `Index` and
  `VariantField` projections, and `Root::Local` and `Root::Static`.
- **Interior mutability.** Cells and guards. The borrow word separates them
  at run time, not this rule.
- **A parameter lent shared.** For `w: &W` fact 1 need not hold: `w.r` may
  point into `*w`. The rule is then safe because no exclusive loan or write of
  that storage exists, which the model does not show. Every root of the model
  is storage the caller lent exclusively or moved in.
- **The caller's side of fact 1.** `Lent` is a hypothesis about the entry
  memory. The conformance cases `origin_parameter_self_reference` and
  `origin_parameter_caller_exclusive` pin the caller's refusals; nothing here
  derives `Lent` from them. `Lent` covers everything reached from the
  referent, and the pinned cases cover the referent itself.
- **Fact 2 beyond one reference.** `Body` has writes of a single reference
  into parameter storage. Aggregate values, a write that clears a leaf, calls
  and intrinsics are outside. A contract that lets a callee replace a stored
  reference would end fact 2 and with it this proof.
- **The untyped walk.** `resolve_origin` names no cut. That no loan takes its
  sources from it is read from the kernel, not proved.
- **Scoped effects, the rest of control flow and the engines.**
  `state.effects.check`, what `merge` and `validate_merge` do beyond the
  loans (liveness, moves, tags, obligations), the re-check of a loop body
  after `widen_exact`, and any relation between the ghost memory and the
  interpreter or the native code.
