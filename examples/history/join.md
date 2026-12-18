# Joining two checked history edits

The experimental `join` entry in [revision.vva](revision.vva) uses the
[same grants and gate as submit](../README.md#history-revisions-and-the-candidate-gate).
The caller stages a proposed child with `put`, then sends one line to `join`.

```text
ACTION TIP CHILD STALE EVENT
```

`TIP` is the expected current log tip. `CHILD` and `STALE` are revision IDs.
The child's only parent must be the revision at the tip. The current and
stale revisions must be distinct, each with the preceding logged revision as
its only parent. All three revisions must carry exactly one request apiece.
The child's request bytes must equal the stale request bytes.

For a new action at that tip, the history program rehashes the objects and
uses the confined compiler to [check each complete edit plan](../README.md#replaying-a-checked-revision).
The caller supplies the proposed bytes, so the compiler needs no write grant.

| Starting tree | Request | Required tree |
| --- | --- | --- |
| Previous | Current | Current |
| Previous | Stale | Stale |
| Current | Stale | Child |
| Stale | Current | Child |

All four checks compare the full file map, including untouched paths.
If the last edit is refused or its plan differs, `join-held` means the child
replays on the tip but the other order fails to produce it. On the first
three rows a refused edit gives `request-refused` and a plan mismatch gives
`not-a-replay`. Unrelated revisions get `not-siblings`. A launch error at any
step gives `gate-unavailable`. Missing objects and unsupported request counts
retain the submit refusals. Every refusal leaves a settled log and head unchanged.

Only the child runs the candidate tests. On a pass the writer rechecks the
action and tip under lock and appends just that child. The log event stores
the 64 hex digits of STALE, LF and at most 4,031 bytes of EVENT. This binds the
stale revision to retries and distinguishes a join from a single-line submit
or advance. The revision format stays unchanged. `verify` still checks the
logged parent chain and its objects. It does not reprove joins or check the
stale objects referenced by events.

## Reproduce

```sh
sh tools/history-request-test.sh --compiler target/velvalia
```

The [requests](../../tools/fixtures/history-request/requests/) rename
`a::norm` to `normalize` and reuse `norm` for a function that adds ten.
Adding `extra() { a::norm(5) }` first lets the rename rewrite the new call,
which returns 6. Adding it last gives 15. Both trees pass the original test.
The join holds. With `extra` computing `5 + 1`, the two orders give identical
files and the child passes. A commuting edit that makes the test fail still
gets `gate-failed`.

Without the replacement `norm`, adding the caller after the rename fails
because the name is gone. With the rename at the tip the caller gets
`request-refused`. With the caller at the tip the rename works, but the
reverse order fails and the join gets `join-held`.

## What the check can miss

The [explicit request](../../tools/fixtures/history-request/requests/explicit/1.json)
replaces the declaration and the two original callers individually and adds
the new `norm`. On the common parent it gives the same files and dry-run
report as the rename with reuse. It leaves the added caller alone in both
orders. Both now produce the same files, so `join` **writes a child where
`extra()` returns 15** even though the author saw 6. The original test passes.
A test requiring `extra() == 6` would catch the change.

Use `join` explicitly after reviewing the tip. It checks the files produced
by these exact requests and compiler. It cannot guarantee that a name still
refers to the same declaration. `submit` remains available for ordinary edits
and explicit resolutions.

## Binding guard

Select `--entry join_guarded_v1` for the `join-guarded-v1` policy. Use the same
grants and one-line request as `join`. The policy never retries a refusal with
the byte-only `join`. Resolve a conflict explicitly and use `submit`.

Each of the four replays requests [binary evidence](../../docs/structure.md#join-evidence)
from the **same immutable ForeignCommand image**, with its embedded library,
default configuration, no store, and `main.vva` below `parent`. The operator
must grant the intended compiler and private scratch inaccessible to other
writers. No revision chooses the compiler or supplies a receipt. Every input
file in the evidence must be present with its rehashed bytes. Every patch,
unchanged gap and untouched file must reproduce the complete proposed file
map. Two observations of each corner must agree, including checked meaning,
and both applications of each request must select the same operations and
write the same owners.

The guard protects surviving free functions written on either sibling.
It also finds changed or added functions by comparing both catalogs.
An accepted owner is a plain authored `fn` or `pub fn` with simple
`i64` parameters and an `i64` result, literals, arithmetic, parentheses,
parameter reads and direct function paths. Each body identifier needs a
resolved reference. Coverage must be affirmative even for a literal-only
body. Unsupported syntax, generated owners, unresolved sites, ambiguous
patches and edits outside the supported declarations hold. An insertion
must identify one function. A replacement or rename can change keys when
its patches identify the original and resulting owners. File sets stay fixed.

Compare each author's exact declaration with the final one. For **every**
site compare its owner-relative span, kind, canonical target, declaration
path, text, type and signature. Parameter declarations must also keep
their relative position. A write by the opposite request to the same
owner or a referenced declaration holds even when the bytes are unchanged.
Offsets of unrelated declarations can shift. The guard does not protect
untouched callers, transitive behavior or effects, or establish persistent
declaration identity.

A binding conflict returns `join-held` and one JSON witness on stderr.
The witness identifies the four revisions, two requests, author side,
owner and site, with expected and observed descriptor hashes when available.
Reasons in priority order are `TARGET_MISSING`, `TARGET_CHANGED`,
`WRITE_CONFLICT` and `EVIDENCE_UNAVAILABLE`. Ties use current then stale,
ordered owner key then site. A known direct conflict takes priority over
incomplete coverage elsewhere. In the explicit example, `value@extra` still
calls `value@a::norm`, but the target body changed, so the guard reports
`TARGET_CHANGED` before running any tests. A compiler refusal or failed
launch retains the replay refusals above.

Only a passing guard runs the child tests and reaches the second tip check.
The event is `join-guarded-v1`, LF, the 64-digit stale ID, LF and up to
4,015 bytes of caller event. A byte-only join with the same action cannot
claim this record. An exact retry acknowledges that historical action.
`verify` remains structural.
