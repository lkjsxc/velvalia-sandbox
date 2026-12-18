# Const nominals and checked dimensions

Run `target/velvalia test tests/conformance/const_nominal --jobs 4`.
The normal full gate discovers this directory. The unchanged census inputs
`tests/gap-census/desired/15-matrix.vva` and `31-matrix-flat.vva` are the complete
workload controls; both expect 42 in check/build/native/interpreter reproduction.

The source cases cover inferred and explicit nominal const arguments, mixed
const/type enums, equal storage with distinct nominal identities, AddAssign,
matrix multiplication and assignment, rigid definition rejection even when
sampled dimensions coincide, and checked product normalization and overflow.
Standalone zero lengths are legal; `zero_shape` supplies a zero dimension to a
nonzero shape and must refuse. Product factors are not inferred from a number.
Other arguments may determine them in either order, and a generic length can
capture the complete product.

Products normalize multiplication and parentheses only. All nonzero factors
must fit usize when multiplied, including when a zero factor is present.
This deliberately prevents zero from hiding overflow. General symbolic
products in impl selection patterns remain a named refusal until coherence
and selection implement the same equations. Literal products and a normalized
single parameter have ordinary identity. The restriction applies after alias
and type-default expansion; explicitly overridden defaults do not participate.
The default-pattern controls cover hidden receiver/trait products, folded and
singleton defaults, overrides, and overflow after default substitution.

The raw IR controls have valid passing twins. Nominal call/assignment/callee
mutants keep identical layouts but change type identity. The array-field mutant
keeps a valid five-element array and supplies it to a field requiring six.
The existing independent checker rejects these with E_TYPE; it does not parse
source const names or authenticate a new symbolic arithmetic proof.

The existing `tools/const-generics-test.sh` also covers product operand queries,
exact checked rename, mismatch rollback, and execution on both engines.
Rust-witness comments mark the common subset; symbolic generic products are
intentionally beyond stable Rust and have no passing Rust-witness annotation.
