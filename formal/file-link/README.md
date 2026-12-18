# A measured File drop across a unit boundary

Run this optional proof from the repository root on Linux x86-64 with Lean 4.19.0.

```sh
LEAN=/absolute/path/to/lean-4.19.0/bin/lean sh formal/check-file-link.sh
```

[The runner](../check-file-link.sh) pins the stored compiler, the
[authority harness](../../tests/fixtures/authority_ceiling.vva) and
[direct.vvair](../../tests/fixtures/authority_ceiling/direct.vvair).
It stages the harness closure in a private directory, names the import map
already passed to `check_unit` and appends [a recorder](capture.vva).
The original checks still run. The recorder observes the authenticated
interface and the two admitted units before the harness tries its refusals.
The native and interpreted captures must agree byte for byte.
[QuoteIR](../QuoteIR.lean) quotes all 149 LF-terminated rows. The proof
build uses only the listed modules and Lean's bundled `Init`, with the
source policy, dependency check, kernel sweep and named axiom audit.

## What the measurement fixes

The provider and app have distinct principals and interface identities.
Each local and public type table has the primitive prefix followed by
`File` at t7. Both projections and the import map preserve all eight type
numbers. The signature token `(t7:File)->t0:()` assumes precisely these
tables. Both functions declare `file_close` and have that exact raw and
exported row. The app imports provider public f0 into app local f0.
Projection sorts symbols, so the app's two tables have different orders.

| Unit | Local function | Public function | Original binding | Local body |
| --- | --- | --- | --- | --- |
| provider | f0 | f0 | provider / `provider::release` | `@8:1 drop 0` at ordinal 0 |
| app | f0 | f1 | provider / `provider::release` | Parameter-only import stub |
| app | f1 | f0 | app / `app::close` | `@18:1 call 1 0 0` at ordinal 0 |

[FileLinkFixture](../FileLinkFixture.lean) checks the complete capture,
including the local programs and projected headers, masks, bindings,
dependencies, maps and body identities. Its reader follows the numeric
map and call, checks the stub against the projected definition and both
app publications, and locates the drop of local 0 of type t7.
`correspondence` identifies the exact body, effect units and selection
accepted for this fixed measurement. [FileLink](../FileLink.lean) checks
all descriptors, rows and publications in order, including unused types.
There are no construction witnesses or registered destructors here.

For the same inputs and successful [effect link](../UnitEffectLink.lean),
`linked` proves that all three publications survive. The stub key
uniquely resolves to the measured provider definition and retains its
full summary. The provider's drop reaches its own File cleanup.
`transport` constructs a closed finite `file_close` trace and bounds it by
the caller's host effects and declared ceiling.

[Controls](../FileLinkControls.lean) include a second production-checked
provider with its first two instructions exchanged. Moving the drop to
ordinal 1 preserves the interface identity, header, binding and row.
Its body identity changes. The effect linker accepts this alternative.
The measured check rejects its descriptor even with the original text,
and rejects substituted text even with the original graph. The runner
also demands a specific Lean failure for the opposite expectation.
Other controls cover incorrect selections, reordered, missing or redirected
app publications and a same-row `ReadFile` cleanup. The reader also refuses
a changed import destination or re-export owner in the captured rows.

## Limits and follow-up

Trust the input files and stable staging, the compiler and checked-unit
accessors, authentication in the harness, canonical printing, quotation,
hashing and the selected Lean kernel. This is a fixed correspondence
check for one split. It proves neither general extraction nor production
checker correctness. The trace is a static effect path. It establishes
no dynamic reachability, ownership transfer, destruction count or order,
trap state, runtime behavior, ISA, ABI or native refinement.

File cleanup is intrinsic. [The Owner witness](../owner-map/README.md)
checks the mapped `destructor T F` entry separately, with type and function
slots renumbered independently and a local alternative with the same
signature and row refused.
