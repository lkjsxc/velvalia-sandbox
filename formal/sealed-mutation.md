# One mutable sealed receiver

A client can now construct a bounded counter, read it, increment the same handle, and read it again. Starting at 255, it can emit the saved 255 and return 256. Slice 2b could prove the constructor and readers for either representation. Its client language had no operation that changed an existing handle.

## Owner obligation

Bind the public constructor, readers and model law as in slice 2b. Bind the new method's nominal export and versioned public transition to the same authenticated import edge. For each valid physical receiver `s` whose model returns `w`, execute the selected body with exclusive access to that receiver. Its result includes the actual physical post-state on **both** exits.

| Body exit | Required public transition and physical postcondition |
| --- | --- |
| Normal, with receiver `t` | The private predicate holds on `t`. The public transition on `w` succeeds with `v`, and the model of `t` returns exactly `v`. The caller's receiver slot now contains `t`. |
| Trap, with receiver `t` | The public transition on `w` fails and `t = s`. All other slots are framed by the call. Output emitted by the client before the call remains observable. |

Physical equality is a conservative failure contract. Within this pure fragment, a valid receiver with the same model would suffice for public observational equivalence. Exact equality is easy to establish for a staged replacement and covers private changes that future cleanup, resource accounting or live aliases might observe. A weaker, model-level failure contract would need separate evidence for those effects. Staging a replacement in owned locals permits fallible work up to the publication point. Writes to private temporaries are unrestricted by this rule. The pair of postconditions governs all client-observable exits. For a method that stores into the live receiver earlier, prove exact restoration before every failing exit and exclude intervening observers. Machine-level atomic instructions are unnecessary for the sequential single-owner fragment.

## What Lean checks

`SealedMutation.lean` extends `Invariant.Provider` and its constructor/observer evidence. `update i` consumes the value in one owned slot and installs the returned receiver there. Separate slots contain independent owned values. The grammar cannot copy an owner handle, extract its fields in a foreign client, or manufacture a second reference to its storage. This gives a by-value semantics for the single exclusive call without introducing a second permission calculus.

| Theorem | Scope |
| --- | --- |
| `immutableCheck`, `immutableRun` | Embedding every old client preserves its checking result and its complete audited public observation, including failure, for all input environments. |
| `simulation`, `preservation` | The concrete execution refines a separately executed abstract program from any related stores with sound observation facts. For a closed admitted client, every published heap in the trace satisfies the invariant, including the physical trap heap. Every reached law audit succeeds, even if the suffix later fails. |
| `atomicFailure` | For any occupied valid receiver at a trapping call, replacing it by the actual trap result gives the identical whole store and the public transition fails. |
| `opacity` | Two linked representations, each with its own physical type, private predicate, model and bodies, give identical emitted-word sequences and return/failure for the same admitted client and public transition. The induction also pairs the intermediate heaps by model. |
| `staleUseRefused` | Once an update invalidates a saved observation of its receiver, the old register cannot establish a current-state law along any subsequent sequence of the checker's context transfers. This includes a later read or returning to the same word. An observation of an independent slot survives. |

`read` copies an ordinary word and records its receiver for proof use. `useObserved r i` requires a surviving read of that receiver and audits the saved word against the current right reader. `useLaw i i` calls both readers on the current receiver. Reading again after an update issues new evidence. Old words remain legal in arithmetic, branches, output and returns. All facts are static. The concrete executor never consults them.

## Counter and falsifiers

`MutationCounter.lean` admits constructors on 0 through 256. Increment adds one below 256 and traps at 256. One provider stores a bounded word. Another stores a byte, a carry flag and a cached word. Its left reader returns the cache. Its right reader decodes the byte and carry. Its invariant requires a bounded cache and agreement with the decoded count. At 256 the carry masks the low byte.

| Control | Kernel result |
| --- | --- |
| Scalar versus staged byte/carry increment | Both implement the contract for every valid receiver. All admitted clients have equal public results. |
| Drop the carry at the 8-bit overflow | From the reachable count 255, the cache correctly advances to 256. The physical byte wraps to 0 and the right reader returns 0. The method cannot supply evidence for any public contract with this provider. |
| Write the low byte before trapping at 256 | The returned receiver is valid, the cache and both readers still yield 256, and the failure domain matches. The byte changed from 0 to 1. Exact failure equality alone rejects it. |
| Return the unchanged receiver on every success | At 3 the invariant holds, but the public transition requires 4. Provider admission fails. |
| Read, update, claim the old word describes the receiver | Client checking refuses. The fresh-read twin emits 255 and returns 256. Updating a different owned slot keeps the original observation available. A certified trap retains the previously emitted 7. |

The stronger refusals `lostCarryAnyDeclaration` and `partialAnyDeclaration` allow any replacement predicate and any partial model. Construction reaches the witness in each case. At the missed carry the two readers disagree, and at the trap the physical bytes differ, independently of those declarations.

## Integration at checked IR

| Rows and program point | Evidence the integrator must establish |
| --- | --- |
| `borrow … mut receiver`, then `call dst method arg` | Check the resolved method and authenticated defining principal, receiver type, whole place and allocation incarnation. The caller must own the slot and have no live overlapping shared or mutable loan on entry. Consume the token for the call, recover that same receiver on the edge back, and account for every outstanding loan. The calculus has one method. Several methods require an export index on each update and corresponding per-body evidence. Unknown callees, escapes, callbacks and unclassified effects decline. |
| `read … copy self deref field k`, branch and checked arithmetic | Use entry validity to establish the decoded fields. Cover both successors, including checked overflow, callee traps and cleanup. A copied scalar is independent of the reference used to obtain it. Keep its provenance separately for any current-state law. |
| `assign src self deref field k` | Check the owner's authority over each typed place segment and write permission to the exact referent. Track the current physical fields and every possible subsequent failure. Several field stores can temporarily break the predicate while unobservable. A later trap requires restoration of the entire receiver. The existing IR corpus contains the direct form `assign 77 0 deref field 1`. |
| `struct dst …`, whole assignment or `intrinsic old "replace" ref new`, `drop old`, return | Building a detached candidate leaves the published receiver untouched. Prove validity and the public delta of the exact candidate. In the compiled specimen, `*s = next` emits `borrow 15 mut 0 deref`, `intrinsic 16 "replace" 15 14`, then `drop 16`. Prove that final drop and any other post-publication operations cannot fail, or restore the original receiver. The specimen's old value has only scalar fields. |
| Client read/law, call return, control-flow join and unit relink | Bind every read fact to its actual receiver and program point. Kill facts affected by a write, including on value-preserving success. Intersect surviving facts at a join or verify both continuations independently. Authenticate the actual method, model, private predicate, readers and called bodies. Invalidate provider evidence on edits. Preserve client checking only for equal public interfaces and meanings. |

**Existing loan proofs.** On this base, `Vva.Lending.Exclusive.exclusive_result` establishes transfer of an already-held move-only exclusive token subject to checked deadline, storage lifetime and separation from other slots and supplied outside references. `Scope.scoped_origin` and `Scope.no_read_after_release` cover origin and end-of-scope uses in the supported lending fragment. At queued revision `7912c0c79`, `MovingVec.Exclusive` requires the owner and the absence of a live shared loan. `Allowed`, `permission_step` and `trace_preserves` enforce that discipline for moving-vector operations. Slice 6 at `c88697b56` supplies allocator refinement under its helper contracts. Reuse those permission facts at the appropriate operation. Vector `push_safe` can allow a changed backing after a later failure. Such a method needs stronger rollback evidence or an explicitly different public failure contract. This slice selects the by-value path and has no dependency on either queued branch.

**Trust and next boundary.** The Lean proof covers sequential, finite clients and complete functional owner bodies on ordinary physical values. It compares words, output order and failure. It assumes the public meaning registry, authenticated definition resolution, well-typed owned slots, private access checks and faithful modeling of every observable receiver write, exit and effect. The runner also compiles a source specimen and checks its success and trap on both engines. The emitted counter binding covers the original IR. Production runtime refinement remains open. Trap identity, intermediate receiver visibility to reentrant code, hidden external effects, resources and ABI behavior require additional semantics.

1. The [emitted counter binding](sealed-binding.md) now checks this staged replacement, its cleanup and both faulty providers. Production linking still needs authenticated final-body selection and replay.
2. Extend to **aliasing beyond one exclusive reference**. Track allocation incarnation, overlapping projected places, suspended parents, reborrows and loan end at joins. Require a frame for unaffected aliases and invalidate observations on every affected alias before restoring observation rights.

Run `sh formal/check-sealed-mutation.sh` with Lean 4.19.0 in `LEAN` and the current producer in `VELVALIA_COMPILER`.
