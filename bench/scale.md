# Source-shape scale ladder

Run the compiler source census and four generated sizes with one worker:

    bash bench/scale.sh --compiler target/velvalia

The generator is written in velvalia. The shell copies the current source
modules beside the generator as a temporary main, compiles it with the selected
compiler and uses the actual parser and resolver for the census. It does not
maintain a second lexer. The copied compiler modules are unchanged. The census
is a labelled source claim and has no checker authority.

The parsed source closure is the population: generic and ordinary function
bodies, source-file function counts, module depth, parameter count, resolved
call/method sites, aggregate fields, variant count and nominal type occurrences
in fields. Comments and source files not loaded by this entry are not counted.
Included source text stored as a string is data, not a parsed definition. The
sample file records every observation, allowing the distribution to be inspected
without rerunning the compiler.

## Workload model

A fixed seed samples observed function shapes and nonempty-file function counts.
Each generated file has an observed module depth; each function has sampled
parameter count and generic status. Generic calls use three integer type
arguments. Bodies contain sampled direct-call pressure plus scalar arithmetic
and branches. Dispatch functions with fan-out at most 32 make every body
reachable while avoiding a single enormous entry. They are generator scaffolding,
not a claim that the compiler's call graph has fan-out 32.

Aggregate field counts and nominal-edge pressure come from the measured types.
Vector edges are recursive and finite-layout; sampled enums exercise tags and
matches. This is not a graph-isomorphic copy of the compiler: nominal targets
are folded into the local recursive record, enum payloads use scalar words,
and generic bounds use Copy. Functions are acyclic in declaration order, and
the resulting runtime call DAG may repeat work. These are compilation workloads,
not runtime-speed benchmarks. The real compiler is measured separately.

Each requested rung has exactly the requested physical source-line count.
The final function may be shortened; any remaining small tail is explicit
constant declarations, counted in workload.txt. Source lines are not produced
by adding blank padding. The report gives actual files, functions, generic
functions, source bytes and type/field/edge/variant counts so changes in the
generator cannot silently masquerade as compiler improvements.

The edit target is edit::target in its own file. Exactly eight source functions
call it. The one-body edit changes one integer literal. The signature edit adds
one parameter and supplies its argument at those eight sites. Some generic
callers can have multiple checked instances; eight is the source dependent
count. Cached images for both edits must equal independently rebuilt no-store
images. The unchanged image must equal the cold one, and the body edit must
change the image.

The default route preserves the historical projection-edit baseline and labels
questions/rename as pending. `--structural` activates the authenticated query and
identity-transaction drivers. It measures an indexed build and its unchanged
repeat, bounded questions, checked body replacement, a checked two-operation
signature/body transaction, and rename. Transactions and their subsequent
builds are separate rows. Cached body/signature images still must equal their
independent no-store controls. Rename must report equal canonical checked-IR
identities, and every source file is compared to the deterministic expected
projection. The text substitution in that final check is only a byte oracle;
it does not perform the operation.

`--query-driver` receives compiler, source root, store, key path, line count,
memory limit, watchdog, store budget and authenticated snapshot identity.
`--operation-driver` receives compiler, source root, store, key path, operation
kind (body, signature or rename) and store budget. Hooks are executable paths,
not evaluated shell strings. The supplied query driver discovers names from
bounded authenticated outlines rather than reading source files or guessing
trait identities. It records missing identities within the discovery bound as
coverage results. Each response has at most 32,768 bytes and a stated
continuation; the deliberately small outline also fetches one continuation
page as a separate command.

`--shape-root` selects the frozen compiler source used by the census and real
compiler specimen. `--rename-compiler` optionally supplies a separate existing
producer for rename only. Its exact SHA-256 is recorded in metadata and each
rename row; every other row keeps the main selected producer. This option
makes a production repair during a long experiment explicit, rather than
quietly changing a compiler executable in place. There is no interactive
handoff or polling protocol.

## Resource and measurement contract

One compiler or generator runs at a time. Every elapsed observation has
1/5/15-minute load averages from immediately before and after it. Build rows
include wall, user and kernel CPU time, peak RSS, image bytes, checked instance
count, retained store bytes and the explicit store budget. Images, stores,
source copies and generated trees are removed by the exit trap. The private
authentication key is created outside all source/library grants and removed
by the same trap. Each run records its owned directory, process identity, key
location and current phase before starting work. If the supervisor itself disappears,
`bash bench/scale.sh --cleanup RUN_DIRECTORY` refuses a live owner or another
process still referring to its owned tree, verifies paired
ownership markers, preserves checkpoint/shape/workload/time/stderr/stdout in a
recovery directory and removes only that run and its key. An unavailable time
record remains unavailable; recovery does not infer an exit status or peak RSS.

The first rung uses a 2 GiB external address-space limit. Later limits predict
from the maximum successful peak RSS across the preceding rung's build, index
and transaction phases, line ratio and observed memory exponent
(with a floor of linear growth), then allow twice the prediction plus 256 MiB.
The default experiment ceiling is 8 GiB. This is RLIMIT_AS, not an RSS limit:
allocator reservations and address-space fragmentation can cause refusal at a
lower resident size. It is a harness boundary, never a language or tool policy.
--memory-ceiling-mib explicitly changes that experimental ceiling. The compiler
continues to discover actual mapping refusal normally.

The watchdog similarly scales from the previous rung's longest completed phase;
ordinary compiler
work gets a generous allowance. --prior-results can supply a preceding successful
rung from an earlier invocation for resource prediction. Disk space is checked
before each generated tree using measured source bytes per line and predicted
store retention. Predictions use maximum observed store retention across the
preceding rung; indexed experiments have a 1 GiB minimum store budget. A resource
refusal remains a result. Higher rungs are marked
not run after that refusal; they are not invented measurements.

--results selects a new TSV and refuses an existing result path, with .shape
source observations, .phases actual compiler statistics, .queries bounded
question rows and .operations transaction plans beside it. A .failures file
preserves complete failed-phase diagnostics before the temporary tree is removed. The .meta file binds
the seed, shape digest, producer identities and experimental limits. Every build
or transaction row includes its producer SHA-256. The generator's input seed
and compiler SHA-256 are also printed. Successful adjacent observations produce exponents
log(cost_after / cost_before) / log(lines_after / lines_before). Fixed compiler
startup cost, source-library cost and host load affect small-rung exponents;
an exponent below one does not prove asymptotically sublinear cold compilation.

## Baseline, source 1f48bd24

The compiler/source library bytes are unchanged from 1f48bd24. The measured
producer SHA-256 is
944d5e663bc6f7f703b8a399656f774a785966af4029ac56294e4b4c0fc2d2e7.
The parsed compiler+source-library closure has 77,589 lines, 3,007,295 bytes,
147 source files and 2,771 function bodies. This closure count does not include
unloaded test files or code embedded as text; it is not a revision of a whole
repository line count.

| Source observation | Median | p90 | p99 | Maximum | Mean |
| --- | ---: | ---: | ---: | ---: | ---: |
| Function physical lines | 9 | 62 | 257 | 984 | 25.450 |
| Resolved call/method sites per body | 4 | 33 | 162 | 557 | 14.104 |

There are 130 generic functions (4.691%); module depths 0/1/2/3 contain
1/1,254/1,466/50 function bodies. The 146 files with bodies average 18.979
functions and reach 138. The nominal graph census has 383 types, 1,880 fields,
1,454 nominal occurrences in field types and 793 variants. Nested type
arguments contribute nominal occurrences; these are not distinct graph edges.

One worker ran each measured row. Filesystem caches were not reset. The real
compiler used an isolated source checkout, so its embedded diagnostic paths and
image bytes differ from the producer's main-worktree image.

| Rung | Cold wall s | CPU s | Peak RSS KiB | External address-space MiB | Stored bytes | Image bytes | IR instances | Load before → after, 1/5/15 min |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| Real compiler, 77,589 parsed lines | 23.82 | 23.37 | 555,180 | 2,048 | 74,064,498 | 17,047,676 | 10,311 | 4.63/4.81/4.26 → 6.09/5.13/4.38 |
| 10,000 lines | 1.70 | 1.66 | 108,552 | 2,048 | 3,113,928 | 573,626 | 446 | 6.15/4.98/4.21 → 6.15/4.98/4.21 |
| 100,000 lines | 13.43 | 13.19 | 698,008 | 2,377 | 30,716,007 | 5,535,618 | 4,165 | 6.35/5.07/4.24 → 5.76/4.98/4.23 |
| 1,000,000 lines | unavailable | unavailable | unavailable | 8,192 | no published record | no image | unavailable | start 6.27/5.22/4.42; completion unavailable |
| 10,000,000 lines | not run after prior refusal | — | — | planned ceiling 8,192 | — | — | — | — |

At one million lines, the preserved compiler stderr reports
"library/runtime.vva:13: R0006 heap allocation failed". The gateway's native
supervisor then disappeared; its completion result and GNU time file are absent.
This is evidence of a language allocation refusal under the explicit limit,
not a measured full-run duration or proof of host OOM. The last independent
process observation showed 3,999,252 KiB resident after 77 seconds at host load
28.45/10.80/6.34. That is an intermediate observation, not a peak or a completed
timing. The recovered host memory.events showed no OOM kill. The source tree,
store and private key were removed; the metadata and diagnostic were preserved.

One-million-line generation itself completed in 11.914 s
(load 6.09/5.13/4.38 → 6.27/5.22/4.42): 40,054,967 source bytes, 1,859 files,
36,766 source functions, 1,712 generic functions, 472,970 direct call sites,
2,233 nominal types, 7,210 record fields, 3,519 variants, 3,977 vector edges
and no tail constants. It is not a successful one-million-line build.

| Rung / operation | Wall s | CPU s | Peak RSS KiB | Load before → after, 1/5/15 min |
| --- | ---: | ---: | ---: | --- |
| Real compiler unchanged | 0.58 | 0.55 | 27,580 | 6.09/5.13/4.38 → 6.09/5.13/4.38 |
| 10k unchanged | 0.27 | 0.25 | 7,464 | 6.15/4.98/4.21 → 6.15/4.98/4.21 |
| 10k one body | 0.95 | 0.93 | 102,448 | 6.15/4.98/4.21 → 6.38/5.05/4.23 |
| 10k signature, 8 direct source callers | 1.63 | 1.60 | 109,992 | 6.38/5.05/4.23 → 6.38/5.05/4.23 |
| 100k unchanged | 0.40 | 0.38 | 19,456 | 5.76/4.98/4.23 → 5.76/4.98/4.23 |
| 100k one body | 6.70 | 6.57 | 576,940 | 5.76/4.98/4.23 → 5.42/4.93/4.22 |
| 100k signature, 8 direct source callers | 13.78 | 13.53 | 703,976 | 5.42/4.95/4.23 → 6.00/5.11/4.30 |

The cached body/signature images matched their no-store controls. Those controls
took 1.13/1.16 s at 10k (loads 6.38→6.38 for each) and 11.36/10.96 s at 100k
(loads 5.42→5.42 and 6.00→5.68). Both unchanged images matched their cold image.
The separate 1,000-line fixture proves exact line accounting, same-seed byte
identity, changed-seed differences and acceptance by the compiler. Recovery
checks prove that an active owner is refused and interrupted diagnostic evidence
survives cleanup.

| Cost, 10k → 100k | Wall exponent | CPU exponent | RSS exponent |
| --- | ---: | ---: | ---: |
| Cold store build | 0.8976 | 0.9001 | 0.8082 |
| Unchanged build | 0.1707 | 0.1818 | 0.4161 |
| One-body edit | 0.8484 | 0.8491 | 0.7506 |
| Eight-caller signature edit | 0.9271 | 0.9272 | 0.8062 |
| No-store body control | 1.0023 | 1.0016 | 0.7788 |

These two successful points support near-linear cold CPU work, with a substantial
fixed startup/library term; they do not establish the top-rung asymptote.
For illustration only, extending the measured cold exponents predicts 106.1 s
and 4.280 GiB peak RSS at 1M, then 838.2 s and 27.524 GiB at 10M.
Those are extrapolations. The observed 1M address-space refusal prevents treating
them as actual resource requirements or completed timings. A conservative linear
RSS prediction is larger, which is why the benchmark ceiling was reached.

## First measured walls and checking-unit consequence

The 100k one-body edit reconstructs exactly one definition and one IR function,
and reuses 4,164 checker verdicts and 4,159 native fragments. It still takes
6.70 seconds: parse 1.984 s, keys/hashes 1.164 s, store I/O 1.133 s, checkpoint
restore 0.893 s and type bookkeeping 0.584 s dominate. The actual changed-body IR
construction is 1.425 ms. These phase times share load 5.76/4.98/4.23 →
5.42/4.93/4.22. Increasing machine-code speed alone cannot make this edit cost
independent of program size.

The eight-caller signature change invalidates every one of the 4,165 checked
instances and all native fragments. The shared graph namespace therefore
creates a second whole-program wall even before type elaboration is considered.
Cold time at 100k is 134.3 microseconds per physical generated line and peak RSS
is about 6.98 KiB per line; these constants include the fixed library/runtime
term and describe this workload only.

The evidence favors independently authenticated definition/instance records
with checked dependency interfaces, plus source-file-local syntax storage.
A changed body should load its source span, its signature/type/effect dependencies
and its own proof/code fragment; unchanged peer bodies should remain unopened.
A signature change should invalidate the exact dependent interfaces and bodies,
not the whole graph namespace. The IR checker remains the single trust boundary:
a stored index cannot confer proof, and authentication must bind the complete
identity and bytes of each lazily opened record.

This is the measured architectural recommendation, not an implementation claim.
The first walls are whole-program parse/checkpoint/hash work at 100k, whole-graph
signature invalidation at 10k already, and allocation refusal at the 1M experiment
ceiling. Query and identity-rename costs were pending their production interfaces in
this baseline. The later structural follow-up measures them separately; no
target is declared met by these baseline observations.


## Structural follow-up provenance

The follow-up freezes source revision
0b30ca8987bd4ba343ab45ab01751b6721c7151a, source tree
b2496ac90633a09efac4bde2c35239f0a1d1eec7 and library tree
9962344d5071e103e937e892c662f3ff4609898d. The ordinary build, index, question,
body and signature producer is a self-built generation of that source, SHA-256
54db01f51ca7b5802f932a8f4b76737ee2671cbe306f229c62e3c3ccae54c1e3,
19,584,049 bytes. Its own executable uses the retained rotation and canonical
result selectors. A separately identified producer handles rename because
the follow-up exposed missing source-reference evidence in the initial
implementation.

This census is larger than the earlier 1f48bd24 specimen: 83,992 parsed lines,
3,364,828 bytes, 164 files, 3,138 function bodies and 44,730 call/method sites.
The serialized shape SHA-256 is
0457f8f9424882d2e3160a568f280193d49b9b046a5fae2d6e2d0b6da047072c.
There are 136 generic functions (4.334%), 425 nominal types, 2,067 fields,
1,610 nominal field-type occurrences and 820 variants. Module depths 0/1/2/3
contain 1/1,506/1,559/72 bodies. The 163 files with bodies average 19.252
functions, with a maximum of 139.

| Source observation | Median | p90 | p99 | Maximum | Mean |
| --- | ---: | ---: | ---: | ---: | ---: |
| Function physical lines | 9 | 59 | 242 | 984 | 24.362 |
| Resolved call/method sites per body | 4 | 33 | 156 | 557 | 14.254 |
| Functions per nonempty source file | 11 | 52 | 95 | 139 | 19.252 |

The quantile convention chooses sorted observation floor((n - 1) * p).
The generator and seed 20261116 are unchanged, but this changed shape population
changes the generated programs. Comparisons with the earlier ladder cannot
attribute their entire difference to the retained emitter changes.

The 10k follow-up tree has 384,223 source bytes in 12 files, 384 function
definitions (17 generic), 4,973 generated call sites, 14 nominal types,
24 fields, 19 variants, 10 vector edges and no tail constants.
It produces 426 checked instances and a 452,730-byte native image. The eight
direct source callers of edit::target remain the signature and rename subjects.

The real compiler's indexed build, unchanged index and forty bounded question
measurements are recorded in [the final query report](compiler-query-final.md).
Its median depth-one slice is 3,593 bytes, with two of twenty slices requiring
continuation. The report preserves every command, including the unexplained
lookup outlier. Those real-program measurements and the generated ladder
answer different parts of the size question.

### Preserved incomplete attempts

The portable TSVs keep every completed row, its exact producer and both load
samples. Each query TSV contains discovery commands as well as the requested
bounded questions; discovery is not silently charged to a later single
question. None of these incomplete attempts is used to select a preferred
timing from the eventual complete run.

| Attempt | Preserved measurements | Stopping cause |
| --- | --- | --- |
| 1,000-line smoke, main producer throughout | [Builds and transactions](compiler-scale-smoke.tsv), [questions](compiler-scale-smoke-queries.tsv) | Rename conservatively refused an unrelated implicit-source site in std::foreign::__velvalia_run. |
| First 10k run | [Builds and transactions](compiler-scale-partial.tsv), [questions](compiler-scale-partial-queries.tsv) | The temporary harness handoff read EOF before rename. This was a harness failure; no rename result exists. The handoff was removed in favor of an explicit immutable producer argument. |
| 10k run with repaired rename producer | [Builds and transactions](compiler-scale-refused.tsv), [questions](compiler-scale-refused-queries.tsv), [full refusal](https://github.com/lkjsxc/velvalia/blob/589e11b5a5ede874d05917c2c8b9227c7af62fc5/bench/compiler-scale-refused.log) | Rename refused the lexical-name receiver target in std::bytes::append_bytes, library/bytes.vva bytes 751..757. The 100k rung was not run after this refusal. |

The third attempt's rename producer is source 87a69131, SHA-256
e681f7e3e186ec5b7e7986ac6c0ce7bd875c777d1db873670456cf937c44908d.
Every other phase uses the frozen main producer above. Its refused rename
took 4.31 s wall, 4.21 s CPU and 228,452 KiB peak RSS, with load
10.08/10.31/8.08 → 9.75/10.23/8.07. The name target in the reported library
span is an unrelated local parameter. The refusal is evidence that the
catalog had not proved that relationship, and cannot be treated as a completed
rename or resolved by ignoring every lexical-name site. The generated source,
store and private key were removed after the full diagnostic was preserved.

All three attempts passed the checks they reached: unchanged image equality,
unchanged index identity, bounded query framing, and cached body/signature
images equal to their independent no-store builds. A successful compiler exit
for those phases does not turn the later refused rename into a successful rung.


## Completed structural ladder

The complete follow-up uses the frozen ordinary/query producer above and rename
producer source 498345eeb26d7ca53ff1e02e984549c789001a4f, SHA-256
4e5a0d3e3ea1cc0c7651ded221093866f00ab32e5f5fc8b0dddd49e9e9b241f0,
19,812,919 bytes. The latter includes the precise local/member-reference repairs
and validation of explicitly selected source-library edits. Its driver source
src/driver/structure.vva has SHA-256
a77a8dfa80d533d345fb2e07152c13de3a5d594343605ae0f15074eabd5e3761.
The ordinary/query producer stayed byte-identical throughout both rungs.
The operation hook selects the generated user source root and the compiler's
default embedded library; it does not pass --library-dir. It edits only
edit::target, with no colliding physical include files. The later embedded-origin
guard at cac9d51f is outside this frozen measurement, not silently folded into
its producer identity.

The measured invocation was:

    bash bench/scale.sh --compiler target/compiler-fast-operations-candidate \
      --rename-compiler target/compiler-library-validation-producer \
      --shape-root target/compiler-final-source.3jFRGE \
      --rungs 10000,100000 --structural --no-real \
      --memory-ceiling-mib 4096 --timeout-ceiling 600 \
      --results target/compiler-scale-structural-repaired.tsv

Those producer copies and source snapshots are temporary experiment inputs;
their exact source and byte identities above are the reproduction record.

One worker completed the 10k and 100k trees under 2,048 and 4,096 MiB external
address-space limits. The next-rung prediction used the preceding rung's maximum
RSS, phase wall time and retained store size, including its index and
transactions. Both rungs completed without resource refusal. Their store budgets
were 1,073,741,824 and 1,638,057,860 bytes. The watchdog ceilings remained 600 seconds;
the documented rule selected 120 seconds for 10k and 463 seconds for 100k.
The original 1M allocation refusal and 10M extrapolation above remain separate
observations from the older producer; neither large rung was rerun.

The complete portable evidence is the [build/transaction TSV](compiler-scale-final.tsv),
[question TSV](compiler-scale-final-queries.tsv),
[phase records](https://github.com/lkjsxc/velvalia/blob/589e11b5a5ede874d05917c2c8b9227c7af62fc5/bench/compiler-scale-final-phases.log),
[transaction plans](https://github.com/lkjsxc/velvalia/blob/589e11b5a5ede874d05917c2c8b9227c7af62fc5/bench/compiler-scale-final-operations.log),
[run log](https://github.com/lkjsxc/velvalia/blob/589e11b5a5ede874d05917c2c8b9227c7af62fc5/bench/compiler-scale-final.log) and [producer/shape metadata](https://github.com/lkjsxc/velvalia/blob/589e11b5a5ede874d05917c2c8b9227c7af62fc5/bench/compiler-scale-final.meta).
The earlier incomplete attempts remain intact; no earlier observation replaces
a row from this complete run.

### Generated shape and construction

| Rung | Source bytes | Files | Functions / generic | Call sites | Types / fields / variants / vector edges | Tail constants | IR instances | Cold / signature image bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 10k | 384,223 | 12 | 384 / 17 | 4,973 | 14 / 24 / 19 / 10 | 0 | 426 | 452,730 / 452,730 |
| 100k | 3,923,070 | 169 | 3,764 / 155 | 47,607 | 196 / 637 / 204 / 375 | 6 | 4,209 | 4,458,943 / 4,463,039 |

The generator was built in 2.492653 seconds (load 3.38/6.51/10.77 →
3.27/6.43/10.72), and the frozen census took 1.617592 seconds (load
3.27/6.43/10.72 → 3.27/6.43/10.72). Generation took 0.116522 seconds for 10k
(load 3.27/6.43/10.72 → 3.27/6.43/10.72) and 1.131472 seconds for 100k
(load 4.35/6.31/10.50 → 4.35/6.31/10.50). The actual physical line counts
equal the requested rungs.

### Build and transaction observations

CPU is user plus kernel time; the TSV retains them separately. Index construction
is a distinct command after the ordinary cold/unchanged pair, with ordinary
checker/native records already present. It is not an independent empty-store
indexed build. Body and signature transactions also perform elaboration and
checking before their subsequent build rows. A reused verdict in the latter
may have been produced by the transaction itself.

Rename is the first use of the repaired producer on that rung's store.
The exact-producer authentication contract therefore gives it different cache
conditions from the ordinary/query phases. Its cost is disclosed as observed,
not presented as an unchanged-producer warm-cache measurement. The retained
store after rename contains records produced by both identified executables.
Image sizes in transaction rows refer to the most recently built image; rename
proves checked meaning without an additional native build.

| Rung | Phase | Wall / CPU s | Peak RSS KiB | Retained store bytes | Load before → after, 1/5/15 min |
| --- | --- | ---: | ---: | ---: | --- |
| 10k | Ordinary cold build | 1.50 / 1.47 | 110,408 | 2,658,039 | 3.27/6.43/10.72 → 3.89/6.51/10.72 |
| 10k | Ordinary unchanged | 0.18 / 0.17 | 5,560 | 2,658,039 | 3.89/6.51/10.72 → 3.89/6.51/10.72 |
| 10k | Index after ordinary cold | 11.43 / 10.88 | 370,004 | 77,515,995 | 3.89/6.51/10.72 → 3.90/6.43/10.65 |
| 10k | Unchanged indexed build | 0.18 / 0.17 | 5,624 | 77,515,995 | 3.90/6.43/10.65 → 3.90/6.43/10.65 |
| 10k | Body transaction | 2.48 / 2.39 | 149,776 | 78,717,157 | 3.90/6.39/10.61 → 3.91/6.35/10.58 |
| 10k | Body build after transaction | 1.09 / 1.06 | 94,496 | 79,170,128 | 3.91/6.35/10.58 → 3.91/6.35/10.58 |
| 10k | Body no-store control | 1.16 / 1.14 | 98,516 | 79,170,128 | 3.91/6.35/10.58 → 3.91/6.35/10.58 |
| 10k | Signature/body transaction | 5.40 / 5.21 | 223,088 | 79,209,641 | 3.91/6.35/10.58 → 3.76/6.27/10.53 |
| 10k | Signature build after transaction | 1.58 / 1.54 | 106,868 | 80,623,967 | 3.76/6.27/10.53 → 3.86/6.25/10.50 |
| 10k | Signature no-store control | 1.18 / 1.15 | 95,636 | 80,623,967 | 3.86/6.25/10.50 → 3.86/6.25/10.50 |
| 10k | Rename | 6.26 / 6.09 | 219,972 | 81,902,893 | 3.86/6.25/10.50 → 4.35/6.31/10.50 |
| 100k | Ordinary cold build | 15.41 / 13.46 | 694,740 | 26,658,808 | 4.35/6.31/10.50 → 5.82/6.50/10.46 |
| 100k | Ordinary unchanged | 0.37 / 0.36 | 15,224 | 26,658,808 | 5.82/6.50/10.46 → 5.82/6.50/10.46 |
| 100k | Index after ordinary cold | 111.57 / 106.80 | 2,670,368 | 613,720,812 | 5.82/6.50/10.46 → 7.14/6.77/10.12 |
| 100k | Unchanged indexed build | 0.27 / 0.27 | 18,748 | 613,720,812 | 7.14/6.77/10.12 → 7.14/6.77/10.12 |
| 100k | Body transaction | 22.08 / 21.74 | 1,098,436 | 625,558,568 | 6.81/6.70/10.08 → 6.87/6.70/9.99 |
| 100k | Body build after transaction | 11.63 / 11.47 | 630,268 | 630,017,752 | 6.87/6.70/9.99 → 7.20/6.78/9.98 |
| 100k | Body no-store control | 12.11 / 11.89 | 675,660 | 630,017,752 | 7.20/6.78/9.98 → 7.33/6.82/9.95 |
| 100k | Signature/body transaction | 55.70 / 54.96 | 1,651,288 | 630,393,952 | 7.47/6.85/9.95 → 7.97/7.13/9.87 |
| 100k | Signature build after transaction | 16.14 / 15.94 | 767,004 | 644,765,714 | 7.97/7.13/9.87 → 7.44/7.06/9.80 |
| 100k | Signature no-store control | 11.74 / 11.56 | 698,668 | 644,765,714 | 7.44/7.06/9.80 → 7.43/7.07/9.77 |
| 100k | Rename | 61.85 / 60.75 | 1,699,772 | 657,354,608 | 7.43/7.07/9.77 → 7.32/6.97/9.55 |

Both unchanged images equal their respective cold image. Every cached body and
signature image equals its independently rebuilt no-store control. The body
edit changes the image contents even where its byte count stays the same.
Each rename passed the independent byte-for-byte projection oracle across all
generated source files. Canonical checked-IR identity before and after rename is:

| Rung | Equal canonical checked-IR identity |
| --- | --- |
| 10k | 7a690faf73642792dd65589c4d161cda8b9151dbe3fd404473019224c1b452bb |
| 100k | 5eb940c345207328b00bc33cd50c682ed69eae2b4325e5ecabd42183cf153c6d |

All generated trees, stores and scale keys were removed by successful exit
cleanup. The report retains observations and identities, not generated trees.

### Bounded questions

Each rung runs 21 substantive questions plus a deliberately short outline and
its continuation, after the unchanged indexed build. Eight discovery commands
at 10k and nine at 100k identify subjects through bounded authenticated outlines.
All 63 commands succeed; the 46 requested/continuation commands are tabulated
below. The query driver does not read source files before choosing those names.
Every reply fits the 32,768-byte cap and carries its continuation declaration.

Depth and fact limit appear in each row; 30 is the normal fact limit. The generic
subject differs because discovery follows the authenticated lexical ordering of
module identities: m2::d1::f141 at 10k and m100::f2264 at 100k. Each has three
reported instances. No same-identity exponent is computed for that pair.
Seven 10k replies and eight 100k replies require continuation; that count includes
the deliberately bounded outline and its continuation page.

| Question / identity; depth, limit | 10k wall / lookup ms | 10k load before → after | 100k wall / lookup ms | 100k load before → after | Answer bytes, 10k → 100k |
| --- | ---: | --- | ---: | --- | ---: |
| outline `crate`; 1, 30 | 174.080 / 2.979 | 3.90/6.43/10.65 → 3.90/6.43/10.65 | 192.936 / 10.922 | 7.14/6.77/10.12 → 7.14/6.77/10.12 | 1,738 → 4,060 |
| outline `m0::d1`; 1, 30 | 177.313 / 7.484 | 3.90/6.43/10.65 → 3.90/6.43/10.65 | 185.904 / 7.615 | 7.14/6.77/10.12 → 7.14/6.77/10.12 | 4,591 → 4,591 |
| outline `m0::d1::Record`; 1, 30 | 181.504 / 1.511 | 3.90/6.43/10.65 → 3.90/6.43/10.65 | 168.235 / 0.967 | 7.14/6.77/10.12 → 6.81/6.70/10.08 | 617 → 617 |
| item `edit::target`; 1, 30 | 211.159 / 2.279 | 3.90/6.43/10.65 → 3.90/6.43/10.65 | 171.450 / 1.515 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 1,232 → 1,232 |
| slice `edit::target`; 1, 30 | 178.918 / 4.376 | 3.90/6.43/10.65 → 3.90/6.43/10.65 | 182.845 / 2.971 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 1,352 → 1,352 |
| slice `m0::d1::f0`; 2, 30 | 191.659 / 18.592 | 3.90/6.43/10.65 → 3.90/6.43/10.65 | 186.534 / 12.619 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 2,431 → 2,431 |
| uses `edit::target`; 1, 30 | 165.272 / 2.384 | 3.90/6.43/10.65 → 3.90/6.39/10.61 | 173.674 / 2.620 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 2,020 → 2,020 |
| callers `edit::target`; 1, 30 | 196.604 / 2.868 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 174.081 / 2.282 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 1,645 → 1,645 |
| callers `edit::target`; 3, 30 | 185.556 / 11.609 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 181.308 / 8.744 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 5,360 → 5,396 |
| callees `main`; 1, 30 | 171.625 / 1.190 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 177.901 / 1.022 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 617 → 617 |
| callees `main`; 3, 30 | 189.309 / 10.935 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 174.857 / 8.749 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 5,369 → 5,400 |
| impls `m0::d1::Record`; 1, 30 | 173.054 / 2.339 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 168.207 / 1.369 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 590 → 590 |
| impls `std::iter::IntoIterator`; 1, 30 | 182.613 / 9.269 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 181.182 / 6.749 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 6,067 → 6,067 |
| instances `m2::d1::f141` → `m100::f2264`; 1, 30 | 207.978 / 1.934 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 177.413 / 1.244 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 1,066 → 1,064 |
| type `edit::target::param:value`; 1, 30 | 173.528 / 0.976 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 167.252 / 0.784 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 594 → 594 |
| type `m0::d1::Record`; 1, 30 | 180.677 / 1.142 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 162.650 / 1.275 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 793 → 793 |
| layout `m0::d1::Record`; 1, 30 | 174.295 / 1.200 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 171.301 / 0.925 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 762 → 762 |
| authority `main`; 1, 30 | 176.320 / 1.485 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 178.768 / 0.688 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 569 → 569 |
| authority `edit::target`; 1, 30 | 173.675 / 0.925 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 171.976 / 0.939 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 593 → 593 |
| dependents `edit::target`; 1, 30 | 185.205 / 5.017 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 177.341 / 6.748 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 2,042 → 2,042 |
| dependents `edit::target`; 3, 30 | 218.155 / 9.959 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 257.272 / 8.240 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 3,980 → 3,980 |
| outline `crate`; 1, 3 | 169.567 / 0.906 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 174.667 / 1.337 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 1,105 → 1,172 |
| outline continuation `crate`; 1, 3 | 180.759 / 0.944 | 3.90/6.39/10.61 → 3.90/6.39/10.61 | 170.790 / 1.315 | 6.81/6.70/10.08 → 6.81/6.70/10.08 | 1,070 → 1,172 |

All 46 command wall times exceed 100 ms. Their median wall times are 180.677 ms
at 10k and 174.857 ms at 100k; median index lookup times are 2.339 and 1.515 ms.
These are summaries of the load-paired rows above, not additional measurements.
The median reply is 1,232 bytes at both rungs. The TSV retains exact producer
hashing, internal totals, page/fact counts, CPU, RSS and reply digests for every
command. The 257.272 ms 100k dependent query remains in the table; it is not
replaced by a faster repetition or assigned an unmeasured cause.

Matched-identity command-wall exponents range from -0.0905 to 0.0716 across
these two observations. This supports bounded retrieval at the measured sizes,
while host variation and different returned fact counts prevent an asymptotic
claim. For example, the root outline grows from 13 to 30 facts and correspondingly
reads more pages. Exact executable authentication remains the dominant fixed
cost. The independent 100 ms requirement remains unmet.

### Exponents and remaining walls

| Cost, 10k → 100k | Wall exponent | CPU exponent | RSS exponent |
| --- | ---: | ---: | ---: |
| Ordinary cold build | 1.0117 | 0.9617 | 0.7988 |
| Ordinary unchanged | 0.3129 | 0.3259 | 0.4375 |
| Index after ordinary cold | 0.9895 | 0.9919 | 0.8584 |
| Unchanged indexed build | 0.1761 | 0.2009 | 0.5229 |
| Body transaction | 0.9495 | 0.9589 | 0.8653 |
| Body build after transaction | 1.0282 | 1.0343 | 0.8241 |
| Body no-store control | 1.0187 | 1.0183 | 0.8362 |
| Signature/body transaction | 1.0135 | 1.0232 | 0.8693 |
| Signature build after transaction | 1.0092 | 1.0150 | 0.8559 |
| Signature no-store control | 0.9978 | 1.0023 | 0.8636 |
| Rename | 0.9948 | 0.9989 | 0.8880 |

The ordinary cold CPU constant at 100k is 134.6 microseconds per generated line,
with 6.9474 KiB peak RSS per line. Index construction after the ordinary cold
build costs 1.068 ms CPU per line and 26.70368 KiB peak RSS per line, retaining
6,137.20812 bytes per line. These constants divide the load-paired rows above
and include fixed source-library/runtime work. Two successful rungs do not
establish behavior at 1M or 10M.

The later post-transaction body build reconstructs exactly one frontend
definition and one IR function, with 1.436 ms in changed IR construction.
It reuses 4,684 frontend definitions, all 4,209 checker verdicts already
available after the transaction, and 4,203 native fragments. The elapsed build
still reaches 11.63 seconds: store I/O is 5,667.465 ms, parsing 2,427.832 ms,
checkpoint restore 946.175 ms, keys/hashes 912.469 ms and type bookkeeping
647.251 ms, all within load 6.87/6.70/9.99 → 7.20/6.78/9.98.
The preceding body transaction itself costs 22.08 seconds in its separate
load window shown above. Neither cost follows only the changed body.

The eight-caller signature transaction is followed by reconstruction of all
4,685 frontend definitions and all 4,209 IR functions; no native fragment is
reused. Checker verdict reuse in that build comes after the transaction has
already admitted the changed program. It does not show that the original
signature's dependents alone were invalidated. Its store I/O costs 5,239.285 ms,
IR construction 3,162.036 ms, type work 3,055.058 ms and parsing 2,263.179 ms,
within load 7.97/7.13/9.87 → 7.44/7.06/9.80.

The first measured walls are therefore unchanged in kind: whole-program
parse/checkpoint/store work for a body edit, global signature invalidation for
frontend/native reuse, and whole-program catalog/index construction. The
authenticated questions already read a small bounded answer at both successful
sizes, but exact executable hashing keeps their command latency above the
target. Rename and both transactions have approximately linear wall exponents
despite a fixed eight-site target.

The checking-unit recommendation remains independently authenticated definition
and instance records with checked dependency interfaces, plus source-file-local
syntax records. The measured index memory and store footprint strengthen that
recommendation; they do not turn an unimplemented unit boundary into a completed
feature. The original 1M refusal, unrun 10M rung and separately labelled
extrapolation stay the top-rung evidence. Neither size-independent edits nor
the 100 ms question target is declared complete.
