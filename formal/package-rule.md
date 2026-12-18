# Checked package rule for owned generic families

## Production judgment

The production rule is broader than the bounded Lean model described below.

The single checker admits an owner template at abstract T:Owned. Owned means
sized, no reference leaves, no must-consume obligation; client-defined Drop
and cleanup effects are permitted. Ordinary sized owning capability leaves are
allowed; references, guards, unsized types, callable values and dyn values are
outside this first slice. Recursive aggregates must satisfy the same constraints.
T is affine and opaque even to the owner.
The affine sealed family has one private T, Vec<T> or prelude Option<T> field
and any number of private scalar fields. It has no custom Drop.
Its brand (owner principal, family key) lies outside the parameter quantifier.
Each application also binds its actual type. Reexports preserve this brand;
distinct families of the same owner do not unify.

```
P; T:Owned |- B : S
Gamma contains authenticated (P,F,operation,T,R,B,S)
Gamma |- A : Owned
sigma(T)=A; sigma(R)=F(A)
Gamma |- C corresponds to sigma(B,S)
-----------------------------------
Gamma |- instance(C) : sigma(S)
```

Correspondence binds signature, locals, instructions, literals, places, type
map, contracts and return origins. The untrusted producer specializes the
abstract transfer schedule directly, retaining move reads and exact cleanup
rows even for a Copy actual. No read-mode or cleanup equivalence is assumed.
Every nonparameter type definition is checked after substitution: primitives
map to their canonical slots, scalar auxiliaries retain their definitions, and
the concrete family retains its full sealed, affine declaration and has no custom
Drop. Option<T> derives Copy for a Copy actual. One application cannot occupy two nominal slots. Non-Copy duplication
is refused. Copy plus a custom destructor is refused by the ordinary structural
checker before package binding, including on warm replay. Cleanup selects actual
destructors and effects. Only certified
operation frames get the owner's family privilege. Client and destructor
bodies retain their own principals.

Operations can move T, borrow the family, index its vector and return a shared
reference inside Option. The ordinary checker validates every declared return
origin and the concrete caller's loan. The optional direct callee is a single
leaf body. Both abstract bodies pass the ordinary checker. The leaf runs with
the parameter and family representations denied. Concrete correspondence
checks the callee's complete substituted rows and every call target. Concrete
cleanup can call the actual type's admitted destructor under its own principal.

A lifetime-only sealed Reader uses the existing first-order unit and loan
judgments. Its slice and cursor have a concrete layout, and its owner can
mutate the cursor through an exclusive receiver.

## IR and unit API delta

A two-parameter family has one private direct field per binder in declaration
order. The rigid slots are distinct. Concrete actuals may coincide, with both
positions retained in the application seal. The template checks tuple field
order before substitution and correspondence checks every mapped field.

A one-parameter template can require a shared Ord comparator in its helper.
The concrete comparator is selected from the matching helper call row.
Its checked closure has no family access. The checker proves the result for
every integer order class or every pair of tags in the supported fieldless
enum domain. See [the IR contract](../docs/ir.md#checked-owned-family-packages)
for limits and supported operations. The bounded Lean judgment below still
covers the one-parameter transfer case.

A typed package envelope extends checked unit IR around its monomorphic
Program projections. The existing .vvair rows describe those projections.
Raw controls parse them and pass untrusted descriptors to the same kernel.
An empty nominal is a parameter only inside a validated descriptor.

```
PackageTemplate {
 family:String, operation:String, parameters:Vec<usize>,
 representation:usize, function:usize, program:Program
}
PackageInstance {
 provider:String, family:String, operation:String,
 arguments:Vec<usize>, representation:usize, function:usize,
 types:Vec<usize>
}
```

Template slots index its self-contained Program; instance slots index the
consumer. The types vector maps every template type. Provider selects an
authenticated immediate interface; the original principal comes only from
its admitted Package. An interface exposes packages as `{ owner, template }`.
Owner admission compares the full family declaration across its operations,
normalizing only the bound parameter/representation slots and stable family name.
It retains declaration flags and private field names, so disagreements refuse
before any consumer binds an instance. Admission also validates contract encoding
before constructing the admitted Package.

`check_unit_with_packages` takes name, input, program, imports, function_exports,
type_exports, templates, instances, package_exports, previous. package_exports
is an array of stable operation keys explicitly exported or forwarded.
Existing unit APIs provide empty package metadata. Concrete application seals
preserve the family key and actual type through import and projection.

## Reuse and execution

Stored encoding authenticates complete template bodies. Public/link identity
includes family and operation contracts, excluding private template bodies.
The operation contract includes a syntactic cleanup(T) upper bound whenever
a typed Drop or DropIf row can clean the parameter, its owning container or its family shell. The
consumer semantic key binds that contract, actual Copy/Drop/cleanup facts and
all ordinary client rows; full concrete effects are derived afresh.
Every instance admission freshly checks representation, correspondence and
concrete ownership/type constraints before deciding semantic reuse. Current
concrete effects are then derived and checked before either a fresh or reused
admission returns. Cleanup effects remain conservative: a moved family shell
can retain T's destructor effect obligations even when it owns no payload. Only certified instance
bodies can be erased from the consumer semantic key; contracts and ordinary
client rows remain. Copy, Drop, cleanup and effect facts remain bound. The
native key retains actual specialized code and fresh concrete layouts.

A private template edit must preserve client body admission, re-emit changed
code and agree with a same-path empty-store build. The package-aware linked-unit
interpreter used by `src/package_rule_main.vva` obtains its permission table from
`unit_bindings_with_packages`. This route runs correspondence and concrete
instance-body checking before interpretation; it is not independent of those
kernel checks. Each frame's function ID selects its principal and optional exact
family application and concrete Option envelopes. The selected envelopes must
be valid Option rows and cannot alias the opaque actual. The helper retains
its local principal. Calls, destructor entry and reentry select the callee's metadata; return
restores the caller frame. Whole-value structural cleanup needs no representation
privilege. These permissions have focused executable controls, not a general
recursive-call or unwinding proof.

The source acceptance comparisons use native unit builds and the existing
whole-program `--engine interpreter` route, which has no unit-principal table.
The ordinary raw unit-pair CLI still uses `link_provider` without package
instances. Package-frame isolation evidence therefore comes from the raw linked
control harness; source output parity does not establish that isolation. Native
code remains the ordinary trusted backend's output from admitted concrete IR.

## Bounded Lean judgment and falsifiers

`PackageRule.lean`, `PackageRows.lean` and `PackageControls.lean` prove a smaller,
normal-return transfer judgment. Certified accesses equal the full declared
`(principal, family)` brand. Ordinary clients carry an explicit list of permitted
full brands; a nearby certificate adds no permission to that list. A single-payload
token machine proves conservation, at most one destruction and no destruction
of a normally returned payload. The combined `Admission` judgment has decoded
inhabitants for make and take at i64, an affine Item, and a client-Drop Item,
as well as the private scalar edit. These are transfers of an actual with Drop;
they do not execute its destructor in Lean.

Run `bash formal/check-package-rule.sh` with Lean 4.19.0 after changing the
package fixtures or their IR format. The script quotes each file and the
descriptor table afresh, then checks the proof and its axiom dependencies.

The decoded template predicate requires the make/take-shaped signature and a
successful normal token return. It no longer assumes `destroyed == 0` separately:
that conclusion follows from token conservation and the normal-return premise.
Production templates that destroy T and return another value, or destroy T and
trap, are outside this predicate. The general token machine can account for one
destruction, but that is not a decoded theorem for arbitrary Drop bodies.

The proof boundary is explicit:

- **Rows and control flow.** Complete selected fixture files and descriptors are
  consumed; unknown rows are refused. The admitted template decoder supports
  straight-line scalar/record rows, not production If/Else/Loop/Break, unary or
  float execution. Scalar tokens are retained without proving scalar semantics.
- **Seal membership.** Each owner template ends with one
  `seal-members TYPE FUNCTION` row. Both slots must match the descriptor and
  select a sealed type and a function with a body. The imported-family clients
  in this fragment cannot declare local members.
- **Declared versus authenticated identity.** Lean descriptors supply the brand
  used to label accesses. Its Instance record has a declared brand, whereas the
  production PackageInstance obtains the original owner from authenticated
  provider exports. The renamed declared-owner/family mismatch controls prove
  descriptor consistency, not authentication or export visibility. Facade and
  third-unit authentication are executable kernel controls.
- **Actual facts and declarations.** Copy and destructor-target summaries come
  from the restricted fixture graph. Reference paths are refused and the grammar
  has no must-consume declarations, so `Actual.views` and `Actual.mustConsume` are
  fixed false on successful decoding; `effects` is empty. These fields do not
  prove the production qualifier/effect analyses. Schema checks shapes, Copy,
  seals and primitive indices, but erases parsed record field names and has no
  must-consume flag. Production's full substituted Type equality is stronger.
- **Primitive table and quotation.** `canonicalPrimitiveCount` is pinned to the
  seven entries of `src/ir.vva::primitives()`: (), bool, i32, i64, usize, u8, f64.
  Changes require updating the constant and fixture headers. `QuoteIR.lean`,
  which turns fixture bytes into Lean strings, and agreement with the production
  primitive table are unverified source-to-model obligations.
- **Exposure.** Private-edit controls establish current correspondence, changed
  rows, unchanged explicit exposure including the cleanup bound, and stale-row
  refusal. `exposure_judgment_transport` is named equality bookkeeping; it does
  not establish production cache-key adequacy. The identity reexport helper and
  the unused reuse-premise theorem were removed.

Only propext and Quot.sound are permitted axioms. Trusted obligations still
include production decoding/comparison, authentication and collision resistance,
semantic-key construction, ordinary ownership/type/effect checking, concrete
layout/linking, and both execution engines. This is not a general CFG, arbitrary
behavioral, destructor-execution or native-refinement theorem.

Executable refusal controls cover foreign construction/projection/matching,
forged provenance, changed instructions, non-Copy double use and family merging.
Positives cover client Copy/Drop, third instantiation, facade reexport and both
engines through the routes above. Stale warm code falsifies the implementation.

Concrete owner-local factories and imported operations use the same checked
application identity. The source controls exercise a factory returning a
specialized family through an authenticated interface and a consumer borrowing
from the result. Private field additions exercise semantic admission reuse and
native object selection against an empty-store build.

The decoded Lean theorem covers the original make/take transfers. Borrowed
results, containers and helper correspondence currently have executable
controls. Trait witnesses, explicit callbacks, dyn and unspecialized execution
remain outside the production package rule.

## Optional Rust comparison

At `bb4bc3ae` the native unit suite exercised three package source groups
with five owner types and thirteen public functions. None reached the
optional Rust comparison. Among adjacent library workloads, collection
ordering already had five witness-marked conformance files and consuming
arrays had one. The package gap spanned ownership, loans and trait bounds
across a separately compiled client.

Run `bash witness/packages.sh target/velvalia rustc` after bootstrap.
The [witness](../witness/packages.sh) uses all three source fixture groups
from the [unit suite](../tools/package-rule-test.sh). Rust compiles the owner
as a separate library with private fields, removing only the `sealed` keyword.
The client uses an output adapter for `World` and `Stdout`. Rust at optimization
levels 0 and 3, the linked unit image and both engines running the exported
whole-program IR must match the same exact output, including destructor bytes.
The trapping destructor must fail before the client prints a value, at the
same source line with the same message. The linked entry can report the trap
only through its `Stdout` grant. Rust and velvalia have distinct exit codes.
The clients exercise Vault transfers, Reader and Stack loans, Winner comparisons
and Duo binder order. Six negative edits compare located move, loan, bound
and type errors at the owner or client.

The private edit changes one literal in `Winner::choose`, switching from the
maximum to the first argument. The unchanged client must print `42 -42 7`
after printing `42 -17 7`, with zero client bodies rechecked. The warm
executable must equal a fresh build byte for byte. Editing the ordinary
`max_of` helper itself would invalidate the client's body checks. An unused
literal would hide stale code from the output comparison.

To reproduce the stale-image control in a scratch copy of the script, insert
`if [[ $name == first ]]; then cp maximum.elf first.elf; fi` immediately
before `observe "$name-linked"`. The first build passes and the substituted
image fails at byte 5 of line 1.

Rust checks shared behavior. Seal privileges, correspondence and cache
validity remain velvalia obligations.
