# Vector program-point binding (proof-only experiment)

The prior fixed-shape vector binding is replaced by the shared
[actual-IR row relation](../ir-step/README.md). No production compiler,
runtime, IR or certificate format change; no optimization permission.

## Replay

Use the common replay or run the vector portion with Lean 4.19.0 and
the pristine detached stack at `be4fe3917`:

```sh
LEAN=/path/to/lean-4.19.0-linux/bin/lean bash formal/vector-binding/replay.sh
```

Optional `VELVALIA_P7_RUNTIME` requires byte identity to the historical
P7 mutant. Logs, selected images, generated proof modules and timings
are in `target/ir-step/vector-replay/`.

The binding checks exact canonical selected rows, numeric push site,
recognized allocator runtime body and native source snippets. It decodes
every row of the selected function, proves a closed Reach table with
typed slot/loan/move transitions, and composes each actual delta with
formal6's backing effects. `VectorFlow.loop_invariant` derives valid
physical prefix and length without an assumed invariant at the push.
`bound_point` and `bound_full` derive the exclusive receiver, pending
noncopyable item and native outcome/retirement law. The same transfer
handles the third program's conditional loan, drop, growing push and
fresh length-derived index.

## Controls on the pinned engines

| Specimen | Numeric site (function/PC) | Native | Interpreter | Shared verifier |
|---|---|---|---|---|
| Original Non-Copy loop | 0/22; growth at length 4, revisit at 5 | 45 | 45 | bound and reached |
| Loan ends, refresh length/index | 0/43 push, 0/51 read | 15 | 15 | bound and reached, fresh stamp at length 5 |
| P7 runtime edit, same original loop | 0/22 | 45 | 45 | runtime rejected; model append refuses at reached growth |
| Retained length-derived index | 0/29 push, 0/32 read | 45 | 45 | own binding refuses at reached stale read |
| Live shared element loan | raw 0/22 shared, 0/23 exclusive, 0/24 push | E_BORROW | E_BORROW | raw reached exclusive borrow has no transfer; push binding refused |
| Allocation refusal as success | 0/22 and its terminal cut | R0006 (forced override) | 45 (same override) | reached failure cannot give success invariant or continuation |
| Outside subset (wrapping_add) | 0/26 | 45 | 45 | whole-body decode refuses |
| Historical P7 Copy-i64 probe | separate historical program | 1662 (2080 good) | 2080 | discrepancy reproduced |

A retained numeric index may still be safe after growth, as both engines
show. The old length evidence is not: the verifier conservatively
requires a current proof. The loan source is unadmitted, so the raw IR
negative twin has no admitted selected image. The native forced failure
is not evidence of actual OS OOM; the interpreter does not exercise
that native runtime override.

The one-vector, ordered six-element prefix and 4-to-8 growth are the
scope of inherited formal6, not an upper bound proposed for the IR.
See the shared README for the remaining host/word/native/trap boundary.
