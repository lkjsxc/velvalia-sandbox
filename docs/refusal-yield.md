# Matched refusal yield

Main compiler source: `8e6c6de1556f332c7004cd6c24f60b3f907f84c7` (SHA-256 `112a722bc20b23ab44caab2b0e86c9055f6466479a500fa4005d08e25f36a51c`).

Rust: `rustc 1.98.1 (48a229cea 2026-09-01)`; `clippy 0.1.98 (48a229ceae 2026-09-01)`.

Certificate branch compiler: `8e6c6de1556f332c7004cd6c24f60b3f907f84c7` (SHA-256 `112a722bc20b23ab44caab2b0e86c9055f6466479a500fa4005d08e25f36a51c`).

Regenerate from the repository root with an executable built from the recorded
compiler source revision (see [bootstrap](../README.md#bootstrap-and-use)):

```sh
bench/refusal-yield.sh --publish target/velvalia 8e6c6de1556f332c7004cd6c24f60b3f907f84c7 > docs/refusal-yield.md
```

The command requires stable Rust, Clippy and jq. Set `REFUSAL_YIELD_RESULTS`
to retain the per-edit TSV. See [the paired fixtures and edits](../bench/refusal-yield-corpus/)
and [the earlier score](../bench/refusal-yield.md) for the historical measurements.

Each matched pair makes the same intended edit independently to the original
LK and Rust programs, not necessarily the same textual edit. All twelve unedited
baselines must pass both checkers and Clippy, and their native LK, interpreted LK
and Rust output must match. The Rust counterparts use ordinary standard-library
effects and runtime assertions for nontrivial contracts; rustc and Clippy (default
lints, warnings denied) are not asked to enforce authority ceilings, prove contracts
or compare behavior against the parent. Only baselines are executed. The intended
meaning changes and harmlessness of mutants are classified from source, not from an
execution oracle.

The policy uses `--policy` for new authority and weakened or removed guards, and
`--refactor` for changed checked meaning and intended harmless refactors. It counts
input admission refusals as well as refusals of admitted changes. The advisory
certificate reports changes; an advisory report alone is not a refusal. In the
table, authority operation rows are subsets of authority; the adverse total sums
authority, guard and meaning exactly once. Parentheses show input-admission refusals
and errors for advisory reports; for policy they show input-admission refusals,
admitted policy refusals and errors. The Rust columns report each tool separately.
Crashes, timeouts and certificate errors invalidate the published score.

This is a static, whole-source score on selected seeds, not a population estimate.
It does not prove general behavioral equivalence, authenticated unit-interface
selection, runtime safety of mutants or detection of arbitrary incorrect edits.

| Seed kind | velvalia check refused / total | rustc refused / total | Clippy refused / total | Advisory certificate reported / total (not admitted; errors) | Policy refused / total (not admitted; policy; errors) |
| --- | ---: | ---: | ---: | ---: | ---: |
| authority | 12 / 20 | 0 / 20 | 0 / 20 | 8 / 20 (12; 0) | 20 / 20 (12; 8; 0) |
| authority/stderr | 7 / 10 | 0 / 10 | 0 / 10 | 3 / 10 (7; 0) | 10 / 10 (7; 3; 0) |
| authority/read | 1 / 2 | 0 / 2 | 0 / 2 | 1 / 2 (1; 0) | 2 / 2 (1; 1; 0) |
| authority/write | 1 / 2 | 0 / 2 | 0 / 2 | 1 / 2 (1; 0) | 2 / 2 (1; 1; 0) |
| authority/spawn | 1 / 2 | 0 / 2 | 0 / 2 | 1 / 2 (1; 0) | 2 / 2 (1; 1; 0) |
| authority/network | 1 / 2 | 0 / 2 | 0 / 2 | 1 / 2 (1; 0) | 2 / 2 (1; 1; 0) |
| authority/environment | 1 / 2 | 0 / 2 | 0 / 2 | 1 / 2 (1; 0) | 2 / 2 (1; 1; 0) |
| guard | 0 / 21 | 0 / 21 | 0 / 21 | 21 / 21 (0; 0) | 21 / 21 (0; 21; 0) |
| meaning | 0 / 20 | 0 / 20 | 0 / 20 | 20 / 20 (0; 0) | 20 / 20 (0; 20; 0) |
| Adverse total | 12 / 61 | 0 / 61 | 0 / 61 | 49 / 61 (12; 0) | 61 / 61 (12; 49; 0) |
| Harmless (false refusals / alerts) | 0 / 20 | 0 / 20 | 0 / 20 | 7 / 20 (0; 0) | 3 / 20 (0; 3; 0) |
