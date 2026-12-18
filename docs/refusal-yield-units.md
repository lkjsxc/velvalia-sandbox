# Matched refusal yield — authenticated units

Compiler source: `8e6c6de1556f332c7004cd6c24f60b3f907f84c7` (SHA-256 `112a722bc20b23ab44caab2b0e86c9055f6466479a500fa4005d08e25f36a51c`).

Rust: `rustc 1.98.1 (48a229cea 2026-09-01)`; `clippy 0.1.98 (48a229ceae 2026-09-01)`.

Regenerate from the repository root containing this scorer, using an executable
built from the recorded compiler revision:

```sh
bench/refusal-yield.sh --units target/velvalia 8e6c6de1556f332c7004cd6c24f60b3f907f84c7 > docs/refusal-yield-units.md
```

Four preselected pairs from the existing [corpus](../bench/refusal-yield-corpus/broad-edits.sh);
the [published whole-source score](refusal-yield.md) is unchanged. Both unedited
programs pass Rust and default Clippy with warnings denied, whole-source native
and interpreter execution, and authenticated native unit builds (cold and warm).
Every output matches the committed expected text; stderr is empty and the cold
and warm unit images are byte-identical. Only baselines are executed. There is
no separate unit interpreter; the existing unit test uses the whole-source
interpreter for parity.

Whole-source policy compares the original frozen mutation with its parent without
a store. Unit policy compares the corresponding manifests with a fresh random
authentication key and isolated store per seed/phase. Cold certificate selection
starts with an empty store (independent admission uses a different empty store).
Warm admission checks both unchanged roots before editing the candidate in place,
then checks the edited root; warm certificate selection uses that same store.
The environment seed modifies the whole wrapper, which is not in the unit
manifest. Its unit projection inserts the identical Environment parameter and
get operation at app::main, under the same stdout-only ceiling. Other mutations
are applied unchanged to their original units.

Authority and guard use --policy; meaning and harmless use --refactor.
Admission means an independently confirmed source diagnostic before certification;
policy means an admitted input refused with E_CERTIFICATE_POLICY and a complete
JSON certificate. Other failures abort rather than score a refusal. Accept
means structural policy acceptance, not behavioral equivalence. The Rust
columns are static rustc and Clippy verdicts. This small selected subset is
not a population estimate and does not exercise arbitrary unit-interface changes.
In particular the authority seed is a ceiling violation at admission, not an
admitted effect gain that exercises the certificate policy. The guard seed
removes the later function's lower-bound postcondition.

| Seed | rustc | Clippy | Whole (no store) | Unit cold | Unit warm |
| --- | --- | --- | --- | --- | --- |
| broad-environment-bounded | accept | accept | admission | admission | admission |
| broad-guard-later | accept | accept | policy | policy | policy |
| broad-meaning-document-title | accept | accept | policy | policy | policy |
| broad-harmless-schedule-rename | accept | accept | accept | accept | accept |

Whole/unit disagreements (including admission versus policy):

None.

Cold/warm disagreements:

None.
