# Moving vector permission experiment (council slice 5, D4)

Run `LEAN=/path/to/lean-4.19.0/bin/lean sh formal/check-moving-vec.sh`.
This is a separate Lean-only check; it does not build either compiler engine
and does not change the shared formal entry point.

## Model and laws

- `MovingVec.lean`: sized raw blocks, monotonically fresh logical allocation
  incarnations, initialized eight-byte representations, real reallocate branch
  structure and size classes. `good_reallocate` proves adequate physical extent,
  exactly ordered contents, retirement, freshness and an unrelated-block frame
  on success; modeled refusal leaves memory unchanged.
- `MovingVecPerm.lean`: separate ghost ownership, pending noncopyable resource
  identities, one shared loan with a fresh serial, and a chronological destructor
  log. `staging_not_owned` distinguishes two physical representations from two
  owners; `push_safe` proves the input transfer and both failure cuts;
  `permission_step` and `trace_preserves` prove preservation, conservation of
  unique identities and exact drop observations. `run_preserves` connects the
  executable finite trace runner to those proofs.
- `MovingVecControls.lean`: the good allocator satisfies the universal contract;
  the P7 incorrect keep comparison and the first-two-elements transposition do
  not. Concrete controls also cover use-after-free, double free, a live loan,
  stale loan serials, both allocation-failure cuts, pooled/dedicated branches,
  successful append, pop-and-drop and final destruction. The script attempts
  five false positive proofs and requires Lean's `decide` to reject them.

The allocator model is a hand translation of the relevant branches in
`library/runtime.vva`, not a source/IR semantics equivalence theorem. A digest
of six relevant functions detects source drift before replay; it is a review
tripwire, not an admission proof. `raw_fail` in the current runtime traps.
The modeled refusal exposes the pre-trap logical state; the recoverable
wrapper is hypothetical. There is no allocation after a successful relocation
inside today's `reallocate`. The wrapper's second failure is a distinct later
allocation after reserve has committed, so only its incoming element is dropped
and the new backing survives. The wrapper requests the minimum sufficient
extent, not the production vector descriptor's growth policy.

Raw block identities are incarnations, not machine addresses. Allocator
metadata, free lists, host allocation/remap contracts, byte layout and concrete
address arithmetic, general aliasing and descriptor provenance, general
noncopyable element representations, and actual destructor execution are not
verified. Destructors are modeled as total atomic identity-consuming events;
final destruction records elements in increasing index order. The proof is
about the model's operations and finite traces, not compiler integration,
proof erasure or native/interpreter equivalence. No new IR vocabulary or
removal of existing container vocabulary is proposed by this experiment alone.
