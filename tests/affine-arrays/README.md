# Consuming fixed arrays

Fixed arrays of affine elements support ordinary by-value `IntoIterator` and
array patterns. The original `tests/gap-census/desired/32-owned-array.vva` is
unchanged and returns 42 on native execution and independent interpretation.

## Checked representation

This changes trusted checker admission in `src/check/kernel.vva`: `place_type`
admits bounded array fields, and `access` requires an exact slot/ancestor when
cleanup or replacement overlaps a moved path. It is a trusted rule extension
and strengthening, despite reusing the existing operation vocabulary.

`field K` selects a struct field or an in-bounds slot of a fixed array. The
checker derives the element type and checks K against the declared array length.
The existing possible/definite moved-path sets record each consumed slot.
Literal sibling slots are disjoint; dynamic `index LOCAL` remains conservative
and cannot move an affine element. No runtime numeric cursor establishes slot
ownership.

Reads and transfers of the whole array require every slot to be initialized.
A slot move or strict drop consumes exactly that slot. Reinitialization through
its exact checked path restores it. Exact ancestry is non-strict: the same slot
and its literal ancestors qualify; a deeper target below a moved slot does not. Cleanup of a known ancestor skips absent
children and destroys remaining children in declaration order for one IR drop. A write or
cleanup through a potentially overlapping dynamic index cannot traverse an
absent owner. The raw dynamic-write control exercises this separately from reads.
The ordinary custom-Drop prohibition, loan checks, branch joins and loop
backedge rules remain in force. A normal return with a live array shell is an
E_IR refusal, so a producer cannot silently omit suffix cleanup.

Native presence flags are frame-local and use the same paths as other partial
aggregates. Array layout and call ABI are unchanged. The independent interpreter
uses element cells with presence state and checks array slot bounds separately,
including its authority traversal. There is no new trusted operation, parser
production, serialization variant or checker dependency on elaboration.

## Source lowering

Resolution and collection-for expansion are unchanged. A normal const-generic
library implementation supplies `IntoIterator for [T; N]` and returns the
existing `iter::IntoIter<T>`. `Vec::from_array` is an untrusted producer expansion:
construct an ordinary Vec, read each fixed slot, push it, then explicitly drop
the array temporary. Affine reads leave an empty shell; Copy reads preserve
the temporary elements and their drop has no owner effect. The ordinary owned iterator's optional cells own the
unvisited suffix. Break, return and explicit iterator destruction use that
existing source cleanup. There is no Copy, Clone or Default bound on elements.

The standard array trait implementation preserves Copy value behavior but
supersedes manual array `IntoIterator` implementations. An overlapping manual
impl is an `E_TRAIT` coherence error, not a higher-priority provider. Remove
it to use standard iteration, or implement custom iteration on a nominal
wrapper. Source controls cover both the overlap refusal and a wrapper whose
iteration differs from the standard array sequence.

Affine fixed-array patterns emit literal slots; Copy arrays and dynamic slices
retain their previous pattern lowering. Unnamed elements in a named array live
until its scope ends. Unnamed elements in a temporary end at the statement.
Separate patterns can consume different slots of the same local array.

This implementation emits conversion and partial-cleanup code proportional to
the fixed length and uses heap storage for iteration. Nested structural cleanup
scales with the product of the traversed extents. It does not introduce a
fixed-storage iterator or claim a performance improvement. Allocation follows
the existing VecPush allocation/trap path. Traps retain the
language's existing terminal, non-unwinding behavior; exact-once cleanup here
concerns normal control-flow exits.

## Reproduction and independent oracles

```sh
VELVALIA_GATE_JOBS=4 sh tools/bootstrap.sh
bash tools/affine-arrays-test.sh target/velvalia
VELVALIA_GATE_JOBS=4 tests/gap-census/reproduce.sh
# Optional host witness; Rust is not a compiler or native-gate dependency.
bash tests/affine-arrays/rust-oracle.sh
```

The focused harness independently attempts check, build, native run and
interpreter run, and executes every successfully built image. All ordinary source and
raw cases also live under conformance, so the mandatory hosted gate runs them
with default and optimized emission. The deliberate panic source lives beside
this harness and is checked directly on both execution routes. The harness adds unchecked
independent-interpreter controls; it never executes unchecked native IR.

Seventeen authored destructor traces use distinct byte identities, not just a
counter sum. They cover zero, one and many elements, early break, early return,
partial named/temporary patterns, return after partial consumption, branch
joins, nested arrays, Box storage, explicit iterator destruction and extraction
from the back. A 28-owner loop control alternates whole-array, slot and nested
field moves with whole-root replacement, checking flag resets across backedges.
Both engines must match the complete fixed trace, including
remaining-element order. Additional controls cover generic zero/nonzero lengths,
sequential slot patterns, Copy preservation, direct conversion, exact-slot
reinitialization and borrowing. Five raw zero-length-array controls distinguish
a live empty shell from a dead owner, including an independent out-of-bounds
slot refusal.

The optional Rust 1.97 adapter preserves each tested body and adds only
World/Stdout and entry wrappers. All original destructor inventories and exact
traces agree, including conditional `ABCEFD` and nested `AD|CB`; separate
first/middle/last, nested-false and replacement-before-move cases exercise the MIR partition
order. A separate unchanged, adapter-free `partial_drop_order.vva` asserts that
Rust and both velvalia engines first reach the **second** element's panic on
the branch retaining every element. Rust's panic status/format differs because
velvalia traps without unwinding; the selected failing destructor agrees.

The source lowering splits definite fixed-array owner drops into checked
`drop-if` operations: process intact runs and potentially moved slots from
right to left, preserve increasing index order within each intact run, recur
into partially moved array children, then retire the owner shell. A conditional
whole-array scope cleanup can find an absent owner. Elaboration refuses it with
`E_UNSUPPORTED` when whole and partial moves of that array reach it on
different paths. Whole-array replacement starts a fresh owner generation, as
exercised by the [loop replacement fixture](../conformance/affine_arrays/loop_flags.vva).
The refusal cases include the [original drop-order specimen](../conformance/fail/affine_optional_whole_root_drop_order.vva),
reversed branches, loop exits and a closure. The
[accepted neighbours](../conformance/affine_arrays/whole_or_partial_neighbors.vva)
move the whole owner on both branches or move a slot on both branches.

| Refusal | Checked diagnostic | Independent interpreter control |
| --- | --- | --- |
| Duplicate extraction | E_MOVE | M_USE_AFTER_MOVE |
| Read consumed slot | E_MOVE | M_USE_AFTER_MOVE |
| Strict drop after move | E_MOVE | M_DOUBLE_DROP |
| Forgotten suffix after break | E_IR | M_MISSING_DROP |
| Dynamic write through consumed owner | E_MOVE | M_USE_AFTER_MOVE |
| Out-of-bounds constant slot | E_TYPE | Not separately exercised unchecked |
| Slot zero of a zero-length array | E_TYPE | M_INVALID_IR |
| Moving a borrowed slot | E_BORROW | Not separately exercised unchecked |
| Duplicate pattern name | E_TYPE | Rejected before IR production |
| Manual array IntoIterator impl overlapping the library impl | E_TRAIT | Rejected before IR production |
| Whole-array use after partial move | E_MOVE | Not separately exercised unchecked |
| Partial move through custom Drop | E_MOVE | Not separately exercised unchecked |

The census's original inputs are untouched. Its updated tables include two
inherited e96d0009a successes (`swap-remove`, `vec-insert`). Relative to a fresh
replay on that parent, only desired `32-owned-array`, `owned-array-iterator` and
`affine-array-destructure` change.

## Future call contracts: design only

A later interface could describe owner state as `Dead | Live(I)`, with I an
initialized-slot set bound to the actual array owner, element type and extent N.
Full initialization is `Live({0, ..., N-1})`; a live empty shell is
`Live(empty)`; a consumed or dropped owner is `Dead`. This distinction also
applies at N=0. Extraction of k requires k in I and yields the element plus the
same owner in `Live(I minus {k})`. Reinitialization requires k absent and
consumes an incoming element to restore it. Cleanup consumes the shell and all
elements in I, transitioning to `Dead`.

The checker must derive extraction, restoration, cleanup and every exit-edge
post-state from actual operations under exclusive ownership, with no active
overlapping static or dynamic-index loan. A producer-written bool, count or set
cannot certify these transitions. Cross-call state should initially describe
whole-slot liveness; sub-slot partial state needs an explicit model. A statically
exact I and a runtime mask are distinct contracts with distinct proof obligations.

Partial state crossing calls requires a checker-verified IR call and ABI
contract validated at caller and callee boundaries, a concrete native
representation, and matching presence state enforced by independent
interpretation without trusting checker admission. Branches join possible
states; loops need a checked invariant or runtime witness for every iteration.
Unit identity must change when these promises change. Any producer or client
annotation is a checked obligation, never an authoritative ownership claim.

None of those cross-call partial-state contracts is implemented here. Current
call interfaces still require complete ordinary arrays. The new local slot
vocabulary supplies a concrete basis for a future checked interface rather than
making a client annotation authoritative.

## Next two steps

1. Specify owner-bound initialized-slot pre/postconditions, with falsifiers for
   forged sets, wrong-owner substitution, branch joins, stale units and missing
   cleanup. Keep it a separate trusted-semantics review.
2. Use that contract to build a fixed-storage array iterator and eliminate the
   eager Vec staging. Measure large-N code size and allocation behavior while
   retaining the same exact owner/drop oracles and early-exit controls.
