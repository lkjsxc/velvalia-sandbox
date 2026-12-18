# Language

velvalia has a Rust-shaped surface over independently checked monomorphic IR.
Programs both compilers accept behave the same. [Status](status.md) records gaps;
[IR](ir.md) defines the admission boundary. Executable reference examples live in
[tests/reference](../tests/reference/), with expectations checked by the native gate.

## Scalars and evaluation

| Form | Meaning and lowering | Rejection or rewrite |
| --- | --- | --- |
| Integer literals/types | Unsuffixed literals default to i32 after constraints propagate. Signed/unsigned 8/16/32/64/128-bit types, usize and isize remain distinct. Signed minima, radix and suffix rules apply to patterns too. | An out-of-range literal or conflicting fixed type is E_TYPE; choose a wider type or explicit cast. |
| Integer operators | Checked arithmetic, with the 128-bit source debug-mode policy below; wrapping_add/sub/mul operate modulo the receiver width. Source checked_add/sub/mul/div/rem return Option for all twelve integer types. Checked division and remainder return None for a zero divisor or signed minimum divided by -1. Operands execute once, receiver before argument. | Checked overflow traps R0001. Wrapping/checked methods require matching operand types. |
| Shifts | Ordinary and compound shifts accept independently typed integer counts. Checked shifts validate sign and width before narrowing; release shifts involving a 128-bit operand mask the count as described below. | Invalid checked counts trap R0001. |
| Primitive references | Arithmetic, bitwise and unary operators forward one shared reference to a scalar. | Further indirection requires explicit dereferencing. |
| bool and char | Distinct types; char is a four-byte Unicode scalar, ordered by scalar value. Cast char to integers or u8 to char; char::from_u32 returns Option. | Surrogates/values above U+10FFFF reject; other integer-to-char casts and character arithmetic reject. Use from_u32. |
| f32 and f64 | Exact decimal rounding selects the written suffix or contextual float type. The fallback is f64. Finite literals include decimal forms with an empty fractional part, such as `1.`. Arithmetic canonicalizes NaNs. Negation flips the sign bit. | Overflowing literals reject. Construct special representations with `from_bits`. |
| Float `from_bits` and `to_bits` | Preserve every bit, including signed zero, signaling state and NaN payloads, through checked `u32`/f32 and `u64`/f64 operations. | Incorrect argument types or counts reject. Numeric conversion uses `as`. |

Expressions execute left to right; logical operators short circuit. Assignment
and primitive compound assignment evaluate RHS before destination/index expressions,
then compound assignment reads the old value. Each operand executes once. Empty [] needs an element type: use a [T; 0] binding, or &[0u8; 0] for &[u8].
Traps terminate without cleanup or recovery; there is no unwinding.
Cases: [scalar bits](../tests/reference/scalar_bits.vva), [evaluation order](../tests/reference/evaluation_order.vva).

### Overflow at direct calls

A straight-line direct call with exact integer arguments can fail source
checking with `E_OVERFLOW`. The diagnostic locates the call and identifies the
callee operation, its operand values and its result type. Literals, const
items, local copies, integer casts and exact arithmetic can supply those
values. The check follows the selected arm of a comparison guard in an
available scalar body. It covers checked addition, subtraction and
multiplication on integers up to 64 bits.

An unsupported operation clears the caller's known values. The check treats
earlier calls as potentially returning, so it can diagnose a later call even
when an earlier one always traps or diverges. It also checks lowered bodies
of unused functions. Callees with preconditions, loops, further calls or
non-scalar storage are outside the checked fragment.
Independent IR admission and runtime `R0001` apply as before, including to
calls inside caller branches and loops or with unknown arguments.

### Wide integers

`i128` spans -2^127 through 2^127-1; `u128` spans zero through 2^128-1.
Decimal, binary, octal and hexadecimal literals accept the full range, with
underscores, explicit suffixes or a contextual wide type. Unsuffixed literals
still default to `i32` when no constraint selects another type. Signed minima
and literal/range patterns use the complete value, including boundaries that
cross the 64-bit halves. An unrepresentable literal remains `E_TYPE`.
On the current native target both types have size and alignment 16 bytes; ordinary
copies, references, aggregate fields, parameters and returns preserve all bits.

With `--debug-assertions on`, wide `+`, `-`, `*` and signed negation trap on
overflow with `R0001`. With `--debug-assertions off`, these source operations
wrap modulo 2^128. Existing integer arithmetic up to 64 bits stays checked in
both configurations. Division and remainder remain checked in both: a zero
divisor traps `R0002`, and signed minimum divided or reduced by -1 traps `R0001`.
Explicit `wrapping_add/sub/mul` always wrap.

Ordinary and compound shifts infer the integer RHS independently of the left
type. In debug mode the complete count must be nonnegative and less than the
left width before any narrowing. With debug assertions off, a shift involving
a 128-bit left or right operand masks the count by the left width minus one
before conversion; other shifts retain their checked behavior. Signed right
shift extends the sign bit. Shared scalar-reference forwarding keeps the
existing single-reference rule. These configuration choices are source
lowering: [ordinary IR arithmetic and shifts](ir.md#operations) remain checked.

Numeric casts between wide and existing integers preserve the source sign when
widening and keep the low destination bits when narrowing. `bool` and `char`
can cast to either wide type; wide-to-bool and wide-to-char casts are refused.
Wide-to-float conversion rounds once to nearest, ties to even. Float-to-wide
conversion truncates toward zero and saturates to the destination bounds;
NaN becomes zero.

The existing integer providers now include both wide types: `MIN/MAX`,
`checked_add/sub/mul/div/rem`, `saturating_add`, wrapping arithmetic, ordering,
`Default`, decimal `FromStr`, `Hash`, and integer range iteration. `Display`,
`Debug` and the supported binary/octal/hex formatting options preserve the full
value, including the signed minimum. Stable inherent names outside the
implemented providers still receive the located unsupported-member refusal.

[Source controls](../tests/conformance/wide_scalars) and
[direct IR controls](../tests/fixtures/wide_scalars/ir) cover values and
refusals on both engines. The required `tools/wide-scalars-test.sh` also runs
the [unchecked interpreter model](../tests/fixtures/wide_scalars/model/main.vva),
which invokes the independent interpreter without the checker. Rust comparison
remains an optional witness.

### Single-precision floats

`f32` has IEEE binary32 precision, subnormal values and four-byte storage and
alignment. Decimal literals such as `0.1f32` round once at the chosen precision.
Add, subtract, multiply, divide and remainder keep binary32 results. Remainder
truncates its implicit quotient toward zero and preserves the dividend's zero
sign. Comparisons are unordered for NaN. Explicit numeric casts implement
round-to-nearest ties-to-even for integer-to-float and f64-to-f32 conversions,
and truncation with saturation for float-to-integer conversions.

The checked source library provides the primitive constants, byte conversions,
classification, total ordering, adjacent values, sign operations, rounding,
square root, fused multiply-add, integer powers and the basic arithmetic
members. Other platform math methods and the unsafe `to_int_unchecked`
retain the inherent-member refusal. `Display` prints the shortest round-trip
decimal in fixed notation. `Debug` includes a fractional digit for integral
values in fixed notation and uses scientific notation for small and large
magnitudes. Both use the ordinary formatter's width, alignment, sign and
zero padding.

`Duration` provides `as_secs_f32`, `try_from_secs_f32`, `from_secs_f32`,
`mul_f32`, `div_f32` and `div_duration_f32`. Converting f32 seconds to a
duration widens exactly, then rounds the fractional seconds to the nearest
nanosecond with ties to even. Scaling widens the f32 factor and uses the
binary64 duration operation to retain finer nanosecond precision.
[Source matrix](../tests/conformance/f32).

### Scalar conversion and operator traits

`std::convert::{From<T>, Into<T>}` are ordinary source traits. Identity `From<T>`
and the blanket `Into<U> for T where U: From<T>` retain the exact applied input
type. Lossless `u8` conversions cover the wider integer types and both floats.
`From<f32> for f64` widens exactly for finite values.
For `u128`, `From` accepts bool, char and u8/u16/u32/u64; for `i128`, it
accepts bool, u8/u16/u32/u64 and i8/i16/i32/i64. Identity conversion remains
available. These are exact source-type contracts: usize/isize inputs, signed
inputs to u128, char/u128 inputs to i128, and floating-point inputs do not gain
an implicit `From` implementation. An explicit numeric cast has its separate
truncating/saturating contract.
A unique trait implementation whose receiver is exactly its own type parameter
can supply a conditional method header for a rigid generic receiver, after
written bound methods have been considered. Argument and result context can
then infer the complete applied implementation, as in `value.into()` under
`U: From<T>`, while ordinary selection must still prove every prerequisite.
Concrete receiver implementations cannot supply an undeclared generic
interface, and competing blanket candidates remain unresolved. Trait function
items written without their receiver type, such as `Into::into` in a higher-order
argument, remain a separate located inference boundary.

The source operator family in `std::ops` provides these contracts:

| Syntax | Trait | RHS and result |
| --- | --- | --- |
| `+` | `Add<Rhs = Self>` | RHS defaults to the left operand's type. The result is associated `Output`. |
| `- * % \| & ^` | `Sub Mul Rem BitOr BitAnd BitXor` | RHS is `Self`; result is associated `Output`. |
| `/ << >>` | `Div<Rhs> Shl<Rhs> Shr<Rhs>` | Explicit RHS type; result is associated `Output`. |
| Unary `- !` | `Neg Not` | Associated `Output`; it need not equal `Self`. |
| `+= -= *= /= %= \|= &= ^= <<= >>=` | Corresponding `*Assign` traits | Exclusive `&mut Self`, a `Self` RHS and unit result. |

A user type may implement these ordinary traits. For example,
`fn total<T: Add<Output = T>>(left: T, right: T) -> T { left + right }`
uses the exact `Add` implementation selected for `T`.
An `impl Add<Meters> for Feet` can coexist with `impl Add for Feet` and
declare its own `Output`. The operands select the application. When more
than one RHS fits an untyped operand, annotate the operand to select it.
Generic bodies must establish the canonical library
trait and its exact RHS and output types even when unused. A same-spelled local
trait or inherent method cannot grant the operator. Primitive operations use
the scalar lowering selected above; admitted source operators become ordinary
checked calls. A generic definition's trait recipe survives specialization even if
unrelated type arguments happen to be equal in one instance.

Binary operator calls evaluate their left operand before the right operand.
Source-trait compound assignment evaluates the destination expression before
the RHS and retains its ordinary exclusive receiver borrow, including when a
generic body later specializes to a primitive type. The independent checker
still verifies the call, moves, borrows, and destruction. Operator query edges
name the canonical trait method at the punctuation token; that token is not an
editable method name. Checked body edits must prove the replacement contract.
Macro-generated operator dependencies retain their expansion origin and
invocation anchor, with the ordinary generated-source edit refusal.

Primitive implementations cover the existing scalar operations: all twelve
integer types support arithmetic, bitwise and assignment contracts; shifts use
`usize` for the existing binary trait and `Self` for assignment. Floating-point
implementations cover addition, subtraction, multiplication, division, their
assignments and negation; `f32` also supports remainder and its assignment.
Boolean implementations cover bitwise operations, their assignments and `Not`.
Integer `Neg` implementations cover the signed types; `Not` covers all integer types.
Bare `Div`, `Shl` and `Shr` require a positional RHS argument. Each
assignment operation requires its own implementation with a `Self` RHS.
A shared reference can be `Self`, as in `impl Add for &Number`.
An explicit borrowed RHS can carry its own region, as in
`impl<'left, 'right> Add<&'right Meters> for &'left Feet`. The implementation
can give `Output` the type `&'right Meters`. Both `&a + &b` and `a + &b`
use ordinary calls whose checked return origins govern how long the result
can be used. [Borrowed addition case](../tests/conformance/operator_traits/borrowed_rhs.vva).
Primitive shared-reference forwarding and primitive shift-count widths retain
their scalar semantics. Source coherence reserves all-primitive operator domains
for the library, including primitive aliases, one shared-reference layer and
generic implementations that could overlap them. Unsupported primitive/operator
pairs cannot gain new meanings through user implementations. An explicit nominal
RHS such as `Shl<Count> for u64` remains an ordinary source extension. Public trait
implementations have no independent
private visibility; a private same-spelled provider trait does not implement
the standard operator. Existing coherence rejects overlapping implementations.
Direct, nongeneric nominal receivers remain distinct from primitives even when
they share a name such as i64, in both coherence and concrete selection. Alias,
generic and projected headers retain the
ordinary conservative overlap checks.
Operator traits assert no algebraic laws; see the [future client-law design](operator-laws.md).
Constant blocks retain the existing primitive operand checks even when the RHS
has no definition-wide inferred type. A known nominal RHS still requires its
exact source operator application; generic recipes never become primitive
operations merely because a later instance uses scalar types. Source operator
calls remain outside the supported const-function contract.
[Bit-accumulation case](../tests/conformance/pass/numeric_traits_bits.vva),
[evaluation-order case](../tests/conformance/pass/numeric_traits_compound_order.vva).

## Statements, control and patterns

Functions, structs, enums, constants, aliases, generics, trait implementations,
match, if, while, loop and for are implemented. Assertions, panic and vec forms
are fixed syntax. Literal panic messages and plain named captures of unique immutable outer-block literal bindings become static trap text. Other panic payloads are not evaluated. Write format!(...) bytes through an already granted output capability before panic!().

Blocks accept functions, structs, enums, type aliases, constants, imports, traits
and implementations. Named items are visible throughout their enclosing block
and its descendants. Ordinary module qualifiers still start at the containing
module. A block item can use other visible items and imports. Each item's
generic parameters and runtime bindings belong to that item, so it cannot
capture those of its enclosing function or item. A block implementation takes
part in crate-wide coherence and method selection even in an unreachable block
or an unused function. Named traits still have their lexical scope. A disabled
declaration contributes no name or implementation. Block constants use the
ordinary constant initializer rules in their declaring context. User constants
check even when unused, and library constants follow ordinary library demand.
Source-unit projections retain active block implementations and
their lexical declarations. Static storage remains outside the source subset.

An inherent implementation on a nongeneric struct or enum may declare `const`
members. A value path such as `Ready::EMPTY` selects the member of that exact
nominal declaration and checks its visibility. An import can rename the owning
type, and `Self::EMPTY` works within its inherent implementations. `Self` in the
constant's annotation or constructor denotes the owning type. Initializers admit
scalar literals, tuples, data constructors and paths to other inherent constants.
The initializer checks in its declaring module even when unused. Cycles are
rejected. Each use constructs the value with ordinary IR, including inside a
const function. The catalog records value identities such as `value@Ready::EMPTY`.
A nongeneric trait may require a constant with an exact declared type, including
`Self` and its associated types under the exact declaring trait. Each concrete
primitive or nongeneric nominal implementation must supply
that member once, with the same type. A fully qualified value path such as
`<Ready as Flag>::EMPTY` selects the exact receiver and trait; unrelated traits
or receivers with the same member spelling remain distinct. Implementation
constants have the trait's member visibility and may not add `pub`. Their inert
initializers use the same ordinary IR and cycle checks as inherent constants,
including paths to other accepted associated constants. No evaluator or IR
operation is added. The catalog exposes `Flag::EMPTY` and
`<Ready as Flag>::EMPTY`, and qualified uses identify the selected implementation
at the authored member token. Renaming these members refuses until a complete
trait-member edit cohort is supported.

Trait constant defaults, generic trait/implementation selection, type-relative
trait selection, type-alias owners, type-level uses, constant patterns and calls that require
compile-time evaluation remain source boundaries. Existing inherent member and
generic method lookup keeps its own rules.

Free functions and inherent methods may be declared `const fn`. Ordinary runtime
calls use the same concrete functions and checked IR as other calls. Every
const-qualified body is verified, including unused definitions and unreachable
expressions, under its declared generic assumptions. Data constructors, moved
inputs, field access, shared views, matches, scalar operations and local control
flow are supported. Calls must select another declared const function or a data
constructor; a pure implementation of an ordinary method does not make it const.
Implicit destruction must be structurally trivial. Moving a non-Copy or generic
input into the result is allowed; discarding an unconstrained generic input,
heap owner or value with a user destructor is refused. References do not destroy
their referents, and a Copy bound can establish trivial generic destruction.
Trait const methods, generic trait calls, callable/closure invocation, try,
intrinsic calls, allocation, mutable borrowing and mutation through references
remain located limits. Source queries retain const qualification, and checked
renames/body edits preserve it; changing a callee to non-const is rejected when
a const caller depends on it. General function calls in module constant
initializers remain a located compile-time-evaluation limit.
[Const-function cases](../tests/conformance/pass/const_function_construct.vva),
[queries and edits](../tools/const-functions-test.sh).

`std::mem::size_of::<T>()` and `core::mem::size_of::<T>()` produce a
`usize` literal for unit and the builtin integer, bool, char and float types.
They use the x86-64 target's scalar sizes, including eight bytes for pointer-sized
integers and zero for unit. These queries work in const functions and constant
initializers. An unrooted path follows ordinary type-namespace shadowing, and a
leading `::` selects the standard root. Aliases, generic parameters, aggregate
types and references remain unsupported.

Unparenthesized block forms in statement position end before a binary operator,
call or index that can start another expression; dot and ? continue the expression.
Parentheses, initializers, arguments, returns and operator RHS use value parsing.
Match arms follow this boundary and need commas after grouped/postfix expressions.
Implicit block statements must return unit or diverge; a semicolon discards any
value with normal cleanup. Unreachable statements, tails and definitions still check.

if let/while let lower to match/loop. let else requires a diverging failure branch
and retains borrowed initializer temporaries through the binding scope. Option/Result
? lowers to early return; Result errors keep their type or convert &str through
the canonical String constructor. General From evidence is unsupported.
Loop break values unify across exits. continue advances a for iterator; an inclusive
maximum endpoint does not overflow. Struct update evaluates explicit fields in
written order, then its base once, transferring only the remaining fields.

Integer/byte/character patterns accept inclusive, half-open and open literal ranges.
Empty/reversed ranges reject. Exhaustiveness unions intervals over the concrete
domain, including signed minima, u64::MAX and the Unicode surrogate gap; it never
enumerates the domain. Runtime/named endpoints need ordinary guards instead.
Every arm checks, including arms after a default and unused generic bodies.
Scalar reference matches read the referent and preserve mutable reborrows.

Nested tuple/struct/enum patterns, reference binding modes, or-patterns and guards
run in source order. Failed tests/guards do not move payloads. Guard bindings,
including Copy bindings, retain shared loans: guards cannot move affine bindings
or mutate a tested place/ancestor; unrelated untested fields remain writable.
A wildcard does not inspect storage. Pure tests are cached; overlapping alternatives
retry guards in order. Shared pattern trees/continuations avoid static Cartesian
expansion, though effectful guards may visit many feasible choices.
A guard may consume an unbound owner: later discriminant-only tests use cached facts,
but later payload access still needs ownership. Internal lowering loops use checked
transfer depths; invalid depths reject even in unreachable IR.

Enums retain unit, tuple and named-field shapes. Named initializers execute in
written order and store in declaration order. Tuple/rest patterns select typed
prefix/suffix fields; unannotated lets preserve initializer binding mode.
Named patterns accept reordered/renamed/shorthand fields, wildcards and rest.
Names, completeness, duplicates, types and shapes all check. Unit/empty tuple
variants accept empty braces; nonempty tuple numeric-brace syntax is unsupported.
Enum fields inherit enum visibility; explicit field visibility is invalid.

ref/ref mut binds original storage; nonmoving matches preserve owner, mutability
and destruction timing. Distinct fields of one proven variant permit exclusive
borrows; other tags/same fields do not. Existing-place matches may move affine
fields and borrow disjoint fields together. Projected tag tests retain owner cleanup.
A selected constructor establishes its tag even if the pattern binds no fields.
When every arm is unguarded and each enum payload contains only bindings or
wildcards, lowering branches directly on the tag and binds within its checked
branch. An optional final plain binding/wildcard arm needs no condition.
Every variant arm retains its tag test, and a chain without a plain default
retains a failure trap, including a one-variant enum. Nested payload tests,
guards and arms after a default retain the general pattern path.

## Source graph and names

The owned loader reads inline/file modules, child.vva or child/mod.vva, and nested
directories through the source Directory. Missing, ambiguous and duplicate inputs
have distinct diagnostics. File identities survive into IR and diagnostics.
An unescaped reserved keyword in a module declaration produces `E_PARSE` at the
name token before the loader looks for a module file. ASCII raw identifiers
`r#name` use the same semantic name as `name`, including keywords such as
`r#type`, `r#mut` and `r#match`. Their complete spelling remains a distinct
identifier token and never selects keyword grammar. `r#crate`, `r#self`,
`r#Self`, `r#super` and `r#_` refuse during lexing, including unused macro
bodies and disabled declarations. Raw lifetime names remain explicitly unsupported;
they are never split into a different lifetime and punctuation sequence.
Semantic queries, checked rename/body transactions and source-unit manifests
retain complete raw-token extents. Renames compare normalized symbol names for
collisions, escape keyword path segments and recheck macro selection and meaning.
Raw attribute and primitive-type names normalize as ordinary names. In cfg,
`r#true` and `r#false` are names, not boolean predicates; these unconfigured
options retain the ordinary unsupported-cfg refusal.
include_str!("path") produces static UTF-8 text; include_bytes!("path") produces
a static reference to an exact-size byte array. Paths are literal, relative to the
containing file and beneath the granted source root. Missing/escaping paths reject;
invalid UTF-8 needs include_bytes. [Include case](../tests/reference/include.vva).
The same loader accepts outer and inner `doc = include_str!("path")` attributes.
Documentation is inert, but its included bytes and file identity remain source inputs
for replay, reusable builds, source units and checked edits. Disabled owners do not
expand their documentation macros or read the files. Other doc-value macros refuse;
use a literal string or the existing include_str form.

Attribute heads accept qualified paths, including an initial `::`. The exact relative
`rustfmt::skip` path is inert on items, fields, variants, statements, expressions and
match arms; inner forms are also inert. Raw path segments retain ordinary identity.
Unknown qualified attributes refuse with a located `E_UNSUPPORTED`, preserving
their possible producer footprint during partial checking. Ordinary unknown bare
metadata retains its existing parser tolerance; this does not provide external
attribute-macro or derive-helper semantics. Unknown selected cfg_attr payloads refuse
with `E_UNSUPPORTED`, including bare names. Unifying direct bare-attribute admission
requires an authenticated model of external derive helpers. Non-doc bare values keep
their single-token boundary, also for implemented conditional outputs. Leading `::`
does not select the tool prelude. Arguments, including empty parentheses, on rustfmt::skip remain an
explicit velvalia boundary: Rust accepts those tool inputs. Inner tool attributes
and several expression placements are velvalia extensions to stable Rust.

Resolution uses declaration/module identities, lexical scopes, aliases, qualified
crate/self/super paths and prelude priority. Local declarations shadow prelude and
intrinsic spellings. Private, pub(self), pub(super), pub(crate), pub and ancestor
pub(in PATH) visibility applies to items, construction, fields, methods and re-exports.
Ancestor restrictions resolve once to actual ancestor modules; aliases/imports
cannot redefine the region. Unsupported/widening visibility rejects.

Aliases preserve nominal identity; sibling declarations with equal spelling remain
distinct. Struct/enum constructors follow transparent alias/import chains, preserving
visibility and written evaluation order. Constructor parameters bind separately
from caller parameters. Fixed/reordered/nested alias arguments participate in normal
structural constraints. Type aliases create no tuple constructor in the value
namespace: use the original constructor or a use alias. Variants are constructors
or patterns, never types; suffixes cannot reuse an enclosing enum's type identity.

Explicit declarations/imports shadow module/enum globs. Unused glob ambiguity is
allowed; conflicting use is diagnosed. Public globs preserve private binding
restrictions. Block imports are hoisted over their entire lexical block and nested
blocks, not neighboring functions. Within the value namespace, a block's explicit
import precedes its globs and both precede inherited locals, including function
parameters and macro-generated locals. A local declared in that block takes
precedence only after its initializer; an inner block applies the same rules
again. Definition inference, closure captures and lowering share this lookup.
Const-generic value parameters follow the same rule, including supported literal
module constants in array types. Module constants used as repeat counts or generic
arguments remain unsupported; they cannot fall back to a hidden parameter.
Type-only and module imports do not hide value locals. Binding patterns still
distinguish declarations from constant/constructor patterns; the local-shadowing
rule does not make an imported constant a freely shadowable binding.
Qualified paths retain module meaning. use Trait as _ adds method evidence
without a name. Generic parameters retain original lexical/file scope and shadow
unrelated declarations, not resolved nominal/intrinsic identities.

Types/instances use structural declaration/child IDs and substitutions. Printable
names, including compact child IDs, are labels rather than semantic identity.
Source configuration is an explicit invocation input. `--debug-assertions on|off`
selects `cfg(debug_assertions)`; omission means on, independently of optimization,
compiler build flags and environment variables. The value applies to the consumer,
source library, selected macro providers, runtime sources, source units and test
workers. Program directories accept the same option. Checked edits and comparisons
use the selected configuration on both sides; they establish that configuration's
meaning, not acceptance of every other configuration.

Outer `#[cfg(...)]` selects supported declarations, statements and match arms
before resolution.
Bare `cfg!(...)` returns an ordinary boolean; both branches of an ordinary `if`
still undergo name, type, ownership and capability checking. Predicates compose
through `all`, `any` and unary `not`, with comma separators and optional trailing
commas. Existing target predicates describe Linux x86-64; cfg(test), cfg(doctest),
cfg(doc) and feature predicates remain false in ordinary commands. Explicit doc=false
and doctest=false inputs are bound alongside debug_assertions in replay, snapshots,
reusable units and edits; no documentation-generation mode is provided. String-valued
doc and doctest remain explicit unsupported boundaries; Rust accepts them as unset
options. Unknown predicates,
malformed forms, duplicate option values and a configuration flag on program IR
without `--runtime-source` refuse.
With an explicit source runtime, the flag selects only that runtime's configuration;
program IR retains its already-selected meaning and carries no configuration authority.
A separately serialized program must receive the same external runtime source and
configuration to reproduce a source invocation using a custom runtime. The source snapshot,
frontend checkpoint, whole-program/unit cache keys, and query selectors bind the
value; exact macro-origin replay reparses with that same explicit input.
The recognized but unsupported debug_assert macros retain their existing boundary.

Outer `#[cfg_attr(predicate, attr1, attr2, ...)]` and inner `#![cfg_attr(...)]`
select zero or more attributes through the ordinary attribute parser and implemented
attribute processing. Conditional outputs have stricter unknown-head admission than
legacy ordinary bare metadata: selecting an unknown payload refuses rather than
silently accepting it. A comma after the predicate is required; an empty payload and a trailing
comma are accepted. Selected nested cfg_attr expands in authored order, with a
located refusal beyond 64 selected nesting levels. An earlier cfg exclusion stops
later cfg_attr predicate evaluation. Attribute admission and documentation producers
wait until the complete owner is selected, so excluded owners perform no include
reads or macro expansion. Inactive payloads still validate generic attribute syntax
under a parser checkpoint; their nested token-tree inputs remain opaque. Value
expressions are syntax-checked without evaluating their own attributes, and all
speculative syntax, token, macro and diagnostic state is discarded. Expanded
attributes retain the complete authored wrapper for partial source replay and use
the original payload tokens for diagnostics and include provenance. Selected
unsupported payloads retain conservative refusals and producer footprints;
inner cfg, conditional fields/variants and unsupported derive forms keep their
existing boundaries.

Excluded declarations never enter resolution. Disabled declarations check recognized
syntax with speculative syntax, token and macro state rolled back; unsupported grammar
retains its balanced-token boundary. Disabled statements must parse as
statements, but contribute no bindings, macro expansions or source loads. Removing
a final statement can expose a preceding block expression as the block's value;
a surviving semicolon still discards that value, including across macro splices.
Statements also accept inert `rustfmt::skip` and lint attributes. The
`allow`, `warn`, `deny`, `forbid` and `expect` lists can contain lint
names, tool paths such as `clippy::or_fun_call`, and a final string
`reason = "..."`. They are also accepted on expressions, match arms, fields
in declarations, constructors and patterns, variants and items. Selected lint
attributes retain their authored extent and do not change emitted IR. Unknown
non-lint attribute refusals are unchanged.
Match arms accept outer `#[cfg(...)]` with the same predicates. Disabled arms
must parse as arms and contribute no names, macro expansions or pattern coverage.
Enabled arms keep their source order and ordinary guard, ownership and exhaustiveness rules.

### Core prelude and allocation

An authored `#![no_std]` in the crate header selects the core prelude for that
crate and its modules. A selected `cfg_attr` payload has the same effect,
including `#![cfg_attr(not(feature = "std"), no_std)]` when features are unset.
The supported core traits, `Option`, `Result` and their variants retain the same
declarations as their standard-library reexports. The implicit `std` name,
`Vec`, `Box`, `String`, `ToOwned` and allocation/output macros are absent.
Ordinary local declarations and imports can supply their own names.

`core::` and `::core::` select the embedded core namespace. An authored
`extern crate alloc;` exposes `alloc` with checked `vec`, `boxed`, `string`,
`borrow` and ordered collection items. Import these explicitly, for example
`use alloc::vec::Vec;`. An `as` clause sets the exposed name. Crate-root
declarations also contribute that name to the crate's external prelude, so
child modules can use it directly or with an initial `::`. Nested module and
block declarations use their ordinary lexical scope and visibility. An explicit
`extern crate std;` or renamed declaration restores that namespace without
changing the core prelude. The embedded-crate declarations here expose ordinary
items. Importing their macros, including via `#[macro_use]`, remains a separate
language boundary.

These namespaces share the checked source library and existing IR operations.
`core::str::from_utf8` resolves to the checked source function, which can be
imported under an alias and uses the existing UTF-8 operation.
An entry still declares each capability in its signature. A missing external
name refuses at the use site. An explicit std alias retains the capability
diagnostic for ambient operations. Partial checking replays the exact crate
attribute wrappers and selected import statements before checking a dependency
closure. Compiler-owned Default, Debug and Hash derive paths continue to select
their canonical library declarations under either prelude.

## Ownership, storage and views

### Immutable statics

`static NAME: Type = initializer;` declares a typed immutable object in the
program image. The initializer is evaluated at compile time from closed data
expressions. Scalars, fixed arrays, tuples and inert structs are supported,
along with literal `&'static str`, byte arrays, byte slices and string tables
such as `static NAMES: &[&str] = &["one", "two"];`. Scalar static values can
initialize constants. A literal `usize` static can supply an array length.

Reading a Copy static copies its value. `&NAME` and shared references to its
fields borrow image storage and can be returned as `'static`. Reading a
non-Copy static by value would move out of immutable storage and is refused.
Borrowed string and byte tables use immutable backing storage in the image.
References to another static in an initializer require checked relocation
support.

`static mut`, statics with interior-mutable types such as `Cell`, `RefCell`
and atomics, and `thread_local!` are refused. Pass mutable module state
explicitly through function signatures.

Scalars/shared references are Copy. Nominal types require a valid Copy derive;
otherwise even scalar-only aggregates move. Box/Vec own contents. Arrays have fixed
length: repeats evaluate the seed once, copy it without Clone for counts >=2,
move it for one, and evaluate/destroy it for zero. Repetition is compact IR/native
loop work; interpreted elements are independent. Repeated Vec literals instead
evaluate element/count once, Clone all but the final element and move it last;
zero still evaluates/destroys the seed.

Partial moves can be reinitialized. Custom Drop excludes Copy/partial moves,
runs before owned fields and executes on normal early return/break. Source cannot
call Drop directly. Ordinary structural drops destroy fields/elements in
declaration order and skip moved fields. For a definitely present fixed-array
owner with possible partial moves, source lowering partitions the array around moved
slots and drops those partitions from right to left (while intact ranges drop
in increasing index order), recursively for nested arrays. Whole-array
replacement starts a fresh drop order; only preceding partial moves count. Conditional holes
use checked `drop-if`; the remaining owner shell is still retired. This matches
the measured Rust 1.97 drop elaboration
([array qualification](../tests/affine-arrays/README.md)).
At scope exit, elaboration refuses a shared fixed-array cleanup with
`E_UNSUPPORTED` when one incoming path moves the whole owner and another moves
only part of it. Keep the owner present at shared cleanup or move it wholly on
every branch.
Owned temporaries last through their statement; loop and `if` condition
temporaries end before the body, branch or exit, including indexed locals and
owned receivers. Traps bypass all cleanup.

References have local, parameter or immutable-static origins. Mutable references
are exclusive; proven distinct fields may be borrowed together. View structs/enums
may live in locals, parameters and results. Box, Vec and owned arrays of views,
including nested view aggregates, reject: use owned values, indices or separate views.
Each reference leaf retains its own possible sources and parent dependencies.
Moves, construction, assignment, clone and replacement preserve the complete leaf
inventory; inactive enum alternatives carry checked absence evidence.

Whole-array/Vec slices, view aggregates and implicit mutable reborrows are supported.
Declared &[T]/&mut [T] arguments can infer T from array/Vec references, including
aliases; trait matching still uses exact equations. A bare generic T moves a
mutable reference. Actual reference annotations/parameters/results can authorize
coercion; inferred type equality alone never converts a move to a reborrow.

| View operation | Meaning and checked lowering | Rejection or rewrite |
| --- | --- | --- |
| Range indexing | start..end, ..end, start.., .., start..=end and ..=end on arrays, Vec, slices, str and canonical String. Base/start/end execute once in order; establish the source loan before bounds. Nested ranges compose extents. | Exclusive requires start <= end <= length. Inclusive checks end < length before addition, then start <= end+1. Invalid bounds or non-UTF-8 text endpoints trap R0003. |
| Mutable ranges | Preserve owner/parent loans and conservative footprints, even when empty. | Numeric bounds do not prove two mutable ranges disjoint. Mutable text remains unsupported. |
| Literal fixed-array borrows | `&cells[k]` and `&mut cells[k]` use a checked slot projection when `k` is an in-bounds integer literal. Distinct slots can be borrowed mutably at the same time. | Same-slot loans conflict when either is exclusive. Dynamic indices can overlap every slot. An out-of-bounds literal retains the ordinary indexed access and its R0003 trap. |
| `disjoint_mut(i, j)` | Vec, arrays and slices return a tuple of two mutable element references from one checked exclusive slice operation. Affine payloads need no Copy bound. | Equal or out-of-bounds indices trap R0003. The owner cannot relocate, rebind or be accessed through overlapping loans until both results and descendants end. |
| Returned views | Every leaf declares possible input leaves or static origin; exact maps retain selected referents, bounded maps permit descendants. Complete unique coverage and every candidate check at calls/returns. | Concrete type equality does not establish generic T-to-T origin transport. Bounded footprints do not create exact storage identities. |
| Reference-bearing replacement | Returns old provenance and installs new provenance; initialized borrowed/indexed storage stays initialized while the separate old owner is destroyed. | Reference-field writes must preserve enclosing source/exclusivity contracts. |
| External parameter writes | May preserve each leaf's exact symbolic origin, including projections, or clear it. | Changing origins is E_BORROW until cross-parameter mutation contracts exist. Use explicit local views/owned values. |
| Writes through opaque results | Reference-free writes preserve sibling leaves/tag facts. Reference-bearing writes require an exact destination identity. | A conservative alias footprint cannot authorize clearing sibling reference evidence; mutate through the original exact place. |
| Holder lifetime | A reference stored in a live view aggregate may retain its loan despite its last apparent source use. Temporary source views also last through match arms or a self-slice assignment. | End the carrier's lexical scope before exclusive access. Evaluate an owned match scrutinee or to_vec copy as { let saved = expression; saved } to end its temporary source view first. Mutable method receivers borrow before arguments: read a scalar self.field argument into a local before calling the method. Before returning a sliced owner, compute a scalar result inside { let view = &owner.bytes[range]; view.len() }, then assign it outside that scope. |

For simultaneous dynamic updates, use a lexical scope for the returned loans:

```rust
let mut balances = vec![50i64, 2];
{
    let (from, to) = balances.disjoint_mut(0usize, 1);
    *from -= 20;
    *to += 20;
}
balances.push(0);
```

The tuple itself is live separation evidence, bound to its collection and loan
lifetime. Changing index variables does not retarget the references. Lending
one result through an ordinary helper preserves its origin. A helper can also
return both newly split results through its ordinary lifetime signature:

```rust
fn split_pair_mut<'a>(values: &'a mut [i64], i: usize, j: usize)
    -> (&'a mut i64, &'a mut i64)
{
    values.disjoint_mut(i, j)
}
```

Two unconditional mutable result leaves, either tuple fields or fields of a view
struct, can select one exclusive input through their ordinary signature lifetime.
Elided lifetimes follow the usual unique-input or receiver rule. Free functions,
inherent methods and their type-generic instances support this relation,
including across authenticated source units. No extra source annotation or
parameter-name binding is needed. Both results are bounded descendants; their
relation does not manufacture exact storage identity.

The independent checker proves the common owner and actual separation at every
normal return, using distinct field provenance or checked sibling partitions.
Only the checked interface exports that guarantee. Calls instantiate fresh
separation while retaining the actual argument's owner, parents and lifetime
permissions. The owner remains unavailable for overlapping access while either
result or a descendant is live. Forwarding, swapping the results, and separately
proved early returns preserve the guarantee. Joined alternatives remain
conservative when their correlation is unavailable.

This fragment has exactly one unconditional pair. Multiple matching input
lifetimes remain conservative; give the intended input its own lifetime in the
signature. Enum/Option/Result results, trait/dyn promises, N-way and range
separation contracts remain separate work. Equal or out-of-bounds indices still
trap R0003 in the underlying operation on both engines. Element moves require
replacement with another owner; borrowing never creates an uninitialized slot.

`Vec::swap_remove(index)` transfers the selected value to the caller and moves
the former last value into its slot, in constant time. `Vec::insert(index, value)`
preserves existing order and shifts the suffix using owned replacements, in
linear time. Both support affine elements without Copy, Clone or Default.
Removal requires index < len; insertion permits index == len. Invalid indices
panic before changing the vector. These are ordinary checked library methods
over pop/replace/push; they add no ownership escape or runtime primitive.
Fixed arrays also implement by-value `IntoIterator`. Affine elements move;
Copy arrays retain ordinary copying. Fixed-array patterns such as
`let [first, .., last] = items;` move distinct slots without consuming the
unnamed elements. A named array retains its remaining owners until scope exit;
a temporary remainder is destroyed at the end of its statement. Early break
and return destroy every remaining iterator or array element exactly once.
Ordinary dynamic indexing still cannot move an affine element.

The library provides `impl<T, const N: usize> IntoIterator for [T; N]`.
This supersedes manual array implementations: another `IntoIterator` impl
for an overlapping array type is an `E_TRAIT` coherence error. Remove the
manual impl to use standard array iteration, or wrap the array in a nominal
type and implement custom iteration on that type.

`Vec::from_array([T; N])` consumes a fixed array into a Vec without requiring
Copy, Clone or Default. It is a producer expansion into checked constant-slot
reads and ordinary Vec pushes. Array iteration uses this conversion and the
existing owned iterator. Allocation uses the existing VecPush allocation/trap
path; a terminal allocation trap does not unwind owners. Conversion and partial cleanup currently emit code
proportional to the fixed length, and iteration uses heap storage; there is no
fixed-storage iterator ABI in this slice. Partial arrays cannot cross a function
boundary. [Slot rules and qualification](../tests/affine-arrays/README.md).

Cases: [dynamic pairs](../tests/conformance/disjoint_loans/dynamic_pair.vva),
[affine cleanup](../tests/conformance/disjoint_loans/affine_normal.vva),
[ranges](../tests/reference/range_views.vva), [UTF-8 trap](../tests/reference/text_boundary.vva),
[holder rejection](../tests/reference/holder_liveness.vva), [scope rewrite](../tests/reference/holder_scope.vva).

Wholly static outputs, including aggregates, lower to Static result contracts
checked on each live leaf. A named shared output lifetime without a source input
is universal and also requires static origin. Inactive leaves satisfy that contract;
absence of active input leaves does not prove output absence. Ordinary dynamic
outputs may shorten static literals. Explicit static input/local/field/alias/bound
constraints or mixed static/dynamic source output annotations remain unsupported; own a text label as String instead of a &'static str field, take the constructor input as &str, and construct the owned field with label.to_string().
Direct IR can express mixed per-leaf maps. [Static view](../tests/reference/static_view.vva).

### Sealed structs and enums

Use `sealed struct` or `sealed enum` to restrict construction, field and
variant inspection, and borrows into a representation to declared members.
For `T`, members include inherent methods, trait implementations for `T` in
its defining unit, and bodies generated by its derives. Lexically nested
closures inherit the enclosing body's membership. Free functions can forward
to those methods, including from the same module. Any caller can hold, borrow
or transfer the whole value and call members it can name. `linear struct`
applies the same rule automatically.

`sealed(U) struct T` also admits the implementation and derive bodies for
the nominal type `U` in the same unit. The grant goes from `T` to `U`'s
definitions. Opening `U` from a method of `T` needs its own grant when
`U` is sealed. The IR checker checks each representation operation against
the definition executing it.

Field visibility continues to govern source modules. For sealed nominals
with only lifetime parameters or no parameters, the defining unit supplies
nongeneric derive bodies through its checked interface. A client cannot open
a sealed representation by specializing a derive locally.
A struct with only lifetime parameters, such as a reader over `&'a [u8]`,
can keep borrowed data and a cursor behind ordinary owner methods.
Within the defining unit, a generic sealed struct can use any supported
layout. An operation that opens its representation in a dependent unit
requires an authenticated package.
For a sealed struct with one owned type parameter, an owner operation can
return a reference into its receiver. For example, `Stack<T>` can keep a
private `Vec<T>` and expose `peek(&self) -> Option<&T>`. The stack stays
borrowed until the caller's last use of the returned element.

A sealed family can store two owned parameters in private fields in their
declaration order. For example, `Duo<A, B>` can call a private
`fn pair<A, B>(a: A, b: B) -> (B, A)`. A one-parameter operation can call a
private `fn max_of<T: Ord>(a: T, b: T) -> T` whose body uses `a.cmp(&b)`.
For authenticated units, the checker proves the selected comparison for
integer operands or fieldless Copy enums with at most three variants.
[Checked generic families](units.md#checked-generic-families)

### Mutable sealed invariants

A sealed type can implement `std::marker::Invariant`. Its shared `holds`
method returns a Boolean literal or a typed comparison of integer literals,
initialized Copy integer fields, and immutable slice lengths.

```rust
use std::marker::Invariant;

sealed struct Percent { value: usize }

impl Invariant for Percent {
    fn holds(&self) -> bool { self.value <= 100usize }
}
```

The predicate must hold after construction, before an operation exposes the
owner to an observer, and when a mutator returns normally. A method can
temporarily violate it while it has exclusive access. Before a boundary,
the checker proves the current predicate or requires a runtime guard. A
known violation produces `E_CONTRACT`. An unknown predicate can trap with
`R0009` at the boundary. An exclusive loan of the owner or an invariant
dependency may be used locally. Escaping it produces `E_SEAL`.

The checker follows actual loan origins through calls and treats replacement
of a slice descriptor as a possible change to its length. The ordinary
[external view write rules](#ownership-storage-and-views) still govern
which assignments are admissible. The rule uses the standard trait's
declaration identity. An unrelated trait with the same name has ordinary
trait behavior.

See [checked placement](ir.md#mutable-sealed-invariants) and the
[conformance cases](../tests/conformance/invariants).

### Linear values and normal-return obligations

<a id="standalone-must-consume-obligations-d5-prototype"></a>

```rust
linear struct Pending { request: Box<i64> }
impl Pending {
    fn settle(self) -> i64 {
        let request = self.request;
        *request
    }
}
```

Move a linear value to another local, return it, or transfer it to a direct
call. On every normal exit the owner must transfer each complete token or
explicitly extract its sole payload. A non-Copy field move or a destructuring
binding of the payload performs that extraction. An ordinary scalar field
read copies the scalar and leaves the token live. Dropping a live token or
replacing its attached payload raises `E_OBLIGATION`. An extracted shell can
be destroyed.

Sealed structs, tuples and affine enums can carry linear owners. `Vec<T>`
transfers them with `push` and `pop`. A vector can be dropped after `Vec::new()`
or after control flow observes `None` from a pop of that exact local vector,
as in `while let Some(ticket) = queue.pop() { settle(ticket); }`. Mutation
invalidates the emptiness evidence, and a join requires evidence on every
incoming edge. The supported vector operations are construction, length,
push and pop. Owning indirection such as `Box`, custom `Drop`, and dynamic
erasure lie outside this fragment.

`?Drop` on a named type parameter admits an actual with a linear obligation.
The generic body must conserve the opaque parameter at its definition,
including when the function is unused or later instantiated with a Copy
actual. A sealed `Pair<T: ?Drop>` can store two private fields of type `T`
and expose closed `pack`, `swap`, `identity` and `unpack` operations. The
generic body can transfer either owner, and `unpack` can return both in
`(T, T)`. It cannot create, drop, clone or call an undeclared sink with either
owner. [Authenticated package contract](units.md#checked-generic-families)

The payload must be private to the defining module. `pub(self)` and a
visibility path resolving to that module are allowed. Sibling and descendant
modules may pass the whole token to a provider function, but only the defining
module may access its field. This also applies to tuple patterns. An exclusive
loan of a token with a `Vec` payload can cross direct function calls. A
receiver such as `fn record(&mut self, value: i64)` can use
`self.entries.push(value)` or pass `&mut self.entries` to a helper that only
appends. The checker follows the loan and the selected callees through
branches and forwarding. Copies and clean loan release leave the obligation
on the token. Moving, replacing, dropping, or returning an alias of the
borrowed payload is refused. The payload type cannot
contain `Cell` or `RefCell` at any depth in its declared type graph because
a shared reference to that storage can replace its contents. The same graph
may not contain a trait object such as `Box<dyn Store>`: the concrete type
behind a shared method could hold a cell. Other types in the program may
use cells and trait objects.

At a branch join, extracting the payload on one arm leaves an empty shell,
while passing the token to another function on the other arm leaves no local.
The current ownership facts can lose that distinction and refuse the final
cleanup. Transfer the whole token to a settlement function in **each** arm,
for example `if cancel { compensate(pending) } else { complete(pending) }`.
Both arms now reach the join with the local moved. See the
[branch settlement fixture](../tests/fixtures/cancel-delivery/branch_settlement.vva).

Cancellation uses ordinary authored control flow. The type rules require each
token to reach a discharging operation. The provider's compensation law
separately determines whether that operation rolled back the recipient.
Traps, including panic, retain the language's existing no-unwind behavior and
are outside this normal-exit obligation. No scheduler or suspension guarantee
is added. See the two-recipient pipe specimen and runtime-sized vector specimen in
[tests/fixtures/cancel-delivery](../tests/fixtures/cancel-delivery) and run
`bash tools/cancel-delivery-test.sh` and `bash tools/linear-sealed-test.sh`
after bootstrap.

## Inference, generics and traits

**Default type arguments.** Named structs, enums, type aliases, and traits may give
trailing type parameters defaults, including earlier parameter references:
`struct Pair<T = i64, U = T> { left: T, right: U }`. Omitted arguments expand in
the declaration's scope before type interning, alias normalization, inference,
coherence, and implementation selection. `Pair`, `Pair<i64>`, and
`Pair<i64, i64>` therefore have one application identity. A caller's unrelated
parameter with the same spelling cannot replace a declared default.
Concrete nominal defaults check their well-formedness and concrete input bounds
even on unused declarations. A default or bound depending on another parameter
retains its obligations at each actual application; `struct Pair<T, U: Copy = T>`
does not imply `T: Copy`, and omitting `U` still requires that concrete argument
to satisfy `Copy`. Self/forward parameter references, nontrailing defaults, and recursive expansion through
nominal defaults or aliases are located errors; explicit arguments that break
an omission cycle remain finite. The source AST retains each written default
for signatures, references, and checked edits. Generated implementation binders
clear those defaults, and strict Default/Debug origin validation rejects copied
default metadata on those binders. Nested declarative macros retain captured
default types and the distinction between caller names and `$crate` paths;
authenticated replay includes the exact default TypeIds. Generated declarations
keep generated query origins and refuse source-projection edits. Authored
defaults remain editable, and changing a macro's captured default invalidates
its derived epoch. Struct/enum/alias parameter renames use exact declaration
scope references and refuse capture. This is frontend substitution into the
existing checked types and calls; the independent IR checker is unchanged.
On structs and enums, type defaults may follow const usize parameters and refer
to them: `struct DefaultArray<const N: usize, T = [u8; N]> { value: T }`.
Authored and macro-generated declarations use the same substitution rules.
Default syntax on functions, implementations, or associated families,
const/lifetime defaults, and named defaults combined with lifetime binders or
nonparameter where predicates on structs, enums or aliases remain explicit
`E_UNSUPPORTED` boundaries.
Dependent defaults that require deferred nested well-formedness and bounded or
unsized alias defaults also retain located `E_UNSUPPORTED` boundaries.
[Default argument cases](../tests/conformance/pass/type_defaults_nominal.vva).

Definition checking solves structural constraints over lexical binding/expression identities using rigid generic parameters and declared assumptions; specialization uses the checked plan.
Assignments/returns, signatures, composite literals, fields, aliases, projections and scalar patterns check. Expected types flow inward; unsuffixed integers default after known constraints propagate.
Unequal byte-string branches passed to &[u8] need &b"..."[..] views. Generic/receiver context may require annotations: use BTreeSet::<String>::new() for owned text before later insert calls.
Complete Rust inference is not promised. [Inference case](../tests/reference/inference.vva).

A solved type is not a coercion site: Some(r), inferred generic fields and identity(r) move unconstrained mutable r; reuse is E_MOVE.
Explicit Option<&mut T>, view-field or result expectations can authorize a reborrow; pass &mut *argument for repeated generic mutable arguments. Aliases/nesting preserve this distinction.

Traits specify methods/associated types; implementations must be unique. Signatures, prerequisites, supertraits and instantiated arguments check.
An inherent implementation belongs to the nominal type's defining crate. Any
module of that crate can add inherent members, including through a type alias
that resolves to the same nominal type. Primitive and structural receivers have
only intrinsic inherent members. Authored inherent impls for these receivers,
foreign nominal types or intrinsic `Vec` and `Box` receive `E_TRAIT` at the impl
header.

**Positional trait type arguments.** Declared source traits can bind named type
parameters, as in `trait Parser<Input> { type Output; }`. Bounds, implementations,
qualified members, inherited contracts, associated equalities, and opaque
`impl Trait` results preserve the complete application. `Parser<u8>` and
`Parser<bool>` are distinct witnesses even for the same receiver. A blanket
implementation can bind a parameter through the trait argument as well as through
its receiver. Trait type parameters check their declared bounds and implicit
`Sized` requirement; `?Sized` permits an explicitly unsized argument.

Trait defaults may refer to the receiver as `Self` and to earlier
type parameters, as in `trait Blend<Rhs = Self, Pair = (Rhs, i64)> { }`.
Bounds, impl headers, and qualified paths fill omissions in the trait
declaration's scope using the actual receiver and preceding arguments.
For a receiver `T`, `T: Blend` and `T: Blend<T, (T, i64)>` establish the same
application. Defaults that introduce a written region require a source
region recipe and receive `E_UNSUPPORTED`.
[Trait default case](../tests/conformance/operator_traits/trait_defaults.vva).

Generic bodies are checked with rigid argument identities, including unused
bodies. Sibling associated equalities refine applied arguments independently of
parameter order; the corresponding proof identity is updated before use. A recorded method keeps a source substitution recipe for its applied
trait, so specialization cannot replace that evidence with a different argument
or a same-spelled inherent method. Provided bodies substitute trait parameters
independently from implementation parameters. Supertrait cycles and recursively
expanding proof arguments are refused without a search-depth threshold.
An implementation parameter can also be inferred from an exact prerequisite's
associated equality, as in `P: Parser<I, Output = O, Error = E>`. The receiver and
trait arguments must be known before that prerequisite is proved and its
associated values constrain `O` or `E`. Callable and equality constraints reach
a fixed point; every completed implementation still checks all prerequisites,
equalities and where predicates. These equations neither choose between
ambiguous implementations nor invert an associated family to guess its inputs.
Inherited associated signature normalization does not publish equations from an
implementation with inline lifetime bounds: region-erased signature terms cannot
prove those premises.
Declared method signatures on rigid parameters also propagate their result
types into subsequent closure captures. A concrete specialization cannot supply
a missing declaration-time method contract.
Unsized reference coercions wait for unresolved producers through match/block result
constraints; a borrowed-slice parameter does not choose an unsized owned local.
This also retains the declared `Option<String>` result through `as_ref().is_some_and()`
on a generic trait receiver, and the owned `String` element of a Vec loop before
its later `&str` argument coercion. The original diagnostic bodies now have
positive [closure-context](../tests/conformance/pass/generic_option_closure_context.vva)
and [loop-element](../tests/conformance/pass/vec_loop_element_inference.vva) witnesses.
[Prerequisite witness case](../tests/conformance/pass/trait_equality_witness.vva).
Trait lifetime/const parameters remain separate located source boundaries. Written reference arguments, arguments through
lifetime-parameterized nominal types/aliases, and projections that normalize to
views require a region-aware witness identity and are refused. The existing
region-erased IR type identity cannot prove that two written lifetimes denote the
same trait argument. Ordinary type parameters can still carry borrowed values
through uniformly generic implementations; no lifetime-specific witness is inferred. [Positional trait cases](../tests/conformance/pass/positional_trait_identity.vva).
Concrete method arguments and result context can also determine implementation
parameters absent from the receiver, such as `Input` in a tuple parser's
`Parser<Input>` prerequisites. Definition inference retains those equations with
the exact expression, implementation, and method identities; selection proves
every completed prerequisite before using the candidate. Unresolved or competing
candidates do not become witnesses. The completed application supplies no new
argument coercion site: an inferred mutable-reference argument still moves unless
the source establishes a reborrow. Checked specialization, references, and method
renames retain the same application. [Tuple dispatch](../tests/conformance/pass/positional_method_tuple.vva).
Recorded concrete applications also retain method-local type arguments fixed by
result or chained-call context, such as `parse`'s `T` in `text.parse().ok()`.
Final instantiation checks the method's written bounds. An unresolved method-local
argument may still be inferred from its value expression without discarding an
already complete implementation application. [Result context](../tests/conformance/pass/method_result_arguments_chain.vva).

**Generic associated types.** A declared family such as `Mode::Output<T>`
keeps its receiver, complete trait application, member, and ordered family
arguments through definition checking, inference and method replay. Qualified
`<M as Mode>::Output<T>` and unambiguous `M::Output<T>` resolve the same family.
A concrete implementation normalizes its RHS under separate implementation and
family binders; no family operation or assumed witness enters checked IR.
The type-parameter form supports methods, aliases, nested associated owners,
parameter bounds and result bounds, including nom-style `OutputMode`/`Mode`
selection. Family results are implicitly Sized; a named parameter may use
`?Sized`. Equal family outputs never infer equal receivers or arguments.

Every implementation family is checked with rigid parameters even when unused.
Its written bounds must establish the declared parameter contract and may not
strengthen it. Its RHS and result bounds must follow from those written bounds;
omitting a declared input bound is rejected even when the RHS does not need it. Missing
members, different arities, contradictory result bounds, transparent cycles and
expanding family queries are refused with source locations. Checked queries
retain family applications and binder identities; member/binder renames and
body transactions recheck those obligations. Unproven family reference sites
remain explicit and block member renames; family binder renames reject capture
inside their associated declaration.

Family lifetime/const binders, type-outlives bounds, family defaults, predicates on nonparameter
where targets, written reference/lifetime-bearing arguments and lifetime-bearing
RHS definitions remain located source boundaries. A named type parameter can
carry a borrowed actual uniformly, as for positional trait applications; written
region-specific family identity needs a separate region contract.
Family input bounds currently require well-formed trait arguments at declaration
time. A declaration whose input contracts rely on Rust's deferred well-formedness
is refused with `E_UNSUPPORTED`; its conditions are never silently discarded.
[Mode family case](../tests/conformance/pass/gat_mode.vva) and
[Parser mode case](../tests/conformance/pass/gat_parser_modes.vva).
The [delegated parser case](../tests/conformance/pass/gat_delegated_parser.vva)
combines exact `OutputM`/`PResult` projections with a handwritten tuple parser,
including emitting, discarding and error propagation through `?`.

Send/Sync/Data derive structurally; Data excludes capabilities. Expanding generic-instantiation SCCs reject, including alias paths.
Method calls lower to concrete function calls; trait spelling alone grants no builtin semantics.
Associated constructor lookup retains compatible inherent declarations. A written
reference parameter cannot accept a definitely owned argument, so that candidate
does not hide an applicable ordinary trait constructor. If no alternative survives,
the inherent candidate remains available to report the ordinary argument mismatch.
Unknown argument types retain contextual inference. Different applications of one trait may use known
argument types to disambiguate; different trait families remain ambiguous.
These filters inspect types without evaluating arguments or adding reborrows.

**Sized bounds and borrowed unsized values.** Named type parameters require the
builtin `Sized` bound by default. `T: ?Sized` removes that default; the equivalent
`where T: ?Sized` form and additional ordinary bounds are supported. A parameter
can still establish sizedness through an explicit `Sized`, `Clone` or `Copy`
bound. Trait `Self` does not have an implicit `Sized` requirement. Plain associated
types retain theirs unless declared with `type Target: ?Sized`; that declaration
also permits a borrowed projection without inventing a sized result.

Borrowed `str`, slices and generic `&T`/`&mut T` values can pass through relaxed
parameters. Nominal view aggregates may contain references to such parameters:
`struct View<'a, T: ?Sized> { value: &'a T }` has sized storage. Definition
checking keeps the relaxed source contract even if a later caller chooses a
sized concrete type. The verifier's private stand-in layout supplies no
sizedness evidence. Ordinary calls, implementation prerequisites and method
signature comparison check implicit and explicit requirements; an implementation
method cannot strengthen a declared relaxed parameter to require `Sized`.

Executable parameters, results and locals require sized storage. Array and slice
elements, tuple fields and nominal fields also require a proven `Sized` type,
including in unused nominal declarations, abstract signature components and
implementation definitions. An abstract trait signature may name `Self` by
value; an executable body must establish the storage requirement. Associated
equalities retain their ordinary contract meaning: they do not fabricate a
concrete implementation or grant a named relaxed right-hand parameter an
additional `Sized` assumption. Concrete associated definitions must satisfy the
associated declaration's implicit or explicit bounds. An explicitly relaxed
associated type gains no implicit `Sized` premise. Implementations of inherited
methods substitute associated definitions from the exact supertrait application
only after independently proving the selected implementation's generic bounds
and where predicates. A parent-trait membership assumption alone does not
establish a particular implementation's associated equations.
Normalization preserves the selected implementation's authored return lifetimes
and ordinary IR origin checking. Full Rust equality of projected result lifetime
signatures is not imposed: existing direct associated-result extensions remain,
and inherited results still retain their actual receiver or input loans.

A declaration may combine `T: ?Sized` with `const N: usize`. Const values carry
no `Sized` obligation; `[T; N]` still requires a sized element even when a later
caller chooses zero. Associated array equalities retain the distinction between
independent named counts.

This support uses existing borrowed representations. Unsized tuple and nominal tails,
owned unsized parameters/results/locals, and `Box<T>`/`Vec<T>` with an unproven
sized element remain located refusals. Existing restrictions on heap-stored
views still apply. Relaxation is limited to named type parameters and plain
trait associated types. Associated families, explicit `Self` or concrete-target
relaxation, and relaxed anonymous `impl Trait` bounds remain unsupported. Only the resolved builtin
`Sized` may be relaxed: a same-spelled user trait supplies no marker authority.
Duplicate relaxations and explicit implementations of builtin `Sized` reject.
Coherence may separate an implicitly sized blanket implementation from a
definitely unsized primitive `str` or slice implementation. Arbitrary missing
trait bounds do not prove disjointness, and a user type named `str` remains a
separate nominal identity.

Queries preserve written relaxed bounds and their ordinary trait references.
Checked renames and bound replacements revalidate existing callers; rejected
changes leave the admitted source intact. Header changes invalidate frontend
checkpoints, while unchanged authenticated images remain reusable.
[Borrowed unsized cases](../tests/conformance/pass/maybe_sized_borrowed_str.vva),
[view aggregates](../tests/conformance/pass/maybe_sized_nominal_view.vva),
[mixed const and relaxed parameters](../tests/conformance/pass/maybe_sized_const_borrowed.vva),
[meaning, edits and cache checks](../tools/maybe-sized-test.sh).

Associated equations key on receiver variable, resolved declaring trait, its positional type arguments and member, including inherited members; different trait applications remain distinct.
Equality bindings such as `Source<Item = i64>` work in generic parameter bounds, parameter where clauses, supertraits and associated-type bounds.
Nested binding values, repeated equal constraints and sibling generic parameters are supported.
Cycles consisting only of unresolved projection dependencies are refused; finite relationships such as `A::Next = B, B::Next = A` are supported.
Definitions retain equality before generic-body checking; every concrete instance checks the implementation's actual associated type.
Implementation prerequisites and trait-method signatures retain that constraint.
Generic parameter bounds and projected-target `where` bounds establish their
ordinary trait identities and collect sibling equality equations before resolving
right-hand sides. Reordering those written constraints does not change their
meaning. Targets that normalize to concrete types must satisfy their full bounds.
A unique structurally compatible implementation may contribute conditional equations, never proof. Selection checks prerequisites without specializing unresolved caller types to fit.
Associated callable inputs can use declared trait evidence regardless of generic parameter order. Missing/ambiguous/incompatible bounds reject.
Projections require checked child witnesses, and pending/cyclic nonstructural goals are not proofs.
Conflicting, unknown, ambiguous or incompatible member bindings reject at the binding. Equalities on ordinary types or implementation trait headers reject.
Positional arguments can precede equality bindings, as in `Parser<u8, Output = i64>`; the equality belongs to that exact applied trait. Generic associated types retain their existing limits.
Equalities lower to ordinary concrete types/calls with no new checked-IR operation or checker authority.
Queries retain binding syntax and resolved member references; checked function changes preserve constraints. [Equality cases](../tests/conformance/pass/associated_equality.vva).

**Inherited Self associated types.** Within a trait or its implementation,
`Self::Item` retains the current trait's own associated declaration when one
exists. Otherwise it denotes `<Self as Parent>::Item` only when the enclosing
trait's supertrait closure has one distinct applied declaring owner. The closure
includes both `trait Child: Parent` and trait-level `where Self: Parent`
predicates. A diamond reaching the same applied parent twice is unambiguous;
different owners or different applications remain ambiguous even when their
concrete associated results happen to be equal. Unknown members and ambiguous
members produce located `E_TRAIT` refusals, without selecting an unrelated
implemented trait.

The rule applies to trait and implementation method signatures, default and
implementation bodies, and where predicates. It preserves positional trait
arguments, supported associated-family arguments and borrowed unsized results.
A supertrait argument may refer to another inherited associated type, retaining
the declaring trait's lexical context. Cyclic associated-owner dependencies
produce a located `E_RECURSION` refusal.
Signature comparison imports concrete parent equations only after proving the
selected implementation's complete premises, then refreshes projected impl
predicates. Predicate checking retains the enclosing implementation identity.
This adds no checked-IR type, operation or trusted trait evidence. The existing
current-trait precedence is an velvalia extension: Rust reports E0221 when a
trait and a parent both declare that name. The [32 focused cases](../tests/conformance/self_item)
and [source/IR/refusal and optional Rust matrix](../tools/self-item-test.sh)
keep that extension separate from the shared Rust outcomes.

Fully qualified associated types and immediate calls retain the receiver type,
declaring trait and member independently: `<T as Source>::Item` and
`<T as Source>::value()` cannot select an inherent member or another trait's
same-spelled item. Aliased traits, nested projections, explicit receiver arguments
and method type arguments use the same selection. Projection results can occur
inside other types and in `where` predicates; conditional implementation selection
proves these predicates before exposing a witness. Qualified and unambiguous
shorthand projections denote the same source type. Unused nominal declarations
and trait method signatures retain their obligations.
Forwarding `<F as Parser<I>>::Error` as an associated type carries its declared
bounds from the exact `F: Parser<I>` assumption, so `Error: ParseError<I>` uses
that same `I` during generic implementation checking.

A chained call such as `<T as Source>::Item::make()` selects an associated
function on the projected receiver. Its declared trait must be in scope; inherent
functions on a concrete receiver use ordinary precedence. The checked generic
selection survives specialization, including when the concrete type has another
same-spelled inherent function. Nested qualified receivers and method type
arguments keep the same identity. Provided associated function bodies use the
selected trait's parameter scope; an implementation's generic names cannot
capture the provided method's own parameters. Associated equality constraints belong on
bounds; bindings in an `as` clause, such as `<T as Source<Item = i64>>::Item`,
are located refusals.

An `as` clause, impl header or bound names the trait declaration through its
module path or an exact import alias. A member suffix inside the trait path
produces a diagnostic at that path, including in unused declarations.

Associated definitions resolve one requested member at a time. Finite sibling
chains, decreasing generic families and nominal recursion through indirection
are supported. Transparent direct/mutual cycles and expanding associated-type
queries reject with located diagnostics, including in unused implementations.
Only completed concrete queries are cached; definition checking does not reuse
results across changing rigid assumptions.

Implementation signature proofs normalize qualified equality values for the
current receiver. A qualified equality value requiring a separate concrete
implementation may remain a located refusal.

Associated and concrete type predicates apply to functions, nominal types, aliases,
traits and implementations. A method implementation cannot strengthen its declared
predicate. Invalid concrete predicates and missing trait/member evidence reject
at the source form. Trait lifetime/const arguments, generic associated families,
standalone qualified function values, builtin-trait qualification and recursive
where assumptions requiring a lazy contract remain located refusals. These forms add no checked-IR
operation or trusted trait proof. Queries preserve the written qualified type and
exact receiver/trait/member references; checked renames update the selected trait
family, and checked body changes run through ordinary admission.
[Qualified path cases](../tests/conformance/pass/qualified_associated_paths.vva),
[predicate cases](../tests/conformance/pass/qualified_where_blanket.vva),
[chained calls](../tests/conformance/pass/qualified_chain_where.vva),
[qualified equality bounds](../tests/conformance/pass/qualified_equality_where.vva).

Const `usize` parameters are supported on structs, enums, free functions,
inherent functions and implementation blocks whose receiver contains each const
parameter. Nominal applications retain the defining declaration and every const
argument, even when a parameter does not affect storage. Constructors infer
standalone dimensions from their fields or accept explicit arguments, such as
`Matrix::<2, 3> { rows: [[1i64, 2, 3], [4, 5, 6]] }`.
Const parameters can appear as array lengths, repeat counts, ordinary `usize`
expressions and explicit function/method arguments. Calls infer const values
from array or nominal arguments or use decimal `usize` literals and in-scope
const parameters. Mixed
type/const parameters, borrowed array receivers, associated array results,
recursive calls and opaque-result captures retain the same parameter identity.
Static methods on non-generic receivers accept explicit method arguments.

Definition checking keeps each symbolic count distinct from every literal and
from sibling parameters, including unused definitions and conditional branches.
An implementation for `[T; 0]` supplies no evidence for `[T; N]`; comparing `N`
with zero does not establish type equality. A symbolic array repeat requires
`Copy` even when a later call chooses zero or one. Overlap checking treats const
variables independently from type variables. Specialization emits existing
concrete arrays, repeats and integer values; there is no new checked-IR type,
operation or proof rule. The private storage used during discarded definition
checking never establishes an array length equality.

Array type lengths also accept checked products of decimal `usize` literals and
in-scope const parameters, with parentheses: `[T; R * C]`. Product factors retain
exact symbolic identity. Reordering or regrouping factors and folding literal
coefficients preserve dimension equality, so `R * C` equals `C * R` and
`2 * (N * 3)` equals `6 * N`. A numeric product does not determine its factors;
supply those const arguments explicitly or infer them from other arguments.
Inferring one whole length from a product remains supported.

Every concrete specialization checks dimension multiplication before creating
its ordinary array type. An unrepresentable product refuses with
`E_CONST_OVERFLOW`; it never wraps. Normalization requires the product of all
nonzero factors to fit `usize`, even beside a zero factor, so zero cannot hide
an overflowing intermediate product. Zero lengths themselves remain legal.
A zero dimension supplied where a nonzero shape is required refuses with
`E_TYPE`, as do different nominal dimensions, including shapes with equal
storage size. These rules do not introduce a checked-IR type or checker rule.

Const parameter types must resolve to the builtin `usize`. Other const types,
const defaults, arithmetic/braced const arguments, non-product dimension
arithmetic, module constants inside products, const parameters on aliases/trait
declarations or trait methods remain located source boundaries. A parenthesized
standalone module constant uses ordinary constant lookup. General symbolic
products in impl receiver or trait selection patterns also refuse: overlap and
selection do not solve factor equations. Concrete products and products that
normalize to one parameter are supported in those patterns. Selection validates
the normalized receiver and trait arguments after expanding aliases and omitted
type defaults; a supplied argument replaces its unused default.
Where predicates whose written target contains a symbolic array length also
remain a located boundary: the current predicate engine introduces assumptions
for direct rigid types, while compound targets require concrete trait evidence.
Queries retain written const parameters and symbolic array lengths, report const
parameters as `usize`, and identify references in both type and value positions.
Checked const-parameter renames update those references when the replacement
spelling is fresh in the complete enclosing item and all use sites are exact.
Ambiguous or capturing renames retain a located refusal. Checked body edits
revalidate symbolic identities before committing source changes.

A name in an array type length can refer to a visible module constant
declared with the builtin `usize` type and initialized by an integer literal.
The name may use a module path or a lexical import. For a bare name, a const
parameter of the same name takes precedence. Resolution uses the literal's value
as an ordinary concrete length and retains the written reference for queries
and checked rename.
Module constants in repeat counts or const-generic arguments and calls or
arithmetic in named length initializers remain located source boundaries.
[Const array cases](../tests/conformance/pass/const_generic_arrays.vva),
[const receiver cases](../tests/conformance/pass/const_generic_borrowed.vva),
[distinct opaque captures](../tests/conformance/fail/const_generic_opaque_identity.vva).

Argument-position `impl Trait` introduces a distinct anonymous generic parameter

for each occurrence, including through references, tuples and ordinary type
arguments. Multiple bounds, callable bounds and inherent/trait method parameters
use the same definition-site and concrete bound checks as named parameters.
Explicit call type arguments select only written named parameters; anonymous
parameters are inferred independently and cannot be chosen through a turbofish.
Trait implementations preserve whether a method parameter was anonymous.
Source queries retain the written `impl Trait` bounds and checked changes reparse
that ordinary form. Anonymous parameters are not separate editable declarations.
Nested `impl Trait` inside another bound, function-pointer signatures, local/type
aliases remain located unsupported forms.
[Argument cases](../tests/conformance/pass/argument_impl_trait.vva).

Direct return-position `impl Trait` on free and inherent functions exposes the
written bounds while retaining one hidden concrete result type per definition
and captured type arguments. Different producers and different captured type
arguments retain distinct source identities even when their concrete layouts
match. Every producer is checked under rigid parameters, including unused
definitions; every caller is checked against the opaque contract, including
nongeneric callers. Hidden fields, inherent methods and unadvertised `Copy` are
unavailable. Automatic `Send` and `Sync` facts follow the checked hidden layout.
Concrete execution uses ordinary layouts and functions through the unchanged IR
checker. Returned `Fn`, `FnMut` and `FnOnce` closures preserve source-checked
capture and method choices across specialization.

An immediate or later use of an advertised opaque callable can determine the
producer's type and const arguments: `identity()(42i64)` and
`let callable = identity(); callable(42i64)` use the same declared signature.
Result annotations, rigid generic callers, nested generic calls and imported
aliases retain these equations. Each solved application belongs to its exact
source call and resolved producer. Hidden fields, implementation bodies and
concrete layout equality supply no inference evidence. Unconstrained parameters,
conflicting uses and missing declared bounds still refuse.

Written reference parameters, including transparent reference aliases, may use
solved referent types for their ordinary reborrow and array-to-slice coercions.
An inferred bare type parameter remains a move, including through an identity
alias. After operand evaluation, saved inference completes only unresolved
arguments. Explicit arguments, source-context coercions and operand-derived
bindings retain precedence; ordinary argument/result checks and declared bounds
still apply. Named and anonymous argument parameters follow the same rule.
[Opaque callable inference cases](../tests/conformance/opaque_inference/).

When the opaque result has no written lifetime bound and its hidden value is
view-free, an advertised callable may return views supplied by its arguments.
A result leaf from a type parameter selects only the corresponding leaves of
arguments written using that same parameter. Equal concrete types leave
distinct parameters independent. An elided result requires a single elided
argument region. Named output regions require separate caller-region support.
The returned loan follows the selected argument independently of later calls
or destruction of the callable. Concrete closure origins must fit the
advertised contract. Captured views and trait-method positional loans remain
separate source rules.
[Shared](../tests/conformance/pass/opaque_callable_shared.vva) and
[exclusive](../tests/conformance/pass/opaque_callable_mutable.vva) cases exercise
both execution engines.

Associated-type equalities in argument and result bounds use the ordinary
declared constraint rules. In an inherent result such as `impl Source<Item =
Self>`, the equality captures the producer's `Self`; a later method call binds
its own receiver separately. Qualified associated paths may use advertised
equalities and associated bounds. Unwritten associated types and additional
traits of the hidden result remain abstract.

View-bearing opaque results require one explicit result lifetime bound such as
`+ 'a` or `+ 'static`; reference leaves preserve that contract through calls and
unused-body checking. Lifetimes inside a callable argument signature do not
become lifetime bounds on the returned value. Source queries retain `impl Trait`
for declarations and local bindings. Checked body replacement may change the
hidden layout; such programs use full source-bound frontend construction after
an edit, while unchanged authenticated images remain reusable.
Nested result positions, trait method results, recursive hidden-result inference,
multiple independent result lifetime bounds, and implicit lifetime capture of
view-bearing generic results remain located unsupported forms.
[Result cases](../tests/conformance/pass/return_impl_trait.vva),
[returned closures](../tests/conformance/pass/return_impl_trait_callable.vva),
[opaque queries and edits](../tools/return-impl-trait-test.sh).

Unused generic function/impl/default bodies and unreachable expressions check under
rigid parameters through production elaboration and ownership checking, without
sampling concrete types. Bounds, associated relationships, method signatures and
explicit arguments check. Selected trait/source methods and receiver dereference
counts survive specialization; newly applicable inherent methods cannot replace
them. Rigid verification types/functions never reach execution.
[Generic selection](../tests/reference/generic_selection.vva).

| Trait operation | Meaning and lowering | Rejection or rewrite |
| --- | --- | --- |
| Clone / PartialEq methods | Typed receiver/argument/result contracts; Copy provides Clone evidence and Eq provides PartialEq. Explicit builtin nominal implementations validate required methods, modes and arity. | Ambiguous builtin/source methods reject. Same-spelled user traits are distinct. |
| == / != | Evaluate operands once left-to-right. Read scalar left before RHS effects; borrow nominal owners. Same-type references compare referents. Explicit ne executes, otherwise negate eq. | Inherent methods/user PartialEq spellings do not replace the selected builtin contract. |
| Copy/Clone/PartialEq/Eq/PartialOrd/Ord derives | Validate structural fields, supertraits, conditional generic assumptions and coherence even when unused. Generated monomorphic functions use ordinary IR checking and memoized identities. | Duplicate/overlapping implementations and invalid fields reject. Other unsupported derives report E_UNSUPPORTED. |
| Clone derive | Visit fields in order, selecting builtin traits rather than inherent methods. Nongeneric Copy nominal derives copy wholesale, including lifetime-only declarations; type-generic derives call field Clone even if a specialization is Copy. Explicit Clone still wins. | Default view-bearing clone_from needs a mutation contract. |
| Equality derive | Compare tags and short-circuit active fields in declaration order, including tuples/arrays/nested Vec/boxed recursion. Eq has no method. | Fields need the proper selected evidence. |
| Ordering derive | Nominal fields and enum declaration order; arrays/slices/Vec lexicographic. A decisive unordered float stops comparison and makes all four relations false. str/String compare UTF-8 bytes. | Ordering does not use custom PartialEq as an equality oracle. |
| Default derive | Ordinary generated implementation using field defaults under declared bounds. | Unsupported field evidence rejects. |
| Hash derive | Ordinary generated struct/enum implementation with qualified field calls in declaration order and conditional generic Hash bounds; enum tags precede fields when multiple variants exist. | Every field must implement the canonical Hash trait even when the generated method is unused. Existing heap-view field boundaries remain; const-nominal structs and enums are supported. |
| Explicit Copy/Ord/PartialOrd/Data/Send/Sync | Not implemented as source impls. | Use supported derives/structural predicates, or ordinary methods. |

Default nominal/tuple/scalar clone_from uses clone, replacement and old-owner cleanup; default ne negates eq and scalar eq/ne execute.
Direct Box/array/Vec clone_from is unsupported pending forwarding/reuse/truncation/order contracts; general source trait-default execution is unfinished.

Executables remain monomorphic. Generic definition evidence is not a complete independently replayable generic/witness IR contract and does not fully model arbitrary hidden reference content or external mutation effects.
Concrete specializations still receive complete IR provenance checking.

### Borrowed trait objects

`&dyn Trait` and `&mut dyn Trait` borrow a concrete implementation through
a sealed interface. A let annotation, function argument or return type can
coerce `&T` or `&mut T` into that interface after ordinary implementation
selection. Exclusive borrows can be shortened to shared borrows. Calling a
method reborrows the object with the method's receiver mode, so a shared method
can precede later mutation through the same exclusive object.

`trait Value { fn value(&self) -> i64; }` defines an interface whose
`fn read(value: &dyn Value) -> i64 { value.value() }` can receive different
concrete implementations at runtime. Default methods use the same checked
implementation selection. Each slot fixes all argument/result types and the
origins of returned references; receiver-elided results keep the receiver's
loan, including through aggregates. Objects may occupy local view aggregates,
parameters and results, but cannot outlive their concrete payload or enter
owned heap containers. Shared objects are Copy; exclusive objects are affine.

The interface admits one nongeneric trait with `&self` or `&mut self`
methods, no associated types, supertraits or generic methods. A method's
`#[authority(...)]` declaration supplies its erased slot ceiling; an absent
method declaration supplies the existing empty erased ceiling. Explicit
capability arguments and capability-bearing payloads retain ordinary loans,
ownership and returned-view checks. A borrowed view acquires no payload cleanup
obligation.
Rust-incompatible trait signatures report `E0038` at the `dyn` token.
Supertraits, associated-type bindings, lifetime-generic methods, by-value
receivers and `Self: Sized` method exclusions retain their specific refusals.

### Owned trait objects

`Box<dyn Trait>` owns a concrete payload and its allocation for the same
interface shapes. An expected type in a binding, argument, result, field or
`Vec` element position can coerce `Box<T>` to `Box<dyn Trait>`. For example,
`let components: Vec<Box<dyn Component>> = vec![Box::new(First), Box::new(Second)];`
uses ordinary implementation selection for both concrete types. The coercion
transfers the existing allocation. Receiver lookup considers methods on the box
before dereferencing it to the interface. A shared method can borrow the box's
payload, and an exclusive method needs mutable access to the box. `&*owner` and
`&mut *owner` create borrowed trait objects using the owner's loan.

The erased box moves like any other box. Its destruction runs the concrete
payload's custom destructor and field cleanup before releasing the allocation.
Explicit drop, scope exit, replacement and early return use the same cleanup.
The payload cannot contain views. Its capabilities remain affine owners.
A trait-level `#[drop_authority(file_close, file_write)]` bounds complete
owning cleanup, including custom Drop and every structural field cleanup.
An absent attribute means empty owning cleanup; it does not constrain static
destruction of the concrete type. Methods and destruction have independent
promises. Every owning witness is checked even when unused, and borrowing an
owner does not charge its cleanup promise. `Rc<dyn Trait>` and downcasting
remain outside the supported forms.

## Declared regions and closures

Fixed callable input regions create private definition-verification obligations.
Reference leaves through aliases/tuples/nominal fields must outlive required regions
using input facts and declared/implied outlives edges; local storage cannot prove a
universal input region. Helper calls transport fixed type-family leaf requirements.
A fixed closure input cannot satisfy a fresh higher-ranked input.
On a function type parameter, `F: for<'a> Fn(&'a T) -> U` accepts one named
binder used once on a direct input reference. `FnMut` and `FnOnce` follow the
same rule for owned results. `Fn` and `FnMut` also support lending bounds such as
`F: for<'a> Fn(&'a T) -> &'a U` and
`F: for<'a> FnMut(&'a mut T) -> &'a mut U`. The result follows the bound's
one direct reference input, freshly borrowed on each call. With one direct
reference input, `F: Fn(&T) -> &U` and `f: impl Fn(&T) -> &U` elide the binder.
Monomorphized closures use the existing return-origin contracts for identities
and descendants such as slice elements.

An ordinary free function can be used as a callable value in
`values.iter().map(twice)`, `let f = twice; f(&value)`, or a generic
`Fn`, `FnMut` or `FnOnce` argument. A generic item needs a concrete
application, such as `identity::<i64>`. Context can infer omitted arguments.
The value has an empty Copy environment. Its type identifies the resolved
declaration and its concrete type and const arguments. Imports and transparent
type aliases preserve that identity. Separate declarations or applications
have distinct types even when their callable signatures coincide.
Specialization uses an ordinary checked call with the selected instance's
authority and return-origin contracts. Elided reference inputs support
lending results.

A free function item can also name the lifetime of its only input. For
example, given `fn lend<'x, T>(v: &'x T) -> &'x T { v }`, the value
`lend::<i64>` satisfies `for<'a> Fn(&'a i64) -> &'a i64`. Each call chooses
its own lifetime. The same rule lets `FnMut` lend two different mutable
inputs while both results are live. A second exclusive loan of the same
input still conflicts with the first.

The function must declare one lifetime and take one direct reference with
that lifetime. An item path can supply type and const arguments, but cannot
select this lifetime explicitly. Its definition must work for every choice
of the lifetime. A helper that requires a borrow for the full named
lifetime can receive the input, but cannot receive a short-lived local.
This form admits no generic bounds or where predicates. After substitution the
referent must be concrete and contain no views. The result may be view-free
or a direct reference to concrete view-free data with the same or elided
lifetime. An unresolved caller type cannot establish this condition.

The checked body determines the origin of a returned view. Returning
the input itself preserves its identity. Returning an array element
borrows from the array. A static result cannot satisfy a lending bound
even when the input and result have the same written lifetime.
Static inputs, named inputs through aliases, nested views and tied inputs
remain outside this form. A lifetime that occurs only on the result still
requires static backing.
[Shared loans](../tests/conformance/pass/function_items/named_lending.vva),
[exclusive loans](../tests/conformance/pass/function_items/named_exclusive.vva)
and [fixed helper refusal](../tests/conformance/fail/function_items/named_fixed_helper.vva)
exercise these rules.

A callable signature mismatch points to the argument that supplies the item.
When an unnamed lending result holds a loan, the diagnostic names the resolved
function item whose call produced the result.

Keep a lent result within the actual argument's lifetime, and end an exclusive
result's loan before lending that referent again. Returning closure captures or
local storage, placing views in heap containers, and declaring static lending
results are refused. The binder cannot be shared by multiple inputs or placed
inside tuple or struct results. Multiple binders, binder outlives predicates,
erased callable view results and lending `FnOnce` are outside this form.

A declared trait application can carry one direct positional reference.
In a function bound, `T: Trait<&'static X>` requires the static application,
and `T: Trait<&'input X>` uses that function's declared lifetime. A single
binder in `T: for<'a> Trait<&'a X>` requires the application for any input
region. Inline bounds and where clauses share this rule, including
`where for<'a> T: Trait<&'a X>`.

An implementation may quantify its reference argument independently of its
receiver, as in `impl<'a, 'b> Compare<&'b [u8]> for &'a [u8]`. The same
implementation can prove either a fresh or a fixed application. A static
implementation proves the static application alone. An unconstrained type
parameter used only in the corresponding impl argument also permits every
input region. Fixed arguments consumed by trait calls still need their
ordinary reference origins to outlive the selected region. Both execution
routes run the resulting ordinary checked calls.

Supported regional arguments occur at most once as a direct input in each
required, nongeneric method. The referent and other trait arguments cannot
contain views. The standard `Add` contract permits an associated `Output`
with a checked return origin. Other regional contracts refuse region-dependent
results and associated members. Supertraits, implementation prerequisites
requiring region substitution, tied receiver regions, nested or shared binders,
and higher-ranked outlives predicates remain located refusals.
[Regional trait cases](../tests/conformance/trait_regions).

Named lifetime predicates such as `where 'long: 'short + 'other` on free
functions and inherent methods use the same region edges as inline lifetime
bounds. A method may name a lifetime declared by its enclosing impl. Both sides
must name declarations in that scope; the relationship retains its direction
and applies during unused-body checking and at calls. Queries show the written
relationship and exact lifetime declaration references; checked body edits and
function renames retain it. Inline bounds use the same declared names, with
enclosing impl bounds checked in their own scope. Directed return-origin
selection is limited to free functions and inherent methods; trait methods
retain exact lifetime-label agreement. Paired trait methods with inline
lifetime bounds must declare identical directed edges after method-local names
are paired by generic position; adding or dropping an edge rejects. Bounds
involving an enclosing lifetime remain located refusals until owner substitution
is implemented.
Ordinary results preserve invariance through mutable storage. An opaque result
lifetime instead requires its hidden references to outlive that lifetime,
without equating their stored lifetimes to it. Trait-method and implementation-header lifetime
predicates, anonymous or static lifetime predicates and higher-ranked
outlives predicates remain located refusals. No IR, independent
checker or runtime rule is added. These edges also apply to const-qualified
functions with mixed lifetime, type and builtin-usize constant parameters, and
to borrowed `T: ?Sized` referents. They preserve distinct opaque constant
captures and mutable-storage invariance.
[Lifetime where cases](../tests/conformance/pass/outlives_where_outer_impl.vva)
and [const-array opaque case](../tests/conformance/pass/outlives_const_array_opaque.vva).

### Named type-outlives bounds

Free functions and inherent methods admit named bounds such as
`where T: Clone + 'a` and inline `T: 'a`, including several bounds on one
parameter. The subject is the function's own type parameter; the lifetime may
belong to that function or its enclosing inherent implementation. Declaration
scope and directed lifetime edges are retained. For example, `T: 'long` and
`'long: 'short` establish `T: 'short`, without establishing the reverse edge.

An abstract type may contain borrowed data even when its temporary definition
layout has no fields. An opaque result with a lifetime bound therefore checks
all captured type dependencies, including dependencies inside owned structures,
enum alternatives, arrays and containers. It checks unused generic definitions
as well as concrete calls. Forwarding another opaque result retains its verified
hidden storage and declared type dependencies. Direct well-formed
`&'a T` and `&'a mut T` inputs imply `T: 'a`; an output annotation creates
no such assumption.

At calls, fixed callable input regions constrain the callee's type-outlives
obligations. Actual reference leaves must satisfy those regions, while an
abstract caller type needs an established bound. A fresh, unconstrained callee
lifetime may be chosen for that call. Existing reference-origin and mutable
storage checks continue to apply independently of the whole-type proof.
The [capture case](../tests/conformance/pass/type_outlives_capture.vva) and
[parser buffer case](../tests/conformance/pass/type_outlives_parser_fill.vva)
exercise these contracts on both engines. A later opaque-callable use can also
supply the producer's input type argument while the written slice parameter
retains its ordinary coercion and borrow contract.

This subset does not admit type-outlives bounds on nominal, alias, trait or
implementation headers, trait methods, associated family parameters or
nonparameter where targets. Static and anonymous type-outlives bounds remain
located refusals. Written regions in nominal arguments, function-pointer inputs,
invariant nested input storage and ordinary result lifetimes also remain
located boundaries for functions with type-outlives predicates: those forms
need caller-region instantiation. Direct outer reference inputs and direct
opaque result lifetime bounds use the proven contracts above. Opaque callable
outputs supplied by stored views still require a source contract for those
views.

Fixed callable inputs may retain loans independently of their result or callable
destruction. Effects track source roots; descendant access requires checked
result selectors, not mere source overlap. Shared stored-descriptor access retains
the exact holder and suspends its parent reborrow. Repeated calls revoke obsolete
overlapping permissions; branches union possible effects and retain only justified
permissions. Effects use finite monotone loop replay; initialization/loan backedges
still require equality, except that an exact entry view may widen to the bound
an advancing loop leaves (`rest = &mut rest[2..]`) and replay the body.

Named local lifetimes check even in unused/lifetime-only definitions, including
delayed initialization, patterns, aliases, fields, replacement and later Some after
None. Loans persist across moving/dropping/replacing descriptors; checked current
holders/descendants retain permissions. Elided annotations allow shorter reborrows;
undeclared names reject even in dead source. Storage annotations constrain earlier
and later contents through exact transfer identities and backward requirements,
then a private verifier checks reachable stores. These observations only restrict.

Typed views retain their visible leaf regions separately from referent origins.
Shared descriptor views may shorten access without shortening the original;
nested mutable views preserve invariance and constrain stored descriptors too.
Requirements follow checked transfers, constructors, exact result selectors, named/
input-tied outputs and fixed callable inputs. Fresh reborrows prove their issuing
chain; moving/copying a descriptor retains its original contract.
Finite projection cycles use a visited worklist; bounded result projections,
growing recursive equations and explicit generic arguments with named reference
regions (including concrete aliases, calls, constructors and patterns) remain
E_UNSUPPORTED pending type-instantiation contracts. Infer the arguments or use
elided reference arguments where sufficient. Borrowed slice elements with named
reference leaves need a collection inventory and remain unsupported.

Annotation metadata uses the compiling body's actual local/projection/instruction
identities. Probes publish none. Closure bodies may require regions for exact
capture leaves; each construction proves them from actual sources, and capture
remapping transforms metadata too. Concrete type equality grants no region.
Private annotations cannot be declared in text IR or change its acceptance/meaning.

Closures lower to environment structs plus ordinary functions. Body operations
select captures by source binding identity/order, including disjoint fields.
Owned captures move; shared/mutable captures use loans; unique immutable access to
a captured mutable-reference descriptor retains exclusivity. Capture destruction
uses capture order, with projections of one root in field order. Last-use cleanup
may end reference captures while owned captures retain lexical destruction.

Fn/FnMut/FnOnce choose shared/mutable/consuming calls statically. Rigid bounds and
specialization retain that selection. Callable equations can infer inputs/results,
including result-only generic parameters, but grant no origins; signatures still
validate. Contextual/inferred parameters, irrefutable patterns, nested closures
and borrowed adapters work. Environments have ordinary Copy/cleanup rules.

Inferred return types constrain shape without granting reborrows: returning a
captured mutable reference consumes it and requires FnOnce, through constructors,
tuples, branches, loop breaks and explicit returns. Declared outputs retain
coercion behavior; inferred struct-update bases only supply equations.
Partial return annotations need per-position coercion evidence, and contextual
FnOnce demands do not yet authorize captured escaping reborrows.
Unique visible compatible method headers can provide conditional closure equations;
primitive inventory precedes competing traits, but full selection still checks.
Ambiguous/incomplete domains supply none; structural patterns wait for reference shape.

Shared/mutable calls never lend owned environment storage. Results come from
captured reference origins, arguments or static storage, with per-leaf contracts.
Checked body observations may narrow candidate origins, followed by full independent
IR checking; they grant no authority. Disjoint mutable outputs stay disjoint, and
shared results may outlive reference-only environments while owners live.
Generic/associated result families can refine similarly: acyclic callees first,
recursive groups conservatively. This does not prove unused generic hidden effects.
Implicit capture of stored views in opaque generic results and dynamic lending callables remain unfinished.
Only borrowed_closure_escape remains pending; concurrency uses isolated processes and owned messages, not shared-address-space threads.

## Source library

| Facility | Source behavior and lowering | Limit or rewrite |
| --- | --- | --- |
| Text/String | Literals are immutable module-long UTF-8 views; str is unsized and shared. len counts bytes; is_empty/as_bytes/to_string preserve origins. String privately owns Vec bytes; Clone/clone_from copy valid bytes and reuse target capacity; equality compares length/bytes. | Bare/mutable text rejects. String.parse requires text.as_str().parse::<T>(); String.split uses text.as_str().split(separator). as_str currently revalidates UTF-8. |
| str::from_utf8 | Checked runtime validation returns source Result<&str, Utf8Error>, borrowing original bytes. Utf8Error is an opaque marker. | No unchecked conversion or error-position/length API. |
| Text methods | Prefix/suffix, contains/find/rfind, ASCII case/comparison, repeat/replace, bytes/chars, LF/CRLF lines, strip_prefix, split_once and split (including empty patterns). `str::split_ascii_whitespace` borrows nonempty UTF-8 words from either end and splits only on bytes 9, 10, 12, 13 and 32. Pattern shares text/char needles. Integer decimal parse covers twelve types with validity/range checks. | General Unicode case conversion and str.trim are unsupported. std::str::trim_ascii(value) strips only bytes 9..13 and 32, preserving Unicode spaces. Only proved ASCII literals receive an automatic trim edit. Borrowed iterators retain owners. |
| Character helpers | UTF-8/UTF-16 lengths, ASCII predicates/case, Unicode whitespace/control, to_digit and to_string. | Operate on Unicode scalars, never arbitrary code points. |
| Formatting | Arguments evaluate once in order; macros call source String/Formatter traits. Display, Debug ?/#?, x/X/b/o, positional/named/captured arguments, escaped braces, fixed width, Unicode fill, alignment, sign/prefix/zero padding. Explicit zero width remains distinguishable. | write!/writeln! target String (Write in scope) or Formatter; arbitrary Write sinks, f64 formatting, x?/X? debug modes and dynamic width/precision remain unsupported. Errors stop later formatting; format! traps on failure. |
| Debug | The declared std::fmt::Debug trait formats integers, f32, bool, char, str/String, references, Box, slices/arrays/Vec, BTreeMap/BTreeSet, HashMap/HashSet, Option/Result, unit and tuples of one through twelve fields. Source DebugStruct/DebugTuple/DebugList/DebugMap/DebugSet builders preserve field order, child options, lazy alternate indentation and partial output on errors; all support finish_non_exhaustive. Map key/value sequencing is checked, and an error suppresses later child formatting. Collection Debug requires Debug bounds without Ord. derive(Debug) generates ordinary checked struct/enum implementations, including generic field obligations before use. | Unicode escaping follows the library's Unicode 17.0.0 table. Builders retain the formatter's exclusive loan, not their entry arguments. No byte inspection, reflection intrinsic or opaque formatting authority is added. Iterator-based entries and f64 Debug remain absent. |
| Option/Result | Canonical source declarations and re-exports; conditional derives, views, owned and/or/transpose and selected map/default combinators. Eager arguments evaluate before call, lazy callbacks only on selected variants; unused captures/payloads still clean up normally. | Some nested receiver expressions need annotations. Option::expect evaluates its message but retains fixed trap text. Result::unwrap omits its dynamic error payload and reports the callee site; all sites retain their source path and line. To retain errno and the operation site, use an already granted output writer: `match operation() { Ok(value) => value, Err(errno) => { output.write(format!("operation: errno {errno}\n").as_bytes()); panic!("operation failed") } }`. |
| Option extras | xor, zip/unzip, flatten, replace/insert/get_or_insert, is_some_and/is_none_or, ok_or/ok_or_else. None predicates yield false/true respectively. filter borrows the payload then keeps/drops the owner. | Returned views preserve selected input/factory origins. |
| Option<&T>/Option<&mut T> | copied uses Copy without Clone; cloned invokes Clone once for Some, never None. | Owned clones may be independent, but nested views retain external origins. |
| Vec/slice access | is_empty/get/first/last and mutable slice counterparts; invalid get returns None, including usize::MAX. contains borrows query/elements and uses eq in order without copying/consuming. | Returned references retain collection footprints. |
| Collection copying/equality | extend_from_slice/to_vec clone in order; empty input does no clones. Vec Clone requires Clone; equality requires only PartialEq, checks length then element ==, and Vec ne negates the whole result. Nested types/floats/custom implementations follow selected traits. | Inherent clone/ne cannot replace generic contracts. Arrays use array[..].to_vec(); helper signatures and element constraints check independently. |
| Slice/Vec helpers | starts_with borrows. copy_from_slice needs Copy and equal lengths, with array receivers written as array[..].copy_from_slice(source). Predicate split retains empty groups at delimiters. clear/truncate destroy removed elements forward. `Vec::remove` transfers the indexed element, shifts the tail in order and traps if the index is out of bounds. Stable sort/sort_by_key, retain and remove use ordinary checked source. sort_by_key requires only an ordered key, and keeps equal-key elements in their input order. | Further primitive conversions, Sum/FromIterator and exclusive iter_mut need their own contracts. |
| Ordered maps/sets | BTreeMap uses an indexed AVL arena/free slots with logarithmic lookup/insertion/removal; BTreeSet reuses it. Sorted shared/owned iteration, map keys/values/first_key_value/pop_first/retain and set first/pop_first. Clear/drop and partially consumed iterators destroy in key order; Clone/Default/equality ignore arena shape. | Entirely source algorithms over existing storage, not new trusted primitives. |
| Generational arenas | `std::arena::Arena<T, Kind>::new()` mints a nonzero execution-local incarnation; Copy value handles retain the nominal Kind, incarnation, slot and generation. get/get_mut lend temporary checked views, remove moves the value, and each lookup/removal validates all three runtime coordinates; removal increments the generation or retires an exhausted slot. | Distinct Kind is rejected statically. Inferred [brands](#branded-arena-handles) refuse proven foreign uses with E_BRAND. A runtime mismatch returns None or false. IDs and handles are execution-local. Generic field privacy is source-checked. [Million-node specimen](../examples/object_graph/README.md). |

### Heap and stable key ordering

`std::collections::BinaryHeap<T>` provides `new`, `len`, `is_empty`, `peek`,
`clear`, `into_vec`, `Default` and conditional `Clone`. With `T: Ord`,
`push` and `pop` maintain a max-heap. Empty `peek`/`pop` return `None`;
`peek` borrows the actual owner. Equal elements have no stable pop order.
`into_vec` transfers every value in unspecified heap order. Ordinary owning
cleanup destroys the remaining values on normal scope exit or early return.

`Vec<T>::sort_by_key<K: Ord, F: FnMut(&T) -> K>` sorts ascending and preserves
input order within each equal-key class. T needs neither ordering nor copying.
The key must describe a consistent order; the number of calls is unspecified.
This Vec surface uses stable checked source merge sorting with O(n log n) key
calls and O(n) auxiliary storage. Heap push/pop use logarithmic comparison
paths, with existing amortized Vec growth for push. These are algorithmic
bounds, not a measured speed claim.

Both operations transfer existing affine owners without cloning payloads.
[Collection qualification](../tests/collection-ordering/README.md) defines the
permutation, ordering, stability and normal-exit drop laws and their independent
mutants. They are tested laws, not additional facts trusted by the IR checker.
Slice/array key sorting and custom ordering traits remain separate work.

### Copy on write and double-ended collections

`std::borrow::Cow<'a, B: ?Sized + ToOwned>` is an ordinary enum containing
`Borrowed(&'a B)` or `Owned(B::Owned)`. `ToOwned::Owned: Borrow<Self>`
connects the representations: sized `Clone` values own their own type, `str`
owns `String`, and a cloneable slice owns `Vec<T>`. `clone_into` replaces
the target using this contract; the sized blanket implementation uses
`Clone::clone_from`.

`to_mut` materializes a borrowed value once, then returns a mutable view of the
owned payload. An already owned payload is reused. `into_owned` materializes
a borrowed value and moves an owned value. Cloning a borrowed Cow preserves the
view; cloning an owned Cow uses the referent's `ToOwned` implementation.
Ordinary enum cleanup drops each owned payload exactly once. `Borrow`, `AsRef`,
`PartialEq`, `Eq`, `Debug` and `Display` delegate to the declared referent
contracts. Owned payloads that contain views retain those external origins.

`std::ops::Deref` declares `type Target: ?Sized`. Unary `*` on a source
implementer calls the ordinary checked `deref` helper, while references and
Box keep their existing behavior. `&*cow` and explicit `deref()` borrow the
referent. Mutating through this shared view refuses; use `to_mut` first.
General method autodereferencing and `DerefMut` remain outside this surface.

`Cow::from(&value)` uses the inherent borrowed constructor. Ordinary
`From<String>` and `From<Vec<T>>` implementations support owned
`Cow::from(value)`, qualified `From::from` and owned `into()`.
A borrowed `From<&B>` trait implementation or borrowed `into()` needs a
region-dependent result and a regional nominal receiver. The inherent
constructor carries its ordinary input/result loan. Cow values containing views
still cannot be stored in heap containers, including `Vec<Cow<'a, str>>`;
these declarations do not certify such a consumer's whole program.

`std::vec::IntoIter` reexports the existing owning iterator. `std::iter::Rev`
and `DoubleEndedIterator::next_back` reverse owning and shared slice iteration;
`enumerate().rev()` retains original indices and underlying element origins.
`ExactSizeIterator::len` reports remaining elements. Owning iteration uses
front/back cursors over ordinary optional slots; partially consumed iterators
drop the remaining payloads in forward order.

`std::collections::VecDeque` is an ordinary ring over `Vec<Option<T>>` with
front/back push and pop, checked access, reserve/capacity, clear, truncate,
append, shared and owning iteration, Clone, Default and conversion from Vec.
Growth and wraparound preserve logical order. Truncate and cleanup destroy
removed elements in forward logical order. It shares the existing heap-element
and view restrictions. The qualified intrinsic `std::vec::Vec<T>` path keeps
its existing behavior; importing the intrinsic `Vec` with a use alias remains
a located refusal.

### Checked interior mutation

`std::cell::Cell<T>` and `std::cell::RefCell<T>` (also under `core::cell`) are
sealed library values with independently checked storage. Through a shared
reference, `Cell` offers `get` (Copy payloads), `set`, `replace`, `take`
(Default payloads) and `update`. `into_inner` consumes the owned cell. It never
lends its payload, so each primitive transition copies or exchanges it whole. `RefCell` offers `borrow`,
`borrow_mut`, `try_borrow`, `try_borrow_mut`, `replace`, `replace_with`,
`take` and `into_inner`. Both implement Clone, Default, PartialEq, Eq and
Debug under Rust's bounds, with `RefCell { value: <borrowed> }` while an
exclusive borrow is live.

`Ref<'b, T>` and `RefMut<'b, T>` are affine guards. They dereference to the
payload wherever a reference or Box would: `*guard`, field and index
selection, method calls and formatting; a `RefMut` in a mutable binding or
behind `&mut` also assigns. A guard releases its borrow when it is destroyed,
at the same point Rust destroys it: the end of its binding's scope, the end of
the statement that created a temporary guard, or `drop(guard)`. A match,
`if let` or `while let` scrutinee keeps its temporaries through the arms; an
`if` or `while` condition and a match guard release theirs first. Guards
move into and out of functions and view aggregates under ordinary per-leaf
origin contracts. Explicit guard lifetime annotations and declared outlives
relations preserve those contracts; an unrelated longer lifetime is rejected.
A returned payload view must borrow the guard itself, including when the guard
arrived as a function argument.

Multiple shared borrows may overlap. A conflicting `borrow` or
`borrow_mut` traps where Rust panics; there is no unwinding, so no destructor
runs afterwards. `try_borrow` and `try_borrow_mut` return `BorrowError` or
`BorrowMutError` instead. A view of the payload cannot outlive its guard, and a
cell cannot move or be destroyed while a guard exists: both refuse with
`E_BORROW`, as Rust refuses them.

Neither cell type is Sync. A cell is Send when its payload is Send; guards
are neither Send nor Sync. A shared reference to a cell therefore cannot
satisfy a Send requirement.

| Form | Meaning | Rejection or rewrite |
| --- | --- | --- |
| Shared mutation | A shared reference no longer implies that the bytes inside a cell are unchanged across a call or a cell operation. Bytes outside cells keep that guarantee. | None. |
| Payloads | Any sized owned value, including Vec, String, Box and nominal types with destructors. Each owned payload is moved out or destroyed once, including custom cleanup during replacement and cell destruction. | A cell cannot store a view, including `Cell<&T>` and a guard: `E_BORROW`. Store an owned value or an owner index. |
| Guards in storage | Locals, parameters, results and view aggregates. | Guards are views, so `Vec<Ref<T>>` and `Box<RefMut<T>>` refuse with `E_BORROW`. Keep each guard in a local. |
| Tail expressions | A temporary guard in a block's tail expression is released before the block's locals, so `cell.borrow().len()` may end a function that owns `cell`. | Rust 2021 refuses that form (E0597); bind the value to a local first for a program both accept. |
| Other cell forms | None. | `get_mut`, `swap`, `Ref::map`, `Ref::clone`, `Ref::leak` and a source `DerefMut` trait are not implemented. `UnsafeCell`, `OnceCell`, `LazyCell` and interior-mutable statics keep `E_CAPABILITY` or the static refusal. Unsized payloads refuse. |

Cases: [cells](../tests/conformance/cells/cell_values.vva),
[aliasing writes](../tests/conformance/cells/cell_shared_alias.vva),
[guards as values](../tests/conformance/cells/refcell_guard_contracts.vva),
[named guard regions](../tests/conformance/cells/refcell_annotated_guard.vva),
[payload destruction](../tests/conformance/cells/cell_payload_drop.vva),
[temporaries](../tests/conformance/cells/temporaries.vva),
[conflict trap](../tests/conformance/cells/refcell_conflict_writer.vva). The
[representation](ir.md#interior-mutation) is part of the checked IR.

### Deterministic hashing and hash collections

`std::hash` provides ordinary source `Hash`, `Hasher` and `BuildHasher`
contracts, `DefaultHasher`, `RandomState` and `BuildHasherDefault<H>`.
The default hasher is 64-bit FNV-1a followed by a fixed fmix64 avalanche,
which mixes high input bits into the low bucket bits. Integer helpers write
little-endian bytes; `RandomState` always constructs the same default state and
reads no entropy. The fixed `DefaultHasher` algorithm and deterministic
`RandomState` are velvalia extensions; Rust does not specify these guarantees.
FNV-1a is neither a cryptographic hash nor protection against deliberately
colliding keys.
Custom builders use `with_hasher` or `with_capacity_and_hasher`.

`Hash` covers the twelve integer types, bool, char, unit, tuples through twelve
fields, str/String, slices/arrays/Vec, Option, references and Box. References
hash their referents. String and Vec delegate to their borrowed representations;
strings terminate their byte sequence, sequences include their length, and
Option includes its variant. Equal keys must hash equally. Custom `Borrow<Q>`
implementations must preserve the key's equality and hashing meaning.
`#[derive(Hash)]` supports named, tuple and unit structs and enums through an
ordinary generated implementation of the canonical `std::hash::Hash` trait.
The method's `Hasher` bound must also resolve to the canonical library declaration.
Reexports of either standard trait retain that identity; a distinct shadowing
trait rejects, including one with a blanket implementation for standard hashers.
The generated `hash<H: Hasher>(&self, state: &mut H)` calls the exact field
trait implementation in declaration order, with shared field borrows and an
explicit reborrow of the mutable state. Inherent methods named `hash` cannot
replace those calls. Unit/empty structs hash no fields. Nested derived values,
references, tuples, Option, Vec and String use their ordinary Hash contracts.

Enums with multiple variants first write the selected discriminant, then hash
that variant's fields in declaration order. The discriminant uses `isize` by
default or the integer type named by `repr`, through the corresponding Hasher
method. Derived enum discriminants retain the ten representations through
64 bits, including usize/isize. `#[repr(i128)]` and `#[repr(u128)]` with derived
Hash remain explicitly refused, even though wide fields and ordinary wide Hash
implementations are supported. This hashing rule does not add a
representation/layout ABI promise. Explicit
constant paths and arithmetic retain their authored expressions; following
implicit variants add their offset in the representation, including a valid
signed run across its full range. Single-variant enums hash only their fields,
and a unit singleton writes nothing. Empty enums have an ordinary empty Hash
body; no safe value can invoke it. Struct field sequences and enum tag/field
sequences match equivalent hand-written implementations.

Each declared type parameter gains a Hash bound in the generated implementation;
lifetime and const parameters are not trait-bounded. Declaration defaults are
removed from implementation binders, and existing bounds/where predicates are
preserved. Ordinary generic definition checking rejects a non-Hash field even
without a call, and using a generic derived type with a non-Hash argument rejects.
Duplicate derives and overlapping manual implementations reject. Const parameters
on nominal declarations and execution of local nominal declarations retain their
existing separate refusals.

The parser's generated graph has an independent complete origin validator:
canonical Hash/Hasher and nominal identities, generic contracts, exact field
sequence, enum arms/tags, state reborrows, lexical containers and unique generated
node ownership must agree with the defining declaration. Both standard traits are
authenticated through their library declaration identities. The nominal target
is anchored to the parsed declaration's module and structural item container;
resolved node scopes and generated block parents must retain that owner, including
when every generated context is changed together. Queries identify these methods
as `derive-hash`, and direct source edits of their unwritten bodies refuse.
No new checked-IR operation, trusted checker rule, runtime hashing operation or
heap-view permission is introduced.

`std::collections::{HashMap<K, V, S = RandomState>, HashSet<T, S = RandomState>}`
own entries in checked source storage. Buckets contain indices, and ordinary
loans govern returned views. Hash implementations for references do not permit
views in heap containers. Construction, length and iteration need no key
comparison bounds; key operations require `Eq + Hash` and a `BuildHasher`.
`Default` constructs the chosen builder through `S::default()`.

| Surface | Operations and behavior |
| --- | --- |
| Construction and capacity | `new`, `with_capacity`, custom-builder constructors, `default`, `len`, `is_empty`, `capacity`, `reserve`, `hasher`, `clear`. Capacity and reservation describe the bucket load threshold; entry storage grows separately. |
| Map lookup and mutation | `insert`, `get`, `get_mut`, `get_key_value`, `contains_key`, `remove`, `remove_entry`, `retain`. Insertion returns the replaced value and preserves an equal stored key. |
| Borrowed lookup | `K: Borrow<Q>` with `Q: ?Sized + Hash + Eq` permits str lookup in a String-keyed map and slice lookup in a Vec-keyed map. |
| Entry | `entry`, `key`, `or_insert`, `or_insert_with`, `or_default`, `and_modify`, and occupied/vacant access, insertion and removal. Vacant insertion moves the key once; lazy defaults run only for a vacant entry. |
| Shared and owned iteration | Map `iter`, `keys`, `values`, owned `into_iter`, shared `IntoIterator`, and `drain`; sets provide corresponding key iterators. Shared, owned and drain iterators expose their remaining length through `ExactSizeIterator`. Dropping a drain or owning iterator drops its remaining entries. |
| Collection traits | `FromIterator`, `Extend`, `Clone`, `PartialEq`, `Eq`, and `Debug`. Equality compares membership and values independently of insertion order. Existing Vec-returning `collect` remains unchanged. |
| Set operations | `insert`, `contains`, `get`, `remove`, `take`, `retain`, `union`, `intersection`, `difference`, `symmetric_difference`, `is_disjoint`, `is_subset`, and `is_superset`. |

Iteration follows insertion order, including after growth and compaction.
This insertion order is an velvalia extension; Rust leaves hash iteration
order unspecified.
Replacing a value leaves its position unchanged; removing and reinserting a
key places it last. Set difference and intersection follow the left set.
Union visits the left set, then right-only elements; symmetric difference
visits left-only elements, then right-only elements. Debug uses this same order.

Bucket chains give constant lookup work when collision chains remain bounded;
the worst case is linear in the number of entries. Insertion and removal
include amortized growth and compaction costs. Stable compaction bounds the
retained entry slots by the live population, so a complete iteration is linear
in that population, independently of reserved bucket capacity. Growth initializes
the new bucket array; clear and drain setup also visit the retained bucket array.

`iter_mut` and `values_mut` are lending cursors. `IterMut::next` returns one
`ValueMut` with `key`, `get` and `get_mut`; `ValuesMut::next` returns one
mutable value view. A result cannot remain live across the next mutable cursor
call. These cursors do not implement `Iterator` or `IntoIterator`, so use
`while let` or their consuming `for_each` methods. Map mutable `for_each`
takes separate key and value arguments. Rust-style escaping mutable iterator
pairs and `for` iteration over a mutable map remain unsupported. Explicit
entry, drain and mutable-cursor type annotations include the builder parameter;
the existing lifetime-bearing default-type-parameter boundary remains.

Shared `map[&key]` indexing selects the canonical ordinary `std::ops::Index`
implementation and traps when the key is absent. The returned view borrows the
map; mutating the map while that view is live refuses. The receiver is evaluated
and borrowed before the key expression, each once. A mutable reference key is
shared-reborrowed for map indexing. Unresolved integer literal queries use the
integer stored-key type when matching the known receiver leaves only the
reflexive Borrow implementation. Every query still requires its declared
Borrow proof.
Vec/slice borrowed queries work through `get` and related methods; `map[slice]`
remains a projected slice/positional trait-region witness boundary. Primitive array, Vec and slice
indexing retain their existing paths. An untyped index whose receiver contract
remains unresolved retains the existing `usize` context for those built-in
sequences. If lowering instead finds a nominal receiver with candidate Index
implementations at that defaulted site, it requires a receiver or key annotation
rather than choosing an implementation from the sequence default. Other missing
Index implementations name the receiver in the refusal. Range syntax keeps the
existing built-in view rules; nominal range indexing remains unsupported.
`IndexMut` is not provided; use `get_mut` or an entry method. No hash-table
operation adds checker authority.

### Borrowed formatting arguments

`format_args!` evaluates each argument once in written order and produces
`std::fmt::Arguments<'a>`. Construction does not render values or allocate:
nonliteral arguments live in a stack environment of shared references, paired
with a checked deferred formatter. Literal-only arguments retain static text.
Arguments are Copy and Clone; copying or forwarding them preserves the original
loans. Moving, mutating or destroying a borrowed owner while the Arguments value
remains live is refused. Direct let initializers extend formatting temporaries
through the binding scope; ordinary function calls do not confer this extension.
A formatted value cannot return a descriptor borrowing its local environment.

Display and Debug render the same deferred text through ordinary source traits.
`std::fmt::format`, `std::fmt::write` for String, and String/Formatter
`write_fmt` accept Arguments. The supported format specifications are the same
as format!/write!: fixed width and the existing display/debug/radix options.
Errors stop later formatting, while format! traps on a formatting error. Rendering
may allocate through the existing String implementation. Formatting encoding
remains in source, with no byte inspection, output capability or ambient effect.

The source builtin concat! folds string and character literals, including nested
concatenations, empty input and trailing commas, into static text. Numeric, boolean
and byte literals are outside this bounded concatenation contract. Macro-produced
format strings require explicit named arguments; implicit capture remains limited
to literal tokens. Parenthesized format strings refuse as in Rust.

Macro captures follow the format literal's syntax context, including forwarded
literals. Exact origin replay binds the builtin kind, normalized arguments,
literal and capture context to input bytes. Deferred helper identities use source
expression identities, not byte offsets; checked edits recompute their bodies.
The existing reference-completeness rule conservatively refuses renames around
implicit captures; explicit argument references and body replacement stay checked.
The current incremental frontend checkpoint conservatively declines inputs with
format_args because it does not serialize generated helper state.

`as_str()` returns Some for literal-only construction and None for deferred
arguments. Its declared result conservatively carries the Arguments input
lifetime, rather than Rust's static result lifetime: static nominal reference
fields are outside the current source contract. An attempted static extraction
therefore remains a located refusal. Arguments are not Send, Sync or Data;
arbitrary Write sinks, f64 formatting and dynamic width/precision
retain their existing boundaries.

Option/Result also provide map, map_or/map_or_else, and_then/or_else/unwrap_or_else;
Option has filter and Result map_err. A map_err closure needs known input/result types: annotate the missing type. For a literal.to_string() result use |_| -> std::String { literal.to_string() }; this supplies the result type while preserving receiver evaluation and the closure's capture/return/? scope. String ordering/from conversion, scalar
ASCII helpers and min/max are ordinary source conveniences, not general trait evidence.
[Formatting case](../tests/reference/formatting.vva).

Iteration resolves source Iterator::Item/next and IntoIterator evidence.
Collection for holds iterable temporaries in an outer match, loops over next and
binds each item with an irrefutable let. Non-unit bodies/refutable patterns reject;
break/continue/return/exhaustion preserve item/iterator cleanup. Numeric ranges
share binding machinery. No iteration IR operation or nominal-name shortcut exists.
Shared Vec/slice/map/set and owned Vec/Option/map/set/fixed-array iteration are
supported. Returning an element view can retain the loop iterator temporary;
for an immutable self field of canonical Vec type, index self.FIELD directly
and advance before the original body, preserving continue and order. Custom
iteration/index/deref or iterator cleanup needs its own proof.
IntoIterator for &mut Vec<T> is absent: evaluate the collection once, then use
an index loop that advances before borrowing each element, so continue still
progresses. Borrowed arrays use &values[..] for shared slice iteration.
Fixed arrays use the standard by-value implementation; Copy arrays remain
usable afterward, and affine arrays transfer their elements to the iterator.

enumerate/skip/take/zip are source adapters; chain currently needs identical
iterator types to prove Item equality. map/filter/filter_map/inspect store the
iterator/callable. filter/inspect borrow fresh items; map/filter_map transfer them.
Adapters follow next even after a previous None and do not silently fuse.
fold/for_each/count stop at first None and consume in order; fold owns its accumulator. collect returns Vec<I::Item>, preserving ownership and order; use HashMap::from_iter or HashSet::from_iter for the new ordinary FromIterator implementations. Range values call ordinary source constructors in std::range, with each written endpoint evaluated once. Range, RangeFrom and RangeInclusive implement source Iterator/IntoIterator for all twelve integer types; advancing uses the selected scalar arithmetic policy, and an inclusive maximum is returned once before exhaustion without incrementing past it. Range indexing keeps its existing borrowed-view rules, and directly bounded numeric for ranges keep their endpoint semantics. [Consumer cases](../tests/reference/iterator_consumers.vva).
any/all borrow the iterator mutably, pass items by value to FnMut and stop at a
decisive result/None; empty answers are false/true. Iteration resumes after that
consumed item; callbacks/captures drop on return and remaining items stay owned.
find borrows predicate inputs and returns the matching owned item; position
consumes and returns an index. Receiver evaluation precedes callback construction.
Owned temporary receivers, including projected/indexed values, are writable without
making named bindings or shared references mutable.
[Iterator/Option case](../tests/reference/iterator_options.vva).

### Core facade and integer contracts

An unshadowed external `core` root selects the source core facade. Lexically
declared modules, aliases and generic parameters keep their own identities.
The facade reexports `borrow`, `cmp`, `fmt`, `iter`, `marker`, `mem`,
`num`, `option`, `result`, `slice`, `str` and its prelude; its `ops`
module exposes the admitted range contracts. This namespace is a source graph
over the same library declarations used by `std`.

`Borrow<T>` and `BorrowMut<T>` provide same-value borrowed projections.
`cmp::min/max` and the prelude's `ScalarOrder::cmp` use the ordinary `Ord`
contract. Dot calls to `cmp` compare borrowed values and return
`cmp::Ordering`. The address values use their existing derived ordering.
`Ordering::then` uses its second value on equality. `Ordering::then_with`
calls its callback once on equality. The qualified builtin `Ord::cmp` path
remains unsupported.

`slice::Join<str>` borrows a separator and builds a `String` from slice or
array elements implementing `Borrow<str>`. It preserves UTF-8 and inserts
the separator between adjacent pieces, including empty pieces. The source
prelude supplies the join method. Ordinary dot calls keep an existing source
method when one applies. The heap-view rules still govern the construction of
any sequence containing references. The source trait takes its unsized
separator parameter by reference.

`mem::drop/replace/take`
compose the existing ownership operations, with `take` requiring `Default`.
The facade does not introduce a public layout-inspection or raw-memory API.
`NonZeroUsize::new` rejects zero and `get` returns its stored value; its field
is private. Copy, Clone, comparisons, Display and Debug use that checked value.
Its source representation carries no Rust niche or external ABI claim.

Primitive `MIN/MAX` paths for the twelve integer types select typed constants
from the source integer module. The primitive must be written directly to use
this library mapping. A local
module or generic parameter named `usize` prevents the primitive shortcut.
An absent integer library refuses the spelling rather than supplying a hidden
value. The source `SaturatingArithmetic::saturating_add` implementations use
checked addition and the corresponding typed limit on overflow.

### Primitive method selection

For the twelve integer types, f32, f64, bool and char, stable inherent members follow the
[Rust receiver search order](https://doc.rust-lang.org/reference/expressions/method-call-expr.html):
try the receiver, its shared borrow and its exclusive borrow at each dereference
level. An inherent member wins over a trait only at the same receiver position.
Thus a trait `rotate_left(&self, ...)` on an explicitly shared integer can win
before the integer's by-value inherent method. Higher-priority trait defaults and
reference implementations use the existing trait selection and loan checks.

The grouped name/signature inventory is the stable Rust 1.97 primitive API;
nightly and later additions are not reserved. Integer signedness and the u8
ASCII members remain distinct. i128 and u128 use the same grouped inventory;
f32 members come from the checked source library listed under
[single-precision floats](#single-precision-floats). Existing direct operations and the exact
source CheckedArithmetic, SaturatingArithmetic and ByteAscii declarations provide
implemented behavior; a same-spelled user trait cannot become one of those
providers. No arithmetic body or checked-IR operation is added by lookup. These source providers also
admit type-qualified calls such as `i32::checked_add(40, 2)` and
`u8::is_ascii_digit(&byte)`, with the same declaration identity and signature.

A missing inherent member gives a located `E_UNSUPPORTED` naming `Type::member`
instead of selecting a lower-priority user trait. Incompatible arguments do not
restart lookup. The same boundary applies to type-only associated calls; an
associated function without self does not reserve a dot-call name. Explicit
`<Type as Trait>::member(...)` remains intentional trait selection, and a generic
call retains its definition-time trait choice after specialization. Primitive
aliases keep primitive identity in values and argument types; nominal lookalikes
keep their own identity. A type alias used as an associated receiver, such as
`type Wide = i128; Wide::from(42i64)`, retains the pre-existing nominal-constructor
path limitation, also present for narrow integers. Write the primitive receiver
directly, such as `i128::from(42i64)`.

`Bound`, `Range`, `RangeFrom`, `RangeTo`, `RangeToInclusive`,
`RangeFull` and `RangeInclusive` are ordinary source values. All six range
forms implement `RangeBounds<T>`. This initial `contains` contract compares
the same `T: PartialOrd`; heterogeneous comparisons need a separate contract.
Inclusive iteration retains its exhaustion state, so bounds and containment
reflect an exhausted range. Integer iterator advancement follows the scalar
arithmetic policy, including checked wide debug-mode steps; inclusive iteration
stops at its endpoint without an overflowing increment.

`core::slice::Iter<'a, T>` names the existing shared slice iterator.
`Copied<Iter<'a, T>>` requires `T: Copy`; `Cloned<Iter<'a, T>>` invokes
`Clone` for each yielded element. Both adapters retain the source borrow.
The current adapters cover this concrete iterator family; arbitrary borrowed-item
iterator families need their own proof. `str::CharIndices` reports UTF-8 byte
offsets paired with Unicode scalar values. `str::FromStr` has an associated
error type and admits user implementations; the twelve integer implementations
use checked decimal decoding, including both full 128-bit ranges.

### Phantom ownership markers

The frontend authenticates the canonical zero-field `PhantomData<T: ?Sized>`
declaration and its unconditional derived value traits. Its nominal application
retains `T` in source inference, generic obligations and type-outlives analysis.
Copy, Clone and comparisons do not require those traits on `T`; Send and Sync
require the corresponding proof for `T`. A marker does not contain or destroy
a value of `T`.

Storage uses a distinctly named instance of the existing zero-length
`[(); 0]` representation. The existing native and independent unit layouts
therefore give it zero bytes and alignment one, independently of `T`.
No trusted IR type, operation, layout rule or runtime field is added. Source
construction, pattern coverage, matching and coercion preserve the nominal
application: an array literal, array method, array trait implementation, index
or slice coercion cannot acquire a marker or its source contracts.

Reference-bearing marker arguments currently receive located `E_UNSUPPORTED`
diagnostics, including inferred arguments and completed recursive nominal
arguments. Written lifetime-bearing applications and phantom-only covariance
proofs remain explicit boundaries. The frontend does not erase those regions
or claim a stored reference which is absent at runtime. Abstract `T: 'a`
dependencies still apply when a marker is captured into an opaque callable.

The [core facade proof](../tools/core-facade-test.sh) covers exact source queries,
checked edits, declaration-shape invalidation, nominal unit boundaries and the
actual emitted marker types through both production layout calculations.
The conformance cases distinguish non-Copy element types, absent Send/Sync
obligations, whole-value outlives requirements, destruction, region boundaries
and attempts to use the physical array representation as source authority.

### Branded arena handles

Every `std::arena::Arena` value is a brand, and every `Handle<Kind>` belongs to
the arena that issued it. Source checking infers this without annotations,
through function signatures, owning structs, enum payloads, `Option`,
collections, references and returns. `contains`, `get`, `get_mut` and `remove`
assert that the handle belongs to the receiving arena. A handle that provably
comes from another arena of the same Kind is refused with `E_BRAND`, located at
the use or at the call that carries the handle into it:

```rust
let mut graph: Arena<Node, Kind> = Arena::new();
let mut scratch: Arena<Node, Kind> = Arena::new();
let stray = scratch.insert(node);
path_weight(&graph, stray)  // E_BRAND: path_weight uses `stray` with `graph`
```

Each `Arena::new` call, and each call to a function returning a fresh arena
such as `Tree::new`, mints a brand. Data flow merges brands and never fails by
itself, so arenas of one Kind can live side by side, in one `Vec`, in one tuple
or behind one reassigned variable. Each function gets an inferred summary of
which result and written positions share a brand with its inputs and which
input pairs it uses together. If summary inference exhausts its fixpoint budget,
source checking reports `E_BRAND_LIMIT`. To move a handle
between arenas on purpose, write `arena.recognize(handle)`, which returns the
handle under `arena`'s brand when `arena` issued it and `None` otherwise.

The rule is a producer policy over concrete unoptimized lowering, like overflow
at direct calls. It adds no IR type, operation or checker rule. Flows it cannot
follow stay unconstrained and keep the run-time owner check: closures and
`dyn` calls, recursive type positions, handles from two arenas merged into one
variable or collection, iterations of one `Arena::new` site, and bodies across
authenticated unit boundaries. A recursive type position is one reached through a
type on the same cycle, such as the nodes inside `children: Vec<Node>` of `Node`;
the handles `Node` holds directly stay tracked, whatever the field order and
whichever function first mentions the type. Cases: [brand fixtures](../tests/conformance/brand).

## Function specifications

Free functions, inherent methods and trait methods without generics or with
explicit type parameters may declare preconditions and postconditions:

```rust
#[requires(count <= input.len())]
#[requires(input.len() <= 4096usize)]
#[ensures(result.len() == count)]
#[ensures(result.len() <= input.len())]
fn prefix<T>(input: &[T], count: usize) -> &[T] { &input[..count] }
```

The total fragment contains bool literals, decimal i64 literals (including a
directly signed minimum), decimal literals with the `usize` suffix, bool/i64/usize
parameter names, postcondition `result`, parentheses, `!`, `&&`, `||`,
scalar comparisons, and non-chaining widened `usize` addition/subtraction.
Equality
requires matching scalar kinds or a `usize`/widened mix; ordering requires a
matching i64 pair or unsigned/widened operands. Unsuffixed literals remain i64:
compare a length against
`0usize`, not `0`. Unsigned comparisons preserve the complete 0 through
18446744073709551615 range on the current x86-64 target. The equivalent 64-bit
`isize`/`u64` representations and type aliases retain their scalar semantics.
Comparisons cannot be chained without parentheses. Decimal leading zeros are
accepted; radix prefixes, digit separators and other suffixes are refused.
A minus may precede only an unsuffixed decimal literal. Every clause produces bool.

`input.len()` observes a named immutable slice or string parameter; `result.len()`
observes an immutable slice or string result in a postcondition. These are
dedicated descriptor observations, with no method lookup or ordinary function
call. Slice lengths count elements, including zero-sized elements; string lengths
count UTF-8 bytes, including embedded zero bytes. Subviews report their own count.
No element contents or owned-container storage are read through those
**view** observations. The separate owned-length observation admits
`Vec<T>` / `String` owners and exclusively borrowed `&mut Vec<T>` /
`&mut String` parameters. For returns it admits only owned `Vec<T>` and
`String`. Shared loans (`&Vec<T>`/`&String`), other nominal wrappers, arrays,
mutable views, nested references and projected fields are refused. The
canonical String must have the independently checked exact `$std::string::String`
non-Copy, single-`bytes: Vec<u8>` representation. Vec counts elements
(including zero-sized ones), String counts UTF-8 bytes. Neither observation
performs method lookup, reads elements or executes user code.

All parameter reads and lengths denote **entry values**, including after
reassignment. A binding such as `mut input: &[u8]` is permitted: only its entry
length is captured. Snapshots contain scalar words, never references to later
storage. An owned-container parameter is captured once at entry, even if its
exclusive loan changes its length later. In an `ensures` clause only,
`old(v.len())` explicitly names that entry count for an owned parameter.
Bare `v.len()` also means entry count; `result.len()` means return count.
`old` on a result, shared receiver, arbitrary expression, or in a `requires`
clause is refused. A specification `+` or binary `-` accepts exactly two `usize` operands,
including length observations. The result is an exact widened signed count
(two 64-bit limbs): even `18446744073709551615usize + 1usize` is greater
than every `usize`, never wrapped to zero or trapped. The result can be compared
with another widened count or an ordinary `usize`, but cannot enter another
arithmetic operation. A nonnegative unsuffixed decimal literal in the `i64` range next to a
`usize` operand in `+` / binary `-` becomes `usize` (so `old(v.len()) + 1`
works). A bare length comparison still requires a suffixed `usize` literal.
Signed `i64` arithmetic, chained arithmetic, multiplication, division, and
unary minus on anything but a decimal signed literal remain refused. Ordinary
checked arithmetic is unchanged. Result observations describe the value at a
normal return before its
transfer to the caller. `result` cannot also be a parameter name.
Bindings resolve only to unique named parameters, never ordinary locals, constants
or globals. Calls, arithmetic other than the single widened unsigned delta,
indexing, casts, dereferences, blocks and macros are outside the fragment. Invalid expressions and attachments produce a located
`E_CONTRACT`. Inherent methods use the same signature slots, including `self`
only when its resolved type has an admitted scalar or immutable-view shape.
Neither field access nor ordinary method calls are predicate observations.
A selected trait implementation inherits its declaring method's ordered
predicates by signature position, not by parameter spelling. An implementation
may omit either kind or repeat its entire graph exactly; any different explicit
precondition or postcondition is refused, including stronger preconditions and
weaker ensures. No implication is inferred. Static dispatch, borrowed dyn and
owned dyn enforce the declaration's guards at its authored attribute sites.
A dyn descriptor independently commits to the exact graphs at its slots.
Associated constants, explicit lifetime or const parameters on authored
contract attachments, argument-position impl Trait and generated contracts
remain deferred; authored `cfg_attr` can select a contract.
A type-generic template retains its authored clauses. Both impl-level and
method-level type arguments are substituted before predicate admission. Abstract
definition verification does not assume contract truth. Each demanded instance is
checked against its resolved signature: for example, a scalar observation of
`T` may admit bool, i64 or usize instances and refuse a u8 instance. Undemanded
templates have no checked predicate graph; predicate admission waits for a use.
The contract vocabulary and view shape are unchanged.

Each clause is a finite, well-typed graph of literals, captured scalar/length reads
and total operations. Independent checking proves that predicate evaluation
terminates and has no host operations, guest heap allocation or language traps.
An empty authority ceiling alone does not prove those properties. Finite
implementation storage still uses the ordinary resource checks.

Preconditions execute in declaration order before body instructions.
Postconditions execute in declaration order on every normal return against entry
snapshots and the returned value. A false clause traps at its attribute:
`R0009 precondition failed` or `R0010 postcondition failed`. Body traps,
divergence and process exit do not run postconditions. Enforcement is identical
on both engines and always enabled, including with debug assertions off.
Contracted callees cannot yet be inlined by optimization or source refactoring.

Source admission checks unconditional direct calls in the entry block of each
concrete function. For a precondition consisting of one `==`, `<`, `<=`, `>` or
`>=` comparison of `usize` values and immutable view lengths, the caller must
establish the comparison. The same rule applies at an entry-block return from
an implementation that inherits a trait postcondition. A failed proof reports
`E_CONTRACT` at the call or return and identifies the declaration and comparison.
In a source unit, both locations use the physical files selected by the manifest.

The proof uses literals, fixed array lengths, copies, exclusive-end subview
lengths, field values of locally built structs and tuples, entry preconditions
and postconditions of normally returning direct calls. Checked unsigned addition,
subtraction and division supply order bounds; subtracting a literal also lowers a
literal lower bound by that amount. A strict comparison with a literal equals the
non-strict one offset by one, so `m > 3` establishes `m >= 4` and `m <= 8`
establishes `m < 9`. A mutable loan or drop of a local discards its earlier value
and field values. Proof stops at the first branch or loop, so an `if` before a
call keeps a call the proof cannot discharge on its runtime guard. Path-dependent
calls and returns, indirect calls, owned-container observations and compound
predicates retain their runtime guards. Source
admission also preserves every guard it has proved.

The checker can also prove an existing `result >= Nusize` on normal returns
whose values all come from immutable literal slots. At a specific direct call,
it can prove `input >= Nusize` from the argument's literal or from a sufficient
proved postcondition on the call that supplied it. Each proof concerns one
checked instance or call site. It assumes neither termination nor successful
execution of a guard. A buffer API can state
that a count fits its input, compare input lengths and bound its returned view,
without arithmetic or reading memory contents. The checker admits a well-formed
false clause; execution then traps. Checked interfaces retain the predicate, and
`query --kind contracts` exposes its checked fragment and runtime enforcement
status. A checked edit can require `contracts-unchanged` to preserve the ordered
precondition and postcondition graphs on every checked instance it selects,
including a method's inherited predicates. Moved guard locations are allowed.
See [checked edits](structure.md#inspecting-function-specifications),
[unit contracts](units.md#function-specifications) and
the [IR representation](ir.md#function-specifications).

## Declared authority ceilings

A function can bound the host operations that it and every callee may reach:

```rust
#[authority()]
fn answer() -> i64 { let mut values = vec![40i64]; values.push(2i64); values[0] + values[1] }

#[authority(stdout_write)]
fn announce(out: &mut Stdout) { let _ = out.write(b"ready\n"); }
```

The set is an upper bound, not a required operation list. An absent attribute is
unbounded; an empty set permits allocation, mutation, traps and nontermination
but no host operation. Names use the checked operation vocabulary, including
owned cleanup such as `file_close`. Order and repeated names do not change the set.
The checker includes every local IR operation, even unreachable text, transitive
calls, recursive cycles and structural/custom destruction. A call consumes the
callee's declared set when present, or its derived set otherwise. Thus a caller
must allow the entire callee contract even if the current callee body uses less;
changing that body within its contract preserves the caller's host summary.
The function's own body-derived set must fit its declaration. A generic declaration
holds for each monomorphic instance in the program; refusal names that instance.

Free and block functions, inherent and trait implementation methods, and trait
required/default methods accept the attribute. Other items, fields, inner
attributes and repeated authority attributes refuse. Selected `cfg_attr` payloads use the same
rule. `E_AUTHORITY` locates an unknown name at its token, or an exceeded bound at its
attribute, with the first forbidden operation and one finite call path. Independent
units export the declared host set after proving body containment, so an in-ceiling
host edit can preserve their interface identity and caller reuse. Unbounded
functions retain derived summaries; non-host computation facts still affect unit
identity. [Unit contracts](units.md#what-an-interface-proves)
A path may end at a callee's declared ceiling even when its body uses no host
operation. Trait-selected direct and generic calls consume the trait's declared
promise, even if the concrete implementation declares a narrower one. Ordinary
checked forwarding adapters preserve this selection after specialization. Raw
implementation declarations remain separate facts. An implementation without
its own declaration must still fit any trait promise; an absent static trait
promise retains unbounded static behavior. Unused implementations/defaults and
actual generic instances are checked. Rigid generic verification consumes a
declared abstract trait promise and refuses an unknown abstract trait obligation
under a bounded root; a trap stub is never evidence that that method is empty.
`query --kind authority` reports `declared-bound` beside conservative
`reachable-effects`. Bound presence and set are checked meaning; source position is
metadata. A checked edit that exceeds any bound publishes no source or writer
state. Module ceilings and effect-polymorphic bounds remain separate work.

### Shared erased callable signatures

A shared closure or named function item reference can be coerced when a borrowed
callable type is expected:

```rust
#[authority(stdout_write)]
fn consume(call: &fn[stdout_write](&mut Stdout) -> i64, out: &mut Stdout) -> i64 {
    call(out)
}
```

The operation list attaches to the function type. `&fn(Args) -> Result` and
`&fn[](Args) -> Result` both promise no host operations; names canonicalize
with the same vocabulary as function attributes. The target's effective contract
must fit that promise even when the descriptor is never invoked. Calls charge
the complete advertised set, so a smaller current target body does not narrow
caller facts. Distinct erased contracts require exact type agreement; this
slice introduces no erased-contract subtyping.

The callable environment stays borrowed and must outlive every use. Only shared
callable environments coerce; mutable/once environments and mutable erased references retain
explicit refusals. Arguments are sized and results are owned, sized values
without views. A function may return the borrowed descriptor under its ordinary
input-derived loan contract. Generic `Fn`, `FnMut` and `FnOnce` uses remain
monomorphized and retain their existing acceptance.

Dyn slots follow the same effective-target subset rule. A `DynCall` consumes
its selected method promise; `Box<dyn Trait>` cleanup consumes the separately
declared drop promise. Both work from authenticated imported interfaces without
requiring the producer's private bodies or a local set of concrete witnesses.

## Checked IR and execution

IR has explicit types, signatures, locals, places, copy/move/borrow/drop and
structured control. Every type/signature/operation shape checks, including dead
code; source inference/trait search never occurs below admission.
Native emission accepts only private CheckedProgram or CheckedUnit proofs;
optimizer output must be rechecked. [Explicit source units](units.md) check one
unit against authenticated dependency interfaces and stream their native linkage.
Their manifest names define source namespaces; ordinary builds retain their
existing single-root behavior. A client can require a total source model of a
finite owner's transitions. Publication checks the selected operations against
the provider's private relation. [Finite transition laws](units.md#finite-transition-laws)
See [IR rules](ir.md) for exact provenance, tag, join, destruction and loop contracts,
and [executable scalar IR](../tests/reference/scalar.vvair) for the primitive prefix.

Strict drop requires initialized storage; drop-if skips an absent exact owned place
but still requires initialized ancestors. Neither moves/drops through a reference
or indexed collection; use checked replace and destroy its separate result.
Conditional cleanup stays at lexical destruction/replacement, never branch joins.
Live owners/loans must agree at loop backedges. Definite initialization intersects
at branches while possible owners/holes/loans union; reads need definite presence
and every possible holder participates in borrow checks. Safe descriptor-only
storage may end before descendants referring to external owners, never before
actual loans into that storage. Early cleanup honors carrier dependencies.
Exact storage identity remains separate from a conservative lifetime/alias footprint.

The backend selects x86-64 directly and emits static Linux ELF. The
[UEFI and child targets](uefi.md) admit subsets of the same checked language.
Encoding is separate.
Calls/branches use rel32 and an unrepresentable displacement gives a located error.
Scalars use registers or natural-width frame storage; structs/tuples/arrays/enum
payloads and collection elements are inline. Vec is address/length/capacity; Box
and sized references are addresses; slice/text views are address/count pairs.
Aggregate calls/results use frame storage and caller-provided result storage.
Conditional cleanup uses compiler-owned initialization flags, never IR-supplied bits.

Stack addresses remain stable. Reservation retries smaller extents; heap pressure
returns unused reservation and calls regrow pages. Small/medium allocations reuse
slabs/size classes from grown regions; large allocations use mapping/remapping.
Neither allocator nor stack reads RAM/rlimits to plan capacity. Exhaustion is
R0006 (allocation) or R0008 (stack), with located diagnostics.
Bounds, arithmetic, division/shift, UTF-8 and active-tag checks remain.
Locations materialize on cold failure paths; checked-operation lines stay exact,
while allocation/stack failures may name runtime/function locations.
Sealed checked-source runtime alone gets raw load/store/copy/map/unmap/remap.

The independent interpreter uses its own typed heap, initialization/loan identities
and call/control/drop stacks, checking actual references/tags independently.
M_* indicates interpreter safety failure; R* indicates a program trap.

## Commands and diagnostics

One static executable embeds frontend, checker, backend, interpreter, CLI and source
library/runtime. sh tools/bootstrap.sh uses the stored seed and verifies byte-for-byte
reproduction without Rust or Node. The optional witness lives under witness/.

| Command | Result |
| --- | --- |
| velvalia check PATH | Source/.vvair check; silent success or located diagnostics. |
| velvalia ir PATH [-o FILE] | Checked textual IR, to stdout unless an output file is supplied. |
| velvalia build-child SOURCE --entry NAME --image-key KEY -o IMAGE; velvalia image-authority IMAGE --image-key KEY | Checked transfer-only image and authenticated canonical authority; verification retains a sealed executable File. See [child image ABI](child-image.md). |
| velvalia build PATH [-o FILE]; velvalia build-entries SOURCE -o DIR --artifact NAME=ENTRY ... | Static executable(s); build defaults to PATH.elf and preserves an existing destination on rejection. Multi-entry checks one source/runtime snapshot and every entry/grant before publishing each NAME and its matched NAME.authority report. |
| velvalia run PATH [--entry NAME] | Execute main, else probe, with native default or --engine interpreter. |
| velvalia test PATH | Discover expectation cases or execute #[test]/IR test functions across native/interpreter routes; details on failure. |
| velvalia authority PATH | Entry grants and conservatively reachable operations/calls/owned cleanup, from checked IR alone. |
| velvalia delta | Frequent accepted rewrites for a writer who knows Rust; ordered from retained diagnostic cases. |
| velvalia build PATH --profile [--profile-ir IR]; velvalia profile FILE [--copy-sites --profile-ir IR --limit N --bytes B] | Sample CPU instruction/frame addresses to OUTPUT.samples.PID; optionally retain exact selected native IR. The default function/kind summary remains at most 40 lines. Explicit copy-site detail requires the matching companion and positive row/byte bounds; see [profile contract](ir.md#native-cpu-profiles-and-selected-ir). |

Program arguments after -- remain exact bytes; compiler arguments require UTF-8.
Scalar runs print integer decimal, bool text, UTF-8 char (including NUL), or
f32:0x plus 8 or f64:0x plus 16 lowercase hex digits and a newline. Unit adds nothing.
Native scalar results use a driver-owned raw eight-byte descriptor. Private traps carry exact source/message identities; machine observations retain complete text for comparison and authenticated reuse.
User trap records are one bounded `PATH:LINE: RCODE message` line (at most 2048 bytes), with controls/backslashes escaped and overlong paths/messages marked `...`; native failure reporting uses preallocated storage and one complete write, retrying EINTR/short writes.
Standalone failures exit 1 and use only granted Stderr (or World), then granted Stdout if stderr fails; without either grant they are silent. Run/test supervisors keep a private result channel and their own output authority. Both routes format scalars identically.

--stats reports phase milliseconds, IR/code counts and peak RSS; stored builds append [authenticated-store byte/timing attribution](../bench/compiler-cache-io.protocol.md). --source-dir grants
the source root; --library-dir/--runtime-source replace embedded components explicitly.
--help gives options. Test expectation headers declare value, output bytes, diagnostic
or trap; pending headers name the missing intended feature. The gate compares exact
values/bytes/status/file effects and trap kinds; R0004 expectations classify custom traps, while same-source native/interpreter comparisons preserve their full code, message and location. Exhaustion locations may differ.
Terminating cases use generous watchdogs, mutants a separate short allowance.

Parser recovery synchronizes balanced item/method/statement boundaries, marking
skipped regions E_BLOCKED. Recovered source never authorizes emission. With valid
shared signatures, independent inference/IR body errors accumulate; each failing
body stops at its diagnostic. Diagnostic-only placeholders preserve known signatures
for dependent checks, never executable authority. Shared resolution/signature errors
block dependent work; no fabricated types or ownership facts continue analysis.
Single-error APIs select the first diagnostic from these same production paths. When a rewrite is available, stderr adds VELVALIA_EDITS followed by one JSON object {version:1,path,code,edits:[{start,end,replacement}]}; edits use half-open UTF-8 byte offsets in the unchanged input named by path. Apply each nonoverlapping set atomically, then check the rewritten source again; display line/column values are not edit offsets.

### Item diagnostics after a source refusal

A source refusal remains authoritative: the command fails and publishes no
checked IR, executable or execution authority. The `check` command additionally emits
`VELVALIA_ITEMS` followed by a schema-1 JSON report of independent function
checks. This report cannot replace the ordinary successful source check. Fully
valid inputs retain their existing checking and output behavior.

The report inventories retained non-library function definitions with bodies.
Definitions outside the supported population remain visible as blocked items.
An item ID is the exact loaded source path followed by `@LINE:COLUMN`. When
multiple retained function definitions share that anchor, each receives
`#item=N`, where N is its zero-based ordinal among definitions at that anchor
in retained function order (expansion order for generated siblings at that
anchor). Bodyless declarations participate in that order, although they do not
produce report rows. Macro-generated siblings use their
invocation anchor. Default/Debug methods use their declaration anchor; Hash
methods use the requesting derive attribute anchor. Adding a sibling at an
existing declaration anchor would change a previously unique ID into a suffixed
sibling ID; the separate attribute anchor preserves existing ordinary sibling
IDs. Macro-produced attributes still carry their invocation anchor and use the
same local sibling-ordinal rule. Different
non-library mounts of one path share the same ordinal space, keeping every
reported ID distinct. Standard-library definitions occupy a separate namespace,
even when the library and a user root mount the same path; library definitions
and library dependency IDs are not emitted in this report.

Adding or removing functions at other anchors, including ordinary library
growth, cannot change an item's ID or a dependency's reference to it. Moving an
anchor or changing retained siblings at that anchor can change its ID. These
are diagnostic identities within the selected source closure, not semantic
catalog keys or checked-edit handles. Internal arena indices, ordinary
diagnostic locations, tombstone scope/block metadata and IR names are separate
and retain their existing rules. Both `items[].id` and `dependencies[]` use
this same spelling.

Refused source regions appear separately as
tombstones carrying their exact diagnostic, source extent, scope, recognizable
names and conservative namespace/coherence effects. A surviving declaration
inside a refused region is still blocked; recovery never supplies a substitute
body or proves that an erased binding was absent.

For source-file item recovery, a recognized qualified function, static, trait or
implementation retains its complete refused extent. Leading outer documentation,
attributes, visibility and qualifiers stay attached to the ordinary signature/body
or static initializer through its semicolon. Balanced attribute scanning treats
string contents as data; a static function-pointer type is not a new function.
The original function anchor and its local disambiguator remain catalog
identities, but an unconditional intersection with the full refusal blocks that
function and its dependent replay even if namespace/coherence effects are
separately narrowed.
An authored implementation's member/header extent retains the complete prefix.
This does not prove a scoped-coherence exemption or authorize a recovered suffix.

For a refused authored item or statement, the compiler can separately inventory
declarations by parsing its complete original token extent in a restored parser
context. The inventory includes impl receivers, trait paths and member names,
including declarations inside function bodies and parser-owned macro arguments.
Ordinary type lookup must establish canonical identities before a path can
exclude competition. Unknown expansions, incomplete syntax and missing files
retain their conservative coherence effects. Namespace poison and refusal
overlap still apply, and every independent fact requires ordinary replay and
checking.

A tombstone's additive owner object identifies the innermost containing authored
implementation or trait by exact source span, otherwise its module scope or block.
It is diagnostic metadata, not permission to omit an owner. The tombstone extent
can begin at a leading doc comment; ordinary E_BLOCKED messages retain the
original first-token anchor, and the primary refusal retains its original cause.
The lexer records outer-doc attachment separately from semantic token spelling,
macro matching and provenance. Other refused regions keep their existing starts.
Authored block-local qualified declarations use the same complete extent rule,
including constant initializers with no enclosing function. A refused unsafe
unit-returning function cannot become an independently checked suffix merely
because its signature performs no poisoned named-type lookup. Malformed
signatures and static statements use their complete recovered declaration;
synchronization still preserves the next adjacent sibling.

Macro fragment parsers do not manufacture one authored interval from mixed
definition and capture provenance. A recovered diagnostic makes item, statement,
block and expression materialization fail. Diagnostic expansion restores the
whole failed invocation checkpoint, including writes to existing captures and
ancestor origin records, then retains the complete authored root invocation and
its genuine first cause. Successful outer syntax can remain after an inner
failure, but that root refusal prevents independent suffix admission. Matcher
probes also roll back before a later arm can run.

The expression-only checked-edit parser returns its first recovered diagnostic
before publishing a Program. Complete candidate expansion checks invocations
left unexpanded by that parser. Failed dry-run and apply operations retain the
source bytes and leave no pending transaction. Unsafe/static/type/trait, borrow,
capability and coherence refusals remain authoritative.

A complete authored match whose first refusal is a capability error can have an
empty declaration/coherence footprint. The compiler waits for ordinary parsing
to publish its enclosing blocks and parameters, then probes the complete match
transactionally. It composes every arm, guard, scrutinee and nested block; it
recursively parses all arguments of the parser-owned print/println/eprint/eprintln
and panic intrinsics. Pattern-position macros retain their existing no-item
contract, but their unknown binders do not certify local value reads. Ordinary
method names on lexical receivers are not resolved by this syntax proof.

Every declaration/qualifier or attribute token is inspected before the probe,
including tokens a syntax-only parser could otherwise skip. Opaque expression or
statement producers, nonlocal/unproved value paths, unsupported type inputs,
malformed delimiters and recovered probe errors preserve the original wildcard
footprint. Imports and uncertain producers in the lexical context also retain
conservative handling. Mutually refused matches in one block and desugared
conditional binders can remain conservative; no broader recovery is promised.
A successful proof changes only namespace/coherence flags. Exact source extents,
owners, names, primary causes and unconditional overlap checks remain unchanged;
the refused match and its containing function are still refused. Complete parser,
arena and prior provenance state is restored before publishing that diagnostic
fact. This does not grant static storage, unsafe code, ambient output, unchecked
IR, execution or checked editing of the whole refused source.

For a refused static owner, recovery retains the authored name, owner and exact
cause. The literal table footprint probe uses complete authored tokens through
the final semicolon and records only empty declaration coherence. Unfinished
prefixes, opaque producers and unproved boundaries retain uncertainty.

Unsafe blocks remain unsupported. A complete authored `unsafe { ... }` block or
`let [mut] NAME = unsafe { ... };` statement can prove only an empty declaration
coherence footprint. Namespace poison, names, lexical owner, exact extent and
original unsafe diagnostic remain unchanged. An unrelated method may then be
checked independently; the unsafe owner and its dependents remain blocked.

Before probing, the compiler inspects every token for declaration/qualifier
keywords, attributes, macro bangs and opaque captures, including tokens inside
nested blocks, arguments and type inputs. The exact unsafe wrapper is excluded
from this scan; nested unsafe/async forms are not. A complete ordinary block
parse then verifies the guarded body syntax under a full parser checkpoint.
All token, arena, prior provenance and recovery state is restored before the
coherence fact is used. Ordinary paths and calls need no independent name lookup
for this fact, because their namespace uncertainty is retained.

Typed/destructured bindings, let-else, unclosed prefixes, attached outer docs,
generated/fragment contexts, declaration-producing syntax, malformed bodies and
forms the ordinary block parser refuses stay conservative. Every bang token is
excluded, including unary logical negation; this is a precision boundary for
refused source, not a change to accepted expressions. Recovery after a bare
block still retains any subsequent unproved postfix/operator producer. Existing
member-coherence overrides and whole-item overlap remain authoritative. This
proof never enables unsafe calls, raw memory operations, target-feature code,
whole-source IR/native publication, execution or checked edits.

The independent population covers scalar constants, primitive and view types,
tuples, arrays, ordinary local control flow and direct calls to eligible source
or library functions. Plain generic parameters use ordinary rigid checking.
Supported explicit generic bounds include the intrinsic bounds recognized by
ordinary generic checking and exact plain declared trait contracts. An inherent method can replay the authored implementation
header, its complete selected member and the closing delimiter. A refused
sibling body can stay outside the closure when the retained headers prove
distinct member identities and its recovery cannot add implementations.
Associated constants stay outside this closure when unused. A refused member
header blocks the owner. A semantic refusal located in an authored inherent
body can also trigger the item report. A trait method replays the complete
implementation. A declared trait can use an exact primitive scalar receiver.
Borrowed receivers over nongeneric source structs can use
direct named and tuple fields of primitive type. The replay includes the
receiver layout and its supported scalar derives, required trait signatures,
the exact scalar trait application, and an applicable source destructor.
Other nominal operations and receiver forms retain complete-context boundaries.

A separate certificate checks an authored trait default with an unused borrowed
`Self` receiver. The trait must have no generic parameters, supertraits, where
predicates or associated constants. Associated types must be plain opaque
declarations, with no bounds, defaults or generic parameters. The complete owner
must have unambiguous, nonoverlapping member extents and no recovery, generated
ownership or macro producers. Other signature and body inputs use the existing
independent subset; receiver values, associated projections and dispatch remain
outside this certificate.

Replay retains the exact trait header, all associated declarations, the selected
method and the closing token. It removes only whole unselected method extents,
preserves source positions and configuration, and authenticates the original
trait-name binding again. The ordinary generic checker proves the body for rigid
`Self`, followed by the ordinary IR checker. This proves only that individual
default body; omitted sibling signatures are still required for whole-trait or
implementation checking. The resulting method fact cannot enter another
function's call or pattern dependency closure, including recursive edges.
Unsuccessful attempts retain the previous blocked record and cause. Ordinary
whole-source diagnostics, execution and publication refusals remain unchanged.

#### Complete nominal declarations

When an existing partial check remains blocked, a separate selection attempt can
replay a complete authored struct, enum or type alias and its declaration closure.
The earlier successful item facts retain their original dependency records.
Named, tuple and unit layouts include every field and variant type, literal
array length, supported generic bound and plain parameter where predicate.
Each declaration is inspected in its own generic and Self context, independently
of same-spelled parameters in the caller. Explicit lifetime arguments remain
subject to ordinary region checking. Defaulted, const and implicit generic
parameters, callable types and unproved applications remain explicit boundaries.

A selected nominal family includes all complete inherent implementation blocks,
their constants and every method body, plus applicable builtin implementations
which can affect copying, comparisons or destruction. Distinct inherent member
blocks can coexist. Same-name members require direct exact nominal targets with
provably distinct closed scalar argument vectors; aliases cannot establish this
disjointness. Unknown receiver identities, overlapping names, refused members,
poisoned types and opaque declaration producers keep the family blocked.
A selected declared-trait implementation also retains its complete supported
trait contract and refuses unproved overlapping implementation headers.
Declaration visitation only deduplicates source; ordinary generic and independent
IR validation still decide recursive layouts, method bodies and trait premises.

Concrete field and method syntax uses scoped source identity from parameters,
annotated locals, exact constructors and unambiguous function or inherent-method
results. A shadowing binding or hoisted import clears that identity; exiting a
nested block restores the outer scope. Result identity is retained only when all
potential inherent providers agree. This is source selection, not an additional
type inference engine: the ordinary compiler decides argument substitution,
reference adjustments, field validity and method ranking.

Known unrelated declared traits do not affect structural field access. A
potentially applicable declared trait that supplies the requested method name,
including a default or blanket/reference implementation, blocks a concrete call
until its implicit lexical trait-import dependencies can be authenticated.
Nominal division, shifts, `+=` and indexing remain blocked pending selection
of their declared contracts.
Associated constant value references remain blocked until the original member
binding can be authenticated; complete unused literal constants still replay.
Nominals produced by macros and declarations nested inside functions remain
boundaries. Compiler-owned derives retain their complete generated members as
described below.

Replay authenticates declaration owners, enum and alias identities, constructors,
variant/struct patterns, selected imports and complete implementation extents
against the original catalog. Every member enters the ordinary dependency graph.
A failed attempt can refine a nominal inspection reason while retaining its
original source-linked cause; it cannot append a new ordinary diagnostic or
promote an incomplete replay to a local type verdict. Whole-source execution,
IR/native publication and checked edits keep their complete-source boundary.
The focused `tools/partial-nominal-test.sh` suite exercises admitted and poisoned
closures, both execution engines, publication/edit refusals and independent
report mutations. Its required route has a five-minute watchdog; the optional
Rust comparison remains in `witness/check.sh`.

The container footprint can also replay a direct primitive `str::to_string`
call selected by ordinary lowering. It records the actual source constructor
at the method expression and checks the complete `String::from_str` call graph.
A module constant used in that closure needs its actual ordinary value path,
an exact unassociated declaration, a canonical shared `str` type and a string
literal initializer. Known competing constructors and unresolved implementation
targets retain their existing boundaries. Every owned cleanup in the reachable
IR still has to pass the container audit, including cleanup in the caller of a
text conversion. The replay establishes a diagnostic item fact. Whole-source
execution, publication and editing still require complete checking.

##### Compiler-owned derives

An authored struct or enum can retain the derives already implemented by the
ordinary compiler during complete nominal replay. This adds no new derive
semantics or independent type checker.

| Derives | Replayed declaration |
| --- | --- |
| Copy, Clone, PartialEq, Eq, PartialOrd, Ord | Exact original attributes and complete nominal fields, with ordinary structural and generic validation. These derives introduce no source methods. |
| Debug, Hash | Complete parser-generated implementation and method for a struct or enum, together with the original declaration and every field/variant input. |
| Default | Complete parser-generated implementation and method for a struct. Enum Default remains an ordinary compiler refusal. |

The selector identifies only the expected parser-owned implementation and its
single generated method. It verifies the original request, owner, module,
method name and source anchor; duplicate or unrecognized generated owners
refuse. Exact attributed-source replay must reproduce the complete implementation
and method population in parser order. Every generated function is mapped back
to its original declaration identity. Default and Debug retain the nominal
anchor; Hash retains its requesting attribute anchor, including when siblings
share a source location. After resolution, the independent source-origin
validators authenticate generated bodies, qualified calls, fields and variant
order again. Ordinary generic checking and the IR checker remain authoritative.

Generated standard paths retain their original canonical library bindings and
lexical lookup traces, including selected imports. Those traces must match after
replay; dropping a shadowing standard namespace cannot change the selected
meaning. The derive closure reparses the complete already-loaded library support
from exact source extents and preserves its function identities and imports.
This support is parsed once for the report and cloned for each derived closure;
all replayed library bodies undergo the ordinary item checker. It obtains no new
source files or ambient authority. User field and container selection retains
its existing complete-source boundaries.

Poisoned or unknown fields, invalid field trait premises, unsupported/custom or
duplicate derives, macro-generated or nested nominal owners, refused declaration
producers and refused library support remain blocked. Applicable authored derive
competitors and unproved source implementations affecting field or library helper
providers also remain boundaries. A distinct direct source nominal can prove
irrelevance; aliases and unknown targets cannot. Unrelated declared traits retain
the ordinary lookup rules. Concrete declared-trait calls still require their
existing implicit trait-scope evidence.

A complete generated method or an existing supported consumer can receive an
independent checked item fact. Every generated method enters the ordinary
selection dependency graph, and earlier completed item records keep their exact
objects. Refused roots still cannot execute, publish IR/native output or accept
checked edits. The focused `tools/nominal-derive-test.sh` suite covers both engines,
shared anchors, generic and enum consumers, original refusal preservation,
negative provider controls and independent report mutations. Its required gate
route has a five-minute watchdog; the optional Rust matrix is in
`witness/check.sh`. The [compiler-owned derive census contract](real-programs.md#compiler-owned-derives-in-refused-roots)
records the retained boundaries and verification context.

#### Complete plain trait contracts

A plain declared bound can replay its complete authored trait: every required
method signature, every default body, plain supertraits and opaque associated
type declarations. Supported associated bounds join the same declaration
closure. Associated constants, associated defaults, generic associated types
and retained method attributes remain explicit boundaries. Relaxed bounds,
outlives clauses and unsupported signature types retain their existing
refusals.

Every selected declaration passes the original overlap, namespace poison,
import and ownership checks. Nested or generated trait owners cannot be moved
into a module by recovery. Replay authenticates the same trait-name binding in
both original and projected catalogs, preserves complete source extents, and
follows free helpers, library bodies and constant dependencies. Module constant
types and initializers are inspected in their own context, with no caller
locals or generic receiver evidence. Visitation only deduplicates source;
ordinary constant, generic and independent IR checking still reject cycles,
ambiguous contracts and invalid bodies.

A direct method call can use an unchanged parameter whose type names the
selected plain bound, including a borrowed parameter. Local bindings, patterns
and hoisted imports clear that receiver evidence; leaving a nested scope restores
the outer binding. Known extension traits retain the ordinary precedence of an explicit bound's
method, including a different trait's blanket implementation. Unresolved or
poisoned implementation heads/targets and recovery that could hide another
implementation remain refused. Competing builtin/declared method names and
receiver forms without evidence stay conservative. Explicit closed-scalar applications of
free generic functions retain matching authored implementation methods as
ordinary dependencies. Their existing implementation and coherence checks must
still pass; source selection never chooses a winner among competing headers.
An empty implementation with no selected methods supplies no implementation
witness. Ordinary checking still decides the validity of qualified abstract
calls and inherited associated projections.

The earlier unused-borrowed-`Self` certificate remains a separate body fact.
It can succeed when a whole trait contract cannot, and cannot satisfy a caller's
trait or implementation obligation. Complete-contract roots are likewise kept
out of ordinary free-function dependency edges. Failed attempts retain the
previous trait-method blocked record and cause; caller failures preserve their
actual dependency or complete-context boundary. No item fact authorizes
whole-source execution, native/IR publication or checked edits.

The [focused suite](../tools/trait-contract-test.sh) checks exact partial
inventories in both debug configurations alongside execution, publication and
checked-edit refusals, ordinary source/IR values, provider and library controls,
and independent oracle mutations. Inventories specify every authored identity,
extent, status, cause and ordered dependency. The optional Rust matrix remains in
[witness/check.sh](../witness/check.sh); the required suite has a five-minute
watchdog.

#### Applied trait contracts

A rigid definition may replay a declared trait with explicit positional type
arguments. Inspection follows each argument and the exact lexical trait binding,
retains the trait's generic parameters and supported predicates while inspecting
every member, and replays all required signatures and default bodies. It
checks the complete selected library from the original loaded source when one was
selected. Associated equality inputs and the existing associated declaration
boundaries remain explicit.

Potentially overlapping blanket or unresolved source receivers and refused
coherence block this replay. Complete nominal and trait availability checks
still apply where the definition demands them. A fact about the rigid definition
does not supply a callee's concrete implementation closure.

Ordinary call lowering sends `Self::member(...)` on a symbolic or primitive
receiver to associated-function selection. A default's checked trait application
also identifies the argument-specific witness at a concrete receiver, where a
same-named variant or inherent member cannot replace it. Calls written for a
nominal receiver still check variants in the ordinary order.

Unloaded modules occupy their written names and poison dependent imports with
their loader causes. A failed import with a complete tree contributes its
ordinary aliases, including grouped and terminal `self` imports. A complete
import can poison the type and trait names used by an implementation header.
The ordinary resolver records each observed qualified slot, its namespace,
visibility and any selected import leaf. Exact leaf failures stay attached to
their own aliases. Selected module imports replay their authored statements;
module globs trace each selected spelling and namespace through the exact
exported slot and its reexports. The full original catalog establishes explicit
over glob precedence and refuses a used ambiguous slot before projection.
Unknown or poisoned glob targets keep their original refusal ownership.
Block-local use trees are reparsed with the complete owning function. Every
leaf must match its original statement and lexical owner before unused leaves
are removed from the diagnostic projection. Grouped statements retain their
first selected leaf. All recorded positive and negative lookups, including binding
patterns, are checked again against the projected catalog. Synthetic inherited-local
probes inspect only the owning block's import slot and preserve genuine poison;
they never invent a use-site diagnostic or inherit an enclosing import conflict.
Absent block slots are checked again, because a reduced glob can expose a hidden
member. Unclassifiable binding patterns retain a complete-context boundary rooted
in an actual source refusal. A local may shadow an imported function; its source
antecedent remains in the recorded closure.
Replay requires unique module owners and structural block ancestry, independent
of arena numbering. It follows each block's own value import before inherited
locals, including macro-generated locals, and restores local precedence after
each same-block binding's initializer. Selected declaration spellings preserve
macro source identity when projection renumbers expansion contexts. Empty local
use trees and enum glob targets remain explicit replay boundaries.

Coherence compares retained headers by exact receiver identity, trait
declaration and closed scalar arguments. A balanced refused member with a
plain prefix and no nested declaration producer carries its implementation
header as its coherence footprint. Disjoint receivers and applications can
still check. A possible overlap blocks the affected item with the upstream
lookup failure or the location of the competing header. A refused item macro
with a locally established textual definition can bound its footprint when the
exact selected transcription is a complete sequence of plain functions. The
invocation retains its original diagnostic and poisons each produced name.
The proof checks tokens inside every delimiter for implementations, attributes,
nested macro producers and opaque captures. Uncertain selection or declaration
boundaries, opaque producers and unloaded modules keep conservative poison.

Each eligible function and its transitive call and destructor dependencies are reparsed
from their original loaded source bytes, preserving source coordinates and
configuration. Type, constant, trait and direct-call bindings must agree with
lookup in the original declaration context. Selected library bodies participate
in the closure even when they are demanded only by an abstract definition.
Scalar layout queries replay their value-namespace path and type arguments
before ordinary resolution produces the literal.
A local expression macro with one authored producer replays exact definition
bytes and invocation tokens through normal expansion. The rule, destination
and token origins must agree. The reconstructed closure passes ordinary
resolution, elaboration and independent checking, yielding an item diagnostic
fact only.

| Item status | Meaning |
| --- | --- |
| `checked` | The complete eligible dependency closure passed ordinary checking with its recorded source bindings preserved. |
| `blocked` | A source refusal, failed dependency or unproved context prevents an independent conclusion. The row records a source-linked cause and the reason; a conservative boundary does not invent a new semantic refusal. |
| `rejected` | Ordinary checking established a local type or borrow refusal with complete primitive inputs. This does not follow merely from a diagnostic pointing into a reduced replay. |

Structural forms may receive `checked` only after successful ordinary replay.
If any function in the selected closure uses references, text, tuples, arrays
or slices, a failed replay remains blocked: omitted library helpers or source
operator implementations can otherwise masquerade as a local type error.
Macro, trait and coherence dependencies outside this bounded population remain
explicit context requirements. No partial result clears the original source
errors, changes capability requirements, or authorizes execution. Other commands
and checked-edit transactions retain their complete-source admission boundary.

## World and capabilities

### Standard values beside capabilities

Authority follows an operation and its owned capability, not the spelling of a
module. Importing `std::time`, `std::net` or `std::io` grants nothing. The following
types are ordinary checked library source: their constructors and methods use
only supplied values, normal checked allocation and borrowed views. They add no
runtime operation, host import or IR privilege.

| Ordinary values | Checked surface | Ambient surface still refused |
| --- | --- | --- |
| `std::time::Duration` | Normalized `u64` seconds and `u32` subsecond nanoseconds; `new`, `from_secs/millis/micros/nanos/mins/hours`, `as_secs`, `as_millis/as_micros/as_nanos`, `subsec_*`, `is_zero`, checked/saturating arithmetic, `abs_diff`, `Default`, ordering, `Hash`, `Debug`, `+=` and division by `u32`. The supported `f32` and `f64` constructors/conversions and arithmetic preserve Rust rounding, including ties to even when converting seconds. | `Instant`, `SystemTime` and clock reads. Pass a `Clock` or already obtained numeric time explicitly. |
| `std::net::{Ipv4Addr, Ipv6Addr, IpAddr, SocketAddrV4, SocketAddrV6, SocketAddr}` | Numeric constructors, octets/segments, IP/port accessors and setters, ordinary conversions, `FromStr`, `Display`, `Debug`, ordering and `Hash`. Parsing never performs name resolution. | `TcpStream`, `TcpListener`, `UdpSocket` and `ToSocketAddrs`. An address does not authorize connecting or listening. |
| `std::io::{Error, ErrorKind, Result}` | All 39 stable ErrorKind variants, including `WouldBlock`; matching, equality, hashing and formatting. `Error::new/other` own text from `&str` or `String`; `Error::from(ErrorKind)` stores a kind. `kind()`, `Display` and `Debug` do no I/O. `io::Result<T>` is the ordinary `Result<T, Error>` alias. | `Read`, `Write`, inherited `stdin/stdout/stderr`, and `Error::last_os_error`. Existing explicitly granted I/O helpers continue returning their original errno results. |
| `std::io::IoSlice<'a>` | A Copy/Clone borrowed byte view with `new`, `advance`, `len/is_empty`, shared dereferencing, `AsRef<[u8]>`, byte indexing and slice Debug. Advancing past the end traps. Ordinary loan and view-container rules apply. | No vectored I/O operation, descriptor, foreign `iovec` layout or authority is implied. |

The effectful paths retain `E_CAPABILITY` and their existing help text.
Resolution also checks genuine imported namespace aliases; aliases of `Error`
retain its ambient-errno refusal. Unrelated user types with the same member
spelling retain their own ordinary meaning.

`Duration::as_millis/as_micros/as_nanos` return exact `u128` totals across the
complete Duration range; milliseconds and microseconds discard the smaller
subsecond fraction. `Ipv6Addr::to_bits/from_bits` and ordinary `From`
conversions in both directions preserve the complete u128 numeric address,
with the first network-order segment in the most significant 16 bits. These
operations are ordinary source arithmetic and add no capability or runtime hook.

Pure methods outside the represented surface remain ordinary unsupported-method
refusals, not capability claims. Duration's f32 methods are listed under
[single-precision floats](#single-precision-floats). Duration `+`, `-` and `*` await the corresponding general source
operator contracts. Its checked methods already express these operations
without extending trusted semantics.

Error text is a deliberately closed constructor contract in the private source
module. Arbitrary boxed error objects, error chains/downcasts and explicit raw-OS
error construction are not implemented. `raw_os_error()` returns `None` for
the implemented kind/text values; `last_os_error()` remains effectful and refused.
There is no eager formatting of arbitrary `Display` objects into an error.
ErrorKind and kind-only Error messages display without padding; custom text uses
String formatting.

IPv4 parsing rejects leading zeroes and signs. IPv6 parsing admits at most one
`::`, requires it to replace at least one segment, and permits a dotted IPv4
tail only at the end. Formatting uses the first longest zero run of length at
least two and dotted IPv4 for mapped addresses. Socket IPv6 parsing requires
brackets and permits a numeric `u32` scope; ports and scopes permit leading
zeroes but no signs. Flowinfo participates in equality, ordering and hashing,
but Rust's display format omits it: a format/parse round trip resets nonzero
flowinfo to zero. Zero-flowinfo values round trip exactly.

[Value and refusal controls](../tests/conformance/std_values) run through source
and serialized IR on both engines. `tools/std-values-test.sh` pins exact located
refusals; its optional Rust opt0/opt3 comparison is run from
`witness/check.sh`. The stored seed compiles compiler source against its own
embedded library, and the candidate checks these new library bodies normally.

Entries take owned Arguments, Environment, ExitStatus, Stdout/Stdin/Stderr, Directory/ReadDirectory, Unix-connected File, Image, ForeignCommand, NullDevice, Listener, Connector, TcpPort, TemporaryFiles, Readiness, Process, Clock, Entropy or Stop; no parameters; or a sole World declaring implicit full authority.
build/run require --grant NAME for each parameter: Directory/ReadDirectory take NAME=PATH or NAME=env:VARIABLE, ForeignCommand NAME=/absolute/executable, Image NAME=CHILD_ELF authenticated with --image-key, Environment NAME=VARIABLE, Listener/Connector NAME=IPv4:PORT, and File NAME=unix:/absolute/socket or NAME=unix:env:VARIABLE; TcpPort NAME=PORT (1..65535); others have no payload. Only Listener permits port zero. build embeds descriptors; handles are acquired at startup.
Directory/ReadDirectory's env:VARIABLE selector resolves only that named variable at invocation/startup; absent or empty fails with errno 2, without a default or directory creation. Reading its path bytes separately requires an Environment grant.
Duplicate, missing, unknown or malformed grants reject before publication/execution; acquisition failure traps R0007 at entry with the capability kind, granted value, actual operation and symbolic/numeric errno, e.g. `Listener 127.0.0.1:8798 bind: EADDRINUSE (98)`. Listener can rebind after TIME_WAIT; an active listener still excludes it.
Ordinary build/run rejects ReadFile/Child/Channel/Worker/ReadRegion/ForeignSession/borrowed/aggregate entry parameters. A File entry grants exactly a Unix socket connection; ordinary file-path grants remain refused. Acquire other derived owners from explicit grants. Transfer-only child images follow the child image ABI; Image.spawn currently admits exactly one owned Channel slot.
All capability types, including World, File and Child, are affine, without constructors or Copy/Clone/Data/Send/Sync implementations. Names, integers or casts cannot forge authority. IR checks each operation independently; methods below exclusively borrow receivers, and derived owners can outlive those borrows.

| Form | Result and authority |
| --- | --- |
| World.args(), Arguments.args() | Vec<Vec<u8>> excluding argv0; preserve empty arguments and arbitrary bytes. |
| Environment.get() | Option<Vec<u8>> containing only the granted variable's invocation/startup value: None for absent, Some(empty) for empty. No name argument, ambient lookup or enumeration. |
| World.stdout()/stdin()/stderr() | Corresponding inherited stream capability. |
| World.directory(path) | Result<Directory,i64> acquiring a root. |
| World.listen(address,port) | Result<Listener,i64> binding a numeric IPv4 TCP endpoint. |
| Listener.accept()/accept_nodelay(), port() | Result<File,i64> owning a blocking connected stream. The TCP-only accept_nodelay disables Nagle. port returns Result<u16,i64> for the bound TCP port. |
| World.connector(address,port), Connector.connect() | Result<Connector,i64> authorizing one numeric IPv4 TCP destination; Result<File,i64> connecting only there. |
| World.tcp_port(port:u16), TcpPort.connector(address:&str) | Result<TcpPort,i64> for a nonzero outbound TCP port; Result<Connector,i64> selecting a run-time numeric IPv4 address on exactly that port. Multiple TcpPort grants express an allowed port set without World; no listening, arbitrary port or name-resolution authority is implied. |
| Connector.connect_deadline(deadline:usize) | Result<File,i64>; connect only to the same destination before an absolute monotonic nanosecond deadline, using nonblocking connection and kernel readiness. The returned File is blocking; callers may explicitly set_nonblocking(true). |
| World.unix_connect(path), Directory.unix_connect(path) | Result<File,i64> for a nonblocking Unix stream; World requires an absolute pathname, Directory confines resolution to its held root and pins the socket inode before connecting. |
| World.unix_listen(path) | Result<Listener,i64> binding an absolute Unix stream pathname for nonblocking accept and listener readiness. |
| World.pipe() | Result<(File,File),i64> owning the read and write ends of a fresh anonymous byte pipe, in that order. |
| File.send_message(bytes,files,deadline) | Result<usize,i64>; send raw bytes and an owned Vec<File>, consuming every supplied owner on every outcome. Positive partial success transfers rights once. |
| File.receive_message(bytes,descriptor_limit,deadline) | Result<(usize,Vec<File>),i64>; receive raw bytes into &mut [u8] and fresh close-on-exec owners. Truncation closes all delivered rights and leaves the buffer unchanged. |
| World.readiness() | Result<Readiness,i64> owning a wait set. |
| File/Listener.set_nonblocking(bool) | Result<(),i64>; would-block reads, writes and accepts return errno 11. |
| Readiness.watch_file(&mut File,token,interest) | Result<(),i64>; add/update a watch, usize token, u8 interests 1 read and 2 write; zero watches full close/error only. |
| Readiness.watch_listener(&mut Listener,token)/watch_stop(&mut Stop,token) | Result<(),i64>; add/update acceptance or unread-SIGTERM readiness. |
| Readiness.unwatch_file/unwatch_listener/unwatch_stop(&mut handle) | Result<(),i64>; remove a watch without consuming the handle or retaining a language view. |
| Readiness.wait(&mut Clock,deadline) | Result<Vec<(usize,u8)>,i64>; absolute monotonic nanoseconds, events 1 read, 2 write, 4 closed, 8 error. |
| World.process()/clock()/entropy() | Process, Clock or Entropy capability. |
| Entropy.fill(&mut [u8]) | Result<(),i64>; fill from kernel getrandom, retrying EINTR and short reads. |
| World.stop() | Result<Stop,i64>; claim SIGTERM and own a nonblocking signalfd. |
| Stop.requested()/target() | Result<bool,i64> with sticky observation; Result<u32,i64> identifying this execution's signal endpoint. |
| World.temporary_file(), TemporaryFiles.temporary_file() | Result<File,i64>, fresh anonymous read/write storage. TemporaryFiles is an entry-only factory granted by `--grant NAME` with no payload; it has no named-path, inherited-stream or executable authority. |
| World.stdin_file()/stdout_file()/stderr_file() | Owned inherited-stream duplicate, preserving closed streams. |
| World.open_executable(path) | Result<File,i64>, a File opened O_RDONLY and close-on-exec for a host program, resolved like World.directory (host links follow). Use it for Process.spawn_file; a Directory grant never follows a link. It is an ordinary File, initially read-only rather than an immutable capability: opening checks no execute permission, spawning does. |
| World.executable() | Read-only running executable at fresh offset; checked interpretation prepares a native image lazily, unchecked IR returns ENOSYS. |
| World.set_exit_status(u8), ExitStatus.set_status(u8) | Set normal status and continue cleanup/execution; last value wins. |
| Directory.open/create(path), open_regular(name) | Open for reading or create/truncate a File. open_regular accepts one basename, rejects symlinks/nonregular leaves before data access, and reopens the retained inode read-only. |
| Directory.create_new/open_append(path), sync() | Result<File,i64> for exclusive create or create/atomic append (final symlink rejected); Result<(),i64> for directory fsync. |
| Directory.create_private(path), File.set_private() | Result<File,i64> for exclusive creation with initial mode 0600; Result<(),i64> for fchmod to exactly 0600. |
| File.sync()/truncate(length)/lock_exclusive()/lock_wait() | Result<(),i64>: fsync, set byte length, or advisory exclusive flock (nonblocking lock_exclusive; blocking lock_wait). Locks last until the final duplicate closes; lock_wait retries EINTR. |
| Directory/ReadDirectory.open_directory(path), list() | Corresponding descendant directory capability; Result<Vec<Vec<u8>>,i64> names excluding dot/dot-dot, unspecified order. |
| ReadDirectory.open(path) | Result<ReadFile,i64> for a regular file only, without first data-opening a FIFO/device. ReadFile has read/read_to_end/modified_nanoseconds and no write, mode, lock or writable-conversion operation. |
| File.seek(offset:i64,origin:u8) | Result<usize,i64> position; origin 0 start, 1 current, 2 end; other values fail errno 22. O_APPEND still places every write at the then-current end. |
| File/ReadFile.modified_nanoseconds() | Result<usize,i64> Unix mtime from the same held inode; nonregular descriptors fail 22, pre-epoch/overflow timestamps fail 75. Atomic pathname replacement does not retarget the handle. |
| Directory.create_directory/remove/remove_directory(path), rename(old,new), rename_new(old,new) | Create directory, unlink entry, remove empty directory, or rename within root. rename may replace; rename_new accepts basenames in one held directory, never replaces an occupied destination, and has no replacing fallback. |
| std::io::directory_identity(&mut Directory) | Result<[u8;16],i64> with little-endian device/inode of the currently held kernel directory. |
| Stdin/File/ReadFile.read(&mut [u8]), read_to_end() | Result with short-read count or collected bytes; zero is EOF for nonempty buffers. |
| File.write/write_all(&[u8]) | One-write count or complete-write Result. |
| File.duplicate()/readonly() | Duplicate sharing offset/state; or read-only reopen with independent zero offset. Closed remains closed. |
| File.rewind()/set_executable()/seal() | Seek zero, set mode 0755, or permanently seal writes/growth/shrink/seal changes on anonymous storage, including every alias. All return Result<(),i64>; ordinary files cannot seal. Neither mode nor seals grant executable admission. |
| Stdout/Stderr.write(&[u8]) | Complete write or R0007 at the call with stream kind, inherited descriptor, write operation and symbolic/numeric errno. |
| Clock.nanoseconds()/unix_seconds()/unix_nanoseconds() | Result<usize,i64> monotonic nanoseconds for deadlines; Result<i64,i64> CLOCK_REALTIME seconds; Result<usize,i64> CLOCK_REALTIME nanoseconds. Realtime may jump; unix_nanoseconds returns errno 75 for negative or unrepresentable time. |
| ForeignCommand.run(&mut ReadDirectory,&mut NullDevice,&[Vec<u8>],duration_ns:usize) | Result<ReadFile,i64> framed exit/deadline/stdout/stderr; std::foreign::decode consumes it. Synchronous, nonzero duration; absolute deadline begins before setup; every child is killed/reaped before return. |
| ForeignCommand.image() | Result<ReadFile,i64> fresh read view of immutable transformed initial ELF for checked SHA256; no execution or raw writable image access. |
| std::foreign_session::{start,exchange,finish,idempotent_request} | Start derives affine ForeignSession from ForeignCommand, ReadDirectory and NullDevice; exact response framing, one request deadline and transactional output; finish/drop reap, bounded restart is explicit library policy. [Exact contract](programs-foreign-session-contract.md). |
| Image.spawn(deadline)/buffer(bytes); Worker/Channel.send/receive/send_file/receive_file; Worker.wait/terminate/result; File.map_readonly(), ReadRegion.bytes()/len() | Authenticated attached workers, deadline-bound byte packets and moved File values; sealed immutable shared bytes with checked owner loans. ReadRegion methods share-borrow; other receivers borrow exclusively. [Types, results, lifecycle and remaining message-identity gap](ir.md#isolated-workers-and-immutable-regions). |
| Process.spawn_file(executable,&args,stdin,stdout,stderr,result) | Result<Child,i64>, explicit executable File, argument byte vectors and four File streams; result maps to descriptor 3. |
| Child.wait()/try_wait()/terminate()/request_stop() | Wait gives exit code or 128+signal (Option when polling); reaped children later fail ECHILD. Signals give Result<(),i64>, affect only the owned child and do not wait. Dropping a live Child kills and reaps it. |

Convenience methods live in library/io.vva, command.vva, read_io.vva and foreign.vva. The loader mounts new typed helper modules beside canonical $std/lib.vva so stored seeds can still build the compiler. Result errors carry positive Linux errno; `std::io::errno_name(errno)` returns its static Linux name (EUNKNOWN otherwise). Explicit matches retain operation/grant context; Result::unwrap never formats generic E. Raw read/write leaves return negative errno. EINTR retries except close, which consumes once.
An entry Directory or ReadDirectory grant requires a path with no symbolic
link components, including when selected through the environment. Relative
paths start at the invocation's current directory. Absolute paths start at
its filesystem root. Grant acquisition retains the selected directory
descriptor. A World directory request uses ordinary host root resolution, and so does
World.open_executable. Ambient host lookup belongs to World: a host's /bin
and /bin/sh may be links, and following them is World authority. A granted
root names exactly the tree it covers, so its descendants never follow a link.

Paths reject NUL; raw paths need exactly one trailing NUL. Descendants use openat2 RESOLVE_BENEATH|RESOLVE_NO_SYMLINKS|RESOLVE_NO_MAGICLINKS: a symlink at any component refuses with ELOOP (40), even one that stays beneath the root, on every host. Only ENOSYS selects anchored openat component traversal, which also follows no symlink and is otherwise stricter: absolute paths, parent/empty components and every symlink reject there, while openat2 admits an in-root `..` and empty components such as sub/../file or sub//file (an intermediate link may report ENOTDIR (20)); held directories retain their inode across rename. The routes prove different things: openat2 is one kernel-scoped lookup beneath the held descriptor, while the fallback authorizes each step from a directory descriptor it already holds, which shows descent through those inodes but not continuous reachability from the original root while another process renames directories across its boundary. Neither route removes mount or hard-link aliases, and unlink/rename act on a basename entry without following it. The fallback allocates the actual path length, with no guessed path/component limit. Removal, rename and directory creation derive a parent then validate the basename. Ordinary new files/directories use 0666/0777 subject to umask; create_private uses 0600 subject to umask atomically, without an initially broader permission window. set_private sets exactly 0600 regardless of umask, permitting owner read/write after restrictive creation and restricting future opens; it cannot revoke already-open descriptors.

Unix stream grants resolve only the specified socket pathname, or the specified environment selector at invocation/startup. Missing/empty selectors fail with errno 2; a pathname must be absolute, NUL-free and shorter than 108 bytes. There is no inherited-descriptor integer grant or ambient display selection. Directory.unix_connect accepts a descendant path, rejects escapes, opens the target with O_PATH|O_NOFOLLOW under the held root, checks that it is a socket (a final link refuses with ELOOP (40), any other non-socket with ENOTSOCK (88), with or without openat2), then connects through that pinned descriptor. The final socket cannot be retargeted by replacing its pathname; a missing /proc/self/fd path returns its OS error without an ambient fallback. Connections and received descriptors use CLOEXEC, preserve closed standard streams, and become ordinary affine File values compatible with Readiness. ReadDirectory has no connect operation. A full Unix listen backlog returns EAGAIN without blocking the event loop.

World.unix_listen requires the same pathname form as World.unix_connect and propagates bind errors, including EADDRINUSE (98) for an occupied path. The nonblocking listener starts with no pending connections, so accept returns EAGAIN (11) until a client connects. `accept` yields a blocking File that supports Unix message transfer and `set_nonblocking`. `port` returns EINVAL (22) and `accept_nodelay` returns EOPNOTSUPP (95) without dequeuing a Unix connection. Closing the listener leaves established streams usable. A successful bind creates a filesystem entry with kernel permissions subject to umask. The entry stays in place when the listener closes or a later syscall fails. The caller can remove it with Directory authority.

World.pipe creates two blocking, close-on-exec Files compatible with Readiness, subprocess streams and descriptor transfer. Use `set_nonblocking(true)` on either end when the caller handles EAGAIN (11). The read end reports readable data and hangup through Readiness. Reading with a nonempty buffer drains outstanding bytes before returning zero once every writer closes. A nonempty write after every reader closes returns EPIPE (32). Reads from a writer or writes to a reader return EBADF (9). `File.readonly` refuses pipes and FIFOs with ESPIPE (29) so reopening cannot create a reader from a writer or block waiting for a peer. Close an endpoint by consuming it with `drop` or letting its owner leave scope. Each explicit duplicate or transferred descriptor keeps its endpoint alive until its final owner closes. Reusing a moved endpoint, including dropping it twice, is a checked ownership error.

The factories use `world_pipe` and `world_unix_listen` in authority ceilings. Ordinary `file_close`, `listener_accept` and `listener_close` account for the returned owners and their use.

Message deadlines are absolute monotonic nanoseconds. Each operation attempts once immediately, then retries EINTR/EAGAIN under that deadline; a ready operation may therefore succeed with an already-expired deadline. A required wait after expiration returns ETIMEDOUT (110). Empty byte buffers return EINVAL (22), including an attempted rights-only send: no marker bytes or private framing are inserted. SOCK_STREAM may split/coalesce application messages. On a positive partial send, only the returned prefix has been written and the rights were sent once; send the remaining bytes with an empty File vector. The local input owners are consumed even on errors, including timeout, so callers that require a retained owner must explicitly duplicate it beforehand. Receive returns owned Files without assuming their kernel kind. Message operations validate AF_UNIX and SOCK_STREAM before transfer: TCP returns EAFNOSUPPORT (97), Unix datagrams return EPROTOTYPE (91), and ordinary files return ENOTSOCK (88). All input owners are still consumed on rejection; ordinary File methods retain their existing kind checks. MSG_CTRUNC, MSG_TRUNC or more delivered owners than the explicit limit return EMSGSIZE (90), close every delivered descriptor, and preserve the caller's byte buffer. A successful receive copies only its returned prefix; zero with no owners is stream EOF. This transport supplies no Wayland parser, object identifiers, protocol lifecycle or browser authority policy; those remain source programs.

Entropy.fill blocks until kernel randomness is ready; empty slices succeed. A later error preserves the already-filled prefix and untouched tail; no fallback generator is used.
A successful Stop acquisition blocks SIGTERM for the execution lifetime; failure restores the previous mask and does not claim it. Dropping Stop closes its descriptor without restoring the mask, even after the last Stop drops. Multiple Stops share the pending signal queue; delivery is not broadcast and standard signals may coalesce.
Until its first true, requested() consumes one pending SIGTERM or returns false without blocking; later calls return cached true for that Stop. Its readiness watch reports unread SIGTERM and need not remain readable after consumption.
Native Stop.target is the program PID; interpreted Stop.target is the owned syscall broker PID. The interpreter CLI driver/wrapper PID is not this endpoint: graceful requests must use the published target.
After a successful Stop claim, spawned children restore only the SIGTERM mask bit saved before the first successful acquisition, preserving every other bit. Without a claim the mask stays unchanged; an originally blocked SIGTERM remains blocked.

Captured process files share offsets; rewind before reading. Closed File returns EBADF, drops harmlessly and closes the assigned child stream. Spawn validates NUL-free arguments, chooses argv0 velvalia, clears environment and executes the File with execveat, without PATH/shell fallback; exec failure returns errno. Direct children receive parent-death SIGKILL. No caller slice pointer survives I/O.
File/ReadFile/Directory/ReadDirectory/ForeignCommand/Image/Channel/NullDevice/Listener/Readiness/Stop drops close once; ReadRegion unmaps/closes; Worker and ForeignSession kill/reap/close. Standard-stream drops leave inherited streams open; acquisition preserves inherited closed streams.
TemporaryFiles grants only creation of fresh, initially empty anonymous read/write Files through the same operation as World.temporary_file(). Grant acquisition and destruction perform no host I/O; each temporary_file call exclusively borrows the affine grant, returns an independent owned File, and propagates existing host errors. The File can outlive the grant and retains ordinary File operations, including sealing and typed descriptor transfer. This grant has no path or environment selector, no byte/file-count policy, no implicit stream or executable access, no source constructor or World factory, and no child-image transfer slot. `Image.buffer(bytes)` instead returns sealed immutable storage; a Weston wl_shm pool refuses its writable shared mapping. [Narrow grant and real compositor proof](../bench/anonymous-files.md).

TcpPort is an affine port grant, not a socket. Its port never changes, and each derived Connector snapshots a numeric address with that same port. Grant parsing and World.tcp_port reject zero; construction and destruction perform no network I/O. A browser can take separate --grant http=80, --grant https=443 and --grant dns=53 capabilities, using the last for an explicit DNS-over-TCP client. TcpPort has no child-image transfer slot in this slice.

Connector.connect_deadline checks expiry before opening its destination socket and returns ETIMEDOUT (110) when its deadline expires. One absolute deadline covers setup and every interrupted readiness wait; readiness is followed by SO_ERROR, so refusal returns ECONNREFUSED (111), never a falsely successful File. Every unsuccessful attempt closes its private socket once. It performs no name resolution and retains the exact Connector destination; a separate Clock grant is needed to observe monotonic time when constructing a deadline.

Readiness drops only its wait set. Unwatch before closing a watched descriptor if aliases remain. Wait batches at most 64 events without limiting registrations; expired deadlines poll once.
Read interest reports half-close; drain readable final bytes. Write-only interest does not report peer write-half closure repeatedly.

ForeignCommand admits one immutable initial image, then borrows a read/execute subtree and explicit null device under kernel confinement: no sockets/descendants, credential changes or filesystem metadata mutation syscalls; parent death and deadline kill the child; reexec keeps confinement. The child may create and ftruncate anonymous memfds for scratch and capture memory, and those or its private read/write/seekable output memfds can supply reexecuted anonymous code under the same confinement. Preexisting special files and mutable runtime code inside the root remain available, and outside metadata/clock/entropy remain observable. This is not an authenticated velvalia child. The exact fixed environment and limits are in docs/ir.md.
Generated programs have no ambient filesystem/environment/process imports or source-declared host imports. std::time::http_date formats supplied time; it grants no ambient clock. std::text supplies source-only utf8_lossy (maximal ill-formed subparts), form_decode, escape_html, Unicode whitespace trim and Unicode 17 scalar lowercase_chars (expansions, no contextual final sigma); it grants no effects.
Normal destruction follows the [ownership rules](#ownership-storage-and-views),
including the order for partially consumed arrays. Outputs and statuses stay
distinct from traps. `witness/bridge/output.rs` observes bytes, status and trap
kind separately.

### Declarative source macros

After an expansion refusal, diagnostic recovery leaves the failed invocation
at its consumer and continues through the same ordered traversal. It discards
speculative syntax and restores capture and origin writes at that invocation.
Completed parents, sibling expansions and their authored rule and token
identities are retained. A recovered source closure carries its original
diagnostics and the ordinary refusal.

Source-loading `--stats` counts `macro_expansion_attempts` when a declarative
invocation begins preparation and `macro_expansions` for retained origin
records. These counters cover the traversed source closure.

Module-scoped `macro_rules!` definitions produce ordinary source expressions,
patterns, statement lists or items. Matchers accept literal token trees and
`expr`, `ty`, `block`, `pat`, `pat_param`, `path`, `literal`, `ident`,
`lifetime` and `tt` fragments. `*`, `+`, and `?` repetitions
preserve nesting and require matching
capture lengths when several repeated names are emitted together. Separators,
optional trailing commas, recursive item producers, and nested macro calls are
supported. When a repetition requires input after a comma and the only
following matcher is `$(,)?`, the final comma can end the list. Both a comma
separator and an explicit comma before a capture can introduce another member.
Expression, block, type, pattern, path and literal captures remain opaque when
forwarded. Substitution preserves precedence; later literal-token or identifier
arms cannot inspect them. A `tt` capture forwards any of them as one opaque tree.
A literal `@` is punctuation in a token tree. A repeated `tt` consumes one
punctuation token, opaque fragment or whole delimited group per iteration.
Literal forms follow the ordinary source lexer; unsupported literal
prefixes fail before matching. A literal capture permits unary minus only on
integer or float literals. Negated boolean, string, character and byte-string
literals refuse even when unused or forwarded through an opaque expression;
this explicit boundary does not select a later matcher arm. Literal matcher tokens retain their exact spelling, including raw
string delimiters and byte escapes. Unused expression captures do not expand
nested macros or read includes. Unused type captures do not resolve their names; unused pattern captures do not
expand nested macros. Pattern and path captures retain their grammar category.
Each emitted occurrence gets fresh syntax and ordinary checking at its use site,
including positional `impl Trait` obligations and constructor inference.
Empty nested repetitions retain their outer iteration counts.

A bare `$` is literal only at the end of its current token tree, including a
nested group. It can be captured as `tt`, matched exactly, and forwarded through
self-invocations. Dollar repetition separators follow the ordinary fragment
follower rules. Every template is syntax-checked, including unselected arms
and empty repetitions. Unbound `$name` pairs retain the projected dollar and
reconstruct the identifier from its semantic name: reserved keywords become raw
(`$mut` emits `$ r#mut`), while ordinary names become plain (`$r#name` emits
`$ name`). Bound captures keep their exact token identity. Literal arms distinguish
`name` from `r#name` and keywords from raw identifiers; transparent `ident`
and `tt` captures preserve that distinction. Metavariable names and fragment
specifier names normalize, so `$r#x:r#ident` binds the same variable as `$x`.
Recursion fingerprints, semantic token digests, provenance replay and the unit
token tape retain the complete token spelling.
An invalid generated definition rolls back its producing item invocation and
retains wildcard recovery.

A fragment that cannot begin at the next token lets matching try another arm.
Once its parse starts, a parse error is fatal. A type or path fragment must end at the
matcher boundary or precede `{`, `[`, `,`, `=>`, `:`, `=`, `>`, `>>`,
`;`, `|`, `as`, `where`, or a repetition with allowed first tokens.
Separated repetitions use the same follow set. Nested generic closers can split
`>>`, `>=` and `>>=`: the type owns its consumed prefix, the matcher retains
the suffix, and failed arms or repetition iterations restore the exact input.
Splitting preserves source origins and never joins separate tokens. Pattern
fragments may precede `=>`, `,`, `=`, `if` or `in`; `pat_param` also permits `|`.
`pat` includes top-level alternatives, while `pat_param` parses one non-alternative
pattern. Forwarded opaque patterns retain their original parse. Nullable nested
repetitions must satisfy the following-token rule when skipped as well as taken.
A literal-valued expression capture can supply a pattern; an opaque arbitrary
expression or constant-path expression cannot. Use `path` for a constant or
constructor path. Opaque expressions can still match unused pattern captures.

A `lifetime` capture consumes one lifetime token, including `'static` or `'_`,
and remains transparent through nested calls and `tt` forwarding: literal
lifetime arms can inspect it. Unused captures need no lifetime binding; emitted
occurrences follow ordinary lifetime and borrow rules, including the existing
labeled-loop refusal. Repetition lookahead uses the same token classification as
capture matching. A `block` capture parses one braced block and can be forwarded
as a block, expression or token tree. Each use materializes a fresh block,
including in positions that require a block such as an `if` body.
Captures retain their source syntax contexts.
Ordinary names inside parsed captures resolve in the destination
module and `Self` environment. Nested macro calls inside captures retain their
original textual macro scope. Introduced local bindings have a separate syntax
context for each expansion; repeating a binding preserves ordinary lexical
shadowing. Block imports follow explicit block ownership and parent links, so
generated siblings remain separate even when their source anchors coincide.
Constant-initializer checks likewise follow expression ownership.
Unqualified template item names use the destination namespace, while `$crate`
names the defining source crate. Module `#[macro_use]` and `#[macro_export]` expose declarative
macros through source-module scope; exported qualified calls and
`macro_export(local_inner_macros)` retain the defining crate. All resulting
ownership, generic, capability and effect obligations use the normal frontend
and independent IR checker. Expansion adds no runtime operation or checker
privilege.

Ordinary Rust-2021-shaped macro imports and reexports bind existing source
macros without copying their definitions. A textual definition can be exposed
with `pub(crate) use name;`, imported with `use crate::macros::{name as alias};`,
and invoked by the imported name or an accessible module path. Nested groups,
module aliases, explicit roots, glob reexports and block-local imports use the
same source bindings. A grouped `self` leaf never imports a macro; for ordinary
names it keeps binding every namespace of the named item, and a `self` segment
inside a path stays transparent, as before (both are velvalia extensions).
Private, parent, crate and ancestor-restricted visibility apply at every path
component; a reexport cannot widen the imported binding. A nonexported textual
macro can be reexported within its crate; public reexports require an exported
macro or an already-public macro binding.

The unqualified right-hand side of a macro reexport selects the textual
definition visible at that use declaration. The resulting path binding is
hoisted, so earlier calls may use it. Textual definitions keep source order and
win over imported macros in the same lexical scope. A closer import of a
different definition conflicts with inherited textual scope. Ordinary imports
do not leak unqualified names into child modules; exported path names live at
the defining crate root. Distinct glob candidates are ambiguous on use, identical
definitions reached through multiple globs agree, and duplicate explicit macro
imports refuse even when unused. Aliases preserve the original definition's
syntax context and `$crate`; free helper macros still resolve in the caller's
namespace. Macro, value and type imports are checked independently.

Expansion rechecks selected definitions after all generated uses are present;
a later generated import cannot silently change an earlier expansion. It does
not defer an initially unresolved call to await a future producer. Built-in
macro spellings remain reserved, including import aliases. Exact input and
expansion replay retain use paths, type-only leaves, visibility and structural
block owners; malformed module/block ancestry refuses before lookup. Diagnostic
partial-item planning keeps its existing external/nested producer and exact
import-replay boundaries. None of these source bindings adds IR authority.

Bare `module_path!()` produces a static string for its expansion destination,
including modules created by declarative output and the destination of forwarded
expression, block and token-tree captures. The first component is the selected
root file's stem with hyphens changed to underscores, matching Rust's default
crate naming; provider-owned code uses the declared provider crate name, and
library-owned code uses `std`. Provider aliases and internal lookup names never
appear. Nested provider macros still use the consumer's destination. Empty
parentheses, brackets and braces are accepted; arguments, generic qualifiers and
qualified builtin names are refused. Lowering is an ordinary string expression,
with unchanged token-origin replay and independent IR checking. A checked module
rename that changes this observable string refuses with `E_EDIT_MEANING`, also
inside a mixed transaction. Body replacements reparse in their actual module.

Bare `file!()` produces the selected source path at the invocation, and `line!()`
produces its one-based line as `u32`. Nested provider templates use their consumer's
invocation; forwarded expression/block/token-tree captures retain their authored
caller span. External-module code uses that module's source, and provider-owned
functions use the provider source. Relative and absolute spelling follow the
selected source path; `--source-dir` joins the selected root and file. Diagnostic
path mounting cannot turn a caller into the provider's definition location.
Empty parentheses, brackets and braces work; arguments and qualifiers refuse.
File paths materialize after source selection as ordinary checked-IR text; line
numbers use ordinary integer constants. Parser-time literal consumers such as
`format!(file!())`, `concat!(file!())` and include-file arguments remain unsupported;
file! works as a value, constant or ordinary formatting argument. Source units supply
physical source paths from their authenticated manifest while retaining virtual
projection identities; imported generic bodies keep their defining source path.
Meaning-preserving renames and moves check observable path/line values; explicit
body replacements may change them. All candidates revalidate exact macro origins.

A compiler invocation selects a declarative provider with
`--source-dir DIR --macro-provider CRATE:ALIAS=PATH`. Each selector names a
separate relative `.vva` root beneath DIR and loads its declared modules through
the source directory capability. Selected crate names, consumer aliases and roots
are unique. Selection exposes exported macros as `ALIAS::NAME!` or
`::ALIAS::NAME!` in the consumer's external prelude; it never imports them
unqualified or discovers dependencies implicitly.

A provider gets its own external aliases through repeatable
`--macro-provider-dependency OWNER:ALIAS=CRATE` options. OWNER and CRATE name
already selected providers. ALIAS belongs only to OWNER, independently of the
consumer aliases and of other providers' aliases. For example,
`--macro-provider-dependency facade:tokens=atoms` lets the selected facade use
`tokens::name!` from the selected atoms root. Options may precede the root
selectors. The complete graph is validated before any source read: every endpoint
must be selected, each owner's aliases must be unique, and self-edges and cycles
refuse. Source loading and authenticated replay apply the same validation as the
CLI. The graph is explicit source input and participates in request/reuse identity.

An optional authored private crate-root declaration can use
`extern crate CRATE as ALIAS;` or `extern crate ALIAS;` for its selected binding.
The final alias must equal that binding's alias. The Rust control passes the
authored external name as its `--extern` key; a crate's metadata name alone is
not an additional external-prelude binding. A declaration creates a private
crate-root module binding, so `crate::ALIAS::name!` and `self::ALIAS::name!`
work within that crate and retain ordinary privacy across crates.
`#[macro_use]` additionally supplies unqualified macros after ordinary local
macro bindings. Its bindings are visible within the importing crate, including
its descendant modules, and the later declaration wins between competing
macro-use imports. They can be imported privately or with crate visibility, but
cannot be publicly reexported by an unqualified name. An explicit qualified
`pub use ALIAS::name;` can reexport an exported macro. The macro-use prelude by
itself does not create a `$crate::name!` member.

Consumer declaration failure still suppresses that selected root's source reads,
even after a later matching declaration. Provider-owned declaration state belongs
to its referring dependency edge; failure does not change another owner's edge
or the target's crate identity. Public extern declarations, submodule extern
bindings, selective `macro_use(name)`, and macro-generated extern declarations
remain explicit boundaries. Structural validation requires the exact root-module source owner (a root file
or a selected include at that root) and an extent within that file's byte length. Exact byte replay
also authenticates declarations, selected edges and unused loaded input.

Ordinary named macro imports and reexports preserve the original definition.
`$crate` names that defining crate through any reexport chain and obeys privacy.
Unqualified helpers and plain external paths in a macro template retain caller
lookup; selecting a provider dependency does not inject its helpers at a later
consumer invocation. The parser and resolver share each owner's alias selection.
Authored local type/module bindings and generic parameters retain their ordinary
precedence. Relative external aliases colliding with glob-imported or generated
bindings are refused until their expansion-context distinction is represented;
explicit absolute or `crate::` paths disambiguate those cases. Built-in macro
names remain reserved.

Provider selection, expansion, checked admission and execution are separate.
Ordinary qualified paths traverse the selected root's existing declarations with
the same type/value namespaces, visibility, generic rules and checked IR as local
modules. Direct-root globs, public re-export chains, aliases of real submodules,
and accessible ordinary twins of imported macros use that same traversal.
Private ordinary twins remain absent when an exported macro alone is visible.
Provider-owned paths use only that owner's selected dependency aliases; a
consumer alias cannot supply an unselected dependency. Authored private extern
bindings also support ordinary `crate::ALIAS`, root `self::ALIAS` and
`super::ALIAS` reaching the root, with their usual crate-local visibility.

Imports are hoisted: a later strong type/module alias is resolved before an
external fallback can populate dependent imports or globs. Otherwise an early
glob could retain names from the wrong module. Explicit absolute paths select the
external input even when a local alias has the same spelling. Failed authored
extern bindings remain unavailable. After ordinary local/generic shadowing,
an ordinary path selecting a provider alias that collides with an intrinsic
or implicit prelude type or crate (such as `core`, `u8`, `Vec`, or `Option`)
is refused with E_MACRO_PROVIDER, including root and nested globs. Macro
selection remains separate. Other selected aliases never fall through to a
primitive or standard-library member when that provider member is missing.

An entire selected root has no authored Module declaration to import under a new
ordinary alias; `use ALIAS as other` and grouped `self` variants remain located
refusals. Renaming a provider submodule onto that same external alias also remains
an unresolved-import boundary; choose a different alias. Weak/glob/generated
alias collisions retain the preceding explicit boundary. Partial-item replay
still requires exact selected inputs and lookup reads; mounted scope names alone
do not supply a provider selection or admit a provider-dependent item.

Generated `$crate` paths can reach checked ordinary items in their defining
crate. The crate name and alias `std` remain reserved on every selected root and
dependency edge because this interface does not replace the implicit standard
crate or prelude. Source selection never runs build scripts or reads an ambient
`OUT_DIR`; unsafe operations, unchecked cells and ambient effects keep
their existing refusals.

Use these selectors with source `check`, `build` without `--index`, `run`,
`ir`, `authority` or `residual`. Every selected source and expanded call still
undergoes ordinary diagnostics, checked IR admission and capability checking.

### Selected generated provider sources

Select every generated source file individually with repeatable
`--macro-provider-generated OWNER=PATH`, where OWNER is an already selected
crate name and PATH is a canonical relative path beneath `--source-dir`.
Select compile-time path-expression values with repeatable
`--macro-provider-env OWNER:NAME=VALUE`. An environment value grants no file
or directory access, and no host environment is consulted. For example, a root
at `atoms/lib.vva` can use these explicit inputs:

```text
--macro-provider atoms:front=atoms/lib.vva
--macro-provider-generated atoms=generated/atoms.rs
--macro-provider-env atoms:OUT_DIR=../generated
```

An authored item-position `include!(concat!(env!("OUT_DIR"), "/atoms.rs"));`
then reads precisely `generated/atoms.rs`. `OUT_DIR` has no special semantics:
`env!` reads the selected value for its literal name. The path expression can
be a string literal, a selected `env!`, or recursive `concat!` of strings,
characters and those expressions, with ordinary macro delimiters and optional
trailing commas. Relative paths resolve against the including source file;
lexical normalization must lead to one of that provider's selected files.
Absolute or escaping paths, missing selections, missing values, unreadable files,
invalid UTF-8 and active include cycles refuse with located diagnostics.
Duplicate or malformed selections refuse before any source read. Option order
does not affect which selected owner receives a file or environment value.

Each include site has its own source-file identity, byte length and retained exact
bytes, even when two sites select one physical file. Its source spans remain in
the included file, its scope remains the include site's module, and its defining
crate remains the selected provider. This preserves `file!`, `line!`,
`module_path!`, exported-macro identity and `$crate`. Textual lookup compares
include-anchor ancestry without rewriting source spans. Rust's ambiguity between
a later included definition and a competing outer textual definition is retained;
internal use and later authored shadowing follow their ordinary scopes.

Replay validates the include graph before lexical traversal and binds every loaded
provider file to one module or include site. Byte-authenticated replay reconstructs
the source program and rejects changed generated bytes, including unused comments.
Include and nested path bindings are rechecked after declarative imports expand,
and standalone replay enforces that same check. Stored requests bind both file
and environment selections; input-byte changes invalidate reuse. No selection makes
ordinary provider items, traits, coherence, borrows or effects checked merely
because their source could be parsed.

An authored declarative macro named `include` retains its existing binding.
Shadowed `env/concat` path macros, other path-expression producers, expression
or statement includes, includes emitted by declarative expansion, and external
`mod` declarations inside an included source remain explicit implementation
boundaries. Inline modules and recursively selected item includes are supported.
An include outside a selected provider is a source-input policy refusal; Rust has
no equivalent selection policy. Existing literal `include_str!/include_bytes!`
behavior is unchanged.

### Declarative expansion positions

Statement invocations splice their output directly into the destination block;
they create no implicit scope. Empty output is valid there. A trailing invocation
semicolon discards the final value; without one, a final expression becomes the
block tail only at a terminal destination. Nested invocations inherit these rules.
Brace-delimited invocations end a statement unless followed by `.` or `?`, so
`call!{} - value` begins a separate unary-minus expression. Non-brace calls need a
semicolon as statements or parse as a single tail expression. Expression-only
positions reject empty or statement-list output with `E_MACRO_EXPANSION`.
Expansion walks live syntax depth first, left to right, through one shared normal
and replay traversal. Captured binders obey ordinary shadowing, block imports
cover the destination block, and ownership, views and cleanup retain their ordinary
rules.

An inherent or trait implementation can invoke declarative macros in member
position. The output may contain methods, associated constants, associated
types, nested member invocations or no members. The implementation's ordinary
rules govern which members are legal, duplicate names, trait conformance,
visibility, and the meanings of `Self` and receiver parameters. A brace-delimited
call ends at its closing brace. Parenthesized and bracketed calls require a
semicolon. Expansion preserves order within each member kind and uses the
ordinary method and associated-item parser. Failed member output rolls back
that invocation's syntax and provenance. Exact replay binds the authored
invocation to its implementation and reproduces its destination member lists. Partial checking
requires a complete expansion context to replay an implementation that uses
member macros. Inherent member names introduced by expansion must be unique
on overlapping receiver types. The overlap check uses receiver types and
implicit sizedness. Additional bounds can leave a conservative refusal.

A declarative item invocation can emit private `macro_rules!` definitions in
its destination module. A definition takes effect at its position in the
transcribed output. Later output and authored syntax can invoke it, including
in child modules declared after the definition. Two definitions emitted by one
expansion shadow in order. If the latest generated definition competes with
one from outside its expansion, a use outside that expansion reports ambiguity.
A later authored definition can shadow a generated one.

The outer invocation can forward transparent captures into a definition and use
a captured dollar token to write the inner matcher's metavariables and
repetitions. The inner matcher uses ordinary rule validation, hygiene and
fragment parsing. A malformed inner rule rolls back the producing invocation,
including preceding definitions and ordinary items in the same output. Replay
recreates the definition, its output position and each selection from authored
tokens. A generated `$crate` retains the crate of its keyword token, including
when a provider supplies that keyword and the consumer supplies the dollar.
Queries attribute a generated definition to its producing expansion. Partial checking
requires a complete producer closure before selecting a generated definition.
Replayed imports compare the exact source expansion and its output offset across
lexical projections that assign different internal expansion indices.

Pattern invocations expand as exactly one complete pattern, including in match
arms, `matches!`, let/let-else, if-let, while-let, for loops, and function or
closure parameters. Tuple, named-field, enum, slice, reference, `@` binding and
or-pattern children use the same expansion traversal and active-invocation
recursion check. An expansion may supply tuple/slice `..`; ordinary typed
placement checks still apply. Empty output, trailing syntax and invalid
expression-to-pattern materializations refuse. Unknown or unavailable providers
have `E_UNSUPPORTED_MACRO` at the invocation, with failed attempts rolled back.
Inactive cfg/cfg_attr carriers do not retain invocations or capture materializations.

Parameter patterns retain header lookup scope and are bound before body imports;
a body import can hide a parameter without changing its declaration pattern.
Bodyless signatures allow expanded immutable single bindings or wildcards.
Let-else waits for expanded bindings before constructing its success tuple,
preserving reference modes and mutability. Array/slice patterns test length before
indexing, and `@` tests its subpattern before binding the complete value. Bound
slice rests such as `middle @ ..` retain a located unsupported boundary.
Indexed elements retain ordinary borrowing checks: moving a non-Copy array
element and simultaneous mutable index bindings remain conservative refusals.
Constant path patterns admit module constants with scalar literal initializers,
including negative integers and floats, and require their declared type; associated and computed constant patterns
retain explicit unsupported diagnostics.

Pattern aliases, capture materializations, function patterns and let-else exports
are authenticated by exact source and expansion replay. A macro-free program
cannot carry synthetic pattern-export records. Generated query identities
include nested and participating export dependencies. Exact caller-authored
binding tokens passed through `ident` or `pat` can be renamed when every role and
reference has complete, stable evidence. Template bindings, duplicated or mixed
roles, and changes to macro selection or another reference refuse without
publishing files. Parameter ownership is recorded separately from lexical lookup.

The current fragment set is deliberate. Other fragment kinds, procedural
macros, block-local macro definitions, generated macro exports, opaque outer
captures inside generated definitions, selective `macro_use`
imports, attributes on invocations, and expansion that discovers external
source modules have located refusals. Built-in macro names remain reserved.
Direct macro invocations in type positions remain unsupported. Captured types work in ordinary type positions,
qualified receivers and generic arguments. A captured path can supply type,
expression or pattern paths; an opaque type must be forwarded through a path
fragment and actually contain a path before it can do so. Path materialization
never retires a recorded type materialization. As in Rust, opaque starts commit
to path/block parsing or repetition ambiguity; invalid materializations do not
silently select a later arm. Opaque types cannot
directly become struct literals or trait bounds. `impl $t for Target` with a captured trait type
has a located unsupported diagnostic. Existing ordinary type and constant
expression boundaries still apply. Repetition heads must determine continuation without overlapping the
following matcher. Fragment ambiguity has a located diagnostic; pure literal
overlaps that Rust can disambiguate with its matcher automaton remain explicitly
unsupported. A repeated active invocation has a located recursion diagnostic;
ordinary allocation and representation rules govern expansion storage.

When expansion fails, source reports continue at independent invocation boundaries.
Each failed attempt rolls back its temporary syntax, generated items and capture
materializations, while the report retains its located error and blocked region.
Malformed definitions do not manufacture additional matcher errors at their calls.
Unused captures remain unexpanded during recovery, including their nested includes.
The partial tree retains the original refusal and is marked incomplete; it cannot
enter name resolution, checked lowering or an accepted semantic index.

The frontend delta-checkpoint format does not yet encode expansion dependency
and hygiene identities. Programs with actual macro expansions therefore receive
fresh frontend admission. Compiler-generated derive bodies use declaration
anchors and have no editable body slots. The checkpoint binds the complete
derive attributes and declaration bytes in the topology, including when several
derives share an anchor. Authenticated checked artifacts and source-unit
linkage retain their normal checks. Exact source replay binds destination and
textual scopes, structural block owners, statement positions and splice coordinates,
selected matcher rules, identifier roles, split-token origins and every fragment
materialization. Captured types belong to their expansion's generated syntax.
Queries expose those references; renaming a declaration with generated capture
references refuses rather than publishing an incomplete rewrite. Authored local
captures can be renamed only when every materialization is a complete value
reference to the same binding or parameter. The candidate must preserve selected
rules, capture topology and every caller reference target; mixed transactions
also check the rename-only subset. A failed proof produces a located
`E_EDIT_REFERENCES` and publishes no source or generation change. An authored
body may replace its type arguments through the checked edit path.
A macro definition or capture edit must reexpand the affected source before
its checked result can be published.
