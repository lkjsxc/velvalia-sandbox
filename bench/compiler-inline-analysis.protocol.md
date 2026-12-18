# Callee analysis in the bottom-up inliner

[The inliner](../src/optimizer.vva) uses first use, last use and address taking
from the original caller. Its only query about the callee's uses is whether an
argument or direct result has its address taken. Keep just those flags from
the ordinary operand visitor. Each invocation owns an array indexed by function.
Replacing a function clears its entry and advances the generation before
publishing the new body and locals. Final eligibility is still computed on the
published version. The first expansion builds the flags lazily. A zero
limit, an invalid call index or an empty initial set of possible
expansions returns before allocating slots.

Every caller is visited once, in ready order or in the ascending fallback.
An eligible callee precedes every such caller. Calls copied by expansion are
never revisited. Thus each original incoming direct edge to an eligible callee
accounts for one use, including duplicates and calls from blocked functions.
The last use retires the entry. A future policy that can skip an eligible site
must revisit this accounting. Metadata is linear in function count. Live flags
sum to the final local counts of analyzed callees with uses outstanding.

Starting from identical graphs, each site sees the same caller and the same
final callee as the uncached pass. Its flags come from that exact version.
The unchanged local mapping and append steps therefore produce the same body,
local mutability, source sites and next eligibility. This argument applies
through the fallback, which never publishes eligibility. The checker still
decides whether the candidate can be used.

## Reproduce

Use a clean worktree and the unchanged seed from
`e597fad99463f97bd5ae608f779e407e62e41b36`. Run from the repository root.
The frozen source is an application compiled by both producers at the same paths.

```sh
set -eu
base=e597fad99463f97bd5ae608f779e407e62e41b36
mkdir -p target
d=$(mktemp -d target/inline.XXXXXX)
out=$PWD/$d
mkdir "$d/base"
git archive "$base" src library | tar -xf - -C "$d/base"
git show "${base}:seed/velvalia.gz" | gzip -dc > "$d/parent"
chmod +x "$d/parent"
sh tools/bootstrap.sh
cp target/velvalia "$d/candidate"
(
  cd "$d/base"
  set -- src/main.vva --library-dir library --runtime-source library/runtime.vva \
    --inline-limit 64 --no-store
  "$out/parent" ir "$@" -o "$out/compiler.vvair"
  for producer in parent candidate
  do
    "$out/$producer" build "$@" --stats -o "$out/image"
    cmp "$out/image" "$out/parent"
  done
)
bench=bench/compiler-inline-analysis
python3 "$bench/fixtures.py" "$d/graphs"
python3 "$bench/stage.py" "$d/parent" "$base" "$d/hosts"
"$d/hosts/compare" 0 64 < "$d/compiler.vvair"
for input in "$d"/graphs/*.vvair
do
  echo "$input"
  "$d/hosts/compare" 0 2 3 7 8 12 13 64 < "$input"
done
{ cat "$d/graphs/forward0.vvair"; printf '\0'; cat "$d/graphs/forward1.vvair"; } |
  "$d/hosts/compare" 64
{ cat "$d/graphs/mixed0.vvair"; printf '\0'; cat "$d/graphs/mixed1.vvair"
  printf '\0'; cat "$d/graphs/mixed0.vvair"; } | "$d/hosts/compare" 11 12
mkdir "$d/http_parse-source"
cp bench/http_parse.vva "$d/http_parse-source/main.vva"
cp bench/common.vva library/http_protocol.vva "$d/http_parse-source/"
for work in http_parse string_map
do
  source=bench/string_map.vva
  if [ "$work" = http_parse ]; then source="$d/http_parse-source/main.vva"; fi
  for producer in parent candidate
  do
    "$d/$producer" ir "$source" --library-dir library --runtime-source library/runtime.vva \
      --inline-limit 64 --no-store -o "$d/$work-$producer.vvair"
  done
  cmp "$d/$work-parent.vvair" "$d/$work-candidate.vvair"
  "$d/hosts/compare" 0 64 < "$d/$work-parent.vvair"
done
```

[The staging script](compiler-inline-analysis/stage.py) derives the compiler
modules with [the harness closure tool](../tools/harness-closure.sh) and
instruments two private source copies for
[the comparison host](compiler-inline-analysis/compare.vva). That host
requires equality of the entire optional program before rechecking, ordered
caller/instruction/callee/generation records, directness, every local mapping,
and every addressed vector. It counts actual constructor entries, independently
tracks versions and incoming uses, and requires zero live flags at return.
The columns are limit, rewritten functions, expansions, then three triples
of constructors, instructions and locals for the common caller work, baseline
callee work and cached callee work, followed by retirements and peak live flags.
Each expansion is a lookup. Misses and retirements must equal the number of
distinct expanded versions. Hits are expansions minus misses.

For the [fixtures](compiler-inline-analysis/fixtures.py), use `--entry probe`
with `build` and `run`. Original admission refuses `duplicate` and `invalid`.
The overflow and trap cases fail in `callee.vva` at line 23. The other entries
return 42. Compare ordinary images separately from profiled images. Build
both producers' outputs to the same path with `--profile --profile-ir PATH`
to compare the selected program after rechecking and fallback. Save copies
before overwriting. Compare native execution against `--engine interpreter`
on the original input.

The two forwarding inputs change only the roots of two borrows in
equal-sized functions. In `forward0`, expanding both calls in `mid` grows
its local count from three to nine. The new borrow roots are locals 3
and 6. Padding the old flags with false therefore changes the projection
without changing the mapping. Every addressed callee local gets a fresh
slot, and the original parameters and direct return retain their indices.
Compare the flags themselves to catch this case. Substituting the other
equal-sized function's flags does change the mapping and can survive
rechecking with different selected IR and native bytes.

The two mixed inputs mix ready and fallback visits. Leaves 0 and 1 have
the same layout and borrow opposite roots. Function 2 has a precondition
and is never expanded. Functions 5 and 6 are recursive and blocked, yet
consume uses of their acyclic callees. Function 3 passes its own parameter
to leaf 0. Swapping the roots in `mixed1` leaves it with nine locals
instead of eight after expansion, so expanding both leaves there costs 12
instead of 11. Both hosts must report five rewritten functions at 11 and
12, with 16 then 16 expansions for `mixed0` and 12 then 16 for `mixed1`.
Cached callee analyses are 3 at both limits for `mixed0` and 2 then 3 for
`mixed1`. All entries retire. Feeding `mixed0`, `mixed1` and `mixed0` to
one process must repeat the first rows. A private copy that substitutes
the other leaf's flags fails the host at 11 on the expansion count and at
12 and 64 on the program. These inputs have no `probe` entry and are not
counted below.

In private mutation runs, clearing either the addressed parameter or
direct result flag also changed the selected program and image despite
successful rechecking. Changing a copied trap's column preserved the
printed line while changing both artifacts. Deduplicating incoming edges
failed the checked subtraction on a repeated call.

## Frozen compiler observations

The baseline and candidate optimizer Git blobs are `32da2d4e` and
`4d2651bf`. With the explicit limit of 64, the original compiler IR has
29,493 functions and 2,436,636 instructions. All 105,576 expansions and
18,844 caller rewrites agree. The cache eliminates 87,190 constructions
(82.59% of callee analyses and 70.08% of all uses analyses).

| Work | Baseline | Cached |
| --- | ---: | ---: |
| Caller constructions | 18,844 | 18,844 |
| Caller instructions visited | 2,122,264 | 2,122,264 |
| Caller locals analyzed | 1,108,580 | 1,108,580 |
| Callee constructions | 105,576 | 18,386 |
| Callee instructions visited | 2,454,371 | 420,282 |
| Callee locals analyzed | 1,512,312 | 258,939 |

All 18,386 entries retired. At peak, all slots together held 25,389
logical flags. This excludes vector capacity and allocator overhead.

The comparison passed 126 rows across 15 synthetic inputs at eight limits
and three real workloads at limits 0 and 64. At zero there were no
constructions. Selected controls at 64 show the dependence on call reuse.

| Workload | Callee analyses before | After | Peak flags |
| --- | ---: | ---: | ---: |
| HTTP parser | 253 | 67 | 188 |
| String-map | 98 | 49 | 195 |
| Repeated leaf | 4,096 | 1 | 2 |
| Large local table | 512 | 1 | 128 |
| All distinct | 512 | 512 | 2 |
| Growing chain | 368 | 123 | 3,933 |
| Fan-in and fan-out | 4,224 | 128 | 256 |
| Cycles with acyclic leaf | 6 | 1 | 2 |

In paired builds of the focused graphs and benchmark applications there
were 33 input and limit combinations. Each ran with and without profiling.
The producers agreed on 38 accepted rewrites, 24 cases with no rewrite
and four refusals before optimization. All 62 emitted images and the 31
profiled selections matched exactly. The direct leaf first inlines at 3
and the multiple-return callee at 13. The trap and overflow cases retained
`R0016` and `R0001` at `callee.vva:23` on both engines.

Two calls to the same edited helper also matched on the private store
routes. Both producers reused two warm fragments, one after the edit and
two on replay, excluding image hits. The ordinary image hit bypassed
inlining. The selected programs and images changed together with the
result, from 42 to 44.

The small HTTP and String-map runs agreed with the original interpreter
at limits 0 and 64. Their full runs returned `40100000` and
`404003134370447142` respectively. Rust builds of both applications at
optimization levels 0 and 3 agreed on both input sizes.

Both compilers reject the frozen rewrite and retain the checked original.
Private copies of the driver recorded the same 15 `E_BORROW` and two
`E_SEAL` messages. The profiled builds selected the original 84,194,726
bytes of IR text and emitted identical images. The pre-check comparison
matters because fallback can hide candidate differences.
For the unprofiled digest below, serialize
`checked.native().program()` with `ir_binary::write` in the build path just
before remembering the image in a private build of each producer.

| Artifact | SHA-256 |
| --- | --- |
| Frozen original velvalia IR text | `7a496fca7e82621cb07c4c52625d29e81f1f4c1b8a5a0e8539d24a1cea690e47` |
| Unprofiled selected program from `ir_binary::write` | `b33935b2e0455e934a11ffb587767ba9f1f7ec42703137678e3ca6ab4d067a31` |
| Frozen native compiler from either producer | `577394606fc9cbf2766b54e943fb42c6838f6f58654cb77d6c55da4776d57fef` |
| Candidate built from its own source | `323e3759b61909c6d38ad68da7c344bc63827ef251eb7c725ef785b2b261bc9a` |

## Timing method

[The timing host](compiler-inline-analysis/time.vva) builds once per
unmodified optimizer. Feed it the same original input as the comparison host.
Arguments are limit and repetitions. It reports limit, repetitions, total
nanoseconds inside `inline`, rewritten functions and expansions. Parsing and
dropping the returned program are outside the timed interval.

```sh
for order in 'parent candidate' 'parent candidate' 'candidate parent' \
             'parent candidate' 'candidate parent' 'parent candidate' 'candidate parent'
do
  for producer in $order
  do
    "$d/hosts/time-$producer" 64 1 < "$d/compiler.vvair"
  done
done
```

Use the first pair to warm up. For complete commands time the frozen
`build` above without `--stats`, on one reserved CPU in the same order.
Include process startup through exit and check bytes separately after
each run. For HTTP and String-map use [the benchmark input sizes](run.sh),
stage the HTTP sources together and compare the small runs to the interpreter.

### Reading the measurements

[Paired times](compiler-inline-analysis/timings.tsv) include every warmup
(pair 0) and measurement. A is the parent and B the cached pass. Each
workload used alternating AB and BA pairs on one reserved logical CPU on
a Linux x86-64 Ryzen 9 9955HX host. Its SMT sibling was reserved too.
Other cores were shared. Both full transform cohorts used the same CPU.
The repeat increased the number of iterations for short transforms to
reduce timer noise. For each transform row run the two timing hosts above
with that row's limit and repetition count. Divide the recorded total
nanoseconds by repetitions before averaging times.

Each complete build uses `--no-store` at a fixed path. Remove the previous
output before timing and verify the bytes afterwards. Execution rows time
a separate run of the emitted image. For the frozen compiler, use
`run forward0.vvair --entry probe --engine interpreter --inline-limit 64 --no-store`.
Both images print 42.
HTTP runs with `200000 7` and String-map with `500000 4096 7`. Peak RSS
is the child's Linux `wait4` high-water mark for the whole process,
including parsing in the timing host. For small processes, the launcher
sets a floor near 19 MiB.

Exclude only pair 0 of each cohort. Compute the cached/parent ratio
within each measured pair, then take the arithmetic mean, median and
range. The nominal 95% intervals use the mean paired ratio plus or
minus the Student t critical value times its sample standard error.
Shared host load and serial observations limit this estimate.

### Results at limit 64

The table combines matching observations across cohorts. The two full
transform cohorts each contributed six measured pairs per case. The
frozen compiler build and each initial synthetic build used six pairs.
Another 24 pairs for each application build and the all-distinct case
check sensitivity to high variance. The file includes 414 measured
pairs and 51 warmups across all limits, including execution controls.

| Work | Pairs | Before (ms) | After (ms) | Mean ratio | Median | Range | 95% interval |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Compiler inline | 12 | 2,564.628 | 2,215.042 | 0.867 | 0.842 | 0.777–0.999 | 0.819–0.916 |
| Compiler build | 6 | 236,477.965 | 225,887.498 | 0.956 | 0.964 | 0.888–1.009 | 0.904–1.007 |
| HTTP inline | 12 | 6.037 | 5.296 | 0.885 | 0.873 | 0.699–1.157 | 0.796–0.974 |
| HTTP build | 36 | 1,541.905 | 1,568.662 | 1.031 | 1.026 | 0.695–1.438 | 0.978–1.083 |
| String-map inline | 12 | 2.006 | 1.740 | 0.876 | 0.907 | 0.676–1.055 | 0.808–0.944 |
| String-map build | 36 | 1,363.655 | 1,393.744 | 1.032 | 1.025 | 0.744–1.392 | 0.979–1.085 |
| All distinct inline | 36 | 1.159 | 1.266 | 1.097 | 1.059 | 0.887–2.261 | 1.023–1.171 |
| All distinct build | 30 | 51.085 | 50.521 | 1.004 | 1.002 | 0.634–1.409 | 0.932–1.076 |

The frozen compiler transform improved in all 12 pairs. Its mean peak
process RSS rose from 1,791,990 to 1,798,436 KiB. For the complete
compiler build the means were 2,563,357 and 2,565,964 KiB. These are
process totals. The logical cache peak above counts only live flags.

Keep the cache for the reduction in repeated analysis. When every callee
is distinct there are no hits and the slot bookkeeping costs time. In
that control the median transform ratio was 1.059. One pair reached
2.261 with 1.672 s wall time and 0.758 s child CPU for the cached host.
The extra 24 pairs alone had a mean ratio of 1.043.

The complete build intervals include 1 for every workload in the table.
The application build means rose slightly and small regressions remain
possible. A single instrumented diagnostic pair measured 82.88 and
80.88 s inside candidate checking, which still dominates the inliner.
The driver's `check_optimized_ms` excludes the nested checking work.
Do not attribute the complete compiler build difference to the roughly
0.35 s saved inside the transform. Execution used identical images.
