# Linear Vec field loan

Run `LEAN=/path/to/lean bash formal/check-vec-field-loan.sh` with Lean 4.19.0
a bootstrapped compiler. Set `VELVALIA_COMPILER` to select a different
binary. This optional check quotes the full accepted and refused IR files.
Both production engines return `42` on the accepted loan fixture. The runner retains
the emitted ELFs and compiler, IR and ELF digests under
`target/formal-vec-field-loan.*`.

[VecFieldLoan](../VecFieldLoan.lean) models the direct push witness. The
qualifier is an exclusive reference to a one-field linear struct containing a
Vec. Its mutable `deref field 0` borrow feeds the first argument of the
adjacent two-argument `vec_push`. The
[IR kernel](../../src/check/kernel/mutations.vva) checks a broader rule using
callee summaries and resolved origins on reachable edges.

In the [accepted fixture](../../tests/fixtures/linear-sealed/payload-push.vvair),
function 0 `record` borrows at offset 4 (`20:9`) into local 2 and consumes that
receiver at offset 5 (`21:9`). The origin is caller `probe`'s local 1.
Its whole-local loan at offset 2 moves to
`record` through the call at offset 4, and `record` releases it before return.
The caller moves the Vec out at offset 6 and discharges the shell at offset 7.

## Incoming control edges

[StructuredControl](../StructuredControl.lean) models the stack walk in
`control_jumps` in the [interpreter](../../src/interpreter.vva) and the delimiter
placement in `emit` in the [native backend](../../src/native.vva).
The scan obtains a row witness when it opens a region, sees an `else`, or closes
a region. Loop transfers count enclosing loops and defer breaks to the selected
loop's close. Every emitted jump targets the row after an `else`, `end`, or
`loop`. `protected_consumer` applies that result to the direct adjacent-push
model. A jump to that push would require a delimiter at the borrow row, which
instead has a single fallthrough edge to the push. The checker validates
delimiter nesting and loop depths even on dormant paths.

[The incoming-edge control](incoming-bypass.vvair) places `vec_push` at offset
6 (`26:5`). The `else` at offset 3 jumps directly to it after an ordinary
borrow at offset 2. The other arm reaches it through the projected borrow at
offset 4 and the `end` at offset 5. Lean binds both jump destinations, the
receiver and the call argument that selects the branch. The checker admits the
linear fixture by checking the push against both incoming origins. The two
entries return the Batch length after pushing into the ordinary Vec or into
Batch, so both engines return `0` and `1` respectively. The
[depth-indexed loop conformance fixture](../../tests/conformance/ir/targeted_loop_transfer.vvair)
binds both loop transfers and returns `3` on both engines.

[ControlMap](../ControlMap.lean) compares the checker targets from
[spec_flow](../../src/check/kernel/spec_flow.vva) with the interpreter's
control jumps and successful same-frame fallthrough. This includes both
arms of an if, including the alternative of an if without an else, and
loop entry, loop close, and depth-indexed break and continue. The target
projection retains the destination of every Reset. Return and trap have
no same-frame successor. The end-of-body index can appear as a destination
but has no instruction. Vec adjacency follows from coverage and the typed
delimiter at the predecessor of each jump target.

The model uses the shared structured delimiter scan as a reverse trace of
writes to the two maps. Source inspection establishes which production writes
correspond to each case. The observer also compiles the two production map
builders against opcode projections of the four raw IR fixtures. Lean checks
the captured cells against both model projections. The linear-owner fixture
executes the jump from offset 3 to 6. Removing that checker cell's successor
while leaving the interpreter map intact fails the coverage check. The
[sentinel fixture](control-sentinel.vvair) checks a final break target equal
to body length in dormant code. The scan proof covers control targets only.
The empty state used by `calls::forward` on backedges remains a separate
dataflow obligation.

All PCs use function-relative rows of checked velvalia IR and entry at row 0.
A call enters another frame at row 0. Its successful same-frame continuation
is the next row. The proof binds the fixtures by file, body and numeric offsets.
The native runs use the unoptimized Linux x86-64 backend and the runner records
ELF byte identities.

## Owner and trap state

The runner checks that the production checker refuses replacement and the
different-receiver control with a replacement through the protected loan.
It checks admission of forwarding, an intervening branch, and a dormant
projected borrow. Lean requires each control to decode the typed borrow and
checks its verdict under the direct adjacent-push model.

The transition proof starts with one initialized owner, a faithful field
layout and resolved origins for all competing loans. It preserves the owner
while appending the element and checks that the owner cannot be discharged
through a live loan. On a failed growth step the existing logical payload is
unchanged and execution traps before the caller can settle the owner. The two
outcomes assume that allocation checks precede publication. The native
`intrinsic_vec_push` growth path allocates before publishing pointer or capacity
and writes the element before publishing length. The interpreter's `VecPush`
allocates a child before appending it. The proof covers the logical payload
and terminal trap boundary. Allocator internals, transient locals, physical
layout, native instruction refinement, and unwinding are outside its scope.
