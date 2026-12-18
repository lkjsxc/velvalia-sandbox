# Generic owners: D1 decision and bound-operation provenance

## Result

The bounded first-order candidates did not deliver the slice-4 acceptance
combination on base `3fee333cf`. Under the assignment's stopping rule, **D1
moves to a checked type-parameter/package rule in the one checker**. This
change records the deciding programs and proves the existing bound-operation
rule. It does not enable a sealed `Vault<T>`, mint privileged instance
annotations, or implement the package proposal.

This is an engineering decision over the candidates below, not a theorem
that every possible first-order architecture is impossible. Independently
admitting concrete owner instances remains possible in principle. A
header/body split could admit the client's type/destructor interface first,
the concrete owner instance next, and the client body last, breaking the
dependency cycle and permitting consumer reuse.

That split alone does not establish why a generated body may use the original
family's owner principal. Trusting the elaborator's instance-origin claim
would enlarge the trusted boundary; checking its correspondence to an
authenticated template requires an explicit specialization judgment. Full
per-instance body checking still needs that provenance evidence. A package
can check the template's ownership and cleanup once under abstract T and
validate each concrete specialization; the first-order instance route would
also repeat the concrete body check. This is the reason to prefer the package
judgment here, rather than the DAG failure by itself. A header/body split is
an orthogonal admission arrangement that either route may need. Trusted code
size and checking-time differences have not been measured.

## The smallest program

The owner writes:

```rust
pub sealed struct Vault<T> { value: T }
pub fn make<T>(value: T) -> Vault<T> { Vault { value } }
pub fn take<T>(value: Vault<T>) -> T { value.value }
```

The consumer writes `take(make(42i64))`. The sealed owner is refused at its
declaration with `E_SEAL`; removing only the seal admits both engines and
returns 42. The unsealed generic also works through a third-unit reexport.
Reexporting the sealed generic preserves the refusal.

The smaller supported control has a nongeneric sealed `Vault`, exported
`make` and `read`, and a public `adapt<T>(value: &Vault, tag: T)` that
calls `read(value)`. This already has an authenticated binding. Its local
adapter keeps the consumer's principal; entry into the imported operation
uses the original owner's principal. Making `read` private is refused,
including through a public generic call chain and a third unit. Adding
another owner-name attribute would not improve this rule.

## Candidates and falsifiers

| Candidate | Executed observation | Decision |
| --- | --- | --- |
| A client instance inherits the source template's owner name | A local raw function named `owner::adapt<u8>` is refused at its field read by `E_SEAL` and independent `M_SEAL`. A proper call to the authenticated `owner::read` returns 42. | Keep operation binding. A producer-supplied name cannot authorize representation access. |
| Retain an owner body at an abstract type using only today's ordinary import map | A checked owner with empty affine `T` and `Vault<T>` imports and runs with that exact type. Changing the client `T` to a field-bearing type refuses with `E_UNIT imported type differs from its authenticated definition` on both binding routes. | The ordinary map is identity-preserving remapping, not type substitution. |
| Keep the generic instance local and hide its private body in the semantic cache key | A same-line edit from `read(value)` to `read(value) + 0i64` changes the client's admission and gives `checked=2 reused=0 emitted=2`. A following `+7` edit gives 49, warm and cold. | Erasing the body without independent instance admission would bypass checking of changed instructions. |
| Instantiate a concrete owner-side unit, then import its operations | With a client-defined `Item` and `Drop`, the client needs the instance's `make/take`, while the owner instance needs the client's authenticated `Item` and destructor. The actual two-way manifest refuses `E_UNIT_SOURCE unit dependency cycle`; the pure unit API also rejects a transitive self-import. | A header/body split or boundary-preserving group could break the cycle. It must still authenticate the generated body's right to the original owner's principal; the DAG change alone is not instance provenance. |
| Retain an authenticated abstract skeleton and validate type/callee substitutions | Not implemented after the stopping decision. Replaceable type slots, admissible arguments, family identity and specialization correspondence would all need checked definitions. | This is a polymorphic instantiation judgment in the trusted boundary, even if its concrete executable bodies stay monomorphic. Count it as the package direction, not an owner-tag shortcut. |

Naively collapsing the dependency cycle into one ordinary unit loses the
requested boundary. The same four raw construction/projection/matching
controls check and return 42 when their linked image is admitted and run
under one principal. Their separated forms refuse at the selected foreign
access. These twins also establish that ordinary typing errors are not the
reason for the seal refusals. A future group admission rule would have to
preserve distinct principals; this observation does not rule out that design.

The current rigid verification program is not an executable certificate.
`src/elaborate/generic_check.vva` uses empty affine placeholders, source-side
trait assumptions and, for assumed calls, trap stubs. Those artifacts are
discarded. A checked concrete instance must account for actual Copy,
destruction, loans and effects. The controls remove Copy from a client
element used after transfer and observe `E_MOVE`; a non-Copy element with
custom Drop reaches its destructor on both engines.

The third-unit tests distinguish the original owner from the immediate
facade. The pure API control checks authenticated interface restoration,
withholds an owner operation from the export set, and refuses owner-looking
local code after reexport. Raw `--unit-provider` exports every definition of
its closed provider, so private-helper refusal is tested through source units
and explicit `check_unit_with_exports`, not inferred from that convenience CLI.

## Reuse observations

These are ordinary source-unit builds, not changed counter labels. All
observed outputs also run through the whole-source interpreter. Raw controls
separately exercise the interpreter with unit origins.

| Build | Checked | Reused | Emitted | Output |
| --- | ---: | ---: | ---: | ---: |
| Initial bound-adapter build | 2 | 0 | 2 | 42 |
| Unchanged build | 0 | 2 | 0 | 42 |
| Nongeneric private representation/body edit | 1 | 1 | 1 | 42 |
| Same-result generic adapter body edit | 2 | 0 | 2 | 42 |
| Generic adapter behavior edit | 2 | 0 | 2 | 49 |
| Empty-store build after either generic edit | 2 | 0 | 2 | 42 / 49 |

The nongeneric edit changes a stored word into a stored half and adjusts the
owner operations. Its consumer reports zero checked bodies. The generic
edit preserves source line count and public signatures but changes actual
client-emitted instructions. The harness compares each edited warm image and
the consumer's native object key, object digest and code size to an
empty-store build at the same source paths. They agree. This establishes
current freshness for these inputs; it does not establish generic semantic
reuse.

## Neon's package rule for the same program

The family must have one stable identity shared by both operations and all
reexports. A convenient schematic signature is:

```text
exists V : Type -> Type.
  forall T : OwnedType.
    make : T -> V(T)
    take : V(T) -> T
    model : Ghost(V(T)) -> Model(T)
    law : forall x:T. take(make(x)) preserves x
```

The family existential is outside the type quantifier. Independently unpacking
two fresh existential types for `make` and `take` would fail to establish
that they describe the same private state. The actual signature also needs
explicit normal-return, failure, cleanup, ownership, loan and effect
obligations; the notation above does not silently make every `T` Copy or
destructor-free. `OwnedType` is only a formation constraint: make/take need
no Copy bound. Concrete instantiation must bind the actual type's nominal
identity, conditional Copy facts, destructor operation and relevant loan/effect
obligations to its authenticated interface. The owner's access to the Vault
field does not grant access to a sealed actual type's own fields.

For the concrete owner, the package introduction checks the same body by
hand:

```text
owner package Vault:
  V(T) = record { private value : T }
  make[T](x) = construct V(T) { value = move x }
  take[T](v) = move v.value
  model(v) = the ghost model of its one owned element
```

Package introduction allows the owner to construct and select its private
field, checks the body under an abstract parameter with its actual declared
constraints, and binds the joint law to that one family/model. Package
elimination gives a consumer `V(i64)`, `make[i64]` and `take[i64]` while
keeping the field unavailable. A reexport carries the same family brand and
original operation bindings. A private field rename or helper rewrite can
preserve the abstract client contract after the revised owner package is
proved.

It would admit the Vault program and whole-value transfer for appropriate
owned elements. It would refuse client construction, projection or matching
of `V(T)`, a forged family/operation origin, an actual type violating Copy
or loan requirements, copying a non-Copy element, omitting required cleanup, or silently discarding
a must-consume element.
A private helper remains private; specializing an authenticated owner body
could use it internally only through the package's checked operation graph.
Calls from arbitrary consumer code would not acquire that privilege.
Behavioral consistency additionally needs the shared law: opacity alone
does not exclude two incompatible readers.

The trusted addition is concrete: type-parameter formation, constraints,
substitution, a stable nominal family identity, package introduction and
elimination, and owner-scoped operation provenance. To keep monomorphic
emission untrusted, a correspondence or translation-validation rule must bind
each selected instance to the admitted package, including callees, Copy,
cleanup, loans, effects and native layouts. No such rule, package checker,
joint-law replayer or performance result is claimed here.

Neon's ten-type/O(1)-law-check and trusted-line-count falsifiers remain
unmeasured. This probe has no generic law certificate to replay. A finite
empty-placeholder proof cannot be counted as one parametric proof for
arbitrary actual types. The single small semantic boundary remains the
requirement; the proposed package rule belongs inside it.

## Mechanized provenance and exact controls

`GenericOwners.lean` proves imported-origin preservation, local-origin
selection, irrelevance of a caller's claimed principal, reexport preservation,
callee-frame entry, restoration of the caller on return, and the absence of
representation privilege in every admitted adapter row. It composes with
`UnitSeal.linked_forbids_foreign`, which covers nested field paths.
`changed_type_refused` states the limitation of exact first-order type
matching; it is not a no-go theorem for all possible generic mechanisms.

`GenericOwnerRows.lean` first requires the existing complete raw-pair decoder
to accept all type declarations, signatures and instruction rows. It then
retains exact direct-call and bind target IDs, resolves bodyless imports by
their full fixture signatures, and assigns every local definition the
consumer principal. The decoded table distinguishes the actual owner
operation from a local adapter even when both names start with `owner::`.

`GenericOwnerControls.lean` quotes the complete raw files and case inventory.
It checks the actual targets, a third instantiator, a reexport, construction,
destructuring, matching, a forged owner name, an out-of-range callee, the
binding target of an indirect callable, and the abstract/concrete type-map
pair. The proof
allows only `propext` and `Quot.sound`; there are no additional axioms.

Still trusted: production correspondence of the small decoder/model;
authentication and collision resistance; the selected manifest and original
owner binding; ordinary IR typing, ownership and effect checking; full
interpreter behavior; and native emission/linking. The frame proof models
the stated dispatch rule, not the interpreter's complete implementation.
The provenance proof does not prove a Vault behavioral invariant,
parametricity, universal law scaling or native observational equivalence.

## Reproduction and next steps

```sh
sh tools/bootstrap.sh
VELVALIA_GATE_JOBS=4 bash tools/generic-owner-probe.sh target/velvalia
LEAN=/path/to/lean-4.19.0-linux/bin/lean bash formal/check-generic-owners.sh
```

The execution harness prints its retained evidence directory. Source/raw
inputs are in `tests/fixtures/generic-owners`; the pure checker/import controls
are in `src/generic_owners_main.vva`. The existing scoped unit suites and
eight formal/obligation gates remain independent qualifications.

1. Specify and review the bounded type-parameter/package judgment inside the
   single checker for exactly this `make/take` family. Include the
   client-owned Drop type and the shared family identity from the start.
   Begin with ownership, provenance and instantiation; ghost models and joint
   law certificates are a separate behavioral layer, not prerequisites for
   these three operational goals.
2. Bind concrete specialization and semantic/native reuse to that judgment,
   then rerun the three headlines and compare trusted code. Measure ten-type
   law scaling when joint-law replay exists. Decide whether client-owned
   actual types need a header/body arrangement independently of the checked
   specialization rule; the arrangement does not replace that rule.
