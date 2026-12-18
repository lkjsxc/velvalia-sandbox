# Client-owned Reader cursor law

A reader starts at position `p = 0` in an immutable input slice `B` of length `L`. The identity of `B` includes its backing storage, starting offset, extent and live shared loan. An offset provider stores `at = p`. A remaining-count provider stores `left = L - p` and recovers `p = L - left`. For both, the cursor word lies in `0..=L`. The constructor must establish this relation for every input, including a subslice of a larger allocation. Every public operation must preserve it.

The client supplies ordinary total model functions, selected by its unit manifest as in the counter experiment. For a valid position, the step below returns success, byte count and next position. The success payload is the interval `B[p..next]`. Failure returns `None`.

```rust
pub fn initial() -> usize { 0 }
pub fn step(len: usize, p: usize, n: usize, exact: bool) -> (bool, usize, usize) {
    let left = len - p;
    if n <= left { (true, n, p + n) }
    else if exact { (false, 0, p) }
    else { (true, left, len) }
}
```

Both request modes succeed with an empty interval for `n = 0`, including at EOF. An up-to request for four bytes with two left returns those two and reaches EOF. At EOF it succeeds with an empty interval. An exact request for four with two left fails and preserves both bytes for a subsequent read. Splitting the modes lets the client ask for a short success and also require an atomic fixed-width read.

The [offset and remaining-count fixtures](examples/import-law/reader/) model the exact one- and eight-byte reads used by [the IR decoder](../src/ir_binary.vva). The fixture provider uses a sealed product with private fields and inherent methods for representation access. The manifest binds the view read to the exact `Reader::take` instance. The other public operations forward through the checked provider. On success the two exact roles project the first byte and the unsigned little-endian word, respectively. For the word, byte `B[p+i]` supplies bits `8*i..8*i+7` for each `i` from 0 to 7. A client that also reaches the view read checks its exact and up-to modes. A second reader over the same `B` retains its own position `q` on every exit. The two receiver slots are disjoint, the selected call has exclusive access to the first, and its only shared storage is immutable input. Replay checks the entire selected call and cleanup closure for that frame.

## Replay and refusal

Bind the client's model and reachable import slots, the sealed provider, its private abstraction function, and every selected callee to the authenticated bodies used for publication. Select operation roots from the checked entry's conservative call closure across units. An unreached role can still execute inside a reached role and is replayed under that caller's guards. Symbolically replay model and implementation under `0 <= p <= L <= usize::MAX` and arbitrary `usize` requests. Split at the actual branch guards. Prove every subtraction, addition, index and slice bound before applying it. Carry the input's origin and absolute offset through every view. Compare origin and both endpoints even for an empty returned view. A loaded byte denotes the immutable input at its proven index. Compare the eight load and shift positions for a fixed word by replaying all eight iterations. This covers all input contents, lengths, cursor positions and requests. Reject any unproved path, extra trap, wrong exit, frame violation or unknown instruction at the law boundary.

An exact eight-byte request with seven bytes left detects a provider that consumes before returning failure. An exact eight-byte request with eight left detects one that always reports short, and an up-to request with enough bytes detects a provider that always returns too few. Run each replacement cold and fully warm against the same client and publication path. Check refusal and compare the previously published executable byte for byte after each attempt.

## Implemented replay fragment

The replay's three unsigned variables represent the original physical cursor
word `x`, the remainder `y` of the length, and the request `n`. The base
domain is `x,y,n >= 0`, `x+y <= usize::MAX`, and `n <= usize::MAX`.
The private abstraction must normalize to one global projection, either
`x` or `y`. Each projection is a bijection on positions at a fixed length.
For an affine bound, the replayer minimizes over the base domain and can
subtract one proven branch guard before minimizing. Signed coefficients and
two-word constants are bounded before retention. A proof outside this fragment
refuses conservatively.

- Checked word operations are addition, subtraction, concrete multiplication,
  and ordered comparisons. Word equality reduces to the converse weak
  inequality when the path already proves one ordering. Branch guards
  partition integer inputs using a bound and its strict complement. Boolean
  negation exchanges those guards, including in a lowered `while` condition.
  Control targets come from the interpreter's ordinary structured control map.
- Products and tagged `Option` values preserve their selected fields. Local
  moves, copies and destruction rely on checked liveness and on the replay's
  type and cleanup restrictions. The fragment excludes custom destruction and
  imported or indirect calls. It accepts local calls with no authored runtime
  predicates.
- The external receiver loan permits assignments only to its cursor field.
  The sole shared input loan carries its start and end through every reborrow.
  A subrange needs ordered bounds within the originating view, and a byte
  load needs an index strictly before its end. Input identity is symbolic,
  relative to the arbitrary supplied slice, including slices within a larger
  allocation. The second receiver and storage outside the supplied slice
  remain inaccessible.
- A loaded byte denotes one symbolic input octet. Its widening cast puts it
  in the low lane. Whole-octet shifts move lanes and bitwise OR combines
  disjoint or equal lanes. The result check compares every output lane.
  Equality with a literal at the original cursor splits the set of possible
  values at that one address. The client and provider share the partition,
  including byte 255. Every load still needs a proved bound.
- The client model selects the expected exit and next position for every
  path. The replayer checks the constructor, receiver domain on return,
  shared-view endpoints, and the byte or fixed-word projection for each
  successful observation. Every reachable trap refuses.

Replay allows 2,048 instruction visits shared across a root call and its
paths, up to eight call frames and 512 locals per function. It validates
plain types to depth five. The fixture's fixed-width loop runs eight
iterations under those bounds.

## Production decoder

The [staged compiler unit manifest](../examples/compiler_check_units/cursor_units.vva)
selects the actual binary IR decoder through the checked call from
`cursor_probe::main` to `ir_binary::read`. The constructor establishes offset
zero over the supplied slice. Each method starts with an arbitrary valid
offset and is paired with an ordinary [client model](../examples/compiler_check_units/cursor_probe.vva).
Replay compares the optional payload and next offset independently on each
joint exit. Construction, byte, fixed and boolean are four separate roots.
The constructor and methods must be members of the same checked nominal
seal. The boolean body also calls the production byte method during replay.

| Operation | Condition | Result | Next offset |
| --- | --- | --- | --- |
| Byte | EOF | `None` | `p` |
| Byte | One or more bytes left | `Some(B[p])` | `p + 1` |
| Fixed | Fewer than eight bytes left | `None` | `p` |
| Fixed | Eight or more bytes left | `Some` of the little-endian word | `p + 8` |
| Boolean | EOF | `None` | `p` |
| Boolean | Byte 0 or 1 | `Some(false)` or `Some(true)` | `p + 1` |
| Boolean | Byte 2–255 | `None` | `p + 1` |
| Exact slice | Request `n > L - p` | `None` | `p` |
| Exact slice | Request `n <= L - p` | `Some(B[p..p + n])` | `p + n` |

The [exact-slice manifest](../examples/compiler_check_units/cursor_slice_units.vva)
adds an arbitrary request word and selects `Reader::take` through the
decoder's length-prefixed byte-copy path. Construction and the two slice
branches are three symbolic exits. Replay accepts empty requests including
at EOF, and compares both endpoints within the original input loan.

These method laws assume the x86-64 64-bit representation, the checked
lifetime and an exclusive receiver. The input and other receivers retain
their own storage and lifetime. The larger decoder supplies the checked call
roots. The full decoder and decoded program validity require separate proofs.

Run `sh tools/production-reader-law-test.sh target/velvalia` for three paired
measurements, native and interpreter controls, and the cold/warm refusals.
The exact-slice replay refuses a changed start endpoint on both cache paths.
Each refusal must preserve the last accepted executable byte for byte.

## Reproduction and cost

Run `sh tools/reader-law-test.sh target/velvalia`. The suite builds the two
implementations through the same unit manifest, compares their native and
whole-interpreter observations, and checks that an encoding replacement
reuses the authenticated client. The offset provider reads its exact view with
a `while` loop. A byte-and-word client compares four symbolic read exits and
also exercises a byte call through an authenticated adapter unit. The suite
checks the refusal codes and compares the previous executable byte for byte
after each refused publication.

The Reader law uses existing checked IR and shares authenticated body selection
and the structured control map. Each provider has a one-line private abstraction
and uses ordinary source without separate proof annotations. The client's source
model has seven nonblank lines.

The offset and remaining-count constructors both query the input length,
keeping their checked intrinsic surface the same. Their source coordinates
also match at the exported declarations. Swapping the provider rechecks its
five bodies and reuses the client with zero checked bodies.

The original measurement used one compiler built directly from the stored seed
and one client for three pairs per provider. Both providers used a `for` loop
in that measurement. Each empty store checked two units and emitted two
objects. Each paired warm build reused both units and emitted zero objects.
The replay compared eight symbolic exits per build.

| Provider | Empty-store replay (ms) | Median (ms) | Warm replay (ms) | Median (ms) |
| --- | --- | ---: | --- | ---: |
| Offset | 2.628, 4.318, 2.653 | 2.653 | 4.148, 4.283, 2.350 | 4.148 |
| Remaining count | 2.736, 2.816, 4.225 | 2.816 | 4.467, 4.283, 2.957 | 4.283 |
