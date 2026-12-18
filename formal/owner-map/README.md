# A measured Owner destructor map across a unit boundary

Run this optional proof from the repository root on Linux x86-64 with Lean 4.19.0.

```sh
LEAN=/absolute/path/to/lean-4.19.0/bin/lean sh formal/check-owner-map.sh
```

[The runner](../check-owner-map.sh) pins the stored compiler, the
[authority harness](../../tests/fixtures/authority_ceiling.vva) and
[drop_contract.vvair](../../tests/fixtures/authority_ceiling/drop_contract.vvair).
It stages the harness closure in a private directory and adds one call
after the whole-program cleanup control. It appends the unit recorder from
[the File measurement](../file-link/capture.vva), up to `capture_split`,
and [the Owner recorder](capture.vva). The original checks still run.
The native and interpreted captures must agree byte for byte.
[QuoteIR](../QuoteIR.lean) quotes all 878 LF-terminated rows. The proof
build uses only the listed modules and Lean's bundled `Init`, with the
source policy, dependency check, kernel sweep and axiom audit of 36 named results.
[The File measurement](../file-link/README.md) and its runner are unchanged.

## What the measurement fixes

The recorder splits the fixture into a provider that defines
`provider::drop` and an app that imports it. The app also defines
`app::decoy`, a local function with the provider's body, signature,
declared ceiling and rows. Type and function slots are renumbered
independently. Projection restores the provider's type order and sorts
function symbols.

| Table | Owner | OwnerRef | Functions in slot order | Registration |
| --- | --- | --- | --- | --- |
| provider local and public | t7 | t8 | `provider::drop` | `destructor 7 0` |
| app local, accepted | t8 | t7 | `app::decoy`, `provider::drop` stub, `app::dispose` | `destructor 8 1` |
| app public | t7 | t8 | `app::decoy`, `app::dispose`, `provider::drop` | `destructor 7 2` |
| app local, refused | t8 | t7 | the same three functions | `destructor 8 0` |

The import map sends provider t7 to app t8, t8 to t7 and public f0 to
local f1. The two app candidates differ in one number. Before the split,
the recorder checks both registrations as whole programs with all bodies
present: each passes, with raw rows empty, empty and `stdout_write`.
`check_unit` admits the first candidate and refuses the second with
exactly one problem, recorded as
`refused E_UNIT 0/1:1 imported destructor was omitted, replaced or newly introduced`.

## Five more production refusals

A second provider, `plain`, publishes the same nine types with no function
and no destructor. Its public table has only type rows. Each case below
prints its candidate and every import from the values passed to
`check_unit`, which must return exactly one problem. Every import uses the
type map of the accepted admission.

| Case | Imports | Candidate | Problem |
| --- | --- | --- | --- |
| `omitted` | provider with the accepted map | accepted app without `destructor 8 1` | imported destructor was omitted, replaced or newly introduced |
| `untranslated` | provider without the function pair | accepted app | import omits a referenced type or function |
| `added` | `plain` | app with three local bodies and `destructor 8 1` | imported destructor was omitted, replaced or newly introduced |
| `conflicting` | provider with the accepted map, then `plain` | accepted app | imported type has conflicting destructor claims |
| `plain-first` | `plain`, then provider with the accepted map | accepted app | imported type has conflicting destructor claims |

Three controls run in the recorder. With all bodies present, the app
without a registration passes as a whole program and all its raw rows are
empty; the recorder counts them and writes `control absent rows 3 empty 3`.
`plain` passes `check_unit` on its own, and its unit rows are recorded.
Beside `plain` alone, `check_unit` admits the app with three local bodies
and no registration, written as `control bare admitted`, so the `added`
candidate differs from an admitted twin in one registration. Both receipts
keep their original positions after `plain-first`. The runner compares
the labels and results with the expected text before any proof reads the capture.

## The admitted counterpart of the conflict

A third unit, `client`, imports the provider and the authenticated app
interface together. Its types are reversed like the app's. Its only
import stub is `provider::drop` at f0, `client::finish` at f1 drops an
Owner, and it registers `destructor 8 0`. The provider's map sends its f0
to that stub. The app's map sends only the re-export, public f2, to the
same stub. The app claims `destructor 7 2` and the provider
`destructor 7 0`, so both claims arrive at client f0. `check_unit` admits
the client. Its recorded rows carry the provider's binding and
`stdout_write` for the stub, dependencies on both units, and
`destructor 7 1` in its own public table.

The recorder calls `check_unit` twice on the same client. In `diamond`
the provider comes first. In `diamond-app-first` the app comes first.
The second capture follows the two control receipts. The two 11-row
import blocks exchange places. The 61 rows from
`admitted` through the public table must stay identical, including the
dependency order, bindings and effects.

## Registration without local owned-value use

The next four cases remove the entire last function, `app::dispose` at
f2, including its owned parameter. Both remaining functions take
`OwnerRef`. The provider import keeps its empty f1 stub. With `plain`,
f1 keeps its local body that drops the borrowed receiver. Within each
pair only `destructor 8 1` changes.

| Import | Registered | Omitted |
| --- | --- | --- |
| provider | `unused-provider` admitted | `unused-provider-omitted` refused |
| plain | `unused-plain-added` refused | `unused-plain` admitted |

Both refusals say `imported destructor was omitted, replaced or newly introduced`.
The two admissions include the checked local and public tables. The
provider arm publishes `destructor 7 1`. The plain arm publishes none.

## Two sites with one diagnostic

The final case, `missing-child`, restores the original accepted app and
removes just t7 → t8 from its import. The recorded map keeps the seven
primitive pairs, t8 → t7 and f0 → f1. Production reports
`import omits a referenced type or function` in both this case and
`untranslated`. Twelve calls to `mapped` share this diagnostic in
[units.vva](../../src/check/kernel/units.vva). The recorded inputs and
source order identify the two sites.

- In `missing-child`, `unit_bindings` calls `mapped_type` at line 656 for
  t8 (`OwnerRef`). The `Ref` arm calls `mapped(types, *inner)` at line
  328 with inner t7. That translation is missing. No pair visits the
  destructor claim on t7.
- In `untranslated`, all types are mapped. Visiting t7 reaches
  `mapped(&functions, *function)` at line 671 with f0 missing.

## What the proof checks

[OwnerMap](../OwnerMap.lean) states the obligation for one mapped
interface. `Preserved` requires valid tables, a total injective map in
each index space and, for every mapped type pair, that the destination
registers exactly the translated function. A destructor whose function
has no translation fails. `registered` and `absent` are the two
consequences for a mapped type with and without a destructor.

[OwnerMapFixture](../OwnerMapFixture.lean) rebuilds the complete capture
from its tables and proves it equal to the measurement (`measured`). An
independent reader then recovers the five programs, both projections and
the import map from the rows (`decoded`). `operands` follows the drop in
`app::dispose` to the Owner slot, its registration and the receiver type
in both candidates, and shows that they share types and bodies.
`projections` checks the same obligation for both local-to-public
projections. `pair` runs the map check on the two parsed candidates: the
first passes and the second fails, although its tables and map are
otherwise valid. `single_target` covers every function index at the
Owner slot. `only_registration` covers every destructor list: for this
interface and map the only admissible list is `[(8, 1)]`, so an omitted,
replaced or added registration fails. The runner also demands the
specific Lean failure for the claim that the stand-in passes.

For several imports, [OwnerMap](../OwnerMap.lean) adds `verdict`. It
follows the production order: imports as supplied, then each type pair. A
destructor without a function translation is `untranslated`. The first
import to reach a client type fixes its claim, including the promise of
no destructor, and a different later claim is `conflicting`. Only then are
the claims compared with the client's registrations, where a difference
is `changed`. Import maps may be selective. `verdict_none` proves that
`verdict` admits a client exactly when every pair of every import meets
the obligation above, so order selects only the reported reason.
`preserved_iff` shows that `Preserved` is a valid total map with an
admitting `verdict`.

`refusals_read` recovers the label, imports, candidate and reason for
all nine refusals. An import row names a unit row of the
capture and takes that unit's public table. The reason comes from the
exact problem text. `refused` proves that `verdict` on the parsed inputs
gives the recorded reason for the eight destructor refusals.
`wellformed` shows that each refusing table is valid and each map is
injective and in range.
`imports_alone` proves `untranslated` and `conflicting` for every client,
and `conflicting` in either import order. `twins` shows that each
conflicting import alone admits the registration it claims and that
`plain` alone refuses the accepted app. `only_verdict` restates
`only_registration` for `verdict`. The runner demands the Lean failure
for the claim that the two conflicting imports admit the accepted app.

`unused_read` parses both admissions without `dispose`. `unused_agreed`
checks their exact remaining bodies, the registration changes in their
refused twins, both admitting verdicts, map validity and preservation
through publication. `translation_sites` proves the missing child is t7
and distinguishes it from the missing function in `untranslated`. The
destructor-only `verdict` admits `missing-child` because its map skips
t7. The fixture checks for an untranslated mutable reference child
before applying `verdict`. This combined check agrees with all nine
recorded refusals.

`admission_read` recovers the admitted client from the rows: both
imports with the tables of the units they name, the client's two tables
and its projection. `agreed` proves that `verdict` admits it, that each
claim translates to function 0, that both maps are well formed and that
the client's publication preserves the registration. `app_first_read`
reads the second admission at its own offset and requires the reversed
imports with the same client, tables and projection. `app_first_agreed`
checks the model verdict in that order. In
[OwnerMapLink](../OwnerMapLink.lean), `ties` links the provider, the app
and the client with the client's import selected through the provider's
publication and through the app's re-export. For either selection,
`tied` proves that the client's cleanup edge names its stub, that this
stub and the app's stub resolve to the provider definition and to no
other node, never to the decoy, and that the client's own re-export is
published.

[OwnerMapLink](../OwnerMapLink.lean) keeps this apart from effects.
`same_row` shows that the two functions have equal signatures, ceilings
and rows, that both app graphs carry the same rows, and that the ordinary
effect check and linker accept the stand-in graph. `results` admits the
intended candidate through the map check, both projections and the
linker, and returns nothing for the stand-in. For the admitted image,
`linked` proves that the Owner cleanup edge names the import stub, that
the stub resolves only to the provider definition and never to the
decoy, and that the provider publication and the re-export survive.
The provider body drops only a borrowed receiver, so the closed trace is
empty (`closed_trace`). At the open app boundary the `stdout_write`
charge comes from the imported contract (`open_charge`).

## Limits and trusted assumptions

- The input files and stable staging, the pinned compiler, the harness
  and its fixed authentication keys.
- The checked-unit and interface accessors and canonical IR printing.
  Each refused candidate is printed from the value later passed to
  `check_unit`, and from the second case on so is every import.
- Quotation, hashing and the selected Lean kernel with `propext` and
  `Quot.sound`.
- `Preserved` and `verdict` are authored models of the destructor loop
  in `unit_bindings`. Of 14 measured points, five admissions and eight
  refusals exercise this obligation. One refusal exercises the earlier
  reference translation check. Execution also checks three recorder
  controls. Two leave receipts pinned by the runner and `measured`.
  The readers skip those receipts.
- `verdict` orders only its three reasons. Production interleaves type,
  seal and signature checks. The fixture checks only the mutable
  reference shape present here. It does not model the order of competing
  translation failures or trace production call sites.
- Production takes the last matching registration and the model the
  first. They agree on valid tables. No measured table has two.
- The recorder checks both orders of the conflict on the same app. It
  records the plain-first case after the diamond to preserve earlier offsets.
- `Preserved` needs a total map. `verdict` does not.
- The readers use the section offsets of this capture, and the reason
  reader the three exact problem texts.
- The effect graphs are authored from the parsed route. Their contracts
  and rows enter the capture equality through shared definitions. The
  signature tokens assume the common public type order. The client's
  graph is authored from its tables without a parsed route.
- Production records one binding for the client's stub and no choice of
  publisher. The two selections in `ties` exist only in the linker model.

This is a fixed correspondence check for one split. It proves neither
general extraction nor production checker correctness. It establishes
no dynamic reachability, destructor invocation, count or order, trap
state, runtime behavior, ISA, ABI or native refinement.
