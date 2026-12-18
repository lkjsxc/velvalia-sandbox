# Status — 2026-12-13

## Compiler

- velvalia checks both the [change](structure.md#change-notes) and the program (council Post 314520).
- [Paired gate tests](../bench/gate-cost/README.md) ran all 10,538 requests
  fresh. Conformance and generated cases used 44.5% less CPU across both
  inlining policies on the matched four-worker run.
- One opcode table drives scalar-fact invalidation and Lean decoding.
  The gate checks 48 fields, loans and slots.
- Direct calls refuse provable overflow.
- [Unit laws](units.md) replay cold and warm for Reader exits, the 256-byte
  HTTP call domain and signed Quota bounds.
- Callable generic items report argument locations or lending callees.
- Free function items can name one independent input lifetime. Both engines
  check lending `Fn` and `FnMut` origins.
  [Declared regions and closures](language.md#declared-regions-and-closures)
- Trait defaults and mixed-type operators lower to checked calls.
  [Operator cases](../tests/conformance/operator_traits/)

[Refusal yield](refusal-yield.md) · [Authenticated unit refusal yield](refusal-yield-units.md)

- Both engines enforce [cross-unit guards](language.md#function-specifications).
- [Ceilings](language.md#declared-authority-ceilings) preserve callers after in-ceiling edits.
- [Arena brands](language.md#branded-arena-handles) refuse foreign handles.
- [World pipes and Unix listeners](language.md#world-and-capabilities) run on both engines.
- Borrowed and owned dyn passed five IR refusals and 24 Rust drop-order comparisons.
  [Trait objects](language.md#owned-trait-objects)
- Checked calls allow helper appends to `?Drop` batches and refuse payload
  extraction or alias escape. [IR](ir.md#linear-structs-and-containers)
- Sealed derives link from defining units. Local generics check membership.
- Private edits preserve sealed Reader, Stack and Vault clients.
  The [Rust witness](../formal/package-rule.md#optional-rust-comparison) covers
  all three plus Winner and Duo, six paired refusals and a destructor trap.
- Ordered owned packages prove integer and small fieldless-enum comparisons.
  [Package checking](ir.md#checked-owned-family-packages)
- Const nominal types and checked array products lower to [monomorphic IR](language.md#inference-generics-and-traits).
- `disjoint_mut(i, j)` lends Vec, array and slice elements. Affine `swap_remove`
  and `insert` use checked source.
  [Qualification](../tests/disjoint-loans/README.md)
- Fixed-array borrows use checked slots for in-bounds literals.
- Ordinary lifetimes carry two disjoint mutable results from one exclusive input.
  [Return contracts](../tests/transport/README.md)
- Source BinaryHeap and stable Vec sort_by_key preserve affine payloads.
  [Ordering, permutation and cleanup](../tests/collection-ordering/README.md)
- A shared borrow or range view through a stored shared reference outlives the
  holders it read through and keeps that reference's footprint. A copy of a
  shared reference stored in a local place outlives them as well. [Loans](ir.md#ownership-loans-and-control)
- Fixed arrays support consuming iteration. Cleanup refuses mixed whole and partial moves.
  [Drop and refusal controls](../tests/affine-arrays/README.md)
- Private edits [reuse units](units.md#real-compiler-checker-partition).
  [Warm replay](../bench/compiler-warm-check.md) reused 7,883/7,884 compiler
  definitions and rechecked 29,228 IR bodies. Both uncalled method edits
  rebuilt all 2,013 definitions and emitted only the unchanged probe.
- `contracts-unchanged` accepts moved guards and atomically refuses graph edits or deletion.
  [Checked editing](structure.md#inspecting-function-specifications)
- Checked cells preserve 112 objects and 7,352 item identities.
  [Pinned census](real-programs.md#checked-cells-in-the-pinned-census)
- [Sealed invariants](ir.md#mutable-sealed-invariants) check owner boundaries and discharge Reader checks.
- [UEFI M1](uefi.md#m1-memory-and-child-route) owns page tables and runs a checked ring-3 child with affine frames.
- [HTTP header rejection](../tests/beyond-census/21-universal-http-rejection/NOTE.md)
  reaches the status caller under stated frame and allocator premises.

## Next

Try a library-scale package with a separate Rust client. Measure whether
an uncalled method edit can replay just its definition.

Extend the callable input proof to bounded type parameters and multiple inputs.
[Declared regions and closures](language.md#declared-regions-and-closures)

## Programs

Llama-2 inference: [`examples/llama`](../examples/README.md#llama-2-inference) matches llama2.c token for token at temperature 0 on stories260K and stories15M (128 tokens) natively, and on stories260K in the interpreter; three authority-free units, suite `llama`. Native decode is about 5x slower than llama2.c `-O3` ([ledger](optimization-ledger.md#llama-example-kernels-2026-12-18)).

GGUF inference: [`gguf_main.vva`](../examples/README.md#gguf-inference) loads single-file llama GGUF v2/v3 models with mixed F32/F16/BF16/F64, Q4_0/Q4_1/Q5_0/Q5_1/Q8_0/Q6_K tensors and embedded SentencePiece tokenization. The pinned mixed Q4_0/Q6_K fixture matches the equivalent legacy checkpoint on five native cases and runs in the interpreter; suite `gguf` also checks truncated-input refusal. Weights are dequantized to F32 at load; unsupported architectures, tokenizers, RoPE modes and quantization types are explicit refusals.

History revisions: `examples/history/revision.vva` admits a revision to the guarded history only after its own tree passes `velvalia test --engine interpreter` under ForeignCommand ([section](../examples/README.md#history-revisions-and-the-candidate-gate), suite `history-revision`).

Authenticated `components`/`app` document: native/whole-interpreter output
parity, in-ceiling method edit rechecks only components, predicate/authority
changes reject stale authenticated imports.

<!-- numeric-evidence-v1 sha256:53c52136581be3be25a96ff0bfa4e7077207da1e8f75548cc3aaa456e746a484 -->

The numeric evidence is bound by the canonical digest. Bootstrap starts from published core128 native fd83ea00de8b306e44534b50bdee0da47464e2c096a36c2567e2699a2cb1ec86 and seed 4bbd931edf8422044cb61acfc6c3c4fba580a0d61e7283474ba624b9696f90a3. First and reproduced numeric generations are byte-identical; final acceptance accounting is bits: reused exact first-producer evidence, rhs: reused exact first-producer evidence, range: reused exact first-producer evidence. Core34/strict76 and parent CI are retained history, not fresh numeric proof.

The published [core source facade](../bench/core-facade.md) and its earlier runtime/source slices remain the parent proof at core128, with independently verified completed gate and witness CI.
The current [ordinary numeric source traits](../bench/numeric-traits.md) proof has 37/74 focused routes, 13 Rust values and 24 verdicts (20 matching refusals plus four conservative boundaries), and 200/400 prior routes. First bits/RHS/range evidence and final exact-producer reuse are counted separately.
The actual four-worker full gate passes in 1382.636 seconds with 6840 fresh case requests and zero request reuse. Its current IR artifact records 128 mutants and 0 findings. The separate real-program run passes 18 provenance controls, eight original Levenshtein tests on each engine, and 7,239 native corpus rows. Pending populations remain in their separate raw receipts; they are not added together.
Twelve unchanged-source observations across six projected roots give nom 45 -> 45 classified, 0 prior-unclassified, 0 recovery; dom 39 -> 39 classified, 0 prior-unclassified, 0 recovery; sozu 968 -> 968 classified, 34 prior-unclassified, 18 recovery. The actual changed diagnostic-stream count is 0; new unclassified identities are zero. Original source/projection bytes are unchanged. These refusals do not admit a whole foreign root or execute nom's own tests.
The ordinary numeric slice retains its declared trait/application identity and source obligations. Later receiver, regional, static-field, function-item, equality, callable and associated-implication work is not claimed by this landing. Exact-head numeric hosted CI remains a later publication observation.
