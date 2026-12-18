# Checked collection ordering and conservation

`std::collections::BinaryHeap<T>` is a source max-heap over `Vec<T>`.
`Vec<T>::sort_by_key<K: Ord, F: FnMut(&T) -> K>` shares the existing stable
bottom-up merge implementation with `sort`. Neither operation needs `T: Copy`
or `T: Clone`; key sorting does not need `T: Ord`.

Run the complete qualification with a freshly bootstrapped compiler:

```sh
VELVALIA_GATE_JOBS=4 bash tools/collection-ordering-test.sh target/velvalia
```

It is also the `collection-ordering` suite in `tools/check.sh`, shard 8.
Its log checks use the baseline `grep` utility so the native gate's minimal
image can run the same oracles.
The public cases in `tests/conformance/collection_ordering` run in both normal
and optimized conformance. The authored gap-census desired programs 06 and 30
are checked, built, executed, serialized, rechecked and interpreted unchanged.

## Implementation and trust

The heap exchanges two initialized vector slots using three `mem::replace`
calls and an owner already held outside the vector. The exchange returns that
same spare owner. Insertion holds the displaced parent until the new leaf is
appended; removal uses the removed root as the spare during sift-down. No
uninitialized slot, raw memory, payload clone or additional trusted operation
is involved. Push/pop compare logarithmic tree paths; vector growth retains
its existing amortized allocation cost.

The stable sort moves values through `Option<T>` slots. Every selected slot is
taken once, and the left run wins equality. There are logarithmically many
linear merge passes and O(n) auxiliary storage. Key calls are O(n log n);
their exact count is unspecified. The key function must provide a consistent
order. Heap ties are not stable. An inconsistent or mutating key can violate
ordering laws without changing the existing memory/ownership checks.

The producer has one narrow library-fallback entry so an existing authored
`sort_by_key` trait method retains its prior selection. The library is embedded
in the compiler as ordinary source. IR, checker, interpreter, backend and
runtime are unchanged. No new trusted semantic fact is assumed.

## Independently checked executable laws

Let `ids(S)` be the multiset of original, uniquely tagged payload identities.
These laws concern successful operations and normal exits, including early
return. Traps are terminal; unwinding and cleanup after traps are not claimed.

| Law | Checkable oracle |
| --- | --- |
| Heap push conservation | `ids(after) = ids(before) + {new}`; unchanged identities are observed in complete drains and a separate linear reference model. |
| Heap pop conservation | On `Some(x)`, `ids(before) = ids(after) + {x}`; on `None`, the heap is empty. Exact per-ID counts detect logical cloning and missing elements. |
| Heap order | Each parent is at least its children in the concrete storage; each pop equals the independent model's maximum. Equal keys need not preserve arrival order. |
| Sort permutation | Length is unchanged and each original ID appears exactly once, with its original key and affine payload. |
| Sort order and stability | An original element's destination rank is the number of strictly smaller keys plus earlier equal keys. This O(n²) reference oracle shares no merge mechanism. |
| Cleanup | No destructor event occurs during rearrangement. On clear, owning-vector transfer, partial drain and early return, every original ID has exactly one destruction event. |

Inputs include empty/singleton values, all-equal and repeated keys, ascending
and descending structure, odd sizes and merge boundaries through 257 elements,
a mutating key closure, owned String keys, and non-Copy String/Box/Drop payloads.
A separate `sort_cost` case runs on both velvalia engines and bounds key calls
by `2 * n * ceil(log2(n))`, rejecting a quadratic key-sort substitution on the
larger inputs. It qualifies this implementation. The shared Rust witness in
`sort_edges` retains only content, rank, stability and affine-payload laws: Rust
may use a different stable algorithm and the API leaves exact key-call counts
unspecified.
Returned heap views cannot survive mutation; non-ordered key types refuse.

### Observable heap destruction

Current ordinary `Ord` support cannot order a struct containing `Stdout`, which
our destructor observation needs. The focused harness appends
`heap_drop_extension.vva` and one export to an isolated copy of the library.
It invokes the exact production private comparator/transfer bodies with
`CollectionDropMark`. The production module and public API gain no test-only
entry or comparator-switching operation. Public Ord wrappers are separately
exercised by scalar, tuple, String and Box heaps.

The external drop oracle checks four phase frames and six distinct IDs once
per frame. It deliberately does not predict heap layout or equal-key drop
order. A payload dropped early is a failure even if its final total drop count
would still be one. The stable-sort Drop case additionally pins stable ID order.

## Mutants

Every mutation requires exactly one source anchor in a private library copy.
The unmutated implementation must pass first. The four admitted algorithm
mutants must check and build; both execution engines must reach an assertion
in an independent fixture, not fail in parsing or an implementation trap.

- Clone a logical root identity while deleting a different original owner.
- Drop the held insertion payload instead of restoring it to the vector.
- Invert the sift-down stop condition and violate heap order.
- Use strict key comparison on a merge tie and lose stability.

A separate attempted second move of the same affine spare must refuse during
checking. It is not counted as a runtime content-oracle kill. The premature-drop
variant also runs to normal completion under the observable-payload extension
and must fail the independent event framing/multiplicity oracle.

The harness records commands, exit codes and complete outputs in its printed
output directory. It also checks cold/warm frontend checkpoint identity and
fresh independent checking of the restored IR.

## What could become a language proof

The current checker enforces legal moves and loans. It does not prove these
multiset, permutation, heap-order or stability laws: all are finite executable
qualification here. A later checked content model could prove that exchange is
a transposition, that heap insertion/removal conserve the ownership multiset,
and that each merge preserves its input permutation and left-before-right tie
order. Composing those lemmas requires loop invariants and a total, consistent
comparator contract, then binding the theorem to the selected checked bodies.
This slice adds neither that model nor proof-backed provider admission.
