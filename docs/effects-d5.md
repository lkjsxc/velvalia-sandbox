# D5: effects, capture retention and cancellation

## Decision

The executed corpus supports retaining one checked IR. Abortive errors and
one-shot owned suspension can use ordinary calls, moves, enums and destruction.
General scoped heap views need additional retained-origin checking. A guaranteed
cancellation protocol needs a joint law about the caller and recipients; requiring
a cancellation method or destroying a continuation does not establish that law.

This is a design experiment on baseline `fc41b8a15d81d22ea1ec83bb3ec5fd689c3a883d`.
Its implementation changes no compiler, checked-IR, runtime, or seed source.
The proposed surface is an ordinary source library, so it makes **no claim of
new unchanged-source admission**. It gives executable representations for the
workloads and preserves the cases that still need language work.

The baseline matters: `#[authority(F)]` is refused here with `E_AUTHORITY:
unknown authority operation F`. Generic functions already accept pure and
effectful closures without that annotation. This report does not characterize
a later revision's authority-polymorphism work.

## Joint delivery condition

The program creates two owned resources for one request, `q = 701`:

- `h1 = (701, recipient 1, serial 11)`;
- `h2 = (701, recipient 2, serial 22)`.

Each resource owns an actual `Box<i64>` and a stdout capability. Acquisition
moves the resource into a recipient's `Option<Resource>`; the observation reads
that actual option. The sole cancellation point is the return from `begin`,
after recipient 1 acquired `h1` and before recipient 2 acquired `h2`.
Both drivers call a `resolve` function that returns an actual `Terminal` enum.
The joint observer matches that returned enum and reads the two recipient slots;
it does not reconstruct the result from the original cancellation flag.

The joint condition is:

| Caller terminal result | Recipient observations at that same cut | Required disposition and cleanup |
| --- | --- | --- |
| `Joined(701)` | Recipient 1 holds exactly `h1`; recipient 2 holds exactly `h2`. | Each acquired once, neither rolled back; after the terminal snapshot the two clients consume and destroy their respective handles once. |
| `Cancelled(701)` | Both recipient slots are empty. | Recipient 1 acquired once and rolled back its exact handle once; recipient 2 never acquired its handle; the pending second handle was cancelled; both destructors ran once before the terminal return observation. |

The independent AWK oracle freezes the terminal state before accepting either
recipient observation. It validates identity, legal event transitions, acquisition,
consumption, rollback and destruction separately. End-of-run drop totals cannot
repair a violation at the return cut.

The actual wrong program passes the compiler and runs identically on both engines:

```text
acquire 701 1 11
cut 701
cancel-pending 701 2 22
drop 701 2 22
terminal 701 cancelled
held 701 1 701 1 11
held 701 2 0 0 0
consume 701 1 11
drop 701 1 11
```

The good cancellation has the same caller terminal result, but rolls back and
destroys `h1` before that result and observes two empty slots. Both programs
eventually destroy both resources. This is the concrete distinction that a
caller-only result, or a cleanup-count-only oracle, misses.

## Workloads and current boundaries

| Workload | Current-language observation | Smallest proposed surface and remaining boundary |
| --- | --- | --- |
| Two-recipient delivery | Good join/cancel run; omitted rollback also checks and runs. | `Suspended<Delivery>` requires consuming resume/cancel methods and invokes cancellation on ordinary abandonment. A false cancellation body still checks and violates the joint law. |
| Scoped borrowed batch | Correct scoped `Vec<&i64>` and the escaping variant both refuse `E_BORROW`; a fixed view struct works. | Keep ordinary `Vec<&T>` syntax for a future general solution. It remains refused in this prototype. A restricted `Batch<'a>` stores one owner slice plus owned indices; 1,000 selections sum to 16,500, and escape/owner mutation refuse. |
| Timeout race | Manual polling and explicit loser cleanup work. A poll that returns readiness while retaining the loser also checks; the joint observer rejects it. | A consuming race over suspended jobs completes one and cancels the other before returning. Readiness is virtual and deterministic; this is not an OS scheduler implementation. |
| Yielding generator | An owned enum frame yields 1, 2 and 3 across calls and retains its resource; repeated resume refuses `E_MOVE`. | Yielded values carry `Suspended<Counter>`. Normal completion and abandonment after the first yield have agreeing cleanup traces. |
| Higher-order middleware | One generic `FnMut` helper runs with pure and stdout-writing closures. An empty host ceiling refuses the effectful instance. | The same generic surface is sufficient for execution. A destructor-only effect is also charged even when the closure is never invoked. A capture set must not be confused with only the effects of invoking a callback. |
| Abortive failure (additional control) | `Result`, `?` and early return destroy the owned resource before the timeout result. | The existing surface suffices for this workload; no new abort instruction or unwinding is needed. |

Two further controls constrain the design:

- A closure with no borrowed captures and an empty host-operation ceiling can
  still own a noncopyable value. Calling it once works; calling it twice refuses
  `E_MOVE`. Retention, host authority and call multiplicity remain distinct facts.
- A suspension state with two separate, valid mutable recipient captures is
  conservatively refused with `E_BORROW: view contains aliasing mutable references`.
  Borrowing one aggregate containing both recipients works. The refused specimen
  is retained as `c_suspend_disjoint_captures`; no claim about a general fix is made.

### Workaround line accounting

Counts are nonblank source lines excluding whole-line `//` comments. They are
reported as authored implementation cost, not an annotation-token benchmark.
Common resource/recipient instrumentation and identical two-line entry wrappers
are excluded where both versions share them. The reusable suspension mechanism
costs **24 code lines** once.

| Workload body | Current code lines | Proposed code lines | Cost being measured |
| --- | ---: | ---: | --- |
| Delivery driver/state adapter | 26 | 49 | Explicit resume/cancel dispatch versus a captured state implementing both dispositions; both share 67 lines of recipient/transfer and terminal-observation helpers. |
| Race | 44 | 37 | Handwritten polling state versus a consuming race over suspended jobs. |
| Generator | 33 | 43 | Explicit yielded frame versus a frame whose abandonment invokes a cancellation method. |
| Borrowed batch | 8 (refused Vec), 8 (fixed pair) | 8 caller + 13 adapter | The dynamic indexed adapter supports one borrowed owner, not arbitrary independently borrowed referents. |
| Callback | 11 | 11 | No new mechanism. |
| Abort | 17 | 16 | Both use ordinary Result propagation; the one-line difference is a local binding. |

These results do not demonstrate an ergonomics win for a new effect syntax.
They do show which repetition a producer could remove while emitting existing
IR. This is not the full capture-set proposal's larger corpus, its 115% token
test, its event-bus test, or its separate generic-owner test.

## Decision by mechanism and checking layer

### Capture retention: extend the existing boundary for general heap views

The safe `Vec<&i64>` refusal is a real expressiveness gap. The indexed adapter
is useful but restricts all referents to one frozen source owner. It does not
admit the original program unchanged or represent an arbitrary collection of
independently borrowed objects.

For general heap-retained views, the required core property is a checked retained
origin set, extending today's per-leaf origin machinery. A different surface
capture notation alone cannot authorize a type that the independent checker
currently bans. The surface can keep `Vec<&T>`; explicit capture ceilings may
later help opaque interfaces if they provide independent evidence.

A checked-IR extension would have to verify:

- every stored view's referent origins and exclusivity;
- retained origins through insertion, replacement, move, growth, removal and
  destruction, including inactive alternatives and partial initialization;
- that every retained loan is released before its origin ends, and that owner
  mutation cannot invalidate it;
- that serialized IR and authenticated interfaces cannot omit or invent those
  origins.

The producer may infer and elaborate these facts, but the existing independent
checker must re-establish them. The interpreter needs an independently enforced
corresponding storage/loan contract. No second trusted polymorphic core is
justified by the executed evidence. General heap views are **not implemented**
in this slice.

### Abortive effects: surface/elaboration sugar

For the executed error case, ordinary `Result` values and early-return edges
already express failure and deterministic normal-exit destruction. A lexical
abort notation could lower to those operations. The checker already verifies
result types, moves, drops and host authority; no newly trusted abort operation
is earned here. Arbitrary handlers, open effect rows, and nonlocal unwinding
were not implemented or established.

### One-shot suspension: library now, producer lowering if useful

The 24-line [prototype](../experiments/effects-d5/suspension.vva) stores an
`Option<S>`. Both explicit terminal methods take the state before calling its
consuming disposition; the wrapper's later destructor sees `None`. Abandonment
takes a still-present state and calls `cancel`.

This gives use-once ownership and ordinary scope cancellation without a new IR
instruction. Missing cancellation methods, repeated resume, escaped borrowed
state, and mutation under a retained shared borrow are refused with existing
named diagnostics. The raw-IR control independently tests use after consumption.

The checker newly verifies **nothing** for this prototype: its existing moves,
initialization, per-leaf loans, destructor calls and authority checks admit the
generated program. A future `yield`/suspension producer can emit typed frame
enums and ordinary calls while remaining untrusted for those properties.
Correct sequencing and full source-to-IR behavioral preservation are separate
claims; the finite source/IR differential runs here are not a universal lowering
proof. General heap-stored borrowed or self-referential frames may depend on the
capture-retention work above.

### Cancellation: a protocol obligation, not a generic effect-row guarantee

On ordinary abandonment, the wrapper invokes the declared cancellation method.
That invocation does not establish that its implementation compensates the correct recipient. The proposed
surface's false handler reproduces the original violation on both engines.
A method name, a consumed state value, and eventual destruction all remain
insufficient.

If the language promises rejection of omitted rollback, that guarantee belongs
in a checked protocol obligation or a client-required joint law over admitted
owner operations. Its evidence must name one request and all participating
state, bind to the actual implementation, and distinguish resumption from
compensating cancellation. A core must-consume obligation can prevent silent
abandonment, but an arbitrary discharge body still needs a semantic contract.

The independent checking/admission layer would need to verify terminal
discharge on every admitted exit and verify or authenticate evidence that each
discharge establishes the required product-state law. A proof of only the caller
result, only one recipient, or only handle disposal must not satisfy it.
Lowering remains untrusted: changing or deleting the compensation must invalidate
the law evidence even when ordinary ownership still checks.

This experiment implements the narrower library mechanism and supplies the
counterexamples for that next law slice. It does not claim to have implemented
static rollback verification or a general must-consume rule.

## Complete observed program table

There are **43 source programs plus one generated raw-IR control**. Twenty-seven
sources are admitted and have identical output on source/native,
source/interpreter, serialized-IR/native and serialized-IR/interpreter routes.
Sixteen source refusals and the raw-IR refusal preserve their named diagnostic.
Three admitted programs intentionally violate the protocol oracle. Each is bound
to its exact failure reason and full expected bad trace, so an unrelated protocol
error cannot be counted as the intended counterexample.

`E_D5_PROTOCOL-expected` means the independent history oracle rejected the
known wrong behavior; it is not a compiler refusal. `refused:CODE` means the
execution command rejected the program before invoking its engine.

| Program | Check | Native command | Interpreter command | Serialized IR | Oracle |
| --- | --- | --- | --- | --- | --- |
| `c_abort` | accept | exit0 | exit0 | parity | pass |
| `c_batch_escape` | E_BORROW | refused:E_BORROW | refused:E_BORROW | not-emitted | - |
| `c_batch_vec` | E_BORROW | refused:E_BORROW | refused:E_BORROW | not-emitted | - |
| `c_batch_workaround` | accept | exit0 | exit0 | parity | pass |
| `c_callback` | accept | exit0 | exit0 | parity | pass |
| `c_callback_ceiling` | E_AUTHORITY | refused:E_AUTHORITY | refused:E_AUTHORITY | not-emitted | - |
| `c_callback_forbidden` | E_AUTHORITY | refused:E_AUTHORITY | refused:E_AUTHORITY | not-emitted | - |
| `c_delivery_cancel` | accept | exit0 | exit0 | parity | pass |
| `c_delivery_join` | accept | exit0 | exit0 | parity | pass |
| `c_delivery_wrong` | accept | exit0 | exit0 | parity | E_D5_PROTOCOL-expected |
| `c_generator` | accept | exit0 | exit0 | parity | pass |
| `c_generator_twice` | E_MOVE | refused:E_MOVE | refused:E_MOVE | not-emitted | - |
| `c_race_timeout` | accept | exit0 | exit0 | parity | pass |
| `c_race_work` | accept | exit0 | exit0 | parity | pass |
| `c_race_wrong` | accept | exit0 | exit0 | parity | E_D5_PROTOCOL-expected |
| `c_suspend_disjoint_captures` | E_BORROW | refused:E_BORROW | refused:E_BORROW | not-emitted | - |
| `p_abort` | accept | exit0 | exit0 | parity | pass |
| `p_batch` | accept | exit0 | exit0 | parity | pass |
| `p_batch_escape` | E_BORROW | refused:E_BORROW | refused:E_BORROW | not-emitted | - |
| `p_batch_general` | E_BORROW | refused:E_BORROW | refused:E_BORROW | not-emitted | - |
| `p_batch_mutate` | E_BORROW | refused:E_BORROW | refused:E_BORROW | not-emitted | - |
| `p_callback` | accept | exit0 | exit0 | parity | pass |
| `p_capture_empty_once` | accept | exit0 | exit0 | parity | pass |
| `p_capture_empty_twice` | E_MOVE | refused:E_MOVE | refused:E_MOVE | not-emitted | - |
| `p_delivery_abandon` | accept | exit0 | exit0 | parity | pass |
| `p_delivery_cancel` | accept | exit0 | exit0 | parity | pass |
| `p_delivery_join` | accept | exit0 | exit0 | parity | pass |
| `p_delivery_wrong` | accept | exit0 | exit0 | parity | E_D5_PROTOCOL-expected |
| `p_generator` | accept | exit0 | exit0 | parity | pass |
| `p_generator_cancel` | accept | exit0 | exit0 | parity | pass |
| `p_race_timeout` | accept | exit0 | exit0 | parity | pass |
| `p_race_work` | accept | exit0 | exit0 | parity | pass |
| `p_suspend_abandon` | accept | exit0 | exit0 | parity | pass |
| `p_suspend_basic` | accept | exit0 | exit0 | parity | pass |
| `p_suspend_borrow` | accept | exit0 | exit0 | parity | pass |
| `p_suspend_escape` | E_BORROW | refused:E_BORROW | refused:E_BORROW | not-emitted | - |
| `p_suspend_forget` | E_NAME | refused:E_NAME | refused:E_NAME | not-emitted | - |
| `p_suspend_missing_cancel` | E_TRAIT | refused:E_TRAIT | refused:E_TRAIT | not-emitted | - |
| `p_suspend_mutate` | E_BORROW | refused:E_BORROW | refused:E_BORROW | not-emitted | - |
| `p_suspend_twice` | E_MOVE | refused:E_MOVE | refused:E_MOVE | not-emitted | - |
| `c_callback_drop_forbidden` | E_AUTHORITY | refused:E_AUTHORITY | refused:E_AUTHORITY | not-emitted | - |
| `p_callback_cleanup` | accept | exit0 | exit0 | parity | pass |
| `p_batch_dynamic` | accept | exit0 | exit0 | parity | pass |
| `ir_suspension_use_after_move` | E_MOVE | refused:E_MOVE | refused:E_MOVE | mutated | - |

The [runner](../tools/effects-d5-test.sh) checks the fixture inventory, exports
and checks admitted IR, compares all execution routes, and compares ten
current/proposed workload pairs. Its `results.tsv` reproduces this table.
The [recorded TSV](../experiments/effects-d5/observed.tsv) is evidence only;
it is not used to generate or approve program output.

## Qualification

The complete reproducible entry point is:

```sh
bash experiments/effects-d5/qualify.sh
```

The recorded qualification includes:

- fresh `sh tools/bootstrap.sh`, including the stored-seed bridge, consecutive
  current-emitter byte fixed point and `check-library`;
- all 43 source programs and one raw-IR control, with all four routes compared
  for every admitted source;
- **215** independent oracle checks, including legal event permutations,
  every event deletion/duplication and every truncated prefix of its hand-authored
  valid histories, plus request/serial and ordering mutations and controls that
  reject unrelated oracle failures as counterexamples;
- nine existing drop/closure/view fixtures, **18 route checks**, zero pending;
- `tools/check-independence.sh`: independent interpreter imports pass.

No compiler/library/seed implementation inputs changed after the baseline build.
No full repository gate, hosted CI, push, tag or integration is claimed.
The initial corpus launch exposed an AWK line-continuation syntax error; it was
fixed before the complete runs. The final checks above pass.

## What remains unproven

- General `Vec<&T>`, arbitrary borrowed heap frames, self-referential frames,
  and generative arena brands. The separate arena work is not repeated here.
- Static correctness of a cancellation method, a universal joint delivery law,
  law-to-implementation binding, or preservation of that law through arbitrary
  lowering/optimization.
- OS timing, races between threads, nondeterministic schedules, remote recipient
  failures, crash recovery, or scheduler fairness.
- Cleanup under traps, divergence or host termination. This baseline explicitly
  bypasses cleanup on traps. `std::mem::forget` is unavailable here; its `E_NAME`
  refusal is not evidence about every possible future discard mechanism.
- Independent verification of instrumentation or physical allocator accounting.
  The oracle checks actual emitted histories and destructor-entry events.
- A new capture calculus's soundness, separate-compilation cost, full annotation
  overhead, or the complete alternative proposal's kill-tests.
- A new native correspondence theorem. No Lean was used, no axioms were added,
  and no model-only proof is presented as an implementation proof.

## Three next slices and falsifiers

1. **Shared scoped heap views inside the existing IR checker.** Admit the
   unchanged `c_batch_vec` and a dynamically growing 1,000-element multi-origin
   variant without copying referent values. Keep escape, owner mutation,
   fabricated raw-IR origins and missing retained-loan rows refused. The
   positive cases must agree on both engines and the stored-seed fixed point
   must remain. One admitted stale referent, or admission obtained merely by
   deleting the blanket ban, falsifies the slice.

2. **A client-required joint law for the actual delivery state.** Bind a
   cancellation obligation to request identity, both recipient handles and
   their consuming/compensating operations over the admitted implementation.
   Good join/cancel must publish; `c_delivery_wrong` and
   `p_delivery_wrong` must fail before publication with a named law diagnostic.
   A different request's evidence, a caller-only law, a no-op cancellation
   body, or an omitted cleanup edge must not discharge it. One accepted
   wrong terminal snapshot falsifies the guarantee.

3. **A structured producer for two suspension points.** Lower a small yielding
   function and a nested timeout body to existing owned frame enums and the
   checked suspension interface. Exercise normal completion and cancellation
   at every cut, compare real recipient/resource histories on both engines,
   and retain moved-frame and escaping-capture raw-IR controls. Validate or
   explicitly delimit sequencing claims over the emitted IR; a changed yield
   order or dropped compensation that still obtains an advertised law
   falsifies that validator. Measure authored code separately from shared
   runtime/proof support before claiming a syntax or annotation win.
