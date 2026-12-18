# Beyond-Rust census

The [source census](../../docs/real-programs.md) measures distance from real Rust. This
corpus measures the other direction: what velvalia can check that Rust cannot. Each entry
is a small real program in one axis:

- `right.vva` must be accepted and print any expected output on both engines.
  `right.units` builds a unit graph and checks the expected native output.
- Each `wrong-*.vva` or staged `wrong-*.sed` edit is a twin that Rust accepts
  or detects only at runtime. velvalia must refuse it at `check` or `build-units`.
- an optional `control-*.vva` must stay accepted, so a twin's refusal is not a blanket ban;
- `NOTE.md` names the closest Rust program and why Rust cannot refuse the twin.

Score the corpus with the built compiler:

```sh
sh tools/bootstrap.sh
tools/real-programs/beyond-census.sh            # table on stdout
tools/real-programs/beyond-census.sh --check    # compare verdicts and measurements with the baseline
tools/real-programs/beyond-census.sh 05-provider-upgrade
```

| Verdict | Meaning |
| --- | --- |
| beyond | Right accepted and every twin refused with its expected code and reason. |
| gap | Right accepted and a twin publishes, or a production measurement records an open checked claim. |
| unsupported | The right program is refused or prints the wrong output. |
| drift | A twin is refused for another reason, or a control is refused. |

Gaps are census results. `corpus.tsv` records the axis, baseline verdict, queue item
and any expected production measurement. A landing that changes a verdict or count
updates the baseline in the same change.
For a published twin the table records what running it does (`trap:R0010`, or the wrong
output it prints).

The real-program host check runs all 21 entries against the built compiler, using
[the recorded verdicts](corpus.tsv).

## Production gaps

These rows use existing checker, execution and reporting commands. The `residuals`
column prints instruction/class counts for totality and open obligations with
control counts for the write frame and header rejection.

| Row | Baseline |
| --- | --- |
| [Total on untrusted input](19-total-untrusted/NOTE.md) | 59 decoder and 113 HTTP parser residual sites. |
| [Mutable write frame](20-write-frame/NOTE.md) | One open frame. The production body and lawful forwarding path have zero out-of-frame writes. The accepted write-and-restore twin has two. |
| [Universal HTTP rejection](21-universal-http-rejection/NOTE.md) | One open obligation. Both engines check 93 template inputs, flag two counterfactual results and reproduce one status-precedence counterexample. |

### Frozen specimens

- The [deadline queue](../../library/timers.vva) preserves `positions[heap[i].slot] == i`
  for every live heap index after an update. Exercise both directions of reheapification
  and replacement by the last entry on removal.
- In [compiler unit projection](../../src/check/kernel/units/projection.vva), a selected
  function's result retains its nominal type across a nonidentity `type_map`. Use two
  same-layout nominal types, a swapped in-range destination ordinal and a declaration
  reorder that preserves identity.

Both specimens are recorded for later work.

Run each supplemental probe with `target/velvalia test PATH` to check both engines.

- A conditionally selected short frame traps at the precondition. [Frame probe](09-static-preconditions/boundary-conditional-frame.vva)
- A call that passes a known foreign handle is refused. [Handle probe](15-arena-identity/boundary-selected-handle.vva)

## Headers

Every file uses the existing `// expect:` conventions plus a few corpus headers:

| Header | Meaning |
| --- | --- |
| `// expect: output HEX` | Right program's exact stdout bytes on both engines. |
| `// expect: reject E_CODE` | Twin's refusal code; the first located non-`E_BLOCKED` diagnostic. |
| `// expect: accept` | Control that must stay accepted. |
| `// reason: TEXT` | Substring the refusal must contain, so an unrelated refusal earns no credit. |
| `// run: ARGS` | Grants for `run`/`build-units`; `$WORK` names a fresh fixture directory. |
| `// setup: PATH=TEXT ...` | Files created in the fixture directory before running. |
| `// units: MANIFEST` | Unit manifest under `units/` for a `right.units` entry. |
| `// stage: compiler-check-units` | Stage the production compiler modules for a `right.units` entry. |
| `// replaces: FILE` | Unit source a twin replaces. A `.sed` twin uses `#` headers and edits that file. A refusal must keep the previous executable. |
| `// proposed: TEXT` | The expected code does not exist yet; the twin names the refusal the census asks for. |
| `// rust: VERDICT (why)` | What rustc does with the corresponding Rust twin. |
