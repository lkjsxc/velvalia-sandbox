# Handoff checks

Run this from a compiler worktree before handing a change to integration:

```sh
VELVALIA_GATE_JOBS=4 tools/handoff-check.sh COMPILER [BASELINE]
```

COMPILER is an executable bootstrap producer, such as target/velvalia or an
uncompressed stored seed. The command builds the current source, requires two
consecutive current-emitter generations to be byte-identical, checks the source
library, and runs the focused suites with the resulting compiler. As in
bootstrap.sh, an older emitter may require one bridging generation before the
two identical generations.

BASELINE is an optional second bootstrap producer. It builds the same current
source and must reach the already proved compiler bytes, allowing one
current-emitter rebuild. This checks convergence between the supplied producers;
it does not compare historical language behavior. In particular, the recovery
fixtures' specialized before-fix oracles are not given this argument.

Both supplied executables are copied into a private working directory before
building. Generated compiler images are private to this invocation. The command
keeps per-suite output and timings.tsv under target/handoff-check.XXXXXX, reports
every suite's elapsed time and exit status, and returns nonzero if any suite
fails. Interruption terminates and reaps the invocation's process groups.
Temporary compiler copies are removed when the command exits.

## Required focused surface

Native driver-root registration is checked before bootstrap. After the fixed
point, independent suites run within the total worker allowance. The default is
four workers; two and three are also supported. Import precedence reserves two
slots for its existing pool. Macro-pattern parity reserves two slots and the
macro-import case runner uses one slot. Timings record wall-clock duration.
The outer nontermination watchdog allows twenty minutes by default, including
the parser, cache, edit and unit controls after a configuration matrix. The
combined specification-contracts suite starts first and gets sixty minutes so
its source, IR, unit and proof checks can run alongside other suites.

On slower hosts, set `VELVALIA_GATE_WATCHDOG_SCALE` to an integer from 1 to 99
(default 1), as in `tools/check.sh`. It multiplies both the outer budgets and
shorter suite limits. For example, a scale of 4 gives trait-authority 40 minutes
inside an 80-minute outer watchdog. The ten-second kill grace and test programs'
own limits stay fixed. Run `bash tools/handoff-watchdog-test.sh` to check the
budgets and failure reporting with synthetic commands.

| Suite | Coverage |
| --- | --- |
| semantic-query | Qualified lookup, aliases, exact identities and spans, grouped and mid-path self imports, reexports and semantic queries. |
| structure-refactor | Checked edits and rollback, including grouped function/module self imports; each invocation has a private test executable. |
| import-precedence; qualified-paths | Lexical import/local precedence and ordinary qualified resolution, including exact refusal causes. |
| partial-check; partial-import; qualified-recovery | Independent partial facts, import slots, namespace/coherence poison, complete refusal owners, source and publication refusals. The handoff schedules these independent parts separately; the full gate keeps its combined wrapper. |
| fragment-integrity | Exact public inventories, valid source/IR values on both engines, refused execution/publication/edits, and all native internal rollback controls. |
| match-footprint | Exact inventories and causes, execution/publication/edit refusals, and native internal rollback/precision controls. |
| attributes-cfg | Both configurations and inline limits, source/IR engine routes, doc inputs/reuse/units, and attribute-parser's 56 controls per engine plus two native depth controls. |
| block-items | Lexical item lookup, crate-wide block implementations, inert lint attributes, exact refusals, and cold/warm source-unit projection. |
| authority-ceiling | Declared function and unit contracts, native/interpreter values, independent forged-IR/import/encoding refusals, pinned unbounded identity, in-ceiling free/method body reuse, wider-bound invalidation, caller authority facts and checked-edit rollback. Also required in the full gate. |
| cells | Embedded-library Cell controls and Cell, RefCell and guard conformance on both engines in both debug modes and inline limits, including named guard regions and payload destruction; forged guard, callable result, release, origin and storage IR against the checker with independent unchecked-interpreter verdicts; cold/warm source units. An optional second argument compares Rust 2021 at opt0 and opt3. |
| macro-patterns; macro-imports | Ordinary pattern and import conformance on both engines, debug off/on and inline limits 0/64. |
| declarative-macros; macro-statements; macro-pattern-recovery | Expansion, scope, statement placement and recovery contracts. |
| independence | Checker/interpreter/backend dependency boundaries. |

The complete macro provider/origin matrix, the remaining language/runtime suites,
and IR mutation run in tools/check.sh. The landing worker runs that gate on the
commit published to main.

## Fragment interpreter witness

The required gate retains 40 exact inventories, 40 valid source/IR execution
routes, 240 execution/publication/edit refusals, specimen-byte comparisons, and
all 120 native internal controls. Its fragment-integrity watchdog is five
minutes.

witness/check.sh supplies rustc to fragment-integrity-test.sh, which requires the
same complete internal fixture on both native and interpreter engines. The only
execution moved out of the required gate is that fixture's slow interpreter
pass. None of its assertions or fixtures changed:

| Internal group | Controls per debug configuration |
| --- | ---: |
| Qualified declarations in constant initializers: complete owners, causes, poison, catalog identities and the shortened-span counterfactual | 13 |
| Block-local qualified declaration: exact extent, blocked owners and an independent sibling | 1 |
| Failed macro fragments: full Program rollback, capture/parse-write cleanup, exact diagnostics and invocation ownership | 32 |
| Nested captures and ancestor origins: restored existing writes, materialization identities and complete ownership | 4 |
| Expression-only parsing: eight exact refusals and an accepted twin | 9 |
| Speculative fallback: selected rule, no recovery or leaked capture/write state | 1 |

Both debug configurations give 120 controls per engine, and the wrapper requires
the exact result 120. The existing Rust matrix remains mandatory within the
witness: 20 agreed values, 28 shared qualified/syntax refusals and 52 separately
reported Rust-valid boundaries, across opt0/opt3 and debug off/on.

Compiler owns this handoff surface. Preserve a cheap ordinary regression for
forms already accepted while a slice expands recovery: grouped and transparent
self imports previously regressed outside the slice's local tests, and the
semantic-query/refactor checks above make that failure visible before integration.

The specification-contracts suite covers total scalar/length predicates, unsigned
widths, view snapshots and return descriptors, boundary traps on both engines,
raw forged IR and authenticated imports, unit reuse and
invalidation, and contract query/meaning facts. It runs in both the handoff and
full gate through `tools/spec-contracts-test.sh`. It is charged two gate workers and uses
exactly two: the proved-requires lane runs beside the fixture loops, and the
core, units and proof lanes then run one at a time. The optional witness runs
the eight f32 programs under `VELVALIA_WITNESS_JOBS` (one to four, default one;
hosted CI sets four on its dedicated runner) after all Rust and IR setup.
`tools/parallel-suites-test.sh` checks both budgets with stub workers, and checks
that a setup failure, a failed run or a signal leaves no worker running.
