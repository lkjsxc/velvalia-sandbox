# Ordered native preparation

The comparison fixes the inputs at `e597fad99463f97bd5ae608f779e407e62e41b36`.
A is that compiler, byte-identical to its stored seed. B changes native
preparation only. The production binaries have no visit or trace probes.
The [ledger decision](../docs/optimization-ledger.md#compiler-and-tooling-costs)
concerns construction work. A matched executable has identical instructions
and data regardless of which compiler produced it.

## What determines the next body

[Preparation](../src/native/preparation.vva) makes one feature pass over the
program's types and instructions, including unused declarations. It remembers
which bodies contain `ImageRef` for the cache. The census allocates no labels.
A Unix request enables storage helpers on both routes. Unit flags include
storage in that case, while a direct profile lists storage symbols only for
explicit storage use. The runtime tail has its own image-data pass. Layout,
messages, cache identity, emission and assembly retain their separate work.

Let there be F functions and T types. A scan position is the pair of a wave
and a slot. Function i has slot i and drop glue t has slot F + t. After
emitting slot s, the cursor is s + 1. A new slot before the cursor first
becomes eligible next wave. Other slots are eligible this wave. Complementing
both fields makes the existing [library max-heap](../library/binary_heap.vva)
return the earliest pair.
Both bits, required and emitted, survive a visit. The emitter sees its own
slot already emitted. Duplicate requests, including recursion, add no work
item. A later request cannot move a queued slot ahead of its first eligible
position. Each active wave emits at least one new body. The wave, slot and
cursor additions are checked and bounded by F + T. The existing type and
function vectors already need more than one byte per slot.

At each body boundary the old and new emitters have the same labels, bytes
and requests. The heap minimum is the next old visit after skipping empty
positions. The same emission then discovers the same next requests. Empty
demand replaces the final no-progress sweep. A global sort of the reachable
set would change labels and offsets. Cache hits publish dependencies only
after copy validation and successful fragment append, including relative
witness entries. VVACODE4, unit records and the native stack contract remain
unchanged.

| Route | Seed and traversal |
| --- | --- |
| Direct program | Queue the entry. Drain functions and drops. |
| Runtime model | Queue all functions in order. Drain functions and drops. |
| Unit object | Emit every local body in order, including unreferenced private bodies. Imports stay external. Drain drops. |
| Unit runtime support | Start with all functions required. Emit the fixed list, then drain drops. |
| Direct runtime tail | Start with all functions required. Emit the fixed list. Drop requests are passive. |
| UEFI | Retain the firmware admission pass's reachable list and order. All requests are passive. |

For I instructions, E notifications and V scheduled bodies, the census
costs O(F + T + I). Notification tests cost O(E). Scheduling costs O(V log V)
in the worst case, with O(F + T) auxiliary space. One pending body needs no
heap comparisons. Fixed lists retain their own traversal cost. These bounds
exclude work inside the emitters, including lookup of a custom destructor.

## Controls

The [private differential test](../tools/native-preparation-test.sh) mounts
[focused inputs](../tests/native-preparation/) in private copies. One producer
builds both observers. They record each emission's wave, kind, numeric index
and starting byte offset. Each trace line has four decimal integers separated
by spaces. Kinds 0, 1 and 2 identify a function, drop glue and runtime
support function. Separate comparisons cover final bytes, accepted
fragment IDs, authenticated cold records and function sizes. The script
compares each route with its own baseline. Direct and unit layouts differ.

The independent scheduler oracle exhausts all 65,536 directed graphs on two
functions and two drops from both entry points. A hand-authored trace rejects
wrong waves on backward calls, drop-to-call edges and backward drops, duplicate
scheduling and a globally sorted closure. The fixture also exercises each
feature trigger, grant overlay, import and fixed-list policy.

The [checked source](../tests/native-preparation/graph.vva) contains an owned
dynamic witness, nested destructors, two calls to F0, an image reference and
an unreachable Unix connection. Its pre-tail trace is

~~~text
wave 0   F2 F3 F7 D21 D29
wave 1   F0 F1 F6 D20
wave 2   F5
~~~

In both ordinary and profiled builds warm records restore F2, F3, F7, F0,
F6 and F5. Editing only F3 removes it from that list. F1 contains image data
and always emits fresh. Warm and mixed hits publish five function references
and two drop references. The six records are sealed, loaded into a new private
domain with the same test inputs and checked against the other producer's
records. On this graph 240 slot probes become ten pops, 350 type predicates
become 50 visits, 2,239 instruction predicates become 154 visits and 44 extra
cache eligibility predicates disappear. All three waves and the 18-function
runtime tail match. Separate rejected-copy and failed-append controls leave
the injected, unreachable dependency unselected. Omitting a single accepted
reference on a two-body graph gives `E_EMIT` at line 7, column 3 for an
unbound x86-64 label.

The [CLI checks](../tests/native-preparation/cli.sh) compare source and
serialized velvalia IR, with one common profile
path, across no-store, cold, warm and mixed builds. Only complete-image
records are removed from the private store between fragment trials. Both
engines return 42 and agree on the destructor trap. Explicit storage and an
unused Environment have positive profile-symbol controls. An unused Image
without an image reference still permits both bodies to restore. Scalar and
recursive UEFI inputs compare both source and serialized builds. Cloning
an additional unreachable body in each checked firmware graph leaves the
two emitted bodies and PE bytes unchanged.

The [three-function case](../tests/native-preparation/three-way.vva) has
F1 call F0 before F2. UEFI emits F0, F1, F2 in admitted index order.
Direct emission starts with F1 and F2, then reaches F0 in the next wave.
FIFO would put F0 before F2. The two direct traces agree even after
restoring all three bodies and both call references. The observed ELF
and PE each match the corresponding source and serialized builds.

Across 46 focused traces the observers match at all 28,069 events.
The 149 identical files include 12 sealed records, three encoded unit
objects and a linked executable returning 42. The graph unit emits F0–F9
before D21, D29, D36 and D43, then D20 and D42 in the second wave.
The two-object link leaves the consumer import external. Five vector
support images match the respective two streaming modes (memory and disk
tables), including ordered bytes, symbols and runtime-body traces.

## Measurements

### Visits and byte identities

[Visit records](compiler-native-preparation.visits.tsv) count the old
short-circuit predicates at the point of evaluation. The two old slot counts
include the final empty sweep. Request and queue counts cover the scheduled
program, including entry seeds, duplicate requests and restored references.
The event count also includes the runtime tail. The queue peak is observed directly.
Capacity follows from that peak and the native [vector growth
rule](../src/native/intrinsics.vva) of four slots then doubling. The heap
retains its allocation across pops. The image columns include the separate
runtime scan, while the cache column counts only the old per-body bypass test.

The controls span 64, 256, 1,024 and 4,096 nodes per shape. At 4,096
the alternating case constructs 4,097 functions and 4,096 nontrivial drops.
Descending demand and alternating demand keep only a single pending body.
Fan-out requests all other functions in descending order before the next
pop, so it exercises the heap's worst insertion order.

| Input | Active waves | Old slot tests | Queue pops | Comparisons | Peak pending |
| --- | ---: | ---: | ---: | ---: | ---: |
| Ascending | 1 | 8,206 | 4,096 | 0 | 1 |
| Descending | 4,096 | 16,809,991 | 4,096 | 0 | 1 |
| Fan-out | 1 | 8,206 | 4,096 | 116,745 | 4,095 |
| Sparse | 2 | 12,309 | 2 | 0 | 1 |
| Alternating | 4,097 | 50,389,008 | 8,193 | 0 | 1 |
| HTTP | 5 | 1,854 | 33 | 170 | 24 |
| String-map | 2 | 447 | 31 | 165 | 16 |
| Frozen compiler | 11 | 605,580 | 32,156 | 694,094 | 4,111 |

The frozen compiler produces 28,930 function bodies, 3,226 drop bodies and
18 runtime functions. The matched 32,174-event trace binds the numeric
indices to emission offsets and the 45,217,296-byte ELF matches A.
The scheduler receives 275,351 notifications. Its comparison count exceeds
the old slot count on this workload. The larger change is in helper
selection, where 31,323,397 instruction predicates become 2,436,636
visits and 146,804 type predicates become 20,972 visits. The absent
image reference also saves a 2,436,636-instruction data scan.

On this x86-64 target the [native layout](../src/native/layout.vva)
uses one byte per boolean or `u8`, and 16 bytes per pair of indices.
The direct route replaces 2F + 2T bytes of logical flags with 2F + T,
including the per-body image flags, plus the heap. The compiler's peak
of 4,111 pairs occupies 65,776 bytes of elements in 8,192 slots
(131,072 bytes). At 4,096 nodes, the ascending chain retains four slots
(64 bytes) and fan-out retains 4,096 slots (65,536 bytes). This accounts
for queue storage separately from vector headers, allocator overhead,
transient growth and process RSS.

### Complete construction

[Production runs](compiler-native-preparation.tsv) include one warmup per
producer and six serial pairs in AB, BA order for each input. The two
shorter application builds and the five graphs have a second series
of 18 pairs with new warmups. This follow-up was decided after observing
the initial timing spread, including variation on identical executables.
Both series are retained. Each B row includes the paired B/A ratios.
All builds use `--no-store --stats`. The frozen source inputs use inline limit 64, entry
`main`, the implicit World grant, the explicit library and runtime from
the parent and default assertions. Graphs are checked serialized input with
inline limit zero and no grants. The descending and sparse graphs start at
F4095 and the others at F0. Their runtime is the producers' identical
embedded runtime.

The host was an AMD Ryzen 9 9955HX with 16 cores, Linux 7.3.8-arch1-1
x86-64, 63,421,728 KiB of RAM and the powersave governor. Each series
reserved one CPU and its SMT sibling. The six-pair source series ran on CPU
10, the six-pair graphs and application repeat on 12, and the graph repeat
on 13. Other jobs, including separate series on other cores, shared the
host. One-minute load averages at command boundaries ranged from 14.88 to 30.37.

The first two times are medians of the two producers' `total_ms`. The
next four columns describe the within-pair ratios of that metric. The last
three are median paired ratios of `emit_ms`, user plus system CPU time and
maximum resident set size. Ratios below one favor B. The median interval uses
the extreme ratios at n = 6 and ranks 5 and 14 at n = 18. These intervals
would have about 97% coverage for independent, identically distributed
continuous ratios. Host load and alternating order can correlate pairs.

| Input | Pairs | A/B median total ms | B/A median | Mean | Range | Median interval | Emit | CPU | RSS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Compiler | 6 | 237,933.3/225,667.7 | 0.970 | 0.954 | 0.831–1.005 | 0.831–1.005 | 0.764 | 0.966 | 0.998 |
| HTTP | 6 | 1,679.5/1,640.7 | 0.948 | 0.958 | 0.880–1.075 | 0.880–1.075 | 0.787 | 0.962 | 0.992 |
| HTTP | 18 | 1,774.4/1,584.6 | 0.923 | 0.927 | 0.760–1.125 | 0.866–0.975 | 0.780 | 0.909 | 1.002 |
| String-map | 6 | 1,587.8/1,517.4 | 0.955 | 0.973 | 0.879–1.151 | 0.879–1.151 | 1.094 | 0.965 | 1.012 |
| String-map | 18 | 1,486.3/1,565.5 | 1.052 | 1.064 | 0.923–1.249 | 0.991–1.124 | 0.928 | 1.056 | 1.006 |
| Ascending | 6 | 115.1/114.9 | 0.957 | 0.969 | 0.925–1.015 | 0.925–1.015 | 0.905 | 1.000 | 1.001 |
| Ascending | 18 | 108.5/107.8 | 0.971 | 1.000 | 0.795–1.390 | 0.942–1.000 | 0.875 | 0.955 | 1.001 |
| Descending | 6 | 199.8/112.3 | 0.573 | 0.592 | 0.455–0.757 | 0.455–0.757 | 0.298 | 0.632 | 1.001 |
| Descending | 18 | 144.0/109.7 | 0.767 | 0.811 | 0.585–1.511 | 0.747–0.811 | 0.388 | 0.769 | 1.001 |
| Fan-out | 6 | 163.5/157.1 | 1.009 | 1.001 | 0.636–1.418 | 0.636–1.418 | 1.070 | 1.074 | 1.001 |
| Fan-out | 18 | 194.5/186.8 | 0.967 | 0.976 | 0.672–1.210 | 0.908–1.056 | 1.077 | 0.976 | 1.001 |
| Sparse | 6 | 89.3/86.3 | 0.974 | 0.980 | 0.916–1.048 | 0.916–1.048 | 0.449 | 0.938 | 1.001 |
| Sparse | 18 | 83.8/80.8 | 0.959 | 0.966 | 0.774–1.389 | 0.925–0.984 | 0.439 | 1.000 | 1.001 |
| Alternating | 6 | 435.1/357.7 | 0.794 | 0.794 | 0.637–0.987 | 0.637–0.987 | 0.518 | 0.772 | 1.025 |
| Alternating | 18 | 408.1/323.5 | 0.787 | 0.786 | 0.502–0.974 | 0.754–0.838 | 0.511 | 0.777 | 1.006 |

On the frozen compiler, native preparation and emission fell in every
pair. The stage medians were 3.643 and 2.819 s and the paired ratio
ranged from 0.697 to 0.841. This stage accounted for only 1.5% of A's
mean total. Median complete-command wall times were 238.065 and 225.790 s.
Their median paired ratio was 0.970, ranging from 0.831 to 1.005. Median
peak RSS was 2,565,356 and 2,562,486 KiB. Pair five had the largest total
difference of 43.2 s, with 23.6 s of that difference in checking bodies.
These data support a reduction in emission work. They leave the size of
any overall speedup uncertain.

The String-map total moved in opposite directions across series. In its
repeat, the mean increase was 89.9 ms. Type checking grew by 52.0 ms,
loading and parsing by 16.9 ms and building IR by 10.0 ms, while emission
fell by 0.4 ms. The median paired runtime ratio of the identical String-map
ELFs was 1.040 with a range of 0.778–1.408. The HTTP repeat's 134.8 ms
mean saving included just 2.8 ms of emission. These measurements cannot
attribute either application total to native preparation.

The repeated descending and alternating cases had lower median totals and
lower emission time in every pair. Ascending demand never compares heap
keys but still pushes and pops each function. Its repeat had a mean total
ratio of 1.000. Wide fan-out's median emission ratios of 1.070 and 1.077
show the cost of a broad queue, with variation in both directions.

Keep the change for the bounded discovery work and exact outputs. This
accepts the fan-out cost, some additional memory and the possibility of a
String-map slowdown. Recheck application totals on the integration build
before making a general compile-time claim.

The visit probes' layout and census clocks are nested within preparation.
A dash means that timer was disabled. Probe work, including comparison
counting, is excluded from the production runs. In those runs `emit_ms` and
`assemble_ms` are compiler stages. GNU time records the complete process.
Run columns cover executing the produced HTTP and String-map images on the
default inputs, generating String-map IR with the produced compiler, or
the full `run --engine native` command on a graph. Each graph returns 42.
The two [application oracles](README.md) also run on the small inputs.
All compared images and observable output streams match. The compiler's
114,947-byte output equals the original checked String-map IR.

## Reproduction

On x86-64 Linux, use a checkout containing the pinned parent and a fresh
output directory. These commands take the baseline from that commit and
build B from the current source. Every comparison uses the same source paths,
runtime and library inputs within a pair.

~~~bash
set -euo pipefail
umask 077
d="$PWD/target/preparation"
mkdir -p target
mkdir "$d"
git show e597fad99463f97bd5ae608f779e407e62e41b36:seed/velvalia.gz | gzip -dc > "$d/A"
chmod +x "$d/A"
"$d/A" build src/main.vva --runtime-source library/runtime.vva --inline-limit 64 --no-store -o "$d/B"
bash tools/native-preparation-test.sh "$d/B" "$d/A" "$d/traces"
bash bench/compiler-native-preparation.sh "$d/B" "$d/A" "$d/representative"
bash bench/compiler-native-preparation.sh "$d/B" "$d/A" "$d/graphs" "$d/traces/A"
bash bench/compiler-native-preparation.sh "$d/B" "$d/A" "$d/repeat" --repeat
bash bench/compiler-native-preparation.sh "$d/B" "$d/A" "$d/graph-repeat" --repeat "$d/traces/A"
bash tests/native-preparation/workloads.sh "$d/representative" "$d/traces"
cmp "$d/A" "$d/representative/compiler.image"
cmp "$d/representative/compiler.stdout" "$d/traces/workloads/map/A.original"
python3 -I bench/compiler-native-preparation.py "$d/representative" "$d/graphs" "$d/repeat" "$d/graph-repeat" > "$d/runs.tsv"
~~~

Run each timing command on a reserved CPU. Omitting the last
argument to the differential test discards its private captures. The fixture
uses a separate random store key, which is discarded even when captures
are retained.

The [workload check](../tests/native-preparation/workloads.sh) runs outside
the timed pairs. It compares original IR, embedded runtime IR, selected IR
and profiled image at a common output path. Each observer then reads and
rechecks that selection and emits a plain ELF. The ELF must equal the
corresponding timed build.
This check matters on the compiler input, where the inline attempt falls
back to the original checked program. The same [selection
code](../src/check/driver.vva) runs before the build command chooses whether
to profile. The emitted program is serialized with `--profile-ir`.
HTTP and String-map both use a rewritten program. The workload check
requires all three selection outcomes and adds their visit counts to
`$d/traces/visits.tsv`.

| Selected velvalia IR | Bytes | SHA-256 |
| --- | ---: | --- |
| Compiler | 84,194,726 | `7a496fca7e82621cb07c4c52625d29e81f1f4c1b8a5a0e8539d24a1cea690e47` |
| HTTP | 515,706 | `55762c6186c141f640ad80baf64918a4cb7539bdb89ee275171b40c8575c35f6` |
| String-map | 199,434 | `0c8894a71db7859fd2ec5f7ff547f83680fc562e6f2a64159480a50ef28b9905` |

The [timing exporter](compiler-native-preparation.py) writes one row per run
and prints per-pair ratios and summaries on standard error. The source
inputs are `src/main.vva`, `http/main.vva` (the frozen HTTP benchmark
beside its modules) and `bench/string_map.vva`, all relative to the private
source tree. The [benchmark script](compiler-native-preparation.sh)
records command arguments, status, streams, affinity and load
under the chosen result directory.

## Qualification

The shared frame-guard change is `d3b8c14f`. Both producers use the
same library tree `b4bd85185326b453816a2bcb26e53eeb4eead712`.

| Producer | Git tree of `src` | Executable bytes | SHA-256 |
| --- | --- | ---: | --- |
| A | `fa24af5059e50fca243698e1bbcf97cef21153ef` | 45,217,296 | `577394606fc9cbf2766b54e943fb42c6838f6f58654cb77d6c55da4776d57fef` |
| B | `55340e58cc46a576770cc257dd72d8fbffc665a5` | 45,180,474 | `b40fc74669586e2692f386fdeb453b79804a4a3b25551718786d13bab82135eb` |

The seed rebuilt A from the pinned parent in 328.54 s (2,561,032 KiB peak)
and B from the changed source in 312.32 s (2,571,176 KiB). These verify
two different sources. Separate stored-seed bootstrap, both handoff
generations and the handoff baseline rebuild reproduced B exactly.

The inventory review covers the five affected native modules and one
changed context line. The demand notification still precedes the same
call instruction. The native stack inventory and its negative controls,
debug stack test, resource, profile, optimizer, native unit and source unit
checks passed. The checked-unit suite rejected 3,319 mutants. The firmware
check covers generated bytes. QEMU and OVMF were unavailable.

The stock optional Rust bridge at the parent fails with E0583 on the
`join_evidence` submodule. A separate private copy of
[the bridge](../witness/build.rs) supplied the explicit Rust path
`structure/join_evidence.rs` under the adapter for `structure.vva`.
That file matches the separately maintained fix at `f7e726ba` byte for byte.
The Rust 1.97 release build reproduced B and the plain and profiled graph
images. The stored-seed and handoff checks use the unmodified repository.

The [handoff check](../tools/handoff-check.sh) passed all 44 suites in
8,044.774 s with two workers. For local reproduction in the same checkout,
keep `target/velvalia` idle during bootstrap and keep the private candidates
at `$d/A` and `$d/B` from above.

~~~bash
export XDG_STATE_HOME="$d/state"
unset VELVALIA_STORE_KEY
sh tools/check-independence.sh
sh tools/check-roots.sh
sh tools/harness-closure.sh
sh tools/native-stack-pin.sh
VELVALIA_STORE="$d/bootstrap-store" sh tools/bootstrap.sh
cmp "$d/B" target/velvalia
bash tools/native-stack-test.sh "$d/B" --debug
bash tools/resource-test.sh "$d/B"
sh tools/profile-test.sh "$d/B"
bash tools/optimizer-test.sh "$d/B"
VELVALIA_COMPILER="$d/B" bash tools/unit-native.sh
VELVALIA_BINARY="$d/B" bash tools/unit-source-test.sh
VELVALIA_BINARY="$d/B" sh tools/check-units.sh
VELVALIA_GATE_JOBS=2 bash tools/handoff-check.sh "$d/B" "$d/A"
~~~

The full integration gate, seed publication and hosted check belong to
the landing commit.
