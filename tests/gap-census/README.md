# Programmer expressiveness gap census — 2026-12-07

Original census baseline: `fc41b8a15d81d22ea1ec83bb3ec5fd689c3a883d`. Branch: `work/velvalia-gap-census-20261207`.
Fresh `VELVALIA_GATE_JOBS=4 sh tools/bootstrap.sh` reached the stored-seed bridge fixed point, exit 0.
Compiler SHA-256: `1a67439b6de3215eac3701fde2319ea61959d8a0354abf5992a48c9ae0a0b1f3`.
The initial census left the compiler, runtime, seed, library and production gates unchanged.

## Checked disjoint return follow-up — 2026-12-08

The `opaque-pair-return` minimal row exercises two mutable result leaves
from one exclusive input. The disjoint-element compiler at `e96d0009a`
refuses all four routes with `E_BORROW`. The checked return contract admits
the same program on each route.
[Contract qualification](../transport/README.md)

## Collection ordering follow-up — 2026-12-07

The current observation tables include the checked collection slice built on
`e96d0009a`. The original desired sources are unchanged. Against a fresh
bootstrap of that parent, only desired 06-priority-scheduler and 30-sort-records,
and the minimized binary-heap/sort-by-key rows, change from refusal to
`ok/ok/ok/ok`. Both engines return 42. All other corpus/minimal rows and the
marker, authenticated-unit and Rust tables remain identical.

The older pinned swap-remove and vec-insert rows are also updated to the
passing behavior already present on the parent; this slice does not claim
those as new successes. Minimized details have been refreshed against the
candidate. [Collection qualification](../collection-ordering/README.md)
defines the separate content, ordering, stability and drop oracles, admitted
algorithm mutants, and the exact boundary between tested and proved laws.


## Current replay updates

The original corpus and minimized specimens keep their source. The
successor observations also include changes that preceded return transport:

- The arena examples still pass an explicit identity to the old constructor.
  The constructor now mints its own identity, so these sources refuse.
- The sealed generic ring buffer refuses with `E_SEAL`. The separate sealed
  family package case emits a sealed layout.
- The original must-consume examples use a scalar payload and refuse with
  `E_OBLIGATION`. The positive marker probe moves a boxed payload out of the token.
- The operator, const nominal and const dimension examples pass all four routes.
- After private layout changes, authenticated unit replay reuses the checked
  client. Restoring the original layout reuses its existing emitted objects.
- `swap-remove`, `vec-insert`, `32-owned-array`, `owned-array-iterator`
  and `affine-array-destructure` pass all four routes.
  [Array qualification](../affine-arrays/README.md)

## Original census results

The following observations and gap ranking describe the original fc41b8a baseline.
All 32 current programs passed without a wrong scalar result, crash, timeout,
engine disagreement or unexpected trap in that run.

The following stronger-oracle counterexamples must not be passed off as execution-engine bugs:

| Control | Expected | Native | Independent interpreter | Interpretation |
|---|---|---|---|---|
| 07 desired, two arenas of the same Kind with duplicate numeric owner | 42 (foreign handle misses) | -1 | -1 | Both admit and authenticate the foreign handle. Existing Arena contract expressly delegates unique numeric owner allocation to callers. The result violates the proposed safe identity API, not the existing documented API. |
| Minimal arena-incarnation | 42 (foreign handle misses) | 22 | 22 | Directly observes the other arena's stored value. Same limitation. |
| Two-unit wrong provider, unchanged app | 21 21 -1 -1 20 -2 | 21 21 -1 61 20 0 | 21 21 -1 61 20 0 | Wrong under the intended joint snapshot and pick laws. No such universal client requirement exists in the baseline, so successful publication is a missing guarantee, not a miscompile. |
| Scalar guarded pick, negative input | R0010 | R0010 | R0010 | Intentional negative control. Check and build admit the body; a sampled postcondition traps only on the violating input. |

The 11 desired equality is also a **source inference / diagnostic defect**: the valid Rust form
`assert_eq!(read(Some(0)), Ok(0))` refuses with `library/prelude.vva:139:8: E_TYPE generic arguments disagree`,
not at the offending source expression. The same minimized program with `Ok(0i64)` passes.
This is not a wrong runtime result; do not classify it as a missing Result or question-mark operator.

## Reproduction and corpus design

```sh
VELVALIA_GATE_JOBS=4 sh tools/bootstrap.sh
VELVALIA_GATE_JOBS=4 tests/gap-census/reproduce.sh
# Individual stages; prints one line per program, with four independently attempted phases.
tests/gap-census/run.sh corpus
tests/gap-census/run.sh minimal
tests/gap-census/markers.sh
tests/gap-census/units.sh
tests/gap-census/rust.sh
```

- [corpus.tsv](corpus.tsv) defines the program IDs, independent expected scalar (42) and primary concept.
  [current/](current/) contains 32 complete small workloads of 20–42 physical lines. [desired/](desired/)
  contains 25 alternate shapes, of 20–36 lines. The other seven desired programs are byte-identical to current;
  the runner explicitly reports `same` rather than pretending to execute two distinct sources.
- Each variant is attempted with **check**, **build -o IMAGE**, **run**, **run --engine interpreter** even
  after rejection. The run phases compare the complete stdout against an independently authored scalar oracle.
  Most programs additionally assert intermediate facts, misses, branch results, or invariants. This is not
  exhaustive input coverage. The native run is the scalar result supervisor; build independently publishes an ELF.
- [observations/corpus.tsv](observations/corpus.tsv) is the exact program table, including each status and
  physical line counts. `ok` means zero exit status (and matching oracle in run phases); `exit:1:CODE`
  is a diagnostic; `wrong:HASH` hashes the full unexpected stdout. `expected:R0010` is the guard negative
  control, not a success of the erroneous provider. Logs and shell-escaped commands are retained under
  `target/gap-census*/`. `tests/gap-census/reproduce.sh` writes the complete check output and both execution
  streams for all admitted reductions to `target/gap-census-replay/minimal-details.txt` by default.
- [observations/minimal.tsv](observations/minimal.tsv) enumerates reductions, including secondary barriers
  found while constructing supported variants. They are independently runnable, not excerpts from larger errors.
  Minimal source for each ranked row is `minimal/<gap>.vva` except universal-law (guard-smoke and guard-counterexample); extra twins are explicitly named.
- [observations/markers.tsv](observations/markers.tsv) records the emitted checked
  layouts for the sealed owner, sealed family and [affine token probe](markers/must-consume.vva).
  The original minimized scalar token remains in the phase table as a refusal.
- [observations/units.tsv](observations/units.tsv) records separate authenticated native builds with an
  unchanged client and a fresh private store, plus whole-source interpreter comparison. The latter is **not**
  A compatible representation change (good -> layout) reports checked=2 reused=0 emitted=2 on the baseline; both outputs stay identical. The wrong provider is then selected after restoring good.
  an independent linked-unit admission check. [units/](units/) contains all provider/client variants.
- [observations/rust.tsv](observations/rust.tsv) independently compiles the identical Rust-compatible source
  (only appending a scalar-output main), Rust 1.97.0, edition 2024. No syntax transformation silently erases
  a requirement. Sources with velvalia-only guards, seals, obligations or std::arena are marked
  `not-comparable`. The stable Rust generic constant product is refused too; see the Rust compile stderr.
  This is a host witness, not a dependency of the compiler.

**Totals:** 32/32 current programs pass all four phases. Of 25 alternate shapes, 20 refuse all phases,
one admits but fails the stronger arena oracle, and four admit without checking the requested marker.
Seven programs need no change: tokenizer, recursive parser, recursive AST evaluator, generic hash map,
custom Display, generic length guard, text search. No engine divergence among reached execution cases.
Current sources contain 788 physical lines versus 761 in the desired population (including the seven
identical files). The net +27 is not a measure of semantic expressive power: extra lines compensate
for some absent library constructs while type/authority guarantees sometimes cost an extra annotation.
The exact current/desired counts are in the recorded table. A negative delta is not a win for a missing
guarantee. No padding was added to minimize a refusal; additional corpus assertions are shared by both forms.

## Ranked gap census

Count = number of distinct corpus workloads in which this exact construct is missing or distorts the
implementation, not the number of occurrences or minimal probes. Primary counts are disjoint.
The three tied leaders each affect two programs; all other primary rows affect one. Related constructs
are grouped below only for proposed slice selection. Every primary and secondary row has a minimized
case with the actual phase outcomes and exact command/output in the observations. `E_...` denotes
the observed baseline diagnostic, not a conjectured implementation.

| Rank | Exact gap | Corpus | Count | Class and concept | Rust for the same program | Direction beyond Rust |
|---|---|---|---:|---|---|---|
| 1 | generic-seal | 12,26 | 2 | Marker ignored; generic representation ownership is absent at checked boundary | Private generic fields and ownership are source-checked, no arbitrary-IR authenticated owner seal | Checked abstract family/package, typed specialization correspondence and private reuse |
| 1 | multi-index-mut | 05,23 | 2 | E_UNSUPPORTED; no dynamic disjoint-loan API; copy/update workaround | Both Rust variants pass; slice get_disjoint_mut checks separation at runtime | A reusable witness that two selected paths are disjoint, bound to the actual owner/incarnation and loan lifetime |
| 1 | named-function | 10,24 | 2 | E_TYPE unknown value; wrapper closure works, equal LOC but different meaning | Both Rust forms pass, function items implement callable traits | Preserve resolved declaration, authority and capture/return-origin contracts as first-class callable evidence |
| 4 | sealed-owner | 08 | 1 | Marker ignored; typestate constructors remain source conventions | Typestate by separate nominal states and private module constructors | Authenticated owner-only transitions in the checked representation, independently of producer |
| 4 | must-consume | 28 | 1 | Marker ignored; silent drop of token admitted | Rust can warn with must_use, but ordinary affine values can be dropped | Checked settlement on every normal exit; separately prove compensation and trap/cancellation semantics |
| 4 | state-model | 13 | 1 | E_CONTRACT; old/new private field and signed arithmetic not spec observations | Handwritten assertion passes; no built-in proof of arbitrary balance invariant | One sealed abstract balance model, widened/arithmetic domain and explicitly discharged transition law |
| 4 | content-contract | 21 | 1 | E_CONTRACT; contents/index observation beyond length guard | Manual assertion, no native postcondition grammar | Exact sequence/content model, old and current states, indexed proof including append order |
| 4 | relational-contract | 22 | 1 | E_CONTRACT; pure calls and shared model relation not accepted | Manual equality check passes; no universal client-owned cross-import law | Joint two-reader proposition and exact provider/body/slot binding before publication |
| 4 | arena-incarnation | 07 | 1 | Stronger-oracle wrong result; manual numeric namespace | Rust has no std::arena, use library handles or scoped/generative brands | Execution-local identity for issued handles now; static fresh brand where escape and dynamic packaging can be checked |
| 4 | binary-heap | 06 | 1 | E_IMPORT; linear priority search + remove instead of heap | BinaryHeap desired passes, push/pop logarithmic amortized | Prove queue ordering and conservation of owned jobs, including equal priorities |
| 4 | result-inference | 11 | 1 | E_TYPE from prelude rather than source; contextual numeric enum result inference | Rust desired passes unchanged | Explain conflicting constraints with exact source edges; no unchecked coercion |
| 4 | bit-or-operator | 14 | 1 | E_IMPORT std::ops::BitOr; explicit union works | Rust operator impl passes | Domain laws on bitset union (idempotence, commutativity) optional and checked separately from syntax |
| 4 | const-nominal | 15 | 1 | E_UNSUPPORTED; dimensions cannot be nominal const parameters; fixed 2x2 AddAssign works | Rust const-generic Matrix passes | Check dimension relations and compile-time constraints, not merely parameter substitution |
| 4 | dyn-supertrait | 16 | 1 | E_UNSUPPORTED; flatten metadata method into erased trait | Rust boxed inherited interface passes | Authenticate composite slot identities, effects and drop promises together |
| 4 | rc | 17 | 1 | E_IMPORT; explicit indexed owning graph instead of shared subtree lifetimes | Rust Rc desired passes; deterministic ownership via refcount | Checked shared immutable ownership, explicit cycle policy and reclamation law; no hidden raw-memory capability |
| 4 | unicode-trim | 18 | 1 | E_UNSUPPORTED; scan scalar boundaries explicitly (+13 LOC) | Rust desired passes | UTF-8 boundary and returned-origin law for view; Unicode policy explicit |
| 4 | async | 19 | 1 | E_UNSUPPORTED async; explicit resumable stages; desired Rust executor really observes two Pending cuts | Rust future + poll_fn runs, two suspensions; not a parallel workload | State/loan/authority ownership across suspension and cancellation; distinguish settlement from rollback |
| 4 | dynamic-format-width | 25 | 1 | E_UNSUPPORTED dynamic format spec; manual ASCII padding (+8 LOC) | Rust desired passes | Checked format argument roles and bounds, Unicode width semantics as explicit contract |
| 4 | add-operator | 27 | 1 | E_IMPORT std::ops::Add; custom named Combine trait | Rust desired passes | Checked dimensional/associative laws when clients require them; avoid assuming all Add associative |
| 4 | sort-by-key | 30 | 1 | E_UNSUPPORTED; insertion sort with Copy swaps (+11 LOC) | Rust stable sort_by_key passes | Stable ordering and permutation/ownership conservation laws |
| 4 | const-expression | 31 | 1 | E_UNSUPPORTED generic arithmetic in lengths; run-time flat length check | Stable Rust desired also refuses generic R*C | Dependent size expression with explicit arithmetic totality, overflow and substitution proofs |
| 4 | owned-array-iterator | 32 | 1 | E_TRAIT; Vec of owners instead of consuming fixed-size array | Rust fixed-size owner array IntoIterator passes | Checked element-by-element consumption and cleanup on early termination |

Additional, non-disjoint barriers exposed in the process of making the current forms pass.
Each has count one and a standalone reduction; these are not extra corpus programs.

| Gap | Corpus | Class | Rust and beyond |
|---|---|---|---|
| swap-remove | 06 | E_UNSUPPORTED; remove shifts remaining elements | Rust swap_remove transfers ownership with constant-time rearrangement. State its permutation/removed-element law. |
| vec-insert | 30 | E_UNSUPPORTED; insertion by swapping Copy values | Rust Vec::insert works for affine elements. Require shift/ownership conservation. |
| borrowed-array-iterator | 31 | E_TRAIT for symbolic borrowed array; slice projection works | Rust borrowed arrays iterate directly. Preserve length and origin through the recipe. |
| affine-array-destructure | 32 | E_BORROW cannot move out of borrow or indexed collection | Rust destructuring array owners transfers each value exactly once. Checked distinct fixed slots and partial-drop tracking. |
| empty-array-context | 27 | E_TYPE; explicitly annotate zero-length array | Rust inference from contextual T works. Report resolved type and origin, not phantom runtime element. |
| generic-constructor-context | 26 | E_TYPE unknown function Vault::make; explicit Vault::<String>::make works | Rust infers generic constructor parameter. Resolve the exact definition and propagate checked family evidence. |
| universal-law | 22 and unit controls | A guard is not a proof; wrong provider publishes | Rust cannot natively require an exact cross-provider universal law either. Link only selected admitted provider evidence of the client-required proposition. |

The extra-line examples with positive deltas are 06 (+9), 13 (+1), 18 (+13), 23 (+3), 25 (+8), 30 (+11).
The scheduler's selection/removal is O(n) per pop and the insertion-sort workaround is O(n²) in worst-case
comparisons versus standard heap/sort bounds; these are algorithmic distortions, **not measured wall-time
performance cliffs**. Small functional inputs and compiler startup cannot establish a credible performance ratio.
The generic shape and contract rows are conceptual blockers even when physical line counts are equal or negative.

## Waiting branches — report-derived, not merged or rerun here

These are independent reports in the crew report directory, not credit to the pinned compiler.
Where a branch accepts a narrow deciding fixture, do not infer general feature support.

| Report / reviewed tip | Census closure | Limits |
|---|---|---|
| velvalia-sealed-owner-1207, final compiler sources 3d5fbe835, controls through 22a1a287a | 08 owner-only nongeneric construction/projection/matching; rejects foreign raw accesses | Explicit nongeneric seal only; generic and ambient library cases not automatically sealed; no behavioral proof |
| velvalia-opaque-reuse-1207, 3fee333cf | Compatible private layout/body changes preserve consumer body admission for sealed nongeneric owners; addresses unit layout experiment | Native object may still be reemitted for ABI change; does not supply a law or generic seal |
| velvalia-generic-owners-1207, 4a176a0b | Diagnoses 12/26; concrete/abstract controls and provenance deciding evidence | Does not itself close generic sealing; explicitly stopped at package-rule direction |
| velvalia-package-rule-1207, 46330b2bc | One-field sealed affine Vault<T> make/take with owned T, exact correspondence and private consumer semantic reuse; directly relevant to 26 | 12 Queue<T> has multiple fields, references/ordinary calls and mutation outside tested package fragment; full generic containers, arbitrary generics and generalized methods remain unproven |
| velvalia-arena-identity-1207, d15c8e546 | 07 duplicate-owner failure: new API mints unique execution-local incarnation, same-Kind foreign handles miss | Requires using new Arena::new() API. No raw generic seal, persistence across process restart or static fresh brand |
| velvalia-cancel-probe-1207, 204b35ef6; velvalia-obligation-1207, a318ae6ca | 28 first-order checked must-consume tokens; silent/early-return drop refused, payload Cell/RefCell/dyn exclusion | No universal rollback proof, no async suspension, payload restrictions; not a proof that every cancellation implementation compensates |
| velvalia-formal2-1206, fe0457c36 | Acyclic scalar return and lending relation, foundation for universal-law and typed loan evidence | Optional Lean witness, not production link binding |
| velvalia-formal3-1206, point-binding-1207, vector-binding-1207, ir-step-1207 d8a8a0475 and ir-refine-1207 22f310ee8 | Exact program-point/selected-body facts, bounded loop and non-Copy push; actual decoded step refinement controls | No production guard omission or general dynamic disjoint-loan/source contract rule |
| velvalia-sealed-binding-1207, ea9dcbe7b | Concrete counter update/reader law over actual selected IR, useful next step for 13 and 22 | Bounded model, one reader, external proof; general multi-reader contract, linkage and all inputs of arbitrary models not closed |
| velvalia-formal5-1207 and formal6-1207 c88697b56 | Moving vector permission/allocator laws, mutants rejected in Lean; useful to 21, 32, and owner conservation | Conditional operation/source-level model; not verified machine execution or new language permission core |

No branch report is evidence of execution on this worktree. The baseline measurement remains exact even
if integration advances main during this census. The next council should replay this corpus on each
actual landed revision, recording which refusals **and semantic negative controls** change, not just
recounting accepted positive programs.

## Proposed next three slices and kill tests

1. **Client-required laws about one abstract state, bound to checked provider admission.** This is the
   strategic gap (13/21/22; also 08/26/28 need owner discipline first). Keep current scalar proof fragment
   first rather than a speculative second trusted core. Use the unit fixture's exact app/provider cases.
   Add a client requirement for all input words for pick and both reads of one abstract snapshot. Good
   and layout providers must publish; wrong provider must refuse before replacing the old ELF even
   though smoke inputs pass. Swap proof from good provider into wrong, weaken proposition, change
   import slot/owner, and remove discharge: all refuse. Repeat on both engines as appropriate, record
   proof cost and exact body/slot digest. A guard alone must never satisfy a universal requirement.
   Extend to ledger old/new state and append content only after a proof-backed model and effect/totality
   rule exist. Stop if a violating provider publishes or the proof cannot name the same state.

2. **Owned storage and dynamic disjoint loans, through a minimal checked abstraction.** Largest
   reusable producer/library pain cluster: 05/23 dynamic two-path update, 06/30 insertion/removal,
   31/32 array iteration/destructuring; pending vector permission work supplies deciding controls, not
   carte blanche for new IR. First provide an independently checked two-index operation (or justify an
   existing lowering); test unequal in-bounds distinct owners, equal and out-of-bounds refusal, live
   overlapping loan, mutation/relocation invalidation, affine payload cleanup and early exit on both
   routes. Both transfer/cache cases must no longer need copying or sequential reconstruction. Include
   the non-Copy array owner and permutation tests before extending a general indexed loan abstraction.
   Stop if stale/distinctness facts survive an overlapping update or a value is duplicated/dropped.
   Heap/sort library methods may land separately once the required transfer/ordering law is checkable.

3. **Callable and type-family expressiveness via existing checked IR, before an effects redesign.**
   Admit named function items in 10/24 with no wrapper closure, keep declaration identity and exact
   authority/capture/return-origin contracts; wrong signature, mismatched authority, stale function
   identity and loan escape must refuse. Reuse the same body/IR tests for closure versus item; no
   privilege by spelling. Independently qualify a const-nominal Matrix and a checked dimension
   product (15/31) only after symbolic parameters preserve identity under specialization, reject
   inconsistent dimensions and overflow, and agree with Rust on common subset; the generic product
   is a deliberate beyond-stable-Rust test. For longer horizon, use 16/17/19/28 to test composite
   interfaces and owned resources across suspension. Do not claim effects or async from passing
   first-order token settlement. Kill the combined design if source convenience needs a new trusted
   checker or unvalidated specialization. If scope must shrink, land named function items first.

## Scope limits

This is an authored census of small real program shapes rather than a random sample of the ecosystem
or independent upstream byte-identical port; each shape has a single primary oracle and selected
negative controls. The Rust witness is a comparative baseline, not the owner's target specification.
No full compiler gate was necessary for this new standalone directory; the actual stored-seed
bootstrap and all recorded specimen phases were run. No compiler, runtime, seed, library or production
gate modification was made. No pushes, tags or edits to main. The report deliberately distinguishes
proof/semantic acceptance from executable sample success.
