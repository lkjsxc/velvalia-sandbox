# Authenticated checking units

A unit is an explicitly named group of source modules. `check-units` reads,
hashes, elaborates and independently checks one unit at a time.
`build-units` also emits its native object and streams it into an executable.
The existing `check`/`build` routes retain their whole-program contract.

## Declaring the boundary

Every manifest contains three literal declarations. It can also select a
[finite transition law](#finite-transition-laws) or a [finite call law](#finite-call-laws).

```rust
const UNITS: &[&str] = &["math=math.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=math"];
const ENTRY: &str = "app::main";
```

The declarations are unconditional literals and may appear in any order.
Ordinary and raw UTF-8 strings use the language's existing escape semantics.
Nested comments, trailing commas, parenthesized types and values, reference
lifetimes and visibility within the root crate are accepted. Attributes and
`cfg` are refused with a diagnostic: select a separate manifest for each
configuration. Computed constants, macros and other declarations are refused.

Unit names are identifiers; sources are relative `.vva` paths beneath
`--source-dir`, without `.`, `..` or empty components, so each file has one
spelling and `alpha=shared.vva` with `beta=./shared.vva` is refused rather than
counted as two sources. The manifest path follows the same rule, after
`certificate` scopes a `.vva` manifest like any SOURCE (so there
`./units.vva` names `units.vva`, while `./UNITS` is refused). It is opened
beneath the granted `--source-dir`: intermediate directories resolve beneath
that root and the manifest itself must be a regular file, not a symlink, FIFO
or directory, checked before any data is read. Both certificate sides and the
final rehash use this route. Dependencies must form a DAG. Mutually
dependent modules belong to the same unit. The compiler repeatedly selects the
lexically smallest ready unit, including units made ready by the preceding
selection. It constructs the complete schedule and refuses cycles before
validating ENTRY or checking any unit source.

Manifest capture streams UTF-8 validation and a complete source digest before
the lexer can report input text. An exact private-key input is excluded first.
Raw chunks, decoded token chunks and literal rows live in an authenticated
command-local disk store. Only one lexeme or literal is decoded at a time.
Individual definition, path, dependency and remaining-count records feed the
schedule. Initially ready units form a sorted disk stream. The scheduler merges
its head with the minimum of a disk heap for newly ready units. Completed
ordinal rows are bound to each unit's stored rank. A caller restores one unit's
definition and direct-dependency list. Diagnostic paths reuse that active
definition and restore an imported unit's source root once per checking unit. Final
authentication includes the complete scratch file and exact inventory, followed
by a streamed rehash of the original manifest before publication. There is no
manifest-size or nesting policy cap.

Each unit source is mounted as a module bearing its unit name. For example,
`math.vva` can declare `pub fn twice(value: i64) -> i64 { value + value }`,
and `app.vva` can call `crate::math::twice(21i64)`. Existing module-local
paths keep their meaning; an old crate-root path to a unit's own child must
now include the unit name, or use an appropriate relative path. This is an
explicit source boundary, not automatic decomposition of an existing crate.

```sh
key=$(sh tools/store-key.sh)
target/velvalia check-units units.vva --source-dir example \
  --store target/unit-store --store-key "$key" --stats
target/velvalia build-units units.vva --source-dir example \
  --store target/unit-store --store-key "$key" --grant out \
  -o target/example --stats
```

The second example assumes `app::main(out: Stdout)`. Normal exact entry
grant checking applies. The manifest selects the entry; `--entry` does not.
A missing or cyclic manifest, failed unit, missing grant or failed link leaves
the previous executable intact. Publication uses a new temporary file and an
atomic rename only after linking finishes and every source input and the manifest
are rehashed. A command records the selected units' input claims by directory and
path. Conflicting claims refuse publication even if a file changes back before
the final sweep. Repeated cache lookups may share an observation within that
command; fresh admission hashes the bytes it actually loads, and the final sweep
always reads again. Failed cache candidates cannot supply fresh input identities.

The defining unit's request includes its selected private entry. Requests
include the manifest path used in diagnostic tables. Each selected source
projection includes its current manifest mapping because an imported template
can observe that path through `file!()`.

Selected records and the complete input-claim set live in separate command-local
authenticated disk stores. Only the selected authenticated projection supplies a
retained record's requirement list. The adjacent units' observation and
selected-claim caches remain in RAM. Selected claims persist in scratch and
participate in conflict checks after an observation leaves the cache. Both
complete scratch files are verified before publication. Scratch keys bind paths
to ordinals for the invocation's exact source and library directories. The final input sweep
walks the selected-claim index in key order, authenticating each row and
rereading its corresponding source input. The walk retains only ancestor
locators, the previous key and one current row.

## Required scalar import laws

`build-units --require-unit-law FILE` makes publication conditional on
replaying a client requirement. Keep the requirement and any replayer
configuration under the client's control. A Lean requirement uses
`--unit-law-tool TOOL` and names an imported target or a local scalar function
that uses the named imports.

```text
velvalia-unit-law 1
entry client::main
target sel::pick
proposition first-argument
import sel::pick sel sel::pick
```

`entry` pins the manifest entry and its unit. Each `import` row gives the checked
name of the consumer slot, the provider unit, and that provider's fully qualified
export. `first-argument` asserts that a binary scalar function returns its first
argument for every pair of input words. `zero` asserts that a unary scalar
function returns zero for every input word. A `zero` law can name a local target
such as `client::audit` and provide one row per import the proof uses.

The driver projects the target's acyclic scalar call closure from the exact
checked bodies selected by the linker. A warm build binds each restored body
to the same selected interface and body identity used to open the native object.
The trusted external replayer receives a generated Lean module on standard input
and proves the selected proposition using `formal/ImportLaw.lean`. Pass the
replayer's arguments with repeatable `--unit-law-arg` options. For example, select
`/usr/bin/env` as the tool and pass `LEAN_PATH=/absolute/modules`, the absolute
pinned Lean executable, `--stdin`, and `-DwarningAsError=true` as separate
arguments. Compile `ImportLaw` and its imports into the module directory. A
failed replay or a changed requirement refuses publication and preserves the
previous executable. The proof covers the checked IR call closure.

A `signed-result-range MINIMUM MAXIMUM` law uses the built-in checked IR
query. Pass only `--require-unit-law FILE` for this proposition.

```text
velvalia-unit-law 1
entry app::main
target quota::clamp
proposition signed-result-range 0 100
import quota::clamp quota quota::clamp
at app.vva:7:13
at app.vva:8:13
at app.vva:9:13
```

The target names the single required import. Each `at` row identifies a
unique direct call in the selected entry by its source-root-relative path,
line and column. The driver resolves the call's function operand against
the authenticated slot and selected provider interface on every build.
It rechecks the selected local `i64 -> i64` scalar body and infers the
interval from checked IR. Both required endpoints apply to every normal
return for the full signed input domain. The proof is independent of
declared postconditions. Termination and freedom from traps require their own proof.

On publication, `VELVALIA_UNIT_SIGNED_RANGE` reports the checked caller
slot, original call PC and operand, provider interface and definition slot,
both body identities, zero-based return PCs and signed endpoints. A missing
or redirected call or an unproved bound refuses publication with
`E_UNIT_LAW`. The source snapshot and requirement bytes are checked again
before replacing the image.

## Finite transition laws

A manifest can require a transition law on check and build, including a fully
reused build. The client selects the initial and transition model functions in
its own unit. It names the provider's constructor, reader, mutator and private
abstraction function. The entry's direct-call graph must reach the three
authenticated import slots. The provider's abstraction function stays private.
Version 1 limits the provider to one source module. Its callable exports are
exactly the three named operations. The selected source projection may also
contain private helpers, private imports and structs without derives.

```rust
const TRANSITION_LAW: &str = "v1 client::initial client::next 256 counter::make counter::read counter::increment counter::represent full";
```

After `v1`, the positions are the initial model, transition model, inclusive
maximum abstract state, constructor, reader, mutator, abstraction and explicit
trap message (a single word). Append `no-write-on-failure` to disallow any write
to the receiver on the failing path, including a write of its existing value.

The initial model maps every `u8` seed to a state in `0..=MAX`. On that domain
the total source transition maps an `i64` to a pair `(bool, i64)`. The Boolean
selects normal return or the named trap. The integer specifies the abstract
post-state on either exit. The constructor must produce a related receiver for
each seed. The private abstraction must map every physical representation into
the declared domain, including values a client can produce through a writable
field. An out-of-domain result refuses publication. The reader must observe
that state, and the mutator takes one exclusive reference and returns unit on
success. Its post-state must satisfy the abstraction even on a trap. The
transition law describes calls to the mutator. A direct field write can change
the receiver to another state in the domain.

Replay interprets the authenticated selected bodies and their acyclic
direct-call closures. Every combination of the receiver's inline bool and u8
fields is visited, including combinations that construction never produces.
Provider roles and their local helpers support scalar arithmetic, casts,
branches, inline products, loans, assignment and replacement. The only
externally supplied place accessible to the mutator is its exclusive receiver.
Other owners are disjoint by ordinary IR admission. The default allows an
unobservable private memo update on failure. The stronger policy observes
executed receiver writes in the interpreter.

The client model additionally supports fieldless enums, shared references to
them, variant construction and tag tests. It may call an imported function
whose slot is also reachable from the selected entry's direct-call graph.
Replay opens that slot's current authenticated defining body, follows its
local helpers and rechecks the relocated closure before execution. Nominal
types must agree in normalized identity and full declaration, including
variant order. The fragment checks dormant instructions and excludes loops,
recursion, indirect calls, resource-bearing values, custom destruction and
interior mutation. The initializer's source maps the 256 seeds to its chosen
cases. A model trap refuses publication at its original file and line and
identifies the failing seed or transition state.

The bounded counter has 256 constructor seeds and 512 physical states. At
capacity, any of the 256 low-byte values represents 256. Construction and
ordinary increments reach only one of those full encodings. A provider that
returns normally at a different full encoding therefore fails replay. The
client constructs two counters at 255, increments the first, checks the second
still reads 255, and prints the first counter's change.
[Counter models and providers](../formal/examples/import-law/transition/)

The [three-key ordering model](../formal/examples/import-law/witness/) uses
27 seeds for every ordered triple and nine of them for every ordered pair.
It compares the same witness imports as the entry. A body edit can keep the
interface and projection stable and still fail replay on a fully reused build.

The stats fields `unit_transition_valid_states` and `unit_transition_replay_ms`
record the related physical states and replay interval. Run
`sh tools/transition-law-test.sh target/velvalia` to repeat the publication
checks and both execution routes.

## Finite call laws

The same manifest field can compare the target of one checked direct call
with an independently authored client function.

```rust
const TRANSITION_LAW: &str = "v1 client::allowed_header_byte at http_protocol::parse_with_methods http_protocol.vva:471:17 http_protocol::token";
```

The entry's direct-call closure must reach an authenticated import of the
named caller. The site is a source-root-relative file and one-based line and
column. In the imported definition, exactly one direct call must have those
coordinates. The checked call's numeric operand must select the named local
target. An edit that moves or redirects the call requires review of the law.

Both the client model and target must be local `u8 -> bool` definitions. Replay
projects their local helper closures through the finite fragment, rechecks
the projections and compares both normal results for all 256 input bytes.
A trap or disagreement refuses check and build, including fully reused
invocations. After completion, `VELVALIA_UNIT_CALL_LAW` reports the selected
entry, caller, site, zero-based instruction index, target, model, domain,
input count and authenticated body identities.

The HTTP fixture certifies the selected header-name classifier. Its
caller-edit control changes acceptance of `Bad/Name: x` while preserving
the classifier law. Complete-request acceptance and conformance with an
external standard are outside the claim. Run
`sh tools/client-call-law-test.sh target/velvalia` to repeat the
[production fixture](../formal/examples/import-law/call/) on both engines.

## Reader cursor laws

The same manifest field accepts a client model for a sealed reader over an
immutable byte slice.

The [fixture manifest](../formal/examples/import-law/reader/units.vva) lists
the model, provider operations and abstraction in replay order. Its view read
names the checked `Reader::take` instance, including its binding arguments.

The manifest names four provider operations. Replay checks the operations
that the selected entry can reach through authenticated imports, including
calls through helpers in other units. The provider surface is restricted to
the named operations independently of the entry. The initial model returns
zero. The transition model takes slice length, position, request and exact-mode
flag and returns success, byte count and next position. The provider supplies a
constructor, two-mode view read, one-byte read, eight-byte little-endian read
and a private abstraction.

The symbolic replay checks the authenticated model and provider across the
full unsigned word domain. It treats the input as one immutable loan with
arbitrary contents and checks the start and end of every returned view relative
to the supplied slice. The one- and eight-byte projections use exact requests.
The replay can write only the selected receiver's cursor. Unknown effects,
unproved bounds, reachable traps and mismatching exits refuse publication on
both cold and fully reused builds. The state counter reports the number of
compared symbolic read exits for the reached operations.
[Reader law and replay limits](../formal/reader-cursor-law.md)

The [production decoder manifest](../examples/compiler_check_units/cursor_units.vva)
names a constructor followed by method/model pairs. The entry calls the real
`ir_binary::read`. Replay follows its authenticated call closure into the
provider and requires the closure to reach every named method. The constructor
and methods must be listed in the Reader's checked nominal seal. Each client
model takes the input slice and current offset and returns the expected
`(Option<T>, usize)` with the result and next offset. This lets the decoder's
boolean read return `None` after consuming a malformed byte. The method-model
state counter includes the constructor exit.

The [exact-slice manifest](../examples/compiler_check_units/cursor_slice_units.vva)
selects the decoder's length-prefixed byte read through its `take` method.
The pair accepts one additional unsigned word, the requested slice length.
Replay compares both endpoints of a successful shared byte slice in the
original input loan. A request that exceeds the remaining length returns
`None` and preserves the cursor.

## What an interface proves

`CheckedUnit` and `Interface` are separate from `CheckedProgram`. A bodyless
declaration is never fabricated into a whole-program proof. The independent
unit checker verifies local bodies on first admission. It can reuse a body
judgment from a prior authenticated interface after validating fresh imports.

Each sealed struct or enum in the interface carries its defining unit and
original declaration slot. A package application additionally binds its
original family key and ordered actual types. Sorting exports or reexporting
the type through another unit preserves the seal. Two units may declare
the same name and layout. An import that maps their two seals to the same
local slot is refused. The manifest selects distinct principals and the
authenticated interface identifies the body and layouts that may be linked.

A consumer of sealed data can call owner exports or transport intact
values. Each access to the representation requires the defining principal.
An owner-private nongeneric helper can remain available to owner bodies
without becoming an import that a client can call or bind. A consumer
emitting an ordinary adapter keeps its principal. A checked package instance
has a separately validated representation principal. For the
current calling convention, a layout change can affect the client's stack
frame and code even if the client only forwards the value. A matching
checked-body receipt can survive that change. The native object still
depends on the current concrete layout.
See [raw unit semantics](ir.md#sealed-nominal-declarations) and the
[formal rule and reuse measurements](../formal/sealed-owners.md).

The stored interface contains exact normalized types, native layouts, Copy
and ownership structure, destructor bindings, function parameter/result
types, mutability, returned-view origin contracts and exported authority.
Callable types carry canonical host-operation sets; dyn types carry each method
slot promise and a separate owning-cleanup promise. These sets participate in
exact imported-type comparison and authenticated body identity. A consumer
that receives an owning dyn value charges its type's cleanup promise even when
no concrete witness is visible in that unit. Every owned witness in its defining
unit must independently prove custom and structural cleanup containment.
Static trait promise adapters retain separate identities from the narrower
implementation; imported calls preserve the selected trait promise.

For a function with a declared ceiling, the exported host-operation set is that
ceiling. The defining unit first proves that the body's conservative reachable
host operations fit the ceiling, including owned cleanup. Consumers charge the
declared set even when the current implementation uses less. Functions without a
ceiling retain their complete reachable operation rows and existing identity.
Non-host intrinsic facts remain in the interface because the concrete computation
policy can independently restrict them. A body edit within a ceiling therefore
preserves identity when those non-host facts and the other exported contracts
are unchanged. Both a static trait adapter and its separately exported concrete
method follow their own declarations.
It also binds the target ABI, defining-unit linkage identities and the
dependency-interface closure. Type and function indices are remapped and
compared structurally; equal names alone are insufficient.

The linkage identity includes exported signatures, effect contracts, ordered
member types, offsets and layouts. Sealed field spelling can change without
changing that identity. The authenticated header retains the original names
for exact binding checks. A separate receipt covers the local body judgment.

On an exact source/dependency hit the driver restores the interface directly.
A changed declaration projection triggers fresh elaboration and binding. The
kernel compares the new opaque body input with the authenticated receipt. It
keeps ordinary client instructions, locals, witnesses, type and function indices,
original seal identities, Copy/move and must-consume flags, cleanup bindings
and effects, and imported signatures including result origins and contracts.
A foreign sealed aggregate contributes the ordinal, type and mutability of
its reference leaves to loan checks. Padding preserves the ordinal of a
later reference. Trailing fields without views disappear. The projected
program compacts hidden-only types and remaps the type indices in functions,
destructors, dynamic witnesses and checker facts. The compiler's built-in
String keeps its representation contract. Unsealed types reachable by the
client retain their ordinary fields. A change to a selected signature,
original nominal slot or reference-holder path requires a fresh body check.
Changes to function ordering or diagnostic positions can conservatively miss.

After import and package binding, the kernel constructs one
`BoundDependencyInput`. For a projected body, the admission encoder and the
ordinary checker share the compacted program and its `CanonicalTypeFacts`.
Each retained type contributes six bits in order, each encoded as a
little-endian 64-bit word in the `velvalia-opaque-admission-3` domain.

| Vector | Observation |
| --- | --- |
| `views` | Reference containment |
| `linear` | Owned must-consume obligation |
| `linear_access` | Obligation reachable through ownership or a loan |
| `opaque_linear` | Reachable must-consume owner with no visible payload |
| `destructors` | Registered destructor |
| `release_shells` | Shell that can be released without additional cleanup |

Compaction keeps surviving table order. The same map indexes all six
vectors, including facts inherited from fields that disappeared. Seal
origins retain their defining unit and slot. An absent member list and an
explicit empty list have different encodings. Both deny access. The key
still covers the full projected program, import inventory, imported effects
and mutations, package instances, export selections and invariant bindings.
Without a projection, replay also requires the exact input identity.
The admission domain change leaves the stored interface format intact.

Both paths use current input claims. After refreshed elaboration the kernel
checks concrete structure, representation access, intrinsic signatures,
layouts and effects. Native object selection separately binds the concrete IR,
ordered member types, exported and imported bindings, layouts, compiler,
runtime and source positions. A renamed private field can reuse a caller's
object. An added by-value word changes its key and requires new code.
`--stats` reports the body receipt as `admission` and the native selection as
`object_key`. `checked` and `reused` count body decisions while `emitted`
counts objects the invocation generated.

The stored admission payload binds the exact input, checked body and
dependencies. Store authentication binds the exact compiler producer, private
key domain, namespace and lookup key as well as payload bytes. The private
`ProofDomain` and `VerifiedPayload` types preserve those bindings; a caller
cannot substitute a boolean claiming verification. Authentication alone also cannot
prove that a caller-selected key belongs to the trusted driver. The pure checker
only restores an interface with an exact receipt minted from a previously checked
interface. The production CLI is mounted inside the fixed checker facade and
uses its ancestor-scoped restoration operation after selecting the private
store and authenticated input claims; ordinary same-crate modules and unit
consumers cannot access this operation. The pure facade has no CLI child.
Neither a raw header nor a newly authenticated caller-selected claim creates
checker authority.

A wrong producer, key, unit, input, dependency, namespace, payload or framing
cannot grant admission. A damaged cache entry is discarded and independently
checked again when its source is available. When a dependent needs a record
that the command has not already authenticated and retained, eviction or failed
authentication refuses that read. No unsigned declaration replaces it. A
requirement list already obtained from an authenticated projection remains valid
in command scratch after its cache entry is evicted. Interface and projection
reads still require their own authentication. Repeated imports of a genuine reexport are accepted
only when their defining binding, exact signature and effects agree.

Interface restoration reads the framed IR directly from its bounded payload
span. It still verifies structure, origins, layouts, effects, exact EOF and the
complete canonical encoding. Each bounded row must advertise exactly its declared
host ceiling. Restoration derives the linkage identity from the canonical public header.
Interface version 7 authenticates checked mutation summaries in function slot
order alongside each signature. A consumer maps the row to the same numeric
import slot as the signature. Private fields of a sealed referent widen to
their nearest visible ancestor. Admission keys bind the imported rows and
permit reuse of a prior checked projection only when its judgment and summary
agree with concrete admission. A provider may change its implementation while
preserving the public row. Widening that row invalidates dependent admission.
The format retains the ordered template and seal slots, identities that can
open sealed declarations, separate admission and native digests, and
authenticated package templates.
Its framing is `VVAUNIT7` and namespace `velvalia-unit-interface-7`. Native
objects retain `VVAUNITOBJECT3` and `unit-native-3`; their keys still bind the
current compiler, concrete bodies, layouts and linkage. Old interface records
require fresh admission.

## Source declarations and generic templates

Dependents load authenticated declaration projections, not the original
nongeneric bodies. Free functions and methods of nongeneric implementations
have opaque declarations and exact internal linkage bindings. The defining unit
lowers retained nongeneric methods even without a local call site. Private helpers in ordinary unsealed units
can be reached by a generic instantiation without copying their bodies. A unit
exporting a sealed owner additionally withholds its private operations from
consumer-emitted templates. Such an adapter must call a published owner
operation. Internal linkage alone does not grant source or seal access.

Generic functions outside the checked package fragment remain untrusted source
templates. The dependent elaborates and independently checks each demanded
instance, and a template edit invalidates those affected bodies. The bounded
sealed-family rule below separately admits templates and their correspondence.
Includes inside retained templates are expanded to their exact original literal
bytes before projection; including a source file cannot accidentally return its
redacted declaration text. Source and include reads cannot expose the private
store key, including through a hardlink.

Opaque membership uses exact lowered instance identities, including `Self`
and associated substitutions. It is not inferred by trimming arbitrary
name suffixes. Unused private imports are pruned; the retained declaration and
template requirements determine the dependency source frontier. Transitive
interface identities remain authenticated even when their source projection
does not need to be loaded. A selected record may retain its authenticated
projection's requirement list for this command, avoiding repeated decoding
solely to rediscover the same source frontier. A freshly checked dependent still
opens the complete authenticated interfaces and projections it actually needs.

A same-line nongeneric body edit can preserve the dependency-facing projection
and interface, so consumers reuse their prior admission and native objects.
Projection source positions remain exact for retained templates; changes that
move those positions may invalidate those consumers. This is not a claim that
every textual edit is constant time.

## Checked generic families

Nominal membership in the defining unit uses ordinary representation checks.
The layout conditions below apply when the compiler builds a package for an
operation that can specialize in a dependent unit.

A public sealed struct can store one owned type parameter directly, in a
`Vec<T>` or in a prelude `Option<T>`, alongside private scalar fields. A
two-parameter family can store one private direct field of each type in binder
order. The owner admits each operation with opaque affine parameters. A
concrete owner-local factory and a dependent submit the same kind of request,
binding the ordered type map, family declaration, return origins and complete
operation body. One direct call can select a checked private helper.
Moves remain moves for Copy actuals. Concrete ownership and effect checks run
on every admission.

The original owner plus family key is stable through reexports. An application
also binds each actual type in binder order, including coincident actuals.
Only correspondence-certified operation frames get
family representation access. A caller, local callback or client destructor
keeps its own principal. A client-owned Drop type therefore needs no reverse
owner-to-client unit edge: the package was checked at abstract T and its local
instance uses the actual client's cleanup graph. Different families of one
owner cannot be substituted for each other. The independent interpreter limits
each certified frame to its exact family and mapped Option envelopes. The
helper runs under its ordinary local principal.

A returned view can borrow the receiver, as in `Stack<T>::peek(&self) ->
Option<&T>`. A lifetime-only sealed struct such as `Reader<'a>` uses ordinary
owner operations and the existing view-origin rules. The affine package
fragment excludes reference-bearing and linear actuals, family destructors,
explicit callbacks and dynamic dispatch.

A closed sealed family declared with one `T: ?Drop` parameter can store two
private fields of type `T`. The definition is checked with an opaque owner
that must reach an output on every normal return. The operation may return
both owners in `(T, T)`. Its authenticated contract binds the bound and
declaration shape. Its original owner grants instance authority only after
the current abstract proof and exact current concrete body match, including
on warm admission. Callbacks, dynamic dispatch, helper calls, and producer
claims of sinks are outside the closed package.

Two-parameter operations can return either field ordering in a tuple.
Parameter order and repeated actuals survive import, specialization and
restoration. A one-parameter Ord helper uses the current checked shared
comparator closure. Verification runs before reuse and follows the concrete
call targets.

The public package contract includes a conservative cleanup bit per binder
for any drop of the parameter, its owning container, result tuple or family
shell. Changing that obligation changes the contract. Every admission also
recomputes concrete cleanup and host effects, including on a semantic receipt
hit. Sized owning capability leaves may be actuals. References, guards,
unsized values and dynamic views remain excluded.

The interface authenticates complete template bodies. Its public/link identity
contains package contracts separately, so a private template edit can leave
that identity unchanged. Before any consumer receipt hit, the checker compares
current instance rows to the current admitted template. The semantic consumer
projection replaces only certified instance bodies with contracts. Native
identity still retains complete concrete code, current layouts and relocation
bindings. Native object lookup uses the current native identity even when an
owner package was freshly checked, so unchanged owner machine code can be
reused while changed client specializations are emitted.

The [package judgment](../formal/package-rule.md) describes the typed IR input
records and trust scope. [Package controls](../tools/package-rule-test.sh) run
raw correspondence/access refusals, client Copy/Drop, multiple units and
families, and warm-versus-empty-store comparisons. The earlier
[D1 record](../formal/generic-owners.md) documents why ordinary first-order
provenance could not admit this family; its historical refusals motivated the
new rule.

## Executable document across checked units

[`examples/document_units/units.vva`](../examples/document_units/units.vva)
checks `components` and `app` independently. The former owns the arena and
`Box<dyn Component>` nodes, exports dynamically dispatched inherited
`requires`/`ensures` guards and has no host capability; the latter owns
`Stdout`, mutates/layouts the graph and prints. The complete report matches
whole-program interpreter output byte-for-byte. Replacing the same-line
heading method body rechecks only `components`, reuses `app` and relinks
its new object. Editing the inherited predicate rechecks both units. An
out-of-ceiling authority change and an explicit mismatched implementation
predicate refuse publication. Re-signing modified imported function/dynamic
slot predicate and authority graphs under a valid key does not admit stale
consumer declarations. [Focused test](../tools/document-units-test.sh).

## Measuring a warm implementation edit

The warm re-check benchmark edits a single nongeneric implementation in the
native document and in the compiler. For the document it also declares
`revision` and `app` as explicit units.
A separate document specimen declares `revise` with `stdout_write` authority and
an output parameter. Adding an empty write inside that ceiling rechecks
`revision` and reuses `app`; both engines and the linked unit image preserve the
expected document output. Non-host operation summaries remain unchanged in this
edit. [Authority-edit reproduction](../bench/compiler-unit-ceilings.sh)

Changing a heading prefix preserves the revision interface. `check-units`
checks `revision` again and reuses `app`. Widening the `Component::lay_out`
ceiling instead is refused in `revision` before `app` is visited, because
`revise` allows no host operations. [Reproduction protocol](../bench/compiler-warm-check.protocol.md)

On ordinary `check`, the body edits preserve the queried caller authority facts
and each edit requires one fresh independent IR body
check. Both edits still elaborate every frontend definition. The unchanged
compiler does resume from its existing frontend checkpoint. This supports
testing checkpoint reuse for a changed nongeneric method with the same
receiver and checked call contracts. [Measurements](../bench/compiler-warm-check.md)

## Native admission and memory

A native object is accepted only under its authenticated checked-body,
interface, runtime ABI and complete source-table identity. The emitter compares
its layouts with the independent checker's layouts. Local and imported
relocations carry exact defining-unit bindings. The linker rejects conflicting,
missing or stale definitions, malformed relocations and unencodable relative
offsets. Custom trap messages are resolved against the final canonical table,
including when a later unit adds an earlier-sorting message.

Version-three native objects store export offsets and sites in authenticated
interface order. Their key binds the concrete native body and its ordered
exports, so an ordinal selects the implementation admitted for the current unit. Per-object symbol and message
tables supply checked relocation ordinals. Each function name is bound to its
defining unit and linkage identity in a stored per-unit claim. Earlier
object namespaces are cache misses, with no fallback admission.

The linker writes code and relocation spools incrementally and patches the
unpublished output file through bounded buffers; it does not assemble a
whole-program IR or executable byte vector. A borrowed immutable runtime context
reuses its exact identity within the command. Authenticated object payloads keep
their validated code spans without copying the code into a second allocation.
Each object's temporary relocation frame keeps its names once and uses ordinal
rows. Symbol lookup groups entries by exact provider and interface identity,
loading one provider claim at a time. Resolved offsets stay only in the current
frame. The linker validates bindings at their relocation rows in original order.
It reports a missing binding with the full name and source location of the first
affected row.
Initial and runtime-support records retain their named form. Frame and name
allocations are bounded by maxima observed by the trusted writer, with local
byte/count checks before allocation. These are extent facts, not resource policy.
A failed object poisons the linker, and arrival order remains unrestricted.
Relocation consumption still verifies the complete recorded extent, physical EOF
and digest before the ELF header is written or the output can be published.

`Linker::new(output, relocations, records)` takes a third scratch `File` for
command-local claims and tables. The driver creates its scratch files as
exclusive mode-0600 files beneath the selected `--store` Directory and
immediately unlinks their names while retaining their open handles. The store
must allow creation and removal even for an unchanged build. The unpublished
output is a regular file managed by the atomic publication path.
The ordinary-source `native::records::Store`
provides insert, replace, lookup and ordered traversal through an append-only
AVL index. The writer constructs the trusted root locator and digest and keeps
them in RAM. Every node and value read checks its exact offset, length and
digest before decoding. Read allocations use maxima observed by the writer.
Child extents, heights, key order and local framing are checked independently.
Insertion retains the authenticated index path, reusing small decoded nodes
within one write. The complete file digest and physical EOF are verified before
publication, including the header and superseded nodes. Any failed public store
operation poisons further use.

Stored claims preserve checked imports, dependencies, export offsets and sites,
including private helper bindings and full generic instance names. Each unit also
stores a small identity record binding its exact name, runtime context and semantic
interface identity. Dependency checks read this record. Imports and relocation
bindings load the complete provider claim. Finish compares every identity
with its full claim in unit-name order and requires exactly one claim, identity
and ordinal table per pushed unit. A separate authenticated ordinal key preserves
the arrival order of source and message table validation. Registry corruption
poisons the linker before ELF publication.

`build-units` also supplies `ImageTables` with a separate private, unlinked
regular scratch file. Source blocks bind their exact starting ordinal, count
and ordered paths. Repeated paths keep distinct ordinals. At most one decoded
source block is cached. Raw trap messages are exact keys in the authenticated
store. Their lexical order assigns codes before display escaping or truncation,
so distinct long messages with equal displays remain distinct.

The final diagnostic data is streamed into the unpublished output. Count and
pointer/length rows are reserved and patched through bounded buffers, followed
by one escaped string at a time. Only runtime support code enters the ordinary
assembler. The linker checks its fixed data exports against the written data
extent.
The table file's complete digest and physical EOF are checked with claims and
relocations before writing the ELF header. `check-units` creates no final-image
table file. Both the slice-based linker API and the unit driver's disk-backed
API use the same validation and streaming path.

Source AST, elaboration and IR storage are released after each unit. The source
frontier includes needed declarations/templates and the standard library.

The native linker keeps one decoded provider, the current relocation frame,
runtime support symbols and bounded I/O windows in memory. The registry and its
index grow in filesystem-backed scratch files. These files can occupy
reclaimable operating-system page cache separately from process RSS.
The manifest, its lexical schedule, selected records, input claims and final
source/message tables grow in authenticated filesystem scratch storage. Manifest
reading retains bounded chunks, the largest lexeme and an authenticated index
path. Definition lookup restores one direct-dependency list. Only adjacent unit
input caches remain resident. Reuse-store accounting streams its authenticated
size index into command-local records. It scans directory entries one at a time
and streams checkpoint rows under the existing writer lock. The persistent
envelope and accounting format are unchanged. Scratch files and reclaimable
page cache remain outside the published-byte quota and process RSS, respectively.

The active unit still retains its exact transitive dependency vector and
selected declaration/template interfaces. These can grow with the dependency
closure of that unit. Record index paths also grow logarithmically with the
number of stored records. Measurements hold the checking frontier fixed to
isolate the removed program-wide retention.
`--stats` reports maxima for definitions, IR functions/types, imported
interfaces, projection bytes and source entries to make that distinction visible.
It also reports the largest flat dependency vector and the count of input-cache
entries sampled after each unit.

The existing store default is 256 MiB. Large cohorts must explicitly provision
enough `--store-bytes` for live interfaces, projections and objects; eviction
is a refusal or cache miss, not permission to trust stale bytes. Unit builds
currently emit original checked IR; optimization flags are rejected rather
than silently ignored.

## Evidence and reproduction

The ordinary gate runs:

- `tools/check-units.sh`: independently checked interfaces, authenticated
  decoding, structural and ownership attacks, including a three-unit destructor
  reexport, canonical span identities and reauthenticated malformed payloads.
  The current focused run refuses 2,809 deliberate mutants.
  Its [dependency controls](../tests/fixtures/unit-dependency/controls.vva)
  also run separately with
  `sh tools/unit-dependency-test.sh target/velvalia`. They change each
  supplemental vector independently in the encoder and compare cold and
  replayed checks of legal nested owners, holder paths, nominal collisions,
  return exactness and destructor binding. Synthetic rows never enter the
  checker. A raw success record for an invalid ordinary body still yields
  the cold diagnostic.
- `tools/unit-native.sh`: 243 native contract cases covering cross-unit
  execution, wrong domains, stale bodies, ordinal tables, bounded spool frames,
  names larger than 64 KiB, unpublished headers on refusal and preserved custom
  traps with exact unresolved-binding locations. Registry controls cover all
  four AVL rotations, replacement and nonmembership at empty/UTF-8/prefix keys,
  duplicate/missing-key poisoning, root/internal/value/obsolete-record changes,
  swapped values, length/UTF-8 damage, truncation, trailing/sparse bytes and
  rollback. The ordered walk covers empty and early-stop visits, exact row
  order and payloads, and an ancestor changed after descent. Native controls
  also preserve source/message validation arrival
  order, allow unused well-formed missing relocation names, reject missing/stale
  declared dependencies despite an independent entry, and report the first
  original unresolved row when provider sorting would select another name.
  Identity records additionally reject malformed framing, context/name/digest
  disagreement, every truncated prefix, invalid UTF-8, trailing bytes, extra or
  missing records and backing-file tampering before an ELF header is written.
  Eighteen table controls compare streamed support bytes, definitions and
  relocation sites with the independent vector encoder. They compare complete
  ELF images and their execution through both table adapters, and check duplicate
  source ordinals, empty/Unicode/escaped strings, display limits and colliding
  truncated displays. Damaged header/EOF/node/value data, cached-value changes
  and poisoned tables refuse before publication. An out-of-range ordinary
  assembler export also refuses.
- `tools/unit-source-test.sh`: cold checking/building, byte-identical warm
  reuse, public/private/method body edits, generic invalidation, exact includes,
  corrupted interfaces, key exclusion, cycles and atomic rejection, plus eight
  snapshot-consistency attacks on both engines, ten disk-retained input contract
  groups on both engines, transitive generic requirements,
  corrupted source projections and failed-publication cleanup. The hard-link
  key attack keeps its key outside the source grant on the same filesystem.
  Successful and refused unit builds must leave no named scratch spools.
- `tools/unit-plan-test.sh`: the literal-parser oracle, semantic refusal order,
  all declaration orders, lexical ready-heap changes, UTF-8/comment/escape/raw
  string boundaries, oversized literals, retained-file mutations and poisoned
  schedule reads. The actual unit commands exercise changed declaration order,
  Unicode paths, warm reuse, attribute refusal, cycle refusal before ENTRY or
  source reads, private-key manifest exclusion and unchanged published output.
  Arbitrary malformed whole-language parser precedence is outside this grammar.
- `tools/unit-boundaries-test.sh`: returned field views, imported destruction,
  narrow authority, fresh implementation linkage and rejected caller mutation.
- `tools/budget-test.sh`: 809 authenticated accounting controls and 11 host
  controls for index restore and checkpoint, traversal, eviction, and tampering.

The size ladder and stranger trials are outside the gate. The ladder records
exact source lines separately from manifest/driver lines, independently checks
generated output, compares fixed body edits and captures external memory,
wall/CPU time, load and frontier counts. A retained successful compile is not
substituted for a failed or unattempted rung.

## Function specifications

Function pre/post clauses survive declaration projection and checked interface
headers. Imported signatures must match their exact predicate graph and clause
order, independently of diagnostic coordinates. Authentication is followed by
structural fragment checking, including for headers whose bodies are absent.
Both omitted and changed imported predicates are rejected. Unsigned literals,
parameter-length observations and result-length observations use distinct node
tags, including their exact values and signature positions. Header admission
independently rejects a length node on a non-view or mutable input.

A same-line body edit that retains the contracts and other exported facts can
reuse the dependent unit. Changing a predicate, length bound or observed input
invalidates that dependency.
Non-host intrinsic summaries and source projection identity remain independent
invalidation inputs; line movement may conservatively invalidate a unit too.
Type-generic free-function templates preserve authored clauses with their body in
the authenticated source projection. Consumers independently lower and check
each demanded instance against its resolved signature. A template contract edit
invalidates consumers, even if the provider has no demanded instances itself.
Exact implementation/object keys retain current clause coordinates, and runtime
guards always execute in the linked callee definition. Coordinate-free checked
meaning retains predicates but ignores their positions.

`tools/spec-contracts-test.sh COMPILER` covers both engines, forged encodings and
authenticated imports, with unit reuse/invalidation and query controls in
`tools/spec-contracts-units-test.sh`.

The authenticated sealed-owner record also associates a declared invariant
with its member identity and a digest of the checked predicate. The digest
binds the comparison, integer width and signedness, literals, and ordered
private field selectors. The optional `INV1` section of `VVAUNIT7` records
this association by projected sealed type slot. A consumer may use the
admitted intact value and call its checked owner methods. It cannot open
the private predicate or reuse a declaration with a different association.
See [mutable sealed invariants](ir.md#mutable-sealed-invariants).

## Real compiler checker partition

The Track E1 fixture in `examples/compiler_check_units` stages the actual
IR/transport modules and pure checker under explicit unit roots. Run
`bash tools/compiler-check-units-test.sh target/velvalia` after bootstrap.
The production checker is not replaced by a reduced fixture. Its admission
and proof facade has explicit empty host ceilings.

Source projection retains the authored derive declarations. A sealed nominal's
nongeneric derive bodies link from the defining unit through ordinary checked
exports. The linker binds builtin derive methods by operation and canonical
receiver type. A client-specialized derive has the client's principal and
cannot open a sealed representation. Independently lowered generic destructor
identities retain the canonical owner origin.
Canonical ordering of those generic bindings makes the same specialization
link across distinct unit elaborations.

With `--stats`, `VELVALIA_UNIT_DETAIL` reports a unit's selected identities,
actual admitted local body count (zero for reused units) and object digest/key
and code size when available. `VELVALIA_UNIT_AUTHORITY` reports the declared
and reachable host operations of defined bounded functions. These receipts
are observations, never inputs to admission. The digest instrumentation
includes encoding the object in the measured run.
