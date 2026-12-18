# Checking a cold gate at two inlining limits

One worker can parse, resolve and elaborate a case once, then check and
run it under both inlining policies. On 2026-12-13 and 14 JST the two
affected suites took **44.2% less wall time and 44.5% less CPU** with
this change. The full gate finished 40 minutes earlier.

| Scope, both limits combined | Wall before (s) | Wall after (s) | CPU before (s) | CPU after (s) |
| --- | ---: | ---: | ---: | ---: |
| Conformance | 2,389.858 | 1,325.293 | 9,085.589 | 4,988.551 |
| Generated cases and references | 757.040 | 431.814 | 2,922.731 | 1,674.220 |
| Both suites | 3,146.898 | 1,757.107 | 12,008.320 | 6,662.771 |
| Remaining work | 8,721.602 | 7,710.633 | 26,770.560 | 23,650.049 |
| Full gate | 11,868.50 | 9,467.74 | 38,778.88 | 30,312.82 |

This is one pair of instrumented runs with empty stores, the same seed,
four workers on CPUs 6–9 and the hosted watchdog scale. The whole gate
used 20.2% less wall time and 21.8% less CPU. Other suites also varied
on this shared host. Only the two paired suites directly remove repeated
front-end work. The store suite added mutation controls and rose from
187.402 to 214.878 s wall. Peak RSS rose from 2,599,604 to 2,606,224 KiB.

Of 5,082 expectation roots, 4,544 ran at both limits. The pairs shared
2,921 conformance and 1,190 generated front ends. The second compile
intervals fell from 5,803.634 to 316.110 summed worker seconds.
Loading and parsing, resolution and typing still took 5,832.954 of the
paired workers' 6,820.465 seconds. Measuring repeated library work across
different roots is the next useful experiment.

## Verification

Both gates ran all 10,538 requests fresh. The 9,626 expectation records
matched exactly, including 3,651 refusals, 5,975 original programs,
2,128 optimized programs, 5,817 round-trip images and 5,750 executed
images. The two engines returned 19,226 passing and 26 pending observations
on each schedule. The two affected suites rechecked 60,593 bodies and
reused 12,455 exact local body proofs on each schedule. Both rejected
43 optimizer candidates. The 128 fixed mutants produced zero findings.

The other requests covered 100 matching toolchain records and 812 closed
cases. All 27 unchanged closed receipts and 14 unchanged products matched.
The 28-contract bundle imports the edited test runner. Its IR, image and
authority report changed with that input. Building each version with both
compilers reproduced all four products, including the runner, and the
complete execution receipt for each input.

| SHA-256 | Digest |
| --- | --- |
| Stored seed archive | `ab88023902df1d940f98caba93578548cc753f7cac524dfb405dff9b932c475b` |
| Traced compiler before | `69ad424c5bc111b783f83ed4d622efe0e9875aa7e53327ec3d11b001d99e58b0` |
| Traced compiler after | `a4abb446c212220d5e4ee5b778f5281d439202bf8af3d3f4253aaccd9d70ecb8` |
| Both expectation manifests | `106585ce0f9555afbf002b1a1c33d49c5bca3ce0bbf89aee71aae1a728de52e5` |
| Both toolchain manifests | `f42e63ba91da603f3b19f12ea5e47b0fe9614c83cfe3f224743d39f311de66a9` |

## Request lifetime

The measurement uses the gate and cases at
`f24afcf5524335bc3f729a8fabab389da06777e9`. The ordinary invocation reads
the same case under each of two policies in separate batches. The paired
invocation gives each batch row both policies. A row belongs to one compiler
process, one command and entry, one configuration and one input snapshot.
Only the inline limit changes. An original program is cloned and submitted
to the checker again. A diagnostic from before that submission can be shared
when the input transaction succeeded. A rejection from the IR checker is checked twice.
Errors from input I/O and failed transaction guards cannot supply a result
for the second policy.

A row ends after both policies. The authenticated store still looks up the
producer, request (including limit) and input closure independently for each.
An already warm policy cannot satisfy the other request. For cold inputs
each policy keeps the original interpreter, selected native image, optimizer
recheck and fallback, IR and native byte round trips, engine comparison and
reference at that limit. The two limits have separate observation indices.
The parent requires one observation per requested engine in order.

The store suite changes an imported return value from 42 to 43 without
changing the root or the byte count. Only that pair must miss. Both engines
must report 43 at both limits. Separate controls warm one limit at a time
and edit only a reference, requiring both reference comparisons to fail.
The ten-descriptor resource test closes inherited timer and job descriptors
before setting its limit on both sides of the measurement.

## Reproduce

Use a Linux host with four available CPUs, Python 3.11 or newer, GNU time
and the ordinary gate dependencies. From a checkout containing this report,
pick the CPU set for the host and run both sides sequentially. The two
disposable worktrees and result directory retain the traces for inspection.

```bash
set -euo pipefail
proof=$PWD/bench/gate-cost
change=$(git log -1 --diff-filter=A --format=%H -- bench/gate-cost/measure.sh)
base=f24afcf5524335bc3f729a8fabab389da06777e9
raw=$(mktemp -d)
cpus=6-9
for side in before after; do
    git worktree add --detach "$raw/tree-$side" "$base"
    (cd "$raw/tree-$side" && taskset -c "$cpus" bash "$proof/measure.sh" "$side" "$change" "$raw")
done
python3 "$proof/compare.py" "$raw" > "$raw/suites.tsv"
python3 "$proof/summary.py" "$raw" > "$raw/summary.tsv"
bash "$proof/closed.sh" "$raw"
```

The measurement script applies the gate change to the frozen parent. This
keeps later checker and corpus changes out of the timing. The script adds
identical trace sites to each compiler and gives the temporary library test
one exclusively created path. That path appears in located IR and native
bytes. Its source digest is taken before cleanup. The other roots are
hashed before changing either worktree or its generated inputs.

The comparison checks the parent, seed, CPU set, request and toolchain
manifests, mutation verdicts and each worker's ordered requests at each
policy. It also checks the exact output streams of the seven workers
whose route indices stay unchanged. The suite order and shared setup must
match after folding the two inline-64 suites into their default runs.
The comparison counts passed and pending observations separately. For
each paired suite the two previous runs must sum to the same number of
requests, rechecked and locally reused bodies, inlined calls and functions,
and accepted and rejected optimizer candidates.

The 28-contract closed root includes the changed `src/test_runner.vva`.
Its IR contains the changed worker functions and source locations,
including the line of `closed_contracts`. The comparison prints the digests
for that bundle and requires exact equality of the other 27 receipts and
14 products.
The final command reconstructs each actual input and builds it with the
opposite compiler. For each input, it checks the runner, IR, image, authority
report and execution receipt against the original gate. No locations or
bytes are stripped.

The [suite table](suites.tsv) leaves a dash where a policy now runs inside
its paired suite. The two baseline measurements stay separate. The
[summary](summary.tsv) combines both limits for each affected suite.
The paired suites reserve all four slots, so their wall times add. The
rest of the gate includes orchestration and unrelated work. CPU counts
user and system seconds. Peak RSS is the largest process value from GNU
time. It does not sum memory across concurrent workers.

Each capture has a per-suite wall and process CPU table, a worker phase
table and a row per request with root digest and compile duration. The
compile interval includes IR checking and selection. The second compile
interval covers only the explicit limit. These intervals overlap with
the worker phases. Phase times are summed worker wall seconds. They
overlap across workers. Parent comparison is measured separately and
includes decoding and checking observations. The expectations group
includes the paired suites plus diagnostics, references and semantic cases.
Toolchain batches have their own group.
The timing covers the stored-seed bootstrap and test suites. Trace setup,
copying results and collecting the tables occur outside the timer.

The artifact manifest includes policy, mode, path, root digest, located
refusal or original IR, accepted optimized IR, emitted and executed image
digests, hashes of the encoded outcomes and multiplicity. Round-trip
emission has no result descriptor. Execution reserves descriptor 3 for
the scalar result or trap. Compare each image with its counterpart from
the other schedule. Every run needs both images, and the optimized IR
count must match the number of accepted inlining candidates. The toolchain
manifest also binds the request and read closure. The closed suites supply checked
closure digests and rerun counts. The collector records the runner, IR,
images and authority files under `target/gate/closed`. Keep large captures
outside the repository.
