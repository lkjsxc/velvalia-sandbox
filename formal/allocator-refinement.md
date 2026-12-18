# Allocator refinement (slice 6)

This is a source-bound, conditional refinement of the non-null path in
`library/runtime.vva::reallocate` and the eight-byte-element full-vector
push and cleanup schedules in `src/native`. It builds on `MovingVec` and
`MovingVecPerm` without changing either, the compiler, or the runtime.

Run with the pinned Lean 4.19.0:

```sh
LEAN=/path/to/lean sh formal/check-allocator-refinement.sh
```

The script copies the runtime, makes five source mutations and one benign
edit, extracts the complete reallocate body and three native snippets, and
quotes them as Lean inputs. It checks the helper/native drift digests,
compiles nine modules in a temporary directory, audits the 18 named theorem
axiom lists and independently attempts five false positive proofs. Set
`VELVALIA_P7_RUNTIME` to the historical `runtime-mut1.vva` to require an
exact byte-for-byte match and use that file instead of the generated P7
copy. The other mutations are derived from the current runtime source.

## What is proved

* `AllocatorRefinement`: size-class loop and capacity arithmetic, resolution
  of an address with an allocation epoch, and the non-null allocator
  schedule's exact projection to the slice-5 executable block allocator.
* `AllocatorPhysical`: physical header/payload agreement, bounded aligned
  address ranges, disjoint live blocks, word-sized header shift, fresh
  epochs, the old block's retirement on a move, and framing of unrelated
  headers. `refinement` combines these with the existing block contract.
  Refusal preserves the entire projected heap, including headers. A
  successful in-place remap retains its epoch; a moving remap has a new
  epoch and different address.
* `AllocatorNative`: descriptor words at offsets 0, 8, and 16, full-push
  growth using the doubled element capacity, pointer/capacity publication
  only after successful allocation, append then length publication. The
  push refines `reserve` followed by `appendInput`, preserving ownership
  inventory, exact order, and the drop log. Cleanup drops initialized
  identities in increasing index order before retiring the backing; it
  refines the existing destroy operation. `reused_address` distinguishes
  a newly allocated token at an identical physical address from the
  retired token; numeric equality is not proof of live provenance.
* `AllocatorSource` recognizes the complete small grammar of the pinned
  runtime body, including the tested edits, before executing its schedule.
  `AllocatorNativeSource` recognizes the exact reviewed emitter/layout
  snippets before applying the native schedule. `AllocatorControls` proves
  the actual quoted body satisfies `Universal` and proves its negation for
  each of the five recognized mutants, not merely that parsing fails.

## Explicit assumptions and boundary

`WellFormed`, live header/payload lookup and authentic pointer provenance
are input hypotheses. The header is two eight-byte words (class and free
link); a live header has a zero free link, a valid class, and a payload
capacity matching the power of two. `HostAddress` requires successful
placement to be nonzero, aligned, bounded and disjoint from unrelated live
extents; a pooled allocate must also avoid the still-live old block.

`HostLaws` assumes the following projected effects, separately:

* allocation produces a fresh empty payload and a corresponding class
  header at the supplied physical base;
* ordered copying preserves every fully copied initialized representation;
* successful remap receives the old and new extents including the 16-byte
  header, preserves the old header and initialized prefix until the
  separate class store, and either extends in place or moves and retires;
* successful release retires the backing and its live metadata;
* terminal refusal preserves the projected heap.

In particular, the region/slab/free-list implementation, page rounding,
Linux mapping and release semantics, and host error paths are not proved.
The refusal is a state at terminal `raw_fail`, not a recoverable error or
an unwinding guarantee. The model observes initialized eight-byte cells,
not arbitrary byte padding or the free-list contents of retired blocks.
It is sequential, and assumes no interference with the backing/metadata.

`NativeLaws` separately specifies pointer, length, capacity loads and
stores, moving the local representation, and an atomic total non-reentrant
child destructor with the observed identity. The full-push theorem requires
positive full capacity, a valid descriptor, exclusive permission (no live
loan), a pending input and representable growth. It does not cover initial
null allocation, arbitrary stride, other vector paths, or destructor code.

The quotation bridge and correspondence of the hand-written schedule to
actual velvalia/emitter/ISA execution remain trusted. The digests and exact
recognizers guard against drift but are not general parsers, checked-IR or
machine-code semantics. In particular no physical runtime epoch is added:
its validity is a ghost hypothesis, not enforcement of raw address safety.

## Falsifiers

| Source edit | Counterexample | Named rejected law |
|---|---|---|
| P7: keep through twice old size | old 32 bytes; request 64 | returned capacity |
| Transpose first two words after copy | `[20,22]` becomes `[22,20]` | ordered contents |
| Copy `old_size - 1` | 31 bytes of four eight-byte cells | initialized prefix length |
| Omit pooled `release(pointer)` | old header and block stay live after move | retirement |
| Write class before dedicated remap | class 17 to 18, followed by refusal | refusal preserves metadata |

The transposition is Pro's pair/order counterexample realized as an edit to
the actual allocator copy schedule, not his original caller function.
The early-header mutant passes the payload-only refusal projection and
fails the stronger physical law. The P7 full-push control cannot append
at the returned actual extent. Positive controls include pooled growth,
in-place and moving remap, refusal, address reuse, push, and cleanup.

The benign commutation `bytes <= old_size` to `old_size >= bytes` initially
fails recognition. A single normalization rule, its definitional equality
lemma, and the changed/new source certificate suffice; the allocator,
physical, descriptor, and cleanup proof bodies do not change.

No IR change is proposed by this result. Native semantics binding and
program-point provenance, plus another architecture, remain separate work.
