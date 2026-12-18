# Independently authored programs

These specimens measure distance from real Rust, rather than applications written
to fit velvalia. Upstream bytes and licences are retained once in the shared
private `velvalia-specimens` source store. Git records the derived
velvalia projections, exact origins and hashes, checked edit receipts, and the
fixtures that the gate actually reads. No deployed service is changed.

The [beyond-Rust census](../tests/beyond-census/README.md) measures the other
direction: real programs whose wrong twins Rust accepts and velvalia must refuse
before publication, scored by `tools/real-programs/beyond-census.sh`.

## First route: levenshtein 1.0.5

Origin: [wooorm/levenshtein-rs](https://github.com/wooorm/levenshtein-rs/tree/9c4730b1973d4e61e187f8fe6d5f299ad5c991fc),
commit `9c4730b1973d4e61e187f8fe6d5f299ad5c991fc`, MIT, copyright
2016 Titus Wormer. Its manifest has no normal or development dependencies.
The fetched source has **65 library lines and 60 test lines**, not the 67 lines
shown by the published-source web view. There are eight upstream tests and
26 assertions. [Origin manifest](../examples/real_programs/levenshtein/upstream.json)
and the adjacent LICENSE preserve attribution and exact source/test/licence hashes.

### Unmodified admission and ranked barriers

The exact .rs input first refuses E_SOURCE_EXTENSION. A hard-linked .vva path
projection preserves every byte, then exposes the first semantic refusal.
Blocked line counts below overlap: each algorithm barrier blocks the same
65-line function, rather than independent regions that may be summed.

| Priority | Cause and evidence | Sites | Lines behind it | Owner / disposition |
| --- | --- | ---: | ---: | --- |
| 1 | Open-ended range as a value: original E_UNSUPPORTED at library line 32 after iterator support | 1 | 65 | Language; usize value ranges now lower through the ordinary library, and the gate executes the exact original algorithm |
| 2 | Iterator count: located E_UNSUPPORTED at line 17 in the initial byte-identical check | 2 | 65 | Library; ordinary-source count now implemented |
| 3 | Vec collection: absent IteratorExt method in the baseline library, inventoried rather than independently exposed as the first refusal | 1 | 65 | Library; Vec-only collect remains; HashMap/HashSet now have explicit source FromIterator implementations |
| 4 | Rust-2015 integration-crate header and crate binding | 2 header lines | 60 | Package/test adapter; both original test bodies and attributes stay exact |
| 5 | Rust source suffix | 2 source paths | 125 | Intentional .vva ecosystem naming; path projection only |

The retained historical normalization is exactly `(1..)` to
`std::iter::range_from(1)`. It records the original port cost. Source `83f793cb1`
adds ordinary lowering for usize open-ended range values, evaluating the start
once and binding the actual library declaration. The offline gate now reverses
that normalization in fresh state, verifies the complete original 65-line library
and original test-section hashes, then executes the original algorithm. The
retained import and operation receipt are unchanged. The usize iterator, count
and Vec collector still use ordinary source, ownership checking and checked
arithmetic; no IR, interpreter, backend or runtime primitive was added.

The importer verifies the original hashes, proposes one `add-item` external-module
projection, and the real `edit` command checks and publishes it. A separate
transaction adds the common output corpus and gives only its output wrapper
Stdout. Indexed `query` precedes publication. Invalid originals cannot currently
be repaired through edit: both the original edit root and candidate must check.
The initial two-line root is explicitly uncredited bootstrap work. Import through
a checked operation does not erase the source-normalization cost.

### Oracle and measured result

All eight original tests pass separately under velvalia native and independent
interpretation, and under the **unmodified** Rust source/tests at opt-level 0 and 3.
The independent provenance verifier reverses only the declared normalization and
restores only the exact integration header. Whole-file byte equality preserves
every test body, literal and assertion; all 18 deliberate provenance alterations
are refused.

A fixed shared corpus enumerates 85 strings of zero through three Unicode scalars
over a/b/é/🦀 and all 7,225 ordered pairs. Fourteen further ordered cases cover
combining characters, NUL, CRLF, zero-width joiners and 65-character inputs.
All **7,239 complete output rows are byte-identical on all four routes**.
The compressed Rust output is a gate input, not an unused observation archive.
The checked-IR query for `upstream::levenshtein` reports no reachable capability operations;
the Rust oracle is never called from the velvalia specimen.

The three direct corpus executions were each below GNU time's 0.01 s resolution,
with load 8.35→8.35; observed peak RSS was native/Rust0/Rust3
264/1,980/2,040 KiB. These short runs establish no speed ratio. The full
interpreted corpus also completed once; its enclosing command is not an isolated
algorithm timing. Routine gates retain
the eight upstream tests on both engines and the full native output comparison;
the already-executed full interpreted corpus is an explicit slow option.

### Reproduction and boundaries

The granted velvalia restorer is built by the compiler under test. The offline
gate uses Bash and base utilities to authenticate the exact reviewed projection,
manifest and license, reconstruct the two original Rust files, and verify their
upstream digests. It compares the complete provenance report, checksum list and
both importer requests with independently constructed expectations. It checks
the restored bytes before either velvalia engine reads them and exercises the
restorer's refusal before publication. The optional Rust route uses its own Node
provenance verifier and checks the restored files before rustc reads them.

`bash tools/real-programs-test.sh target/velvalia` is offline and needs no Rust.
`bash tools/real-programs-rust.sh` reconstructs and hash-checks the original
upstream files, then reruns both Rust profiles. The optional witness gate calls it.
`bash tools/real-programs-test.sh target/velvalia --full-interpreter` additionally
reruns the complete interpreted corpus. Every wrapper removes its fresh state.

The library regression separately checks ownership/destructor order, terminal
None (including non-fused iterators), Unicode counts, and a maximum-valued range
under take(0). `usize::MAX` and primitive `to_string` exposed additional
adapter/test surface gaps; permanent diagnostics retain their accepted rewrites.
The corpus uses supported format syntax. No full Rust compatibility, generic
collection destination, Cargo loader, macro expansion or package authority system
is claimed by this first route.

### Integrated gate and operation adoption

The first integrated attempt exposed one pre-existing custom-count fixture:
ordinary IteratorExt count made its repaired call genuinely ambiguous. The
[checked fixture repair](../tests/fixtures/iterator_count_integration.operation.json)
preserves that call, requires the exact two-implementation refusal on both engines,
and executes an explicit Count-bound version. Method resolution is unchanged.

Source `12f11d8ae` passes the four-worker gate in **341.496 s**, load
5.09→5.13; GNU-time peak RSS is **1,396,456 KiB** for the largest process.
It reuses 4,551 authenticated case results, runs 912 fresh requests and all host
suites, and finishes 128 IR mutants with zero findings. Bootstrap takes 80.303 s,
load 5.09→4.66, and preserves the 32,594,327-byte fixed point. The seed is unchanged.
The initial failed gate is not counted as a complete pass. Publication
CI 43990653851
passes both the required gate and optional Rust witness. The completed first-route
build outputs and gate logs have been removed; the exact cleanup and CI result are
retained in the [operation receipt](../tests/fixtures/real_programs_levenshtein.operation.json).

Independent adoption audit covers every changed `.vva` line in the two commits:
the first route credits 382/408, and the fixture repair 31/33, for **413/441
(93.65%) through 21 successful operations**. Four scaffold lines, 22 handwritten
diagnostic lines and two comment-change lines are uncredited. Counts are added
plus deleted lines per commit, not net tree size; source normalization is still
a port cost even when the checked operation publishes it.

## Three-class cohort

The first route and its own-test oracle completed before this cohort began.
All three roots below were checked without source edits. None yet admits as a
large velvalia program, and none has run its own suite under velvalia. Their
Rust baselines establish the upstream oracle; they do not establish a completed
port or a native speed ratio.

| Class and pinned origin | Revision | Selected physical Rust lines | Licence |
| --- | --- | --- | --- |
| Generic computation: [nom 8.0.0](https://github.com/rust-bakery/nom) | 2cec1b3e4c9ccac62c902d60c00de6d1549ccbe1 | 21,397 in 28 library files; 2,178 in 16 external test files | MIT |
| Browser-shaped tree: [dom_query 0.28.0](https://github.com/niklak/dom_query), with its actual HTML/selector core below | 186c02d9359762404054fbc8af3a5b07cdf795a9 | Root: 7,773 in 31 library files, 4,090 in 12 external test files. Named core: 32,180 library lines in 80 files | Root MIT; dependency licences below |
| Concurrent network service: [Sōzu 1.0.6](https://github.com/sozu-proxy/sozu) | c5ff06a12bd514e06ab28965052d0ad1e19c45b3 | 38,575 in 74 selected production/build-script files; 2,976 in 13 end-to-end files. All 92 tracked Rust files: 42,038 | bin/lib AGPL-3.0; command LGPL-3.0; end-to-end root AGPL-3.0 |

The DOM root alone is below 10,000 implementation lines. Its measured class is
the actual parser/tree/selector stack. This named core is deliberately smaller
than its complete dependency closure:

| Package | Library files | Physical library lines | Recognized test-only lines | Remainder | Licence |
| --- | ---: | ---: | ---: | ---: | --- |
| dom_query 0.28.0 | 31 | 7,773 | 1,183 | 6,590 | MIT |
| html5ever 0.39.0 | 15 | 7,712 | 306 | 7,406 | MIT OR Apache-2.0 |
| markup5ever 0.39.0 | 6 | 1,290 | 106 | 1,184 | MIT OR Apache-2.0 |
| selectors 0.38.0 | 15 | 8,918 | 1,176 | 7,742 | MPL-2.0 |
| cssparser 0.37.0 | 13 | 6,487 | 1,414 | 5,073 | MPL-2.0 |
| **Named core** | **80** | **32,180** | **4,185** | **27,995** | |

These are physical lines including comments, blanks and optional branches, not
SLOC or exact active-code counts. Separate core external tests total 4,201 lines,
examples 1,089 and benchmarks 506; selectors' build script adds 77. Its generated
selector file is excluded and unmeasured. web_atoms, tendril, servo_arc and other
dependencies are outside this named core. All four registry archives were checked
against their pinned checksums, and the reported cached Rust/notice/manifest bytes
were independently compared with those archives. selectors' MPL notices are
source headers rather than a standalone LICENSE. The exact package/file inventory
and notice paths are in [DOM evidence](real-programs-dom.json).

### What unmodified measured

The source store retains each pristine checkout, manifest, notice and asset once.
The projection tool verifies Git index against HEAD and raw Git blobs, hard-links
tracked regular files, and adds byte-identical .vva aliases. nom has 106 tracked
files/65 aliases, DOM 86 tracked nodes/59 aliases including one internal symlink,
and Sōzu 196 tracked files/92 aliases. These aliases change paths, not source
expressions, module contents or test bodies.

Original .rs entries all refuse E_SOURCE_EXTENSION. Their .vva entries then
expose syntax/library/design barriers. Twelve observations cover original and
projected paths for nom, DOM and four Sōzu workspace roots. The initial producer
was 60149069984ecfe491e322eba406238555c13acc90375c5468e5d5d4954a83ca.
After source units and open-ended ranges landed, the twelve were repeated with
9db99295e4810a4afc3b622b49cf7f38239915cf0d55d0928c34da3ffa44d7f0
on source d095ba7cd32a44bea7e7964767f02fa5195c3462.
The integrated cohort repeated them with fixed-point producer
2a76113394bb40ea5612965ed4567ca69f3f43555334bb6874b88588975cee3b
on source 8ddb023f804d511799cdf9b9f007e14f53f61639, then with
eb08fbaa3532b3255f2f8d5ff12a5052db1ec449b55f7c99c4251ce231dc938f
on source 20412b9a49a726e48273b0a07943bb77d1117058 after the bounded-unit integration.

Across those four historical baseline producers, corresponding commands, source-entry bytes, stdout, stderr, exit statuses
and signals agree across all four producers. Library inventories, projection
identities and before/after source verification also agree. The compact evidence
files identify every raw receipt and comparison; wall time and RSS are measured
but are not treated as identity fields. Sōzu's observer label changed from
sozu-workspace to sozu after the initial receipt. That is the only package-metadata
difference, not a source or diagnostic change; complete metadata objects are not
claimed identical.

This check is not a Cargo configuration loader. Test mode and feature predicates
differ from the upstream default-feature build; parsing can reject inactive
payloads before conditional elimination. Default-path candidates, test-only sites,
lexical inventory and error recovery are distinguished below. A stopped parser
or an empty admitted test set never counts as a passing program.

Initial projection refusal of DOM's tracked
dom-query-bench/test-pages -> ../test-pages was a tooling gap. The projector
now preserves safe internal relative tracked symlinks and refuses escaping,
dangling, cyclic, untracked or alias-only targets and gitlinks. Review also
corrected Git owner-execute interpretation and UTF-8 entry/path handling.
The native real-program gate runs the checked source census (19 self-tests,
6 exact package-report controls and 21 refusals). Run it with
`tools/real-programs/census.sh [--source-root REL] [--test-root REL] [--velvalia] PACKAGE_ROOT`.
The separate host-tool checks run 81 projection and 68 probe
controls, including exact diagnostic bytes and non-ASCII roots. Sources must be
quiescent during projection and census; neither is a hostile concurrent-namespace
snapshot. The checked census refuses unknown directory-entry types rather than
following an unclassified descendant.

### Ranked observed barriers

`tools/real-programs/rerank.vva` repeats the accounting from the complete probe
receipts and the reviewed site tables below. Run it once with identical `--before`
and `--after` inputs to reproduce the baseline, then against each new producer.
The wrapper builds the ordinary checked tool with `target/velvalia` (override
with `VELVALIA_COMPILER`); input paths remain relative to the caller:

```sh
bash tools/real-programs/rerank.sh --baseline docs/real-programs-nom.json \
  --before OLD_PROBE.json --after NEW_PROBE.json \
  --projection PROJECTION/projection.json --source ORIGINAL_SOURCE \
  --output NEW_COMPARISON.json
```

Use the corresponding DOM and Sōzu tables and receipts for those packages. The
baseline table's `current_verification.receipt_sha256` pins the before receipt.
The tool verifies captured stream lengths and hashes, canonical base64, unchanged
probe scope and commands, projection identity, and complete original-file hashes
for every diagnostic anchor. JSON, captured streams and read source files must be
valid UTF-8; a BOM is not removed. Reports are published only to a new private file. Its columns follow the compiler's UTF-8 byte convention, distinct from
the census tool's Unicode-scalar columns.

Old causes carry forward only at the same unchanged source coordinate with the
same complete diagnostic. Recovery remains excluded only while its reviewed
parent diagnostic also survives. New or changed diagnostics remain unclassified;
an optional `--review` file assigns exact code/message/file-hash sites after source
review. A reviewed recovery row also supplies its complete parent diagnostic,
which must occur earlier in every root reporting the child. `--help` gives that
schema. The comparison separates an exact surviving
diagnostic, a different diagnostic at the old coordinate, and an old site no longer
observed. The last is not proof that the surrounding program admits or runs.
Counts re-rank the observed frontier; implementation priority is a separate
decision. The required offline gate runs exact-byte and refusal controls for this accounting,
including all three table schemas, repeated-root de-duplication, changed recovery
parents, source substitution and receipt corruption.

An offline reviewer needs the frozen baseline table, the complete before and
after probe JSON files, the frozen `projection.json`, the original source bytes
for their diagnostic anchors, and any explicit review JSON. The original source
can be restored elsewhere with `--source`; leave the captured paths and identities
inside receipts and the projection manifest unchanged. This comparison executes
no compiler and requires no build output. It recomputes the captured stream and
diagnosed source-file hashes and retains every input-file identity in its result.

Before removing a completed branch's build output, preserve raw probe receipts
byte-for-byte in the shared specimen evidence directory and record their retained
paths and hashes in the current summary. Keep the baseline classification and
explicit review inputs with the code; retain upstream originals and notices once.
The larger comparison JSON can then be regenerated from these inputs. A receipt
still under `target/` is a temporary candidate observation, not a durable evidence
link. Fresh observations additionally require the original/projected trees to pass
`tools/real-programs/project.sh --verify`; use `tools/real-programs/probe.sh --help` for its exact entry and package options.

`tools/real-programs/project.sh SOURCE DEST` creates the projection; `--self-test`
runs the original 81 assertions, including SIGINT/SIGTERM cleanup. Checked source
owns Git blob hashes (SHA-1 and SHA-256), path and symlink graph policy, manifest
bytes, inode verification and cleanup decisions. Its small C adapter supplies
Linux `lstat`, `readlink`, descriptor reads/metadata, physical hardlinks, exclusive
creation and sanitized Git subprocesses. Regular-file hashes stream through the
adapter; no projected payload is copied. The composed tool retains ambient host
permissions and requires quiescent namespaces; its stream grants are not an OS
sandbox. A C compiler builds the adapter, and GNU time supplies probe measurements.
The Node/Perl-free native test includes full-manifest goldens, syscall fault and
cross-filesystem controls, and the public probe/projector path with the real
compiler. The separate pinned probe fixture verifier remains an independent
observation check.

#### Match-arm configuration

The replay from main `f6c1e77fe` gives nom 44 distinct primary sites and
41 blocked rows. The former statement-list macro site is already absent on
this producer. Its leading causes are match-arm `cfg` (16), higher-ranked
lifetime trait bounds (13), and the namespaced rustfmt attribute (6).

The match-arm change removes all 16 nom sites and their 16 blocked rows. The
same unmodified root now reports 28 primary sites and 25 blocked rows, with
no newly observed primary diagnostic. Higher-ranked lifetime trait bounds
(13), the rustfmt attribute (6), and function-pointer result types (4) now
lead nom's frontier. These are counts from observed diagnostics on one root.

For the DOM stack, the existing `dom_query` root gives 39 primary sites.
Separate probes on the pinned registry archives add the `html5ever` (90),
`markup5ever` (6), `selectors` (37), and `cssparser` (38) library roots.
The four archive counts are located nonblocked rows from isolated checks.
Their commands supply each root's own source bytes and a suffix projection.
All five DOM-stack roots and all four Sōzu roots retain byte-identical
diagnostic streams. Both producers checked ten roots with the original suffix
and the same ten through the byte-preserving projection.

Sōzu gives 960 classified primary sites across its four roots, with 34 prior
unclassified sites, 18 reviewed recovery diagnostics and 1,018 blocked rows.
The main replay newly reaches a literal dollar passed by `StateMachineBuilder!`
at `lib/src/lib.rs:520`. That macro-transcriber refusal remains in the candidate.
The top three causes in the six established roots are the same before and after
match-arm configuration.

| Cause | Sites | Projected roots |
| --- | ---: | --- |
| Macro calls without a visible declarative definition | 478 | Sōzu bin, lib, command and e2e |
| External prettytable declarative macro provider | 121 | Sōzu command |
| Ambient effect calls | 96 | Sōzu bin, lib, command and e2e |

The larger macro cohorts need package binding and authenticated providers.
Ambient calls require capability-aware ports. Borrowed formatting arguments
need a view and lifetime contract. Match-arm configuration removed the most
primary sites among the changes that fit one parser slice. The next narrow
candidate is trailing-point floating literals, with 13 located sites in cssparser.

#### Declarative macro binding review

Of the 478 reviewed sites, 472 request the Sōzu command crate's logging macros
and four request the Sōzu library crate's metrics macros. Both imports use
`#[macro_use] extern crate`. The baseline projected checks selected one source
root. The other two sites are `info!` in the command crate, whose local
provider file is blocked by lexing, and Rust's standard `unimplemented!` in the
e2e crate.

Admitting `@` as a token lets the command root reach the logging definitions.
All 19 affected logging calls still refuse at a repetition that starts with a
comma and precedes an optional trailing comma. The provider also reaches
unsupported `block` fragments and logger dependencies. The experiment exposed
additional diagnostic sites and yielded no admitted calls from the 478-site group.

#### Declared Sōzu metrics provider

Checking the pinned bin projection with
`--macro-provider sozu_lib:sozu=lib/src/lib.vva` under its source directory
loads the unchanged Sōzu library root. With the selector omitted, the baseline
and candidate have byte-identical stdout and diagnostics and both refuse.

| Bin invocation | Selected export in `lib/src/metrics/mod.vva` |
| --- | --- |
| `bin/src/command/server.vva:613:9` | `gauge` at 332:14 |
| `bin/src/command/server.vva:614:9` | `gauge` at 332:14 |
| `bin/src/command/server.vva:615:9` | `gauge` at 332:14 |
| `bin/src/main.vva:198:9` | `incr` at 313:14, then unqualified `count` at 302:14 |

All four calls expand to a reference to the defining crate's `metrics::METRICS`.
The selected replay removes just ten bin rows. These are four missing-binding
diagnostics, their four blocked statements and the import diagnostic with its
blocked item. The loaded provider contributes 530 diagnostic lines and 532
blocked lines, including `RefCell` at 6:18 and `thread_local!` at 22:1 in the
metrics module. The bin still refuses, with zero checked or executed metrics
calls. The logging calls retain their baseline diagnostic rows.

#### Declared Sōzu logging provider

Use `--macro-provider sozu_command_lib:sozu_command_lib=command/src/lib.vva`
for the bin and `--macro-provider sozu_command_lib:sozu_command=command/src/lib.vva`
for the lib. The pinned source is Sōzu 1.0.6 at
`c5ff06a12bd514e06ab28965052d0ad1e19c45b3`; the byte-preserving projection
verifies all 196 tracked files and 92 suffix aliases.

The token-tree/block slice matched the first provider rule at 470 of the
original 472 missing bindings. Its isolated nested replay stopped at
`module_path!` for 280 sites, including all three access-log calls; 190
stopped at `cfg(debug_assertions)` and two at unsafe argument syntax.

A fresh before/after isolated replay against `d138ee770` retains exactly the
same 115 bin and 357 lib identities. Both producers use the same instrumentation
around the ordinary expansion walker, with a separate source clone per authored
call. Call-site module paths now include the expansion destination through nested
provider calls and forwarded captures, using ordinary static-string lowering.

| Root | Replayed sites | module_path before → after | format_args after | file after | cfg(debug_assertions) | unsafe argument | Complete syntax after |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Bin | 115 | 68 → 0 | 68 | 0 | 45 | 2 | 0 |
| Lib | 357 | 212 → 0 | 204 | 5 | 145 | 0 | 3 |
| Total | 472 | 280 → 0 | 272 | 5 | 190 | 2 | 3 |

All three newly complete expansions are the original access-log calls:
`log_access!` at `lib/src/protocol/kawa_h1/mod.vva:944:9` and
`lib/src/protocol/pipe.vva:239:9`, and `info_access!` at
`lib/src/tcp.vva:219:9`. The 190 configuration and two unsafe-argument
frontiers remain unchanged. All 75 existing consumer capability rows (20 bin,
55 lib) are byte-identical across both fresh audits and the frozen ordinary
baseline. Provider interior mutation, ambient streams and socket types retain
their refusals. Syntax completion grants no checking or execution authority;
this replay checks and executes zero original logging calls.

The candidate isolated replay takes 45.78 s for bin and 221.11 s for lib while
reaching the later syntax above. The supplementary ordinary unselected lib
check was stopped during diagnostic recovery after more than 267 s; it gives
no terminal verdict or fresh whole-root comparison. The exact-site audit and
capability-row comparison are complete. At that checkpoint, borrowed
`format_args!`, call-site `file!` and explicit debug-configuration inputs remained
distinct next slices.

#### Borrowed formatting in the pinned logging provider

A fresh replay from `c9608959b6cf2e2a60da0032dca539ffed8322a6` keeps the same
472 authored path/line/column/macro identities and unchanged provider selection.
Borrowed `format_args!` now uses checked stack environments and source formatting
traits. The provider additionally forwards `concat!` expressions through opaque
expression captures. An initial replay exposed that dependency as 272 literal
validation refusals; the completed slice folds the string/character literal
concatenations into ordinary static text before formatting normalization.

| Root | Sites | format_args before → after | file before → after | cfg(debug_assertions) | Unsafe argument | Complete syntax before → after |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Bin | 115 | 68 → 0 | 0 → 0 | 45 → 45 | 2 → 2 | 0 → 68 |
| Lib | 357 | 204 → 0 | 5 → 5 | 145 → 145 | 0 → 0 | 3 → 207 |
| Total | 472 | 272 → 0 | 5 → 5 | 190 → 190 | 2 → 2 | 3 → 275 |

Every former format_args first refusal now completes isolated recursive syntax
expansion. There are no new other first-refusal categories and no changed
non-target outcomes. All 75 original primary consumer capability rows (20 bin,
55 lib) remain byte-identical to the frozen ordinary baseline. Both runs verify
the same Sōzu pin, 196 tracked files and 92 suffix aliases. This is syntax evidence:
zero original logging calls are semantically checked or executed by this replay.

The before runs take 51.00 s for bin and 225.83 s for lib; the after runs take
66.64 s and 327.21 s while traversing farther syntax. These are host observations,
not a performance bound. The reproducible scripts, exact site transitions and
comparison are retained in the assigned format-args handoff report. At that checkpoint the remaining
frontiers were explicit debug configuration at 190 sites, file! at five, and two
unsafe argument forms; ordinary checking of the 275 syntax-complete calls remains
separate from this expansion count.

#### Explicit configuration and call-site source paths

A fresh baseline from `74a08b76f5fd44b59a8015f6d2cb4e398772f92c`
and the configured candidate retain the same Sōzu 1.0.6 pin,
`c5ff06a12bd514e06ab28965052d0ad1e19c45b3`, all 196 tracked files,
92 byte-preserving suffix aliases and 472 authored path/line/column/macro identities.
The candidate receives explicit `--debug-assertions off` and `on` inputs; no host
build flag or environment variable selects the mode. Call-site `file!` preserves
the expansion destination and captured source location. All five file sites also
use `line!`, so that ordinary source intrinsic is included in this slice.

| Root | Sites | file before / off / on | cfg before / off / on | Unsafe before / off / on | Complete syntax before / off / on |
| --- | ---: | ---: | ---: | ---: | ---: |
| Bin | 115 | 0 / 0 / 0 | 45 / 0 / 0 | 2 / 2 / 2 | 68 / 113 / 113 |
| Lib | 357 | 5 / 0 / 0 | 145 / 0 / 0 | 0 / 0 / 0 | 207 / 357 / 357 |
| Total | 472 | 5 / 0 / 0 | 190 / 0 / 0 | 2 / 2 / 2 | 275 / 470 / 470 |

All 195 targeted sites now complete isolated recursive syntax expansion in both
modes. There are no other first-refusal categories or non-target frontier changes.
All 75 original primary consumer capability rows (20 bin, 55 lib) remain
byte-identical. The two unsafe argument forms remain unchanged. This is syntax
evidence: zero original logging calls are semantically checked or executed.
Ordinary checking of the 470 complete expansions is the next separate step.

The logging provider requires cfg attributes on ordinary statements as well as
items. Disabled statements retain syntax validation without contributing bindings,
source loads or macro expansions. Removing them, including through empty macro
splices, preserves Rust's block-tail and semicolon rules. Source configuration,
file paths and line numbers lower to ordinary boolean, text and integer IR values;
no new trusted IR operation or capability exemption is introduced.

The before bin/lib runs take 67.73 / 360.56 s; off takes 62.57 / 333.15 s;
on takes 97.19 / 588.82 s. These are host observations while traversing different
selected bodies, not a performance bound. The exact comparison, source snapshots,
per-site transition table and reproducible scripts are retained in the assigned
cfg/file handoff report. Its private audit adapter follows the changed internal
statement-expansion signature; the authored-site protocol is unchanged. The
incomplete first candidate exposed the statement requirement and is retained as
nonacceptance evidence alongside the completed replay.

A later semantic-test fixture correction reproduced both the compiler and its
private audit byte-for-byte. The retained execution artifacts remain bound to
those exact binaries; the corrected source snapshot and unchanged log hashes
are recorded explicitly in the handoff report.


#### Item diagnostics in refused real-program roots

Ordinary whole-root checks on the pinned Sōzu inputs stop during source loading,
before resolving or checking the 470 syntax-complete logging expansions. The
earlier private syntax audit does not preserve all consumer expression/statement
edges and cannot supply a semantic-check substitute. The agreed next slice is
therefore the first conservative stage of item diagnostics after source refusal,
with exact recovery ownership and dependency accounting.

The initial implementation made `check` emit a non-authorizing `VELVALIA_ITEMS`
report. Refused regions retain tombstones, and uncertain names, imports, macros
and coherence inputs poison affected lookups. Eligible nongeneric free functions
and their complete direct-call closures are reparsed from the exact loaded source
bytes. Their recorded bindings must agree with the original declaration context
before ordinary resolution, elaboration and the independent IR checker run.
Methods, nominal/generic contexts, macro-generated functions and incomplete
declaration environments remain blocked. Structural failures cannot become local
type/borrow diagnoses merely because the smaller replay omitted library inputs.
The [language contract](language.md#item-diagnostics-after-a-source-refusal)
defines the bounded population and the checked/blocked/rejected statuses.
No partial fact publishes checked IR or an executable, changes capability
requirements, or admits a checked-edit transaction.

The ranked whole-root barriers below account for the same 470 syntax-complete
logging sites in either debug mode. They are the populations behind the first
source refusal in each root, **not independently established local log-call
diagnoses**. Type, borrow, trait/method and missing-library classifications for
these calls remain unproved.

| Rank | Root-first source barrier | Complete logging sites behind it |
| --- | --- | ---: |
| 1 | Lib: `E_CAPABILITY`, unavailable `std::cell::RefCell`, `lib/src/lib.vva:340:18` | 357 |
| 2 | Bin: `E_UNSUPPORTED`, `extern`, `bin/src/main.vva:27:1` | 113 |

The completed paired census uses ordinary production CLI executables built from
the accepted and candidate compiler sources by the Rust witness. These are the
normal source loader and checking paths, without a private audit adapter or an
erased refusal gate. Both debug configurations give the following result:

| Root | Before checked | After checked | After blocked | After rejected |
| --- | ---: | ---: | ---: | ---: |
| Sōzu bin | 0 | 0 | 607 | 0 |
| Sōzu lib | 0 | 0 | 1,234 | 0 |
| nom 8.0.0 | 0 | 0 | 659 | 0 |
| selectors 0.38.0 | 0 | 0 | 348 | 0 |

The baseline emits no per-item report, so its blocked/rejected totals are
unavailable; zero before checked means no function IR reached ordinary checking.
After totals inventory retained non-library functions with bodies. Sōzu bin
contains 176 consumer and 431 declared command-provider functions; lib contains
803 consumer and the same 431 provider functions. These overlapping provider
populations must not be summed as distinct functions.

Every Sōzu item is blocked by an incomplete recovered declaration environment:
the ordinary declaration catalog refuses `./command/src/proto/mod.vva:10:5`
with `E_UNSUPPORTED: external modules require a source bundle or the normal CLI`.
This guard records an upstream catalog limitation, not a local logging failure.
nom has 657 poisoned lookups and two functions overlapping owned source refusals;
its root-first source refusal is unsupported `cfg(doctest)` at
`src/lib.vva:385:1`. Selectors has 177 poisoned lookups and 171 functions
overlapping refused regions. Its source stream first refuses unsafe code at
`tree.vva:19:1`; item poison also retains the higher-ranked trait application
refusal at `parser.vva:275:6`. Every blocked row records an exact printed
upstream cause.

All 472 frozen logging identities map to retained enclosing-function records.
All 470 previously syntax-complete contexts remain unchecked in both modes;
there is consequently no admitted original call to execute. The two unsafe
arguments at `bin/src/worker.vva:194:26` and
`bin/src/upgrade.vva:86:26` remain separate and exact. All 75 original capability
rows (20 bin, 55 lib) retain their bytes, with no additions, omissions or duplicate
rows in either mode.

The Sōzu pin remains `c5ff06a12bd514e06ab28965052d0ad1e19c45b3`, with
196 original tracked files and 92 byte-preserving suffix aliases. nom is pinned
to `2cec1b3e4c9ccac62c902d60c00de6d1549ccbe1`. The selectors archive digest is
`8adfa1c298912827b8a28b223b3b874357397ae706e6190acd9bf28cee99114d`;
its projection retains 22 archive files and adds 16 suffix aliases. Input and
producer hashes are checked before and after each completed census batch.

The native Sōzu and nom baseline attempts were stopped unfinished after slow
macro-error recovery and are retained as observations, not completed census
results. Native selectors baseline diagnostics agree with the Rust-built route
in both modes, and the candidate native selectors item JSON is byte-identical to
the Rust-built route in both modes. No cross-producer timing comparison is
claimed. Full native acceptance remains separate from this paired census.

The focused suite checks 112 authored item rows across both debug modes:
34 checked, 76 blocked and two rejected. It preserves valid IR byte identity,
passes eight native/interpreter source-and-IR value routes and 60 execution or
publication refusals, and runs Rust opt0/opt3 controls covering eight value
observations and 56 context/boundary verdicts. Twelve accepted Rust context
executions and four unsafe-shadowing value observations exercise intentional
velvalia boundaries; these are not claims of identical admission decisions. Regressions include mutable/qualified headers,
intermediate and normalized-`self` imports, transitive import poison, structural
library inputs and exact dependency causes. Standalone bootstrap passes in
186.965 s and reproduces native SHA-256
`1deb2da75ea8280f9f15b529a156ff4db8bfcdb874353c701c9878236c054e98`.
Fresh focused acceptance passes in 23.755 s. Standalone origin controls pass all
87 malformed macro origins on both engines and 18 configuration origins per
engine. The complete fresh-store four-worker gate passes in 2,197.217 s
(2,197.219 s shell wall time), rerunning all 7,535 case requests with none skipped.
All 128 IR mutants produce zero findings. Bootstrap inside that gate passes in
184.865 s and reproduces the same native image; its partial-check suite passes in
18.178 s. Each ordinary/inline64 conformance mode passes 1,832 cases / 3,662
route checks, with the same two pending routes for the borrowed-closure-escape
fixture. Each generated mode passes 805 cases / 2,430 routes with no pending.

Integration repairs updated four reduced diagnostic harnesses, made the store
fixture compare exact fresh/cached build refusals while preserving destinations,
and registered the new module in the independent runtime-admission entry point.
That one-line entry-point repair is the only compiler-source change after the
qualified census; rebuilding the primary compiler from the final source
reproduces the same native bytes in 9.371 s. The two stopped full-gate attempts
and their failures remain recorded separately; the final complete run used a
fresh store and a new final-source input snapshot.

#### Expanded independent item closures

The partial declaration catalog keeps unloaded module names and their exact
loader causes. A refused attribute or import carries the written declaration or
alias when the parser can establish it. The replay requires a unique source
owner for each selected module and gives a named lexical refusal priority over
conservative poison from other scopes.

The fixture cohort adds literal constants, rigid generic definitions, explicit
library calls, an empty source trait bound, a complete inherent implementation
and a local expression macro whose producer, rule and invocation tokens are
replayed. Negative controls change a library body, a macro template and the
inherent implementation inventory, and introduce ambiguous module ownership.
The original capability and module-loading refusals remain authoritative.

The ordinary Rust-built CLI checked the same pinned roots in both debug modes
against `80278ca3f`. Both modes produced the same counts.

| Root | Before checked / blocked / rejected | After checked / blocked / rejected |
| --- | ---: | ---: |
| Sōzu bin | 0 / 607 / 0 | 8 / 599 / 0 |
| Sōzu lib | 0 / 1,234 / 0 | 9 / 1,225 / 0 |
| nom 8.0.0 | 0 / 659 / 0 | 8 / 651 / 0 |
| selectors 0.38.0 | 0 / 348 / 0 | 0 / 348 / 0 |

Eight Sōzu checks cover the same scalar configuration defaults in the command
provider loaded by both roots. The library root also checks
`protocol::proxy_protocol::header::u16_to_array_of_u8`. The source checks all
return status 1. The census maps all 470 syntax-complete logging sites to
blocked items and matches the original capability, missing-module and unsafe
rows byte for byte. Native and Rust-built selectors item reports agree in both
debug modes.

#### Macro recovery on the full Sōzu roots

Recovery walks each source closure once. Matcher and parser rollback undo a
failed invocation's writes and discard appended syntax from the end of private
arenas. Completed parents and siblings keep their origin records.

The paired Rust-built and candidate native wall times cover the pinned full
roots. The ordered diagnostics, blocked extents, recovery owners and complete
recovered programs agree, including all retained macro origins.

| Root and debug mode | Invocation attempts before → after | Retained expansions | Rust-built wall before → after | Candidate native wall |
| --- | ---: | ---: | ---: | ---: |
| Sōzu bin off | 93,925 → 893 | 762 | 37.96 → 0.35 s | 1.88 s |
| Sōzu bin on | 161,175 → 1,447 | 1,316 | 100.745 → 0.39 s | 2.24 s |
| Sōzu lib off | 346,763 → 2,796 | 2,651 | 309.853 → 0.77 s | 3.77 s |
| Sōzu lib on | 566,380 → 4,483 | 4,338 | 975.513 → 1.11 s | 5.05 s |

All four source checks return status 1. Their native diagnostic streams,
including item reports, match the published baseline bytes after the optional
timing and work counters are excluded.
The native bin-off baseline was still running when the measurement stopped
after 2,435 s. The completed paired timings in the table use the Rust-built
producers.

#### Declarative patterns in the DOM census

Declarative invocations now expand through ordinary pattern checking, including
nested calls in `matches!`, parameters and let-else bindings. The
[focused suite](../tests/conformance/macro_patterns) includes all five DOM
pattern shapes with declared local providers and a missing-provider control.
The paired census uses unchanged pinned projections and library bytes, a frozen
`0a45fa5a6` baseline, and fixed-point producer
`bb5b54c48b1ffb5a2b5c4b029ba6f6e6e35fa2933edb96d14ba7ce7121aab832`.

Each row applies separately to debug assertions off and on. Counts are
checked / blocked / rejected.

| Root | Before | After | Changed existing first causes | Added / removed items |
| --- | --- | --- | ---: | ---: |
| Sōzu bin | 9 / 622 / 0 | 9 / 622 / 0 | 1 | 0 / 0 |
| Sōzu lib | 10 / 1235 / 0 | 10 / 1236 / 0 | 1 | 1 / 0 |
| nom | 8 / 652 / 0 | 8 / 652 / 0 | 0 | 0 / 0 |
| DOM | 0 / 416 / 0 | 0 / 416 / 0 | 301 | 0 / 0 |
| selectors | 0 / 348 / 0 | 0 / 348 / 0 | 0 | 0 / 0 |

All **54 previously checked observations** remain deeply identical against both
the fresh baseline and preceding cfg_attr census. No root loses an item identity.
The fresh final census takes 27.73 s; these are refusal-frontier measurements,
not whole-root admission or execution.

In each DOM mode, all four former `E_PARSE` diagnostics disappear. All 26
pattern invocations now have accurately located `E_UNSUPPORTED_MACRO`
diagnostics and pattern tombstones, including the two formerly masked calls at
text_formatting line 117. The pinned html5ever macro provider is absent. Unknown
macro diagnostics rise from 15 to 42: the 26 pattern calls and one formerly
swallowed expression call at node_data:273:38. Statement tombstones change from
19 to 16 (four parse tombstones removed, one expression tombstone added).

The 301 DOM first-cause rows per mode all remain blocked: 287 now reach the
existing `ns!` refusal at document:74:33, ten reach the existing
`local_name!` refusal at node_data:107:39, and four reach the exact pattern
calls at text_formatting:42:51, 113:9, 127:9 and node_data:269:13. Across both
modes, 602 parser-first-cause observations advance without new DOM admissions.

Ordinary `@` support also advances one existing Sōzu row per root/mode past
logging/display:140:17: bin reaches its existing `extern` refusal, and lib
reaches its unavailable `RefCell` capability. Sōzu lib exposes one additional
`protocol::h2::parser::from` item, still blocked by existing `dyn`
implementation coherence. nom and selectors retain every item row unchanged.
The next DOM experiment needs an explicitly selected pinned macro provider;
this slice does not invent provider definitions.

#### Explicit DOM provider inputs

Explicit provider selection now exposes exported qualified macros without
requiring a legacy `#[macro_use] extern crate` declaration. An authored
`macro_use` declaration still imports unqualified macros, and a malformed or
mismatched declaration stays failed instead of silently becoming an absent
optional declaration. Source replay authenticates both forms, the exact
selected root, and all loaded provider bytes. Ordinary items through a provider
alias remain unsupported; the resolver refuses them before primitive or
standard-library fallbacks. Replacing the implicit `std` crate or prelude is
outside this macro-only interface and is rejected at selection and replay.

The DOM experiment selects html5ever 0.39.0, markup5ever 0.39.0 and web_atoms
0.2.3 from the original DOM lockfile. Cached crate archives match their pinned
checksums. The staged DOM projection retains every original byte and symlink;
31 additional `.vva` aliases expose unchanged provider `.rs` bytes. No
upstream code is edited, and no generated atom definitions are supplied.
The exact explicit selections are:

```text
html5ever:html5ever=providers/html5ever-0.39.0/src/lib.vva
markup5ever:markup5ever=providers/markup5ever-0.39.0/lib.vva
web_atoms:web_atoms=providers/web_atoms-0.2.3/lib.vva
```

The paired five-root census compares a fresh `ea54a118c` compiler with the
fixed-point candidate. Each row below applies separately to debug assertions
off and on. Counts are checked / blocked / rejected; the before column uses
the original census flags and the after column adds the three DOM selections.

| Root | Before | After | Changed original first causes | Added / removed items |
| --- | --- | --- | ---: | ---: |
| Sōzu bin | 9 / 622 / 0 | 9 / 622 / 0 | 0 | 0 / 0 |
| Sōzu lib | 10 / 1236 / 0 | 10 / 1236 / 0 | 0 | 0 / 0 |
| nom | 8 / 652 / 0 | 8 / 652 / 0 | 0 | 0 / 0 |
| DOM | 0 / 416 / 0 | 0 / 679 / 0 | 288 | 263 / 0 |
| selectors | 0 / 348 / 0 | 0 / 348 / 0 | 0 | 0 / 0 |

All **54 checked observations are deeply identical** to both the fresh baseline
and preceding pattern census. All 416 original DOM IDs, names, paths and
source extents remain, with no status changes. The added blocked owners are
219 html5ever and 44 markup5ever items; web_atoms contributes no item rows.

Of the 288 changed DOM first causes, 287 move from unavailable `ns!` at
`src/document.vva:74:33` to html5ever's ambient `print!` refusal at
`src/tree_builder/mod.vva:301:30`. Their reason remains implementation
coherence depending on refused source. The other row changes an unresolved
`html5ever::serialize::Serializer` import at `src/node/serializing.vva:5:1`
to the explicit ordinary-provider-path refusal at the same location. The
remaining 128 original rows are deeply identical.

Two controls separate compiler behavior from added inputs. With the original
flags, every item row remains unchanged across all five roots. With the same
three provider selections on both compilers, the change removes three obsolete
missing-declaration diagnostics and changes 400 original DOM first causes;
16 remain unchanged. These figures describe different comparisons and must not
be combined into an admission count.

All 42 original DOM unsupported-macro lines remain byte-identical: six `ns!`
and 36 `local_name!`. Selecting the roots has not made these imports or
reexports expand. Final selected DOM diagnostics total 2,263, including 761
unsupported macros (42 DOM, 711 html5ever, six markup5ever and two web_atoms
`include!` calls). All 131 original DOM recovery source slots remain; provider
loading adds 1,484 tombstones. The new ambient-output first cause does not
justify weakening capability checks.

Sōzu item rows remain identical, but ordinary diagnostic streams change under
its already selected provider aliases. In each mode, bin replaces 143
`E_IMPORT` lines with 12 explicit `E_MACRO_PROVIDER` lines, and lib replaces
139 with 18. Bin retains all recovery slots; lib drops two duplicate dependent
import records while retaining their original import leaves. nom, selectors
and the unselected DOM ordinary diagnostics remain byte-identical.

The following import/reexport slice advances the 62 existing `time!` and
`unwrap_or_return!` invocation refusals without supplying generated atoms.

#### Ordinary macro imports in the DOM census

The compiler resolves ordinary imports/reexports from existing source definitions,
with Rust-2021 textual order, visibility, namespace separation and original-definition
hygiene. Compare the explicit-provider parent `28765e8a5` with the current compiler
using the same five roots, provider selections and unchanged source bytes. Each
count below applies independently to debug assertions off and on.

| Root | Before and after checked / blocked / rejected | Changed item first causes |
| --- | --- | ---: |
| Sōzu bin | 9 / 622 / 0 | 0 |
| Sōzu lib | 10 / 1236 / 0 | 0 |
| nom | 8 / 652 / 0 | 0 |
| DOM with selected providers | 0 / 679 / 0 | 2 |
| selectors | 0 / 348 / 0 | 0 |

All 54 previously checked observations remain deeply identical. Every original
item ID and extent remains; all 416 original DOM item objects and its 42 original
unsupported-macro diagnostic lines are unchanged. This is expansion progress,
with no new checked DOM item or executable root.

All 62 targeted invocation refusals clear: two `time!` and 60
`unwrap_or_return!`. Nine unwrap sites now expose nested `small_char_set!`
refusals; the other 51 have no replacement macro-refusal tombstone within their
original extents. The 60 unwrap sites belong to tokenizer `step`, whose first
cause remains the authored unsafe construct at `tokenizer/mod.vva:766:38`.
The two time-owning item rows, `process_token` and `run`, move from unavailable
macros at 245:29 and 361:37 to the refused unsafe impl member at 1947:5. Their
reasons report uncertain name lookup after that source refusal. The full-root
census does not report an Instant/clock diagnostic; any isolated timing probe
is a different observation.

Selected DOM ordinary diagnostics change 2,263 → 2,153; unsupported macro lines
change 761 → 708, exactly 62 removed plus nine new children. Four direct macro
import refusals clear. Tombstones change 1,615 → 1,556: 62 invocation, four direct
import and two dependent-import records disappear, and nine child records appear.
Two retained dependent imports now point to the unresolved `markup5ever` glob in
html5ever's root. Sōzu lib also loses three unresolved `crate::StateMachineBuilder`
macro-import diagnostics/tombstones; its item rows remain identical.

The nine newly exposed child sites are tokenizer lines 805, 819, 832, 845, 862,
882, 1238 and 1252 at column 53, plus 1269:21 inside the original multiline parent
beginning at 1266:23. They join the existing unresolved `small_char_set!` site.
The actual definition is already exported by markup5ever's root; its use from
html5ever needs that provider's dependency alias environment.

Markup5ever's `expanded_name!` is likewise already exported. Its templates
qualify `$crate::interface::ExpandedName`, but call `ns!` and `local_name!`
unqualified. Independent Rust crate-chain controls show that importing only
`expanded_name!` leaves those helpers absent; importing the helpers at the
caller works, caller definitions can change their meaning, and `$crate` stays
with markup5ever through html5ever's glob reexport. Source roots selected for
the consumer do not create aliases inside either provider.

The following dependency slice supplies those explicit aliases. Generated
`web_atoms` definitions still require authenticated build outputs for its two
`include!(concat!(env!("OUT_DIR"), ...))` inputs. Ordinary provider types,
coherence, borrowing and capabilities remain separate checking obligations.


#### Explicit provider dependencies in the DOM census

Provider dependency inputs name an owner, an owner-visible alias and an already
selected crate. They authenticate a crate-local external prelude without selecting
another file or granting ordinary-provider execution. The DOM selection adds
`--macro-provider-dependency html5ever:markup5ever=markup5ever` and
`--macro-provider-dependency markup5ever:web_atoms=web_atoms`. The source bytes,
selected roots and consumer aliases remain unchanged. Authored root extern
bindings retain their privacy; macro-use imports have importing-crate visibility.
Original-definition `$crate` paths stay with that definition through reexports,
while unqualified helper calls resolve at the invocation caller.

The comparison has two stages. The immutable parent compiler `81a87da02` and
the fixed-point current compiler first receive exactly the same selections with
no edges: every ordinary diagnostic file and every complete item/tombstone array
is identical. A second comparison uses that same current compiler and adds only
the two explicit edges. Both stages preserve all 54 previously checked row
objects and all 7,128 item identities in order across five roots and two modes.
Every one of the 416 original DOM consumer item objects is unchanged.

| Root | Before and after checked / blocked / rejected, per debug mode |
| --- | --- |
| Sōzu bin | 9 / 622 / 0 |
| Sōzu lib | 10 / 1236 / 0 |
| nom | 8 / 652 / 0 |
| DOM with selected providers | 0 / 679 / 0 |
| selectors | 0 / 348 / 0 |

All ten unavailable `small_char_set!` sites disappear: the existing tokenizer
site at 740:27 and the nine newly exposed sites at 805:53, 819:53, 832:53,
845:53, 862:53, 882:53, 1238:53, 1252:53 and 1269:21. No replacement diagnostic
or invocation tombstone appears at those coordinates. Their enclosing tokenizer
`step` remains blocked by the existing unsafe construct at 766:38.

All 36 unavailable `expanded_name!` source locations also disappear. Generated
tag-set expansions repeat those locations, so they represent 192 invocation
tombstones. They expose 192 unavailable `ns!` and 192 unavailable
`local_name!` invocation tombstones, reported as 36 ordinary diagnostic lines
for each helper. Exactly 83 selected html5ever item rows change only their first
cause, from `expanded_name!` to `ns!` at the same coordinate: 59 in
tree-builder `mod.vva`, six in `rules.vva`, 15 in `tag_sets.vva` and
three in `driver.vva`. Two owners retain an earlier helper blocker:
`step_foreign` retains `local_name!` at `rules.vva:1626:17`, and
`is_foreign` retains `ns!` at `mod.vva:1625:16`.

Per debug mode, DOM ordinary diagnostics change 2,153 → 2,334 and tombstones
1,556 → 1,723. Unsupported macro lines change 708 → 734, exactly
708 − 10 − 36 + 36 + 36. Markup5ever's authored `extern crate web_atoms`
refusal clears. Ordinary selected-provider paths now reach their explicit
unsupported boundary, and an unresolved `tendril` import becomes visible.
There is no new checked or executed DOM item; Sōzu, nom and selectors retain
identical diagnostics and item/tombstone arrays.

The following slice supplies authenticated, explicitly selected generated inputs
for web_atoms' two `include!` sites. Expansion, checked admission and execution
remain separate observations.


#### Selected generated provider inputs in the DOM census

The selected input surface now authenticates the two generated files included
by pinned web_atoms 0.2.3 at `lib.vva:54:1` and `55:1`. Preparation reused the
crate archive's unchanged `build.rs`, `entities.rs` and `local_names.txt`.
The archived build program was compiled as an explicitly invoked binary, with
implicit package build-script execution disabled, using the pinned DOM
`Cargo.lock` dependency closure: `phf_codegen`, `phf_generator` and
`phf_shared` 0.13.1, `string_cache_codegen` 0.6.1, `fastrand` 2.3.0,
`proc-macro2` 1.0.103, `quote` 1.0.42, `siphasher` 1.0.1 and
`unicode-ident` 1.0.22. An offline, locked Cargo build and two explicit
generator runs produced byte-identical `generated.rs` (327,575 bytes) and
`named_entities.rs` (324,943 bytes). The compiler does not run this generator.

The source mount `target/dom-generated-provider-inputs` copies the preceding
DOM/provider projection without changing its files and adds the two original
`.rs` outputs under `generated/web_atoms/`. Both census selections authenticate
the same complete input inventory, including these files. The provider roots,
consumer aliases and two dependency edges from the preceding section stay fixed.
The selected run adds exactly:

```text
--macro-provider-generated web_atoms=generated/web_atoms/generated.rs
--macro-provider-generated web_atoms=generated/web_atoms/named_entities.rs
--macro-provider-env web_atoms:OUT_DIR=../../generated/web_atoms
```

The relative value resolves from the including
`providers/web_atoms-0.2.3/lib.vva` directory. The runner deletes ambient
`OUT_DIR`; the explicit values and exact selected bytes participate in
authentication and replay. Included tokens preserve their source file, include
ancestry and defining provider identity.

The final fixed-point compiler first receives the unchanged selection without
generated inputs. Against the immutable pre-slice compiler, only the two
`include!` refusals and their associated blocked/invocation renderings change:
`E_UNSUPPORTED_MACRO` becomes `E_INCLUDE_ENV`, because the provider's
`OUT_DIR` has not been selected. No item row or first cause changes in that
comparison. A second comparison holds the final compiler fixed and adds the
three options above.

Both comparisons preserve all **54 complete raw checked observations** and all
**7,128 original item identities in order** across five roots and two debug
modes. There are no item-ordinal renumberings and no mount-path mappings. Each
count below applies independently to debug assertions off and on.

| Root | Without generated selection, checked / blocked / rejected | With generated selection, checked / blocked / rejected |
| --- | --- | --- |
| Sōzu bin | 9 / 622 / 0 | 9 / 622 / 0 |
| Sōzu lib | 10 / 1236 / 0 | 10 / 1236 / 0 |
| nom | 8 / 652 / 0 | 8 / 652 / 0 |
| DOM with selected providers | 0 / 679 / 0 | 0 / 685 / 0 |
| selectors | 0 / 348 / 0 | 0 / 348 / 0 |

Per mode, DOM ordinary diagnostic lines change **2,334 → 279** and tombstones
**1,723 → 368**. Both selected include refusals disappear. The helper counts
below distinguish ordinary source locations, invocation tombstones and item
first causes; generated expansions can repeat a source location.

| Refusal | Before: locations / invocation tombstones / item first causes | After |
| --- | ---: | ---: |
| `include!` | 2 / 2 / 0 | 0 / 0 / 0 |
| `ns!` | 151 / 307 / 145 | 0 / 0 / 0 |
| `local_name!` | 557 / 1012 / 32 | 0 / 0 / 0 |
| `namespace_prefix!` | 11 / 11 / 0 | 0 / 0 / 0 |

`namespace_url!`, `small_char_set!` and `expanded_name!` retain zero
unavailable-definition locations, invocation tombstones and item first causes.
All eight non-DOM ordinary streams and complete item/tombstone reports remain
byte-identical between selections.

Exactly **177 old DOM rows** change first cause in each mode: 57 consumer rows
change cause only, while 120 provider rows change cause and reason. The new
causes remain authentic refusals at these authored locations:

| Rows | Consumer / provider | New first cause |
| ---: | ---: | --- |
| 96 | 0 / 96 | Unsupported unsafe impl member, html5ever `tokenizer/mod.vva:1947:5` |
| 42 | 41 / 1 | Ambient `print!`, html5ever `tree_builder/mod.vva:301:30` |
| 34 | 16 / 18 | `std::cell::Ref`, consumer `src/selection.vva:1:19` |
| 1 | 0 / 1 | Unavailable `warn!`, html5ever `serialize/mod.vva:69:13` |
| 4 | 0 / 4 | Unavailable `warn!`, html5ever `serialize/mod.vva:153:21` |

The six added rows are generated methods, all blocked. Three `get` methods
retain parse refusals at block-local static expressions in `generated.rs`,
at 3:118, 4125:115 and 4150:118. Three `empty_string_index` methods retain
namespace uncertainty caused by the existing unsupported static at web_atoms
`lib.vva:19:5`. The final DOM catalog contains 416 original consumer rows,
263 selected-provider rows and these six generated rows. No DOM item or root
is newly checked or executed; ordinary provider types, static initialization,
trait/coherence, borrowing, unsafe behavior and capabilities remain separate
obligations.

The serial final runs take 51.166 s without selection and 58.794 s with it.
Against the preliminary compiler, all 20 ordinary streams, complete item/tombstone
reports and stdout files are byte-identical across both selections. Each raw
stderr changes only its statistics line, with decoded differences limited to
timings and peak RSS. These are refusal-frontier measurements, not a performance
or whole-program admission claim. Raw commands, source inventories, generated
source provenance and independent comparisons are retained outside the repository
in the private evidence store under `velvalia-web-atoms-pro/`:
`census-investigation/generation-provenance.json` and
`final/census-report.md` identify the exact preparation and final runs.

The next bounded slice should preserve complete qualified refused declarations
and their authored owners before narrowing recovery uncertainty. Exact UTF-8
byte spans show that both unsafe SIMD methods are split between `unsafe` and
`fn`, while two `pub static` declarations are split after `pub`. They remain
blocked today; recovery must retain the qualifier, attributes, signature, body
and provider identity together rather than expose an independently admissible
ordinary function after dropping its qualifier.

A separate later slice can prove declaration and coherence effects for complete
recovered control-flow regions. The current generated census reports a match
containing the ambient `print!` refusal as first cause for 376 rows, the unsafe
member for 141, and complete-context `Ref` refusals for 129. These are current
populations, distinct from the 177 newly moved rows. Clearing one earlier cause
can expose another and does not predict checked admission. Any narrower
control-flow summary must account for all branches, nested declarations,
attributes and opaque macros while preserving the refused owner.


#### Complete qualified refusal units

Qualified source-file declarations now retain their attached docs/attributes,
visibility/qualifiers, signature/body and authored owner in complete recovery
extents. The catalog preserves the original function anchors and order; those
anchors remain inside the refusal and cannot authorize an independent suffix.
Public statics remain one refusal through the initializer's semicolon. Primary
causes and ordinary diagnostic anchors remain unchanged. Reported owner metadata
is additive and does not prove a narrower namespace or coherence footprint.

The paired full-root census compares the assigned generated-provider compiler
against the final byte-identical bootstrap compiler using exactly the same source,
library, generated-file and provider-selection bytes. It retains all **54 complete
raw checked observations** and all **7,140 exact original item identities in
order**, including the preceding slice's twelve generated observations across
both modes. No path, span, name or ordinal normalization is used, and no row
becomes newly checked. Each row below applies independently to both debug modes.

| Root | Before checked / blocked / rejected | After checked / blocked / rejected | Rows changing cause per mode |
| --- | --- | --- | ---: |
| Sōzu bin | 9 / 622 / 0 | 9 / 622 / 0 | 4 |
| Sōzu lib | 10 / 1236 / 0 | 10 / 1236 / 0 | 4 |
| nom | 8 / 652 / 0 | 8 / 652 / 0 | 0 |
| DOM with selected generated providers | 0 / 685 / 0 | 0 / 685 / 0 | 1 |
| selectors | 0 / 348 / 0 | 0 / 348 / 0 | 0 |

Across both modes, **18 first causes** move among **22 changed blocked rows**;
there are eight reason changes and no dependency changes. The four Sōzu
`access_logs.vva` duplicate methods at 29:12, 39:12, 45:12 and 51:12 now retain
their own unsafe impl-member causes at columns 5. Previously three reached
raw-pointer body refusals at 30:32, 46:49 and 52:46, and the fourth inherited the
preceding unsafe trait-item cause at 24:5. These four changes occur in both bin
and lib roots. DOM's SSE2 method at `tokenizer/mod.vva:2003:12` moves from the
raw-pointer body cause at 2031:56 to its own unsafe impl-member cause at 2003:5.
Sōzu's `get_executable_path` and DOM's SIMD method retain their existing unsafe
causes while their reasons become direct overlap with the complete refusal.

All ordinary non-E_BLOCKED diagnostics remain byte-identical in every root/mode.
The only removed ordinary lines are duplicate E_BLOCKED renderings for the
consolidated public static: one in each Sōzu root, two in DOM and two in selectors
per mode. No ordinary line is added or relocated. DOM diagnostics become
279 → 277 and tombstones 368 → 366 per mode; all 219 primary diagnostics remain.
Sōzu bin diagnostics become 831 → 830 off and 833 → 832 on, lib 1,159 → 1,158,
nom stays 45, and selectors becomes 119 → 117 off and 121 → 119 on. Complete raw
tombstone changes, including owner-only additions, are classified separately.

The DOM first-cause populations remain 376 rows at the print-containing match
(328 consumer / 48 provider), 141 provider rows at the first unsafe SIMD member,
and 129 rows at the complete-context Ref refusal (87 consumer / 42 provider),
per mode. The first SIMD cause also owns 90 dependent-import tombstones.
These populations do not predict checked admission. Complete owner retention
precedes any later footprint relaxation; this change narrows no footprint.

The subsequent fragment-integrity slice below closes the block-local qualified
statement gap and proves macro/alternate-entry refusal containment. Invocation
rollback still does not claim contiguous per-declaration generated spans.
The eventual control-flow slice must prove declaration/coherence effects over
every branch and nested block of the print-containing match while retaining its
original capability refusal and uncertainty for opaque or malformed producers.

Commands, exact input inventories, raw streams and the independent comparison
are retained in the private evidence store under
`velvalia-qualified-recovery-pro/`:
`final/comparison/report.md` summarizes the census and `report.md` records
verification and the bounded next work. Lead owns the full integration gate.


#### Borrowed receiver and trait evidence

The receiver fixture retains Sōzu's `Ready` tuple declaration and
`is_empty` method, a named-field buffer capacity reduction, two applications
of a source trait, a second trait with the same short name, and the buffer
destructor. Checked item records advance from one to seven in each debug mode.
The corresponding valid source evaluates to 42 on both velvalia engines and at Rust opt0 and
opt3. An unresolved import and an ambient-output refusal keep the reduced root
in item-reporting mode.

A duplicate or blanket receiver for the `u16` application blocks that
application. The `u8` application and the separately declared trait can still
check. A malformed trait qualifier leaves the trait identity unproved for
that receiver. A competing receiver through a refused alias keeps the exact
import cause. A refused destructor blocks the buffer method through its
recorded dependency. Whole-source execution and publication still refuse.

The pinned bin and lib roots retain eight and nine checked items respectively in
both modes. Their original diagnostic text and checked item records match the
preceding producer byte for byte. Complete imports remain namespace
dependencies. In the library root, 346 blocked method records now cite the
refused `dyn` region that leaves coherence open.

#### Retained inherent implementation headers

The Sōzu readiness reduction retains the exact `Ready` declaration and
inherent implementation, including its associated constants and the eight
method bodies, then appends an ambient-output refusal. In both modes the
reduction advances from zero checked items to one, `Ready::is_empty` at the
original line 17. The other seven methods keep their unresolved body inputs.
The full Sōzu and nom roots keep their existing checked sets while unrelated
opaque implementation producers remain in their source closures.

The independent fixture checks one borrowed scalar method across a refused
sibling. Its valid twin agrees on 42 across both velvalia engines and Rust.
The semantic-only control enters the report through ordinary checking,
retains the unresolved-name diagnostic, and still checks the sibling method.
A repeated member name or refused member header blocks the affected owner.

#### Qualified imports and scoped implementation refusals

Qualified replay follows the resolver's actual namespace slots. The fixture
selects a module alias through two type-namespace re-exports and a value with
the same spelling. It checks both routes while keeping the failed grouped leaf and
unrelated refused alias at their original source locations. An unresolved
qualified suffix blocks its caller. A glob anchored at `crate` carries the
upstream poison into the importing scope.

A refused trait member contributes its retained receiver and applied trait
header when its balanced source extent excludes nested declarations and macro
producers. The independent trait application and disjoint receiver check. The
same application and applicable destructor controls preserve their exact
causes. The opaque macro control leaves coherence open.

The nom 8.0.0 reduction retains the authored `ToUsize` declaration and the
`u8`, `u16` and `usize` implementations, with a re-export alias and a
refused `u32` member. In both modes, it advances from zero checked methods to
three at the original lines 1240, 1247 and 1254. The valid twin evaluates to 42
on both velvalia engines and in Rust at opt0 and opt3. The full pinned Sōzu and
nom roots at that revision still have opaque declaration producers and keep
eight, nine and eight checked items respectively.

#### Selected glob and block-local import replay

Selected module globs now preserve each exported spelling and namespace,
including the exact antecedent of a reexport. Block-local import trees retain
their lexical owner after function replay renumbers the block arena. Unused
grouped leaves are verified against the authored tree before projection; every
selected leaf, dependency and positive or negative lookup is checked again.
Synthetic inherited-local guards inspect exactly one block slot, retain authentic
poison and replay that slot's absence without inventing source diagnostics.
The original full catalog decides explicit precedence and used-slot ambiguity.
Unknown and poisoned targets retain their original upstream causes. Source
refusal still prevents execution, IR/image publication and checked edits.

The complete pinned census against exact baseline `dec3f7ba7` gives the same
results in both `off` and `on` modes:

| Root | Before checked/blocked/rejected | After checked/blocked/rejected |
| --- | ---: | ---: |
| Sōzu bin | 9 / 598 / 0 | 9 / 598 / 0 |
| Sōzu lib | 10 / 1,224 / 0 | 10 / 1,224 / 0 |
| nom | 8 / 651 / 0 | 8 / 651 / 0 |
| DOM | 0 / 423 / 0 | 0 / 423 / 0 |
| selectors | 0 / 348 / 0 | 0 / 348 / 0 |

All ten ordinary diagnostic streams, complete item rows and tombstones are
byte-identical. Changed blocker rows: zero. No original upstream item is newly
admitted by this slice, so no new import-driven reduction value is claimed.
Earlier poison precedes this replay limit: Sōzu lib's 47 poisoned block-local
leaves (including macro-produced leaves) inherit `thread_local!` at
`lib/src/metrics/mod.vva:22:1`; all six nom glob leaves inherit the retained
`cfg(doctest)` refusal. DOM's three local `super::*` globs inherit its unavailable
`std::cell::Ref` input. Selectors' local enum globs retain the `bitflags!` cause.

Focused controls cover distinct slots from one glob, reexport chains, module
anchors, whole-block import scope, multiple selected grouped leaves, same-spelled
type/value slots, precedence, sibling isolation, inner and enclosing ambiguity,
ambiguous globs, poisoned targets and publication/edit rollback. Pattern controls
retain an imported function hiding an outer constant and refuse a projection
that would expose a formerly hidden constant. An absent block-slot control also
refuses a projection that would change an inherited local into an imported value.
Bare binding patterns under ambiguous outer globs remain refused, matching Rust's
classification boundary; a mutable parameter supplies the accepted isolation twin.
At that checkpoint, macro-generated inherited-local controls exposed an ordinary
lowering mismatch: native/interpreter selected the outer value 3 where Rust
selected the inner imported value 10, and partial replay refused the intersection.
The [lexical precedence correction](status.md) now makes inner value imports hide
inherited ordinary and macro-generated locals and lifts that replay boundary.
The same five-root census remains byte-identical against baseline `933ac61fa2`.
Empty local import trees and enum glob targets remain separate bounded contexts.

#### Scalar layout queries in refused Sōzu roots

The pinned command provider's `channel::delimiter_size` at
`command/src/channel.vva:461` calls `std::mem::size_of::<usize>()`.
The same source closure supplies both Sōzu roots. The scalar layout query now
resolves through the ordinary value namespace and becomes a checked `usize`
literal. Replay observes the original path and its type argument.

In both debug configurations, Sōzu bin advances from 8 to 9 checked items
and Sōzu lib from 9 to 10. Each root gains the same authored provider function.
nom keeps its 8 checked items. The complete ordinary diagnostic streams,
tombstones, item IDs and previous checked rows match the baseline in all six
comparisons. All six whole-root checks return status 1.

#### Earlier ordinary numeric traits frontier

<!-- numeric-evidence-v1 sha256:53c52136581be3be25a96ff0bfa4e7077207da1e8f75548cc3aaa456e746a484 -->

The actual source checkpoint, independent source review, completed unchanged-source census and review, and current full gate are bound by the canonical evidence digest above. Bootstrap starts from published core128 native fd83ea00de8b306e44534b50bdee0da47464e2c096a36c2567e2699a2cb1ec86 and seed 4bbd931edf8422044cb61acfc6c3c4fba580a0d61e7283474ba624b9696f90a3. The initial and refreshed logs record no automatic seed bridge. First and reproduced numeric generations are byte-identical; final acceptance accounting is bits: reused exact first-producer evidence, rhs: reused exact first-producer evidence, range: reused exact first-producer evidence. Core34/strict76 and parent CI are retained history, not fresh numeric proof.

The numeric form is limited to the exact ordinary source operator and conversion contracts proved by its authenticated numeric source checkpoint. Its declared RHS applications, selected implementation identities, provider behavior, focused cases, retained boundaries and query/unit evidence remain bound to that final producer and source library.

The focused numeric population passes 37 cases / 74 engine routes. Rust covers 13 values/output cases and 24 verdicts: 20 matching refusals and four Rust-accepted VVA boundaries. The unchanged prior population passes 200 cases / 400 routes. First bits and RHS checks are one case / two routes each; the four range-repair cases are eight routes. The closed source proof contains 200 core and 536 source cases (736 total). Numeric query/edit evidence and retained core/defaults/origins proofs are separate; only the explicit core-unit artifacts establish cold/warm unit behavior.

Twelve unchanged-source observations across six projected roots give nom 45 -> 45 classified, 0 prior-unclassified, 0 recovery; dom 39 -> 39 classified, 0 prior-unclassified, 0 recovery; sozu 968 -> 968 classified, 34 prior-unclassified, 18 recovery. The actual changed diagnostic-stream count is 0; new unclassified identities are zero. Original source/projection bytes are unchanged. These refusals do not admit a whole foreign root or execute nom's own tests.

| Specimen | Rank | Observed cause | Sites |
| --- | ---: | --- | ---: |
| nom | 1 | Configuration attributes on match arms | 16 |
| nom | 2 | Higher-ranked lifetime trait bounds | 13 |
| nom | 3 | Namespaced rustfmt attribute | 6 |
| nom | 4 | Function-pointer result types | 4 |
| nom | 5 | Documentation cfg predicates | 3 |
| nom | 6 | Unsafe block surface | 2 |
| nom | 7 | Statement-list macro expansion | 1 |
| dom | 1 | Dependency-provided atom macros in expressions and patterns | 24 |
| dom | 2 | Shared interior mutation and borrow guards | 9 |
| dom | 3 | Macro-valued documentation attribute | 1 |
| dom | 4 | Boxed dyn Iterator | 1 |
| dom | 5 | Namespaced rustfmt attribute | 1 |
| dom | 6 | Attribute on an expression statement | 1 |
| dom | 7 | Immutable static test data | 1 |
| dom | 8 | std::io data/type facade | 1 |
| sozu | 1 | Macro calls without a visible declarative definition | 478 |
| sozu | 2 | External prettytable declarative macro provider | 121 |
| sozu | 3 | ambient_effect_calls | 96 |
| sozu | 4 | unsafe_or_raw_pointer | 65 |
| sozu | 5 | trait_object_dispatch | 44 |
| sozu | 6 | pure_standard_data_types | 38 |
| sozu | 7 | Borrowed formatting-arguments macro surface | 20 |
| sozu | 8 | RefCell-based interior mutation | 18 |
| sozu | 9 | Error-derive helper attributes on enum variants | 12 |
| sozu | 10 | Standard unimplemented macro surface | 10 |
| sozu | 11 | standard_io_traits | 9 |
| sozu | 12 | Source-information and token-string macros | 8 |
| sozu | 13 | standard_os_imports | 8 |
| sozu | 14 | associated_constants | 6 |
| sozu | 15 | external_crate_binding | 5 |
| sozu | 16 | Thread-local declaration macro surface | 4 |
| sozu | 17 | Namespaced source attributes | 3 |
| sozu | 18 | Target-environment cfg predicates | 3 |
| sozu | 19 | Compile-time environment macro input | 2 |
| sozu | 20 | Global static state | 2 |
| sozu | 21 | same_process_thread_api | 2 |
| sozu | 22 | Standard todo macro surface | 2 |
| sozu | 23 | async_block | 1 |
| sozu | 24 | at_pattern_lexing | 1 |
| sozu | 25 | build_generated_source | 1 |
| sozu | 26 | Configuration expression macro surface | 1 |
| sozu | 27 | Unsupported declarative fragment kind | 1 |
| sozu | 28 | Declarative macro statement sequences | 1 |
| sozu | 29 | Type fragments in declarative macro matchers | 1 |
| sozu | 30 | External nix ancillary-data macro provider | 1 |
| sozu | 31 | macro_token_lexing | 1 |
| sozu | 32 | Reserved gen spelling used as a callable identifier | 1 |
| sozu | 33 | shared_heap_ownership | 1 |
| sozu | 34 | Tuple destructuring in a function parameter | 1 |

The [numeric proof](../bench/numeric-traits.md) records actual gate and standalone outcomes. Exact reviewed identities are retained for nom, DOM, and Sozu. The previous frontier and its published core proof remain immutable history. Disappearing diagnostics alone do not establish source admission.

#### Earlier lifetime-where frontier

The preceding lifetime-where implementation, producer
`59c7df4c…749a0836a`, adds named lifetime-outlives where predicates on free
functions and inherent methods to the earlier forms, within the
[language limits](language.md). A predicate such as `where 'long: 'short`
feeds the existing directed region obligations. Both sides must resolve to
declared names in the proper scope, including an enclosing inherent impl.
The relationship applies during unused-body checking and at calls. Queries
preserve the written edge and exact declaration references; checked body edits
and function renames retain the contract and refused edits roll back.

Ordinary results retain mutable-storage invariance. An opaque result lifetime
requires its hidden references to outlive that lifetime without equating their
stored lifetimes to it. The controls combine these rules with const-qualified
functions, const usize parameters and borrowed `T: ?Sized` referents.
Trait return origins still require exact lifetime-label agreement. Paired
trait methods must have identical directed inline edges after method-local
binders are paired by position; adding or dropping an edge refuses. Edges
involving an enclosing lifetime remain refused pending owner substitution.
Trait-method and implementation-header where predicates, anonymous/static
lifetime predicates, higher-ranked predicates and type-outlives where predicates
such as `T: 'a` remain located boundaries. No checked-IR, independent-checker,
library or runtime rule changes.

All twelve observations repeat on unchanged upstream bytes. **All 146 original
impl-Trait/qualified/equality target diagnostic identities remain absent**: 129
nom sites and 17 DOM sites. The primary frontier is nom **149→17** and DOM
**95→63**, for a combined **244→80**. Relative to published Sized, nom changes
**15→17** and DOM **64→63**. The net increase from 79 to 80 records two newly
explicit type-outlives where refusals and one removed named-lifetime predicate.
Sōzu remains at **448 classified sites and 34 prior-unclassified rows**.
No large root or real nom module tree has been admitted, and no nom own test
has run under velvalia.

| Stage | nom primary sites | DOM primary sites | Original target diagnostics absent | Semantic scope established |
| --- | ---: | ---: | ---: | --- |
| Original baseline | 149 | 95 | 0 | Original compiler |
| Associated equality | 143 | 92 | 13 | Equality bindings |
| Qualified paths | 100 | 83 | 63 | Equality and qualified type/value paths |
| Argument impl Trait | 24 | 78 | 146 | Arguments; only 65 original target source forms supported, results still refused |
| Result impl Trait | 24 | 78 | 146 | All three form categories, in their documented subset |
| Const functions | 24 | 64 | 146 | Bounded const-qualified declarations and runtime calls; CTFE remains separate |
| Const generics | 18 | 64 | 146 | Function/receiver-impl const usize parameters; nominal const parameters and global constant array lengths remain separate |
| Sized bounds | 15 | 64 | 146 | Named relaxed parameters and existing borrowed representations; owned unsized storage remains separate |
| Lifetime where predicates | 17 | 63 | 146 | Named free/inherent lifetime edges; two type-outlives where boundaries newly explicit |
| Positional trait arguments | 17 | 63 | 146 | Exact applied type contracts and input/result inference for concrete tuple methods; later barriers still mask the original roots |
| Type-parameter associated families | 17 | 61 | 146 | Exact family contracts and delegated parser inference; two lifetime-family parse refusals vanish behind later semantic boundaries |

The APIT/RPIT history remains explicit: APIT consumed opaque result syntax
while other parse errors masked its unsupported-result resolver. Dedicated
semantic and query/edit controls later established RPIT support. Const-header
and relaxed-bound diagnostic removals likewise did not admit their original
positional `Parser<I>`, Fn/Borrow or GAT contracts. The six nom const-header
removals retain positional-trait and receiver-occurrence limits. In this
historical cohort, parser and macro errors masked the later `MAX_FDS_OUT`
array length refusal. Sized, const-function and opaque-result restrictions remain
as documented.

The summary pins durable raw receipts, exact re-ranking payloads and reviewed
original-source hashes. Reproduce the results with the
nom review,
DOM review, and
Sōzu review passed to
`bash tools/real-programs/rerank.sh --review`. Ten complete exit/status/stdout/stderr identities are
byte-identical to published Sized; only the nom and DOM projections change.
Original-suffix observations, source/projection hashes and the literal library
inventory remain unchanged. There are no new unclassified diagnostics or
current recovery exclusions after exact source review.

The DOM `Selection::select` predicate at `selection.rs:569:9` relates its
enclosing impl lifetime to a method lifetime and now parses. Its disappearance
establishes no surrounding-method or root admission. The nom predicates at
`bytes/complete.rs:424:46` and `multi/mod.rs:964:29` instead constrain types
`I` and `F` to outlive a lifetime. The parser now explicitly refuses those
contracts before folding type-parameter bounds. Previously those generic
lifetime entries were skipped; concrete type-target predicates already had a
later refusal. These are independent type-outlives where primaries, not recovery
from an earlier opaque return and not evidence of prior root admission.

The focused suite passes **90 cases / 270 route checks**: 180 final-native
engine checks and 90 separate Rust checks, comprising 37 values/output cases
and 53 verdicts. The population is 46 lifetime-family cases plus 12 APIT and
32 RPIT regressions. Source checking and all four query/edit/cache suites pass.
The unchanged associated-equality refusal and option/result-view control each
pass separately on two engine routes and their Rust oracle; both are outside
the 90 cases. The owner-substitution refusal also has its exact located
diagnostic and a direct Rust library-metadata acceptance oracle. This repeated
boundary check is not an additional focused case. Prior and overlapping
hosted populations are retained as history, without aggregation.

The native self-build reaches a byte-identical fixed point and passes library
checking with the refreshed seed. The first unpublished lifetime bootstrap
failed on `prelude.vva:148:9`: duplicate result-scope proof retained both
exclusive enum alternatives despite the existing returned-view contract.
The frontend repair skips only surface-result obligations already covered at
the exact projection and region. Nested and invariant regions, and unrelated
named/elided result leaves, still require their scoped proof. The library and
independent checker are unchanged. The failed producer `ff6669ff…`, original
logs, source patch and Rust-hosted repair proof remain in the validation record;
the canonical proof above is fresh on final native `59c7df4c…`.
The full four-worker gate passes in 721.195 seconds with 6175 fresh case
requests and 128 IR mutants, zero findings. The standalone real-programs
validation also passes. Publication CI is recorded with the landing report. Historical proof records
pin completed checks and root-owned validation paths.

The original fifteen foreign reductions retain **six checking and nine
refusing**, with no fixture changed or newly promoted in this stage. The
handwritten Holder/opaque/qualified/equality reductions retain their recorded
origin and do not count as upstream module admissions. The independently
admitted session literal-repeat and Poll default-method diagnostics remain
outside those fifteen; their earlier unchanged-body proofs are preserved.

Published Sized passed its full gate in 750.411 seconds with 6083 fresh
requests, zero reuse and 128 mutants, zero findings, plus standalone validation.
Its first failed gate and diagnostic-precedence/vector-advice repair remain
recorded, along with the separate Poll admission. The earlier const-generics
expectation/argument-placement failure and const-function fingerprint failure
also retain their repairs and later successful gates. These historical results
are separate from that lifetime gate.

The tables give **observed unique sites** and physical lines in files containing
those sites. File coverage overlaps between rows and includes inactive code;
it must not be summed as independent blocked lines. Exact causal lines blocked
behind each refusal are unknown while earlier parsing stops admission. Selected
source upper bounds are nom 21,397, DOM root 7,773 and Sōzu 38,575. No fabricated
transitive blocked-line count is used.

#### Inference through advertised opaque callable results

The next bounded result-opaque slice preserves generic substitutions already
solved from a producer's declared signature. The ranking below weighs observed
use and implementation scope; it does not replace the full-root refusal census.

| Rank | Observed boundary | Pinned source evidence | Scope |
| --- | --- | --- | --- |
| 1 | Infer producer arguments through an opaque callable | nom `bits/complete.rs:96,125`, `bits/streaming.rs:72,101`; `sequence::tuple` and its delayed-use example | Existing source equations; no new IR or lifetime identity |
| 2 | Explicit higher-ranked binder on an opaque callable | nom `tests/reborrow_fold.rs:13` | One integration-test helper; input/output binder support remains separate |
| 3 | Stored views without a separate result lifetime bound | Sōzu `metrics/local_drain.rs:210,267,306`; DOM `node/node_ref.rs:90,117,137` | Requires a source capture inventory and advertised method-result origins |
| 4 | Higher-ranked nominal trait applications | Thirteen nom and one selectors source sites | Requires distinct fixed/fresh region witness identities |

The four nom production callers use `take(count)(input)` or
`take(1usize)(input)?` without explicit producer type arguments. Their opaque
callable signatures already expose the relevant input, output and error types.
The frontend now retains the resulting equations under the exact call-expression
and producer identities, materializes known arguments under the caller's own
substitutions, and rechecks bounds during ordinary instantiation. The hidden
closure layout supplies no missing type information. Written reference shapes
may resolve their referents before argument evaluation; bare generic parameters
retain move semantics. The checked IR, checker, interpreter and backend are unchanged.

The paired executable reduction uses nom 8.0.0 at
`2cec1b3e4c9ccac62c902d60c00de6d1549ccbe1`. It preserves the exact
`Tuple` trait, empty-tuple implementation and `tuple` producer from
`src/sequence/mod.rs:228–233,297–302,315–321`, including their attributes.
The input file SHA-256 is
`6e7e65213283c2fbfa2297fae0ae1d1f02a2fb6ee5e79dde761974054815814c`.
Compatible error/trait support and the caller are explicitly handwritten
reduction scaffolding, not original nom implementations.

| Same-source reduction | Baseline | Candidate | Rust |
| --- | --- | --- | --- |
| `let mut parser = tuple(());` followed by a typed callable use | E_TYPE: producer `I` needs a type argument | 42 on native and interpreter | 42 |
| Explicit `tuple::<i64, (), (), ()>(())` control | 42 on both engines | 42 on both engines | 42 |

The [38 focused cases](../tests/conformance/opaque_inference/) cover immediate,
delayed and output-driven inference, rigid and const parameters, nested calls,
aliases, macro-expanded call identities, named/anonymous closure parameters,
argument order, reborrow/unsizing, contextual coercion precedence, bound failures
and opaque identity. They retain
explicit refusals for nested and trait-method opaque results, direct higher-ranked
opaque binders and implicit stored-view captures. The return-opaque host suite
also checks queries, rename, body replacement and rejected-edit rollback after
inferred producer calls.

The unchanged full nom root still refuses: original-suffix and suffix-projected
exit statuses, stdout and stderr are byte-identical before and after; projection
verification retains 106 tracked files and 65 aliases. Separate exact `take` plus
`bool` reductions still stop at generic conversion inference. Isolating the
unchanged `bool` functions also exposes their partial `(_, u32)` annotation
boundary, even with explicit producer arguments. Completing that annotation in
a separate control makes the baseline execute. These are remaining boundaries,
not admissions credited to this change. No whole nom root or upstream test suite
is claimed to execute under velvalia.

#### nom: generic code

[Original site table](real-programs-nom.json) and [current frontier](real-programs-current.json):
the current producer emits 35 raw rows: 17 unique primary sites and 18 E_BLOCKED
rows, with no current recovery exclusions. There are 13 upstream default-path
candidates and four inactive sites. The original baseline had 149 primary sites;
published Sized had 15. Two real type-outlives where bounds are now refused explicitly:
`I: Clone + crate::traits::Offset + Input + 'a` in escaped at
`src/bytes/complete.rs:424:46`, and `F: Parser<I, Error = E> + 'a` in fill
at `src/multi/mod.rs:964:29`. These are type-to-lifetime requirements, distinct
from the supported named lifetime-to-lifetime predicates. Both original functions
also retain positional generic-trait and core parser dependencies.

The three previous relaxed-bound diagnostics at `combinator/mod.rs:503:7`,
`513:29` and `524:7` remain absent. The six const-header diagnostics remain
absent too. Two AsBytes array receivers fit that declaration subset; two Compare
implementations place N only in a positional trait argument, and two FindToken
implementations still need positional generic-trait support. No surrounding
implementation or module admission follows from those header removals.

| Rank | Cause | Sites | Affected file lines | Owner / next route |
| --- | --- | ---: | ---: | --- |
| 1 | Macro $ tokenization | 8 | 6,418 | Compiler / checked expansion producer |
| 2 | error_position! expansion | 2 | 365 | Compiler / checked source producer |
| 3 | Type-outlives where predicates | 2 | 2,436 | Programs; explicit boundary for generic type lifetime bounds |
| 4 | Documentation/doctest cfg predicates | 3 | 460 | Language/configuration; inactive candidates |
| 5 | Unsafe blocks | 2 | 1,681 | Refused by design; checked indexing/ownership port |

All eight lexical errors are macro $ tokens. The two reviewed macro calls remain
the original `error_position!` branches in `bits::complete::tag` at 100:24 and
`bits::streaming::tag` at 76:24. The two new lifetime-bound diagnostics are also
independent primaries: the parser now rejects the actual type-target bound at
its exact span before generic-bound handling. No current recovery exclusion
is inferred from an earlier failure elsewhere in the root. Historical recovery
classifications and the original baseline are preserved unchanged.

Generic associated types, heap-held views and raw offsets remain in source
inventory behind this frontier; inventory is not an independently observed
semantic-refusal count. Unsafe get_unchecked paths need an explicit checked
implementation or an identified foreign boundary, with the port cost retained.

The [read-only module feasibility review](real-programs-current.json) remains
a source-dependency analysis, with no separate module check or port/harness.
Its smallest useful candidate is the bits tree: 539 physical local lines and
13 literal upstream test attributes. Actual error_position! calls remain
observed; positional Parser contracts, macro-generated tuple-parser tests,
Mode::Output<T>/process GAT dependencies and unsafe input-trait code remain
in the unchanged graph. Consuming const-generic/relaxed-bound headers and the
limited named-lifetime predicates does not establish module or own-test admission.

#### DOM: parser, owned tree and selector views

[Original site table](real-programs-dom.json) and [current frontier](real-programs-current.json):
127 raw messages contain 63 primary sites and 64 E_BLOCKED rows, with no current
recovery exclusions. There are 56 upstream default-path candidates and seven
test-only inventory sites. The original baseline had 95 primary sites; equality
had 92, qualified paths 83, APIT/RPIT 78 and Sized 64. The sole current named
lifetime predicate disappears at `src/selection.rs:569:9`: `select<'b>` inside
`impl<'a> Selection<'a>` declares `where 'a: 'b`. No new diagnostic replaces it
in this observation, but surviving parser barriers still prevent root admission.
The surrounding Selection operation is not claimed checked or executable.

All fourteen original const-function header identities remain absent. The
existing atom-macro pattern refusal inside `elem_require_linebreak` survives
at 127:19 after its const header at 124:7 disappears. The 22 macro sites retain
exact source accounting; only the atom-pattern site needs a current explicit
review now that the lifetime predicate is absent. The original nine shared-
mutation sites are historical refusals. [Checked cells](#checked-cells-in-the-pinned-census)
now provide Cell, RefCell and affine borrow guards; heap-held views remain a
separate representation boundary. The following table preserves the original
inventory; its Debug and cell rows are historical, not current refusal counts.

| Rank | Cause | Sites | Affected file lines | Owner / next route |
| --- | --- | ---: | ---: | --- |
| 1 | ns! / local_name! expansion | 22 | 1,843 | Compiler / producer; 17 default candidates and five test-only |
| 2 | Debug ? formatting | 24 | 207 | Historical producer refusal; ordinary Debug now supported |
| 3 | Generic associated types | 2 | 844 | Language |
| 4 | Box with dyn Iterator | 1 | 917 | Language |
| 5 | doc include_str! attribute | 1 | 45 | Language / producer |
| 6 | Expression-statement cfg | 1 | 510 | Language/configuration |
| 7 | rustfmt::skip; static CONTENTS | 1 + 1 | 692 each | Language; test-only |
| 8 | std::io imported as io::Result | 1 | 115 | Library data facade; not an ambient-I/O proof |
| 9 | Ref / RefCell / Cell | 9 | 4,073 | Historical cell refusal; [checked cells](#checked-cells-in-the-pinned-census) now supported; heap-held views remain separate |

The original 24 Debug-format sites were direct producer refusals. Ordinary `?`,
`#?`, derive(Debug) and source builders now work; map/set builders and ordered
collection Debug also have focused Rust witnesses. This does not establish DOM
root admission or a new whole-root refusal count. At that earlier checkpoint, borrowed `format_args!` remained
a separate representation boundary. The upstream tree uses RefCell, now provided
by the checked-cell surface. Its `Vec<NodeRef>` forms store heap-held views,
which remain outside the language's storage rule. The original inventory records
20 lexical occurrences on 19 lines, but no additional heap-view semantic-refusal
count is claimed before parsing succeeds. Any handle-based rewrite of those
stored views must count both representation and API/test adaptation.

#### Sōzu: concurrent network service

[Original site table](real-programs-sozu.json) and [current frontier](real-programs-current.json):
four roots still produce 482 unique located nonblocked rows: 448 now have a
classified cause and 34 prior parse/recovery rows remain unclassified. Another
486 E_BLOCKED rows are excluded, giving 968 raw projected rows. Published const
generics had 447 classified + 35 unknown; the raw and nonblocked totals are
unchanged. The original baseline had 486 nonblocked rows, including 37 unknown,
and 490 E_BLOCKED rows.

The old unclassified `T: ?Sized` diagnostic at
`command/src/logging/access_logs.rs:35:8` disappears. Parsing reaches the real
`unsafe fn duplicate` at 39:5 in the Option<&T> DuplicateOwnership implementation,
and emits E_UNSUPPORTED `unsupported construct: impl item`. Source review
classifies this as an independent unsafe primary, matching the neighboring
unsafe methods at 29, 45 and 51. It is neither recovery nor unsafe admission.
The frozen original unknown row is not retroactively added to a Sized baseline
category. The two earlier removed unknown rows remain explicitly recorded at
`command/src/state.rs:1409:23` and `1435:27`, on Iterator equality bindings.

The earlier `MAX_FDS_OUT` parser diagnostic at `scm_socket.rs:111:39` was absent
from this cohort. The later literal module constant change admits the
`[RawFd; MAX_FDS_OUT]` type in a [reduction](../tests/conformance/pass/sozu_module_constant_array_length.vva)
from the pinned Sōzu 1.0.6 file. The reduction preserves the count of 200
and uses `i32` for `RawFd`. It uses a literal repeat count. The full receive
function still includes the named repeat count and separate socket and macro
dependencies. The earlier delimiter_size observation covered its header only.
The historical totals include all six associated-constant sites.
[Pinned Sōzu source](https://github.com/sozu-proxy/sozu/blob/c5ff06a12bd514e06ab28965052d0ad1e19c45b3/command/src/scm_socket.rs#L99-L116)

| Rank | Cause | Sites | Affected file lines | Owner / next route |
| --- | --- | ---: | ---: | --- |
| 1 | Macro expansion | 235 | 11,224 | Language / checked producer |
| 2 | Macro $ / @ DSL tokenization | 2 | 2,306 | Language |
| 3 | Debug formatting | 21 | 7,344 | Language formatting producer |
| 4 | dyn traits | 15 | 2,622 | Language |
| 5 | Associated constants | 6 | 148 | Language |
| 6 | @ pattern | 1 | 167 | Language |
| 7 | async block | 1 | 68 | Language producer/runtime-future route |
| 8 | extern crate bindings | 4 | 320 | Package/language binding; not FFI |
| 9 | Generated source absent from original checkout | 1 | 257 | Package/build producer |
| 10 | Pure standard types/namespaces | 14 | 5,106 | Library and namespace routing |
| 11 | std::io Read/Write/self imports | 6 | 1,802 | Library facade; imports alone do not prove ambient calls |
| 12 | OS imports | 8 | 6,175 | Library adapters and explicit capabilities |
| 13 | Actual ambient calls | 86 | 7,562 | Refused by design; explicit authority |
| 14 | Unsafe/raw-pointer forms | 45 | 4,399 | Refused by design; ownership or foreign-process port |
| 15 | Arc | 1 | 68 | Refused by design |
| 16 | Same-process thread API | 2 | 209 | Refused by design / missing concurrency IR |
| — | Parse/recovery, not independently classified | 34 | 9,163 | No new gap assigned |

The 86 ambient calls are 82 print-family uses and one each of exit, read,
read_to_string and Instant::now. The unsafe group includes five unsafe function
trait/impl forms. The six associated constants are EMPTY, READABLE, WRITABLE,
ERROR, HUP and ALL in command/src/ready.rs. The original build script generates
command/src/proto/command.rs: isolated Rust output is 1,678 lines/68,847 bytes,
SHA-256 145d713a68f1ffb6b05de24ddfcae546a0e67a003fad306648022ba4c8accfdc.
That file is absent from the pristine original and is counted separately,
not silently supplied to the unmodified velvalia check.

### Port cost and command adoption

| Work | Upstream source changes retained | Operation route / present result |
| --- | --- | --- |
| Levenshtein historical port | One range expression; two Rust-2015 integration-header lines | Checked add-item/module projection and harness operations; current gate restores original algorithm bytes after compiler range support |
| nom | Zero | Byte-preserving path projection only; no accepted large port |
| DOM core | Zero | Byte-preserving path projection only; no accepted large port |
| Sōzu | Zero | Byte-preserving path projection only; generated Rust oracle output kept separately; no accepted large port |

The cohort adds 216 path aliases and no mechanical semantic translation.
Existing edit requires its original root and candidate to check, so it cannot
publish a repair directly into these invalid roots. The first crate found a
route through a checked bootstrap root, an untrusted projection producer and an
actual checked edit transaction. Future translators must preserve source mapping,
count every omitted/rewritten form, and run the upstream tests. A hand rewrite
bypassing a refusal remains charged to it.

Fifteen independently reduced Rust-valid diagnostic fixtures retain specific
exposed forms. Their original 105 handwritten .vva lines earn no operation credit.
The associated-equality, three qualified-path, opaque-return and relaxed-Sized
view reductions now check: six checking reductions and nine located refusals.
The opaque-return and Holder<T: ?Sized> reductions are accepted on both engines
and by direct rustc library-metadata compilation of each exact file; no
executable wrapper was invented for these check-only sources. The optional Rust diagnostic oracle and required diagnostic
gate retain each current verdict. These are reduced compiler work items, not
extra root-census sites or a real nom module's own tests.

### Own-test Rust oracle and measurements

[Baseline evidence](real-programs-rust.json) pins toolchains, locks, profiles,
available exact command lines, phase statuses, measurements and raw-output hashes.
nom uses cargo test -p nom; DOM uses -p dom_query; Sōzu uses --workspace.
No upstream source, tests or default features were edited. nom's workspace
benchmark packages are outside the selected-package oracle. nom had no tracked
lock: its once-resolved [lock file](../tests/fixtures/real_programs_nom.Cargo.lock)
is retained for replay. DOM's Wasm-only .cargo/config.toml is preserved and
hash-reviewed; its runner is inactive for these native x86_64 tests.

Each profile uses two Cargo jobs, one codegen unit and one test thread, with
incremental and LTO disabled. These are test-profile opt-level 0 and 3 builds,
with debuginfo=2, debug assertions and overflow checks enabled in both; they are
not the default release profile. Doctest snippets retain Cargo rustdoc defaults
with embed-bitcode=no/codegen-units=1, without opt-level or debuginfo flags; their
dependency libraries use the selected profile. nom and DOM use rustc 1.98.1;
Sōzu retains its original rustc 1.80.0 pin. Protoc 27.3 generated Sōzu's source;
its archive hash is a locally recorded digest, not a publisher signature.

| Specimen / opt level | Initial cargo test --no-run: s / max RSS KiB | Complete test driver: s / max RSS KiB | Own-test outcome |
| --- | ---: | ---: | --- |
| nom / 0 | 9.77 / 559,496 | 15.51 / 167,680 | 582 pass, zero fail/ignore |
| nom / 3 | 22.01 / 674,188 | 15.02 / 170,728 | 582 pass, zero fail/ignore |
| DOM / 0 | 14.39 / 592,084 | 5.26 / 206,948 | 314 pass, zero fail/ignore |
| DOM / 3 | 37.81 / 628,628 | 4.82 / 208,788 | 314 pass, zero fail/ignore |
| Sōzu / 0 | 96.59 / 1,532,260 | 47.66 / 1,623,832 | Initial broad run: 118 pass, one external-network failure |
| Sōzu / 3 | 215.61 / 2,012,400 | 117.71 / 2,205,724 | Initial broad run: 118 pass, one external-network failure |

nom's total is 208 library, 61 integration and 313 documentation tests; DOM's is
40 library, 254 integration and 20 documentation tests. Sōzu passes all 20
end-to-end cases in each initial broad run. Its socket::stats::test_rtt connects
to google.com:80 and fails DNS in the loopback-only namespace, so both broad
runs exit 101. The documentation continuation passes five tests with nine upstream
ignores (opt0: 15.47 s/1,374,888 KiB; opt3: 3.86 s/541,444 KiB).
The exact already-built RTT case then passes with an explicit host-network grant
(opt0: 0.58 s/7,320 KiB; opt3: 0.43 s/5,160 KiB). No Cargo or build script receives
that grant, and source/target views stay read-only there.
Thus **124 active Sōzu tests are successfully covered across separate runs in each
profile**, not in one all-pass suite. Original DNS and resolver-bind setup failures
remain in the evidence.

All build scripts and broad tests use fresh user/mount/PID/network/IPC/UTS
namespaces with loopback, no host home/credentials, read-only toolchains,
registry, system and protoc, private writable source overlays/targets/tmp,
dropped capabilities and no-new-privileges. This contains Rust oracle tooling;
it does not establish a velvalia package authority guarantee.

These are one-shot shared-host measurements. One-minute load before/after
build then test is nom0 7.35→7.15 / 7.15→6.69; nom3 6.69→7.34 / 7.34→6.46;
DOM0 3.69→3.69 / 3.69→3.63; DOM3 3.63→3.62 / 3.62→3.81;
Sōzu0 4.10→7.25 / 6.39→3.64; Sōzu3 4.30→6.53 / 8.22→6.39.
Test-driver time includes Cargo verification, additional compilation and rustdoc
compilation. GNU time reports the maximum RSS of an individual measured process,
not the simultaneous aggregate. No large velvalia execution exists yet
against which to calculate a ratio.

Disposable Rust build outputs (about 4.4 GiB Sōzu, 677 MiB nom and 1.2 GiB DOM)
were removed after replay evidence was retained. Shared sources, notices,
locked archives, toolchains and raw evidence used by this comparison remain once.

## Routes for intentional refusals

These are porting rules for the observed cohort. Actual occurrences appear
above with source sites and overlapping file coverage. They add no new
refusal sites to Levenshtein.

**Unsafe code.** An unsafe block cannot waive admission. Express ownership with
Box, Vec and ordinary records, use checked arithmetic and checked views, and
perform effects through explicitly granted capabilities. Existing OS operations
belong to the sealed runtime contract; ordinary code cannot add an unchecked
intrinsic or a same-address-space FFI call. When an implementation must remain
foreign, place it behind the existing explicit ForeignCommand/process boundary
and validate its returned data. This preserves a port route without treating the
foreign implementation as checked velvalia.

**Raw pointers.** Replace address arithmetic with bounds-checked slices and
temporary shared or exclusive views. Represent persistent graphs with owned
nodes and integer handles into a Vec or map; an ordinary slot-generation field
can reject a stale handle before borrowing its node. Owners remain explicit and
views remain in locals, parameters, results or view aggregates rather than heap
containers. A design that requires stable externally visible machine addresses
must change its data interface or retain that part behind the foreign-process
boundary; integer-to-pointer casts do not provide an escape.

**Macros that execute arbitrary code.** General procedural macro expansion is
not implemented, and a generator is never admitted as part of the checker.
Run generation as an untrusted producer with explicit input and effect grants,
then check its complete ordinary source or IR output through the same admission
path as handwritten code. Existing fixed syntax such as vec!, formatting and
assertions remains available; reusable logic can also be ordinary generic code.
Generation may use semantic queries and checked edit operations, but neither a
macro name nor a generation receipt substitutes for checking the result.

## Exact dependencies and authenticated source

The first dependency-bearing specimen is nom. Its normal memchr requirement
(^2.3) resolved to **memchr 2.8.3**, archive SHA-256
cf8baf1c55e62ffcace7a9f06f4bd9cd3f0c4beb022d3b367256b91b87513d98.
The ordinary-source [package module](../src/programs_package.vva) implements
the least source contract for this edge: exact name, version, origin, revision,
content-tree digest and sorted exact dependency identities. This is not a Cargo
resolver, feature/target selector, transitive package graph or test-dependency
loader. nom's dev dependencies remain part of the Rust oracle's lock.

A versioned canonical manifest lists sorted regular-file paths, lengths and
SHA-256 digests, plus a nonempty subset of licence/notice paths. The tree digest
has its own domain. A separate trusted Expected value pins identity and dependency
identities. The local issuer authenticates the complete canonical manifest with
the existing sealing boundary and a distinct source-package protocol domain.
This proves local issuer integrity, not an upstream publisher's signature or
checked code admission.

The issuer key and trusted pin/issuance catalog are outside source grants and
the untrusted envelope store. The command accepts separate ReadDirectory
capabilities for that catalog and envelope store. Replacing a valid signed
envelope and placing a matching decoy pin beside it must not replace the caller's
trusted expectation. Package names do not grant authority. This deployment
separation is part of the consumer contract.

The checked `tools/programs-package-manifest.sh` CLI selects exact Git or
checksum-pinned gzip/tar inventory. Its host adapter supplies nonblocking regular
file reads, metadata, sanitized Git and exclusive file creation;
checked source decodes gzip/DEFLATE (including CRC32 and ISIZE), validates
tar framing, hashes, notice and pin policy, and rolls back
its first output if the second cannot be created. Keep input and output namespaces
quiescent. The adapter is an ambient Linux host boundary, not a sandbox.

The trusted inventory producer verifies Git HEAD/index/blob bytes or exact
registry archive bytes. It is responsible for complete source inventory and
notice provenance; signing does not prove omitted files were inventoried.
The initial store profile accepts regular files only, rejecting symlinks and
gitlinks even though the observation projector preserves safe internal symlinks.
Direct inventory inputs open without blocking and must be regular files.
A source read opens once, checks type/length/hash against the authenticated
manifest and returns the **same owned bytes** it verified, not a pathname
certificate to be reopened. Reading at most pinned-length+1 bounds logical
input consumption, not the allocator's internal growth factor.

The envelope reader authenticates its fixed header before trusting the payload
length, then reads that authenticated length and one EOF probe. Truncated or
trailing payload data refuses before manifest construction. The final 24 native
controls require normal exit status 1 and exact refusal text; a watchdog or signal
never counts as a refusal. The independent inventory helper has 21 controls, including a FIFO
case whose deliberately blocking mutant fails the watchdog rather than earning
refusal credit.

The real round trip covers Levenshtein's ten original files, memchr's 59 archive
files and nom's 106 tracked files. Reading nom's pinned memchr edge returns
original memchr source bytes. All 175 listed original file lengths/hashes,
tree digests, notices, envelope digests and returned-buffer digests are
independently audited. The [operation and execution receipt](../tests/fixtures/programs_package.operation.json)
records each tested configuration and final source identities. The required gate
runs the 21 independent inventory controls, 80 checked CLI controls, six pure
contract tests on each execution engine,
and 24 native read/issue/substitution controls including catalog isolation.
This is source authentication; none of these large crates thereby becomes an
admitted velvalia program.

The final source-store native phase passed in 1.20 s with peak process RSS
65,388 KiB. The subsequent private-catalog migration, three envelope reissues
and four real-source reads passed in 0.16 s/9,460 KiB. The six trusted metadata
files are fresh 0600, single-link inodes in a 0700 catalog outside source/store
grants; their old store names are removed. All envelopes and returned source
buffers remain byte-identical. These focused measurements use the d095 source
snapshot and 9db producer; they are not timings of the later integrated compiler.
The receipt preserves the original combined-layout limitation and exact inverse
source history, so earlier execution is never relabeled as testing final bytes.

## Concrete authority and compiler handoffs

[Concrete unit policy](../src/programs_unit_policy.vva) consumes the landed
checked/authenticated unit contracts. Its private affine Admission owns the
exact CheckedUnit or an authenticated Interface. Its binding includes the trusted
caller's 32-byte producer identity, unit name, input, exact body, interface and
dependency **interface** identities. Consuming emit/open rechecks its owned
proof and current policy. An interface alone cannot emit a body; warm/native
reopening cannot substitute another interface, body, source base or source table.

The closed computation policy allows sixteen ordinary operations: array_repeat,
assert, box_new, cast, char_from_u32, clone, f64_from_bits, f64_to_bits, replace,
str_as_bytes, str_from_utf8, str_len, vec_len, vec_new, vec_pop and vec_push.
Its only public modification narrows that list; unknown operations refuse.
Concrete compiler effect closures include direct calls, specialized callbacks,
custom/structural Drop and unreachable IR. This consumer refuses file-open,
socket-connect, effectful callback and capability-destructor closures, while
a pure captured callback executes to 42.
The [27 controls](../tools/programs-unit-policy-test.sh) also exercise
cold/warm execution, changed policy, an exact body change with unchanged interface,
dependency/producer changes, correctly re-signed malformed native payloads,
source-base substitution and a synthetic unknown operation. This wrapper is
a required gate step.

This is an **opt-in policy for concrete projected interface export computations
after specialization**. It is not yet authority per Cargo package, all private
bodies, future generic instantiations or later invocation of returned callables.
Dependency bindings are interface identities, not recursive inventories of all
dependency bodies. The caller supplies the cold producer identity; the wrapper
hashes the actual compiler, but the API does not prove executable provenance.
Ordinary compiler CLI routes are unchanged. Enforcement assumes the checked
compiler/signing domain and sealed runtime; it is an operation policy rather
than operating-system process confinement.

Source authentication and this concrete policy are independent foundations.
Connecting them needs compiler-owned package principals: exact package/tree,
configuration and ceiling identity must follow declarations and imported generic
templates into every instance, including consumer-elaborated instances.
Current CheckedUnit bindings label such instances by consumer unit.
Source-unit roots mount as modules, not Cargo crates; crate:: paths can need
counted adaptations. Public interface projection omits unrelated private bodies,
so a package-wide promise needs a complete concrete-body aggregate plus generic
obligations. A pure dependency accepting an effectful host callback must refuse
that instantiation regardless of file/function spelling. Policy must be applied
on cold admission and authenticated reuse/native paths, not merely in a manifest
or historical query.

General declarative, procedural and derive macros and build-time generators remain
untrusted producers with explicit input/effect grants and complete output checked
through normal admission. Only existing fixed built-in syntax is implemented.
A checked expansion establishes admitted behavior of its output, not equivalence
to upstream expansion, hygiene or a passing upstream oracle. Sōzu's generated
protobuf source and selectors' build output make this a measured requirement.

The fourth-note narrow **runtime** Admission and semantic message identities with
generated channel codecs still await compiler contracts. The ordinary concrete
unit-policy Admission here does not implement that runtime contract.
Existing broad-World admission and byte channels are unchanged. A channel can
transfer a File or connected socket, so channel-only cannot mean unable to
perform I/O. Same-address-space threads and unchecked foreign code are not added.

## Integrated proof for this cohort

The required gate includes the three offline source-observation tools, the
original Levenshtein algorithm/oracles, all fifteen reduced diagnostic cases,
authenticated package-source controls and the concrete unit-policy consumer.
The optional Rust witness covers the small original crate and the fifteen exact
Rust-valid reductions; large upstream Rust baselines remain explicit contained
comparison runs.

The independent source-package audit credits 536/538 retained language lines
through 17 operations in five successful transactions. The concrete policy
credits 458/459 lines through 24 Programs operations. Its native Context
adaptation was one coherent checked transaction: four consumer-body operations
covered five API calls, alongside fourteen temporary operations importing exact
published SDK definitions. Both roots checked, with no authority delta. The SDK
was normalized to its pinned upstream bytes, rechecked, and its 27 controls passed
in 7.996 s/251,028 KiB. SDK integration earns zero retained Programs credit.

| Cohort language files | Retained changed lines | Operation-published lines | Successful Programs operations |
| --- | ---: | ---: | ---: |
| Authenticated source packages | 538 | 536 | 17 |
| Concrete unit policy | 459 | 458 | 24 |
| Fifteen reduced foreign diagnostics | 105 | 0 | 0 |
| **Cohort total** | **1,102** | **994 (90.20%)** | **41** |

The three retained scaffold lines and all 105 diagnostic lines are uncredited.
Another 19 embedded language-fixture lines in the policy shell wrapper are
separately uncredited. Failed transactions receive no credit. The policy API
adaptation changed nine added/five removed lines before this first cohort commit;
those intermediate changes are not counted twice as retained commit lines.
Including the published first route gives 1,407/1,543 changed language lines
(91.19%) and 62 successful Programs operations. The fourteen temporary SDK
operations remain separate, with no retained SDK delta after upstream integration.

The final four-worker integrated gate passes on source 20412b9a49a726e48273b0a07943bb77d1117058
with fixed-point producer eb08fbaa3532b3255f2f8d5ff12a5052db1ec449b55f7c99c4251ce231dc938f
(34,576,115 bytes). It takes 754.213 s at load
7.72→8.50 and peak individual-process RSS 1,296,976 KiB.
The gate reruns 5,485 case requests and reuses 0
authenticated exact cases; all host suites pass, and 128 IR mutants report zero
findings. The required package suite executes its
six pure tests on each engine, fourteen inventory controls and twenty-four native
I/O/substitution controls; all twenty-seven concrete policy controls pass.
The native-v2 object format needs no Programs source adaptation: the consumer
uses the published namespace/key/encoding APIs and checks exact EOF.

The [compact integrated proof](../tests/fixtures/real_programs_cohort.gate.json)
retains actual source/seed/producer identities, suite results, timing scope and
the twelve-observation repeat. It separately retains the successful 824.679 s
gate on 8ddb/2a761133 before the compiler integration, with 5,485 fresh requests,
128 mutants and peak process RSS 1,305,308 KiB. Earlier focused measurements stay
attached to their actual source and producer; they are not relabeled as this run.
These shared-host measurements do not establish a performance comparison between
the two compiler checkpoints.

Completed cohort build/store/query outputs and the private temporary query key
are removed after this proof and reconstructable operation history are retained.
Shared original sources, notices, locked archives, the authenticated source store,
private issuer and trusted catalog remain once. The published commit is also
checked by the independent gate and Rust-witness jobs of the
[check workflow](../.github/workflows/check.yml); GitHub retains those run results.

#### Qualified fragment and alternate-entry integrity

The assigned complete-owner compiler still marked a unit-returning function as
an independently checked item in this refused source:

```rust
const X: () = { unsafe fn denied() {} };
fn probe() -> i64 { 42 }
```

Whole-source compilation and execution already refused. The incorrect fact came
from statement recovery retaining only the unsafe prefix: the suffix had no
enclosing function and its unit signature needed no poisoned type-name lookup.
The scalar-result twin concealed the defect behind lookup poison. Authored
statement recovery now completes the qualifier's owner across the declaration,
including malformed-signature/static recovery when no declaration AST survives.
The exact unqualified constant-initializer twin remains admitted, and adjacent
siblings retain their original identities and eligibility. No accepted grammar
or synchronization boundary changes.

Generated fragments retain their provenance guard. Item, statement and
expression/block parse failures restore the complete invocation checkpoint.
Controls compare the complete restored Program, preserve successful outer
syntax, and check restoration of existing captures and ancestor origin writes
after an inner failure. Transparent tokens, opaque block/expression probes,
failed matcher arms, attributes, malformed boundaries and adjacent siblings are
covered. Expression-only checked edits retain the first parser cause and leave
source bytes unchanged in both dry-run and apply modes.

The paired census compares the assigned parent against the byte-identical
fixed-point compiler with all source, library and selected-provider inputs
unchanged. Every raw item report and ordinary diagnostic stream is byte-identical.
All **54 complete checked objects**, **7,140 ordered identities** and **5,550
tombstones** are preserved. **No first causes move, no row becomes newly
checked, and no reason or dependency changes.** The table applies separately to
debug off and on.

| Root | Before checked / blocked / rejected | After checked / blocked / rejected | Changed causes |
| --- | --- | --- | ---: |
| Sōzu bin | 9 / 622 / 0 | 9 / 622 / 0 | 0 |
| Sōzu lib | 10 / 1236 / 0 | 10 / 1236 / 0 | 0 |
| nom | 8 / 652 / 0 | 8 / 652 / 0 | 0 |
| DOM with selected generated providers | 0 / 685 / 0 | 0 / 685 / 0 | 0 |
| selectors | 0 / 348 / 0 | 0 / 348 / 0 | 0 |

The focused suite checks 40 exact CLI inventories, 40 accepted source/IR values
and 240 execution/publication/edit refusals across both configurations. It
contains 120 internal rollback, owner, cause and expression controls per engine;
the call-edit suite adds 28 exact-cause dry-run/apply refusals and accepted closure
twins. The optional Rust comparison separates 20 accepted values, 28 shared
qualified/syntax refusals and 52 Rust-valid declaration boundaries. Ordinary
local-function lowering remains an existing boundary; syntax-only acceptance is
not counted as execution. The exact constant-initializer and item-function twins,
ordinary statement bindings, blocks and discarded-capture fallback remain
admitted with unchanged baseline IR.

The next bounded slice is the separate compositional declaration/coherence
footprint for the print-containing match at tree_builder/mod.vva:300, preserving
the print! capability refusal at 301:30. Its 376 first-cause rows per debug mode
remain an observed population, not a prediction of new admission. It must cover
every branch and nested block while retaining uncertainty for opaque producers,
malformed delimiters and unproved attributes. No footprint code changes here.

Commands, exact input inventories, raw reports and comparison results are in the private
evidence store under `velvalia-fragment-integrity-pro/`.
The report records final verification and the commit;
`final/comparison/summary.json` and `differences.json` retain the complete paired
accounting. Lead owns the full integration gate.

#### Compositional match declaration footprints

The next recovery slice proves only the declaration/coherence footprint of
complete refused authored matches. It retains all accepted syntax and semantic
rules. After enclosing blocks and parameters are complete, a transactional probe
uses the ordinary parser and visits every arm, guard, scrutinee and nested block.
Known parser-owned output/panic intrinsics contribute the footprints of every
argument. Pattern macros cannot introduce surrounding declarations; their opaque
binders do not establish local value names. A complete token veto covers
attributes, qualifiers and declarations that syntax probing might otherwise
skip. Opaque expression/statement macros, unproved nonlocal value paths, malformed
syntax and uncertain lexical contexts keep their prior conservative footprint.

The measured provider changes are exactly these two complete records in each
configuration; only their namespace/coherence flags become false:

| Refused match | Exact bytes | Owner scope/block | Retained primary cause |
| --- | --- | --- | --- |
| tree_builder/mod.vva:300:13 | [10327, 10453) | 34 / 818 | E_CAPABILITY print! at 301:30 |
| tree_builder/mod.vva:308:13 | [10600, 10979) | 34 / 819 | E_CAPABILITY print! at 309:41 |

The second proof includes the later arm's let binding and nested match at line
312. Every record retains its original path, extent, declared names, owner and
cause. Existing direct print/println refusals retain their complete bytes. The
containing functions remain blocked by unconditional authored overlap.

The paired census uses the same pinned roots, source mounts, explicit provider
and dependency choices, generated files, selected environment values and library
bytes. All ten commands still refuse with exit 1 and empty stdout. The complete
ordinary diagnostic streams are unchanged. Before and after counts are identical:

| Root | Configuration | Checked / blocked / rejected | Ordered rows |
| --- | --- | --- | ---: |
| Sōzu bin | off and on, each | 9 / 622 / 0 | 631 |
| Sōzu lib | off and on, each | 10 / 1236 / 0 | 1246 |
| nom | off and on, each | 8 / 652 / 0 | 660 |
| DOM | off and on, each | 0 / 685 / 0 | 685 |
| selectors | off and on, each | 0 / 348 / 0 | 348 |

All 54 previously checked complete objects, all 7,140 ordered identities and all
5,550 tombstone identities are preserved. In each DOM configuration, 376 first
causes advance from print! at 301:30 to the existing unsupported-static refusal
at tree_builder/data.vva:15:1. No row becomes newly checked; the new footprint
facts remove the match blocker but do not prove the later static owner harmless.
The existing unsafe-member and Ref capability populations remain separate.

The focused controls distinguish seven proved-empty matches from 22 conservative
cases using exact authored identities, owner coordinates, whole extents and
original causes in both configurations. Nested implementations, statics, types,
traits, unsafe declarations, attribute-skipped content, opaque expression and
statement producers, malformed delimiters, unresolved paths and cross-arm local
names remain conservative. Disposable internal probes compare complete prior
Program/parser state and show that restoring the conservative flags reblocks the
otherwise newly checked sibling method. Execution, IR/native publication and
actual checked-edit commands retain the original capability refusal. Slow
compiler-in-interpreter replay and Rust context witnesses run in witness/check.sh;
the serialized native gate adds only the bounded native suite.

This checkpoint exposed the five immutable borrowed-string-array statics in
html5ever tree_builder/data.vva. The following slice measures their empty
coherence footprint while retaining static refusals.

Raw input inventories, exact commands, paired outputs, full changed rows and
verification logs are in the private
evidence store under `velvalia-match-footprint-pro/`.
Lead owns tools/check.sh at integration; this slice does not run that full gate.

#### Literal string table declaration footprints

All five pinned html5ever tables have the complete authored form
`static NAME: &[&str] = &[string literals];`. The compiler now proves that this
syntax introduces no competing implementation. Each exact declared name remains
namespace poison, every original refusal and owner extent remains, and no static
initializer is checked or executed. Only the coherence flag becomes false.

| Table | Source lines | Exact bytes | String literals |
| --- | --- | --- | ---: |
| QUIRKY_PUBLIC_PREFIXES | 15–70 | [640, 3092) | 54 |
| QUIRKY_PUBLIC_MATCHES | 72–76 | [3094, 3237) | 3 |
| QUIRKY_SYSTEM_MATCHES | 78–79 | [3239, 3347) | 1 |
| LIMITED_QUIRKY_PUBLIC_PREFIXES | 81–84 | [3349, 3487) | 2 |
| HTML4_PUBLIC_PREFIXES | 86–89 | [3489, 3618) | 2 |

Every table belongs to module scope 36 in
`providers/html5ever-0.39.0/src/tree_builder/data.vva`. The proof is a pure
inspection of actual token kinds and complete delimiters. Strings containing
keywords, punctuation or declaration text remain data. Visibility, qualifiers,
attributes, attached outer documentation, opaque fragments, all other type/value
shapes and malformed extents remain conservative. An immediately preceding
unclosed refused prefix prevents certifying a split declaration suffix. Member
recovery keeps its existing coherence override; a block-local table retains
lexical namespace poison and full containing-function refusal.

This slice chose the explicitly bounded recovery proof after inspecting genuine
static support. IR `from static` is an origin contract; the existing `text`
operation stores only UTF-8 text or byte arrays. Stable scalar cells and arrays of
string/slice descriptors need typed module data, declaration identity, independent
checker/interpreter rules and native data relocations. Expanding a static as a
constant would not supply those semantics. Even the equivalent borrowed-string
array constant currently reaches the owned-array reference-storage refusal.

The paired census retains every original ordinary diagnostic byte, all 54
previously checked complete objects, all 7,140 ordered identities and all 5,550
tombstone identities. Exactly ten tombstones change: five coherence flags per DOM
configuration. Namespace flags, names, causes, owners and extents are identical;
the other 5,540 complete tombstones are unchanged. Counts remain:

| Root | Configuration | Checked / blocked / rejected | Ordered rows |
| --- | --- | --- | ---: |
| Sōzu bin | off and on, each | 9 / 622 / 0 | 631 |
| Sōzu lib | off and on, each | 10 / 1236 / 0 | 1246 |
| nom | off and on, each | 8 / 652 / 0 | 660 |
| DOM | off and on, each | 0 / 685 / 0 | 685 |
| selectors | off and on, each | 0 / 348 / 0 | 348 |

In each DOM mode, 376 first causes move from the static refusal at data.vva:15:1
to the existing unsafe refusal at tokenizer/mod.vva:766:38. The latter is
`unsafe { self.data_state_simd_fast_path(&mut front_buffer) }`. All 752 changed
rows differ only in their first cause; status, reason and dependencies are
unchanged. No row becomes newly checked, so the exhaustive new-admission list is
empty. The five new footprint facts remove earlier implementation poison but do
not discharge the later unsafe owner. Static support and unsafe support are not
inferred from this census movement.

The focused suite verifies exact inventories and all five original tables,
retained named dependencies, admitted unrelated sibling methods, malformed and
excluded shapes, and native/interpreter execution, IR/native publication and
checked-edit refusal. Existing scalar/text constants supply admitted source/IR
value controls; Rust separately evaluates the literal table cases and records
intentional static/storage boundaries. Private token-kind and recovery mutants
exercise the proof independently. The native stage has a 300-second watchdog;
compiler-in-interpreter replay and the Rust matrix are witness-only.

Raw inputs, full paired outputs, independent census audit, exact first-cause
transitions and focused verification results are retained in the private
evidence store under `velvalia-literal-statics-pro/`.
Real immutable static storage is a separate candidate for the 2026-12-01 language
council; this slice does not start that implementation.

#### Unsafe block declaration footprints

The tokenizer blocker is the complete statement
`let result = unsafe { self.data_state_simd_fast_path(&mut front_buffer) };`
at `providers/html5ever-0.39.0/src/tokenizer/mod.vva:766:38`. Its recovery extent
is [29032, 29106), scope 33/block 1444, inside the original `Tokenizer::step`
item [27335, 67917). The existing extent already contains the complete statement.
Its wildcard coherence fact, rather than an incomplete owner, prevents unrelated
methods from checking independently.

The SIMD path requires runtime feature-detection macros, unsafe target-feature
methods, raw pointer/vector loads and unchecked tendril operations. The selected
x86-64 architecture is genuine source configuration; choosing a false architecture
would not establish any checked safety fact. The apparent safe fallback calls
`BufferQueue::pop_except_from`, which itself contains an unsafe tendril block.
No provider source, configuration fact or unsafe execution rule is changed.

The language-level change proves only absence of declarations in complete
authored unsafe blocks and simple unsafe let initializers. An exhaustive token
guard rejects declarations, attributes, macro bangs, nested unsupported qualifiers
and opaque captures before the ordinary block parser checks syntax transactionally.
Namespace poison is retained, so ordinary value paths and calls need no new
resolver. The complete parser and prior provenance state are restored. All exact
causes, owner spans, names and unconditional overlap checks survive; no unsafe
source is admitted, executed, emitted as IR or published by a checked edit.

The paired five-root/two-configuration census preserves all 54 checked complete
objects, all 7,140 ordered identities and every ordinary diagnostic byte. All
ten complete roots still refuse. Counts remain:

| Root | Configuration | Checked / blocked / rejected | Ordered rows | Changed first causes | Changed coherence flags |
| --- | --- | --- | ---: | ---: | ---: |
| Sōzu bin | off and on, each | 9 / 622 / 0 | 631 | 47 | 27 |
| Sōzu lib | off and on, each | 10 / 1236 / 0 | 1246 | 55 | 25 |
| nom | off and on, each | 8 / 652 / 0 | 660 | 0 | 0 |
| DOM | off and on, each | 0 / 685 / 0 | 685 | 385 | 2 |
| selectors | off and on, each | 0 / 348 / 0 | 348 | 0 | 0 |

Exactly 108 of 5,550 tombstones change only coherence=true to false. They describe
37 distinct authored statements: 35 Sōzu statements, with shared provider
statements appearing in both Sōzu roots, and two DOM provider statements. The
other 5,442 complete tombstones are identical. No row becomes newly checked;
the exhaustive new-admission list is empty.

The 974 changed rows retain status, ordered identity and dependencies. Of these,
872 change only their first cause; 102 also change their explanatory reason from
an implementation member-boundary refusal to a remaining global coherence
refusal. The original unsafe-containing functions retain their direct overlap
cause. Per configuration, first causes move as follows:

| Root | Previous cause | Subsequent cause | Rows |
| --- | --- | --- | ---: |
| DOM | tokenizer/mod:766:38 unsafe | tokenizer/mod:1947:5 unsafe impl member | 376 |
| DOM | buffer_queue:145:21 unsafe | tokenizer/mod:1947:5 unsafe impl member | 9 |
| Sōzu bin | command/server:251:13 unsafe | bin/main:27:1 extern | 2 |
| Sōzu lib | lib/pool:181:13 unsafe | lib/lib:391:45 dyn | 10 |
| Both Sōzu roots | scm_socket:53:9 unsafe | scm_socket:77:9 unsafe with an opaque macro | 2 each |
| Both Sōzu roots | scm_socket:249:13 unsafe | root extern or dyn above | 3 each |
| Both Sōzu roots | channel:132:9 unsafe | channel:321:42 Instant::now capability | 18 each |
| Both Sōzu roots | buffer/growable:99:13 unsafe | root extern or dyn above | 12 each |
| Both Sōzu roots | buffer/fixed:106:13 unsafe | buffer/fixed:50:9 opaque unimplemented! | 10 each |

The new normal-gate stage takes 105.40 seconds and checks 38 exact inventories,
228 native/interpreter execution, IR/native publication and checked-edit refusals,
16 existing-safe source/IR value routes, six discriminating oracle mutants and
304 internal token/rollback/causal controls. It has a 300-second watchdog.
Compiler-in-interpreter replay and the Rust matrix run only in the optional
witness. The existing unsafe-shadowing fixture now also checks retained lexical
namespace poison and the narrowed coherence flag. Existing qualified unsafe
members, generated fragments, nested unsafe declarations and static initializers
retain their refusal contracts.

The next measured DOM frontier is the complete unsafe method declaration
`data_state_simd_fast_path` at 1947:5, retained with attributes/documentation,
body and implementation owner. A subsequent slice should measure exact member
identity and implementation dependencies before considering narrower recovery;
the raw-pointer cast at 2031:56 and opaque logging/feature-detection macros remain
independent blockers. No unchecked SIMD support follows from this result.

Raw source inventories, all paired outputs, exact changed rows and source ranges,
independent raw-output audit and verification logs are retained in the private
evidence store under `velvalia-unsafe-block-pro/`.

#### DOM blocker inventory and first default-body admissions

The previous unsafe-block slice changed 385 DOM first causes per mode without
checking a DOM row. The next measurement joins those exact 385 identities, rather
than filtering all 526 rows currently reporting tokenizer/mod:1947:5. A private
non-authorizing traversal inventories all 685 parsed DOM functions and all 366
tombstones in both configurations. It follows every retained candidate function
edge, visits expression/type/pattern and nominal declaration inputs, and records
open dependencies instead of calling the ordinary checker or authorizing code.

The 385 roots reach 402 distinct user functions, including 17 other catalog rows.
Of those 402, 395 contain 5,021 explicitly unproved edge occurrences. These include
trait-sibling candidates and unresolved methods, macros, generic contracts and
library bodies. This is a lower bound on known obligations, not a claim to know
the contents of opaque future expansions. Both raw mode inventories are identical.

Every requested row encounters all 21 of these unscoped coherence barriers:

| Simultaneous class | Refusals | Requested rows per mode |
| --- | ---: | ---: |
| Retained unsafe implementation members, including the target-feature helper | 2 | 385 |
| Raw-pointer cast inside the SIMD helper | 1 | 385 |
| Composite immutable and function-local static declarations | 5 | 385 |
| Opaque logging macro invocations | 12 | 385 |
| Opaque SIMD feature detection | 1 | 385 |

The first two members are tokenizer/mod:1947:5 and 2003:5; the raw cast is at
2031:56. Static shapes include C1_REPLACEMENTS, NAMED_ENTITIES and three
PhfStrSet records. Two further named/scoped coherence tombstones remain distinct.
Removing one class alone admits none of the 385. Further overlapping gates include
nominal/generic signatures on 376 rows, unsupported authored Hash derives on 333,
receiver field/destructor closure on 319, method selection on 317, and unresolved
nominal declarations on 345. These counts overlap and must not be summed.
Complete-context placeholder causes are excluded from factual capability counts.

The shortest measured admission comes from two rows outside those 385. The compiler
now proves the ordinary body of an authored trait default whose receiver is an
unused borrowed Self. The owner has no parameters, supertraits, where predicates
or constants, and its associated types have no bounds, defaults or generic
parameters. Exact member extents, owner/name identity, configuration and all
associated contracts are retained. Whole-owner recovery, macro provenance,
ambiguous members, receiver use and associated projections remain boundaries.

Replay removes only complete unselected method extents from the original trait
text. Ordinary rigid generic checking and the independent IR checker then prove
the selected body. The subset is not a complete trait declaration fact; omitted
required signatures remain obligations of full trait and implementation checking.
A newly checked default cannot enter another partial call or pattern dependency
closure, including a recursive edge. Failed attempts retain their original
blocked metadata and causes.

The exhaustive new-admission list is:

| Original DOM identity, in each mode | Method fact |
| --- | --- |
| providers/html5ever-0.39.0/src/tokenizer/interface.vva@131:5 | TokenSink::end has an empty body under its original borrowed Self contract |
| providers/html5ever-0.39.0/src/tokenizer/interface.vva@138:5 | TokenSink::adjusted_current_node_present_but_not_in_html_namespace returns false without reading Self |

The exact source declarations and provider inputs are unchanged. Each row checks
in debug off and on: two distinct functions, four new observations. The paired
census preserves every ordered identity, all 5,550 complete tombstones, all 54
previously checked complete objects, all remaining blocked objects and every
ordinary diagnostic byte. The exact 385 requested objects are unchanged.

| Root | Per-mode checked before / after | Per-mode blocked after | Ordered rows per mode |
| --- | ---: | ---: | ---: |
| Sōzu bin | 9 / 9 | 622 | 631 |
| Sōzu lib | 10 / 10 | 1236 | 1246 |
| nom | 8 / 8 | 652 | 660 |
| DOM | 0 / 2 | 683 | 685 |
| selectors | 0 / 0 | 348 | 348 |
| Both configurations combined | 54 / 58 | 7082 | 7140 |

All ten root invocations still refuse with empty stdout. Partial facts do not
publish IR or executables, execute a refused source, or enable checked edits.
The test suite keeps those boundaries and restores exact blocked records for
every failed new profile. Value witnesses use ordinary explicit trait selection
to exercise inherited defaults; this slice does not change method dispatch.

The measured alternatives explain why no global refusal was weakened. Exact
NodeId and SmallCharSet excerpts still refuse ordinary Hash derive; private
Hash-removed controls run but do not admit original rows. ElementFlags::default
passes ordinary checking in isolation but needs nominal derived-return replay,
attribute evidence and the applicable implementation closure. The free
normalized_char_count helper needs iterator and method dependency closure;
lower_ascii_letter needs Option constructors and generic derive/destructor
obligations; contains_class also lacks split_ascii_whitespace. TreeSink defaults
retain associated bounds and a GAT beyond this first trait certificate.

The next slice should name an original admission target and close all its actual
dependencies. Expanding the declaration/implementation proof alone can report
progress but currently guarantees zero admissions among the 385. Shared interior
mutation, tendril, ordinary provider paths and SIMD safety remain separate
semantic decisions; no false target configuration or provider rewrite substitutes
for their proofs.

#### Ordinary selected-provider paths in refused roots

The preceding DOM checkpoint checks two trait-default bodies per configuration,
with 58 checked observations across all ten reports. Its 277 DOM diagnostic
records include 219 non-`E_BLOCKED` records. The 160 import/provider records are
not 160 independent language defects:

| Root cause | Records per DOM mode | Result of ordinary provider mapping |
| --- | ---: | --- |
| Selected-provider ordinary paths explicitly refused | 35 | All blanket guards removed; two refused static declarations become exact unresolved imports |
| Re-export fallout from those provider guards | 46 | All removed through existing imports and globs |
| Unselected external dependencies | 58 | Unchanged: tendril 26, selectors 15, log eight, cssparser five, and four other single imports |
| Unavailable ordinary standard-library declarations | 15 | Unchanged: Cow/Borrowed 11; IntoIter, Deref, VecDeque and Rev one each |
| Unavailable SIMD imports | 6 | Unchanged |

The general mechanism is ordinary traversal into already mounted selected crate
roots. The defining input graph supplies each caller's external aliases; existing
module, type/value, visibility and import rules supply the declarations. In the
DOM stack, html5ever's `pub use markup5ever::*` and markup5ever's web-atoms exports
now participate in that traversal. No provider source or partial-check certificate
changes. The two still-refused names are `web_atoms::C1_REPLACEMENTS` and
`web_atoms::NAMED_ENTITIES`, not fabricated immutable values.

| Root | Mode | Ordinary diagnostic records before → after | Checked rows before → after | Ordered rows |
| --- | --- | ---: | ---: | ---: |
| Sōzu bin | off | 830 → 921 | 9 → 9 | 631 |
| Sōzu bin | on | 832 → 923 | 9 → 9 | 631 |
| Sōzu lib | off/on | 1,158 → 1,218 | 10 → 10 | 1,246 |
| nom | off/on | 45 → 45 | 8 → 8 | 660 |
| DOM | off/on | 277 → 198 | 2 → 2 | 685 |
| selectors | off | 117 → 117 | 0 → 0 | 348 |
| selectors | on | 119 → 119 | 0 → 0 | 348 |

All 58 prior complete checked objects and 7,140 ordered identities are preserved.
There are no newly checked rows. DOM retains all 685 item statuses per mode;
681 complete objects are unchanged and four blocked objects carry a different
retained refusal cause, with unchanged reasons and dependency lists. Its tombstones fall from 366 to 338. All non-import diagnostic
records retain their exact bytes, including unsafe, shared-interior-mutation,
ambient-I/O and opaque-producer refusals. nom and selectors retain their complete
catalogs and ordinary diagnostics. The full roots still return failure without
executing or publishing an image.

Sōzu's larger diagnostic counts expose declaration-level detail: bin replaces 12
blanket guards with 103 unresolved leaf imports; lib removes 18 blanket guards
and 15 downstream imports while exposing 93 unresolved leaves. Most newly named
members lie behind refused/generated command-provider declarations and the
missing generated protocol module. These are emitted records, not unique missing
features; different leaves of one grouped use have distinct messages where the
old blanket guard had one identical record.

Compiler lesson: imports are hoisted, so external fallback must wait for a strong
ordinary alias even when that alias appears later in source order. An initial
candidate accepted an external-only name left behind by an earlier glob and
falsely rejected its explicit-import twin. The baseline and Rust controls exposed
both errors. The source-level shadow probe now only defers selection; the ordinary
resolver remains the binding authority. Both import orders, block scopes and
absolute-path twins are covered. Private extern visibility, macro/value twins,
generic/local shadows and the existing weak-binding boundary remain distinct.

The focused native source/IR suite is part of `tools/check.sh` with a five-minute
watchdog; its full interpreter and Rust matrix is in `witness/check.sh`. Exact
partial-report controls retain a checked independent function while refusing a
provider-dependent replay and a poisoned local alias. Refused source cannot
publish IR or an executable, or execute even an independent requested entry. A
promoted blocked row and a swapped report fail the independent catalog verifier.

The native suite passes 55 cases / 186 source-IR routes in 127.069 seconds.
The full matrix passes 372 native/interpreter routes, 152 Rust values, 52 shared
Rust refusals and 16 separately classified boundary values in 211.208 seconds.
All 20 focused handoff suites pass in 950.573 seconds with two workers; the
current-source bootstrap reaches two byte-identical generations, and the census
compiler is identical to generation two. The full integration gate remains with
the lead.

The next unchanged-source work should measure explicit dependency selections and
ordinary library requirements before extending partial certificates. Missing
inputs, borrowed library contracts, inert composite data and intentional effect
refusals remain separate mechanisms; no whole-root admission forecast follows
from this import reduction.

#### Ordinary Cow and collection paths

The ordinary source library supplies Cow/ToOwned/Borrow, Deref, the owning
IntoIter path, Rev and VecDeque. Cow materializes a borrowed referent for to_mut
or into_owned, preserves borrowed clones, and cleans up owned payloads through
ordinary enum destruction. Its direct borrowed constructor carries the existing
input/result loan; owned String/Vec conversions use From. The lifetime-bearing
borrowed From trait boundary and heap-container view boundary remain explicit.
[Contracts and limits](language.md#copy-on-write-and-double-ended-collections)
include shared dereferencing, reverse enumeration, wraparound and cleanup order.

The unchanged ten-root census removes only missing-library import records:

| Root | Off: records before → after | On: records before → after | Checked per mode | Rows per mode |
| --- | ---: | ---: | ---: | ---: |
| Sōzu bin | 921 → 921 | 923 → 923 | 9 | 631 |
| Sōzu lib | 1,218 → 1,213 | 1,218 → 1,213 | 10 | 1,246 |
| nom | 45 → 45 | 45 → 45 | 8 | 660 |
| DOM | 198 → 183 | 198 → 183 | 2 | 685 |
| selectors | 117 → 115 | 119 → 117 | 0 | 348 |

There are 44 fewer records overall (5,002 → 4,958), no added records, and every
non-import diagnostic is unchanged. DOM loses all 15 targeted import records in
each configuration; Sōzu lib loses five and selectors two. All roots still
refuse. All 58 previously checked complete objects remain exact. No new row is
checked, so the list of newly admitted rows and admitting facts is empty.

All 7,140 authored anchors, row order and other object fields are unchanged.
The raw numeric IDs have one recorded shift: 93 macro-generated nom rows at
shared anchors in each configuration use a global function index as their #item suffix,
and the 82 added library functions move all 186 suffixes by exactly 82.
Consequently, 6,954 complete row objects are exact, and 186 differ only in that
ID. Each root/mode has a mechanical old/new mapping: delta zero outside nom and
uniform +82 for nom's IDs at shared anchors. All 58 checked full objects remain exact.
The new raw lists are the baseline; the original exact-ID verifier and its
mismatch are retained, without compatibility offsets or hidden normalization.
Compiler owns the follow-up: use root-local item ordinals or source identities so
library growth cannot change generated-definition IDs.

The required Cow/collection suite passes 48 cases in both configurations,
74 IR exports, 148 native/interpreter IR executions and 22 exact misuse refusals
in 103.229 seconds. Its optional Rust matrix agrees on 148 values/output cases
and 44 verdicts at optimization levels zero/three in both configurations. The
bounds suite passes 37 cases per mode and 36 exact refusals in 45.54 seconds;
independent Rust controls cover 38 values and 18 refusal/boundary verdicts.
Eight previously accepted associated-call forms and 26 value routes remain;
known typed-owned inputs can select the applicable From constructor while
compatible, unknown and rigid inputs retain inherent priority.

Selected inherited associated equations now require independent proof of every
chosen implementation prerequisite, including implicit Sized, explicit bounds,
where clauses and associated equalities. Parent-trait membership alone is not
that proof. Existing implementation-result lifetime extensions retain their real
input/receiver loans, and an escaping inherited result still refuses. Primitive
str remains distinct from a user type with the same spelling. No IR, checker,
backend, provider input or partial-certificate authority changes.

Stored-seed bootstrap reaches the byte-identical current fixed point in
281.91 seconds, including the existing handoff input-mutation controls. The seed
checks compiler source with its embedded library; the compiler shares the one
canonical SHA source through a declared file link, then current generations use
and check the current library. Only that exact source link is admitted by the
input manifest. Its spelling and read bytes are bound; 21 private controls cover
retargeting, external/directory/tool aliases, newline impersonation and exact
restoration. The required four-worker handoff passes all 19 suites in
660.427 seconds. Its exact generated-owner catalog was refreshed for the same
82 added function slots (IDs 1133/1134); the full catalog comparison remains
strict. The full integration gate remains with lead.

#### Deterministic hashing and hash collections

The ordinary source library now provides `std::hash`, `HashMap` and `HashSet`.
Owned entry slots and bucket-chain indices use existing storage and loans.
The specified order is first insertion among present keys: replacement keeps the
stored key and position, removal followed by reinsertion appends, and stable
compaction preserves order. Set union visits the left set followed by right-only
keys; intersection and difference follow the left set. Default hashing uses
FNV-1a followed by a fixed fmix64 avalanche, with no entropy. The small-bucket
control spreads 32 aligned integer keys across all eight buckets; the unfinalized
FNV state put those keys in one bucket. [Contracts and boundaries](language.md#deterministic-hashing-and-hash-collections)
cover borrowed lookup, entry ownership, iteration, collection traits and hashing.

The paired census uses the accepted Cow baseline and the same ten commands,
provider selections, configuration values and exact source bytes:

| Root | Off: records before → after | On: records before → after | Checked per mode | Rows per mode |
| --- | ---: | ---: | ---: | ---: |
| Sōzu bin | 921 → 911 | 923 → 913 | 9 | 631 |
| Sōzu lib | 1,213 → 1,198 | 1,213 → 1,198 | 10 | 1,246 |
| nom | 45 → 45 | 45 → 45 | 8 | 660 |
| DOM | 183 → 183 | 183 → 183 | 2 | 685 |
| selectors | 115 → 111 | 117 → 113 | 0 | 348 |

The total is **4,958 → 4,900: 58 import records removed, none added**.
Per mode, Sōzu bin loses ten HashMap/HashSet/DefaultHasher imports, Sōzu lib
loses fifteen including Entry, and selectors loses four Hash/Hasher imports.
Every ordered non-import diagnostic sequence is byte-identical. DOM retains
its external foldhash and precomputed_hash dependencies. All ten roots still
refuse as whole programs; the checked-row total stays **58**, so the newly
admitted row list and its admitting-fact list are empty.

All **58 checked complete raw objects** and **7,140 ordered source anchors**
are preserved. The 6,954 nonshifted complete objects are byte-identical; the
remaining 186 differ only in their numeric ID. Those are the same 93 generated
nom rows per mode, each shifted by **+210**, independently explained by the
library's named-function count growing from **1,147 to 1,357**. No other field
of any source row changes. The verifier binds raw captures to completed commands,
exit status, hashes and recounted catalogs, requires the entire shifted cohort,
and rejects reordered rows, changed checked objects, inconsistent or missing
shifts, and identity collisions. The existing generated-owner test oracle now
expects IDs 1343/1344; its complete-object comparison remains strict. Root-local
generated IDs remain a compiler follow-up.

Tombstone totals change **5,475 → 5,471**. Sōzu bin removes ten per mode,
Sōzu lib fourteen per mode, and selectors-on two. Selectors-off adds 46 library
dependent-import bindings: 24 in lib, ten each in hash_map and hash_set, and two
prelude imports. All retain the existing `parser.vva:413:53` unsupported `*`
cause. Existing library bindings have recorded position/scope relocations;
45 Sōzu-lib and three DOM block-owned tombstones per mode also have an observed
+274 block-ordinal shift. Raw changes are retained and source-object comparison
is unchanged. The fresh baseline differs from the earlier accepted capture only
in 187 selectors-off tombstone library-directory spellings; normalization is
limited to that declared path prefix when validating the baseline itself.

Shared Index syntax calls the canonical ordinary source helper, evaluates and
borrows the receiver before the key, and retains the map's loan in its result.
Existing sequence indices keep their usize context. An unresolved sequence
default is recorded and refuses an eventual nominal receiver unless the source
supplies a receiver/key annotation, preventing an observed dual-Index selection
mismatch with Rust. Explicitly typed and known nominal cases agree with Rust;
previous clone, equality, reference-method and primitive behavior remains.
No IR, checker, interpreter, backend or partial-certificate authority changes.

Mutable traversal uses lending cursors and callbacks. Escaping mutable Iterator
items and mutable-map for loops remain separate work. The later
[Hash derive checkpoint](#ordinary-hash-derives) adds ordinary derivation.
The pinned source contains **five confirmed HashMap mutable loops**, all original Sōzu
source: two values_mut loops and three iter_mut loops in three already-blocked
owners. There are **eight directly derived key types** (four standard collection
keys and four external FxHashMap keys), plus two derived field dependencies:
ten distinct key-related declarations, seven original-root and three provider.
The broader selected non-test source has 40 Hash derives. These demand counts
make no prediction about whole-row admissions; their exact sites and unresolved
receiver classifications are retained in the crew report.

The focused suite passes **50 cases in both configurations**, 76 serialized-IR
exports, 144 native/interpreter IR value executions, eight located IR traps and
24 exact misuse refusals. Its optional Rust opt0/opt3 matrix passes four suites,
each with 31 values/output cases and 12 verdicts. The entire matrix, including
the required native subset, takes **115.426 seconds**, below the 300-second
required-suite watchdog. Rust remains optional in witness/check.sh. Stored-seed
bootstrap reaches the byte-identical current fixed point in **200.79 seconds**
with two consecutive current-emitter generations identical.
Full conformance in the standard debug-enabled configuration passes 2,588 cases /
5,174 route checks with two pending in **345.414 seconds**. The required four-worker
handoff passes all **19 suites in 563.196 seconds**. Lead owns the full integration gate.

## Stable diagnostic census identities

Diagnostic IDs for generated methods and definitions at shared anchors now use the
[source-anchor rule](language.md#item-diagnostics-after-a-source-refusal):
`path@line:column`, with a zero-based `#item=N` only among retained functions
at that exact anchor. Generated siblings follow expansion order. Bodyless
functions count even though they have no report row. Library loads have their
own ordinal space, including when a root mounts the same source path. All
non-library mounts share one space so duplicate anchors remain distinct.
Only the report's item IDs and dependency references use this spelling;
checking, recovery, refusal ownership and internal arena indices are unchanged.

The ten unchanged-input commands from the deterministic-hash-collections
checkpoint preserve **all 7,140 ordered rows, all 58 complete checked objects,
all 4,900 ordinary diagnostic records and all 5,471 tombstones**. The mechanical
mapping retains every old/new pair, including unchanged pairs, and is bijective
within each root/mode report. **250 ID literals change; all other catalog bytes
remain exact.** No new row is admitted and every whole root still refuses.

| Root | Rows per mode | Checked per mode | Changed IDs per mode |
| --- | ---: | ---: | ---: |
| Sōzu bin | 631 | 9 | 10 |
| Sōzu lib | 1,246 | 10 | 16 |
| nom | 660 | 8 | 93 |
| DOM | 685 | 2 | 4 |
| selectors | 348 | 0 | 2 |

Appending one unused library function in a scratch copy, then removing it,
preserves **every item and dependency ID in all ten reports**. Complete source
row bytes and ordinary diagnostics also remain exact. The existing `block` and
`owner.block` fields in 45 Sōzu-lib and three DOM tombstones per mode advance
by one during growth: 96 tombstones in total, with all other fields unchanged.
Restoration reproduces the complete catalogs byte for byte. Scope/block fields,
positional provider names and synthetic names in other diagnostic messages
remain outside the item-ID guarantee. Changing siblings at the same anchor,
adding another mount of that anchor, or moving its source position can change
its local IDs; unrelated anchors cannot.

The refreshed baseline and complete raw captures, inputs, commands, mappings and
verifiers are retained in the private crew report
`reports/velvalia-census-identity/census/accepted-after`. Its input/source copies
and compiler are hash-verified before making the baseline read-only. Six verifier
mutants reject reordered rows, changed non-ID bytes, collisions, changed ordinary
diagnostics, a wrong report envelope and an unmapped catalog field.

The new required `tools/census-identity-test.sh` suite passes **24 inventories in
6.85 seconds** across both debug configurations. Its independent expected IDs
cover two roots, unrelated functions in the same source file, library growth and
restoration, macro/derive siblings, a bodyless predecessor, repeated mounts,
distinct provider bindings, cross-file dependencies and shared user/library
paths. The prior compiler builds the oracle and fails both global-ID and
namespace-collision controls. Two corrupted-ID controls also refuse.
Stored-seed bootstrap reaches a byte-identical fixed point in **233.40 seconds**.
The required four-worker handoff, including the alternate baseline producer,
passes **all 20 suites in 685.967 seconds**. The full gate belongs to lead.

## Ordinary Hash derives

[Hash derivation](language.md#deterministic-hashing-and-hash-collections) now
produces an ordinary implementation with canonical qualified field calls,
explicit mutable state reborrows and conditional type-parameter Hash bounds.
It supports struct and enum shapes, explicit/repr discriminants, references,
tuples, Option, Vec, String and nested derived fields. The method's Hasher bound
must retain the canonical library declaration, including when a local std module
reexports the canonical Hash trait. A distinct shadowing Hasher with a blanket
implementation for standard hashers now receives a precise E_TRAIT refusal;
reexports of both canonical traits remain accepted. An independent complete
origin consumer authenticates both library trait identities and anchors the
generated target, node scopes and block parents to the parsed nominal's module
and structural item container. No trusted IR/checker/runtime hashing operation
or hash-library change is needed.

The paired census uses the immutable `afbdd2901` baseline, the same ten commands,
and identical source, provider, generated-input and library bytes. All **7,140
prior raw complete row objects** and **58 checked complete objects** remain
byte-identical and retain their order. No ID normalization is used. The only
new rows are **116 generated Hash methods, all blocked**, bringing the total to
**7,256 rows with the same 58 checked objects**.

| Root | Diagnostics off, before → after | Diagnostics on, before → after | Rows per mode, before → after | Checked per mode |
| --- | ---: | ---: | ---: | ---: |
| Sōzu bin | 911 → 911 | 913 → 913 | 631 → 649 | 9 |
| Sōzu lib | 1,198 → 1,198 | 1,198 → 1,198 | 1,246 → 1,267 | 10 |
| nom | 45 → 45 | 45 → 45 | 660 → 661 | 8 |
| DOM | 183 → 183 | 183 → 183 | 685 → 696 | 2 |
| selectors | 111 → 111 | 113 → 113 | 348 → 355 | 0 |

All **4,900 ordinary diagnostic records** remain byte-identical: zero removed,
zero added. The baseline contains **zero ordinary derive(Hash) refusal records**,
so there are no Hash diagnostic transitions to list. The newly checked row list
and its admitting-fact list are empty. Every whole root still refuses.

The largest new-row boundary is **trait-contract replay: 99 rows** report
`trait bound has additional declaration dependencies`. The generated
`hash<H: Hasher>` reaches the existing restriction on bound traits with methods.
Its carried first cause is RefCell in Sōzu lib (36 rows), extern in Sōzu bin (34),
Ref in DOM (22), unsafe in selectors-on (5), or no_std in nom (2). These root
locations are not proof that each Hash body directly depends on that construct.
Another **16 rows** retain poisoned name lookup, and **one** overlaps a refused
source region. Adding isolated Hash implementations would not resolve this
measured frontier.

The next slice should establish a complete ordinary Hash/Hasher contract,
generated-implementation and receiver closure, preserving generic/default
methods, field dependencies, source origins and coherence poison. It cannot
assume that removing the first bound-trait guard admits the 99 rows. The ten
key-related declarations also retain their recorded opaque macro, raw-pointer,
unsafe, missing SocketAddr/external-map and surrounding-source requirements.
None of their 26 root/mode Hash-row causes is a borrowed heap-value refusal.
Three of those key types do occur in eight borrowed HashSet declarations in the
Sōzu provider; that remains independent demand. Direct borrowed tuple hashing
agrees with Rust, while storing `HashSet<(&str, &Key)>` retains its exact E_BORROW.

All **5,471 tombstones** remain. Adding generated blocks shifts only `block`
and `owner.block` in **1,040** of them; every other tombstone field is exact.
The private `reports/velvalia-derive-hash/census` evidence retains fresh
before/after captures, raw row comparisons, explicit empty admission/diagnostic
lists, all added rows and the complete tombstone comparison.

The [focused values](../tests/conformance/derive_hash) pass **24 cases / 48 routes
in each debug configuration**: 13 value controls and 11 refusal controls. They
also pass 26 IR exports, 52 native/interpreter IR observations and 22 exact refusal
observations. Four Rust opt0/opt3 suites, covering both debug configurations, each
agree on the 13 values and 11 declared acceptance/refusal expectations; the full
matrix takes **51.374 seconds**. Three generated catalog/edit controls, checked
rename/body/rollback and **37 malformed-origin graphs** pass native and
interpreter execution in **280.192 seconds**. The graph controls test the
independent origin consumer with fixed canonical declarations and the ordinary
resolver path. They reject coherent context relocation, relocation with altered
declaration scope, and a parsed shadowing Hasher graph. One cyclic parent also
rejects earlier with its exact structural-owner diagnostic. A legitimate parsed
local derive validates structurally; local nominal declarations still receive
the existing E_UNSUPPORTED refusal when compiled for execution. Both required
native suites have 300-second watchdogs; optional Rust/interpreter matrices are
registered in witness/check.sh. Stored-seed bootstrap reaches byte-identical
current-emitter generations in **203.09 seconds**. Existing Default and Debug
provenance checks pass in **56.45** and **119.02 seconds**, and the touched
134-contract semantic shard passes in **67.79 seconds**. The four-worker handoff,
including the alternate frozen baseline producer, passes **all 20 suites in
584.874 seconds**. Broad conformance passes **2,612 cases / 5,222 route checks**,
with **two pending**, in **343.845 seconds**. Lead owns the full integration gate.

## Independent blocker-set measurement

`check --blocker-sets` appends a non-authorizing `VELVALIA_BLOCKER_SETS`
JSON envelope after a refused source check's ordinary `VELVALIA_ITEMS` report.
The ordinary analysis finishes first. Its statuses, first causes/reasons,
dependencies, diagnostic streams and tombstones are unchanged. The flag is
accepted only by source `check`; it grants no IR, execution, publication or edit
authority. Successful ordinary source checks stay silent.

The observer uses fresh probe contexts and visits independent signature inputs,
generic bounds, where predicates, statement/expression siblings, authenticated
nominal/trait declarations, exact macro invocation sites and transitive function
calls. Coherence observations retain every applicable refused producer at the
selected trait/receiver boundary. It never follows a binding guessed through a
poisoned namespace. Every unsupported or opaque path has a located unknown
frontier; failed body-only and whole-trait certificates remain alternatives,
not jointly required language changes. A failed probe's temporary parameters,
receiver facts and declaration-visitation state never enter a later probe or
ordinary replay.

First-cause provenance and semantic cause normalization are separate. An
inspector's `complete context required` refusal can carry the unrelated root
first diagnostic; its actual detail determines the normalized category. This
prevents where-clause or type boundaries from being mislabeled `extern`,
`unsafe`, `RefCell` or `no_std` merely because the root first refused there.

Regenerate the ten-report table and machine-readable sets in one command, with
`EVIDENCE` naming the private evidence store and `INPUTS` the restored census
input root:

```sh
node tools/blocker-sets.mjs target/velvalia \
  "$EVIDENCE/velvalia-trait-contract/census/accepted-after" \
  "$EVIDENCE/velvalia-blocker-sets/NEW_CAPTURE" \
  --input-root "$INPUTS"
```

The explicit input root contains the unchanged sozu, nom, dom and selectors
trees restored after cleanup of their older worktree. Every relative path and
SHA-256 still has to match the historical baseline. Original command bytes and
logical root identities remain fixed; input manifests record the physical
working-directory mapping separately. Duplicate root names are refused.
Authenticated backup trees survive in the private evidence store under
`velvalia-derive-hash/census/accepted-after/input-files`.
The recovery proof is beside the report in input-recovery.json.

For a later language slice, append `--current` to the same command. It still
requires exact flag-off/on parity and identical pinned inputs, but records
historical output changes instead of rejecting them. Omit it when reproducing the original observer's
strict accepted-baseline control.

The output directory must be new. The baseline's exact command selectors,
working directories and historical library path are reused; all source,
provider, generated and library bytes are checked against its input manifest
before and after capture. Both flag-off and flag-on raw item catalogs and
ordinary diagnostic bytes must equal the baseline. Timing/resource stats are
separate observations, not compared bytes. Every mode-on row must keep its exact
first cause, reason and verdict. The command fails on an altered input, changed
ordinary report, missing measurement or reordered row.

Saved witnesses can be re-aggregated with `node tools/blocker-sets.mjs --rerank CAPTURE_DIRECTORY`; this changes neither raw capture nor verification evidence. The aggregation tool digest is recorded.

The output contains `report.md`, `blocker-sets.json`, `ranking.json`, `incidence.json`, full paired
captures, controls and input manifests. JSON witnesses retain located details,
contract owners and actual diagnostics; row objects reference deduplicated
witnesses and include every normalized blocker and unknown frontier. Rankings
include all single causes and all pairs with additional observed payoff. A
pair's combined count includes its two singleton cohorts; its exact-pair count
counts only rows requiring both observed causes. Report root/mode/anchor rows
behind the top five entries rather than treating configuration duplicates as
unique authored functions.

Only a singleton/pair inventory with **no unknown frontier** is a closed
inspection candidate. Open singleton/pair cohorts are listed separately and
bound possible payoff within those cohorts only; they do not promise admission.
Actual admission requires a later ordinary compiler run on unchanged source.
The measurement mode itself admits zero new rows. Cause incidence is separately
ranked across all blocked sets, once per root/mode/row; it identifies inspection
and source frontiers without treating their overlapping counts as admissions.
An open pair cohort alone does not select a language slice.

`node tools/blocker-sets-test.mjs COMPILER BASELINE_COMPILER` exercises raw
baseline/off/on parity in both source configurations, independent siblings,
transitive callees, multiple coherence producers, exact trait attribution and
negative overcount controls. Node is an optional capture/aggregation host,
not a compiler/bootstrap dependency. The census stays outside `tools/check.sh`;
its runtime and observation volume depend on the selected refused program.

## Pure standard values and capabilities

[Ordinary standard values](language.md#standard-values-beside-capabilities) now
separate Duration, numeric IP/socket addresses, Error/ErrorKind/Result and the
borrowed IoSlice view from clocks, socket handles, files and inherited I/O.
These are checked library declarations, with no new IR privilege or runtime
operation. The operation and its owned capability determine authority; importing
a namespace grants nothing. Genuine namespace and Error type aliases preserve
the specific ambient refusal, while unrelated user types retain their meaning.

The paired reference is the trait-contract accepted-after census. It contains
**60 checked complete objects**, including the two selectors/on hash methods;
the earlier 58-object derive-hash baseline is not substituted. The final frozen
producer gives the following counts; capture takes 40.577 seconds.

| Root/mode | Ordinary records before → after | Exact removed / added | Checked before → after | Rows before → after |
| --- | ---: | ---: | ---: | ---: |
| Sōzu bin/off | 911 → 867 | 53 / 9 | 9 → 9 | 649 → 657 |
| Sōzu bin/on | 913 → 869 | 53 / 9 | 9 → 9 | 649 → 657 |
| Sōzu lib/off | 1,198 → 1,123 | 88 / 13 | 10 → 12 | 1,267 → 1,283 |
| Sōzu lib/on | 1,198 → 1,123 | 88 / 13 | 10 → 12 | 1,267 → 1,283 |
| nom/off | 45 → 45 | 0 / 0 | 8 → 8 | 661 → 661 |
| nom/on | 45 → 45 | 0 / 0 | 8 → 8 | 661 → 661 |
| DOM/off | 183 → 183 | 5 / 5 | 2 → 2 | 696 → 696 |
| DOM/on | 183 → 183 | 5 / 5 | 2 → 2 | 696 → 696 |
| selectors/off | 111 → 111 | 0 / 0 | 0 → 0 | 355 → 355 |
| selectors/on | 113 → 113 | 0 / 0 | 2 → 2 | 355 → 355 |
| **Total** | **4,900 → 4,662** | **292 / 54** | **60 → 64** | **7,256 → 7,304** |

This is a **net reduction of 238 records**. The exact multiset comparison removes
292 old records and adds 54 as checking reaches later boundaries. No diagnostic
normalization is used. All 60 prior checked raw objects are byte-identical.
All 7,256 previous identities, anchors, extents and relative order survive:
7,100 complete raw objects are unchanged, 152 remain blocked with changed records,
and four become checked. The 48 new rows are all blocked inventory; all ten
rejected-body counts remain zero. Tombstones change from 5,471 to 5,406.

The new checked observations are the unchanged Sōzu library trait defaults
socket::socket_wants_write (lib/src/socket.vva:52, returns false) and
socket::socket_close (line 55, empty body), each in both debug modes. These do
not establish complete socket contracts or authorize I/O. No whole root is
admitted. Other rows reach their existing extern, dyn, unsafe, generated-macro,
thread_local or clock dependencies after the value refusal disappears.
DOM's equal record count does not imply equal bytes: its namespace io refusals
move to the specific Write member, and canonical Instant::now calls receive
located capability refusals. nom and selectors keep exact ordinary streams.

The ten frozen command records, argument order, provider bindings and generated
inputs are unchanged. Ambient OUT_DIR is absent. After shared target cleanup
removed the original census cwd directories, the lead directed a relocation
inside the assigned worktree. All 736 source/provider/generated entries were
restored from retained authenticated snapshots and checked against the original
manifest before execution. The actual cwd map is explicit; the saved frozen
commands retain the original paths. The unchanged DOM benchmark-only test-pages
symlink has a removed external referent, is not consumed by the selected library
root, and makes no benchmark-byte claim. The ordinary root test-pages files
remain hashed regular inputs. Private reports/velvalia-std-values/census holds
the complete streams, raw object comparisons, source snapshots, execution map,
compiler/source/library identities and reproduction scripts.

The [48 focused controls](../tests/conformance/std_values) pass 192 source
native/interpreter routes in both debug configurations, 42 IR exports, 72
ordinary IR values, 12 located traps, 54 exact refusal observations and four
empty-authority closures. The required suite takes **125.954 seconds**, within
its 300-second watchdog. Four Rust opt0/opt3 suites agree on 72 ordinary values,
12 traps, eight shared borrow refusals, four ordinary namespace-collision
refusals and 96 explicitly classified Rust-accepted velvalia boundaries.
The complete optional matrix takes **131.337 seconds**. Default embedded-library
execution also passes the ErrorKind/Simple/Custom padding control on both engines.
Optional Rust comparisons remain in witness/check.sh.

The final stored-seed bootstrap reaches byte identity in **229.63 seconds**.
The complete handoff attempt passed 20 of 22 suites, including alternate-producer
byte identity. Two fixtures needed updates: normalized-self refusal coverage now
uses fs, while the former io collision is an exact ordinary E_NAME/Rust control;
independent debug doc histories now use separate disposable stores so library
growth cannot evict another scenario's pinned locator. Assertions and production
retention semantics are unchanged. On the final frozen producer, partial-check
passes 36 source/IR routes and 116 refusals in **85.57 seconds**; attributes-cfg
passes all four 140-case matrices, 98 parser controls and its documentation,
history, reuse and checked-edit controls in **475.87 seconds**. The lead accepted
these affected-suite replays instead of another full handoff run and owns the
full integration gate.

At this checkpoint, Duration totals requiring u128, f32 methods, IPv6 u128
conversions and general source arithmetic operators were subsequent work.
Error constructors accept closed text inputs, not arbitrary boxed errors.
Borrowed IoSlice carries ordinary loan rules and supplies no descriptor or
foreign layout. The first next pure-value addition is
Error::from_raw_os_error(i32), for which this census has no ordinary diagnostic
record. Later value work can investigate IoSliceMut and ToString contracts after
refreshing complete blocker sets. Clock, socket and I/O-trait support remains
explicit authority design rather than a module-name exception.

## Complete nominal replay in refused roots

This section records the historical partial-nominal checkpoint. Its tables and timings precede the [compiler-owned derive follow-up](#compiler-owned-derives-in-refused-roots) below; they are not measurements of the derive candidate.

Complete authored structs, enums and aliases, their supported generic and lifetime inputs, and complete inherent members replay through the ordinary compiler. Scoped source identity selects fields and concrete calls; ordinary generic, coherence and independent IR validation remain the semantic authority. Existing checked and rejected records keep the earlier path.

The paired ten-report census against the accepted trait-contract baseline admits **zero additional rows**. All 7,256 ordered identities, all 60 prior checked raw objects, all ten ordinary diagnostic streams (4,900 records), and all 5,471 raw tombstones remain exact. The result stays 60 checked, 7,196 blocked and zero rejected. Exactly 1,328 blocked objects change only their reason text; no cause or dependency array changes. The other 5,868 blocked objects remain byte-identical.

| Root | Debug | Rows | Checked before | Checked after | Newly checked | Ordinary records |
| --- | --- | --- | --- | --- | --- | --- |
| Sōzu bin | off | 649 | 9 | 9 | 0 | 911 |
| Sōzu bin | on | 649 | 9 | 9 | 0 | 913 |
| Sōzu lib | off | 1,267 | 10 | 10 | 0 | 1,198 |
| Sōzu lib | on | 1,267 | 10 | 10 | 0 | 1,198 |
| nom | off | 661 | 8 | 8 | 0 | 45 |
| nom | on | 661 | 8 | 8 | 0 | 45 |
| DOM | off | 696 | 2 | 2 | 0 | 183 |
| DOM | on | 696 | 2 | 2 | 0 | 183 |
| selectors | off | 355 | 0 | 0 | 0 | 111 |
| selectors | on | 355 | 2 | 2 | 0 | 113 |

The three targeted inspector incidences move as follows; these causes overlap within rows.

| Inspector cause | Before | After | Rows losing cause | Rows gaining cause |
| --- | --- | --- | --- | --- |
| nominal/generic/callable type | 6,501 | 12 | 6,489 | 0 |
| method receiver is not an unchanged bounded parameter | 5,494 | 5,479 | 15 | 0 |
| nominal field selection | 3,682 | 3,365 | 317 | 0 |

The broad nominal-type label disappears from 6,489 rows, but this is not 6,489 solved type inputs. Of those rows, 3,233 carry the more specific complete-source-declaration boundary and 2,846 carry the nested/generated-owner boundary; those populations overlap. Every blocked row still has an explicit unknown frontier. Counts below are report rows, so debug off/on observations are separate.

| More specific remaining boundary | Rows |
| --- | --- |
| nominal type needs a complete source declaration | 3,245 |
| nominal declaration has a nested or generated owner | 2,895 |
| complete nominal implementation needs an exact source receiver | 994 |
| complete nominal implementation has no authored header | 722 |
| nominal implementation has incomplete or generated members | 593 |
| nominal generic declaration has an unproved default, const or implicit parameter | 332 |

### Smaller observed blocker sets

| Observed causes per blocked row | Before | After |
| --- | --- | --- |
| 1 | 8 | 54 |
| 2 | 61 | 73 |
| 3+ | 7,127 | 7,069 |

Observed sets become smaller in 5,202 rows, keep the same size in 1,391, and become larger in 603 as broad boundaries split into more precise observations. Fifty-eight rows newly reach at most two causes: 18 move from three or more to one and 40 move to two. Another 28 move from two to one, yielding 46 new singleton observations. All of these inspections remain open; none is a promised admission.

Transitions are identical in debug off and on; each entry below is per mode.

| Root, each debug mode | 3+ → 1 | 3+ → 2 | 2 → 1 | Newly at most two |
| --- | --- | --- | --- | --- |
| Sōzu bin | 2 | 0 | 0 | 2 |
| Sōzu lib | 6 | 5 | 10 | 11 |
| nom | 0 | 9 | 3 | 9 |
| DOM | 1 | 5 | 1 | 6 |
| selectors | 0 | 1 | 0 | 1 |

| Remaining cause among the 58 newly small sets | Rows |
| --- | --- |
| applied bound | 18 |
| no_std | 18 |
| method receiver is not an unchanged bounded parameter | 11 |
| E_IMPORT: unresolved or cyclic import tendril::StrTendril | 6 |
| macro definitions | 6 |
| E_MODULE_MISSING: module command needs command/src/proto/command.vva or command/src/proto/command/mod.vva | 4 |
| generic or qualified selection | 4 |
| nested function declaration context | 4 |
| unresolved input tendril::StrTendril | 4 |

The 18 applied-bound observations are the same nine nom functions per mode that retain `no_std`; for example `bytes::tag` at `./src/bytes/mod.vva@45:5`. Among the 46 new singletons, 20 still need a complete source declaration and six retain coherence poison. Exact row witnesses and all remaining causes are in the accepted capture.

### Verification and next steps

The 29-specimen nominal suite passes 58 exact inventories, 232 execution/publication refusals, eight refused edits, 72 native/interpreter source/IR values and seven independent oracle mutations. Optional Rust opt0/opt3 across both debug modes agrees on 36 values and 16 type/coherence refusals (99.88 s for the combined suite). Negative controls include poisoned fields, refused producers, unknown/callable/default/const inputs, duplicate and alias-overlapping implementations, ambiguous chained results, same-name trait candidates, poisoned Deref and a refused Drop on a field type. Unused literal inherent constants replay; associated constant references remain explicit binding-evidence boundaries.

The blocker observer passes 22 raw ordinary/flag-off/flag-on controls with the verified producer in 18.87 s, including supported where clauses and independent callable inputs. Stored-seed bootstrap reaches byte identity in 245.40 s, and the captured producer matches it. The paired capture takes 453.68 s: 66.186 s ordinary and 382.995 s measured. The required nominal suite has a 300-second watchdog in the native and handoff gates; the optional Rust matrix is in `witness/check.sh`. The four-worker handoff passes all 23 suites in 682.359 s; its nominal stage takes 87.261 s. Lead owns the full integration gate.

1. **Authenticate compiler-known container dependencies.** Twenty new singleton observations are ten Sōzu HTTP response helpers across both modes. `sozu-lib-off::./lib/src/protocol/kawa_h1/answers.vva@345:1` (`default_301`) returns `String::from(...)`; its witness reaches the frozen source `String` declaration and the `Vec<u8>` field. Establish that exact container/library closure before claiming an admission, coordinating any library work with its owner.

2. **Carry derive provenance through nominal replay.** At this checkpoint, `nom-off::./src/error.vva@319:5` (`error::error_to_u32`) reaches the nested/generated-owner boundary on the authored `ErrorKind` enum with Debug/PartialEq/Eq/Hash/Clone/Copy derives. This selected the [follow-up below](#compiler-owned-derives-in-refused-roots), preserving complete generated members and original declaration identities.

3. **Inspect one applied associated-binding contract.** `$macro_provider0::state::diff_map` at `sozu-bin-off::./command/src/state.vva@1405:1` now has the generic-or-qualified-selection boundary. Its `Iterator<Item = (K, &'a V)>` bounds and `DiffMap` result give a concrete follow-up. The function appears in both Sōzu roots and modes, producing four observations.

4. **Prove a narrow coherence footprint before reducing poison.** `dom-off::./providers/html5ever-0.39.0/src/util/str.vva@20:12` (`lower_ascii_letter`) is a character match returning `Option<char>`, with a sole observed coherence refusal carrying `std::cell::Ref` provenance. Inspect the exact selected operations and retained producer before changing that boundary.

Accepted evidence: `velvalia-partial-nominal/census/accepted-after/acceptance.json` in the private evidence store. It authenticates identical before/after source, input, provider and library manifests; raw flag-off/on parity; preserved ordinary records; and exact row-level cause movement. The early `trial-1` capture failed its source-stability guard and is excluded from acceptance.

## Compiler-owned derives in refused roots

The [derive replay contract](language.md#compiler-owned-derives) retains complete
ordinary Debug/Hash implementations on authored structs/enums and Default on
structs, alongside the existing Copy/Clone/equality/ordering derives. Original
and replayed generated members have an exact identity mapping. Their canonical
standard-path lookup traces are compared, and independent source-origin
validation follows resolution. The complete loaded library support is reparsed
from exact source extents, preserving its declarations, imports and function
identities; the ordinary item checker validates all selected source and library
bodies. This does not expand the inspector's unrelated container/type surface.

Unsupported/custom derives, duplicate requests, invalid or unknown field
premises, poisoned bindings, nested or macro-generated owners, refused producers
and competing or unproved helper providers retain exact boundaries. Generated
methods become ordinary dependency members, while the existing completed item
facts and whole-source execution/publication/edit refusals remain protected.

The targeted nom `error::error_to_u32` probe now proceeds beyond the
nested/generated-owner boundary on `ErrorKind` and reaches retained source
coherence. This is boundary movement, not a newly checked row. Its unchanged
full-root admission must be counted only in the paired census against the locally
rebuilt `3e7abc893` baseline, using the authenticated input trees. The historical
partial-nominal counts above are not a substitute for that measurement.

Stored-seed bootstrap reaches the byte-identical fixed point in 247.06 s. The
20-case focused suite passes 40 exact inventories, 160 execution/publication
refusals, eight refused edits, 48 native/interpreter source/IR values and eight
independent report mutations. Optional Rust opt0/opt3 across both debug modes
agrees on 24 values and 16 type/coherence refusals; the combined suite takes
204.77 s. The required
`nominal-derive` suite is wired into `tools/check.sh` and
`tools/handoff-check.sh` with a 300-second watchdog; the Rust matrix remains in
`witness/check.sh`. Lead owns the full integration gate. The
[focused derive runner](../tools/nominal-derive-test.sh) provides the reproducible
controls; paired census observations must use the selected input trees and
compiler producers.

## Complete container closures in refused roots

Container replay selects canonical owned storage from resolver identity. An
intrinsic `Vec<T>` or `Box<T>` has no source declaration item; the selector accepts
that identity only after proving its recorded canonical lookup and selecting its
complete element type. A same-spelled authored `Vec`, a poisoned alias, and a
missing field type retain their own declaration and refusal boundaries. Source
structs, enums and aliases retain exact authored extents and lexical lookup
observations. The complete loaded library is reparsed from its authenticated
source extents, and ordinary definition checking visits all included bodies before
the independent IR checker validates their lowering. Library provenance never
substitutes for type checking, ownership checking or a valid helper body.

A complete library replay can still omit user implementations. The ordinary
language permits foreign inherent implementations, so replay does not assume a
Rust orphan rule or add a locality restriction. Its first choice is the existing
complete-provider proof. When opaque producers prevent that proof, a second,
diagnostic-only route requires a bounded construction footprint obtained from
ordinary lowering. Each concrete IR function has its exact source-function
origin, substitutions and ordinary expression type identities. The audit follows
the checked call graph and checks source operation origins against ordinary
member-selection evidence; it does not reconstruct typing, borrow checking,
method resolution or ownership from source spelling.

The bounded route accepts existing nongeneric direct-nominal inherent members,
authenticated nongeneric free calls, canonical byte-vector construction, byte
vector push/length, byte-slice length, string byte views, and the required
primitive arithmetic/index/cast operations. It rejects trait and generic
contracts, associated type projections, unproved aliases, callable or dynamic
invocations, scalar dot-method ranking, and operations outside that footprint.
Every transitive `Drop` and `DropIf` uses its independently checked place type;
owned nominal destruction, including anonymous temporaries and aggregates, blocks
the fact. References stop the destruction traversal. Moving a constructed value
to the result can therefore establish a constructor fact while a caller that
destroys that value remains blocked. Known refused matching implementations and
poisoned lexical bindings remain hard boundaries. Implicit library trait
availability is recorded in the original resolver and compared after replay.

The distinctions matter in the ordinary language. Adding an inherent
`String::default` changes a trait-selected call from an empty string to a nonempty
one. Adding `impl &i64` can change an already accepted reference-receiver
`wrapping_add` call from a builtin to a source method. Adding `Drop for String`
can change a caller's cleanup into a runtime trap. None is evidence that a fixed
String constructor requires those providers: existing nongeneric `String::from`,
`from_str`, `new`, `push_str` and `bytes::append_bytes` have the narrower direct
footprint, and their constructed ownership is moved outward. This is a fact about
one selected closure, not whole-source coherence or execution authority.

`tools/container-closure-test.sh` checks authored row inventories, exact source
anchors and causes, canonical versus shadowed identities, positive ordinary
source/IR values in both engines and configurations, refused whole-source run,
IR/build and edit routes, and deliberate report-oracle mutations. Corrupted
library field and helper bodies must remain refused. A type-valid library helper
with scalar method dispatch must fail the opaque-provider audit while remaining
ordinary executable. Accepted before/after provider controls pin inherent
precedence, reference-receiver ranking and destruction behavior. The required
suite has a 900-second watchdog in the integration gate. Its Rust matrix is optional in
`witness/check.sh`. A paired unchanged-input census measures actual newly checked
rows separately from refined blocker reasons.

Known helper ownership includes plain nominal types reached only inside library
bodies. A generic library nominal is excluded only by the same predicate used by
the ordinary graph audit, and omitting any known provider for such a type forces
that audit even without a coherence-poisoned tombstone. An implementation whose
authored alias target remains unresolved is a hard boundary: declaration
selection never reconstructs generic alias substitution. The accepted alias
member and duplicate String constructor controls preserve ordinary behavior and
prevent a known competitor from disappearing during replay.

The by-value trait controls distinguish actual compiler behavior from a proposed
Rust analogy. Added byte-vector, byte-slice and String by-value traits do not
preempt the existing operations; related scalar-reference trait controls do. A
Vec byte push with an added u16 overload retains its byte literal context, while
a source nominal trait fallback can change to an inherent u16 overload. Hidden
own-module and glob-source producers retain namespace poison. A refused Drop
implementation in another module blocks the constructed source type through its
complete implementation extent even when its tombstone has no coherence poison.

Known dependent inherent targets also remain present: a bare `impl<T> T` can
contribute a String member in the ordinary language. When its nominal owner is
unresolved, an inherent implementation with a resolver-confirmed generic receiver
root (including Self and an implicit associated path) or an explicit qualified
receiver is a hard replay boundary. The generic-member control remains executable
and its duplicate String constructor remains ordinarily ambiguous, while the
partial caller stays blocked.

A named generic application remains distinct from a generic receiver root: a
namespace-poisoned module containing `impl<T> Named<T>` keeps its own member
blocked while an independent String constructor can be checked. The positive
regression rejects the earlier overbroad implementation-generics guard.

The paired container census uses the same 736 authenticated corpus files and 47
pinned library files on the required `2ba81dc48` baseline and this candidate. It
checks all ten Sōzu HTTP response defaults in both library modes, including
`default_301` at `answers.vva:345:1`: 20 newly checked observations, for 84 checked
of 7,304 rows. All 64 previous checked raw objects, 4,740 ordinary diagnostic
records, 5,445 tombstones and ordered source identities remain byte-identical.
The other eight root/mode catalogs gain no checked rows. Incomplete nominal
declaration incidence falls from 3,437 to 555; 594 competing-trait and 214 explicit
nominal-argument observations expose more precise remaining boundaries. All
7,220 remaining blocked observations are open, so their counts are not promised
admissions. Exact anchors, changed incidences, final verification and ranked
follow-ups are recorded in the slice report, `velvalia-container-closure/report.md` in the
private evidence store.

### Text receiver closure

The Sōzu `default_sticky_name` body converts its module constant through the
ordinary direct text operation. Replay authenticates the constant's actual
ordinary lexical selection and literal initializer, then matches the emitted
call to the exact loaded `String::from_str` source constructor. It checks the
constructor and its reachable helpers through the same call-graph and cleanup
audit. The returned String moves out. An independently checked caller that
destroys a String still needs a complete destruction footprint.

The `concatenate_vector` reduction reaches an ordinary missing-provider refusal
for slice `join`. The `prepare_user_agent` reduction executes chained `replace`
through ordinary Pattern and String helpers. Its intermediate owned strings
make omitted destruction observable: an authored String destructor can trap
while an intermediate is destroyed. Both cases retain their partial receiver
boundaries on the pinned roots.

The paired census against `c700dacde` checks four new observations of
`default_sticky_name` at `command/src/config.vva:278:5`. Sōzu binary and library
roots each gain the row in both configurations, for 88 checked of 7,304 rows.
All 84 previous checked objects, 4,740 ordinary diagnostic records, 5,445
tombstones and every ordered source identity are byte-identical. The other
eight receiver observations retain open frontiers. The paired captures use the
same 736 source and 47 library files.

## Single-precision floats in the pinned census

The [f32 slice](language.md#single-precision-floats) replays the ten pinned
root/configuration pairs against `c700dacde`. All source, provider and generated
inputs match the original byte manifests. The ordered 7,304 item identities
and 84 checked item records are retained. There are zero newly checked rows.

The ordinary diagnostic count falls from 4,662 to 4,658 and the tombstone count
from 5,406 to 5,402. The four removed records are the Sōzu bin and lib imports
of `std::cmp::Ordering` in both configurations. The source enum is also the
return type of `f32::total_cmp`. In the same four observations,
`socketaddr_cmp` reaches a method-receiver context refusal while keeping its
prior outer cause. The nom, DOM and selectors diagnostic streams are
byte-identical to the baseline.

The focused matrix covers 36 source and eight direct IR routes, three
unchecked-interpreter refusals and authenticated cold/warm unit layouts.
The Rust witness agrees on 2,549 exact output lines per configuration
across both source/IR engine routes.

## Applied trait bounds in nom

The open pair covers nine constructors in both debug configurations. The
upstream refusal at `src/lib.vva:378:35` is the selected crate attribute
`#![cfg_attr(not(feature = "std"), no_std)]`. Its recovery also covers the
following cfg-disabled extern declaration and poisons root glob imports. The
ordinary core-only prelude and these exact recovery owners remain dependencies.

An extraction of `branch::permutation`, its result declaration and the exact
`ParseError` contract checks in both configurations. The ordinary compiler
keeps the applied witness for `Self::from_error_kind` in the contract's default.
Seven of the other target functions return an opaque parser. Their contracts
reach the `Parser`, `OutputMode` and `Mode` declaration closures and their
implementation and associated-type requirements. The iterator constructor
also needs the complete iterator state declarations. [Applied replay](language.md#applied-trait-contracts)
retains these open boundaries.

On the unchanged roots, all 18 target observations remain blocked. The two
`permutation` observations now reach the exact `ParseError` lookup poisoned by
the crate refusal. The other 16 retain their own blocked lookups. In a private
copy with the single crate attribute removed, all nine constructors still
stay blocked on qualified selection or refused implementation coherence.

The paired `b00aa0692` census preserves all 7,304 ordered item identities, 88
complete checked records, 4,740 ordinary diagnostic records and 5,445
tombstones. Only the reason field changes on 68 blocked records. The observer
now lists 16 targets as open `no_std` singletons and both `permutation` targets
as the open applied-bound pair. Newly checked rows remain zero across the
whole pair.

## Slice join and socket ordering in the pinned census

The unchanged Sōzu `concatenate_vector` and `socketaddr_cmp` bodies check in
complete reductions with the [source library providers](language.md#core-facade-and-integer-contracts).
Native, interpreter and Rust results agree for the shared cases. The join
reduction preserves empty pieces and UTF-8. The socket helper compares IP
first and port on equality, independently of the full socket's flow and
scope fields.

The ten unchanged-source captures against `b00aa0692` retain all 7,304 item
identities, all 88 prior checked objects and all 4,658 ordinary diagnostic
records byte for byte. All eight target observations stay blocked. Selectors
with debug assertions off records three additional library import tombstones
under its existing opaque `*` refusal.

A missing-module control for each helper checks the same body with and
without a competing inherent implementation. Both implementations are
accepted by ordinary velvalia and change the result on both engines. With
the module missing, item checking preserves the receiver boundary and whole
source execution and artifact publication refuse. Certifying either call in
an open root requires exact evidence that excludes such a competing provider.

## Core prelude selection in nom

The [core prelude](language.md#core-prelude-and-allocation) admits the authored
`#![cfg_attr(not(feature = "std"), no_std)]` directly on the pinned nom root.
The cfg-disabled alloc declaration stays excluded. Core paths use the same
checked library declarations as their standard reexports, including the
compiler-owned derive dependencies.

Each nom configuration checks the same eight of 661 items as `8acfe5b01`.
The crate refusal and its skipped-item record disappear, removing four
ordinary diagnostic records across both configurations. The crate-level
refusal no longer supplies 504 tombstones. Of the 18 tracked observations,
ten reach refused implementation coherence and eight reach generic or
qualified selection. The unchanged nom roots and a private copy with only
the wrapper blanked each admit zero new rows.

The full paired census preserves all 7,304 ordered item identities and 88
prior checked records. Ordinary diagnostics decrease from 4,740 to 4,736,
with all four removals in nom. Tombstones decrease from 5,445 to 4,941.
The paired census admits zero new rows.

The next measured dependency is the refused implementation closure, starting
with the exact `branch::permutation` reduction and its aggregate transfer.
The four byte constructors in both modes need their generic or qualified
selection contracts before the ordinary opaque parser result can be checked.

## Authored declaration footprints for implementation coherence

The [refused-source inventory](language.md#item-diagnostics-after-a-source-refusal)
includes authored implementations and traits even inside function bodies and
parser-owned macro arguments. A complete token probe keeps lexical declarations,
member names and receiver paths separate from ordinary name poison. Canonical
type-slot traces and member comparisons can exclude a disjoint implementation.
A matching implementation inside a refused output argument blocks an independent
method and its caller. Both engines still refuse the original unit as a whole.

The ten captures against `5272c0fcf` retain 7,304 ordered IDs, all 88 checked
objects and all 4,736 ordinary diagnostic records byte for byte. There are zero
new checked rows. Of 4,941 tombstones, 102 lose coherence poison, retaining their
names, namespace flags, extents, owners and causes. The first-reason coherence
cohort grows from 2,084 to 2,178 when 94 observations advance past a refused
member boundary. Another 668 observations retain the coherence reason with a
different first producer.

| Inherent receiver producer | Baseline row incidences | Candidate row incidences |
| --- | ---: | ---: |
| Raw pointer syntax | 3,236 | 172 |
| Static declaration | 3,236 | 0 |
| Unsupported implementation member | 3,236 | 920 |
| Dynamic trait syntax | 3,236 | 2,316 |
| `Instant::now` | 2,892 | 920 |
| Missing command module | 1,972 | 1,972 |

These overlapping observations retain open dependency frontiers. The highest
remaining first producers are Sōzu's `ready_inner` with dynamic trait syntax
and unresolved logging macros (642 rows), the DOM tokenizer's cfg-dependent
unsafe SIMD member (584), Sōzu's unresolved external crate binding (382), and
nom's higher-ranked trait bound at `src/number/mod.vva:1356:6` (374).
All 18 tracked nom observations retain their preceding first reasons.

## Block items and lint attributes in nom

The ordinary census uses the ten pinned root and configuration commands from
the regional-witness capture, with identical source, provider, generated, and
library bytes. The candidate retains all 7,352 ordered item identities and all
88 existing complete checked records. It checks 112 observations. The 24
additions come from 12 unchanged nom items in both configurations, including
five `ToUsize` methods, formatting and error helpers, and `branch::alt`.

Ordinary records fall from 4,660 to 4,652. In each configuration the disabled
block implementation at `src/error.vva:523:5` and the inert statement lint at
`src/number/complete.vva:1355:5` clear their primary and recovery records.
Both configurations retain all other ordinary records.

| Previous first cause in the 374-observation cohort | Checked now | First cause at `src/traits.vva:507:18` |
| --- | ---: | ---: |
| Implementation inside the disabled test function | 18 | 292 |
| Statement lint attribute | 4 | 60 |

The 352 remaining observations point to the unsafe branch in the string
`split_at_position_mode` implementation. The largest remaining reasons are
an incomplete implementation owner (206), a possible competitor for receiver
selection or destruction (56), and a receiver whose bounded-parameter evidence
is incomplete (40). All 18 previously tracked `combinator`, `branch`, and
`bytes` observations remain blocked. The result measures independent item
closures. The full nom root still refuses. Test the string split with ordinary
checked slicing in a separate reduction and replay the exact affected owners
before claiming additional unchanged-source admissions.

## Generated macro definitions in Sōzu

Private `macro_rules!` definitions emitted in module item position use the
ordinary textual lookup and rule validator. The focused matrix checks 120
native/interpreter routes at inline limits 0 and 64 in both debug modes,
including eight cross-crate hygiene routes. Rust 2021 opt0/opt3 agrees on 36
values and 24 located refusals across both debug modes. Stored-seed bootstrap reaches consecutive identical compiler images.

The ten unchanged block-items inputs preserve all 7,352 ordered item
identities, all 112 prior checked objects and the count of 4,652 ordinary
records. Ten records are replaced at the existing Sōzu state-machine
invocation sites. Zero rows newly check.

| Prior first-cause site | Observations | Current first cause |
| --- | ---: | --- |
| TCP state machine | 96 | A macro invocation in impl member position |
| HTTP state machine | 90 | A macro invocation in impl member position |
| HTTPS state machine | 102 | An opaque outer expression captured into the definition |

The HTTP and TCP branches establish the next first-cause group for ordinary
impl-member macro expansion. HTTPS captures its `todo!("H2")` override as an
expression before defining the inner helper. That expression needs defining
and consuming scope evidence when carried through a generated definition.

## Implementation member macros in Sōzu

The ten pinned commands use the same source, provider, generated, and library
bytes as the generated-definition census. The compiler preserves all 7,352
previous ordered identities and all 112 checked objects. There are 30 new
blocked generated-method rows and zero new checked rows. Ordinary diagnostics
fall from 4,652 to 4,650.

| Prior first cause | Observations | Current first cause |
| --- | ---: | --- |
| HTTP state machine at `lib/src/http.vva:57:1` | 90 | Dynamic trait syntax at the same invocation |
| TCP state machine at `lib/src/tcp.vva:51:1` | 56 | Dynamic trait syntax at `lib/src/tcp.vva:606:51` |
| TCP state machine at `lib/src/tcp.vva:51:1` | 30 | `RefCell` at `lib/src/lib.vva:340:18` |
| TCP state machine at `lib/src/tcp.vva:51:1` | 10 | Dynamic trait syntax at `lib/src/tcp.vva:1016:45` |

The TCP invocation expands its inherent members. In the HTTP trait impl,
`_fn_impl!` reaches the dynamic trait types in the `ready` method signature.
The 102 HTTPS observations still reach the opaque outer expression captured
by the generated definition.

## Checked cells in the pinned census

`Cell<T>` and `RefCell<T>` introduce sealed checked storage and affine borrow
guards. Their focused matrix passes 63 cases on both engines in both debug
modes and at inline limits 0 and 64: 504 engine checks. Eighteen forged direct
IR programs are refused by the independent checker: fourteen also refuse when
executed by the unchecked interpreter, while four contain unused malformed
types and return 42 without executing them. Six valid IR controls pass both
checks. Embedded-library use and authenticated
cold/warm source-unit builds pass. Rust 2021 opt0/opt3 in both debug modes
agrees on 19 returned values, one exact destructor-output case, seven runtime
conflicts and nine shared type refusals per configuration. Three further
fixtures document the existing stronger storage/unchecked-cell restrictions.
The complete focused check, including Rust, takes 135.36 seconds on the shared
host; this is a correctness measurement, not a performance comparison.

Reusing the frozen generated-macro baseline, the ten reports for unchanged
program inputs retain all 7,352 ordered item identities and all 112 complete checked objects
byte for byte. Ordinary diagnostic records fall from 4,652 to 4,620: 110 old
records disappear and 78 new records become visible. Zero rows newly check.
Per configuration, Sōzu-lib rises from 1,148 to 1,158 ordinary records while DOM
falls from 183 to 157; other root counts are unchanged. The aggregate decreases
by 32 across both configurations.
The library comparison adds only the cell module and its lib/core exports to
the frozen library; all other library files and all program inputs stay fixed.

| Previous first-cause group | Observations | Current first cause |
| --- | ---: | --- |
| RefCell | 360 | Instant requires explicit time authority |
| RefCell | 38 | Unresolved mio import |
| RefCell | 8 | Ambient environment access |
| RefCell | 6 | Missing command module |
| Ref | 254 | Unsupported dyn surface on this parent |

These are first-cause movements, not demonstrated admissions. The borrowed
interface sibling can be combined with this representation and the same rows
measured again. Shared owning graphs such as `Rc<RefCell<T>>` remain a separate
representation decision; Rc is not added by this slice. Guard projection and
clone helpers also require explicit lifetime and counter contracts. Ambient
time/environment operations retain their capability boundaries.

## Immutable statics and borrowed trait objects in the pinned census

The [immutable statics](language.md#immutable-statics) comparison keeps 7,352
item identities and all 112 checked objects. Ordinary diagnostics fall from
4,652 to 4,576. Of the 304 prior static causes, 208 reach thread-local storage
and 96 reach other causes. All 200 prior thread-local observations still refuse.

The separate [borrowed trait object](language.md#borrowed-trait-objects)
comparison keeps all 112 checked objects, adds 78 blocked rows and removes
194 ordinary diagnostic records. Each comparison admits zero new rows.
