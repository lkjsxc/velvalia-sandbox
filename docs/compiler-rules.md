# Compiler rules

Read the section for the subsystem you are changing. The [IR](ir.md) and
[language](language.md) references specify the public contracts. [Direction](direction.md)
records project decisions.

## Lookup and item identity

- Before the full gate, compare lookup changes with prior behavior and with Rust where shared.
 Cover collisions, malformed qualifiers and namespace precedence.
- Resolve trait positions to exact declaration paths before member selection. Block items
 resolve from structural lexical owners through ordinary namespaces and coherence.
- Preserve item capture boundaries and authored lint attribute extents in source queries and
 edits.
- Distinguish primitives from same-spelled nominals and preserve prior lookup behavior.
 Primitive inherent members belong to their intrinsic owner.
- Rank primitive receiver forms against the shared stable inherent inventory before
 source-trait fallback. Keep exact source providers, inference and recorded generic selections
 consistent within existing IR.
- Inherent implementations belong to the nominal type's defining crate.
- Resolve nongeneric inherent constants and literal module constants used as array lengths in
 the producer and lower through ordinary IR. General compile-time evaluation needs its own
 design decision.
- Select required trait constants by exact concrete source identity and lower to existing
 inert-value IR. Defaults, generic selection and complete cohort edits are separate decisions.
- Settle hoisted aliases before external fallback so globs preserve current provider members.
 Measure against the
 [selected-provider path controls](real-programs.md#ordinary-selected-provider-paths-in-refused-roots).
- Traverse ordinary selected-provider paths and root globs through owner-scoped inputs and
 existing declarations. Preserve exact lookup reads, named poison and the root-module-alias
 boundary.
- Resolve ordinary aliases without silently substituting a primitive or standard-library
 meaning.
- Choose the core prelude per authored crate. Replay exact crate headers and external bindings
 and resolve checked library items through ordinary lexical scopes without granting authority.

## Inference, regions and traits

- Complete unresolved source-call substitutions without overriding contextual coercions or
 adding reborrow sites.
- Retain solved generic applications by source call and callee identity. Preview referents
 from written reference shapes, then complete unresolved arguments after operand evaluation
 while preserving contextual coercions.
- Take advertised opaque callable origins from signature positions. Verify concrete
 containment before admitting the source program.
- Check the callable binder with the existing fresh-input check. For a `Fn` or `FnMut`
 lending bound, record which direct input supplies the direct result by signature position.
 Verify concrete closure origins against that bound after ordinary return-contract refinement.
- Retain source region evidence for declared trait applications through proof and
 specialization. Independently quantified implementations can prove fresh inputs.
- Complete omitted trait arguments in declaration scope with the use-site receiver
 and preceding arguments. Use the same application in coherence, inference and
 recorded calls.
- Verify fixed-call input regions with ordinary loan origins before monomorphic IR admission.
- Find declaring branches before evaluating parent arguments for inherited `Self`. Select the
 unique applied owner in signatures, inference and concrete contexts. Preserve own-member
 precedence, lexical parent-trait context and enclosing impl identity while checking
 predicates. See the [measured trait controls](language.md#inference-generics-and-traits).
- Establish trait premises independently of constructor bodies and return-origin checks.
 Inherited associated normalization must prove the selected implementation's prerequisites.
- Compiler producer: preserve canonical operator identity and the definition-site call
 recipe, including reference `Self` and independently selected assignment traits. Keep
 primitive forwarding distinct from source receiver borrowing. Reserve primitive
 domains by resolved declaration identity, not only duplicate library impls. Direct
 nominal/primitive heads are disjoint in coherence and concrete selection; symbolic
 heads cannot be classified by intrinsic spelling. For Self-RHS primitive inference,
 connect both operands/result when either input is known; do not default a literal chain across a still-unresolved method result.
- Library producer: partial declaration replay reparses authored impl spans. Keep
 replayed library impls as ordinary declarations until that replay reconstructs
 macro expansions explicitly.
- Keep holder liveness conservative. Name the lexical-scope rewrite on refusal.
- Const dimensions retain parameter kind and exact nominal arguments independently
 of layout. Normalize products consistently in inference, specialization and
 signature comparison; never infer factors from a product or let zero hide
 overflow. Refuse unsupported product selection after alias/default expansion,
 before coherence can miss an overlap. Owner: compiler producer. [Controls](../tests/conformance/const_nominal/README.md).

## Derives

- Authenticate generated derives independently, including exact qualified calls, lexical
 containers and field/tag order.
- Link nongeneric derives on sealed nominals through the defining unit's checked exports.
 Test one declaration at a time when removing a seal gate so later membership
 refusals are counted at their actual cause.
- Anchor Hash at the requesting attribute so generated siblings retain their census
 identities. See [Hash measurements](language.md#deterministic-hashing-and-hash-collections).

## Standard values and collections

- Classify standard values by effect. Preserve ambient-operation refusals through real aliases
 and keep representation limits explicit.
- Scope library mutations to intended definitions and preserve other exports. See the
 [measured mutation fixtures](../src/semantic_tests/source_cases.vva).
- Keep collection algorithms in checked source. Preserve primitive index inference and source
 method precedence when adding trait indexing. Collection tests need separate content and drop
 oracles on inputs that actually rearrange elements: exactly-once destruction alone does not
 detect a silently removed payload. Cross-language witnesses assert shared semantic laws;
 keep implementation-specific key-call budgets in their own engine tests when the API leaves
 call counts unspecified. Qualify new gate scripts with the native image's baseline
 utilities rather than ambient developer tools (collections stream, 2026-12-07; see
 `tools/collection-ordering-test.sh`).
- The checker owns dynamic separation: retain owner-bound nested partition paths and separate
 alternatives at joins; reject static-site reuse while a loan or scoped effect retains that
 partition. A transported separation claim must be proved at every return from
 simultaneous loan provenance, then instantiated at a fresh caller site with the
 actual input ancestry; never use a producer pair label or a union of return
 observations as evidence. Derive a unique source only after counting each
 output's complete eligible origins, including carried views and outlives
 alternatives. The compiler owns this rule. See
 `tools/disjoint-loans-test.sh` and `tools/transport-test.sh`.
- Offer lending mutable traversal when escaping elements cannot prove disjoint origins.
 Preserve applicable source receiver selection when extending the library. This precedence
 concerns method-name selection only; overlapping source and library trait implementations
 remain coherence errors.
- Bind whole and partial array moves to the incoming edges of each conditional
 scope cleanup. The builder pairs old-value destruction with whole-array
 replacement, which starts a fresh owner generation.

## Macros and tokens

- Preserve exact lexemes through matching, fingerprints, replay, digests and units. Normalize
 only semantic names.
- Compare raw and keyword transcription with Rust before narrowing recovery. Unbound ordinary
 raw metavariables lose their raw prefix and reserved keywords gain it. Raw cfg boolean names
 remain names.
- Share repetition lookahead and transparent-fragment capture classification. Check unchanged
 token provenance and ordinary lifetime rules.
- Name pattern-flow AST variants exhaustively, retain binding reference terms, and test
 capture arena identities independently of runtime values.
- Resolve opaque ordinary names at the expansion destination, including blocks forwarded
 through token trees.
- Splice statement output in order into the structurally owned block with exact replay.
 Structural ownership governs block imports and constant initializers.
- Bind transcribed methods, constants and types to the exact destination impl. Preserve
 authenticated ownership and check generated-member collisions with ordinary receiver
 normalization.
- Preserve a generated private macro's destination module, output order and creating
 expansion. Compile all its rules before publishing the invocation. Replay lookup and bind
 query dependencies to the producer.
- Keep selected rules, capture roles, full token extents and canonical reference targets
 stable in checked edits, including preserving subsets of mixed transactions. Edits to
 generated definitions retain their explicit refusal.
- Select external macro providers by exact source root, crate alias and export identity.
 Qualified selection provides path access. Legacy macro-use additionally provides
 crate-visible imports.
- Validate owner-scoped provider dependencies over selected crate identities before reads and
 bind them into replay and reuse. Compare extern and macro-use visibility with Rust. See the
 [measured DOM census](real-programs.md#explicit-provider-dependencies-in-the-dom-census).
- Keep textual scope, path bindings, external aliases and ordinary namespaces distinct.
 Preserve original definition identity and hygiene, textual cutoffs and binding visibility.
 Authenticate lexical ancestry before replay and recheck earlier selections after generated
 imports.
- Count expansion, checking and execution separately. Compare checked identities and
 invocation diagnostics separately.
- Derive `module_path!` from the expansion destination, including generated modules and lazy
 captures. Keep public crate labels separate from internal lookup identities. Test generated
 modules and preserve observable module strings under checked rename.
- Keep literal string and character concatenation in parsing. Require explicit named arguments
 with macro-produced format strings.
- Keep the surface free of mandatory formatters and fragment markers. Delta prints accepted
 rewrites.

## Generated sources and configuration

- Select each include file and environment value explicitly. Environment values grant no
 directory reads.
- Keep includes beneath the source Directory. Authenticate exact bytes, per-site include
 ancestry and order, and defining-crate identity before replay. See the
 [measured generated-provider controls](real-programs.md#selected-generated-provider-inputs-in-the-dom-census).
- Treat build configuration as explicit source input independent of environment and
 optimization. Bind it into replay, caches, units, workers and edits. Verify both modes.
- Lower call-site file and line to ordinary text/integer IR using invocation provenance.
- Apply declaration cfg predicates to match arms. Parse disabled arms for syntax and restore
 speculative syntax and macro state before coverage or name resolution.

## Recovery in refused roots

Use recovered facts for diagnostics within their verified scope. Expand that scope
when a concrete case justifies it. Require the ordinary checks for program
admission and execution, and retain refusal controls for diagnostic changes.

- Keep refused owners and poison uncertain bindings, namespaces and coherence. Use source
 anchors with local disambiguators for item identities, isolate library loads, and keep arena
 ordinals out of census IDs. See the
 [measured item diagnostics](language.md#item-diagnostics-after-a-source-refusal).
- Retain complete authored qualified declarations, including attached docs/attributes,
 qualifiers, signatures and bodies. Cover block items and unit functions in constant
 initializers. Preserve catalog function anchors and ordinary diagnostic token locations.
- Apply unconditional full-extent overlap to contained suffixes before replay, even for unit
 signatures and independently of namespace/coherence poison. See the
 [measured extent controls](language.md#item-diagnostics-after-a-source-refusal).
- Roll back all writes from a refused macro invocation, including existing
 capture/ancestor-origin writes and any appended inert arena suffix. Continue completed
 traversal and refuse expression-only edits before recovering syntax.
- A complete bare immutable literal string table proves only empty declaration coherence.
 Verify authored token boundaries and unclosed earlier prefixes without allocation or
 execution. Keep named poison and exact owners and causes. See the
 [measured table footprints](real-programs.md#literal-string-table-declaration-footprints).
- A complete authored unsafe block or simple unsafe let initializer proves only empty
 declaration coherence. Exhaustively screen tokens for opaque producers and forbidden
 declarations, then probe with the ordinary block parser and restore all state. Retain
 namespace poison and exact refusal owners and causes. Keep unsafe operations and
 target-feature assumptions outside checked semantics. See the
 [measured unsafe footprints](real-programs.md#unsafe-block-declaration-footprints).
- Prove authored match footprints compositionally after lexical owners complete.
 Transactionally cover every arm, nested block, intrinsic/output/panic argument and
 skipped-token boundary. Restore complete parser state. Retain exact refusal extent and cause,
 opaque producers, unknown nonlocal paths, malformed delimiters and unproved attributes. See
 the [measured match footprints](real-programs.md#compositional-match-declaration-footprints).
- Reparse exact independent function closures. Replay recorded qualified slots and authored
 import leaves, including each selected glob, absent pattern/block slot and lexical ancestor.
- Synthetic scope probes read only their owner and preserve authentic refusal causes. They
 supply no new source diagnostics or import/local precedence beyond ordinary lowering.
- Require unique source destinations and exact loader causes. Admit diagnostic facts through
 ordinary checking with exact source/dependency replay. Source refusal blocks whole-source IR,
 execution and checked edits.
- Replay eligible constants, library bodies, rigid bounds, nominal layouts, inherent headers,
 selected methods, complete trait owners, destructors and local macro origins.
- Replay complete required/default trait declarations and their dependency closure. Applied
 positional contracts require exact arguments, complete checked library support and bounded
 providers. Ordinary generic/IR checking rejects cycles and incomplete implementations.
- Keep scoped receiver evidence separate from body-only facts and rigid replay outside
 concrete call dependencies. An unused borrowed-`Self` default requires its exact owner and
 plain associated contracts plus ordinary generic/IR checking. Keep its universal body fact
 out of whole-trait, call and implementation claims.
- Scope balanced refused members to their exact impl headers. Inventory complete authored
 refusals with a restored ordinary syntax probe, including block items and parser-owned macro
 arguments.
- Use ordinary type-slot traces to exclude disjoint receivers and traits. Retain matching
 members, namespace poison, unknown producers and exact refusal overlap. Bound refused
 function-only item macros by exact selected transcriptions and retain uncertain overlaps.
- Hold completed item facts stable. Replay nominal/member and compiler-owned derive closures
 with exact source identities, canonical lookup traces and complete checked library support.
 Retain implicit trait scope and competing or refused producers. Declaration selection alone
 proves no semantics.
- Authenticate canonical container storage and exact loaded library source. Exclude open
 providers only with ordinary fixed call/type origins and complete checked cleanup. Retain
 scalar receiver ranking, implicit trait scope, known refused matches and unresolved authored
 aliases. Distinguish resolved generic receiver roots from named generic applications. See
 [measured container closures](real-programs.md#complete-container-closures-in-refused-roots)
 and [derive contracts](language.md#compiler-owned-derives).
- For direct primitive text conversion replay the actual source constructor, exact literal
 constant lookup, reachable helpers and owned cleanups. Require these ordinary proofs even
 when orphan rules, library labels or builtin selection appear sufficient.
- Treat a missing module as a possible competing impl. Certify a partial call only with source
 evidence excluding such completions.
- Inventory simultaneous dependency blockers and explicit open frontiers before working from a
 first cause. Count actual unchanged-source admissions. Preserve ordinary records in copied
 probe contexts, distinguish semantic boundaries from first-cause provenance, and exclude open
 and alternate paths from promised admissions. See the
 [measured blocker sets](real-programs.md#independent-blocker-set-measurement).
- Lower closed scalar layout queries to ordinary target-size literals. Compare item-growth
 slices on complete pinned roots.

## Scalars, storage and views

- Preserve independent scalar validation and every bit through literals, casts, shifts,
 aggregate/result ABI and authenticated unit layouts. Select source overflow policy before
 checked IR and compare complete library operations against Rust. See the
 [wide integer](language.md#wide-integers) and
 [single-precision](language.md#single-precision-floats) measurements.
- Floating negation flips only the sign bit. Binary arithmetic canonicalizes NaNs at the
 destination width. Use ordinary checked source for binary32 shortest formatting and Duration
 conversions.
- Module-lifetime storage is immutable image data with independently checked type, layout and
 shared loan origins.
- Seal and independently check shared interior storage. Cell moves whole payloads without
 lending views. RefCell uses an affine guard and a runtime borrow word that traps on
 conflicts. Shared freezing excludes the cell bytes.
- Keep borrowed formatting on fixed shared environment/target descriptors with ordinary loan
 provenance and transitive pure-target checks. Defer body-dependent helpers from frontend
 checkpoints until their catalog can authenticate them.

## Interface authority

- An ordinary client-emitted adapter keeps the client's principal. Only fresh
 correspondence to an authenticated abstract package grants an instance its
 family representation privilege. Preserve original family/argument identity
 through reexport and authenticated interface restoration. Bind exact return
 origins, move/cleanup rows, Option envelopes and the full selected leaf
 helper. Use a concrete factory export to exercise the stored family shape. Retain client principals
 for callbacks and destructors. Erase certified bodies only from semantic
 receipts, never native keys (unit checker owner; [package rule](../formal/package-rule.md)).
- Keep cancellation disposition separate from the joint protocol law. Observe the caller
  result and every recipient-owned handle at the same terminal cut; destruction totals
  alone miss an omitted rollback (effects/checker integration owner; measured in the
  [D5 corpus](../experiments/effects-d5/README.md)).

- Check `?Drop` bodies at a rigid owner before substituting Copy or linear actuals.
 Recheck the closed abstract proof on package restoration. Bind a `VecPop` tag to
 the exact local vector origin and invalidate it on possible mutation. Meet
 emptiness and result facts on every join and backedge. Check scalar payload
 extraction as a move. Keep unit authority and the provider's rollback law
 independently evidenced (ownership checker owner; [linear IR](ir.md#linear-structs-and-containers)).

- Prove specification fragment membership independently of source lowering and
 host-authority ceilings. Preserve observable contract guards through optimization,
 refactoring, residual reports and cached execution. Capture scalar, view-length and authenticated owned-container length
 words at boundaries; evaluate `usize` addition/subtraction as a total widened
 exact count (including carry and borrow at numeric limits), not as ordinary
 checked/wrapping arithmetic; never retain a guest reference for postconditions
 (specification checker owner; checked by the specification-contracts suite).

- Check conservative host-operation closure containment independently, including complete
 custom and structural owned cleanup. Export a declared unit ceiling only after that proof;
 retain non-host computation facts in interface identity so dependent policy proofs cannot
 become stale (unit checker owner; measured in the authority-ceiling suite).
- Charge selected interface promises for static trait, dyn and shared callable dispatch.
 Preserve abstract trait obligations, authenticated type/witness identities and stable checked
 meaning.
- Keep concrete declarations, environment loans and helper identities stable under checked
 edits.
- Erase borrowed trait objects with sealed monomorphic interfaces and immutable checked
 witnesses. Validate every record, including unused witnesses, and independently check
 receiver substitution, returned-loan origins and target authority.
- Preserve ordinary loan ancestry across erasure and dispatch. Transfer an owned dyn payload's
 original typed Box allocation into an affine descriptor. Its checked owning witness drives
 complete payload cleanup before release on both engines.

## IR, interpreter and native execution

- Independently check ownership, loans, initialization, types and reachable authority in
 monomorphic structured IR. Keep source-language concepts above the IR boundary.
- Fixed-array slot state belongs to checked literal paths. Cleanup/replacement through a
 possible alias must not traverse a moved owner: require an exact ancestor or slot identity,
 including dynamic-index writes (checker owner; affine_arrays/raw_dynamic_write_after_move).
 Native partial cleanup and the interpreter's independent authority traversal must agree on
 the slot projection before producers can emit it.
- Keep Rust-compatible partial fixed-array destructor order in source lowering:
  emit checked slot `DropIf`s for reverse-ordered partial-array partitions,
  with intact array runs in forward order. Whole-owner replacement resets
  the producer's move history; do not alter checker structural-drop semantics.
- Keep encoding separate. Native execution assumes checked IR and sealed runtime only. Test
 imports to retain interpreter independence.
- The current backend uses direct x86-64 selection. Materialize source locations on cold
 failures. Allocation and stack failures may use a static function location. Reject
 unencodable rel32 calls and branches with a located error.
- Use whole-function scalar linear scan across blocks and loops. Put aggregates and
 address-taken locals in frames. Keep volatile values across modeled non-clobbers only and
 save only selected callee-saved registers.
- Emit no code for scalar drops, unit values and self-copies. Share aggregate slots only for
 same-block, unborrowed final-use transfers to new identical-type locals. Retain separate drop
 flags and original IR.
- Keep aggregates and vector elements inline. Represent views by addresses or address/count
 pairs. Use machine-stack frames and retain bounds, arithmetic, division, UTF-8, tag and stack
 checks.
- Grow allocator regions geometrically, reuse size classes and mremap dedicated large blocks.
 Reserve stack above the mapping arena, halve refused requests, return unused reservation on
 heap refusal and regrow when needed. Never move live stack addresses.
 Keep the [owned Linux guard and frame charges](native-stack.md) intact in both linkers.
- Treat a located R0008 as insufficient evidence of growing recursion. Body instantiation
 already has a queue. The [1M refusal](../bench/compiler-scale-refusal-62fa76f4.md) lacks the
 final mapping reason.
- Model operations as enums with stable IR spellings. Keep byte reproduction and hello working
 under the existing 4 GiB address-space test.
- Use cells/indices for interpreter values. Self-execution emits checked native code only.
 Interpreter broker operations use descriptors without hidden relay queues.
- Preserve full trap identities in private result descriptors. Standalone trap lines are
 bounded and use granted Stderr or World, then granted Stdout.

## Optimization and profiles

- Run untrusted passes on representative workloads and use the measurements and parity
 checks in [direction](direction.md#build-optimizer-passes-then-measure).
- Preserve the original interpreter and authority oracle and copied source locations. Compare
 complete custom traps and reject the entire candidate on failure.
- Recheck changed bodies. Exact original bodies under unchanged shared graphs retain their
 proof.
- Lower scalar Clone to Read. Inline small acyclic bodies with `--inline-limit` and forward
 dead temporaries. Use the measured inline64 producer policy in bootstrap and the Rust
 witness. See the [13.466% result](../bench/compiler-native-inline64.md).
- `build --profile` embeds function, operation-kind and copy-site maps and opts into
 OUTPUT.samples.PID. `--profile-ir PATH` exports the exact checked native selection. Explicit
 `--copy-sites` detail requires that companion and positive `--limit`/`--bytes` bounds.
- Sample instruction pointers and uncapped real frame chains with a Linux CPU timer. Preserve
 reports through exits/signals. Keep default summaries concise for self/inclusive functions
 and exclusive operation kinds. Instrumentation is explicitly granted.

## Bootstrap and gates

- Keep frontend, checker, backend, interpreter, CLI, library and runtime in one static
 executable. Stages pass checked IR in memory. Text IR remains for exports, .vvair inputs,
 tests and mutation.
- Check every user body and demanded library body. `check-library` checks every library body.
- Bootstrap without Rust or Node. Preserve two consecutive byte-identical current-emitter
 generations, bridging a stale emitter when needed. Refresh the stored seed after
 source/emitter changes in a separate compiler-owned commit. Keep source within the stored
 seed's library/forms.
- Verify native main/admission driver-root parity before bootstrap. Check bridge/wrapper
 parity in optional witness preflight.
- Stage copied compiler harnesses from their declared modules and the production import
 closure. Check explicit in-tree root closures before any compilation. Preserve intentional
 partial-module mounts, independent oracles and fixture-local stubs.
- Close inherited lock and timer descriptors in children before applying descriptor limits.
- Update generated callers and independent golden vectors when signatures or fingerprint
 schemas change.
- Use value/output/diagnostic/trap expectations in case files. Run both engines in separate
 test processes and show details on failure.
- Keep seeded generators, IR mutation and disagreement reduction in velvalia. Run a fixed
 mutation slice at each gate, a long campaign after each milestone, and record count and
 throughput. Turn every finding into a permanent case.
- Keep reference examples executable. Cover forms, meaning, lowering, refusal and rewrite in
 the language reference. Port language and IR contracts and remove the replaced host tests.
 Retain the `borrowed_closure_escape` pending case.
- Use the focused and landing checks specified in AGENTS.md.
 [Focused check coverage](handoff-check.md)
- For embedded library changes exercise ordinary checkpoint reuse and all closed semantic
 bundles.
- Keep public native fragment-integrity controls required and the full interpreter/Rust
 comparison matrix in witness/. Keep Cargo, bridge and the rustc shim there.
- Bootstrap the native gate with an empty store and without Cargo, rustc or Node. Some shell
 fixtures still invoke Perl.
- Require the native and required real-program host-tool jobs on the same exact-commit attempt
 for releases. The required host-tool job runs without Node. Node remains in the advisory
 real-program witness.
- Run the [optional Rust witness](../.github/workflows/witness.yml) independently of the
 release checks so its timeout cannot cancel their workflow. Remove it when it impedes
 needed forms or stops finding useful differences. Reserve .rs for actual Rust witness code.
- Use the exact source names child.vva, child/mod.vva and program.vva. These forms have no .rs
 fallback.

## Authenticated reuse and units

- Recheck source rules that depend on a callee against the reassembled program
  after a body-only edit. Exercise changes to both caller and callee while
  verifying that a refusal preserves the previous publication.
- Qualify representation rules on the real compiler partition and a client
  instantiating a provider template. A whole-compiler fixed point uses one
  principal. Keep evidence of structural access separate from the body and
  layout assumptions used to reuse code (unit checker owner).

- Grant `--store` a disposable Directory and `--store-key` a private 32-byte secret outside
 every source/library/program read grant. Trust key readers and compiler replacers equally.
- HMAC binds exact producer bytes, target, dependencies and results. Historical snapshot
 provenance binds the producing compiler and supports pinned inspection without hashing the
 reader. Current admission and proof reuse require current proof.
- Skip whole-program body checks only for an exact, already admitted in-process original.
 Revalidate shared structure and effects. Raw persistent success records confer no authority;
 they are not consulted for admission. Report body rechecks separately from exact local reuse.
 Compact binary IR preserves exact tags and bits without conferring checker authority.
- Use named modules in a dependency DAG. Put mutual recursion in one unit. Read/check one unit
 plus the declaration/template interfaces it needs and release its AST/IR.
- Bind exact type, layout, returned views, destruction, authority, target, producer and
 defining linkage in [unit contracts](units.md). Keep `CheckedUnit` separate from
 `CheckedProgram`.
- Derive ordinary graph equality and encoding from the same tables and
  parameter-only signatures. Serialize every projected checker fact in its
  compacted type slot. Exercise each vector independently, since a legal
  ownership edit can change several together. Keep native keys bound to the
  concrete program and selected providers.
- Link nongeneric bodies and private helpers by authenticated identity. Check
 owned-family package templates at abstract T and validate every concrete
 correspondence before reuse. Other generic source templates remain checked at use.
- Store schedules, selected input claims, binding/diagnostic tables and cache accounting in
 authenticated scratch. Retain only the active checking/linking frontier in memory.
- Reuse active manifest definitions for diagnostic paths and walk selected claims in order for
 final validation.
- Vary total units at fixed frontier and largest unit/dependency closure at fixed total size.
 Report process RSS, scratch bytes and page cache separately. Include arriving real programs
 in the unit ladder.
- Keep whole-program and graph-pack paths with exact types, destructors, signatures, ownership
 and bodies. Share exact-namespace fragment snapshots across entries.
- Reuse only stable source/arena spans, lexical block owners, declarations, included
 data, type spellings, catalogs and IR storage/call skeletons in frontend checkpoints.
- Re-infer and construct changed nongeneric free bodies and instantiated implementation
 bodies with the same owner, receiver, signature and selected calls. Rebuild all saved
 instances of a changed generic free body when a saved function item demands it. Bind each
 item to its declaration, concrete application and forwarding entry. Replay a method's
 unchanged closure helpers only when fresh layouts and helper IR match exactly. Fall back
 for dyn sources, other generic bodies and changed contracts. Independently check all resulting IR.
- Choose reference recording before inference. Ordinary/declaration-only work omits export
 vectors. Full capture requires fresh inference or an authenticated full snapshot.
- Share actual source reads, including absent candidates, within an invocation. Bind runtime
 dependencies to the bytes sealed. Authored parse records bind exact bytes, configuration,
 source and scope identity, prelude, and exact declaration, type, module and macro append bases.
 Relocate expression, pattern and block suffix references (including synthesized let-else names)
 with checked offsets; reject references into a shifted prefix. Replay only successful parser
 suffixes; discover modules and includes and expand macros afresh. On ambiguous context,
 recovery or changed nonrelocatable bases, parse normally. Resolution keys additionally bind
 current absolute body bases. Authenticated packs are disposable producer data, never
 independent checker admission. Retain current visited keys on pack publication.
- Cache closed stdout/stderr tests only when both checked original/native effect closures
 allow the four capture operations. Rerun other host/resource/model outcomes.
- Reuse zero-authority ELF execution only with an exact stable-runner/image/input proof. Keep
 compiler verdicts generation-bound.
- Authenticate ordinary roots before payload allocation and verify owned bytes and exact EOF.
 Version-three query containers authenticate the fixed manifest, EOF and requested bounded
 nodes, charging the full stream. Preserve the exact `VerifiedPayload` domain.
- Authenticated source navigation must distinguish checked instance signatures from
 source-only claims, mark unproved/missing relations unavailable, and stop after
 one direct edge without expanding neighbor bodies. Count changed first proposals
 and first checker passes; a successful query reply alone is not agent progress.
- Default to 256 MiB of published compiler-owned bytes per Directory. Evict oldest producer
 generations. Each worker gets one quarter of the base budget (512 MiB with four workers and
 768 MiB with eight, including the base).
- Keep valid reads lock-free. Use nonblocking writer locks for cap enforcement and commit
 accounting at invocation end. Release miss cleanup locks before execution and reopen only on
 success. Corruption, refusal, concurrent misses and orphans are misses.
- Program directory manifests use literal SOURCE/ENTRY/GRANTS/CASES in program.vva. Keep
 signature authority and reject missing/extra grants.
- Commit no store entries. Deleting the store or rotating its key is safe.

## Programs, processes and confinement

- Keep independent upstream applications as specimens. Programs owns its separate worktree,
 status section, consumers and new capabilities. Compiler owns main, seed, emission,
 driver/store, bench, CI and hash. Preserve the Programs additions.
- Programs rebases its worktree, runs the applicable checks and hands the qualified change
 to the compiler integration owner. Seed refreshes belong to Compiler.
- Keep exact source-package authentication separate from opt-in concrete-unit policy. Package
 principals must survive generic instantiation before claiming package authority. Grant
 untrusted macro/build producers explicit inputs and check all output.
- Parallelism uses process isolation, readiness for idle work and sealed immutable transfer.
 Preserve [ordered pool/map/channel contracts](../examples/process-workers.md). Compiler
 parallelism pays separate heap and unit serialization costs. Claim no single-process speedup
 from it. Seeded actor protocol exploration measures actor protocols and provides no
 thread-race evidence.
- A single-address-space compiler would need independently checked thread and allocator rules
 before it replaces process isolation.
- Connector grants one exact numeric IPv4:port without DNS or retargeting. Preserve HTTP
 framing, indexed deadlines, bounded dispatch and fixed receive/write deadlines.
- Keep ReadDirectory/ReadFile affine and incapable of write/chmod. Read one inspected regular
 descriptor so atomic replacement leaves a coherent snapshot.
- Keep journal commit/replay/authentication and Stop drain contracts in examples/journal.
 Preserve existing service scope and data.
- Keep Desk composed of a state root, named board/handoff read roots and a loopback listener.
 See [Desk contracts](../examples/desk.md) for file, append, SSE, wake, units and handoff
 behavior. Claude owns its switch.
- Preserve the site's hardening, route/HEAD/same-port parity and live data.
- World derives process, clock and directory operations. Make arguments/streams explicit.
 Owned Files carry stream/executable authority.
- Authenticate exact child ELF length/hash, target/entry/result/transfer ABI and checked
 capability slots. See the [child-image contract](child-image.md).
- Child imports only moved slots, without reopening roots or reacquiring World. Report image
 identity and slots. Preserve deadline exit/output, attached lifetime and parent-death
 cleanup.
- Run foreign code in attached confined workers outside checked images. A worker may serve
 multiple requests. Absolute deadlines poison and reap failed sessions. Restart bounds are a
 library policy.
- Snapshot the initial foreign executable. Grant read root and NullDevice explicitly, keep
 dynamic files beneath R and report transformed PT_INTERP bytes.
- Landlock/seccomp/no_new_privs allow read/execute for R, the initial image and explicit
 streams. Deny other writes, sockets, descendants and privilege regain. Retain confinement
 through reexec, close unpassed descriptors, check parent-death races and fail closed on
 unsupported hosts.
- Keep metadata, clocks/entropy and mutable root contents as observable boundaries in the
 [foreign child contract](../examples/foreign-child.md). Keep FFI outside checked images to
 preserve control flow, memory integrity and authority accounting.
- Use a dedicated compiler producer for runtime admission. It receives framed IR while running
 and admits only empty authority closure. Its declared World includes broad Process.
 Distinguish this trusted producer from caller-facing authenticated Image/Channel in the
 [runtime admission contract](runtime-admission.md).
- Check all admitted IR with the ordinary checker. Derive entry authority, emit transfer-only
 code, seal its memfd and execute that descriptor without capability slots or writable
 executable mappings.
- Return scalar/trap/deadline evidence. Reap before dropping the image. Contain and locate
 child traps without in-image unwinding or unloading.
- Use owning arenas, typed generational handles and ordinary temporary loans for object
 graphs. Keep the [arena stress](../examples/object_graph/README.md) and
 [document tree](../examples/README.md#document-revision) specimens.

## Resource policy and workflow

- Keep one heap and one stack exhaustion test. Compare behavior without requiring identical
 trap locations across routes. Let real failures drive recursion changes.
- Document configurable tool and cache budgets separately from representation limits and
 explicit program capabilities. Select worker counts for host capacity and set test watchdogs
 for the workloads they measure.
- Report timings, RSS and IR/native sizes in commits and topic docs. Measures inform
 decisions. Measure remaining gaps.
- Confirm fast-forward ancestry before publishing. Keep source changes focused and preserve
 other worktrees, services and data. Clean up temporary files and background jobs.
- Use checked operations to publish source changes where they fit. Give handwritten bootstrap
 work zero checked-operation credit.
- Use concise Desk notes in the reader's language. Link detailed evidence from its owning topic.
