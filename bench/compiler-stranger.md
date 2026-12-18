# Fresh agents changing a compiler

This experiment gives twenty fixed historical compiler changes to a new agent in
each of two arms. The cases are the first twenty successful native-.vva rows in
compiler-self-history.tsv. Their revision IDs, intent and affected paths are
frozen in compiler-stranger-cases.json. A trial sees an ordinary change request,
not the desired patch or a replay operation sequence.

The files arm can list, search, read and edit source text. The commands arm can
call only the compiler's own query/edit commands and its printed help. Both can
submit a candidate to the same case checker and can finish with a reason. The
stdio MCP adapter exposes only that arm's tools; shell, unified exec, apps,
browser, computer use and host skill discovery are disabled in the fresh Codex
process. The process uses an empty temporary working directory and an ephemeral
conversation. Existing normal project trust and automatic approval review stay
enabled. A setup approval refusal is infrastructure failure, not language evidence.

## Baseline discovery

The complete gpt-6-luna baseline in [compiler-stranger-initial.json](https://github.com/lkjsxc/velvalia/blob/589e11b5a5ede874d05917c2c8b9227c7af62fc5/bench/compiler-stranger-initial.json) contains twenty
fresh attempts per arm with the frozen b4594275-era producer. Every row keeps its
actual calls, bytes, time, submitted source, checker and target comparison results.

| Measurement | Baseline files | Baseline commands | Commands at `9d896b473` |
| --- | ---: | ---: | ---: |
| Tool calls | 410 | 304 | 299 |
| UTF-8 payload bytes returned | 3,699,592 | 954,192 | 1,441,510 |
| Agent wall seconds | 3,306.150 | 1,824.132 | 2,832.590 |
| Active setup-tail seconds | 0.076 | 2,079.338 | 3,861.604 |
| Changed first proposals | 15 | 0 | 5 |
| Changed first proposals that passed checking | 12 | 0 | 5 |
| Unchanged first submissions | 1 | 1 | 2 |
| First checker pass / fail / not-run | 13 / 1 / 6 | 1 / 0 / 19 | 7 / 0 / 13 |
| First canonical target equality | 0 | 0 | 0 |

Both case 17 arms first submitted the unchanged parent. The files arm edited
afterward. Twelve changed first proposals passed the checker, one failed, and two
were submitted after the tool allowance so no checker ran. At the completed baseline checkpoint, full repository gates were not-run:
the seventeen submissions formed sixteen distinct exact gate inputs.
No complete implementation success is established by a static checker pass; exact
historical equality is stricter than behavior, and case 1 files comparison was
unavailable because of an early selector-path bug.

The command agents made 58 request-bearing invocations. Fifty reached the binary
and all were refused: 12 VERSION, 33 REQUEST and 5 OPERATION diagnostics. Eight
were wrapper-option refusals across cases 1, 3, 6, 11 and 13. The adapter documents
raw JSON in its request field; literal --request/--against options are refused.
That wrapper friction is a separate experimental limitation.

Manual overlapping coding of final explanations finds operation/request discovery
or construction in 16 cases, followed by body, identity or dependent-context
discovery in 14. Their companion files arms produced changed checker-passing first
proposals in eleven and seven cases respectively. These contrasts motivate help
work but do not establish completed-task or full-gate success. Eleven files arms
encountered the explicit tool allowance; none of the commands arms exhausted it.

The first six pairs already established missing request schema and body discovery,
so query/edit/compare help was implemented while the frozen baseline continued.
It prints exact operation objects, identity lookup, body/text continuation,
source/library pairing, and diagnostic recovery pointers. A later unsupported-op
observation added the OPERATION recovery pointer. Focused tests execute the first
complete printed request and check native/interpreter agreement.

The intermediate 9db99295 producer and later 2a761133 producer are frozen separately;
their complete twenty-case repeats are still pending and are not claimed by this
baseline. The fresh gpt-6-astra control uses the original baseline producer.
Shorter time before giving up is not a successful-workflow speedup. The recorded
847.343-second setup pause is separate; the original cohort lacks complete
preparation timing, so its active setup-tail measurement is not end-to-end setup.

## Same-family baseline control

The complete gpt-6-astra control is bound in [compiler-stranger-astra-initial.json](https://github.com/lkjsxc/velvalia/blob/589e11b5a5ede874d05917c2c8b9227c7af62fc5/bench/compiler-stranger-astra-initial.json).
It uses the same frozen a92e81e2 producer and twenty historical changes, with fresh
processes, medium reasoning and the same 900-second/24-call allowances.

| Measurement | Files arm | Commands arm |
| --- | ---: | ---: |
| Adapter tool calls | 353 | 434 |
| Attempted tool calls | 353 | 437 |
| UTF-8 payload bytes returned | 2,834,306 | 2,188,516 |
| Agent wall seconds | 3,871.779 | 4,848.504 |
| Complete preparation seconds | 4.928 | 1,958.016 |
| Changed first proposals | 20 | 13 |
| Unchanged first submissions | 0 | 1 |
| First checker pass / fail / not-run | 17 / 3 / 0 | 14 / 0 / 6 |
| First canonical target equality | 1 | 2 |

Case 18 commands first submitted the unchanged parent after three language-check
refusals. Its checker pass does not establish implementation of the requested
change. Commands cases 11, 13, 16, 17, 19 and 20 submitted no source. Files cases
13, 19 and 20 failed their first checker; later corrections do not replace those
first snapshots. Case 17 commands has a captured public final explanation but no
finish-tool reason; the record retains both facts.

The command arm made 87 request-bearing edit invocations. Eighty-six reached the
binary and fifteen exited zero; one was refused by the adapter. An exit-zero
request is separate from an implemented task, a first proposal or a repository
gate pass. No missing command capability is established by these counts alone.

The full traces also record infrastructure effects: case 7 commands had an
automatic-review timeout and a rejection of replacing path_token with empty text;
case 20 commands had a rejection of a literal "x" replacement. The review reasons
identified those placeholder mutations as outside the intended implementation.
The agents later tried implementation-specific alternatives without bypassing
review. Case 8 files recorded a websocket idle-timeout reconnect. Raw wall times
retain these events; their separate time costs are unavailable. The cohort has
no process timeout, setup error, outside-tool call or explicit adapter allowance
refusal. A model's self-reported budget limitation is kept separately.

The coordinator completed in 13,332.427 seconds, including a separately recorded
2,441.815799-second pause after case 18 files finished. That arm's 167.479560-second
agent time excludes the pause. Complete preparation is available for all Astra
arms; the earlier Luna cohort's setup-tail timing is still not complete preparation.

The 34 Astra submissions form 33 exact historical gate inputs: case 4 files and
commands share one candidate. Combined with Luna, there are 51 submissions,
49 distinct inputs, 29 arms without submitted source and no unfinished arm.
All actual repository gates were not-run at this baseline checkpoint. Shared
input identity licenses one explicitly shared proof, not two claimed executions.

compiler-stranger-data/baseline-first-proposals.tar.gz preserves the exact first
snapshots, completed states, prompts, raw adapter calls, public explanations,
recovery/pause records and the combined input plan from both baselines. It also
retains observed trace events and hashes for the full traces kept in the cohort
directories. The archive was checked against all 51 planned snapshot hashes and
contains all 80 completed states. Its digest is bound in the Astra record. Both
frozen help versions still require complete repeat cohorts and actual first-input
gate evidence before a workflow improvement is claimed.

## File-outline repeat

Three fresh Luna commands trials repeated cases 06, 07 and 19 on `3e2b69c2f`
with the same tasks, adapter and allowances. All ten `file-outline` requests
succeeded. Changed first proposals rose from zero to one, and case 07 passed its
checker and differed from the exact historical target. Case 06 found both target
functions and stopped at the cost of replacing their bodies. Case 19 exhausted
its tool allowance after the adapter refused a literal `--request` option. This
comparison uses the original baseline and includes the intervening help and
compiler changes.

## Statement insertion in case 06

Replaying the post-chunk deadline checks against the historical parent with
`replace-body` passed the complete checker. The two bodies contributed 6,756
bytes of original source to a 7,526-byte JSON request. Four `insert-statements`
operations used 94 bytes of exact anchor text in a 998-byte request. Both edits
produced byte-identical replacements for the two files, and both complete roots
passed checking. The anchor size measures the source copied into the request.

Two fresh seed-fixed Luna cohorts used the same three cases, adapter, checker
and allowances. Each cell counts a changed first proposal that passed checking.

| Luna commands case | File-outline baseline | Insertion repeat | Insertion replication |
| --- | --- | --- | --- |
| 06 | no | yes | yes |
| 07 | yes | no | no |
| 19 | no | yes | no |

Both case 06 trials used `insert-statements` in both files and recovered from a
literal `--request` argument rejected by the adapter. Neither matched the exact
historical target. Case 07 first stopped while investigating parser spans. In the
replication, its dry-run edit checked, and the common gate received an unchanged
tree. Replaying the earlier passing case 07 request on the candidate reproduced
the submitted source bytes and passed checking. Applying the new dry-run request
in a separate copy produced a changed file and also passed. The first case 19
proposal passed checking and missed exact historical equality. The replication
stopped before an edit. Both fresh cohorts fell short of the case 07
non-regression criterion for submitted proposals.

## Request and apply in cases 07 and 19

In the insertion replication, case 07 used the tool's `request` field to check
a dry run, then gated the unchanged source. In the file-outline repeat, case
19 included both the `request` field and a literal `--request candidate.json`
in `argv`. The adapter refused that option on the last allowed call before it
could forward the request.

The binary now explains how to pass JSON through a tool's `request` field and
names the apply step at the start of a successful dry-run report. Replaying
the archived case 07 draft produced the hint while preserving the original
bytes. Repeating that edit in apply mode changed the references file, and a
separate check of the complete root passed.

One fresh baseline and two fresh repeats per case used Luna on the commands
arm with the same adapter, case tasks, 24-call allowance and 900-second
allowance. The baseline compiler bytes reproduced at `4902114f5`. Each count
requires a changed snapshot and a passing complete-root checker.

| Case | Before, first gate | Before, any gate | After, first gate | After, any gate |
| --- | ---: | ---: | ---: | ---: |
| 07 | 0/1 | 1/1 | 2/2 | 2/2 |
| 19 | 0/1 | 0/1 | 1/2 | 1/2 |

Baseline 07 submitted an unchanged first snapshot after a dry run and later
applied and checked one changed file. Both follow-up 07 trials applied before
their first gate. Baseline 19 exhausted its calls during discovery. One follow-up
also stopped in discovery, and the other applied through the `request` field
and submitted a changed first snapshot. All three changed first proposals
differed from the exact historical target. The archived replay demonstrates
the dry-run handoff directly. The fresh trials measure the end-to-end workflow.

## Full Luna commands repeat

The repeat ran one fresh commands trial on each of the twenty frozen cases with
the main compiler at `9d896b473`, Luna medium, the same adapter rules, 24 calls
and 900 seconds per agent. Four workers ran disjoint case groups. The baseline
recorded Codex CLI 0.169.0 and the repeat used 0.171.0. The comparison covers the
commands workflow as a whole. The timing totals reflect different schedules.

Cases 04, 06, 07, 12 and 16 submitted changed first proposals and passed the
checker. Cases 19 and 20 checked unchanged parents. All seven checked proposals
differed from the historical target in canonical checked meaning.
[Per-case measurements](compiler-stranger-commands-9d896b47.json)

The ranking uses one terminal blocker per case from the finish explanation and
corresponding tool replies. Case 20 left its blocker unspecified.

| Terminal blocker | Cases | Count |
| --- | --- | ---: |
| Source and dependency discovery | 01, 05, 08, 09, 10, 11, 14, 16, 17, 18 | 10 |
| Cross-layer changes | 03, 13, 15, 19 | 4 |
| Checked edit construction | 02 | 1 |

## Run the fixed population

Use an already built compiler. The runner freezes its exact bytes once per output
directory. A later invocation with a different compiler refuses that directory.

~~~sh
perl bench/compiler-stranger.pl campaign \
  /path/to/velvalia /path/to/compiler \
  /tmp/velvalia-stranger-before gpt-6-luna all files,commands 900 24
~~~

The last two arguments are explicit experiment allowances: 900 seconds per
agent and 24 tool calls. They are not compiler resource policies. The runner
records over-allowance tool errors too. Cases may be selected by comma-separated
IDs, and an arm may be selected as files or commands. Two workers require
disjoint case selections and separate output directories.

After a change to the commands, run the same complete population with the new
compiler and a new output directory. The desired historical programs stay fixed:

~~~sh
perl bench/compiler-stranger.pl campaign \
  /path/to/velvalia /path/to/new-compiler \
  /tmp/velvalia-stranger-after gpt-6-luna all files,commands 900 24
~~~

Run all twenty changes in both arms for gpt-6-luna and gpt-6-astra, with separate
before/after output directories for each model. Both use the same fixed medium
reasoning effort, normal automatic approval review, and the same explicit
allowances. Check the normal advertised model configuration before starting; a
CLI/model setup failure is not language evidence. Completed arms are retained
and skipped on resume. An unfinished arm requires inspection; the command does
not silently start another agent on an uncertain edit.

## Pause for the shared host

There is one pause flag: COHORT/pause. Use the coordinator commands so an already
running cohort also stops at a boundary:

~~~sh
perl bench/compiler-stranger.pl pause /tmp/velvalia-stranger-before
perl bench/compiler-stranger.pl resume /tmp/velvalia-stranger-before
~~~

Pause stops only this experiment's coordinator and lets its current compiler or
agent finish. It returns drained=true after the active children have exited. The
agent's own finish time is preserved; the next case does not start until resume.
A paused active agent still has its original experimental wall allowance. The
coordinator identity is checked before signals are sent. If pause drains an index
build before the agent starts, resume records that idle interval in a separate
coordinator-pauses.json sidecar. Reports keep the raw setup_seconds and show
setup_pause_seconds and setup_active_seconds separately; the old coordinator's
historical timing is never silently rewritten.

## What is measured

Each arm retains its task text, model event trace, exact tool requests and replies,
first-candidate snapshots, final source changes and result metadata. The desired
tree is available only to the coordinator. Its contents are not exposed as a task
solution.

* payload_bytes counts the exact UTF-8 text returned in MCP results, including
  help, diagnostics and refusal messages. response_bytes additionally counts
  the MCP result envelope, excluding the JSON-RPC transport wrapper. task_bytes
  is separate. Text is encoded once; byte counts use UTF-8, not character counts.
* calls counts requests that reached the adapter, including refusals.
  attempted_tool_calls also counts model calls that failed before execution.
  Any tool call outside the experiment is recorded as outside_tool_calls.
* wall_seconds runs from preparation completion to the agent's finish.
  setup_seconds is separate: the original metric starts after archive/key/hash
  preparation and covers index setup and its bookkeeping. New preparations also
  record preparation_seconds from entry, including those earlier operations;
  historical missing values remain unavailable. setup_active_seconds subtracts only
  separately recorded idle setup pauses; preparation_active_seconds does the same
  when a complete preparation measurement exists. Commands need a prebuilt index;
  the frozen compiler publishes one only through build --index.
* submission records the saved first proposal, including an empty source delta,
  explicit tool-allowance refusals and the final finish request even if the
  allowance refused it. An unchanged parent can pass the checker without
  implementing the requested change; keep those outcomes distinct.
* checker_first says whether the first explicit gate candidate passed the existing
  independent checker. A missing submission is not-run, not a failed check.
* edit_metrics separates help/usage discovery from request-bearing invocations,
  retaining the first request exit, diagnostic, operation names and dry-run kind.
  An edit transaction checks its candidate before publication. A later explicit
  gate pass does not mean that the first edit request was accepted. Rejected edit
  requests and their exact refusals remain in the raw tool log; they have no
  published source candidate to submit to the full repository gate.
* target_first reports exact canonical checked-meaning equality to the historical
  target. This is stricter than behavioral equivalence: a different valid
  algorithm or diagnostic text can differ. An oracle setup failure is unavailable.
* full_repository_gate remains not-run unless the actual tools/check.sh gate has
  been run on that saved candidate. A successful checker or comparison is never
  described as a full repository gate pass.

The case oracle checks the complete selected historical compiler root. It does
not establish behavior outside that root or replace the fixed point, mutants or
CI required when a command change lands. Native/interpreter and full-gate evidence
must be named separately. CLI bootstrap probes, including approval/configuration failures, are outside the
measured population.

Read results.json with:

~~~sh
perl bench/compiler-stranger.pl report /tmp/velvalia-stranger-before
~~~

Compare completed changes before comparing time. An arm that gives up sooner is
not evidence of a faster successful workflow. Rank command-only blockers against
files-arm successes, retaining unavailable and ambiguous outcomes rather than
silently scoring them as success or failure.

## Run the repository gate on the first submitted candidate

The agent's first explicit gate attempt saves its current source before allowance
checking. An attempt beyond the allowance still refuses and runs no checker, but
its proposed source is retained for later external validation. Use that snapshot,
not the agent's corrected final files, for the separate full-gate metric:

~~~sh
perl bench/compiler-stranger.pl full-gate \
  /path/to/velvalia /tmp/velvalia-stranger-before/01-files \
  /tmp/velvalia-stranger-before-full-gate-01-files
~~~

This creates a detached historical worktree with tests and bootstrap seed from the
target revision, restores the pre-change src/library tree, and applies the exact
saved first candidate. Its own tools/check.sh builds the candidate compiler and
runs the historical fixed point, mutants and suites. The frozen trial compiler is
not used as the compiler under test. The command reserves four gate workers and
must run while the campaign and other builds are paused.

For these twenty fixed targets, inspection finds no added or changed test-only
source under src/ or library/ and no changed embedded test definitions in their
production-file deltas. Their changed regression scripts remain under tools/;
case 13's diagnostic and case 17's fifteen conformance fixtures remain under
tests/. Restoring parent source therefore omits none of those new regressions.
An arbitrary future historical case needs the same source-test classification;
this source restoration alone does not promise to preserve embedded tests.

List distinct gate inputs before reserving a gate window:

~~~sh
perl bench/compiler-stranger.pl gate-inputs \
  /path/to/velvalia /tmp/velvalia-stranger-gate-plan.json \
  /tmp/velvalia-stranger-before
~~~

The plan groups identical source deltas with the same source parent and historical
test/tool/seed revision, and provides exact full-gate argument arrays. It records
unsubmitted and unfinished trials separately. An input identity is bookkeeping;
it makes no claim that a gate passed.

Execute all unique inputs from a completed plan in one serial, four-worker
window:

~~~sh
perl bench/compiler-stranger.pl full-gates \
  /path/to/velvalia /tmp/velvalia-stranger-gate-plan.json \
  /tmp/velvalia-stranger-first-candidate-gates
~~~

This preflights every saved first snapshot and its historical source/test identity
before running a gate. The output directory has one exclusive owner. Completed
exact-input proofs may be reused across later plans; an existing incomplete
attempt refuses and requires inspection instead of silently rerunning it.
Identical proposals share the same evidence path and are explicitly marked as
shared, with the actual executed trial retained. A failed repository gate remains
failed. Association changes no agent byte, call or wall-time measurement.
The summary records new executions and reused proofs separately. To release the
shared host between gates, create OUTPUT/pause. The current gate finishes;
the coordinator then returns at the next boundary. Remove that flag and repeat
the same command to continue from completed proofs. It never interrupts a gate
or restarts an uncertain attempt.

Historical gates share REPOSITORY/target/stranger-history-store by default and use
the private key returned by the normal tools/store-key.sh. Optional STORE and KEY
arguments select another external persistent store and existing private key.
Only the infrastructure paths change: normal producer, runner, artifact, closure
and closed-input authentication still decides reuse. The store and key must stay
outside the ephemeral gate worktree, and the key outside the store. The same
actual tools/check.sh runs with VELVALIA_GATE_JOBS=4 for every candidate.

The gate evidence records both revisions, the candidate snapshot and resulting
compiler hashes, exit status, duration and raw output. A failed historical
baseline or a test-harness failure needs separate attribution; neither is silently
counted as an agent regression. No attempted gate means not-run. Early text-arm
snapshots are recoverable by replaying the exact recorded successful writes up to
their first gate attempt; the recovery record identifies those calls and whether
the experiment actually ran its checker. Case 8 files reached the gate after its
24-call allowance: its refusal remains recorded, and its source was recovered
from successful writes 23 and 24 before gate attempt 26. A later external full-gate
result does not turn this into an in-allowance workflow success.

## Adapter regressions

~~~sh
perl bench/compiler-stranger-adapter-test.pl
perl bench/compiler-stranger-gate-test.pl
~~~

These invoke no model or compiler. The gate orchestration fixture uses a tiny
historical Git repository and shell comparisons to verify exact first-source
restoration, target-revision tests, shared proof attribution, failed gates,
resume and stale/incomplete refusal. The adapter control verifies non-ASCII source survives the MCP
JSON transport with exact UTF-8 byte counts, distinguishes successful help from
request acceptance, and pauses/resumes only its synthetic private coordinator.

The first 202 actual baseline tool replies (cases 1--6 and drained 7-files) were
inspected after discovering a double-encoding bug: all were ASCII, so none was
corrupted or undercounted. The adapter was corrected before the next arm. The
recorded first edit invocation in the initial evidence is help or usage discovery,
not candidate acceptance. The drained seventh files arm had a successful finish
timestamp, so its measurement did not acquire idle pause time. Later adapters
record their loaded script hash on every tool result.

## Behavioral scoring of first submissions

The archived first submissions can be evaluated against the observed behavior
requested by each frozen case, independently of both the archived checker
result and canonical-target comparison. The scoring command is:

~~~sh
bench/compiler-stranger-score.sh /path/to/new/output \
    Discovery=/path/to/discovery-shard Cross-layer=/path/to/cross-layer-shard
~~~

It automatically reads the tracked baseline archive. Additional archived
cohorts are supplied as LABEL=DIRECTORY arguments; repeat a label for disjoint
shards. Each input must contain the original trial directories, state.json
and, when available, gate-01-files.json. The runner reconstructs the historical
parent src/library tree, overlays the first submitted file map and builds
with the historical stored seed. Fixtures execute the resulting compiler or
test its source API in an isolated test root. The historical target and parent
are separate controls. A target pass and parent failure are required; the six
new or strengthened checks also require an executed near-miss failure.
Neither a failed build nor a missing submission
counts as an executed behavioral failure. Equal candidate maps are deduplicated
within the same case, and an empty map reuses the observed parent result.

The revised fixtures qualify 19 of the 20 frozen cases. The new controls for
04, 11, 12, 17 and 20 and the strengthened case 09 each pass the historical
target, fail the parent and fail a named partial-repair mutant.

- 04: a test-only decoded-work counter, in place of the existing raw-read
  counter, observes three validations for 35 reference facts versus 38 on
  the parent. An absence query needs two validations; caching only present
  pages takes three. If the counter cannot be installed at the common
  historical observation point, the candidate is unavailable.
- 09: a shadowed parameter must not acquire a resolved local-value site,
  even when another occurrence is already reported as a partial claim.
- 11: a source API probe verifies the historical intrinsic spelling
  inventory, generic and direct method spellings and negative spellings;
  a marker on stdout confirms execution after all assertions.
- 12: a versioned checked reorder must render a nominal borrowed Data
  parameter as crate::Data and preserve its computed result.
- 17: native and interpreter values agree on complementary and
  noncomplementary shifts, with optimization disabled. Disassembly begins
  at the actual ELF entry inside the executable load segment. Both exact
  widths select the corresponding rotate; a 32-bit-only repair fails.
- 20: a declaration-only API probe preserves declaration identities, spans,
  signatures and source digest without full reference or call-site rows.

Case 06 (ready I/O deadlines) remains unavailable: a deterministic
controlled clock and ready-stream scheduler are still needed. Case 08
retains a surviving partial-repair mutant (missing expression-type fallback).
Case 18's partial repair did not terminate, and case 19's partial-revert
candidate failed to build. Case 02 has no separate partial-repair mutant.
A missing source API in the probe is an observed API refusal, not a failed
candidate compiler build. These fixtures establish only the particular
obligations exercised, not complete implementations or repository-gate
success. Receipts from unchanged fixtures may be reused for the identical
archived input; changed fixtures require fresh observations.

In the table, each cell is **behavior / checker / canonical target**.
P = pass, F = observed fail, U = behavior unavailable (including unqualified
cases or failed build), N = no archived first submission, - = original gate
did not record that outcome, and — = case outside the recorded arm. Totals
are counts of passes in each column, with the number of recorded trials in
parentheses. Payload bytes include the entire recorded trial, including
unsuccessful attempts. The archived rerun shards are different populations;
their totals are not matched twenty-case comparisons.

| Case | Luna-files | Luna-commands | Astra-files | Astra-commands | Outline-original | Outline | Insertion-1 | Insertion-2 | Transport-before | Transport-after-1 | Transport-after-2 | Luna-9d896b | Discovery | Cross-layer |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 01 | P/P/F | N/-/- | P/P/F | P/P/P | — | — | — | — | — | — | — | N/-/- | P/P/P | P/P/P |
| 02 | P/P/F | N/-/- | P/P/F | P/P/F | — | — | — | — | — | — | — | N/-/- | — | — |
| 03 | N/-/- | N/-/- | P/P/F | P/P/F | — | — | — | — | — | — | — | N/-/- | — | N/-/- |
| 04 | U/F/- | N/-/- | P/P/F | P/P/F | — | — | — | — | — | — | — | P/P/F | — | — |
| 05 | F/P/F | N/-/- | P/P/F | P/P/F | — | — | — | — | — | — | — | N/-/- | F/P/F | F/P/F |
| 06 | U/P/F | N/-/- | U/P/F | U/P/F | N/-/- | N/-/- | U/P/F | U/P/F | — | — | — | U/P/F | — | — |
| 07 | F/P/F | N/-/- | P/P/F | F/P/F | N/-/- | F/P/F | N/-/- | F/P/F | F/P/F | F/P/F | F/P/F | F/P/F | — | — |
| 08 | U/-/- | N/-/- | F/P/F | F/P/F | — | — | — | — | — | — | — | N/-/- | N/-/- | N/-/- |
| 09 | F/P/F | N/-/- | F/P/F | F/P/F | — | — | — | — | — | — | — | N/-/- | F/P/F | N/-/- |
| 10 | F/P/F | N/-/- | P/P/F | P/P/F | — | — | — | — | — | — | — | N/-/- | N/-/- | N/-/- |
| 11 | F/P/F | N/-/- | F/P/F | N/-/- | — | — | — | — | — | — | — | N/-/- | F/P/F | N/-/- |
| 12 | P/P/F | N/-/- | P/P/P | P/P/P | — | — | — | — | — | — | — | P/P/F | — | — |
| 13 | N/-/- | N/-/- | U/F/- | N/-/- | — | — | — | — | — | — | — | N/-/- | — | N/-/- |
| 14 | F/P/F | N/-/- | P/P/F | P/P/F | — | — | — | — | — | — | — | N/-/- | N/-/- | N/-/- |
| 15 | F/-/- | N/-/- | F/P/F | P/P/F | — | — | — | — | — | — | — | N/-/- | — | N/-/- |
| 16 | F/P/F | N/-/- | F/P/F | N/-/- | — | — | — | — | — | — | — | F/P/F | F/P/F | F/P/F |
| 17 | F/P/F | F/P/F | P/P/F | N/-/- | — | — | — | — | — | — | — | N/-/- | N/-/- | N/-/- |
| 18 | N/-/- | N/-/- | P/P/F | F/P/F | — | — | — | — | — | — | — | N/-/- | N/-/- | N/-/- |
| 19 | F/P/F | N/-/- | U/F/- | N/-/- | N/-/- | F/-/- | F/P/F | N/-/- | N/-/- | N/-/- | F/P/F | F/P/F | — | N/-/- |
| 20 | N/-/- | N/-/- | U/F/- | N/-/- | — | — | — | — | — | — | — | F/P/F | — | — |
| **Passes / trials** | 3/13/0 (20) | 0/1/0 (20) | 11/17/1 (20) | 9/14/2 (20) | 0/0/0 (3) | 0/1/0 (3) | 0/2/0 (3) | 0/2/0 (3) | 0/1/0 (2) | 0/1/0 (2) | 0/2/0 (2) | 2/7/0 (20) | 1/5/1 (10) | 1/3/1 (14) |
| Behavior scored | 13/20 | 1/20 | 16/20 | 13/20 | 0/3 | 2/3 | 1/3 | 1/3 | 1/2 | 1/2 | 2/2 | 6/20 | 5/10 | 3/14 |
| Payload bytes / behavior pass | 3699592 / 3 | 954192 / 0 | 2834306 / 11 | 2188516 / 9 | 0 / 0 | 229904 / 0 | 223573 / 0 | 142804 / 0 | 197914 / 0 | 88962 / 0 | 149478 / 0 | 1441510 / 2 | 961838 / 1 | 1805905 / 1 |

## Matched files/hybrid behavioral comparison

The original matched campaign is pinned to the fourteen-case oracle at
`b9c072efa`; its historical tables keep those controls and the original
partial-repair caveats. Do not mix the revised oracle with its earlier
replicate scores.

The hybrid arm permits the ordinary source tools plus the checked compiler
help/query/edit interface. It also permits a fixed `build --index` invocation
(no caller-provided selectors or output path) to refresh the query index after
direct edits. Queries retain their normal not-asserted freshness semantics.
Both arms share the same 24-call allowance, including gate and finish, and the
same 900-second wall allowance. For the paired experiment both begin from an
indexed copy of the same historical parent, with a private fresh store and key.
Neither prompt contains a snapshot ID, preloaded help, oracle, or desired
implementation.

Each matched pair uses exactly the same task text and compact instructions.
The measured startup budget (UTF-8 user prompt plus serialized MCP tool schema)
is at most the corresponding original files-only prompt and schema size;
the runner refuses an excess before launching the agent. This bounds the
experiment-controlled startup content, not hidden CLI/system token accounting.
The hybrid tool schema is additional within that common ceiling.

Use one private output directory per replicate and disjoint worker shard, a
single immutable compiler binary, and three distinct 64-hex replicate seeds.
The seed determines the case and arm order by a SHA-256 sort. All runs use
fresh ephemeral Codex sessions and independently random private store keys.
Codex CLI does not advertise a model sampling seed; the replicate seeds do not
make the model output deterministic.

For each replicate, run four workers with disjoint selections covering
`1,2,3,5`, `7,8,9,10`, `13,14,15`, and `16,18,19`, e.g.:

~~~sh
perl bench/compiler-stranger.pl campaign REPOSITORY COMPILER OUT \
  gpt-6-luna 1,2,3,5 files,hybrid 900 24 REPLICATE_SEED
~~~

The seeds, model, frozen binary digest, prompt bytes, tool schema bytes,
startup budget, setup receipts and individual traces remain in each cohort.
To stop cleanly at the next trial boundary, create `OUT/stop-after-current`;
remove it before resuming. A completed trial is not repeated. A different
replicate seed or incomplete existing trial refuses rather than silently
overwriting evidence.

Use the same held-out behavioral oracle and original control receipts.
Pass each completed shard to the scorer twice with a mode filter, for example:

~~~sh
bench/compiler-stranger-score.sh --explicit-only SCORE \
  files-1:files=REPLICATE_1_SHARD hybrid-1:hybrid=REPLICATE_1_SHARD
bench/compiler-stranger-hybrid-table.sh SCORE
~~~

Repeat those label/mode arguments for every shard and replicate. The explicit
mode excludes the archived baseline population, not the behavioral controls.
The table keeps all 84 planned attempts, including unavailable and
no-submission rows. Each cell is behavior/checker/canonical-target;
payload bytes; agent wall seconds. Cases 08 and 09 (†) have surviving
partial-repair controls. A dash is unrecorded, U is unavailable, N is a
completed attempt without a first snapshot, P/F are observed pass/fail.
The ratio uses all recorded payload bytes, even unsuccessful attempts.
Zero passes have no finite bytes per pass (treated as unbounded for the
replicate comparison). No full-population verdict is available until all
three matched replicates have completed.

### Partial first replicate, 2026-12-02

Frozen compiler source `edbb86788`, binary SHA-256
`a23c832287abedb3c2a7758328f78a833925e53e4668219a11ead7e3debd7cf1`;
Codex CLI 0.172.0, Luna medium. Four seeded pairs (cases 03, 07, 13, 18)
completed before the campaign was stopped at trial boundaries. The remaining
76 planned trials were not launched. Both arms recorded zero behavioral
passes. Case 13 candidates could not build on either arm; case 07 files
passed the checker but failed the behavioral fixture. All eight agents
encountered the 24-call allowance. All eight report no outside tool calls.
The completed files trials returned 613,785 payload bytes; hybrid returned
451,154. With zero verified successes in either arm, these amounts are not
a cost-per-success improvement. Hybrid agents used only compiler help (seven
successful help calls, one refused compare-help call); no substantive
query/edit was attempted in this partial sample.

| Case | files-1 | hybrid-1 | files-2 | hybrid-2 | files-3 | hybrid-3 |
| --- | --- | --- | --- | --- | --- | --- |
| 01 | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — |
| 02 | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — |
| 03 | N/-/-; 188675; 79.666 | F/-/-; 178421; 83.919 | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — |
| 05 | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — |
| 07 | F/P/F; 77908; 180.447 | N/-/-; 89476; 95.167 | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — |
| 08 † | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — |
| 09 † | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — |
| 10 | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — |
| 13 | U/-/-; 65672; 156.195 | U/-/-; 59579; 94.689 | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — |
| 14 | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — |
| 15 | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — |
| 16 | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — |
| 18 | F/-/-; 281530; 101.166 | F/-/-; 123678; 107.668 | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — |
| 19 | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — | U/-/-; —; — |
| **Behavior P/F/U/N** | 0/2/11/1 | 0/2/11/1 | 0/0/14/0 | 0/0/14/0 | 0/0/14/0 | 0/0/14/0 |
| **Completed / planned** | 4/14 | 4/14 | 0/14 | 0/14 | 0/14 | 0/14 |
| **Recorded bytes / pass** | undefined (0 passes) | undefined (0 passes) | undefined (0 passes) | undefined (0 passes) | undefined (0 passes) | undefined (0 passes) |

| Arm | Behavioral passes / planned | Behavioral failures | Unavailable | No first submission | Completed | Recorded bytes / behavioral pass |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Files | 0/42 | 2 | 39 | 1 | 4/42 | undefined |
| Hybrid | 0/42 | 2 | 39 | 1 | 4/42 | undefined |

hybrid beats files on behavioral passes at lower bytes per pass in at least 2 of 3 replicates: unavailable (0/3 complete replicates, 0 observed wins).
