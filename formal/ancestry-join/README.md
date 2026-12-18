# Ancestry join, Slice 1

Run with Lean 4.19.0 only; no compiler build is needed:

```sh
LEAN=/path/to/lean sh formal/check-ancestry-join.sh
```

The script works in four steps:

1. **Source closure.** It resolves every `import` of the proof sources and
   `formal/QuoteIR.lean`; each local import must name exactly one file under
   `formal/` or `formal/ancestry-join/`, and only the toolchain's `Init` and
   `Std` may come from elsewhere. The resulting closure is pinned in the
   script, so a new helper module fails until it is added (and scanned).
2. **Escape scan** (`scan-escapes.awk`). Every maximal identifier run is a
   token, so whitespace and line breaks do not hide `decide +native`;
   qualified names are checked component by component, and guillemet names
   split to their content. Forbidden: `sorry`, `admit`, `axiom`, `native`,
   `native_decide`, `implemented_by`, `extern`, `unsafe`, `ofReduceBool`,
   `ofReduceNat`, `trustCompiler`, `sorryAx`, the metaprogramming commands
   (`elab`, `macro`, `syntax`, `run_cmd`, ...), `#eval` and `#exit`. Exit 1
   is an escape, any other nonzero status a scan error, and only 0 passes.
   Generated harness files are scanned too. Controls inject each escape
   (including `decide` and `+native` on separate lines) and require status 1,
   and give a missing, empty or directory input and require status 2.
3. **Strict axiom audit** (`audit-axioms.awk`). The complete log must consist
   of exactly the expected records, each either Lean 4.19.0's `does not depend
   on any axioms` form or a complete, possibly wrapped, `depends on axioms:
   [...]` list of `propext`/`Quot.sound`. The inventory is derived from the
   parsed records. Module builds must print nothing, and every bound fixture
   log must contain exactly its one `bound` record. Controls refuse empty,
   partial, duplicated, forbidden, wrapped-forbidden, unterminated, malformed,
   unlisted and extra records, a header without a body, a malformed body
   under a surviving header, a phrase without a list, a list without the
   phrase, an empty list, trailing text, continuation lines, leading text,
   blank lines, and a fixture log without (or with two) print records.
4. **File bindings.** Every capture fixture is bound to its quoted IR, and
   Lean's kernel must reduce the binder to the outcome named by the file.
   Module names are a directory tag plus the hex encoding of the complete
   file name, a registry refuses a module name claimed by two paths, and
   capture names must be exactly `STEM[.LABEL].KIND.capture`.

## What is proved

`AncestryJoin.lean` transcribes the supported fragment of the pinned
production join (d1d80ee6, `src/check/kernel.vva` `join_parents`/`join_parent`
and the ancestry part of `merge`). It covers local roots, literal struct-field
paths, no partitions, effects, tags, calls or loops. `validateJoin` recomputes
the whole normalized candidate. `AncestryGhost.lean` defines independent
concrete states: logical cells, tokens, borrow edges, retained obligations and
the cell-wise relation `Represents`.

- `join_certificate_sound`: an accepted certificate represents every unchanged
  concrete state represented by either predecessor.
- `parent_exemption_sound`: a covered (possibly further projected) source gives
  ancestry for every actual cell it denotes.
- `incoming_restrictions_preserved`: every reachable input row, mode, widened
  source and complete parent key (including untouched retired payloads)
  survives, and every needed blocker keeps a covering restriction.
- Supporting results: `prefixB_iff`, `containsOrigin_sound`,
  `overlapsB_false_disjoint`, `covers_permit_cell`, `along_permission_sound`
  (sound only as a specialization), `vacuous_parents_sound`,
  `join_parent_left_sound`, `join_parent_right_sound`, `join_restrictions_le`,
  and `join_state_ok`, which shows the shape guard is not reject-all.

No `Classical.choice` is used. The library's `List.filter_eq_nil_iff` brings
it in, so a constructive replacement is used instead.

## Controls

`AncestryJoinControls.lean` states represented inputs, the actual weakened
output, and a refutation from the ghost history for each mutant:

| Theorem | Mutation refuted or precision kept |
| --- | --- |
| `flattening_counterexample` | Boolean-union permission across alternatives |
| `retired_footprint_counterexample` | retired payload narrowed to the child's field |
| `retired_mode_counterexample` | retired exclusivity cleared |
| `active_vacuity_counterexample` | inactivity taken from definite initialization (nested joins) |
| `retired_vacuity_counterexample` | retired guard deleted from vacuous padding |
| `weak_representation_counterexample` | one-source-witness specification instead of cell-wise; the witness satisfies every other `Represents` field |
| `genuine_vacuity_positive` | real inactive-holder vacuity stays accepted |
| `disjoint_support_positive` | qualified field-0 support kept; reject-all clearing refused |
| `operand_swap_sound`, `regrouping_sound` | safety under reversal and both nestings (not precision equality) |

Positive base states are checked by `representsB`, a Boolean checker proved
sound (`representsB_sound`). Joined states are derived only from
`join_certificate_sound`.

## File binding

`Bindings.lean` decodes the closed `ANCESTRY_JOIN_1` grammar of blueprint
Section 9.1. Lists are length-prefixed, naturals canonical, every token is
consumed, and full-line `#` comments are allowed. A capture holds one or more
packets (`decodeCapture_nonempty`). `encodePacket` is the reference encoder.

**Scope is the whole file.** A *supported file* has every row in the
canonical writer grammar of `src/ir_text.vva` restricted to the Slice 1
fragment, checked in every function, including functions without joins.
Every structured `if` join of a supported file is a *supported site*, and a
capture must cover all of them. The fragment:

- rows: the `velvalia-ir 1` header; `source` rows (exactly one canonical
  quoted string each, before every type and function); `type`; `fn` with no
  flag or `file N` naming a nonzero source row; `local "name" T mut|let`
  before the first instruction; instruction rows; `endfn`; and blank or
  full-line `#` rows, which the production reader also skips;
- quoted strings exactly as the writer's `quoted` emits them: `\"`, `\\`,
  `\n`, `\r`, `\t`, other control characters as lowercase four-digit `\u`
  escapes, everything else literal; other escapes refuse;
- types: `unit`, `bool`, `char`, `f32`, `f64`, `int 8|16|32|64|128
  signed|unsigned`, `ref mut|shared T` and `struct copy|move` with fields,
  every reference in range;
- instructions: `int`, `float`, `unit`, `unary`, `binary`, `read`, `assign`,
  `borrow`, `drop`, `drop-if`, `struct`, `if`, `else`, `end` and `return`,
  in the writer's exact operand form, at `@[file/]line:column` locations whose
  file names a source row, with locals in range and places whose `deref` and
  `field` projections follow the declared types (raw `deref` through a
  reference is legal).

Everything else refuses the whole file (`irRefused`): calls (`call`,
`invoke`, `dyn-call`, `bind`, `dyn-bind`), loops and `break`/`continue`
forms, intrinsics (heap and host operations), text, traps, tags and variants,
`index` and `variant` projections, enums, sealed or must-consume structs,
arrays, slices, vectors, boxes, cells, guards, strings, functions, `dyn` and
host types (even if unused), destructors, witnesses, seal members,
specifications, authority and return contracts, and every unknown row or
instruction name. Nothing is folded into a catch-all. The reader checks
grammar, references and declared place types; it is not the production
checker and establishes no typing or flow facts beyond these. Source
metadata never renumbers instructions: `pc` counts instruction rows of the
function.

`bindCapture ir capture` then accepts only if all of the following hold:

1. The quoted IR is a supported file (`irRefused` otherwise).
2. The packet sites, in order, equal the complete census of structured `if`
   joins over all functions (`censusMismatch`). The site convention: zero-based
   function index; `instructionIndex` is the zero-based pc of the `end`;
   `leftEdge = end - 1` (current predecessor, the first `merge` operand);
   `rightEdge = else - 1`, or the `if` pc without `else` (saved state).
3. Each packet context equals `contextOf`, derived from the IR's own tables
   (`contextMismatch k`). Holders are reference leaves and origins are scalar
   leaves and struct prefixes, both in local order with struct fields
   depth-first.
4. Each packet passes `validateJoin` (`rejected k`).
5. A join whose edge is another join's `end` takes that join's candidate
   exactly (`notConsumed k`).

A supported file without joins has an empty census and needs no certificate;
any capture for it is a `censusMismatch`, because a capture holds at least
one packet.

`bind_joins_sound` turns an accepted binding into: `decodeIR ir = some prog`
with `progOK prog = true` (`decodeIR_valid`), a nonempty decoded capture, the
census equality, and for every packet the IR-derived context,
`validateJoin = true` (from `checkPackets_accepted`), site equality, exact
consumption and representation preservation. It does not claim that
production execution produced the packets.

The fixtures under `fixtures/` pair five IR files with hand-authored
normalized snapshots: flattening, nested vacuity (two joins), retired
preservation, disjoint support, and the flattening program in canonical
source-emitted form (`join_source_flatten`: `source` rows with escapes, a
joinless function with a `file` flag, `f32`, and file-qualified locations,
bound by the same packet). Accepted captures are paired with rejected,
context, census and consumption fixtures. The script also generates
malformed captures and one-line IR mutants: calls, `invoke`, `dyn-call`, an
intrinsic, an unknown instruction, a loop, a call or bad local in a joinless
function, an unused excluded type, a reference to an excluded type or out of
range, malformed rows and operands, invalid place projections, and
misplaced, non-canonical, glued or extra-token `source` rows, each with an
exact `irRefused`; plus accepted twins with a joinless helper and an `f32`
local (and the stale-context twin, `contextMismatch 0`). **The snapshots are
not production captures.** Binding Astra's live capture (through Rule B in
`src/check/kernel.vva`) is the follow-up step: replace or add captures that
the production encoder emitted for the same IR files and their source twins.

## Trust boundary

Proved: soundness of the normalized validator over the stated ghost model,
and, for each accepted fixture, that its quoted file and capture satisfy the
binder. Trusted computing base for that evidence:

- **Host and toolchain:** the Lean 4.19.0 kernel, elaborator and libraries
  (`Init`, `Std`), `propext` and `Quot.sound`, the operating system, and
  module/import resolution through `LEAN_PATH` as set by the script.
- **Runner:** the POSIX shell, `awk` (the scanner and audit parser), `grep`,
  `sed`, `od`, `cmp`, file selection and naming, and `QuoteIR.lean` reading
  each file and quoting it as Lean string literals. The escape scan is a
  lexical guard for honest sources, not a security boundary against a hostile
  host; the authenticity of Lean's own output is trusted, not proved.
- **Capture provenance:** that a capture was produced from the paired IR by a
  production run, and that the IR file is the program's original canonical
  IR. Nothing here establishes either.
- **Production realization:** frame capture, inventory and index
  reconstruction, the eligibility filter, the Rule B normalizer and guard,
  their compilation and runtime, their equivalence to `validateJoin`, and the
  mandatory installation of exactly the validated candidate before it is
  consumed.
- **Model premises:** predecessor `Represents` (genuine origins, borrow
  history, original retired footprints, reachability, actual blocker needs),
  injective local owners and typed logical cells. Retired instruction numbers
  are payload data; the binder does not check them against the function.

The normalized theorem itself does not depend on the runner, QuoteIR or
capture provenance; the claim that a particular file or run satisfies it
does. Acceptance by this partial reader is not production parsing, checking
or feature eligibility. Borrow creation, retirement, activation/reuse, calls,
loops, conflict-index completeness and execution correspondence are separate
obligations.
