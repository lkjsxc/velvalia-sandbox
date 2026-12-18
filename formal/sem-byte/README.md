# SemByte: parameterized semantic-to-byte refinement (Rank 3, first slice)

This suite proves, in Lean 4.19.0 core with no Mathlib, that a selected
checked-i64 straight-line Velvalia function's actual x86-64 body bytes refine
its canonical IR, for **every** argument assignment and every valid initial
frame and register state. The proofs rely only on `propext` and
`Quot.sound`, checked by an exact 32-name audit.

```sh
LEAN=/absolute/path/to/lean-4.19.0/bin/lean sh formal/check-sem-byte.sh
# optional freshness check of the checked-in fixtures:
LEAN=... VELVALIA_COMPILER=target/velvalia sh formal/check-sem-byte.sh
# (the freshness check masks the whole-ELF digest, which embeds the build path)
# shared strict-auditor regressions alone (policy and sweep controls run Lean):
LEAN=... sh formal/check-axiom-audit-regressions.sh
```

Lean is optional. It is not part of ordinary compiler admission, builds or gates.

## What is proved

The universal theorems live in `formal/SemByteValidate.lean`. Each one assumes
that `validateIR rows functionId image plan = true`, where the plan is only a
proposal:

| Theorem | Statement (under the explicit `Entry` premise) |
| --- | --- |
| `selected_refinement` | Some actual machine trace reaches a terminal, and that terminal refines an `IRExecution` of the source. |
| `every_terminal_execution` | Every terminal machine trace refines the source. |
| `every_cutpoint` / `every_execution_at_cut` | Every source cut has a matching native position. Every live source scalar is in its proposed location, in every execution that reaches that position. |
| `normal_return` | A source return of `v` gives RAX = v. It also gives: RBX/R14/R15/R12/R13 restored, RBP = caller BP, RSP = base+16, PC = the caller's return word, and memory outside the local frame preserved. The return goes through the physical `mov rsp,rbp; pop rbp; ret`. |
| `overflow_handoff` | The first overflowing addition hands off at the independently bound trap. The handoff carries RAX = 1, R14 = the source line, R15 = the file, protected registers preserved, and memory outside the frame preserved. It is a separate contract with no normal-restoration claim. |
| `counterexample_refuses` | A concrete decoded wrong terminal trace refutes **every** plan. A semantic mutant cannot be repaired by a different mapping proposal. |

The component lemmas are:

| Lemma | What it covers |
| --- | --- |
| `checked_add_i64`, `overflow_iff` | Checked i64 addition and overflow, for all words. |
| `store_load_*`, `frame_cells_disjoint`, `track_sound` | Little-endian frame cells and storage tracking. |
| `guard_shape`, `guard_normal`, `guard_trap` | Both guard arms of the decoded ADD/JNO/cold-arm, using the actual destination register. |
| `frame_preserved` | No protected-register writes and in-frame stores only, before the epilogue. |
| `epilogue_return` | The physical three-instruction epilogue. |
| `ir_paths_cover`, `ir_path_sound`, `ir_outcome_unique` | The complete first-overflow partition, connected to `IRStepConcrete`. |

`formal/SemByteBindings.lean` covers the binding layer:

- It decodes the canonical `SEM_BYTE_1` packet.
- It checks the packet against the consumer's expected `Selection` and the separately quoted artifacts. The checks cover the exact identities, the source cut and site census, the image span, the 81-byte stack-guard/frame prologue (extent and guard size) and the trap anchor.
- `bound_refinement` produces `ProofEvidence (semByteObligation ...)`. Its claim is `BoundData` together with the selected universal statements (`SemByteStatement`), not merely `validateIR = true`.
- The obligation's universal count is `semByteQuantifiers`: the `params` of the function the consumer decodes from the quoted IR at the expected ordinal, never a producer field. `evidence_arity` shows that any evidence fixes it to the same `f.params` the claim quantifies over. An undecodable selection is described as `unselected`, which names no domain, and `undecoded_no_evidence` shows it has no evidence.

`formal/SemByteIR.lean` reads the located IR as §3.1 specifies. It parses the function header `fn NAME PARAMS 3 [file F]` (the writer prints `file F` only for F ≠ 0) and every `@[F/]L:C` operation location. `Function` keeps the default file and the per-operation overrides apart, and each site carries the effective file. Every file index, default or override, must name a row of the complete quoted source table (the `source` rows after the version line). A source-less quote, an out-of-table index, `test`/`from` flags, and non-canonical or missing metadata refuse. Runtime functions with a nonzero native `source_base` stay outside this packet version.

`formal/ProofEvidence.lean` keeps three evidence types distinct:

- `InternalProved o` carries a proof.
- `ExternalAttested o` is data only. `external_not_internal` shows that no function converts it into `InternalProved`.
- `AdmissionEvidence` is never accepted for refinement or equivalence (`admission_not_accepted`).

## Fixtures

`fixtures/` holds **hand-authored, synthetic** inputs:

- `sem-byte.vva` is the source. It contains `add2`, `pick_a`, `pick_b`, `pressure` and `pressure_sum`.
- `sem-byte.vvair` is its canonical IR.
- `captures.txt` holds **untrusted local captures**. They were made with `locate-local.mjs` from ELF files built by main's `target/velvalia ... --no-opt --no-store`.
- `*.packet` holds canonical packets proposed by the untrusted `SemBytePlanner`.

`census.txt` is the reviewed fixed census: each mandatory label, its consumer-selected function ordinal, its parameter count and its freshness probe. `quote-captures.awk` builds every expected `Selection` from the census, never from a capture's own function field. It refuses a capture whose ordinal differs, a missing or extra label, two labels selecting one function, and two captures with identical function bytes. `PositiveControls` checks each label against the IR function header at its ordinal (for example `pressure` is `fn "pressure" 4 3` at ordinal 6). `BindingMutantControls` shows that pick_a's valid capture and packet refuse under the pressure selection, even when relabeled to ordinal 6.

`SemByteControls` also derives a located fixture from add2. The quoted IR gives `add2` the default file 1 and its addition the override `@2/`, and the captured body's cold arm loads the effective file. Positive controls bind both the override and the default variant with typed evidence and run the overflow trace. Negative controls cover a file immediate that differs from the effective file, the boundary index 51 (accepted) and 52 (refused) of the 52-row table, a source-less quote and malformed metadata. These derived variants keep the add2 identities, because the Lean model never recomputes host SHA-256. They qualify the reader, binder and validator, not host identity.

These are not Astra's production capture (`capture.mjs` / `plan.mjs`). Every field is re-checked by the binder and validator. `check-sem-byte.sh` quotes them into `target/sem-byte/gen`, and the control bundles are compiled against those current-run modules.

## Trusted computing base

| Layer | Mechanically established here | Remaining trust |
| --- | --- | --- |
| Arithmetic | All-word checked-i64 add/overflow correspondence with `LowerArith` flags. | Adequacy of the modeled x86 flags versus hardware. |
| Source | Complete first-overflow paths and actual `IRStepConcrete` derivations for the supported fragment. | No proof of the production checker or source elaboration. The IR reader is the formal one. |
| Storage | Every live source scalar at every cut; frame-cell disjointness; outside-frame preservation. | The actual entry memory map and the absence of interference from outside the model. |
| Bytes | Exact coverage of the supplied body bytes; instruction boundaries; targets; guard shape; physical epilogue. | Association of the file with the quoted value, and of the selected invocation with the function. Quotation by `QuoteIR.lean` and `quote-captures.awk`. |
| Entry | `Entry` is satisfiable for every argument (`entry_satisfiable`, `bound_entry_satisfiable`). | That a caller, stack guard and frame setup actually established `Entry`. The prologue is template-checked, not executed. |
| Normal exit | Source value, saved-register restoration, modeled physical return, outside-frame preservation. | Caller, loader and physical ISA realization. |
| Overflow | Exact first failing site, trap target, code, file and line; protected registers; frame. | Execution of the platform trap, diagnostics and termination after handoff. |
| Binding | The exact supplied selection, IR, bytes and packet, applied to the typed universal claim. | Faithful identity computation (SHA-256 by the host), the trap anchor's independent selection, and host extraction. |
| Source policy | Lean's own header and command parser over every closure file: the exact import list, allowlisted command and declaration kinds, no attributes, syntax/macro/elaborator/initializer/`#eval` commands, escaped identifiers, raw or interpolated strings, options outside `maxRecDepth`/`maxHeartbeats`, or proof/kernel escapes. | The pinned Lean parser and core modules. |
| Kernel sweep | Every declaration of every closure module, audited by name or not, is safe and not an axiom. SemByte modules depend only on `propext` and `Quot.sound`; pre-existing dependencies may add `Classical.choice`. Read from the compiled environment. | The Lean executable and `CollectAxioms`. |
| Audit | Exact 32-record inventory with dependencies limited to `propext` and `Quot.sound`, from the actual captured output. The interface's `@_root_` references are exactly this inventory. | The runner, the parser, the Lean executable, the import loader and module provenance. |
| Evidence | Distinct internal, external and admission types, and their consumption rules. | Driver-side implementation of the same discipline (Astra). |

The logical base is the Lean 4.19.0 kernel and the two allowed axioms. Tactics only propose terms that the kernel checks. Finite facts use `decide +kernel` (kernel reduction), never `native_decide`.

Not claimed: optimizer equivalence, calls, loops or branches, unsigned or other arithmetic, slices, vectors, allocators, syscalls, stack growth or failure, unwinding, or profiled execution. The destination/right-operand alias fallback is not exercised by any fixture and remains outstanding.

## Shared strict auditor

Other formal suites adopt the same three gates. Each suite keeps its own literal closure and inventory:

1. **Proof-source policy**, before anything is built: `"$LEAN" --run formal/ProofSourcePolicy.lean MANIFEST`. Each manifest line is `FILE ALLOWED_IMPORT ...`, and `Init` is always allowed. Generate the manifest from the suite's ordered closure (each module may import only earlier ones). Apply it to generated modules too.
2. **Kernel sweep**, after the warning-as-error build: `LEAN_PATH=BUILT "$LEAN" --run formal/ProofSourcePolicy.lean kernel STRICT_MODULE... classical CLASSICAL_MODULE...`.
3. **Inventory audit**: `sh formal/check-axioms.sh IMPORTS NAMES PREFIX` with the strict record parser.

`formal/check-axiom-audit-regressions.sh` holds the controls for all three. Every proof-source bypass vector named in review has its own control: indented, comment-prefixed and comment-separated imports, mid-file `import` and `#exit`, escaped identifiers, raw and interpolated strings, metaprogramming and attribute commands, native evaluation, and forbidden options. The kernel controls cover an unreferenced `native_decide` helper, a `sorry`, an axiom, an unsafe declaration, and `Classical.choice` under the strict and classical modes.
