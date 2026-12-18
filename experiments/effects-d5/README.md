# Effects and suspension experiment (D5)

This directory contains executable design evidence for the single checked-IR
boundary. The implementation is ordinary velvalia source: a 24-code-line
`Suspended<S>` library, explicit continuation states, and a restricted borrowed
batch representation. The compiler, checked IR, runtime and stored seed are
unchanged.

The [decision and complete observed table](../../docs/effects-d5.md) explain
the guarantees and remaining counterexamples.

## Reproduce

From the repository root:

```sh
# Fresh stored-seed fixed point, all probes, nine relevant existing fixtures,
# and the interpreter-independence check:
bash experiments/effects-d5/qualify.sh

# Just the experiment using an already built compiler:
bash tools/effects-d5-test.sh target/velvalia target/effects-d5/replay

# Independently test the history oracle:
bash experiments/effects-d5/oracle-test.sh
```

The corpus runner verifies its complete fixture inventory, checks every source,
and requests both native and interpreter execution even for rejected programs.
A refusal is reported as `refused:CODE`: neither engine executes that program.
Every admitted source also exports serialized IR, which is independently checked
and run on both engines. Outputs must match all four routes and the intended
current/proposed pair. It prints one row per source plus one raw-IR mutation.

Outputs, refusal details, emitted IR and `results.tsv` live beneath the selected
output directory. The checked-in [observed.tsv](observed.tsv) is the recorded
qualification table, not an authority source for the runner. Expectations live
in [cases.tsv](cases.tsv) and the independently authored [oracle](oracle.awk).

## Programs and support

- `c_*.vva`: current-language controls, including actual admitted protocol
  mistakes and correct-but-refused shapes.
- `p_*.vva`: the smallest proposed library surface and its limits. This prefix
  does not imply a new syntax or compiler feature.
- [suspension.vva](suspension.vva): `suspend(state)`, consuming `resume()` and
  `cancel()`, and cancellation from ordinary `Drop`.
- [delivery.vva](delivery.vva): real recipient objects holding transferred owned
  handles. [resource.vva](resource.vva) gives each handle a `Box<i64>`, a request,
  recipient and serial identity, and observable destruction.
- [batch.vva](batch.vva): one borrowed owner slice plus a dynamic vector of indices.
  It does not implement general `Vec<&T>`.
- [raw-control.awk](raw-control.awk): inserts a use of the consumed suspension
  directly into admitted IR; the ordinary checker must reject it with `E_MOVE`.

The timeout race uses deterministic virtual readiness, with work winning ties.
It exercises real owned states and cleanup on both execution engines, without
depending on an operating-system scheduler.

## Reading the counterexamples

`E_D5_PROTOCOL` is an **oracle diagnostic**, not a compiler diagnostic.
Three intentionally admitted controls produce it:

1. `c_delivery_wrong`: cancellation returns while recipient 1 retains its handle.
2. `c_race_wrong`: polling returns a winner while the losing state remains live.
3. `p_delivery_wrong`: the required cancellation method exists but omits rollback.

A passing experiment requires these specific violations to remain visible. Each
counterexample must match its complete expected bad trace and exact diagnostic;
an unrelated oracle failure cannot satisfy the check. It does not
count them as programs satisfying the protocol. Existing `E_MOVE`, `E_BORROW`,
`E_TRAIT` and `E_AUTHORITY` refusals test the narrower guarantees the prototype
actually obtains from the language.

The oracle checks a joint terminal observation, request/recipient/handle identity,
consumption and destructor events. Its independent controls include accepted
event reorderings and rejected deletion, duplication, truncation, identity
substitution and late-cleanup histories. It does not prove that instrumentation
truthfully describes every internal operation, that a destructor terminates,
or that native allocation is independently leak-free.
