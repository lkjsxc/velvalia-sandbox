# Parameterized scalar storage refinement

This optional Lean experiment extends the [closed scalar validator](../lower-refine/README.md)
to ordinary, unprofiled callable functions with one to six word-scalar
parameters (`i64` or `usize`), an `i64` result and a straight-line IR path of
transfer rows from entry to its first `return`. The decoder reads rows after
that return. Validation covers the reached path. It checks literal, copy,
move, assignment, drop and return rows and
independently decodes full-word register transfers, aligned RBP-relative
loads/stores, immediates, NOPs, forward jumps and the exact return epilogue.
Arithmetic (including checked cold arms), conditional control, loops, calls
inside the selected body, slices, vectors and other opcodes decline. The
predecessor's closed arithmetic and universal local guard-schedule proofs
remain separate; they do not establish parameterized arithmetic refinement.

## Reproduce

From the worktree root, with the ordinary bootstrapped compiler and Lean 4.19.0:

```sh
export VELVALIA_GATE_JOBS=4
export LEAN=/absolute/path/to/lean-4.19.0-linux/bin/lean
sh tools/bootstrap.sh
bash formal/lower-param/check.sh
bash formal/lower-refine/check.sh
```

`VELVALIA_COMPILER` optionally selects a different compiler. The check rebuilds
its Lean dependencies with warnings as errors, obtains fresh canonical IR and
actual unoptimized ELFs, quotes the complete IR and selected callee bytes,
checks the proposals by kernel reduction and audits wrapped dependency lists
(only `propext` and `Quot.sound`). Outputs, mutated inputs, per-phase timings
and full logs are under `target/lower-param/check/`. Neither compiler admission
nor either execution engine depends on this suite.

## Guarantee

- `LowerParamIR.decode` selects the numeric function from complete canonical
  rows, checks the primitive types and decodes its operations. Entry slots
  contain the arbitrary incoming ABI words in RDI, RSI, RDX, RCX, R8 and R9,
  in that order; remaining slots are empty. The proof-carrying symbolic walk
  implements the admitted rows using `IRStepConcrete.Executes`, not an
  independent sample evaluator. The selected function uses a vector-mode
  `Program` with its own parameter `Start` and uses only scalar transfer edges.
  `every_cut_reachable` constructs concrete
  Reach at every enumerated point for every input assignment. Successful
  validation requires the walk to reach return.
- `LowerParamStorage.track_sound` and `LowerParamDecode.track_sound` commute
  symbolic transfers with concrete cell updates. `decoded_trace_preserves_protected`
  protects RSP, RBP, R12 and R13 throughout the modeled body. `cutpoint_unique`
  establishes uniqueness of a running native state at an address on the
  admitted forward trace. The decoder consumes the entire supplied region,
  checks branch targets and bounds/alignment for each frame access, and
  rejects writes to protected registers.
- `LowerParamValidate.ir_binding` connects the numeric IR identity and quoted
  native bytes to validation. `every_cutpoint` constructs matching concrete
  IR and native prefixes for every enumerated IR cut and every incoming
  cell assignment. At each cut, each initialized scalar used by the remaining
  IR before its next definition or consumption has a proposed location
  containing the same word. A scalar drop needs no physical payload. Dead
  locals do not require storage; multiple cuts can share an address and
  equivalent live words may share storage. Maps are proposals, not trusted
  register-allocation metadata. `every_execution_at_cut` proves the storage
  assertion for every reached running native state at that cut, not just the
  witness trace. The cut mapping is nondecreasing, not a lockstep relation
  for every native instruction.
- `normal_return` constructs the IR and machine terminal paths and establishes
  preservation of arbitrary incoming RBX, R14 and R15. `every_terminal_execution`
  proves that every terminal machine trace returns the same parameter/literal
  atom as its concrete IR terminal and restores those saved cells. Thus no
  assumption of initially zero callee-saved registers is needed.

## Entry contract and trust boundary

The selected native region begins immediately after successful stack guard
and frame setup, before callee-save stores and parameter transfers. It ends
at the exact `mov rsp, rbp; pop rbp; ret` epilogue, which is modeled as a
terminal observation of RAX, not as general stack/call execution. RSP, RBP,
R12 (runtime context) and R13 (stack floor) are preserved up to that epilogue;
RBX/R14/R15 may be reused only if restored on normal return. A valid caller
return address, saved caller RBP, initialized context and stack floor, a
successful frame setup with the supplied extent, and the physical epilogue
semantics are external assumptions. Frame distances name distinct disjoint
8-byte cells within the allocated writable stack frame, without wraparound or
aliasing code, caller storage or context. Register and frame inputs are
arbitrary words; no assumption about their contents is used to prove results.

The independent Lean decoder and transition definitions are the specification;
Lean's kernel checks the derivations. The file-to-rows/bytes bridge (`QuoteIR.lean`,
`extract.mjs`, `replay.mjs`) and its association of the wrapper's unique numeric
IR call with the ELF's unique direct call remain explicit trust boundaries.
The locator checks the RX segment, startup, guard and frame signatures, unique
call and region extent; it does not prove startup, loader, caller lowering,
ISA/hardware, runtime or physical stack semantics. The search in `plan.mjs`
may be wrong and cannot establish acceptance: Lean checks the proposed maps
against the independently decoded IR and native traces. The production
interpreter and native CLI are empirical cross-checks of the same IR, not
proofs of either implementation or execution of the separately saved ELF.

## Concrete witnesses and refusals

`parameters.vva` emits a four-parameter `pressure` function that exercises
RBX/R14/R15 save/reload, a parameter spill and high register pressure. Two
closed wrappers (`probe` and `changed`) select the same 148-byte callee and
64 cuts. Both engines return 36 and 42 respectively, while the theorem is
universal over incoming words. Each control is checked separately:

| Control | Required outcome |
| --- | --- |
| Redirect the real parameter store to a different aligned in-frame slot | Decodes; original and refreshed maps refuse; a terminal counterexample proves refusal for every map and fuel. |
| Replace a real saved-register reload with equal-length NOPs | Decodes; original and refreshed maps refuse; a saved-cell counterexample proves refusal for every map and fuel. |
| Change a real literal destination to overwrite a live register | Decodes; original and refreshed maps refuse; a wrong-return counterexample proves refusal for every map and fuel. |
| Change the selected IR return copy from `answer` to `first` | Production checker accepts, both engines return 1, but the unchanged native bytes with the baseline map refuse. |
| Move a real cut address inside an instruction | The map remains ordered; validation refuses. |
| Bind the first live parameter to the second parameter's register | The map remains ordered; validation refuses. |
| Actual parameterized checked-add body | Both engines return 36; the transfer decoder refuses this unsupported scope. |

Frame decoder controls also reject positive, unaligned, out-of-frame, narrow,
wrong-base accesses and protected-register clobbering; an explicit cycle fails
the forward check. The audit exercises a wrapped allowed list and rejects a
wrapped `Classical.choice` dependency.

Next extend the symbolic machine and IR cut relation to checked arithmetic
with guarded normal and trap successors, then use byte-addressed descriptors
and a real emitted off-by-one bounds mutation for slices. Vector allocation
failure, relocation, length publication, disposal and indexed loan storage
need their own machine/runtime contracts. Existing IR-level point/vector
proofs are not native-byte certificates for those cases.
