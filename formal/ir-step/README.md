# Selected IR row relation (Lean-only experiment)

One typed row decoder and one logical step relation now underlie both the
bounded slice read and the moving-vector program-point proofs. The actual
selected function is decoded in its entirety, including unreachable rows;
numeric function/PC/operand binding remains exact. No production compiler,
runtime, IR, or certificate format changes. No native guard omission is
authorized.

## Replay

In an independent worktree, with the D3 stack object and Lean 4.19.0 available:

```sh
git worktree add --detach target/stack be4fe3917
(cd target/stack && VELVALIA_GATE_JOBS=4 sh tools/bootstrap.sh)
export LEAN=/absolute/path/to/lean-4.19.0-linux/bin/lean
bash formal/ir-step/replay.sh
bash formal/ir-step/check-refine.sh
```

Optionally set `VELVALIA_P7_RUNTIME` to the historical P7 mutant file
to require byte identity. The combined replay includes stock native and
interpreter results, exact selected-IR quotation, both kernel proof
matrices, row/edge and mutation audits, and the separate historical
FreshPoint library replay. To omit only that separate library replay set
`VELVALIA_STEP_REPLAY_REAL=0`. Output is under `target/ir-step/`; the
detached stack must be pristine at entry and exit. Run any wider handoff
check in a separate private worktree; its live scratch directories are not
pristine. The fresh refinement check rebuilds all Lean dependencies and
the three positive binding proofs in isolated directories below
`target/ir-step/refine-check/`, checks the concrete run witnesses and the
mutant counterexamples, and audits the kernel axiom reports. `verified`
means proof and engine replay only, not permission to modify generated code.

## The checked relation

* `IRStepDecode`: typed whole-local declarations, slice and one-word
  move-only element shapes, the element's empty destructor, and exact
  entry-contract shape. The admitted rows are nonnegative int, unit,
  whole copy/move/assign/drop, checked +/−/*, < / <=, !, slice index read,
  single-vector new, struct, whole/shared-index borrow, vec_len, vec_push,
  indexed field read, shared item dereference, and structured
  if/else/end/loop/break/continue/return. No general calls, arbitrary
  projections, view-range, arbitrary labels or other opcodes. Every
  structured successor is resolved to a numeric PC; unknown syntax,
  malformed nesting and out-of-range targets refuse.
* `IRStep`: a state records the value and liveness of each typed local,
  owned vector content and loans. Consumption clears the slot; assignment
  may overwrite an initialized mutable non-owner, not a move-only item or
  owned vector. Read-move consumes before initializing the destination;
  assignment to an already-live slot checks mutability before consumption.
  Borrowing checks exclusivity; vec_len consumes the shared receiver;
  vec_push consumes the exclusive receiver and item, checks no other
  loans, and has distinct append and terminal failure edges. Scalar
  length evidence records owner and extent revision; copies/arithmetic
  retain it, incompatible evidence conflicts, moving the owner kills it,
  and every successful append makes it stale. Constant numeric indexes
  are checked afresh against the current extent. Trap and return cuts
  cannot continue.
* The point numeric domain is the quotient below/equal/above the entry
  count. The actual decoded precondition supplies the extent's rank.
  Arbitrary arithmetic results overapproximate all ranks and possible
  traps. Rank comparison and entry/result coverage are proved. The vector
  domain uses exact 64-bit word patterns. Decoded scalar types determine
  signed or unsigned interpretation and checked arithmetic range. Negative
  signed results that fit are normal words, not invented traps. Vector
  certification still checks the ordered unique prefix 0..5, the physical
  bound inherited from formal6.
* Joins union entire reached states. The finite search proposes a table
  by actual PC; the kernel checks the entry and every successor's
  membership, safety and physical delta obligation. Fail-fast search
  retains the refusing state. `reachable` proves coverage of
  formal3 `Reach`, and `discovered_reachable` proves that every stored
  state has a path in that same relation. Fuel exhaustion cannot certify
  an unclosed table.
* `IRStepConcrete`: an independent concrete small-step relation on exact
  typed words, flags, unit, immutable slice descriptor/address/backing,
  owned vector backing and concrete loan holders (owner slot, permission,
  optional index, extent revision). The outcome records an actual returned
  word or arithmetic/bounds/allocation trap. The trap stores the terminal
  pre-instruction observation, not a resumable partially consumed frame.
  Allocation choices may move the backing at capacity growth; nonfull
  append retains its address. The vector capacity schedule is the logical
  0/4/double schedule; allocator placement and byte-level state are separate.
* `IRStepRefine`: `Refines` projects the concrete state to the fixed-cut
  rank domain or exact vector words, preserving stamps, loans, liveness and
  contents. `entry_related`, `executes_refines` and `step_refines` prove
  entry and all per-opcode normal/terminal successor and delta effects
  without a verification premise. `word_result_exact` proves successful
  checked arithmetic represents the mathematical result, and
  `checked_word_trap_iff` characterizes the failure range.
  `reachable_refines` lifts every concrete finite path into formal3 Reach.
* `IRStepSafety.verified_concrete_safety` reflects the existing closed-table
  theorem into every concrete path: actual slice index/extent strictness
  and guarded/backing read equality; vector bounds, current stamp and loan
  exclusion; and push receiver/item/prefix readiness and delta safety.
  It excludes concrete bounds-fault cuts, without excluding arithmetic or
  allocation traps. `IRStepRefineBindings` derives this directly from both
  existing bind predicates; no per-program invariant or path witness is
  a premise.
* `IRStepConcreteRun` is only a proof-carrying test driver: each chosen
  step has its relational derivation. The three exact selected functions
  run from valid entries to 42, 45 and 15, respectively. The vector also
  has first-allocation and growth-allocation trap witnesses; the latter
  preserves the old four-element backing. These witnesses establish
  nonvacuity, not universal coverage by sampling.
* `IRStepRefineControls` gives concrete-step counterexamples to three
  mutant transfers: rank-preserving arithmetic, deleting arithmetic trap
  edges (unsigned underflow and both signed overflow directions), and
  erasing the vec_len stamp. The matching-transition uniqueness theorem
  rules out any other mutant edge with the required projected post-state.

* `PointBinding.bound_read` derives rank separation at the actual
  indexed slice read and proves equality of the guarded and backing
  read on represented concrete words. No compressed bounded-loop CFG
  or loop-shape recognizer remains in this binding.
* `VectorFlow` attaches formal6 backing effects to those same logical
  edges. A reachable nonempty vector has the live, ordered, valid
  physical prefix with matching length; seed, append, failure, dispose
  and keep are transferred by delta, not fixture PC. The checked
  receiver and pending item arm the backing at a push. `bound_point`
  and `bound_full` derive the actual site preconditions and formal6's
  growth/retirement law; `reached_index` derives a current physical
  index observation. `IRStepTrace` constructs actual Reach witnesses
  through these effects using the reference host/native model and a
  checked placement predicate. The third program `loan-refresh.vva`
  runs through a real shared loan, drop, push and freshly stamped read;
  no new specimen-specific transfer is needed.

The independent `audit.mjs` extracts parser operand positions from the
pinned source. `IRStepAudit.lean` checks typed row effects and structured
successors, including unknown unreachable rows. A reversed assignment
decoder and a length-stamp erasure mutant compile but fail the respective
audit. This audit is not a formal equivalence proof of the production
parser or checker.

## Remaining boundaries

The former concrete-word/rank and concrete-opcode-to-abstract-step
correspondence is now kernel-checked for this selected subset. So are
checked arithmetic normal/trap coverage and the transfer of closed-table
reachability to concrete bounds, stamp, loan and push safety.

This is not a verified production engine. Exact quotation and admission
(the parser/checker audit is still an audit), faithful production
interpreter and native code generation relative to IRStepConcrete, entry
descriptor validity, storage generation/path/lifetime, native ABI and host
allocation behavior remain boundaries. The vector proof reuses formal6's
allocator/native source recognition, placement, HostLaws and NativeLaws.
The concrete backing is an address and ordered initialized words, not
machine bytes; the proof does not establish a physical allocator
implementation. Initial allocation failure and growth failure have
logical terminal cuts, but terminal trap order, partial consumption on a
fault, final cleanup/destructor execution and machine memory access remain
unrefined. The single-vector and finite ordered-prefix restrictions are
experiment scope, not IR design proposals. General calls, arbitrary
aliasing, symbolic vector bounds, other container types and a second
architecture are unproven. No guard omission is authorized.
