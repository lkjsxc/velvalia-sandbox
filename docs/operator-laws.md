# Client-required operator laws — design only

Operator traits provide checked signatures and ordinary calls. This slice does
not add law syntax, algebraic assumptions, proof discharge or a new trusted IR
rule. The [gap census](../tests/gap-census/README.md) motivates client-required
laws independently of operator syntax.

## State the proposition over a model

A client could require a bitset provider's `BitOr` to be idempotent and
commutative. The proposition should name an abstract set model, the invariant
relating each admitted value to that model, and model equality:

- For every admitted model value `x`, `union(x, x) = x`.
- For every admitted pair `x, y`, `union(x, y) = union(y, x)`.

These statements concern the selected provider and its observations. They
must not rely on an unrelated overloaded equality operation or duplicate an
affine runtime value to manufacture evidence. Ownership-preserving execution
and model-level repeated variables are distinct obligations. If a provider
stores capabilities or observable state, the law must also specify effects,
resource consumption, failure and the observer establishing equality.

Associativity of `Add` needs a closed result family, such as `Output = Self`,
and an explicit domain and failure model. Checked integer addition is partial:
for signed maximum `m`, `(m + 1) + (-1)` traps while `m + (1 + (-1))` succeeds.
Floating addition can differ by rounding under regrouping. A law over
nontrapping integers must prove both parenthesizations and their intermediate
values defined on its domain. A trait called `Add` is not sufficient evidence.

Assignment traits are independent contracts. A law about `BitOr` says nothing
about `BitOrAssign`, whose implementation can differ. A client needing both must
separately require the relation between the old destination model, the RHS
model and the new destination model, with explicit trap-time behavior.

## Bind discharge to the selected checked program

Future admission should bind each client requirement to the canonical trait
and method declaration, receiver and RHS applications, associated output,
selected implementation and checked function/import identity. Bind proof
evidence to the exact proposition, domain, model, authority promises, return
origins and provider body or admitted refinement discharging it. A reexport or
same-spelled function cannot substitute for these identities. Direct primitive
instructions and generic calls into primitive trait implementations are
different execution forms; connecting their laws requires an explicit
refinement, not a spelling-based equation.

A required universal law must be discharged before publishing a replacement
linked image. A runtime guard on one invocation, successful sampled executions,
or a proof for a previous provider cannot discharge it. This follows census
slice 1's client-required admission direction; the present implementation
neither supplies nor relaxes that machinery.

## Deciding experiment

Use the bitset corpus's exact client and a correct union provider. A mutant that
implements `BitOr` with XOR still returns `42` for the corpus's disjoint input
sets. It violates idempotence whenever the set is nonempty. With a client
requirement for idempotence, the correct provider must publish and the XOR
provider must refuse before replacing the previous executable, even though
both pass that smoke input. Reusing the correct provider's proof, changing the
required proposition or import slot, and deleting discharge must also refuse.
Run executable observation controls on native and interpreter routes; neither
route's sampled agreement is the universal proof.

## Proposed next two steps

1. Extend RHS expressiveness through ordinary source equations: general trait
   parameter defaults and explicit heterogeneous applications, then source
   region recipes for borrowed RHS values. Preserve exact definition-site
   selection and refuse incompatible RHS/output types and escaping loans.
   A stale or same-spelled RHS application selecting another impl falsifies the
   extension; the checked IR boundary should remain unchanged.
2. Implement the smallest client-required bitset law admission experiment above,
   using the existing law/proof direction. Refuse the smoke-passing XOR provider
   and stale proof substitutions before publication. Broaden from this case
   only after model, effect, totality and provider binding are explicit.
