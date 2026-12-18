# Native benchmarks

The [source-shape scale ladder](scale.md) measures the compiler and deterministic
10k/100k/1M/10M-line programs, edited builds and explicit resource refusals.
The [fixed-byte hash attribution](hash.md) isolates exact producer identity costs
and compares optimization levels, explicit inlining removal and native profiles.
The [fixed-source compiler attribution](compiler_attribution.md) repeats the
original compiler workload across optimization and inlining settings.
The [final compiler questions and slices](compiler-query-final.md) record the
forty bounded replies, exact producer cost and the still-unmet 100 ms target.

Run from the checkout after bootstrap:

```sh
sh bench/run.sh
```

The first row measures the complete compiler rebuilding itself. This is the
representative workload: small scalar kernels do not predict compiler speed.
The runner then builds each source and checks a small input before measuring its
default input. Every route must produce identical stdout bytes, empty stderr and
status zero. Timing is sequential and observational; no time is an acceptance limit.

| Program | Default workload | Observable result |
| --- | --- | --- |
| src/main.vva | Complete self-build with explicit current library/runtime | Compiler artifact |
| aggregate64.vva | 10 million 64-byte records passed/returned through three call levels | All eight fields in recurrence checksum |
| vector64.vva | 1 million inline 64-byte records, then 10 million reads | All eight fields in sum |
| aggregate.vva | 20 million calls taking/returning a two-word Copy struct | Recurrence checksum |
| scalar.vva | 200 million multiply/add/xor iterations | Final word |
| scalar_add.vva | 200 million add/xor/mask iterations | Final word |
| buffers.vva | 200,000 fresh Vec<i64> buffers of 1,000 elements | Indexed checksum |
| vector.vva | 5 million Vec<i64> pushes, then 100 million reads | Sum |
| http_parse.vva | 200,000 changing HTTP/1.1 requests through the consumer parser | Header boundary, path byte/length, method, body length and persistence checksum |
| string_map.vva | 4,096 owned qualified String keys; 500,000 lookups with replacement/removal/reinsertion | Lookup and final ordered traversal checksum |

Counts and seeds are runtime arguments. Call-chain functions use inline(never),
which rustc honors. velvalia IR has no source inline hints: use --inline-limit 0
for retained-call ABI comparisons; an enabled pass may remove those calls. Choose
thresholds using the compiler and the HTTP/String-map rows, which carry no hints.
Vector timings include construction. Buffer reuse and large vector remapping remain separate
workloads. Reports include elapsed/user/kernel time, peak RSS and executable size;
transient results and images stay beneath target/bench/. Each timing includes the
1/5/15-minute load averages read immediately before that run on the shared host.

The HTTP row stages the current `library/http_protocol.vva` beside its native
source; the Rust wrapper imports that same example file. There is no duplicate
parser implementation. A path digit changes on every iteration, and the row also
checks HEAD, URL decoding, query stripping, connection close and missing Host
before its workload. It performs no socket or filesystem work.

The String-map row owns qualified names with shared module prefixes. Every
iteration looks up a key; one in eight replaces its value with a fresh owned key,
and one in eight removes and reinserts the entry. Construction and final ordered
traversal are included. Its small check independently verifies replacement,
lookup misses, removal, reinsertion and key order. Native uses the source library's
AVL arena and Rust uses `std::collections::BTreeMap`; this is an ordinary
String-map workload comparison, so its ratio includes collection implementation
costs as well as emitted-code costs. Neither new row applies inline hints.

Optional comparisons:

```sh
sh bench/run.sh --witness0 target/witness0/release/velvalia --witness target/witness/release/velvalia --rust
sh bench/run.sh --compiler target/velvalia --previous target/previous-velvalia
```

--inline-limit N selects the rechecked inliner threshold for the native compiler
and same-source compiler witnesses; zero disables it. Previous compiler routes
retain their own policy. Use a compiler artifact built at each candidate threshold
when measuring that threshold's self-build, so the producer code and output policy
are both represented. The runtime workload outputs still agree across every route.
The default is zero: the measured candidate-checking cost currently outweighs the
cold self-build speedup. For an explicit optimization comparison, add
`--inline-limit 16` to both compiler construction and this runner. The gate also
executes the full conformance and generated corpora at threshold 64 against the
original interpreter, regardless of the default.

--witness names the optimized Rust-built compiler of the same sources.
--witness0 adds an unoptimized Rust-built compiler. All self-build routes explicitly
disable the store, and both witness outputs must match native compiler bytes.
Either witness option also enables rustc optimization levels 0 and 3 for the small
workloads. --rust enables those two workload routes alone.
They use one codegen unit, the optional witness host adapter and checked arithmetic
with aborting panics. --previous names an earlier native compiler which can build these sources;
its compiler artifact may differ when emission changed. Default execution needs
neither Rust nor Node. GNU time, sh and ordinary file utilities provide measurement orchestration.

## Compiler triple and operation profiles

Build both witnesses with one compilation job and one codegen unit, changing only
the optimization level and output directory:

```sh
CARGO_BUILD_JOBS=1 CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1 \
    CARGO_TARGET_DIR="$PWD/target/witness0" CARGO_PROFILE_RELEASE_OPT_LEVEL=0 \
    cargo build --manifest-path witness/Cargo.toml --release --quiet
CARGO_BUILD_JOBS=1 CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1 \
    CARGO_TARGET_DIR="$PWD/target/witness" CARGO_PROFILE_RELEASE_OPT_LEVEL=3 \
    cargo build --manifest-path witness/Cargo.toml --release --quiet
```

Use the same source snapshot for native, witness0 and witness3. The triple measures
execution of compiler code; warm image reuse is measured separately below.

A profiled compiler can attribute its own build by function and emitted-code kind:

```sh
target/velvalia build src/main.vva --library-dir library \
    --runtime-source library/runtime.vva --profile --no-store -o target/bench/compiler-profile
rm -f target/bench/compiler-profile.samples.*
target/bench/compiler-profile build src/main.vva --library-dir library \
    --runtime-source library/runtime.vva --no-store -o target/bench/profile-output
target/velvalia profile target/bench/compiler-profile.samples.*
```

The report has at most 37 lines: seven self functions, seven inclusive functions,
and sixteen exclusive operation categories. Every interrupted instruction belongs
to one category. Copy, checks, allocator and runtime regions own their internal
instructions. Outside them, argument/result setup, prologue/epilogue, return and
machine-call instructions are separate. Register-to-register moves, immediate
constants and LEA/address formation are separate from arithmetic/comparison and
conversion. Frame and other memory traffic, branches and unknown instructions
remain visible. LEA is an exact emitted category; integer ADD used for pointer
arithmetic is still arithmetic. Real frame chains supply inclusive counts.
Instrumentation and maps are opt-in, and cached fragments preserve their ranges.

## Checked-work reuse

Measure reuse with the current compiler or an explicit executable:

```sh
sh bench/reuse.sh
sh bench/reuse.sh --compiler target/velvalia
```

The script copies `src/` and `library/` into a private snapshot beneath
`target/reuse-bench.*`. Every build uses that snapshot as its source Directory
and names its library and runtime explicitly. Preparation happens before timing;
the working tree is never edited. Five builds run sequentially:

| Row | Inputs and store |
| --- | --- |
| `no-store` | Original snapshot, reuse disabled |
| `cold` | Original snapshot, initially empty store |
| `warm` | Original snapshot, store populated by the cold build |
| `checker-edit` | One checker function body changed, populated store |
| `checker-edit-no-store` | The same changed snapshot, reuse disabled |

The edit changes the first diagnostic column in `check::error` from 1 to 2
without changing source line numbers. The warm row can reuse the complete image;
the edited row measures rebuilding after one body changes, with the compiler's
`--stats` counters showing reused checker verdicts and native fragments.
Both unchanged cached images must match the original no-store image byte for
byte. The changed cached image must match its changed no-store control and
differ from the original image.

Each row reports elapsed seconds, peak RSS in KiB, store bytes including directory
metadata, and the 1-, 5- and 15-minute load averages before and after the build.
Cold overhead is `100 * (cold elapsed / no-store elapsed - 1)` percent. Cold
means an empty velvalia store; filesystem caches remain in their ordinary state.
Compare timings together with their loads on a shared host.

A fresh private 32-byte key is created through `tools/store-key.sh`, outside
the snapshot source/library grants and the store. The snapshot, key, store,
images and logs are removed on exit. Measurements are printed to stdout; the
script keeps no measurement ledger.

The phase report separates reading/parsing, resolution, definition inference,
concrete construction, identity/hash work, body checking, instruction emission,
relocation/ELF assembly and output publication. Store I/O includes authentication;
front checkpoint decoding/encoding is explicit, and other work remains visible.
Use the wall clock and load alongside these phase totals, including on unchanged
builds; the producer digest is never inferred from an executable filename.

Stable-topology edits to free nongeneric bodies can reuse authenticated front-end
checkpoints. Declarations, source/arena spans, source type spellings, expanded string/byte literals and external
includes, deterministic type/function catalogs and ordered IR storage/call
skeletons must agree. Changed bodies use fresh ordinary inference and construction;
the independent IR checker still admits the result. Changes to source length,
control/storage/call structure, string/byte literals, generic bodies or closure shape fall back to the
ordinary pipeline. A successful checkpoint advances, so later eligible edits
compare with the latest build. This is an optimization condition, not a source
admission limit. Compact binary IR retains exact representation tags; it never
constructs a checked program by itself.

A graph pack stores the current requested body proofs or relocatable fragments
under one authenticated root instead of one filesystem object per function. The
fixed root binds producer, target, namespace, key, payload length and SHA-256 digest.
Authenticate that root before trusting its allocation length, then read one owned
payload snapshot, require EOF and verify its digest once. A private VerifiedPayload
retains the signing authority and domain; loading a foreign authenticated root
cannot confer a checker proof. No reread or second whole-payload hash is needed.
Old body versions are disposable misses. The default store policy permits 256 MiB of compiler-owned
published envelope and accounting bytes per explicit Directory; `--store-bytes`
changes that disposable bound. Eviction removes oldest producer generations first.
Valid reads need no writer lock; a writer holds a nonblocking lock and commits its
accounting once at the invocation boundary. A crashed or refused publication is
a miss, and owned orphan entries are discarded on the next writing invocation.
Corpus workers use stable worker-N subdirectories with one quarter of the parent
budget each, regardless of the current worker count. A default four-worker gate
retains at most 512 MiB across the base and worker stores; eight workers permit
768 MiB. Arbitrary external files are not compiler-owned cache entries. FIFO or
other stream-like entries are opened without waiting for a peer and miss.

The gate schedules the next weighted suite when any worker finishes and reports
request reuse per suite. Every ordinary proof still binds the exact compiler.
A test may reuse fixed stdout/stderr captures only when the authority query on
both the checked original and any checked native candidate reaches exclusively
world_stdout, world_stderr, stdout_write and stderr_write. The query includes
callees, both branches and owning cleanup. Runtime overrides, profiling, other
host effects and resource/model failures are excluded; declared authority is
unchanged. Output/trap replay and effects hidden in calls/Drop/branches are tested.
Five pure facts/binary-IR contracts also have a stable runner whose imports
exclude the checker. The trusted helper freshly checks one IR snapshot, emits
its no-authority report and sealed image, and binds their exact correspondence.
Only successful execution with empty argv, stdin and captures can cross compiler
generations when the runner and fresh ELF bytes match. Host/resource probes and
compiler verdicts do not cross generations. This does not assert current host
resource availability. The edit benchmark builds both versions of that root and
proves the five-case execution reuse; changed producer/image/contract, forged
entries, swapped reports and failures have permanent attack cases.

### Remaining reuse cost

The fixed-root experiment freezes both `src/` and `library/` at
`26bf2c3c021dd79810a81fa1d9054d59f3768b06`. Both producers compile that same
snapshot, first unchanged and then with the first `error()` diagnostic column in
`check.vva` changed from 1 to 2 without changing spans. This measures the store
change before the complete new runtime-diagnostic generation; it is not a timing
claim for later compiler or backend changes.

| Producer | Executable SHA-256 |
| --- | --- |
| Baseline, seed-generation compiler | `8ca3225bebb5738376479d7556cd6d88b666805391fd2477331523ee6c666132` |
| Fixed root plus source-map codec | `8163f7697613e3cf6d776b961ac35ea0f9f1854c1bb46a0b530658c446bf5120` |

One compiler worker ran each observation. Times below are `--stats` totals;
the parenthesized load is the one-minute average before and after that command.
Filesystem caches were not reset. Both original and edited outputs are
**16,228,028 B**, byte-identical across producers as well as between all six
cached builds and their no-store controls.

| Build | Baseline seconds (load) | Fixed-root seconds (load) | Peak RSS KiB, baseline / fixed root |
| --- | ---: | ---: | ---: |
| No store | 20.199 (12.29→11.38) | 20.375 (9.54→11.60) | 497,324 / 496,980 |
| Cold store | 23.458 (11.38→9.44) | 23.601 (11.60→10.38) | 524,636 / 530,184 |
| Unchanged | 0.851 (9.44→9.44) | 0.573 (10.38→9.79) | 38,960 / 25,324 |
| One-body checker edit | 8.387 (9.44→9.48) | 6.456 (9.79→9.48) | 450,284 / 452,072 |
| Edited, no store | 20.800 (9.48→9.54) | 19.420 (9.48→9.06) | 502,812 / 490,036 |

Both edit rows reconstruct **1/2,714 definitions and 1/10,072 functions**;
10,071 checker verdicts and 9,922 native fragments are reused. The smaller
unchanged RSS follows removal of the second whole-image allocation. Changing
host load also affects these paired observations; the timing difference is not
a gate threshold or an isolated estimate for every phase.

| Edit phase | Baseline seconds (load 9.44→9.48) | Fixed-root seconds (load 9.79→9.48) |
| --- | ---: | ---: |
| Read and parse | 0.955 | 0.819 |
| Resolve | 0.191 | 0.180 |
| Elaborate / monomorphize | 0.317 | 0.184 |
| Key / hash, including executable identity | 1.187 | 1.024 |
| Check | 0.087 | 0.080 |
| Emit / fragment materialization | 0.650 | 0.591 |
| Assemble / write | 0.067 | 0.072 |
| Store I/O / authentication | 4.086 | 2.827 |
| Front checkpoint decode / encode | 0.781 | 0.616 |
| Other / runtime preparation | 0.066 | 0.063 |

The **3 s edit target remains unmet**. Even removing the entire store phase from
the fixed-root observation leaves **3.630 s at load 9.79→9.48**. Parsing and
resolution still visit the complete source, checkpoint decoding reconstructs
the complete IR, and key construction and fragment materialization still visit
all functions. These costs have not become proportional to the edit.

There is no authenticated AST baseline to restore: the current checkpoint holds
source/body fingerprints, the interning catalog and binary IR. The loader appends
global syntax-arena indices while parsing, and the checkpoint fingerprint is
computed only after full resolution. Skipping unchanged files before parsing
therefore needs an AST codec with stable file-local identities or correct arena
relocation, not another file-metadata check. A stored Merkle root also cannot
authenticate unread mutable payload bytes. A smaller future continuation would
need authenticated body/signature/effect summaries and fragment linking without
materializing peer IR; cached frontend keys alone cannot substitute for checker
evidence.

Cold-store overhead in this pair is 15.83% against the fixed-root no-store control
(load 11.60→10.38 versus 9.54→11.60). Five published records and their index retain
70,542,973 B after cold and 86,771,242 B after the edit, within the explicit
disposable bound; filesystem metadata and transient publication files are excluded.
Permanent attacks retain a valid root while changing or truncating its payload,
forge unsigned lengths, swap authenticated domains and damage framing. All are
misses; snapshots, private keys, stores and generated comparison images are removed.

### Gate cost

The current emission gate measured below used four workers and the refreshed
seed with aggregate frame-slot coalescing. Expanded-include invalidation and the
Programs desk consumer remain in the gate. The cold run began with an empty
compiler store; the warm run used the same source, seed and populated store.
Filesystem caches were not reset. Loads are the one-minute average before and
after each timed interval, not peak load.

The cold gate took **513.135 s (load 10.98→16.30)** and reran all 4,477 counted
case requests. The warm gate took **147.070 s (load 16.30→9.43)**, reusing 4,454
requests and rerunning 23. Those counts exclude the 762 structural contracts,
128 mutation comparisons and uncounted host/proof suites, which still run.
The 23 warm misses consist of 11 conformance requests under each inline policy
without a reusable observation proof and one deliberately no-store library
override fixture. Reachable effects and completion classes outside fixed-capture
eligibility stay fresh. Compile failures other than source I/O failures can have
authenticated verdict proofs; negative cases do not all rerun.

First-landing CI run `43711410926`, at seed commit `e9b8c940`, separately
passed its seed-only, empty-store gate in **874.494 s (load 0.98→2.80)**,
with 0 reused / 4,475 rerun requests. Its optional witness job also passed.
That identified CI result predates the coalesced source measured locally here.

This is a same-producer warm measurement. Across a checker body edit, the
separate benchmark proves five closed contracts can skip execution after the
freshly rebuilt runner, image and authority bytes match. Ordinary compiler
verdicts remain producer-bound. The gate changes address completion-order
scheduling and fixed-output replay under the checked effect/completion rule;
host observations and resource availability are still tested afresh.

The following partition sums wall time without double-counting overlapping
suites. The first row comprises serial preparation plus the weighted host/proof
window and orchestration. Cold preparation was 63.374 s (load 10.98→11.07) and
the remaining window 80.796 s (load 11.07→9.32); warm preparation was 7.076 s
(load 16.30→17.87) and the remaining window 80.112 s (load 17.87→12.23).
The window is computed as the residual after serialized steps, so it also
includes scheduling and rounding overhead.

| Wall-clock group | Cold s (load 1m) | Warm s (load 1m) |
| --- | --- | --- |
| Preparation + overlapping host/proof suites | 144.170 (10.98→9.32) | 87.188 (16.30→12.23) |
| Conformance default / inline 64 | 168.753 (9.32→11.25 / 14.21→14.95) | 32.629 (12.23→11.41 / 11.41→9.73) |
| Generated default / inline 64 | 148.845 (11.25→14.21 / 14.95→16.09) | 1.337 (11.41→11.41 / 9.73→9.73) |
| Semantic structure | 26.727 (16.09→16.43) | 23.512 (9.73→7.81) |
| Semantic/reference cases + mutation | 24.640 (16.43→16.30) | 2.404 (7.81→9.43) |
| **Total** | **513.135 (10.98→16.30)** | **147.070 (16.30→9.43)** |

The cold 150 s goal remains unmet. The four corpus passes alone occupy
317.598 s (load 9.32→16.09) at four workers; cold construction, host proofs,
structure and the tail account for the rest as above. This is the current
source including the desk consumer, not an isolated comparison against the
older source described in the second compiler note.

Per-suite elapsed times follow. The 17 steps from closed-semantics through desk
overlap; their elapsed times must not be added to the wall-clock partition.
A dash means the suite does not publish counted case-request reuse. All such
suites ran on both passes, even where their internal compiler builds reused
authenticated artifacts.

| Suite | Cold s (load 1m) | Warm s (load 1m) | Requests cold → warm (reused/rerun) | Rerun or reuse reason |
| --- | --- | --- | --- | --- |
| bootstrap | 29.329 (10.98→12.00) | 3.063 (16.30→18.03) | — | Fresh seed bootstrap; authenticated build images may reuse. |
| independence | 0.003 (12.00→12.00) | 0.003 (18.03→18.03) | — | Fresh repository independence check. |
| tool-build | 30.717 (12.00→11.59) | 1.948 (18.03→18.03) | — | Fresh build requests; authenticated images may reuse. |
| closed-build | 3.237 (11.59→11.07) | 1.944 (18.03→17.87) | — | Fresh same-IR authority report and sealed image. |
| generate | 0.088 (11.07→11.07) | 0.118 (17.87→17.87) | — | Fresh deterministic corpus generation. |
| closed-semantics | 0.345 (11.07→11.07) | 0.037 (17.87→17.87) | 0/5 → 5/0 | Successful exact runner/ELF/contract proof; five cases. |
| closed-proof-attacks | 0.576 (11.07→11.07) | 0.632 (17.87→17.87) | — | Fresh authentication, identity and report-swap attacks. |
| toolchain | 60.511 (11.07→9.14) | 62.858 (17.87→13.75) | — | Fresh host and toolchain integration proofs. |
| world | 29.504 (11.07→10.58) | 30.853 (17.87→16.47) | — | Fresh host capability observations. |
| profiler | 1.056 (11.07→11.07) | 1.180 (17.87→17.87) | — | Fresh sampling and profile-format proofs. |
| optimizer | 7.348 (11.07→10.58) | 8.664 (17.87→17.34) | — | Fresh optimizer admission and comparison proofs. |
| resources | 0.718 (11.07→11.07) | 0.806 (17.87→17.87) | — | Fresh resource and refusal observations. |
| runner | 4.290 (11.07→10.58) | 4.300 (17.87→17.72) | — | Fresh runner structural checks. |
| diagnostic-cases | 6.580 (10.58→10.85) | 0.895 (17.72→17.72) | 0/35 → 34/1 | Warm: 34 verdict proofs; one library-override fixture forces no store. |
| store | 43.402 (10.85→9.24) | 43.785 (17.34→14.08) | — | Fresh store corruption, invalidation, bounds and refusal attacks. |
| program-directory | 5.041 (9.24→9.14) | 5.200 (14.08→13.75) | — | Fresh manifest, grants, environment and directory proofs. |
| http | 18.351 (9.14→8.74) | 17.492 (13.75→12.42) | — | Fresh HTTP server/client observations. |
| journal | 2.008 (9.14→9.14) | 1.920 (13.75→13.13) | — | Fresh journal persistence and HTTP observations. |
| stop | 2.928 (9.14→9.05) | 2.874 (13.13→13.13) | — | Fresh native shutdown observations. |
| stop-interpreter | 5.889 (9.05→8.89) | 5.616 (13.13→12.42) | — | Fresh interpreter shutdown observations. |
| site | 2.418 (8.89→8.89) | 2.213 (12.42→12.42) | — | Fresh offline site consumer proof. |
| desk | 6.036 (8.89→9.32) | 4.543 (12.42→12.23) | — | Fresh desk consumer proof. |
| conformance | 82.891 (9.32→11.25) | 16.221 (12.23→11.41) | 0/779 → 768/11 | Warm: 11 requests have no reusable observation proof. |
| generated | 72.556 (11.25→14.21) | 0.746 (11.41→11.41) | 0/1215 → 1215/0 | Warm: all fixed captures have authenticated proofs. |
| optimized-conformance | 85.862 (14.21→14.95) | 16.408 (11.41→9.73) | 0/779 → 768/11 | Same rule, independently keyed inline-limit 64. |
| optimized-generated | 76.289 (14.95→16.09) | 0.591 (9.73→9.73) | 0/1215 → 1215/0 | Same fixed-capture rule, independently keyed inline-limit 64. |
| semantic-structure | 26.727 (16.09→16.43) | 23.512 (9.73→7.81) | — | 762 fresh structural contracts in each gate. |
| semantic-cases | 19.549 (16.43→16.50) | 0.956 (7.81→9.43) | 0/436 → 436/0 | Warm: all exact compiler/input proofs reused. |
| references | 4.407 (16.50→16.30) | 0.653 (9.43→9.43) | 0/13 → 13/0 | Warm: all exact compiler/input proofs reused. |
| ir-mutation | 0.684 (16.30→16.30) | 0.795 (9.43→9.43) | — | 128 fresh mutation comparisons; zero findings in each gate. |

After both gates, the separate 32,768-mutant campaign at inline limit 64
completed with zero findings in 67.973 s (load 9.43→15.71), using four workers.
It is not included in either gate's wall time or 128-mutant count.

## Native emission evidence

These observations use source commit `4d7bb759` and seed commit `e9b8c940`,
including the expanded-literal checkpoint guard, with the aggregate storage
candidate applied. The measurement snapshot's `src/`, `library/` and witness
bridge matched the working tree byte for byte after that application. The
baseline executable was reproduced from the same snapshot before this storage
change and matched the first landing's native compiler. Both executables then
built the same candidate sources with `--no-store --inline-limit 0`.

The candidate changes native frame-slot selection only. A whole-local aggregate
transfer can share its source's slot when the source has no view anywhere in the
function, its final access is this transfer, its first definition is earlier in
the same straight-line block, and the destination's first access is this write.
Types must match and scalar/empty storage is excluded. The original checked IR
is retained for interpretation. Chained transfers inherit the selected slot;
cleanup still follows the original IR and ownership flags.

Loop safety also depends on the checker's existing exact backedge restoration,
not just a linear interval. A destination first initialized within a loop cannot
remain live at its backedge when it was absent at entry; loan holders and origins
must also match the entry state. Dropping that destination while a view survives
is rejected. Thus a view newly borrowed from the destination cannot survive into
the next iteration and observe an earlier source initialization. This was
reviewed against both `End` and targeted `Continue` validation. The permanent
`aggregate_transfer_storage.vva` fixture compares the baseline native route,
candidate native route and original-IR interpreter, including Copy chains,
source redefinitions, branches, loops, a later destination borrow and owned
aggregate cleanup. A by-value Copy parameter plus a separately supplied mutable
view keeps its value snapshot; a read-only callee parameter is not automatically
safe to alias to caller storage.

The candidate's native fixed point is **16,227,926 bytes**, against the
baseline's **16,772,694 bytes** (544,768 bytes, 3.25%, smaller). The candidate
matches the compiler subsequently reproduced by the main checkout. Rust
witnesses at optimization levels 0 and 3, built with one codegen unit, produced
exactly the same compiler output bytes as the candidate native executable.
Profiling each compiler also preserved its corresponding unprofiled output
bytes. Baseline output can differ from candidate output because storage
selection changed.

### Compiler and workload measurements

Each row below is one sequential observation, with one worker allocated to this
measurement process. The root stream used at most one other compiler worker
during the suite; the host was shared and heavily loaded. Load is the
1/5/15-minute average immediately before that row. User and kernel time are
shown separately from elapsed time. These are not isolated causal estimates,
and no timing is an acceptance limit.

| Compiler route | Wall s | User s | Kernel s | Peak RSS KiB | Executable bytes | Load 1/5/15 |
| --- | --- | --- | --- | --- | --- | --- |
| native candidate | 27.24 | 25.57 | 0.25 | 497988 | 16227926 | 13.21/11.92/11.16 |
| Rust witness opt0 | 15.35 | 14.60 | 0.19 | 367040 | 15965856 | 19.14/13.32/11.64 |
| Rust witness opt3 | 4.55 | 4.23 | 0.16 | 358264 | 6027856 | 17.88/13.34/11.67 |
| native baseline | 31.76 | 30.09 | 0.30 | 496848 | 16772694 | 17.57/13.35/11.68 |

The native candidate measured **1.775×** the opt0 witness in wall time
(27.24/15.35 s), and **1.746×** in user-plus-kernel time
(25.82/14.79 s), at the row loads above. Against opt3 it measured **5.987×**
wall time and **5.882×** CPU time. The baseline observation was 31.76 s wall
and 30.39 s CPU. Both routes have the same self-build input snapshot, but their
loads differ; the observations do not establish that every reduction was caused
by frame-slot sharing.

Every microbenchmark route passed its small-input check and produced identical
stdout, empty stderr and status zero on the measured input. All nine
baseline/candidate native executable pairs differ byte for byte, even where
their sizes match.

| Workload | Route | Wall s | User s | Kernel s | Peak RSS KiB | Executable bytes | Load 1/5/15 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| aggregate64 | native candidate | 0.41 | 0.39 | 0.00 | 264 | 30138 | 23.39/15.26/12.38 |
| aggregate64 | native baseline | 0.42 | 0.39 | 0.00 | 264 | 30138 | 23.39/15.26/12.38 |
| aggregate64 | rustc opt0 | 0.35 | 0.34 | 0.00 | 1964 | 4438584 | 23.39/15.26/12.38 |
| aggregate64 | rustc opt3 | 0.11 | 0.10 | 0.00 | 1720 | 4363752 | 23.39/15.26/12.38 |
| vector64 | native candidate | 0.10 | 0.06 | 0.02 | 65588 | 30138 | 23.39/15.26/12.38 |
| vector64 | native baseline | 0.07 | 0.05 | 0.01 | 64596 | 30138 | 23.39/15.26/12.38 |
| vector64 | rustc opt0 | 0.09 | 0.07 | 0.01 | 64692 | 4440776 | 23.39/15.26/12.38 |
| vector64 | rustc opt3 | 0.03 | 0.01 | 0.01 | 64460 | 4364016 | 23.39/15.26/12.38 |
| aggregate | native candidate | 0.10 | 0.10 | 0.00 | 264 | 26042 | 22.24/15.15/12.36 |
| aggregate | native baseline | 0.11 | 0.10 | 0.00 | 264 | 30138 | 22.24/15.15/12.36 |
| aggregate | rustc opt0 | 0.02 | 0.02 | 0.00 | 1972 | 4438008 | 22.24/15.15/12.36 |
| aggregate | rustc opt3 | 0.02 | 0.01 | 0.00 | 2040 | 4363336 | 22.24/15.15/12.36 |
| scalar | native candidate | 0.37 | 0.37 | 0.00 | 264 | 26042 | 22.24/15.15/12.36 |
| scalar | native baseline | 0.49 | 0.48 | 0.00 | 264 | 26042 | 22.24/15.15/12.36 |
| scalar | rustc opt0 | 0.29 | 0.29 | 0.00 | 1740 | 4437808 | 22.24/15.15/12.36 |
| scalar | rustc opt3 | 0.31 | 0.28 | 0.00 | 1756 | 4363104 | 22.24/15.15/12.36 |
| scalar_add | native candidate | 0.28 | 0.25 | 0.00 | 264 | 26042 | 22.24/15.15/12.36 |
| scalar_add | native baseline | 0.24 | 0.22 | 0.00 | 264 | 26042 | 22.14/15.25/12.41 |
| scalar_add | rustc opt0 | 0.30 | 0.28 | 0.00 | 1908 | 4437880 | 22.14/15.25/12.41 |
| scalar_add | rustc opt3 | 0.16 | 0.14 | 0.00 | 1964 | 4363104 | 22.14/15.25/12.41 |
| buffers | native candidate | 0.54 | 0.52 | 0.00 | 264 | 30138 | 22.14/15.25/12.41 |
| buffers | native baseline | 0.48 | 0.46 | 0.00 | 264 | 30138 | 22.14/15.25/12.41 |
| buffers | rustc opt0 | 0.67 | 0.64 | 0.00 | 1916 | 4440512 | 22.14/15.25/12.41 |
| buffers | rustc opt3 | 0.14 | 0.10 | 0.00 | 1968 | 4364080 | 22.14/15.25/12.41 |
| vector | native candidate | 0.23 | 0.21 | 0.01 | 41804 | 30138 | 22.14/15.25/12.41 |
| vector | native baseline | 0.25 | 0.24 | 0.00 | 41808 | 30138 | 22.14/15.25/12.41 |
| vector | rustc opt0 | 0.27 | 0.26 | 0.00 | 41124 | 4440368 | 21.25/15.18/12.40 |
| vector | rustc opt3 | 0.09 | 0.07 | 0.00 | 40664 | 4363792 | 21.25/15.18/12.40 |
| http_parse | native candidate | 1.09 | 1.06 | 0.00 | 264 | 88260 | 21.25/15.18/12.40 |
| http_parse | native baseline | 1.31 | 1.28 | 0.00 | 264 | 92356 | 21.25/15.18/12.40 |
| http_parse | rustc opt0 | 0.51 | 0.50 | 0.00 | 1984 | 4480016 | 21.25/15.18/12.40 |
| http_parse | rustc opt3 | 0.05 | 0.04 | 0.00 | 1768 | 4382912 | 20.27/15.08/12.38 |
| string_map | native candidate | 1.80 | 1.77 | 0.00 | 3112 | 71606 | 20.27/15.08/12.38 |
| string_map | native baseline | 1.81 | 1.71 | 0.00 | 3116 | 71606 | 20.27/15.08/12.38 |
| string_map | rustc opt0 | 0.25 | 0.24 | 0.00 | 2496 | 4523120 | 20.89/15.29/12.47 |
| string_map | rustc opt3 | 0.06 | 0.05 | 0.00 | 2460 | 4382328 | 20.89/15.29/12.47 |

The regressions remain visible: candidate versus baseline wall/CPU observations
were 0.10/0.08 versus 0.07/0.06 s for `vector64`,
0.28/0.25 versus 0.24/0.22 s for `scalar_add`, and
0.54/0.52 versus 0.48/0.46 s for `buffers`, at their listed loads.
`string_map` was 1.80/1.77 versus 1.81/1.71 s, so its CPU observation also
increased. Subsecond rows and changing host load limit interpretation; the
results are retained without repeating the broad suite to select better numbers.
The String-map witness still uses Rust's BTreeMap while native uses the source
AVL implementation, as described above.

### Exclusive kind split and remaining work

Both profiles execute the same candidate-source self-build at the requested
1,000 µs sampling period. Totals are 28,527 baseline and 25,029 candidate CPU
samples. Every sample belongs to exactly one of the following sixteen categories;
both sums were checked, and unknown is zero. Percentages here are calculated
from those integer counts and rounded to two decimals, rather than the report's
one-decimal truncation.

| Profile route | Wall s | User s | Kernel s | Peak RSS KiB | Load 1/5/15 before → after |
| --- | --- | --- | --- | --- | --- |
| Baseline | 30.43 | 28.28 | 0.34 | 553408 | 20.89/15.29/12.47 → 19.07/15.38/12.59 |
| Candidate | 26.23 | 24.89 | 0.24 | 559620 | 19.07/15.38/12.59 → 16.24/15.02/12.54 |

| Exclusive kind | Baseline samples | Baseline % | Candidate samples | Candidate % |
| --- | --- | --- | --- | --- |
| unknown | 0 | 0.00 | 0 | 0.00 |
| inline copy | 4740 | 16.62 | 3365 | 13.44 |
| checks | 325 | 1.14 | 347 | 1.39 |
| call instruction | 208 | 0.73 | 203 | 0.81 |
| frame load/store | 1319 | 4.62 | 1158 | 4.63 |
| other memory | 2872 | 10.07 | 2604 | 10.40 |
| arithmetic / comparison / conversion | 3024 | 10.60 | 2830 | 11.31 |
| branch | 706 | 2.47 | 658 | 2.63 |
| allocator | 2901 | 10.17 | 2755 | 11.01 |
| runtime | 698 | 2.45 | 686 | 2.74 |
| register-to-register move | 4044 | 14.18 | 3663 | 14.64 |
| address formation (LEA) | 1754 | 6.15 | 1490 | 5.95 |
| immediate constant | 1674 | 5.87 | 1503 | 6.01 |
| argument setup / result capture | 599 | 2.10 | 562 | 2.25 |
| prologue / epilogue | 2869 | 10.06 | 2513 | 10.04 |
| return | 794 | 2.78 | 692 | 2.76 |
| **Total** | **28527** | **100.00** | **25029** | **100.00** |

Copy regions include their own address calculation, moves and memory
instructions; allocator/runtime regions similarly own their internal instructions.
Argument/result setup and prologue/epilogue regions have precedence over the
low-level arithmetic/move classes. Consequently these are exclusive emitted
regions, not overlapping estimates of all moves or all loads. The low-level
`call instruction` row alone is not total calling cost.

The largest candidate self functions returned by the same profile were:

| Function | Self samples | Self % | Inclusive % |
| --- | --- | --- | --- |
| `$std::sequence::__velvalia_slice_order<T=t5;>` | 966 | 3.8 | 3.8 |
| `$runtime::allocate` | 718 | 2.8 | 6.7 |
| `$std::bytes::append_bytes` | 711 | 2.8 | 4.4 |
| `$runtime::release` | 620 | 2.4 | 3.2 |
| `$runtime::payload_class` | 564 | 2.2 | 2.2 |
| `check::check_function_body` | 406 | 1.6 | 41.8 |
| `$runtime::valid_utf8_bytes` | 393 | 1.5 | 1.8 |

These function percentages preserve the report's truncation. Inclusive counts
overlap and must not be added: `driver::compile` contains 23,874 samples
(95.3%), while `check::check_all` contains 10,464 (41.8%). The observed self
cost is distributed across checking, ordering, byte handling and allocation.

The 1.0× opt0 milestone is **not met**. The copy share fell from 16.62% to
13.44%, while register-to-register moves alone are 14.64%. Copy plus every
call-related category totals 7,335/25,029 samples, **29.31%**. Matching opt0
would require reducing the observed native wall time by **43.65%**, or CPU time
by **42.72%**. If those sample shares represent the unprofiled workload, even
eliminating all copy and call-category cost would leave about **1.255×** the
opt0 wall time and **1.234×** its CPU time. This is an optimistic inference from
sampling, not a demonstrated lower bound or a promise that such elimination is
possible.

Register moves, frame traffic and other memory together are 29.67%; much of that
may be necessary work. Existing scalar allocation already carries some values
across blocks and calls. Closing the remaining gap requires broader investigation
of storage/register traffic or library/container work; this table does not prove
that a new register allocator is the only route. The scoped aggregate change
stops here, with the regressions, opt0 gap and opt3 horizon recorded rather than
opening another optimizer project.

## Gate closure inventory

Each row depends on the exact harness/script/fixture bytes and the compiler/runtime
bytes it actually uses. Reusing compilation does not reuse a host observation.
The trusted build script admits one exact IR snapshot for each root. The closed
runner matches its authority report with its emitted image, authenticates the full
image, runner and contract, and executes the bytes it hashed. No timestamp or unchecked successful-suite claim is
an input proof. The following inventory covers the fifteen formerly fresh suites, the new
closed-proof attack suite and the two programs suites landed at 9d145128.

| Suite | Inputs that can change the result; retained observation |
| --- | --- |
| Closed-proof attacks | Authenticator/identity code and forged bytes; actual damaged-file reads, key rotation and failed publication stay live. |
| Toolchain | Source/IR/diagnostic fixtures and executable bytes; fixed value captures use authenticated batches; direct check/IR/authority assertions remain unconverted closed work, while descriptor observations stay live. |
| World | Fixture/image bytes, streams, filesystem, permissions, inherited masks and process cleanup; every distinct host boundary remains live. |
| Profiler | Image/report-parser bytes and real CPU-timer/signal samples; fresh sampled executions and malformed-report checks stay live. |
| Optimizer | Original/candidate IR, policies, emitted bytes and store envelopes; the cache-file invalidation and native/original comparisons stay live. |
| Resources | Runtime/image bytes and actual mapping/stack refusal under imposed limits; startup, pressure and one heap/stack exhaustion pair stay live. |
| Runner | Five fixed record/expectation comparison contracts; now part of the authenticated zero-authority closed image. |
| Diagnostic-cases | Exact compiler and 43 fixture contracts reuse authenticated requests; the explicit-library temporary marker deliberately uses --no-store, and mutation no-store forwarding remains a fresh filesystem observation. |
| Store | HMAC/codec/request bytes and actual corruption, refusal, locks and concurrent publication; filesystem attacks stay live, pure model contracts use the closed image. |
| Program directory | Manifest/grant/source bytes plus environment and root acquisition; manifest context and the real directory/environment observations stay live. |
| HTTP | Request/response fixtures plus ports, readiness and deadlines; programs owns the shortest live server/client boundary probes. |
| Journal | Journal bytes/model plus actual fsync/replay and HTTP; programs owns the live durability observation. |
| Stop | Image bytes plus native signals, deadline and sync; programs owns the live bounded-drain observation. |
| Stop interpreter | Interpreter/broker bytes plus signals, deadline and sync; the independent broker observation remains live. |
| Site | Frozen response fixtures plus live HTTP and same-port behavior; programs owns the remaining host observation. |
| Desk | Command/page fixtures plus real lock/publication, read-root/inode behavior, environment and status; programs owns the live command/service observations. |
| Desk events | Event/cursor fixtures plus sockets, replay/reset and fixed slow-reader deadlines; actual delivery and timeout observations remain live. |
| Foreign child | Exact transformed image/runtime-root bytes plus kernel confinement, descriptors, deadline and process lifecycle; three-route Git/outside-root/fail-closed probes remain live. |

The original 762 structural contracts had 737 closed and 25 live native-child
observations: one allocator, twenty optimizer and four panic contracts. Programs
9d145128 adds two closed entry-grant contracts. The combined closed groups contain
721 compiler-dependent structural contracts and 28
checker-independent contracts (the prior five facts/codec contracts, eighteen
parser/memory/x86 contracts, and the five runner contracts). The larger group uses
one checked IR snapshot with five explicitly named no-authority entry images:
four source shards of 134 contracts and 185 core contracts, scheduled within the
gate's four-worker allowance. The live child/reporter image is built from that
same checked snapshot, so its source is admitted only once. The
`build-entries` command checks the shared IR and source runtime once, preflights
every entry and grant, then emits each exact image/report pair. Its digest footer
is computed from the bytes published. Multi-entry builds share one authenticated
native-fragment snapshot per exact backend namespace and fixed checked graph,
then count and flush each once. They do not persist redundant whole images;
ordinary build/bootstrap image reuse remains intact. Raw IR and explicit-runtime
bytes are pinned in the invocation's input snapshot. This adds no host-observation
proof. The runner matches the caller's exact entry name
as well as the report/image digest. Each image prints its actual skipped/rerun
count. Changed compiler-dependent image bytes rerun that image; a new compiler
producer never makes an old compiler verdict current.
The twenty-five child observations remain a separate live gate step.

The cross-producer check in `bench/reuse.sh` compiles the same live-worktree
semantic sources with the original and checker-edited producers, then compares
all six images and authority reports. Its expected 749 reused contracts prove
that a producer change can preserve exact artifacts. A whole-tree checker edit
also changes the structural test inputs; changed structural images rerun their
721 contracts in the separate edit-gate measurement. The benchmark populates
its first proof set sequentially, then checks reuse with four workers: exact
749-hit assertions must not assume that every nonblocking concurrent writer wins.
The real gate keeps four workers and reports actual hits and misses.

Toolchain value requests now use the existing batch protocol: the twenty-five
scalar entries share one compiler process, and 51 final rewrite observations use
five module-level batches. Other value observations run both engines in one
request. Check/rewrite assertions stay in order; each batch reads only final
fixtures whose paths are not rewritten or removed later. The harness checks the
exact record index, engine, status,
stdout/stderr bytes, diagnostic and record count; it forwards actual reuse counts.
The shared command helper forwards store options only to batches; the HTTP
authority helper also forwards its explicit options. The stable source directory is claimed
by an exclusive mkdir, required empty, and removed by its owning shell's cleanup.
An occupied path fails instead of deleting another run's files. Exact source bytes
are still read and authenticated by the compiler; stable paths supply no trust.

A preliminary World probe with the base compiler showed no useful gain from
passing store options to every child. That attempt was removed; live World cases
retain an isolated temporary directory and no new store dependency.

| World forwarding probe | Elapsed s | Load before→after |
| --- | ---: | --- |
| First pass | 28.338 | 9.83→9.68 |
| Second pass | 28.276 | 9.68→10.99 |

Each new compiler process paid its producer hash while ordinary run requests
still performed frontend work. Store forwarding alone therefore did not remove
the host harness's repeated-process cost. These rows describe the discarded
attempt, not the final combined compiler or complete gate.

### Focused gate measurements

These are focused step measurements with one active worker from this stream
agent; they are not complete-gate totals. Other authorized workers and the shared
host account for the recorded load. The structural execution proof ran its five
images serially; the full gate grants that step four workers.

| Focused observation | Elapsed s | Load before→after | Result |
| --- | ---: | --- | --- |
| Separate command prototype: closed-image build, cold | 96.299 | 2.67→8.10 | Repeated IR admission; removed |
| One-admission entry build, cold | 54.101 | 11.40→8.96 | One checked IR/runtime per root; all images/reports emitted |
| One-admission entry build, warm | 19.267 | 8.96→10.99 | Existing authenticated image requests retained |
| Closed proof and artifact attacks | 1.176 | 8.96→8.96 | Byte parity, warm images, preflight failure, World exclusion and prior corruption attacks passed |
| Structural contracts, serial cold execution | 48.394 | 8.10→9.39 | 719 rerun |
| Structural contracts, serial warm execution | 2.496 | 9.39→9.12 | 719 reused |
| Batched toolchain, cold | 57.108 | 7.01→5.47 | 26 batch processes; 96 requests rerun |
| Batched toolchain, warm | 48.574 | 5.47→7.95 | 26 batch processes; 94 requests reused, 2 rerun |

The toolchain rows include the full harness and its CLI observations. The closed
build rows include runner compilation, both source-to-IR snapshots, their entry
images and exact authority reports; their cost is admission/emission work, not
reused case execution. Complete cold, warm and actual checker-edit gate rows must
retain those costs. Gate step rows now include offsets from gate start so that
overlapping live-suite durations are not added as if they were sequential.

## Register allocation stopping table (2026-11-15)

The requested plain allocation already exists at source/seed `26bf2c3c`:
`native/registers.vva` uses whole-function live intervals extended through loops,
retains values across blocks, and saves only selected callee-saved registers.
The first experiment therefore preferred the consumed operand's register when
allocating a destination and used an already allocated right operand directly
(except variable shifts, which require CL). It stayed outside main.

All four paired runs compiled the same frozen `26bf2c3c` source/library without
a store. The candidate reproduced itself byte for byte; that fixed point alone
is not a substitute for native/original-interpreter conformance.

| Self-build producer | Wall s | User CPU s | Load before→after | Output B |
| --- | ---: | ---: | --- | ---: |
| Current, pair 1 | 20.30 | 19.60 | 6.42→6.76 | 16,228,028 |
| Extra register preference/operand use, pair 1 | 21.16 | 20.36 | 6.76→7.80 | 16,137,916 |
| Current, pair 2 | 20.86 | 20.12 | 7.80→7.66 | 16,228,028 |
| Extra register preference/operand use, pair 2 | 19.59 | 19.08 | 7.66→7.14 | 16,137,916 |
| Same-source Rust witness opt=0 | 11.27 | 10.85 | 7.79→7.35 | 16,228,028 |
| Same-source Rust witness -O | 3.40 | 3.13 | 7.28→7.18 | 16,228,028 |

The current pair mean is 20.580 s / 19.860 CPU s; the candidate is
20.375 s / 19.720 CPU s: 1.00% wall and 0.70% CPU improvement, within shared-host
variation and below the requested 10% continuation threshold. Both witness
outputs exactly equal the current native output. The current wall ratio is
1.826x opt=0 and 6.053x -O; neither 1.3x nor 1.0x was reached.

Keep the existing allocator and discard this extra complexity. The instruction
to stop if step 1 barely changes the ratio applies: no speculative leaf-frame,
aggregate-ABI or phase-region rewrite follows this table. There is no claimed
cold-gate gain for the discarded candidate. The corresponding committed baseline
cold gate was 461.920 s (load 3.92→8.04); seed-only CI was 572.075 s
(load 0.69→3.39), with the gate job 584 s including setup and the optional witness
job 119 s. CI run 43718048863 passed both jobs. Later gate measurements below or
in status belong to the diagnostic/store/gate changes, not this trial.

## Runtime failure interface and oracle (2026-11-15)

IR source metadata now records paths, and every CLI execution route binds source,
program-directory, explicit library and explicit runtime roots before admission.
Source-less text IR names its actual input path and physical line. A failed
program emits one escaped, bounded path/line/R-code line: at most 2048 bytes,
with path and message budgets of 512 and 1024 bytes. Native line formatting uses
preallocated buffers and static tables, without allocation or function calls.
This terminal-formatting guarantee does not cover compiler-supervisor decoding:
interpretation and reconstruction of complete private identities still allocate.
Standalone delivery uses only granted Stderr/World, then granted Stdout on write
failure; an entry without either output grant exits silently.

R0007 identifies host-operation failure, with the capability/grant value, actual
operation and symbolic/numeric errno. Directory environment grants retain their
reviewed env:NAME selector. Ordinary fallible calls still return Result; explicit
matches can print their known operation/grant and std::io::errno_name without
inventing formatting authority for a generic error.

The private supervisor wire carries a fixed VVATRAP2 identity and bounded line.
Decoding validates the selected checked program/runtime source and message tables
and reconstructs complete static text. Full machine observations, batch results,
cache payloads and original-IR mutation comparisons retain complete messages;
only human delivery is bounded. Two messages with identical 1200-byte prefixes
and different suffixes therefore remain distinct. A focused generator contract
also caught and closes the raw-mutant physical-location mismatch, independently
of whether a random slice happens to trap.

| Isolated transient-unit proof | Cases | Journal-only evidence |
| --- | ---: | --- |
| Automatic failures in artifact/native-run/interpreter routes | 21 | Missing Directory/root selector, occupied Listener, denied Readiness/Stop acquisition, closed Stdout/Stderr; exact operation and errno |
| Explicit Result-returning capability calls | 10 | Directory open, File write, refused Connector, Listener accept, Readiness wait, Stop read, Stdin read, Clock, Entropy and Process exec |
| Output authority | 4 | Silent pure entry, stdout-only, stderr-only, and fallback from closed granted stderr |
| Actual source roots | 8 | Explicit source directory, program directory, alternate library and custom runtime paths |
| **Total** | **43** | Exact single bounded records; only test-owned units and trees were created and removed |

The separate profiler test removes its sampling directory and requires one
located Profile OUTPUT.samples openat: ENOENT (2) record. All six profiling
failure sites retain the original errno and syscall; zero-progress writes use
EIO. Successful sampling does not overwrite an application's host-failure state.

Candidate SHA-256:
`ef6dac2f0d8414a9a4300d7b6540267b853aaa90f94657685c2df078964e96dc`.

| Candidate verification | Result | Seconds | Load before→after |
| --- | --- | ---: | --- |
| Full profiler suite | Includes refused sampling grant | 1.087 | 11.40→11.40 |
| Generator/reducer contracts | Full trapped raw-IR oracle, inline 0/64 | 0.021 | 11.40→11.40 |
| Mutation seed1701, inline64, two workers, no store | 32,768 mutants, zero findings | 92.391 | 11.40→11.08 |

The campaign rejected 25,940 mutants and observed 5,833 values, 917 traps,
78 watchdog expirations and no resource failures. All 2,527 accepted rewrites
executed against interpretation of the original IR; there were no rejected
optimizer candidates. Throughput was 21,280 mutants/minute, with 3,406 copied
calls in 2,787 bodies and 3,168 local body proofs. These results bind the candidate
above; final four-worker gate, fixed point and CI are recorded separately.

## Closed-image cache retention and publication (2026-11-15)

The first format-2 warm gate passed in 237.389 s (load 12.72→12.35), but it
exposed two independent losses. Redundant whole images for seven multi-entry
artifacts duplicated 89,652,519 bytes and caused the bounded store to evict the
compiler generation during the closed build. Only the final four source images
survived; the six closed execution proofs themselves occupied 702 bytes.
Separately, a rejected/missing proof acquired a writer lock for disposal and kept
it throughout child execution. Concurrent runners then legitimately missed
nonblocking publication: exactly 451 structural proofs were absent, leaving
268 structural hits on the next run.

Multi-entry builds now share one authenticated native-fragment snapshot per
exact namespace and fixed checked graph and flush it once; they publish no
whole-image cache copies. Ordinary bootstrap/tool images retain their previous
cache path. The closed runner drops its lookup store before executing a child
and opens fresh accounting only after success. Genuine short writer contention
still causes a miss. No budget increase, blocking lock or unchecked success
claim was introduced.

The retained-image experiment used compiler SHA-256
`bc023fb92438090576f2c7e321cf138aaad4bf18fedef03b09e6777ee2c9644c`.
After both cold and warm preludes, store regular-file bytes were exactly
194,643,677, including the 4,753-byte budget index and zero-byte lock, excluding
directory metadata. That is below the unchanged 268,435,456-byte capacity.
All four ordinary image entries remained, and all eighteen artifact/report
hashes matched. This is a retention check, separate from the complete gate below.

| Focused retention/publication check | Seconds | Load before→after | Result |
| --- | ---: | --- | --- |
| Multi-entry cold closed build | 47.831 | 6.78→7.94 | Shared fragment packs, no redundant whole images |
| Multi-entry warm closed build | 22.468 | 8.02→8.92 | All artifact/report hashes unchanged |
| Warm bootstrap image lookup | 0.662 | 7.94→8.02 | One whole-image hit, zero evictions |
| Bootstrap lookup after all warm closed builds | 0.594 | 8.92→8.92 | One whole-image hit, zero evictions |
| Artifact parity/admission/proof attacks | 1.225 | 7.39→7.60 | Passed before adding the lock helper |
| Old runner lock regression control | 0.163 | 7.36→7.36 | Failed at the intended held-lock assertion |
| Corrected runner lock regression | 0.276 | 7.36→7.36 | Releases before child; killed child publishes nothing; busy writer misses; serial retry reuses |
| Current compiler fixed point | 51.669 | 7.36→8.39 | Consecutive current generations match |
| Optional Rust source check | 3.860 | 5.09→5.09 | Passed; non-gating warnings retained |

The lock regression observes a deliberately nonterminating zero-authority child,
stops it before probing the lock, then kills and reaps it. Its failure assertion
was checked against the previous runner; it is independent of execution speed.
The final full gate includes the helper in the closed-proof attack suite.

## Programs integration and current proof (2026-11-15 UTC)

Programs 9d145128 landed read-only roots/files, ForeignCommand, NullDevice,
program-directory consumers, desk events and two further closed entry-grant
contracts. The compiler changes were rebased onto that handoff as 4048e172.
The combined source preserves both capability semantics and complete runtime
failure identity. Its immutable verification candidate is:
`944d5e663bc6f7f703b8a399656f774a785966af4029ac56294e4b4c0fc2d2e7`.
It is 17,039,220 bytes; its reproducible gzip seed is 3,312,682 bytes.

| Combined-source verification | Seconds | Load before→after | Result |
| --- | ---: | --- | --- |
| Bootstrap from the committed seed | 74.124 | 5.58→11.86 | Consecutive current generations equal |
| Included stale-emitter bridge | 26.228 | 6.19→12.02 | Not an extra gate or a seed refresh |
| Rust witness all-target source check, one worker | 6.45 | 5.96→5.88 | No type/merge errors; warnings only |
| Isolated journal matrix, one worker | 15.048 | 6.14→7.85 | All 63 cases passed |
| Generator/reducer contracts +32,768 inline64 mutants, two workers, no store | 91.790 | 5.99→8.88 | Zero findings; all 2,527 accepted rewrites executed against the original IR |
| Foreign child, three execution routes | 2.835 | 8.20→8.10 | Real Git execution, outside-root refusal and FIFO acquisition diagnostics |
| Read roots, three execution routes | 2.131 | 8.10→8.10 | Containment, inode replacement, mtime, append/seek and no-follow |
| Mutation no-store regression | 0.08 | 8.10→8.10 | Value-less flag, both option orders, no cache publication |

The 63 journal cases comprise 38 automatic acquisition/write failures, 13 explicit
Result-call failures, 4 output-authority combinations and 8 real source-root
bindings. ReadDirectory preserves named environment selectors. ForeignCommand
and NullDevice retain the failing syscall through cleanup; synthetic image or
device checks say validate-image/ENOEXEC or validate-device/ENODEV instead of
misnaming a successful syscall. Substituted /dev/null tests use only the fresh
unit's private mount namespace. All owned units and fixture trees were removed.

The merged campaign again rejected 25,940 mutants and observed 5,833 values,
917 traps, 78 watchdog expirations and no resource failures. Its mutation-only
report is 91.762 s (the table's load window includes the immediately preceding
oracle), 21,425 mutants/minute, 3,406 copied calls in 2,787 bodies and 3,168 local
body proofs. The temporary checker edit below is restored exactly after its gate.

Programs also supplied 16 explicitly tagged diagnostic specimens: 8 expected
Rust forms, 5 bad messages and 3 rules without a Rust counterpart. The Rust-form
subset is 3 inference, 3 collection, 1 trait-default and 1 text case. These overlap
the previous broader 34-fixture inventory and must not be added to it. The binary
now prints typed empty Vec locals, collection views, explicit trait impl methods
and the other accepted rewrites in its small delta command. The reported
mutation --no-store flag bug is fixed rather than preserved as a pending failure.

### Controlled gate series and actual checker edit

The following four-worker series used the combined compiler above and an empty
store for its first run. These rows precede the final, semantics-preserving
entropy-scan shortening described below; they remain the controlled measurement
of a real checker edit. The warm column keeps both producer and source unchanged.
The edit changes only the first diagnostic column in check::error from 1 to 2
in the actual worktree, runs the entire gate, then restores the exact source.

| Gate phase | Cold seconds (load) | Unchanged warm seconds (load) | Actual checker edit seconds (load) |
| --- | ---: | ---: | ---: |
| Initial bootstrap/tool/closed-image prelude | 68.129 (6.49→7.59) | 22.207 (6.20→5.03) | 70.865 (4.89→4.34) |
| Host/proof overlap | 101.438 (7.59→7.54) | 81.339 (5.03→6.00) | 96.106 (4.34→5.55) |
| Conformance | 102.257 (7.54→7.07) | 18.989 (6.00→5.44) | 96.216 (5.55→5.95) |
| Generated | 67.606 (7.07→9.10) | 0.745 (5.44→5.44) | 67.114 (5.95→7.60) |
| Optimized conformance | 104.278 (9.10→7.84) | 19.054 (5.44→5.14) | 99.517 (7.60→6.71) |
| Optimized generated | 71.037 (7.84→8.87) | 0.642 (5.14→5.14) | 71.656 (6.71→8.26) |
| Structural execution | 18.989 (8.87→7.10) | 0.905 (5.14→5.14) | 20.337 (8.26→7.20) |
| Live structural observations | 0.507 (7.10→7.10) | 0.520 (5.14→5.14) | 0.513 (7.20→7.20) |
| Semantic cases | 16.062 (7.10→6.39) | 0.622 (5.14→5.14) | 16.740 (7.20→6.17) |
| References | 3.399 (6.39→6.20) | 0.470 (5.14→5.14) | 3.261 (6.17→6.17) |
| Mutation | 2.448 (6.20→6.20) | 2.420 (5.14→4.89) | 2.433 (6.17→5.83) |
| Scheduling/rounding gaps | 0.031 (6.49→6.20) | 0.030 (6.20→4.89) | 0.030 (4.89→5.83) |
| **Total** | **556.181 (6.49→6.20)** | **147.943 (6.20→4.89)** | **544.788 (4.89→5.83)** |

The first two rows are nonoverlapping wall-clock windows, not sums of concurrent
suite durations. All remaining phase rows are sequential. The gaps use each
whole-run load window. This accounts for the full total, including every
observed second above 60; it is not a theoretical minimum or a claim that all
remaining work is irreducible.

| Request selection | Cold | Unchanged warm | Actual checker edit |
| --- | ---: | ---: | ---: |
| Reused requests | 0 | 5,331 | 28 |
| Fresh requests | 5,356 | 25 | 5,328 |
| Independent closed contracts reused | 0/28 | 28/28 | 28/28 |
| Compiler-dependent structural contracts reused | 0/721 | 721/721 | 0/721 |

The original checker source hashes to
a8275852f6067ed0a3d085580aa4badb264612d8f13211f239a3f6bfb9c04d3b;
the edited source hashes to
42e21b2deb39648b8bfab4e4e6e5e1f447a8e55c6efc24f051ea26f434936550.
The actual edited compiler is
a1677e51575f9fe6a3238859a5fb8c488ccd155644a7c187e1b123895e13532b.
The edit changes the compiler-dependent semantic images, so their 721 contracts
rerun; all compiler-verdict caches also bind the exact producer and miss.
Only the 28 independent contracts retain identical images. Restoring the source
and rebuilding took 23.413 s (load 5.83→5.30), reproducing the original
944d5e66… image and the prepared seed byte for byte. The 60-second
checker-edit target is not met.

Within the unchanged warm host/proof window, the last finishing chain was
closed-semantics → profiler → optimizer → store → program-directory → journal
→ stop → stop-interpreter → desk. Its gate offsets were 22.207…103.545 s,
with 0.016 s of launch gaps. The competing toolchain → HTTP → site →
desk-events → foreign-child chain finished at gate+103.140 s.
These chains explain the observed 81.339 s overlap (load 5.03→6.00); adding all
suite durations would double count concurrent work.

| Warm host/proof component | Seconds | Load before→after | Remaining input |
| --- | ---: | --- | --- |
| Toolchain | 54.301 | 5.03→6.23 | Direct CLI/build/check assertions plus two live self-spawn requests; 94 closed requests reused |
| World | 31.012 | 5.03→5.60 | Files, streams, permissions, process and signal behavior |
| Closed-proof attacks | 1.615 | 5.03→5.03 | Damaged roots/images, publication and actual lock behavior |
| Profiler | 1.177 | 5.03→5.03 | CPU timer, sampled execution and output refusal |
| Optimizer | 8.916 | 5.03→5.09 | Original-IR/native observation and damaged-cache reads |
| Resources | 0.734 | 5.03→5.03 | Real mapping/stack refusal |
| Diagnostics | 0.940 | 5.03→5.03 | 43 cached requests, one intentional no-store library-forwarding case |
| Store | 42.484 | 5.09→6.23 | Corruption, locks, concurrent writers, budget and refusal |
| Program directory | 10.008 | 6.23→6.19 | Source/manifest admission and actual environment/root acquisition |
| HTTP | 18.657 | 6.23→5.85 | Live sockets, framing, readiness and deadlines |
| Journal | 1.855 | 6.19→6.02 | Durability/replay and HTTP |
| Stop native | 2.890 | 6.02→6.02 | Signal, drain deadline and sync |
| Stop interpreted | 6.469 | 6.02→5.85 | Independent broker, signal, drain deadline and sync |
| Site | 2.194 | 5.85→6.35 | HTTP and same-port restart |
| Desk | 7.455 | 5.85→6.00 | Lock/append, inode replacement, roots, wake and HTTP |
| Desk events | 2.943 | 6.35→6.35 | Cursor replay, delivery and slow-reader deadline |
| Foreign child | 2.831 | 6.35→6.00 | Kernel confinement and actual process/descriptor behavior |

The 25 reported fresh warm case requests are precisely: two toolchain self-spawn
source/IR variants; one explicit --no-store library-directory forwarding case;
and eleven conformance cases in each of the default and inline64 policies.
Nine of those eleven exercise live host state: connector, lifecycle, listener,
process_capture, readiness, socket_process, socket_process_witness, storage and
storage_process. capability_raw_method_priority and stderr_status_marker are
conservative capture-whitelist exclusions, not demonstrated host necessities.
The two self-spawn batches account for 1.079 s inside the toolchain's 54.301 s
(load 5.03→6.23), not its whole duration. The longest conformance worker combines
connector, lifecycle and socket_process_witness. Individual case timings were
not recorded in that series; the phase table must not attribute its full
18.989/19.054 s (load 6.00→5.44 /5.44→5.14) to sockets.

### Current self-build edit cost

The same 944d5e66… compiler ran bench/reuse.sh against a private source/library
snapshot. Its image paths therefore differ from the worktree fixed point.
Every cached image matches its corresponding no-store control; the edited
image is required to differ from the original.

| Build | External seconds | Peak RSS KiB | Load before→after | Store bytes, including directories |
| --- | ---: | ---: | --- | ---: |
| No store | 18.68 | 527,332 | 5.30→4.78 | 0 |
| Cold | 21.88 | 565,092 | 4.78→3.98 | 74,071,509 |
| Unchanged | 0.55 | 29,580 | 3.98→3.98 | 74,071,509 |
| Checker one-body edit | 6.35 | 477,952 | 3.98→3.82 | 91,120,785 |
| Edited no-store control | 18.73 | 519,496 | 3.82→3.66 | 91,120,785 |

The compiler-reported edit total is 6.344252 s; the external process row rounds
to 6.35 s. It reuses 2,924 frontend definitions, 10,310 checked bodies and
10,158 native fragments, with one changed definition/function. Both edit
controls emit 17,049,035 bytes. Cold-store overhead is 17.13% over no store.

| Edit component | Seconds | Load before→after |
| --- | ---: | --- |
| Store I/O and authentication | 2.677166 | 3.98→3.82 |
| Parse and source reads | 0.833240 | 3.98→3.82 |
| Resolve | 0.181751 | 3.98→3.82 |
| Key and producer hashing | 1.044416 | 3.98→3.82 |
| Front/native codecs | 0.666575 | 3.98→3.82 |
| Elaborate and check | 0.288393 | 3.98→3.82 |
| Emit, assemble and runtime | 0.622847 | 3.98→3.82 |
| Output write | 0.001998 | 3.98→3.82 |
| Other | 0.027841 | 3.98→3.82 |

Rounding the component counters leaves 25 microseconds unassigned. Removing all
measured store I/O would still leave 3.667086 s (load 3.98→3.82) in the current
representation. The three-second target is not met. This is an observed
residual, not a lower bound on a future parser or storage design: unchanged
source syntax still lacks an AST checkpoint with stable file/arena identity,
and body/fragment packs are materialized rather than lazily selected.
No stored metadata or pathname claim is treated as proof that mutable source
bytes stayed unchanged.

The separate cross-producer experiment takes 134.927 s (load 3.66→2.94),
including both no-store builds of the same live semantic input. The original
and edited producers emit identical six closed images and authority reports,
then the second pass reuses all 749 contracts. This proves exact artifact reuse
across a producer change; it does not replace the real 28/749 reuse result
after editing the compiler-dependent semantic inputs themselves.

### Shortened live lifecycle observation

The live lifecycle fixture still fills exactly 65,537 bytes, checks its sentinels,
performs an empty fill and retains the signal/readiness/process assertions.
Its existence check now stops at the first nonzero byte. The all-zero case still
scans the full slice and fails. No host coverage depends on scanning the remaining
bytes after the predicate is already true.

| Isolated original-interpreter/native check | Before seconds (load) | After seconds (load) |
| --- | ---: | ---: |
| Default policy | 18.090 (2.07→2.27) | 3.099 (2.27→2.25) |
| Inline limit 64 | 17.627 (2.25→3.31) | 3.035 (3.31→3.20) |

Both routes pass in every row, sequentially with one worker and no store.
Compiler and seed bytes are unchanged. Final full gates below cover this
fixture refinement; earlier controlled edit timings above retain their
original fixture and are not relabeled as measurements of this shortened case.


### Pending programs case: consumer gate closure

The compiler gate still includes programs-owned suites program-directory, HTTP,
journal, stop, stop-interpreter, site, desk, desk-events and foreign-child.
The merged measurements above identify their actual windows; HTTP and
program-directory are the first targets, followed by desk and events. Do not
add overlapping suite durations to claim a wall-clock floor.

Reproduce with the same compiler and retained store through tools/check.sh,
then split comparisons determined entirely by source, fixture, runner and image
bytes into closed contracts using the existing authenticated reuse. Retain the
shortest distinct kernel observations: directory/environment acquisition;
HTTP readiness and deadlines; fsync/replay; signal/drain in both routes;
same-port restart; desk lock and inode publication; event delivery/slow readers;
and foreign-child confinement, descriptors and lifecycle. No completed host
observation is authenticated as a claim about the next host execution.

Programs owns these consumer splits; compiler supplies admission/reuse support.
Completion prints the number and proof of reused contracts, names every retained
live probe and accounts for its wall time and contribution to the gate schedule.
This is an operational pending case, not a fabricated language rejection or a
performance threshold in the correctness gate.

### Remaining closed CLI coverage

The gate's request counts are the subset reported by authenticated batch/closed
runners, not an inventory of every CLI invocation. In particular, four long-trap
batch invocations currently omit --stats, and direct check/IR/authority calls
are not included in the reported 25 fresh warm requests.

| Warm toolchain accounting | Seconds | Load before→after |
| --- | ---: | --- |
| 26 printed batch children, 96 counted requests | 6.853058 | 5.03→6.23 |
| Remaining harness, unprinted children and direct CLI work | 47.447942 | 5.03→6.23 |
| Complete toolchain suite | 54.301000 | 5.03→6.23 |

The residual includes closed work that has not been converted, not just host
observations: eighteen check/IR/check calls over six fixed fixtures; twenty-one
authority cases emitting IR and comparing source/IR reports, plus three HTTP
program authority queries that do not start a server; thirty-two deterministic
runtime-diagnostic calls; and original/rewrite rejection assertions in five
edit modules. Existing logs do not time these components individually, so the
residual cannot be subdivided honestly or described as irreducible host cost.

The bounded next implementation is grouped check requests in the existing batch
protocol, which already authenticates complete rejection/edit-JSON strings under
the exact producer and input closure, excluding E_IO. A harness adapter must
validate every record index, status and capture before applying the corresponding
edit; dependent read/edit/check steps remain ordered. Single-case batches would
repeat producer hashing and are not the intended change. IR bytes and authority
reports lack a typed cached-request result today; argv-dependent runtime probes
also exceed the present run-record shape. These unconverted contracts and the
programs pending case above explain why this note stops at the measured table,
without claiming the 60-second target or completion of all possible closed reuse.

### Final gate with the shortened observation (2026-11-15 UTC)

The final compiler and seed hashes remain 944d5e66… and 524d0bcb… respectively.
A newly empty store and then the same retained store passed the complete
four-worker gate. All 5,356 reported requests ran cold; the warm run reused
5,331 and ran 25, including all 749 closed structural/independent contracts
reused. The unchanged compiler/source inputs and proof rules are identical to
the earlier controlled series. Only the lifecycle fixture's completed scan
was shortened.

| Final phase | Cold seconds (load) | Unchanged warm seconds (load) |
| --- | ---: | ---: |
| Initial bootstrap/tool/closed-image prelude | 66.472 (1.89→1.67) | 23.327 (9.84→8.46) |
| Host/proof overlap | 92.897 (1.67→4.77) | 85.976 (8.46→7.27) |
| Conformance | 100.753 (4.77→14.41) | 4.877 (7.27→7.49) |
| Generated | 69.180 (14.41→10.30) | 0.788 (7.49→7.77) |
| Optimized conformance | 114.685 (10.30→11.04) | 4.889 (7.77→7.71) |
| Optimized generated | 82.570 (11.04→12.03) | 0.822 (7.71→7.71) |
| Structural execution | 23.116 (12.03→11.43) | 1.038 (7.71→7.71) |
| Live structural observations | 0.597 (11.43→11.24) | 0.538 (7.71→7.71) |
| Semantic cases | 18.831 (11.24→10.47) | 0.678 (7.71→7.71) |
| References | 3.733 (10.47→10.35) | 0.504 (7.71→7.71) |
| Mutation | 2.575 (10.35→9.84) | 2.546 (7.71→7.90) |
| Scheduling/rounding gaps | 0.035 (1.89→9.84) | 0.030 (9.84→7.90) |
| **Total** | **575.444 (1.89→9.84)** | **126.013 (9.84→7.90)** |

The final warm prelude comprises bootstrap 2.162 s (load 9.84→9.84), tool build
0.535 s (9.84→9.84), closed-image admission/emission 20.510 s (9.84→8.46),
and the remaining generation/independence/launch work. The host/proof window
is 85.976 s (8.46→7.27), ending at gate+109.303 s. Its finishing chain is
toolchain → HTTP → site → desk. The other chain is closed-semantics → profiler
→ optimizer → store → program-directory → journal → stop → stop-interpreter
→ desk-events → foreign-child, ending at gate+107.862 s. Concurrent World and proof-attack work is
inside these windows.

Warm conformance now takes 4.877 s (load 7.27→7.49) and inline64 conformance
4.889 s (7.77→7.71), versus the pre-shortening 18.989/19.054 s
(6.00→5.44 /5.44→5.14). Those shared-host whole-gate runs are not a controlled
speed ratio; the isolated paired fixture measurements above establish the
removed scan cost. In particular, final cold time increased under a different
load history, reaching load 14.41 during conformance. No cold speedup is claimed.

The final warm total is 66.013 s above 60, fully accounted by the table. Both
closed CLI coverage and the consumer split remain opportunities; neither is
misclassified as mandatory host cost. The earlier actual whole-tree checker-edit
gate remains the measured 544.788 s (load 4.89→5.83) with 28 reused requests,
not the unchanged-warm or same-input cross-producer result.

### Landed source, seed and CI

Source 4048e172 and the observation/results follow-up 70680680 landed with the
separate seed commit 695d0fca. [CI43734314339](https://github.com/lkjsxc/velvalia/actions/runs/43734314339)
ran exactly 695d0fcaed2a83b30d26ea081d7ced1611c20b5c and passed both jobs.
The seed-only job starts with an empty store and no cargo, rustc or node
executable. It ran all 5,356 reported requests freshly, plus the live suites.
The optional witness passed 274 value/output cases, 344 verdicts and compiler
byte identity.

| CI measurement | Seconds | Load before→after |
| --- | ---: | --- |
| Seed-only complete gate | 786.671 | 0.46→2.96 |
| Gate job, including setup/cleanup | 801 | Not recorded for the full job window |
| Optional witness job | 103 | Not recorded |
| Workflow start to final update | 804 | Not recorded; jobs use separate hosts |

The workflow timestamps are 16:14:02…16:27:26 UTC on 2026-11-15; its gate job is
16:14:04…16:27:25 and witness job 16:14:04…16:15:47. The native gate's own
load window is recorded above and must not be substituted for another job's
load. The cold/CI 150-second target remains unmet.

| CI gate phase, without double counting overlap | Seconds | Load before→after |
| --- | ---: | --- |
| Initial bootstrap/tool/closed-image prelude | 78.174 | 0.46→1.03 |
| Host/proof overlap | 128.635 | 1.03→2.43 |
| Conformance | 138.932 | 2.43→2.77 |
| Generated | 113.768 | 2.77→4.26 |
| Optimized conformance | 142.850 | 4.26→2.77 |
| Optimized generated | 124.021 | 2.77→3.68 |
| Structural execution | 31.767 | 3.68→3.54 |
| Live structural observations | 0.655 | 3.54→3.54 |
| Semantic cases | 20.765 | 3.54→3.23 |
| References | 4.060 | 3.23→3.05 |
| Mutation | 3.003 | 3.05→2.96 |
| Scheduling/rounding gaps | 0.041 | 0.46→2.96 |
| **Total** | **786.671** | **0.46→2.96** |

Only this result record and status change after the passing source/seed revision;
no compiler, fixture, tool or seed bytes change in the result-only follow-up.

## Historical reproductions

Use the harness from a detached worktree at the recorded revision when a
measurement reads historical files or invokes a historical seed. If the
harness was added later, use the parent of the velvalia rename commit.
Those worktrees preserve the original paths, options and pinned bytes.
