# Formal witnesses for checked IR

The optional Lean suite checks scalar initialization, one native register-only return region, acyclic scalar calls and a restricted lending fragment. Each file witness starts with fresh compiler output. The native validator covers one closed straight-line i64 function named `probe` after a successful stack guard. Direct calls and lending have IR-level proofs and concrete tests on both production engines.

Production admission, build and gate decisions run independently of these proofs. The optional development command `sh formal/check.sh` adds no production dependency or gate.

## Reproduce on Linux x86-64

Use the compiler made by `sh tools/bootstrap.sh`. All proof modules use Lean 4.19.0 and its bundled library. To install the exact tool under the ignored worktree target directory:

```sh
mkdir -p target/formal-tools
archive=target/formal-tools/lean-4.19.0-linux.tar.zst
curl -fLsS --retry 3 https://github.com/leanprover/lean4/releases/download/v4.19.0/lean-4.19.0-linux.tar.zst -o "$archive"
printf '%s  %s\n' 6fe3ce97a58f44e2b3567d455b994eacec5bfe9ae7774f2a573444480ba813fe "$archive" | sha256sum -c -
tar --zstd -xf "$archive" -C target/formal-tools
export LEAN="$PWD/target/formal-tools/lean-4.19.0-linux/bin/lean"
sh formal/check.sh
```

`sh formal/check-safety.sh` needs only Lean. The full command also accepts `VELVALIA_COMPILER` for the checked compiler. The install and proof commands run separately from ordinary compiler builds and gates.

## What the kernel checks

- `Scalar.lean` gives each local an index bounded by the declarations, and each initialized slot a 64-bit bitvector. Literals write empty slots. Copy retains its source, move transfers it, assignment initializes a distinct empty immutable local, a binary instruction consumes both operands in order, and drop clears a live slot. Return requires that only the result remains live. Reusing a consumed slot as a destination is allowed. Erasing word payloads to unit gives the liveness checker. `initialization_safety` proves that every body it admits evaluates to an initialized word.
- `Native.lean` decodes a restricted subset of little-endian x86-64 bytes. It models register moves, zero-extended 32-bit and full 64-bit immediates, and register AND, OR and XOR. The validator starts with all four registers unknown. `return_refinement` proves that a validated body returns the IR word in RAX for every incoming assignment to RAX, RCX, R8 and R9. A correct translation that depends on a correlation the analysis loses may refuse.
- `Input.lean` parses the complete canonical entry text, including the final return. `checked_text_refines` connects that text and the exact supplied bytes to the two semantics. For each real pair, Lean's kernel reduces a concrete validation proposition and checks an application of the theorem. The proofs use no solver or native decision oracle.
- `Project.lean` selects the entry and checks the primitive type prefix of the compiler's canonical IR. It maps the ELF entry through an executable load segment, follows the current no-grant startup call and the stack guard's success edge, recognizes the frame setup and copies the region through the exact epilogue signature. Its file-location and I/O code remain an explicit bridge to the concrete files. The full compiler has already checked every function in each bundle.

The ISA model covers RAX at the epilogue. Correct hardware instruction semantics, successful frame setup, a valid stack and calling convention, execution reaching the selected entry, the ELF loader and OS remain assumptions for a hardware-level conclusion. The proof checks the supplied region bytes regardless of which emitter produced them. The production checker, backend, complete ELF and standard library have broader responsibilities outside this theorem.

`SafetyControls.lean`, `NativeControls.lean` and the shell checks exercise moved slots, missing cleanup, aliased consumption, a changed register, malformed text or bytes, and a genuine value-changing opcode mutation in an emitted ELF. The four source cases cover a literal, copies and consumption, mixed bitwise operations, and wide immediates.

## Direct scalar calls and shared lending

Run `sh formal/check-calls.sh` and `sh formal/check-lending.sh` with the same compiler and pinned Lean. The full `sh formal/check.sh` includes both. The new witnesses quote every canonical IR line and retain the original numeric function table. The independent production checker checks each whole passing file.

The scalar runner proves that the sole return admitted by the unfuelled call rules for the emitted two-parameter entry is `(x & 15) ^ y`, for every pair of 64-bit words. `Calls.lean` proves ordered consumption and fresh-frame substitution. `CallRules.lean` characterizes evaluator results by terminating derivations for the admitted graph. The runner checks acyclicity, duplicate consumption and two well-typed, value-changing mutants. Native results and the production interpreter are differential observations for concrete inputs. Native call/stack refinement remains open.

The lending runner selects a real call by caller and instruction position. It checks its operand types against the target, interprets the entire shared callee, then checks its inferred input index and projection suffix against the declared leaf. `Lending.file_lending` produces the result on arbitrary valid shared inputs. `Lending.transfer_origin` relates it to the consumed caller slots and return destination. For the ordinary slice closure, `Scope.scoped_origin` binds the returned descriptor to the caller-supplied allocation incarnation of the observed array local. The emitted caller supplies the positions of release and retirement. The small suffix grammar tracks the returned descriptor and refuses retirement while it lives.

The shared theorem covers normal origin transport; path construction assumes any executed index succeeds. It has no heap/bounds model, permission-tag allocator, branch joins or general destruction. The production checker also allows certain shared bound results from immutable static storage. Such producers are outside this fragment. See the [field-contract and owner-opacity design note](field-contracts.md).

The limited mutable proof checks the move-only inner identity in the emitted `FnMut` adapter. `Exclusive.linear_prefix` preserves uniqueness of an existing exclusive descriptor through every executed linear prefix. `Exclusive.exclusive_result` transfers the descriptor, with a bounded deadline, to the destination. It checks path overlap against other live caller slots and the supplied list of all competing external references. It assumes an already valid exclusive input. Creation and reactivation of exclusive loans, writes through them and whole-program alias analysis remain open. The concrete mutable program runs on both engines, and a second borrow of the same storage fails in production.

## Direct calls and typed cleanup

With `LEAN` set as above, run `sh formal/check-direct-call-refinement.sh`.
This separate witness uses the stored compiler. For each measured drop,
[Scoped.ordered_drop](ScopedDrop.lean) binds the opcode, owner, local and ordered
projection steps to the instruction's zero-based ordinal within that function,
counting silent instructions too. The empty path selects the whole local.
Aggregate claims must match this operand before the graph erases it. The
primitive-only reader accepts whole locals without a separate claim list.

For a record, `Scoped.Walk` relates field `j` to cleanup edge `j`. For an
enum it first indexes the tag, then field `j` within that payload. The edge
index is the total width of preceding payloads plus `j`. The
[shape comparison](FieldDropRefinement.lean) resolves aliases within each
payload and preserves order, repetition and empty variants. Resolving the
selected edge yields the next type's unique cleanup node. The last node
must also be the target of the drop action, even through a different alias.
In [direct.vvair](../tests/fixtures/authority_ceiling/direct.vvair),
`Fixture.direct_path` follows the call at `@18` through the drop at `@8` to
t7 File and proves that the caller's effective host row includes `file_close`.

The [whole-local pair](WholeLocalDrop.lean) removes the provider's ceiling.
At ordinal 0 of `provider::release`, [drop](fixtures/direct-inferred.vvair)
and [drop-if](fixtures/direct-inferred-if.vvair) both select local 0.
`WholeLocal.roots` fixes the complete inventory and requires empty aggregate
claims. For either file, `WholeLocal.caller_effect` follows ordinal 0 of
`app::close` through that provider to the t7 File cleanup. Each site has
one reference, which may be an alias. The closed trace forces `file_close`
into both assigned host rows. The caller's ceiling limits both to that
single operation. Additional non-host metadata can still propagate.

Check the charge before applying the caller's ceiling. In
`WholeLocal.charges`, erasing the caller's assigned row preserves its
effective summary but breaks effect closure. For each text and its
re-emission, the runner checks the complete `authority` report. The
checked closure digests differ between opcodes. Each report attributes
`file_close` to structural cleanup in `provider::release`.
With an empty caller ceiling, the stored checker reports
`app::close -> provider::release -> file_close` at `17:2`. Restoring the
provider's ceiling adds `(declared ceiling)` to that step for both opcodes.

The [spare local comparison](SpareLocalDrop.lean) keeps both functions
unit-to-unit. The only parameter of `provider::release` is local 0. Nothing
writes its File local 1. With [`@8 drop-if 1`](fixtures/spare-if.vvair),
`Spare.guarded` follows the caller's `@18` call through the provider to
the t7 cleanup. [Deleting that instruction](fixtures/spare-off.vvair)
leaves the File node intact. `Spare.omitted` proves the provider has no
edges and both functions have only empty closed traces.

`Spare.forced` proves that each function's assigned host row must be
`[file_close]` exactly when the site is present. With the site omitted,
a permissive caller ceiling accepts both empty and surplus rows.
[Tightening just that ceiling](fixtures/spare-off-empty.vvair) forces
both host projections to be empty. The stored checker refuses the guarded
site under this ceiling at `17:2` and refuses unconditional `drop 1` on
the uninitialized local at `8:1`.

The runner checks separate zero-parameter callers for `authority` because
unit is not an entry grant. Only the guarded control reports structural
`file_close`. This is a conservative charge. [Runtime cleanup](../docs/ir.md#operations)
depends on initialization. The proof makes no claim about executed closes.

In [field-drop.vvair](fixtures/field-drop.vvair), `Fixture.field_drop`
identifies the same File node through field 1 and the whole record's
second cleanup edge. Both fields 0 and 1 are File. `Fixture.field_claims`
proves that the retained operand is field 1. Changing both the instruction
inventory and the field claim to field 0 still fails the independent scan.

The [nested controls](OrderedDropControls.lean) change each index separately
in [two-level.vvair](fixtures/two-level.vvair). In
[grid-same.vvair](fixtures/grid-same.vvair), swapping paths between
instructions preserves every cleanup key and the multiset of paths. In
[grid-mixed.vvair](fixtures/grid-mixed.vvair), swapping the first two paths
and their File and ReadFile targets preserves the `file_close` row. The
claim changes fail the typed comparison (`some false`). Changing the
inventory to agree passes that comparison in isolation, but the scan of the
fixed file rejects it (`none`). The runner also checks the swaps as distinct
files and compares their re-emitted bytes.

The [variant controls](VariantDropControls.lean) use the original
[packet](../tests/semantics/ir/language__check__tests__payload_moves_and_field_writes_preserve_the_enclosing_enum_tag_0002.vvair)
and a [twin](fixtures/packet-twin.vvair). Each enum occupies four physical
rows and one type slot. Both functions use `@1:1` throughout. In `probe`,
ordinal 2 drops tag 0, field 0. Ordinals 4 and 7 drop the whole packet.
In `mutate_packet`, ordinal 0 drops a reference whose referent must resolve
even though it contributes no owning edge.

* `packet-boundary` moves t3 from Data to End. Both flat edges and the
  selected t7 survive. The nested shape check rejects the new boundary.
* `packet-retag` moves the whole payload to End and changes the claim to
  tag 1. The original End is empty. The edited shape and operand both fail.
* `twin-retag` changes only the tag. Edges 0 and 2 reach the same t7 Box.
  The claim fails at ordinal 2. Changing the inventory too passes the typed
  comparison alone and fails the independent scan.

These edits compare supplied evidence with fixed files. As separate texts
the edits pass the static drop comparison with matching evidence. The stored
checker rejects the first text at the later read and both retags at the
unguarded projection. The runner also checks three distinct files with
consistent guards and reads. It compares re-emissions after accounting for
the source filename and physical locations inserted by the printer.

For a fixed array, the type row gives the element type index followed by
the extent. A literal `field j` requires `j < extent`. Every valid slot
follows the same cleanup edge. The [array controls](ArrayDropControls.lean)
use two files that differ only in the literal at ordinal 1. One drops
[slot 0](fixtures/array-first.vvair) of an array of two File values and the
other drops [slot 1](fixtures/array-second.vvair). The whole drop at ordinal 2
has the same source location. Exchanging the slots preserves both actions.
Shrinking or growing the array around slot 0 also preserves the edges and
effects. The retained operand distinguishes the slots and the descriptor
comparison checks the exact extent.

The [conditional twin](fixtures/array-first-if.vvair) changes only `drop` to
`drop-if` at ordinal 1 of [slot 0](fixtures/array-first.vvair). The whole
drop at ordinal 2 stays unconditional. Both instructions use `@12:1`.
`Arrays.mode_pair` holds each file fixed in turn. Flipping the mode in the
action preserves every cleanup edge and the `file_close` row. The action
and the retained claim must each match the opcode. Changing the inventory
to agree with both still fails the file scan. `Arrays.mode_positions` also
rejects moving the conditional action to ordinal 2 or adding a second
action at ordinal 1. In a separate checker control, the runner inserts an
earlier drop of slot 0 in both files. The conditional repeat checks and
re-emits unchanged. The unconditional repeat fails with `E_MOVE`.

The [empty array](fixtures/array-empty.vvair) admits a whole drop with an
empty host ceiling. Its element reference must still resolve to File, even
though the array contributes no cleanup edge. The runner checks that the
stored checker rejects slot 0 at extent 0 and other out-of-range literals.
The reader accepts plain decimal array operands and field indices fitting
the measured 64-bit `usize`.

The [controls](ScopedDropControls.lean) redirect the cleanup to t6 or
replace File with a scalar or ReadFile. The direct call and effect checks
still pass. Changing both parameters to t6 f64 gives a checked scalar
control. The site comparison now accepts t6 and rejects t7. The control
stays outside the accepted file set.

The proof assumes an authorized principal and digest, stable private ASCII
files including the final LF, faithful hashing and quotation, and the stored
checker. The result covers static `drop` and `drop-if` sites in these
standalone layouts with empty destructor lists. The scan retains tag tests
and branches. The graph includes every payload and both branch arms. It
establishes no runtime active tag, reachability, liveness or destruction
count. General IR decoding and dynamic `index LOCAL` projections remain
outside this proof.

## Facts at program points

The program-point witnesses use Lean 4.19.0 and the bootstrapped compiler.

```sh
sh tools/bootstrap.sh
bash formal/check-points.sh
```

The command writes its six full IR inputs, Lean witnesses, production
diagnostics and timing/size tables under the printed `target/point-run.*`
directory. It runs the ordinary checker, interpreter and native engine. Lean
quotes the canonical IR independently of the production proof query. The older
`formal/check.sh` can run on the formal2 producer without this stack.

One table, `tools/ir-effects.table`, states every IR operation's operand
roles (initialized, consumed, observed, overwritten, moved or loaned) and the
rows the bounded-loop fragment admits. `sh tools/ir-effects.sh` generates
both the kernel's scalar-fact invalidation
(`src/check/kernel/spec_flow/effects.vva`) and the Lean decoder
(`formal/TransferTable.lean`); `--check`, run by the local and hosted gates, refuses a
stale table or a hand-edited generated file. The generator also refuses a
table whose variants or fields differ from `ir::Op`, and an admitted Lean row
whose copy, move or forget set differs from the kernel's invalidation.

The production ownership checker referees the table's roles independently of
the generator. `tools/ir-effects-referee.awk` inserts a `drop` probe before and
after each reachable instruction of checked IR (a source fixture and a
hand-written callable with an argument in `tools/fixtures/ir-effects`, and five
checked conformance/semantics files), runs `velvalia check`, and classifies
each operand local as dead (E_MOVE at the probe), loaned (E_BORROW) or live; a
first diagnostic of another class elsewhere fails closed. A def must be dead
before and live after, a use dead after, an observed operand unchanged and
alive, a whole-local loan base loaned, a drop dead after, an assign live after.
The `ir-effects-roles` gate suite requires agreement on every observation and
an observation at every one of 48 operand fields, and refuses seventeen role
mutations, including invoke/dyn-call arguments and four strengthening ones
(def or use judged as a write, observe as a loan, drop as observe). The
whole-local probe cannot see partial moves (judged as writes) or immediates,
and still accepts a read or tag-test place judged as a write; `tag`,
`image-ref` and the depth-targeted branches have no producer instance in the
inputs.

Loans reached through `deref` are invisible to that probe (the reference stays
droppable); `tools/ir-loan-model.awk` closes the gap with a small loan model,
refereed the same way. On straight-line checked IR it tracks each loan's
footprint (root local and path) and holders (moves, copies, projected leaves,
aggregates, intrinsic and call results that can carry a reference, located by
the table's operand roles). A loan lives until every holder is dropped or
consumed, and while a loan reborrowed through one of its holders lives. Its
probe inserts `borrow NEW shared|mut Q` for each earlier loan's place, its
prefixes and sibling fields, so a loan reached only through a reference is
seen at its owner; it also drops owned roots, and for owned arrays probes
each slot, the whole array, a dynamic index, an out-of-bounds `field` and
putting each moved-out value back into each slot. The `ir-effects-loans` suite
requires agreement on every probe, refuses the model with any one rule removed
(holder scope, deref chain, reference crossing, shared/shared, field split,
dynamic index; pair carrying; slot moves, exact-slot refill, slot bounds), and
checks source mutants (overlapping borrow, owner move, equal indices trapping
R0003 on both engines, index-based or duplicate-leaf split, caller owner use,
wrong declared input; reused, read or whole-borrowed moved slots). The suite
runs the dynamic disjoint-loan, pair-transport and affine-array fixtures on
both engines.

The transfer audit is part of the same gate. It compiles a small oracle from
the checkout's actual `src/ir_text.vva` reader and
`src/check/kernel/spec_flow.vva` fact transfer (no compiler rebuild). On admitted
producer IR, sentinel bounds reveal each directly invalidated slot. Lean
checks that every decoded copy/move has the documented operand direction
and every decoded effect covers these slots, including the guard, selected
read and backedge. A separate source fixture supplies the whole-local
move; the base, shorter descriptor and non-strict branch supply the other
shapes. The gate mutates four table entries (a swapped assign direction, an
unconsumed binary operand and two unloaned bases), regenerates only the Lean
decoder, and requires both the stale-output check and the row comparison
against the compiled kernel to reject each one. It also refuses one hand edit
to each generated file. Shared borrows conservatively forget the base slot,
although they do not write it at runtime. This is a regression cross-check of
the covered grammar, not a full simulation of the production checker or an
authority to remove a runtime check.

`PointFacts.Holds` quantifies over every finite execution prefix ending
immediately before a selected instruction. At a join, each reachable incoming
edge must establish the claim. A backedge counts on every visit. In the
inherited scalar semantics, `PointFrames.steps_cons` identifies a returning
instruction transition with the head of the unfuelled evaluation. The frame
rule keeps assertions over slots outside the destination and consumed operands.
For a direct scalar call those operands are the actuals, and the result slot
receives the return from the numeric target. This rule covers a scalar frame.
A descriptor additionally requires a valid referent and the current extent.

The D3a witness follows the unsigned word used at a real call to the clause
on its numeric target. The D3b witness follows an observed length through an
exact shared reborrow to a literal index of the same immutable descriptor.
It checks a projected read and a shared element borrow. The suite exercises
both operand orders and both continuing-edge polarities.
The supported fragment has one parameter, one structured branch and one
selected site. The symbolic state and the concrete state step through the
same selected instructions. Early return cuts off a path, and all remaining
paths to the site must establish the obligation. Each inverted guard has a
concrete counterexample. Unknown instructions and unsupported graphs decline.

For the bounded loop, the decoded entry guard establishes that the original
count is at most the original descriptor's length. The taken path through
the loop test compares the current index with that count. Slot transfer
chains must identify the index used at the read, the guarded count, and the
read's current descriptor. The proof checks initialization, the read prefix
and the entire backedge for the observations they must preserve. It does
not need an invariant for the sum or an arithmetic proof about the increment.
Normal arithmetic results and consumed slots can be forgotten. Unsupported
calls and projected writes decline. A separate finite evaluator follows
the emitted zero-argument wrapper through the guard, loop and subview and
computes the failing indices and lengths of the three edits.

A second witness reaches the baseline read twice in the typed slot model, at
indices zero and one with extent two. `PointRead.file_read_agreement` shows
that the guarded read and a read omitting its length comparison agree on
every such reachable state for every heap. Both still check shared access,
lifetime and the backing element. This comparison uses formal2's allocation
generation and reference path. The executable
compiler, ordinary guard enforcement, source lowering, general runtime loan
semantics and native code generation have no new refinement proof. Nothing in
the producer or either execution engine consumes these certificates.

The [shared actual-IR step experiment](ir-step/README.md) supersedes the
specimen-specific point/vector binding correspondences. It independently
decodes every selected row, verifies the entry and all reached predecessors
with the same typed slot/borrow/move relation and formal3 Reach, and
attaches formal6 physical effects to vector deltas. The original bounded
slice read, moving vector loop and a third loan/drop/grow/refresh loop
certify at their numeric sites. The stale edits, P7, conflicting loan,
failure-as-success and unknown opcode controls refuse. A generic decoder
and executable transfer audit check operand roles and edge effects.
The former native omission experiment remains historical; no permission
is exported from this replay. It is not a production gate, a production
simulation, or a new certificate format.

The same experiment now includes a concrete operational refinement:
`IRStepConcrete` stores exact typed 64-bit words, descriptors, backing
contents and loans; `IRStepRefine` proves entry, every opcode transition
(including arithmetic and allocation traps), and concrete path projection.
`IRStepSafety` reflects verified reachability into actual bounds, current
stamps, loan exclusion and push readiness/delta safety. Both binding
predicates export these consequences; a proof-carrying driver witnesses
the three actual positive executions and two allocation refusals. Run
`bash formal/ir-step/check-refine.sh` after the combined replay. Production
interpreter/native correspondence to this concrete semantics, ABI, host
allocation and general calls remain outside the proof. No guard omission.

## Native bytes for closed scalar entries

The [native byte validator](lower-refine/README.md) adds an independent x86-64
register/flag semantics and checks the complete actual emitted region of closed,
unprofiled scalar terminal entries. The accepted caller/frame contract is
explicit. Checked signed/unsigned arithmetic and traps, branches, back/leave
jumps and returns have terminal observable refinement into a concrete IR Reach
for every incoming register assignment and every finite machine prefix.
The three existing point/vector/loan-refresh proofs retain their previous
boundaries. Run `bash formal/lower-refine/check.sh` with pinned Lean.

Formal-foundations lesson: a native certificate must preserve the frame and
runtime registers required by its own entry/exit contract. The validator refuses
an emitted RBP-clobber mutant even when RAX would still contain the expected word.

## Parameterized scalar storage and cutpoints

The [parameterized scalar validator](lower-param/README.md) checks the
actual emitted callable region for a straight-line path of scalar transfers
from entry to first return. It binds up to six incoming word parameters to the
ABI registers, proves live-local storage correspondence at every enumerated
IR cut, and checks bounded frame transfers and saved-register restoration
for all incoming words. Two real wrappers select a register-pressure callee.
Separate ELF, IR and cutpoint or storage mutations refuse. Run
`bash formal/lower-param/check.sh` with pinned Lean. Parameterized checked
arithmetic and slice/vector machine refinement remain open.

## Sealed owners at unit boundaries

`sh formal/check-sealed.sh` uses the pinned Lean and `VELVALIA_COMPILER` (default
`target/velvalia`). It regenerates the Snapshot provider, checks its constructor,
private-field wrappers and exact scalar call targets, and runs the XOR probe
on both engines. The file witnesses include the original and changed encodings,
the split readers, a stale model and a changed public initial value. The
[sealed-owner rule](sealed-owners.md) specifies unit origins, link evidence and
native layout invalidation. Run `bash formal/check-unit-seal.sh` for the production
access rule over authenticated unit views and transfer across a private edit. It
quotes the raw provider and client files, including the changed half, two-word
and pre-seal field-borrow controls, and invokes the selected compiler on them. The joint-reader
law and its behavioural reuse theorem run in the optional Lean model.

The [emitted counter binding](sealed-binding.md) connects the mutation and
located-trap rules to all four bodies of the mutable counter. Run
`sh formal/check-sealed-binding.sh` with the same pinned tools.

## Owner-bound split partitions

Run `LEAN=/path/to/lean sh formal/check-split-partitions.sh` with Lean 4.19.0.
[Disjoint ownership models](ownership/README.md) adds guarded index selection,
return-pair transport and affine-array slot transitions, with production IR
bindings and checked mutants.
[Linear Vec field loan](vec-field-loan/README.md) models an adjacent `vec_push`,
its incoming edge and the caller's owner discharge, and records the production
checker verdicts for the associated IR controls.
`SplitPartitions.lean` transcribes the first-difference rule of the checker and
models successful dynamic selections independently as disjoint subsets of logical
owner cells. `reachable_sound` proves separation for every pair of admitted
paths in a guarded live state; `unique_live_child` and `unique_live_prefix`
prove uniqueness of a live site/side's child, not of all its descendants.
The model permits arbitrary in-bounds unequal indices and nested regions.
The checked controls show why prefixes, unrelated sites and live-site reuse
cannot establish disjointness, including reversed flat indices across two
incarnations. Retiring all paths allows reuse; retaining a descendant prevents it.

The proof assumes successful runtime index checks, faithful owner and path
provenance, minting only at the intrinsic (sides 0/1), empty paths for other
origins, caller-local path transport and complete tracking of live loans and
retained effects. It proves preservation under the modeled guarded acquisition
and retention transitions, not correspondence of the full production checker,
control flow, interpreter or machine code. The runner checks warnings as errors,
audits the acceptance theorems and controls, and detects drift in the modeled
source rule.

[Resolved write invalidation](write-invalidation/README.md) models dependencies
through aggregate loans, descriptor replacement and the selected callee's
checked write summary.

## Ancestry join (Slice 1)

Run `LEAN=/path/to/lean sh formal/check-origin-rule.sh` for the
[root rule for `resolve_origin`](origin-rule/README.md): the exact verdict of
the stored seed, or of `VELVALIA_COMPILER`, on 18 programs, the verdicts
measured under three uncommitted patches of the rule, and a model of its open
points. The verdicts must equal one whole measured column: the baseline before
the footprint form entered the checker, the footprint column since then.

Run `LEAN=/path/to/lean sh formal/check-ancestry-join.sh` with Lean 4.19.0; it
needs no compiler. [Ancestry join](ancestry-join/README.md) proves that an
accepted normalized join certificate preserves the cell-wise ancestry
representation of either predecessor and keeps every incoming restriction.
Independent ghost histories refute four weakened joins. Its file binder
checks packets against complete quoted IR and refuses, as a whole, any file
outside the Slice 1 fragment. The current fixtures are
hand-authored; binding production captures is the next step.

Run `LEAN=/path/to/lean sh formal/check-referent-cut.sh` with Lean 4.19.0; it
needs no compiler. [The cut of a stored shared reference](referent-cut/README.md)
models the root that the referent of a `&T` in parameter storage has, with
the links by which the kernel excuses an access, and proves from the three
facts of `docs/ir.md` that an access the kernel test admits touches no cell a
live or retained exclusive loan covers unless the accessing reference
descends from that loan. It proves that a borrow through a held reference,
a shared borrow that copies a shared reference among them, the end of a
loan and a join keep the link invariant, so the loan states those steps
reach need no assumption about links. A join is one of the steps: `merge`
records a loan with the invariant on either path, a holder with a loan on
one path only is listed with that loan and no reference for a run that came
by the other, and the descent the access theorems state is one on the path
the run took. The step asks a run of the path the run came by. Of the other
path it asks a condition on the loans and the possibly live locals the
kernel has there, which names no memory, so a join with a path this memory
cannot run is a step too. The model keeps the kernel's `live` and `maybe_live` beside
the loans, and its borrow step asks only the two liveness tests of
`Op::Borrow`. It derives that such a holder is not live, so no access goes
through it, that it is possibly live, so it is no destination, and that
every reached state has one loan for a holder. A backedge `validate_merge`
accepts keeps the invariant of each loan. The holder a join leaves may have several sources: the walk through it
follows a path for each, `finish_path` joins their links, and the access
theorems and a borrow through it, exclusive or shared, are proved with
every source.
Controls drop each fact, the link invariant, the retired footprint and
the retirement of a link in turn, and show what a join that kept a link
proven for every source, or a walk that took the links of its paths
together, would cost. It also shows that `bound_covers`
without the cut dropped no restriction, for a reason that was false in
memory. The model assumes that exclusive storage is a tree and, beyond those
steps, that a proven link is a true descent. It has no moves, calls or
interior mutability; the README lists what is outside.

## UEFI M1 frame conservation

Run `LEAN=/path/to/lean sh formal/check-m1.sh` with Lean 4.19.0 after
`sh tools/bootstrap.sh`. The script rebuilds the M1 kernel IR and success PE,
pins their SHA-256 values, and checks sealed function slots 4–11, their trap
sites, type slots 20–23 and the three leaf calls. It then builds the Lean
modules in an ignored Lake package and audits every public theorem's axioms.

`M1Frames.lean` models the sealed API after `Machine.memory` as ordered
effects over a two-frame ledger, page owners and PTEs. `conservation` and
`all_prefixes` prove that every valid state stays partitioned (free, held or
mapped at exactly one slot) and that checked owners balance across take,
release, map, refused map, unmap, run, close and finish. A terminal kernel trap
has no continuation. `M1Contract.lean` states exact map acceptance, refusal
without owner or PTE stores (including an occupied slot), the retirement order
scrub, PTE clear, INVLPG, owner clear, held, then publish, and that `run`
preserves every owner for each child event and deadline. A swapped layout maps
successfully but `run` returns Unmapped. The kernel fixture and every live state
reclaim to a finished provider. `M1Census.lean` reaches all 14 live partitions
and counts all 6,144 map decisions.

`M1Native.lean` decodes eight fixed byte regions of the success PE's map,
unmap and run leaves. The occupied-slot branch and the retirement stores are
decoded instruction by instruction. The other groups are compared byte for byte
as audited units. `M1Binding.lean` proves that the emitted bytes produce the
model's ordered trace on every valid state and call. The controls `bypass`
(occupied branch falls through to the rights check) and `late` (INVLPG moved
after the publish) leave the bytes decodable, but the script requires Lean to
reject them. `late` reaches the same final state, so only the effect order
catches it.

Register meanings and the leaf-entry ABI, the semantics of the fixed byte
groups, the firmware, page-walk and TLB hardware, and the child body are
assumptions. The proof covers one CPU and the cc6d82f8 success image.
