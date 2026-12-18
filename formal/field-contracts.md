# Field-path contracts and unit owner opacity

Design note for the first proposed IR change. This slice changes no IR. A path to a value in an entry snapshot and a path describing the referent of a returned loan answer different questions. Keep their typing and operational rules distinct.

## Snapshot rule

Start with a parameter or its permitted shared dereference, followed by declaration-order fields of plain structs, ending at a scalar already admitted by the predicate language. The checker can derive every intermediate type and the terminal scalar width and signedness from the checked interface. Reject an invalid field before interpreting a predicate. Exclude cells, heap traversal, dynamic indexing, union or variant selection, methods and side effects from this first rule. Each needs its own observation rule. Preserve the existing arithmetic, overflow and trap behavior of scalar predicates.

Evaluate the path against the function's entry snapshot before the body can mutate storage. Store the scalar result with its type for use in a postcondition. The first proof should commute projecting that path with binding the actual arguments to the callee frame. A second proof should show that later legal mutations cannot change the saved observation. A numeric equality between two snapshots gives no storage identity, reference origin, alias exclusion or permission to read either location later.

The first field-path delta is entry-only. An old/new contract such as a push growing a length by one also needs an exit observation for an exclusive referent. Observe through the exclusive loan as it returns to the caller, after the callee's last write. Prove that both observations concern the caller's same allocation incarnation. The storage-identity obligation in `Scope.scoped_origin` supplies the shape of that link; the write, exclusive reborrow and exit observation still need semantics.

## Owner rule

At a separately checked unit boundary, identify the declaring unit through the authenticated interface and its checked type/member identity. Check privilege at every path segment and every operation the proposed abstraction reserves, including construction or replacement if either can break its invariant. A visible outer field containing another unit's type gives no privilege to traverse that type's opaque members. An exported predicate on an opaque type needs an explicit public observation whose implementation the owning unit verifies, or a refusal. A source name, numeric type index, raw IR annotation or nominally identical type from a different unit cannot supply the authority. Monolithic IR with no authenticated owner context cannot establish an owner-only claim.

Monomorphization must preserve the declaring unit of each specialized type and member in both the IR and its authenticated interface. A consumer that instantiates an imported generic opaque type keeps the provider as its owner, including for nested specialized members.

For separate checking, state both obligations. The provider's checked body establishes its exported observation or invariant on the applicable exits. The consumer uses only that authenticated contract, with an explicit precondition at each call or privileged operation. A changed provider body can preserve the caller proof when the new body still establishes the same contract. A changed field identity, type, visibility, owner or contract semantics can invalidate the proof even if a predicate's spelling and final scalar type stay identical.

## Small acceptance test for the delta

| Change one thing | Required observation |
| --- | --- |
| Make a legal mutation after taking the entry snapshot | Postcondition still sees the entry value on both engines. |
| Swap two adjacent same-typed fields with different meanings, including inside an imported nested type | Interface/evidence comparison binds the declaration identities and typed path through every segment. Stale evidence is refused or rechecked. |
| Replace the authorized owner with an unrelated unit declaring the same visible names | The imported owner-only operation or nested inspection refuses. |
| Return an unrelated loan with an equal scalar at the same path | Value equality does not discharge the existing returned-origin check. |
| Change only an internal provider body | Recheck that body. The caller may reuse its proof when the provider still establishes the identical imported facts. |
| Instantiate a provider’s generic opaque type in a consumer, then attempt an owner-only field read there | The consumer-side read refuses. Specialization preserves the provider’s declaring-unit identity in the IR and authenticated interface. |

Before landing, specify the text, binary and authenticated unit changes together, give the independent interpreter rule and show a passing twin and hand-edited whole-IR refusal. Bind cached evidence to the contract semantics and the participating interface identities. No change to the compiler, caches or runtime is proposed in this branch.
