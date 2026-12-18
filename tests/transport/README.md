# Disjoint return contracts

A function can expose two mutable result leaves derived from one exclusive input:

```rust
fn split_pair_mut<'a>(values: &'a mut [i64], i: usize, j: usize)
    -> (&'a mut i64, &'a mut i64)
{
    values.disjoint_mut(i, j)
}
```

The ordinary signature selects one exclusive input through its lifetime. No new
source annotation is needed. A producer emits only a candidate relation; the
independent checker verifies separation for every possible pair of actual returned
bounds at every normal return, using ordinary disjoint fields or private
partitions. The caller instantiates fresh partition edges on its actual input provenance. No callee partition ID crosses
the interface. Generic helpers, inherent methods, named view structs, forwarded
or reversed pairs and independently proved early returns use the same rule.

## Reproduction

```sh
VELVALIA_GATE_JOBS=4 sh tools/bootstrap.sh
bash tools/transport-test.sh target/velvalia
VELVALIA_GATE_JOBS=4 bash tools/disjoint-loans-test.sh target/velvalia
VELVALIA_CENSUS_COMPILER=target/velvalia bash tests/gap-census/reproduce.sh
```

`transport-test.sh` is part of the hosted native gate. It first verifies every
static refusal without executing any refused fixture, then exercises check,
build, native run and independent-interpreter run, then checks both engines with
inline limit 64 in both debug modes. It also builds a fixture
against the real checker and runs authenticated source-unit changes.
`VELVALIA_TRANSPORT_OUT` selects the retained log directory;
`VELVALIA_TRANSPORT_TIMEOUT` selects the public-route watchdog in seconds.

| Obligation | Deciding control |
| --- | --- |
| Prior expressiveness boundary | The existing `disjoint_loans/opaque_pair_return` passes unchanged and returns 42. `plain_signature`, `elided` and `selected_lifetime` cover signature binding; `ambiguous_input` retains the multiple-input refusal. Carried-input and outlives-alternative declaration controls preserve the previous conservative signatures. |
| Owner/lifetime binding | `wrong_owner`, `wrong_lifetime`, `escape_local`, and one-leaf-live owner accesses refuse. |
| Branches and recurrence | Independently checked return branches pass. Overlapping branch selection, recursive owner refresh and retained fixed-region refresh refuse. Completed-loan iterations pass. |
| Untrusted summaries | Raw malformed/mixed/duplicate pair declarations refuse `E_SEPARATION`. `raw_forged_summary` cannot use a return declaration to license ordinary overlapping dynamic borrows. |
| Serialization | `transport_core.vva` round-trips valid text, program/function binary, and malformed flag combinations through the real decoder and checker. |
| Authenticated imports | The core fixture rejects forged and stale imported signatures with `E_UNIT`. Source units reuse a caller after an in-contract body edit; widening its selected lifetime or changing the body to overlap refuses before replacing the previous image. |
| Execution/ownership | Both engines preserve 42 through direct, generic, recursive and forwarded calls. `drop_order` expects `BACD`, showing exact old/replacement owner cleanup across a helper return. |
| Dynamic guards | Equal indices still trap R0003; transported contracts do not discharge runtime bounds or inequality checks. |

The transport census adds `opaque-pair-return` and keeps the original corpus
sources. On the successor queue, outcomes inherited from earlier compiler
changes are recorded in the [current census replay](../gap-census/README.md).

## Trust boundary and limits

The new trusted rule is in `src/check/kernel/separation.vva`. It uses only IR
data and existing independent checker provenance. Ordinary syntax and resolution
remain unchanged. Elaboration proposes the relation from lifetime-selected
leaves; independent body checking establishes it. The existing interpreter and
native split operation remain unchanged. This is executable qualification
of the rule, not a proof of the whole compiler or generated machine code.

Exactly two unconditional mutable leaves share one exclusive input leaf.
Result paths use struct fields. A branch join that loses pair correlation can
still refuse even when separate early returns would pass. Trait/dyn promises,
variant-conditional results and ambiguous source inputs are outside this slice.
Other return origins keep their existing conservative behavior.

## Generalization design note

N-way transport can declare one group of result paths and require a complete
pairwise proof at each return. The call should mint one local group identity
with distinct child edges; neither a producer-assigned group name nor a group
length proves separation. Multiple groups would need explicit parent/input
binding and a checked identity model.

Range splitting additionally needs a checked footprint relation, including
empty ranges and nested subdivisions. The existing element operation does not
prove arbitrary arithmetic separation. A dedicated checked range operation or
a validated interval proof can supply the common separating ancestor.

Option/Result forms need a variant-conditioned group: every success execution
carries all required leaves and their common owner, while failure carries no
separated loans (or explicitly returns the original exclusive input). Each
reachable variant must satisfy its own initialization and lifetime contract.
The checker must retain variant correlation instead of unioning independent
leaf alternatives. These forms should compose with typed error information,
N-way groups and ranges without changing the call-local identity principle.
