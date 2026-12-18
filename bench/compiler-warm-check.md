# Warm re-check of one implementation body

## Definition replay and unspecialized bodies (2026-12-13)

The [current protocol](compiler-warm-check.protocol.md) checks source
`bb4bc3ae29229780dcd5db43b3240e8bebadb6db` with stored-seed fixed point
`67757fce99cf0d705756e1b6fcd08094b14f9160a2900b9b34d2b1dd585f1c87`.
Each cell is one process on a shared Linux x86-64 host with source and stores
on tmpfs. Only the store is cold. Load varies, so the times describe this
run and cannot establish a speed change from earlier revisions.

Two runs agreed on counts and exit status in all 32 timed checks, including
four ceiling refusals. The table gives the second run. Its subsequent untimed
index build reached the 900 s watchdog. The protocol now allows extra time
for that control. Counts in the last three columns describe the warm edit.
Each method row changes the same literal in `Counter::count`. The unused
variants replace the only call with a field read.

| Root | Cold base (s) | Warm base (s) | Warm edit (s) | Cold edit (s) | Definitions fresh / reused | Functions rebuilt | IR bodies checked |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| document | 2.44 | 1.63 | 1.73 | 2.38 | 2036 / 0 | 104 | 104 |
| document-units | 3.86 | 0.83 | 2.48 | 3.47 | — | — | — |
| compiler | 179.08 | 72.70 | 77.26 | 163.64 | 1 / 7883 | 1 | 29228 |
| generic | 1.75 | 0.64 | 1.32 | 2.12 | 2013 / 0 | 2 | 2 |
| generic-unused | 2.07 | 0.73 | 1.72 | 1.86 | 2013 / 0 | 1 | 1 |
| plain | 1.86 | 0.92 | 0.85 | 1.66 | 1 / 2012 | 1 | 2 |
| plain-unused | 2.13 | 0.74 | 1.61 | 2.23 | 2013 / 0 | 1 | 1 |

The unchanged warm checks reused all 2,013 definitions in each method
case. After an edit only the called plain method replayed incrementally.
The [frontend](../src/elaborate/incremental.vva) excludes generic methods
and requires a saved instance for a changed plain method. Neither unused
method produced an instance. Each edit left the exported `probe` unchanged.
An invalid addition in either unused method still failed at its definition
with `E_TYPE` on warm and cold checks.

Each process can replay frontend work from disk. It starts without a prior
checked program, so the independent checker verifies every IR body even on
an unchanged warm check. The historical proof reuse counts below apply to
their original producers. The unit route separately counts authenticated
unit admissions.

The compiler edit reused 361 of 362 parsed files. Its measured frontend
phases took 2.176 s and the body checker took 69.738 s. Peak RSS was
1,458,468 KiB. Load averages went from 10.11/14.53/14.98 to 10.50/13.73/14.67.
The 83,686,665-byte warm and cold exports matched. Only instructions in
`check::driver::Stats::finish` differed from the original.

For the document edit the frontend reused 51 of 52 parsed files and
elaborated all 2,036 definitions. Splitting the same document at `revise`
checked only `revision` and reused `app`. Widening the trait slot ceiling
failed on both routes with warm and empty stores.

## Historical one-body comparison

A same-shape edit to `driver::Stats::finish` took 9.52 s from a warm store,
down from 42.03 s for the matched baseline on the same host. The frontend
rebuilt one definition and the independent checker rechecked one IR body.
The target was at most 15 s.

### Measurements

Both producers checked source revision `9c8db30f920aed6fd647877e6d74f35a3cb3a2f8`
with the source workspace and stores on tmpfs. The baseline producer SHA-256
is `97ae1ad79afcb117ad9eb731af97e286377b663e8640e6457428ce371c338405`.
The candidate at `020020948dd71f8e6a83ad507c2aa162289e777b` is 53,627,791 bytes
and has SHA-256 `9f7b191cc3ee3fc709fb1e72602bede0c038a250e70aef4bb38dc1ee11aad5ea`.
The compiler and document IR exports are 64,862,589 and 131,393 bytes
respectively in each admitted variant.
Each cell is one invocation on the shared Linux x86-64 host. Loads varied
between runs, and the table records all three load averages.

| Baseline compiler sample | Wall (s) | Peak RSS (KiB) | Frontend definitions | IR bodies checked / reused | Load 1/5/15 min before → after |
| --- | ---: | ---: | ---: | ---: | --- |
| base-cold | 51.20 | 1573444 | 6498 | 23298 / 0 | 6.69 5.91 7.46 → 5.79 5.82 7.35 |
| base-warm | 6.78 | 1211504 | 0 | 0 / 23298 | 5.79 5.82 7.35 → 5.65 5.79 7.33 |
| body-warm | 42.03 | 1604220 | 6498 | 1 / 23297 | 5.65 5.79 7.33 → 6.10 5.88 7.29 |
| body-cold | 51.25 | 1605468 | 6498 | 23298 / 0 | 6.10 5.88 7.29 → 6.15 5.91 7.22 |

| Candidate route | Sample | Wall (s) | Peak RSS (KiB) | Frontend definitions | IR bodies checked / reused | Units checked / reused | Load 1/5/15 min before → after |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| document | base-cold | 1.24 | 106000 | 1750 | 103 / 0 | — | 5.75 6.68 7.21 → 5.75 6.68 7.21 |
| document | base-warm | 1.29 | 105836 | 1750 | 0 / 103 | — | 5.75 6.68 7.21 → 5.75 6.68 7.21 |
| document | body-warm | 1.47 | 106884 | 1750 | 1 / 102 | — | 5.75 6.68 7.21 → 6.42 6.81 7.25 |
| document | body-cold | 1.53 | 105300 | 1750 | 103 / 0 | — | 6.42 6.81 7.25 → 6.42 6.81 7.25 |
| document | contract-warm (refused) | 1.33 | 128744 | 1750 | 103 / 0 | — | 6.42 6.81 7.25 → 6.42 6.81 7.25 |
| document | contract-cold (refused) | 1.65 | 129040 | 1750 | 103 / 0 | — | 6.42 6.81 7.25 → 6.86 6.89 7.27 |
| document-units | base-cold | 2.14 | 98956 | — | — | 2 / 0 | 6.86 6.89 7.27 → 6.86 6.89 7.27 |
| document-units | base-warm | 0.71 | 9268 | — | — | 0 / 2 | 6.86 6.89 7.27 → 6.86 6.89 7.27 |
| document-units | body-warm | 1.59 | 82928 | — | — | 1 / 1 | 6.86 6.89 7.27 → 7.03 6.93 7.28 |
| document-units | body-cold | 1.98 | 98468 | — | — | 2 / 0 | 7.03 6.93 7.28 → 7.03 6.93 7.28 |
| document-units | contract-warm (refused) | 1.52 | 81972 | — | — | — | 7.03 6.93 7.28 → 7.03 6.93 7.28 |
| document-units | contract-cold (refused) | 1.32 | 83452 | — | — | — | 7.03 6.93 7.28 → 7.03 6.93 7.28 |
| compiler | base-cold | 61.22 | 1475272 | 6498 | 23298 / 0 | — | 7.03 6.93 7.28 → 8.49 7.36 7.41 |
| compiler | base-warm | 8.62 | 1112972 | 0 | 0 / 23298 | — | 8.49 7.36 7.41 → 8.77 7.43 7.43 |
| compiler | body-warm | 9.52 | 1184016 | 1 | 1 / 23297 | — | 8.77 7.43 7.43 → 8.88 7.50 7.45 |
| compiler | body-cold | 60.76 | 1515120 | 6498 | 23298 / 0 | — | 8.88 7.50 7.45 → 8.93 7.81 7.57 |
| generic | base-cold | 1.33 | 98872 | 1727 | 2 / 0 | — | 8.93 7.81 7.57 → 8.93 7.81 7.57 |
| generic | base-warm | 1.11 | 83764 | 0 | 0 / 2 | — | 8.93 7.81 7.57 → 8.93 7.81 7.57 |
| generic | body-warm | 1.48 | 99484 | 1727 | 1 / 1 | — | 8.93 7.81 7.57 → 8.93 7.81 7.57 |
| generic | body-cold | 1.21 | 98124 | 1727 | 2 / 0 | — | 8.93 7.81 7.57 → 8.93 7.83 7.57 |

The compiler body edit cut warm wall time by 77.3%. The measured frontend
phases went from 38.777 s to 4.315 s, and the independent checker spent
0.242 s in its body phase. In the historical run under higher shared load,
the same warm edit took 50.21 s and the cold edit took 62.70 s.

## Declared authority as a unit contract

The authority-edit specimen adds `output.write(b"")` to `revise` under an unchanged
`stdout_write` ceiling. Its source document is from
`cf02bbe582012d736c6a783c26855c9cb8634aab`; the producer SHA-256 is
`065f65cdabc3e3537f40a0e58b2e01963eded85c310d6cf071012994dcc4ce25`.
This is a separate sample on the shared Linux x86-64 host with source and store
on tmpfs, taken on 2026-12-01. The cold setup checked both units; the unchanged
warm setup reused both.

| Route | Edit | Wall (s) | Peak RSS (KiB) | Units checked / reused | Load 1/5/15 min before → after |
| --- | --- | ---: | ---: | ---: | --- |
| document-units | Host operation added inside the declared ceiling | 1.24 | 75088 | 1 / 1 | 4.85 4.85 6.33 → 4.85 4.85 6.33 |

The changed `revision` body is checked and its new object is linked; `app` reuses
its checked interface and object. Both source engines and both linked unit
variants match the committed document output. The focused suite separately
pins byte-identical semantic interface identity, refusals for exceeded and
widened ceilings, and the unchanged unbounded identity.

Reproduce only this authority-edit measurement with:

```sh
TMPDIR=/dev/shm bash bench/compiler-unit-ceilings.sh target/velvalia cf02bbe58
```

The change stabilizes the declared host-operation contract. Different non-host
intrinsic facts, generic template bodies or source-projection positions retain
their existing invalidation behavior.

## Historical replay and admission

The candidate binds the implementation owner and its declaration bytes in the
frontend checkpoint. Ordinary inference reconstructs changed methods against
the saved concrete receiver and signature. Replay compares the storage and
call skeleton, and independently checks the resulting IR. The compiler
specimen's unchanged error-mapping closure gets its existing type identity
only if the freshly inferred layout agrees. Its freshly generated helper
must match the saved IR exactly. Included file contents remain part of the
root shape, including when another source module is read as data.

The compiler, document and generic-method body exports from warmed stores
are byte-identical to exports of the same edited bytes with storage disabled.
The compiler's warm IR export elaborates one definition. The generic method
and the dyn-dependent document take full frontend elaboration. Each ordinary
body edit independently rechecks one IR body. The explicit unit route
rechecks `revision` and reuses `app`.

Pinned `query --kind authority` facts stay byte-identical across each body edit
for `revise` and `main` in the document, and `driver::main` and `main` in the
compiler. Widening the document's `lay_out` trait slot ceiling is refused with
`E_AUTHORITY` in `revise` through the dynamic slot. It produces neither a
checked snapshot nor a linked artifact. Both admitted document variants
match the output oracle on both engines and when linked by unit. Both
compiler variants print identical help on both engines and the expected
edited stats route label.

## Compact topology encoding (2026-12-01)

On source `68b9f2be56c0e400dde568d7d9b9f488ea5748a2`, the stored-seed
baseline producer was `0144211748143b70b3d2931b8aa3a4bcc56f17db81ae75a9e8d795ca28ece542`;
the compact-topology fixed-point producer was
`e7d2aa2cacc1520b279fc7acd9ad05e0108a9b328914383c82b2c722d6e58958`.
The same-host, tmpfs benchmark gave these single-invocation results:

| Compiler route | Baseline wall / RSS KiB | Candidate wall / RSS KiB | Checked / reused (both) |
| --- | ---: | ---: | ---: |
| base-cold | 75.17 s / 1474440 | 77.20 s / 1470848 | 23535 / 0 |
| base-warm | 9.17 s / 1110996 | 11.77 s / 1113220 | 0 / 23535 |
| body-warm | 9.83 s / 1161712 | 13.09 s / 1166060 | 1 / 23534 |
| body-cold | 60.92 s / 1468592 | 74.66 s / 1472180 | 23535 / 0 |

The candidate's warm timing occurred at higher host load (1/5/15-minute
averages 16.92/13.04/11.61 vs 15.34/12.72/11.10 at entry; other concurrent
jobs changed during both runs). Thus these single timings do not demonstrate
an overall gain. An additional alternating comparison used the same checked
source tree and each producer's own warm store, flipping the same method body
in both directions. The order was AB BA BA AB AB BA, with six warm edits per
producer. Baseline elapsed compiler seconds: 13.964, 13.735, 13.194, 12.130,
10.803, 10.463. Candidate: 13.302, 12.906, 12.838, 9.591, 10.587, 9.808.
Compiler-reported mean 12.382 to 11.505 s; external wall mean 12.418 to
11.542 s (**7.06% reduction**); mean key hashing 2.125 to
1.254 s (**40.97% reduction**); mean peak RSS 1162479 to 1172317 KiB (+0.85%).
Every invocation elaborated one definition and checked one of 23535 bodies.
The largest remaining measured phase was full-root parsing (candidate mean
3.287 s), followed by checkpoint restoration (1.772 s). These are shared-host
wall measurements, not a controlled-clock CPU microbenchmark.

The separately instrumented baseline sampled 13421 CPU samples, of which
4497 (33.5%) were in SHA-256 compression. Its 176 MiB executable (vs 52 MiB
uninstrumented) increases producer hashing, so sample proportions are not a
speedup prediction. Four source-only compression trials hashing a 100 MiB
zero stream matched the independent digest but did not yield reliable gains:
rotating eight-round roles, full constant-schedule unroll, wide duplicate-word
rotations, and retained compression scratch. See the optimization ledger.

Topology schema 10 uses canonical unsigned base-128 scalars instead of padded
64-bit words and adds explicit counts for files, body regions and external
inputs. All prior fingerprint fields remain; exact body hashes, authenticated
checkpoint format, and independent checked-IR admission are unchanged. The
new topology domain deliberately misses older fingerprints. An independent
Rust encoder using the prior fixed AST fixtures and system SHA-256 reproduced
all schema-9 golden values before computing the schema-10 goldens. The native
closed-core suite passed 212 contracts. The stored-seed bootstrap reached a
byte-identical current-emitter fixed point after the bridge.

## Authored-file parsing follow-up (2026-12-01)

The stored-seed baseline and packed-cache candidate both check the archived
`4762ee5ff` source. Use
`TMPDIR=/dev/shm bash bench/compiler-warm-parse.sh BASELINE CANDIDATE 4762ee5ff`.
Six same-width, novel edits of the same stats-route literal use AB BA BA AB AB BA
order; novel bytes prevent a return to a previously cached variant from
measuring a zero-parse hit. These are wall measurements on a shared host.

| Route | Baseline wall | Candidate wall | Baseline load/parse | Candidate load/parse |
| --- | ---: | ---: | ---: | ---: |
| Cold base (single) | 51.45 s | 52.33 s | 2.129 s | 2.664 s |
| Unchanged warm (single) | 6.78 s | 5.80 s | 2.141 s | 0.888 s |
| Edited warm (six-pair mean) | 7.828 s | 6.803 s | 2.216 s | 0.966 s |

All six edited pairs reduce wall time; mean load/parse drops 56.41% and wall
13.09%. Mean peak RSS is 1,171,626 -> 1,175,043 KiB (+0.29%). Mean key hash is
0.866 -> 0.886 s, and checkpoint restoration 1.207 -> 1.254 s. Both producers
elaborate and independently check one changed body and reuse 23,566. The
candidate parses exactly one of 313 authored files and replays the other 312;
the unchanged warm check replays all 313. Cold candidate parses all 313.
Single cold/unchanged results are not paired means.

The successful authored suffix is a producer-only wire record keyed by exact
file bytes, configuration, file and ancestor identity, prelude and arena
append bases. Packs contain up to 32 sequential authored-file records.
Publish only when dirty and retain visited keys; verify the whole envelope
before decoding. Discovery, include reads, macro expansion, resolution and IR
admission remain independent. A topology-changing edit may invalidate later
absolute arena bases; this is not general relocatable or lazy AST materialization.
A refused or provider-dependent authored parse is not reused. Warm/cold and
prior producer edited compiler IR are byte-identical, and both execution engines
agree. The stored-seed fixed point is retained.

## Producer-only resolution replay (2026-12-01)

Both native inline64 producers check archived source `4762ee5ff`; the
baseline is main at `6655925ef`. Same six novel edits, fresh stores and
AB BA BA AB AB BA order as above. The paired mean, in seconds:

| Phase | Baseline | Candidate |
| --- | ---: | ---: |
| Wall | 5.840 | 5.423 |
| Resolution (including replay and its store I/O) | 0.652 | 0.236 |
| Load/parse | 0.865 | 0.858 |
| Key hash | 0.780 | 0.781 |
| Front restore | 1.070 | 1.090 |
| Type | 0.470 | 0.479 |
| Body check | 0.214 | 0.216 |
| Store I/O (other driver phases) | 0.839 | 0.832 |

Each edited run hits resolution, parses 1/reuses 312 files, elaborates and
independently checks 1/reuses 23,566 bodies. Resolution drops 63.85%;
wall drops 7.13%, with all six pairs faster. The 0.2 s target is not met.
Single cold A/B wall is 48.80/49.40 s; cold resolution is 0.652/1.066 s
including checkpoint publication. Unchanged warm wall is 5.11/4.76 s.

Exact file parse identities and complete body inputs to elaboration remain
unchanged. The separate resolution projection binds raw header bytes,
complete parsed arena topology and absolute bases, all non-string AST
fields, discovery and selected include data. It permits only resolution-
inert string payload changes inside disjoint authored function bodies;
current literals are retained. Local-item files take exact identities.
Macro/provider-dependent contexts and semantic catalog capture do not use
this replay. Successful cold resolution publishes an authenticated patch
only after restoring it into a fresh bound clone and comparing the entire
program to ordinary resolution. This is producer work, not IR admission.
Other body changes, shifted topology or changed interface identity miss;
general per-definition lookup invalidation is not implemented. The remaining
global cloning/patch decoding and later frontend reconstruction are next
targets, not measured speedups.

## Topology-preserving arithmetic and binding edits (2026-12-01)

The benchmark now includes six cumulative real one-body changes in addition
to the literal controls. Run
`bash bench/compiler-warm-parse.sh BASELINE CANDIDATE c494b3cc2`.
The workload adds a local, changes a call, adds a guarded match arm and
removes a statement without padding source spans, as well as same-width
arithmetic and binding edits. The first four changes to the benchmark's
topology are not artificially converted into cache hits.

The producer projection retains fresh literal values, operator spellings,
bare value names and nonmacro binding spellings in eligible authored bodies.
Exact headers, types, qualified paths, ownership, arena links and positions
remain bound. The frontend fingerprint distinguishes the resolver-generated
iteration unit annotation from authored type text; the body digest still
binds all edited bytes. Local spelling does not change the concrete body
skeleton, but fresh IR retains the current spelling. Selected definition
verification and concrete restore share one current compiler index, after
resetting the transient abstract verification state. The IR checker is
unchanged.

Arithmetic and local rename now each resolve once initially and elaborate and
check only one changed body on the warm edit (rather than 6,749 definitions).
In independent runs on this host they took 38.22 -> 5.23 s and
42.16 -> 5.44 s respectively. The four shifted-topology edits still take the
full elaboration path. The six-real mean wall was 47.423 -> 40.598 s, with
combined resolve/type 20.163 -> 16.149 s. The candidate ran under higher
concurrent load, so these are not matched wall measurements. In particular
the initial literal-set wall comparison is load-confounded.

General source-local identity, relocatable lookup/ownership records,
dependency invalidation and stable concrete interning are still missing.
