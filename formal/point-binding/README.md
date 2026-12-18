# Exact selected-image point binding (proof-only experiment)

This binding now uses the shared [actual-IR row relation](../ir-step/README.md).
The earlier disposable native omission experiment is historical, at
`0eec478fc`; this branch retires its export path. The new proof does not
authorize removing a native guard.

Replay the common suite with Lean 4.19.0 and a pristine detached D3 stack
as described in the shared README. The individual point scripts are:

```sh
bash formal/point-binding/prepare.sh target/ir-step/point-replay
bash formal/ir-step/point-engines.sh target/ir-step/point-replay
bash formal/point-binding/replay-real.sh target/ir-step/point-replay
```

The bounded-sum proof binds the complete canonical selected image and
numeric function, PC, descriptor and index. The decoded actual entry
contract and conservative typed row transitions establish the read fact
on every reached predecessor, including the backedge. A reached state
and the guarded/backing-read equality are proved; no fixed specimen CFG
or hand-authored slot table is consulted by PointBinding.

The shadow, dominating-branch, index-overwrite, backedge and same-image
retarget controls have reached unsafe reads in the row model; the changed
descriptor uses an unsupported view-range and refuses at decoding.
Both stock engines trap at all six actual read sites. The original and
selected matrix images agree on all outputs and the entry trap, but
exact identity refuses cross-image certificate reuse.

The older `BoundsFacts` audit remains an independent formal3 regression,
including its swapped assignment mutation. The common replay additionally
audits the shared decoder and row transfers. `FreshPoint.lean` and
`replay-real.sh` remain separate historical numeric-observation experiments
on actual is_ascii, constant_time_eq and eq_ignore_ascii_case library
bodies and their transparent alias edits. These do not generalize to the
new admitted subset; the shared verifier refuses those bodies.

Trust and scope are stated in the shared README. Exact identity and
checked Reach closure remove the specimen-specific correspondence, not
the remaining production-to-model refinement boundary.
