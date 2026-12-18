# Three-key order witness

The client uses the existing [finite transition law](../../../../docs/units.md#finite-transition-laws).
Seeds 0–26 expand to the three base-three digits of every ordered triple.
Checking pairs when the third digit is zero visits each ordered pair once.
The key encoder checks its digit with an exhaustive match. The rest of the 256
seeds preserve the counter model. Replay separately visits all 512 counter
representations.

The entry `client::main` uses the same imported comparator and equality slots
as the model. The model creates the keys locally and shares them with the
witness for the duration of each call. The entry enumerates the keys
independently in nested loops and prints the failures.
Both engines must agree with the expected output for the lawful and cyclic
witnesses. The cyclic edit reverses the A/C edge and preserves the unit's
interface and source projection. Seed 5 represents the first failing triple
`(A, B, C)`.

Run the focused controls after bootstrap.

```sh
sh tools/witness-law-test.sh target/velvalia
```

The harness requires a lawful manifest build and an identical warm publication
before swapping the body. It checks that refusals leave the prior Linux x86-64
ELF byte identical. The optional second argument names a new evidence
directory for CLI logs, outputs and emitted IR. The unit-manifest suite runs
the same checks.

To exercise a deliberate admission defect, build a separate compiler from an
extracted copy of the candidate.

```sh
compiler=$(realpath target/velvalia)
scratch=$(mktemp -d)
git archive HEAD | tar -x -C "$scratch"
bash formal/examples/import-law/witness/mutate.sh "$scratch"
(
    cd "$scratch"
    "$compiler" build src/main.vva --library-dir library \
        --runtime-source library/runtime.vva --inline-limit 0 --no-store -o mutant
    VELVALIA_WITNESS_MUTANT=stale sh tools/witness-law-test.sh ./mutant
)
```

Each selector must make the focused harness fail at its corresponding control.

| Selector | Control |
| --- | --- |
| `misbinding` | Model-only comparator |
| `stale` | Warm cyclic swap |
| `payload` | Dormant enum payload |
| `shallow` | Dormant loop in a witness helper |
