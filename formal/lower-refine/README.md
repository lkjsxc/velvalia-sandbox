# Native byte validation: closed scalar functions

This optional Lean experiment validates the complete emitted body of a closed,
zero-parameter scalar function, from the end of successful frame setup to its
return epilogue or arithmetic trap. It covers `usize` and `i64` checked addition,
subtraction and multiplication, scalar copies and moves, comparisons, boolean
negation, structured branches, forward/back/leave jumps and an `i64` return.
It accepts register-only bodies and refuses spills, calls, slice operations,
vector operations and every unknown instruction.

The result is **terminal observable refinement**, not an instruction-by-instruction
state simulation. This is the bounded arithmetic/control/return delivery allowed
by the assignment. The parameterized slice and vector machine-refinement task
remains open.

## Reproduce

After the ordinary stored-seed bootstrap:

```sh
export LEAN=/absolute/path/to/lean-4.19.0-linux/bin/lean
export VELVALIA_GATE_JOBS=4
sh tools/bootstrap.sh
bash formal/lower-refine/check.sh
# Optional empirical observation of these same saved ELF files; requires GDB:
VELVALIA_OBSERVE_ELF=1 bash formal/lower-refine/check.sh
```

The compiler can be selected with `VELVALIA_COMPILER`. The script recompiles its
Lean dependencies into a fresh private directory, builds actual ELFs from the
same checked canonical IR with optimization disabled, quotes the actual region
bytes and numeric selected function, checks every certificate in Lean's kernel,
and runs both production engines. The native CLI observation separately compiles
the same canonical IR through `run`; it does not execute the saved ELF whose bytes
are quoted. It is a same-IR empirical cross-check. The theorem concerns the quoted
region under the stated entry, mapping, immutable-image and runtime contracts.
Outputs, complete Lean logs and timings stay
under `target/lower-refine/check/`. Nothing consumes a cached positive proof.
The optional `VELVALIA_OBSERVE_ELF=1` stage uses GDB to observe RAX at the exact
saved image's return/trap cutpoint, checks the subsequent inferior exit and
checks that the on-disk image remains unchanged. Software breakpoints alter
in-memory instruction bytes while debugging. This is debugger-observed empirical
evidence for the same artifact, not an extension of the theorem or a proof of
the loader/epilogue/runtime contracts. Requested observation fails explicitly if
GDB or tracing is unavailable.

The predecessor point/vector/loan-refresh checks remain separate:

```sh
git worktree add --detach target/stack be4fe3917
(cd target/stack && VELVALIA_GATE_JOBS=4 sh tools/bootstrap.sh)
export VELVALIA_P7_RUNTIME=/absolute/path/to/runtime-mut1.vva
bash formal/ir-step/replay.sh
bash formal/ir-step/check-refine.sh
```

Those three selected-IR witnesses still return 42, 45 and 15. They are **not**
native-byte-certified by this scalar validator. Their replay must not be counted
as coverage of the missing slice/vector machine semantics.

## What the kernel checks

### Independent arithmetic and machine execution

`LowerArith.lean` defines ADD/SUB result bits, unsigned carry/borrow, signed
overflow, IMUL, MUL's full high word and the subsequent TEST. These definitions
use word arithmetic and architectural flag meanings; they never invoke an IR
transition. The theorems `native_checked_correct` and `native_trap_iff` hold for
every pair of 64-bit operands and both signednesses. In particular, representable
negative results are normal, unsigned subtraction below zero traps, and unsigned
multiplication checks the high word instead of using signed overflow.

`LowerMachine.lean` executes independently decoded register/flag operations.
Its partial evaluator starts with every incoming register and flag unknown.
Unknown values are never guessed. IMUL/MUL leave ZF and SF undefined; a branch
that needs an undefined flag refuses. A successful partial-evaluator step is
proved correct for every related architectural state by `track_sound`.
`run_sound` constructs the corresponding machine trace. `terminal_unique`
and `every_prefix` cover every finite prefix of that deterministic execution.

`LowerGuard.lean` additionally executes the canonical checked-arithmetic
schedules through genuine machine steps, for every pair of operand words and
arbitrary other register/flag values. `checked_execution_refines` proves the
result equals concrete checked arithmetic; `every_guard_execution` handles every
finite prefix. The schedules include JNO/JNC, or MUL followed by TEST and JZ,
and the complete arithmetic-trap arm. This is a local instruction-schedule
theorem, with symbolic cutpoint addresses and an appended return observation.
It does not by itself prove a mapping from every emitted byte sequence or live
IR operand to that canonical schedule.

SETcc is admitted together with its immediate, matching MOVZX as one normalized
instruction. A standalone additional MOVZX is supported too. Jump targets must
be recognized instruction boundaries, so a jump into the middle of this combined
sequence refuses.

### Actual bytes and mandatory guard structure

`LowerDecode.lean` reads little-endian machine bytes in Lean and decodes the
entire region, including unreachable bytes. It independently computes signed
relative branch destinations and checks all branch and fallthrough targets.
It refuses an incomplete epilogue, unknown opcodes and writes to the protected
frame/runtime registers. No external disassembler is an instruction authority.
The external trap address is located from the prologue's stack-failure jump;
body trap jumps must use that address. Handler identity and behavior remain an
external runtime contract, not something proved by matching the address.

`LowerValidate.lean` also checks every arithmetic site's operation and
signedness against the selected IR's arithmetic-site sequence. Each admitted
arithmetic instruction must retain its precise conditional normal edge and
complete cold trap arm, including the trap code and target. This structural
requirement rejects removal of a guard even when a particular closed program's
result is unaffected.

That site sequence is not a proof of operand/register correspondence at every
IR instruction. The whole closed-execution comparison establishes the observable
guarantee. The universal arithmetic lemmas establish the local ISA operation
and flag law. Neither result is described as a parameterized function proof.

### Accepted entry and frame contract

This experiment accepts only the **ordinary, unprofiled, no-grant, zero-argument
scalar-result terminal entry**. It is not a general callable-function ABI
certificate. The ELF locator requires the startup sequence that loads RSP from
CONTEXT, clears EBP, calls the selected entry and immediately stores RAX into
the runtime result slot. Profiling inserts a separate startup call, and grant,
child, argument and wide-result setup are outside this admitted signature.

The contract is derived from `src/x86.vva`, `native.vva`'s prologue/epilogue
and `native/platform.vva`'s entry, trap and completion paths:

| Register class | Entry/exit obligation | Body policy |
| --- | --- | --- |
| RSP/RBP | A valid allocated frame and saved return chain must survive until the exact epilogue restores RSP from RBP, pops the caller RBP and returns; terminal runtime reporting also needs a valid stack. | Preserve both; memory writes and stack instructions are unsupported. |
| R12 / CONTEXT | Normal return stores RAX through it; the trap handler stores code/location through it. Its initial context must be valid. | Preserve it. |
| R13 / STACK_FLOOR | Carries the runtime stack boundary established before entry. | Preserve the established runtime invariant. |
| RBX | Startup's stack-reservation temporary is dead before the terminal entry call; the completion path does not read its incoming value. | May change under this specific terminal-entry contract. |
| R14/R15 / LINE/FILE | Incoming values are dead on normal terminal-entry return. Arithmetic trap arms explicitly install metadata; source-location agreement is outside the observable. | May change under this specific terminal-entry contract. |

Accordingly `protectedReg` is exactly RSP, RBP, R12 and R13. The trace
preservation theorem applies this one stated policy to every admitted function.
It preserves valid incoming cells rather than proving their initial validity.

General function allocation is a different contract. The allocator pool includes
RBX/R14/R15 and records them as saved when assigned. `native.vva` emits frame
stores after setup and matching loads before its epilogue. This experiment
refuses those memory instructions; it does not claim to prove that restoration.
A real register-pressure specimen returns 36 in both engines but is refused as
an unsupported saved-register frame. Its refusal is a scope control, not a
negative control with a byte-certified baseline.

The sample/unwind registers mentioned in `native/profiling.vva` belong to its
signal-handler helpers. The handler initializes that state from its context and
the restore path uses `rt_sigreturn` to restore interrupted registers and flags.
That is not a dedicated-register invariant of ordinary application bodies.
Profiling is nevertheless explicitly excluded: asynchronous handler semantics
are outside this model. A real `--profile` build must fail startup selection.

### Concrete reachability and the exact theorem

The concrete execution is independently obtained through the proof-carrying
`IRStepConcreteRun.advance`. Acceptance requires all of the following:

1. The selected program is in the closed scalar fragment.
2. `IRStep.verify p = true`.
3. The entire supplied byte region decodes with valid targets and protected
   registers, and its mandatory arithmetic guard policy passes.
4. Native partial evaluation reaches a terminal outcome.
5. That outcome equals the independently reached concrete-IR outcome.

`every_finite_execution_refines` then proves that, for every incoming register
assignment and every finite native execution prefix, there is a genuine
`IRStepConcrete` Reach with the same observable outcome. A still-running prefix
may stutter at the concrete entry. A returned or trapped prefix agrees with the
concrete terminal state. `validated_terminal_exists` additionally proves that
the terminating native trace exists for every incoming assignment; termination
is not an assumed premise. Quantification over incoming registers establishes
independence from their arbitrary initial values; it does not introduce function
parameters. Since this fragment has no observable intermediate memory effects,
the running-prefix clause adds no intermediate-state correspondence.

The observable is running, a returned 64-bit word, or a fault category. This
slice proves arithmetic trap category agreement (R0001), not preservation of
source filename, line, column, diagnostic text or cleanup order.

The existing selected-IR decoder names its zero-parameter entry convention
`.vector`. Here `closedScalar` restricts locals and instructions to scalar
operations; that historical mode name does not admit vector operations.

The supplied fuel limits certificate search, not the theorem's quantified
execution length. Exhausted search, unknown input dependence, unsupported
instructions, stuck execution or a nonterminal result cause refusal. There is
no semantic step budget and no unchecked fallback.

## Falsifying controls

The emitted-code controls have passing twins and distinct reasons:

- An arithmetic guard replaced by a success jump still returns 42, but fails
  the guard policy.
- A trap jump redirected into normal continuation also still returns 42, but
  fails the complete trap-arm check.
- A control branch redirected to the return epilogue changes the native result
  to 0 while the concrete IR returns 42, and fails result agreement.
- A final jump replaced by a write to RBP or RSP violates the established frame.
  Equivalent R12/R13 writes violate the runtime context/floor. The four emitted
  controls are separately refused by the protected-register policy.
- Separate permitted rewrites change RBX, R14 or R15 at normal terminal-entry
  return and still validate as 42. These are positive ABI controls, not fault
  mutants: their incoming values are dead under the stated caller contract.

The frame/context controls came from independent review of an earlier draft validator,
which accepted frame and runtime-context clobbers. It is a validator defect
found and fixed during this work, not a discovered production compiler bug.

The required off-by-one slice-bounds and skipped-vector-length-update native
controls belong to the deferred memory slice. Rejecting their baseline as
unsupported would not be a passing negative control, and is not reported as one.
Vector stamps are ghost provenance; a future byte mutant must alter the actual
descriptor length update or a proved provenance transfer, not invent a stamp
store that the native backend does not emit.

## Trusted boundary

For the proved conditional conclusion, the remaining boundaries are explicit:

| Component | Status |
| --- | --- |
| Lean kernel and its implementation; logical `propext` and `Quot.sound` | Trusted proof-checking foundation. Complete wrapped axiom output is audited; no other axiom or proof escape is permitted. |
| x86-64 instruction-set model and encoding correspondence | Trusted specification of the real ISA. The Lean decoder and symbolic-evaluation soundness are checked code, but their agreement with physical x86 is a modeling boundary. |
| Compiler body lowering and register allocation | Untrusted for an accepted closed scalar region: exact supplied bytes are independently decoded and compared with concrete IR execution. |
| ELF file reading, region quotation, function identification and address projection | Explicit file-to-model bridge. The extractor follows the real ELF entry call and checks the current stack-guard/frame signatures. I/O and that locator are not proved in Lean. The ten end-to-end scalar witnesses quote actual ELF region bytes; authored minimal byte arrays are controls only, and no external instruction list supplies their semantics. |
| ELF loader, segment mapping, relocation/link composition and immutable executable image | Trusted outside the selected region theorem. The file checked must be the file executed, with the declared mapping and external trap target. |
| Entry ABI and frame setup | Execution reaches the selected region after a successful stack guard and correct frame setup, with a valid stack, return frame and runtime context in R12/CONTEXT. Protected body registers preserve those entry values; they do not establish their initial validity. General stack/call refinement remains open. |
| Return epilogue, caller result reporting and runtime trap handler | The exact epilogue signature is checked. Its physical stack access and caller/runtime contracts remain assumed. Trap diagnostics and reporting syscalls are not proved. |
| OS, syscalls and hardware | Trusted for loading/execution and the stated runtime observations. Asynchronous interference and hardware faults are outside the model. |
| Production interpreter | Independent empirical cross-check only; no interpreter implementation theorem is claimed. |
| Allocator, pointers, descriptor lifetime, slice storage, vector relocation/disposal and indexed loans | Outside this scalar theorem. Their prior logical proofs do not establish their machine implementations. |

No production compiler/runtime/interpreter code, IR format, gate admission rule
or runtime guard is changed by this experiment.

## Route decision and next slice

Proving the current lowering directly would couple the proof to its register
allocator, storage planner, emitter, relocation machinery and runtime lowering.
Translation validation instead checks each emitted result and allows the producer
to change while unsupported new output conservatively refuses.

A Lean transcription of interpreter dispatch would still need an implementation
correspondence argument. Retaining the interpreter as an untrusted differential
witness avoids introducing that second assumed connection. The next native step
is a relational, parameterized cutpoint validator with live-local/storage
correspondence, including the saved-register stack slots required by the current
allocator for scalar parameters. That bounded frame-memory extension must precede
an end-to-end parameterized-function claim. Then add byte-addressed memory for
slice descriptors and bounds. Vector work follows with allocator failure, length updates, relocation,
disposal, indexed loans and the physical obligations already isolated by formal6.

**Lesson owner: formal-foundations maintainers.** Native validation must establish
preservation of the frame and runtime registers needed by its own entry/exit
contracts. A correct returned register value does not establish a valid physical
return. Keep an emitted-code clobber control with every abstracted epilogue.
