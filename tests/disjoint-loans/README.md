# Owned storage and dynamic disjoint loans

`disjoint_mut(i, j)` returns two exclusive element references from a Vec, array,
or slice. The checked operation validates an exclusive slice input, equal output
reference types, initialized operands and affine result ownership. Both engines
check unequal in-bounds indices before exposing either reference. The checker
mints partition metadata bound to the input owner and loan ancestry; source text
and serialized IR cannot supply partition identities. Explicit return contracts
transport body-proved separation through fresh caller-local sites; see
[transport contracts](../transport/README.md).

The implementation deliberately adds one intrinsic instead of a new public
witness type or a general arithmetic proof rule. Existing dynamic index/range
loans conservatively overlap, so an ordinary `i != j` guard cannot justify two
such loans. A callback interface would still require the same checked separation
rule. Vec and array source methods lower through an exclusive slice loan.

## Reproduction

From the repository root:

```sh
VELVALIA_GATE_JOBS=4 sh tools/bootstrap.sh
VELVALIA_GATE_JOBS=4 bash tools/disjoint-loans-test.sh target/velvalia
sh tools/check-independence.sh
VELVALIA_GATE_JOBS=4 bash tools/handoff-check.sh target/velvalia
```

The qualification script records commands, stdout, stderr and exit status for
`check`, `build`, native `run`, interpreter `run`, and accepted built images.
Set `VELVALIA_DISJOINT_OUT` to retain results at a chosen fresh directory;
`VELVALIA_DISJOINT_TIMEOUT` controls the per-command timeout (default 120 seconds).
The ordinary conformance runner additionally checks IR round trips, optimization
rechecking and residual trap identities. Cold/warm frontend checkpoints must
produce identical IR and fresh checker admission, then pass both engines.

For the embedded library and ordinary collection regression surface:

```sh
target/velvalia check-library --library-dir library --no-store
target/velvalia test tests/conformance/std_collections --jobs 4 --no-store
target/velvalia test tests/conformance/document_library --jobs 4 --no-store
bash tools/closed-semantics.sh target/velvalia build target/disjoint-closed
bash tools/closed-semantics.sh target/velvalia run target/disjoint-closed
VELVALIA_GATE_JOBS=4 bash tools/closed-semantics.sh target/velvalia structure target/disjoint-closed
```

## Deciding controls

All fixtures are in `tests/conformance/disjoint_loans/`. Tests use exact value,
output, refusal or trap expectations, rather than a generic successful exit.

| Boundary | Controls |
| --- | --- |
| Dynamic indices and owner identity | `dynamic_pair`, `array_slice_nested`, `loop_and_relocation`, `zero_sized`; indices can change after acquisition without retargeting either reference. |
| Scoped separation | `fixed_region_sibling` accepts the sibling of a retained region loan; `fixed_region`, `fixed_region_loop`, `branch_alias`, `loop_escape` refuse overlapping or escaped alternatives. |
| Bounds before exposure | `equal`, `left_oob`, `right_oob`, `maximum_index`, `empty`, `singleton`, `zero_sized_equal`; R0003 on both engines. |
| Overlapping loans and stale owners | Existing/new shared and mutable loans, direct writes, push/pop/insert/remove, owner move/drop/rebind, one remaining sibling and carried/reborrowed descendants refuse. |
| Affine conservation | `affine_normal`, `affine_early`, `affine_array_loans`, `permutation_drop`, `insert_drop`; exact destructor identity/order on both engines. |
| Ordinary library behavior | `swap_singleton`, `generic_affine`, `method_precedence`, and the original minimal `swap-remove`/`vec-insert` cases. |
| Adversarial IR | `raw_*`: valid pair twin; equality/bounds traps; shared input, wrong or duplicate reference type IDs, unsized element, Copy result, wrong field count, copied reference, duplicate/uninitialized operand, ordinary overlapping borrows and live-owner invalidation refusals. |
| Independent dynamic semantics | The script also sends selected raw IR directly to `run --engine interpreter --unchecked-ir`; malformed signatures and conflicting accesses must be refused without checker admission. No unchecked native execution is used. |

| Affine specimen | Expected output | Meaning |
| --- | --- | --- |
| `affine_normal` | `CADBE` | Removed C/A are explicitly dropped; surviving D/B/E drop with the Vec. |
| `affine_early` | `ADBC` | Removed A drops explicitly; D/B/C clean up when the callee returns early. |
| `affine_array_loans` | `ABCD` | Replaced array elements and their replacements each drop once. |
| `permutation_drop` | `BCAD` | Removed B/C and surviving A/D each drop once across middle/last removal. |
| `insert_drop` | `ABCDEF` | Front/middle/end insertion preserves order and each payload drops once. |

## Census boundary

`corpus/05-lru-cache.vva` and `corpus/23-borrowed-fields.vva` retain the desired
census programs, changing the array/Option-shaped unavailable API to the tuple
`disjoint_mut(a, b)`. They have 36 and 20 lines, respectively, and each returns
42. The historical census fixtures remain unchanged. On base `ea8303d99`, both
desired programs and minimal `multi-index-mut`, `swap-remove`, `vec-insert` refuse
with E_UNSUPPORTED on all four public routes. The new corpus programs and the
original minimal removal/insertion cases pass on both engines.

The affine-array follow-up adds checked fixed-slot consumption and cleanup.
The script now requires desired `32-owned-array`, minimal
`owned-array-iterator`, and `affine-array-destructure` to return 42 on both
engines. Ordinary dynamic indexed affine moves still refuse E_BORROW;
element replacement through array loans remains supported. See
[affine-array contracts and controls](../affine-arrays/README.md).
Priority-scheduler's desired BinaryHeap and sort-records' sort_by_key remain
separate census gaps, even though their minimal Vec operations are available.

## Evidence and limits

Contracts: [IR](../../docs/ir.md#dynamic-disjoint-element-loans) and
[source language](../../docs/language.md#ownership-storage-and-views).
The checker and interpreter use independent representations: private partition
paths versus element cells, occupant identities and loan tags. Native code uses
guarded slice addresses and the existing element layout.

The vector permission/allocator work in formal slices 5 (`7912c0c`) and 6
(`c88697b56`) motivates owner conservation and relocation controls. Those are
model/refinement results conditional on stated host primitives; this change adds
executable controls, not a new Lean proof or a verified machine-code theorem.
Trap unwinding is not introduced. Newly split pairs cannot cross opaque return
contracts without a future separation-return rule; ordinary single-input
lending preserves existing caller separation. No N-way split, fallible result,
consuming fixed-array iterator, or arithmetic separation inference is claimed.
