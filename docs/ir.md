# velvalia IR reference

The velvalia IR has explicit types, functions, local slots, places and structured
instructions. Executable bodies are monomorphic; checked unit package envelopes
also describe abstract owned parameters and concrete specializations. Producers may construct arbitrary IR.
Only the checker can produce the `CheckedProgram` or `CheckedUnit` accepted by a backend.
Source `E_PRIVACY` enforces field access in source programs, and the independent
checker mints the wrapper that supplies IR admission authority.
[Authenticated units](units.md) independently verify imported interface contracts;
a unit never fabricates a whole-program admission.
Parsing text, producing transformed IR and loading store bytes grant no authority.
The [x86-64 UEFI target](uefi.md#sealed-machine-route) binds platform leaves
to checked function and type slots. Its child image carries IR text and an
entry slot so the build driver can recheck the IR and verify the native bytes.
Source configuration and call-site file/line macros add no trusted IR operation.
The producer selects conditional syntax and emits ordinary booleans, integers and
text; the checker and independent interpreter apply their existing contracts.
Inherent and required trait associated constants are source producer forms.
Their uses produce ordinary literal and constructor instructions subject to the
same independent check.
Declared trait application regions are source proof evidence. A fixed trait
input uses the ordinary reference-origin check before IR admission.
Specialization emits a monomorphic call through the existing IR contract.
The source producer resolves named literal array lengths to concrete counts that
use the existing checked array type and layout rules.
Debug builders are ordinary source aggregates holding exclusive formatter views.
Their calls, field storage and returned origins use the existing independent checks;
changing a builder's returned view to static is invalid. Formatting adds no IR authority.
Declarative expression and type captures are source producer data. Their replayed
origins and lexical block ownership grant no checked IR privilege; a captured
borrowed type must satisfy the same parameter-derived return-origin contract.
Statement macro output splices into source blocks before ordinary elaboration.
Its locals, loans, temporary lifetimes and cleanup use the existing checked rules;
positions, splice coordinates and capture roles add no trusted IR operation.
Implementation member macros likewise produce ordinary source methods,
associated constants and type definitions. The checker receives the constructor
instructions and monomorphic calls produced by ordinary lowering.

## Text and identity

Files use `.vvair` and begin with the exact first line `velvalia-ir 1`.
The revision describes the text format. Unsupported or absent headers are errors.
`velvalia ir SOURCE` writes it; `check`, `build`, `run`, `test` and `authority` accept it.

`ir` serializes the admitted original program. Native emission may instead use
a rechecked optimization of that program. `build --profile --profile-ir PATH`
writes the exact checked IR selected for native emission, including the
original fallback when an optimization candidate is rejected. See
[native CPU profiles and selected IR](#native-cpu-profiles-and-selected-ir).

Optional `source "path"` records assign diagnostic file indices in order. They
carry no read authority. Nonempty maps require every function/instruction file
index to exist; empty paths reject. Source emission binds actual source/library
roots before authentication, so program directories and explicit library paths
remain openable. Paths and metadata survive text/binary round trips and inlining.
CLI input without source records uses the `.vvair` path and actual instruction
line in that file; raw in-memory IR interpretation retains producer metadata.

Types and functions are indexed from zero in declaration order. A function's
locals are indexed from zero; its first `params` locals are parameters.
Names identify diagnostics and selection of entry functions and grant parameters.
Type names do not grant authority or change a type's shape. Function names must be unique.
Source-produced member labels retain an encoded resolved owner path alongside
the exact source ordinal; family substitution labels retain the resolved family
owner. The checked certificate projects these labels and checked type arguments
to review identity. Neither the label nor its origin metadata grants admission,
visibility, or authority; unit linkage keeps its separate exact binding grammar.

Outside quoted words, whitespace separates tokens and `#` starts a comment.
Quoted words use JSON-style string escapes. Instructions begin with
`@line:column`; `@line` means column 1. A function may specify its file index.
An instruction may override that file with `@file/line:column`, preserving the
original location when an IR transformation copies code between functions.
Text-format errors use E_IR_TEXT; checker errors retain instruction locations.

The complete [scalar program](../tests/reference/scalar.vvair) is an executable
reference case: its expectation is 42 and the native gate runs both routes.

The first seven types must match this primitive prefix exactly, including names.

## Types

| Text after `type NAME` | Meaning and checked constraints |
| --- | --- |
| `unit`, `bool`, `char`, `f32`, `f64` | Unit, booleans, Unicode scalar values, binary32 and binary64. Binary32 has size and alignment four bytes. |
| `int BITS signed\|unsigned` | BITS is 8, 16, 32, 64 or 128. |
| `struct copy\|move NAME TYPE ...` | Ordered named fields. A copy declaration requires every field to be Copy. |
| `enum copy\|move` ... `endtype` | Ordered alternatives written `variant NAME FIELD TYPE ...`; Copy requires Copy payloads. Non-Copy affine enums use move; affine is rejected with a token edit to move. |
| `struct sealed copy\|move ...`, `enum sealed copy\|move` | Construction and representation access belong to the declaring unit. The unit binder supplies the principal and declaration slot. |
| `struct consume ...` | Sealed linear owner with one payload, or opaque `?Drop` parameter with no fields. |
| `ref shared\|mut TYPE` | Shared or exclusive reference to a sized value, slice or text; a function referent permits only shared references. |
| `slice shared\|mut TYPE` | Unsized sequence shape; values require a reference type. |
| `array TYPE LENGTH` | Fixed-length owned elements. |
| `vec TYPE`, `box TYPE` | Owned growable sequence or owned indirection. |
| `cell TYPE` | Sealed inline storage with its payload's layout. The payload is copied or exchanged whole through a shared reference; no place projection enters it. |
| `refcell TYPE` | One signed 64-bit borrow word followed by the payload. Only a guard reaches the payload. |
| `guard shared\|mut REF` | Affine borrow guard. REF must be `ref shared C` with C a `refcell`. It is one address, and its only reference leaf is that sealed REF. |
| `str` | Unsized immutable UTF-8 text; values require a shared reference. |
| `dyn [drop-authority OP ...]` ... `endtype` | Sealed unsized interface with ordered monomorphic slots and an owning cleanup ceiling, carried by shared or exclusive references or an owning Box. Omitted cleanup authority is empty. |
| `function RESULT PARAM ... [authority OP ...]` | Unsized borrowed-call signature with an advertised host ceiling, empty when omitted. Parameters must be sized values and the result must be owned, sized and contain no views. Only shared references may carry this type. |
| `world`, `arguments`, `environment`, `exit_status`, `stdout`, `stdin`, `stderr`, `directory`, `read_directory`, `file`, `read_file`, `foreign_command`, `foreign_session`, `image`, `channel`, `worker`, `read_region`, `null_device`, `process`, `clock`, `child`, `listener`, `connector`, `tcp_port`, `temporary_files`, `readiness`, `entropy`, `stop` | Affine authority-bearing values. |

All type indices must exist. Recursive by-value layouts reject; introduce Box or
another indirection. Unsized text cannot be stored by value or as a container
element. Mutable text references reject. Box, Vec and owned arrays cannot
contain views, including nested reference-bearing aggregates. Struct/enum views
may live in locals, parameters and results. Cell and refcell payloads are sized
and contain no views either; a guard is itself a view. Cells and guards are
never Copy, and a Copy aggregate cannot contain one.

The 128-bit integer types use the existing integer shape; the seven-type
primitive prefix and IR version are unchanged. On the native x86-64 target,
both signednesses occupy 16 bytes with alignment 16, stored low 64-bit half
before high half in little-endian order. Aggregate field offsets and array
strides use that layout. Copies, references and the aggregate call/return path
preserve the complete value. Native scalar entry results use exactly 16
little-endian bytes for these types; every existing scalar keeps its eight-byte
result payload. The driver prints the full signed or unsigned decimal value. Independently
authenticated unit layouts retain the same 16-byte extent and alignment with
the aggregate ABI flag; decoded claims must exactly match the independently
derived layout, including during cached interface reuse.

Scalars and shared references are Copy. Exclusive references and capability
values are affine. Aggregate Copy declarations are independently checked.
A custom destructor is declared `destructor TYPE FUNCTION`; it belongs to one
non-Copy struct/enum and has signature `fn(&mut T) -> ()`. Ordinary calls cannot
invoke destructor functions directly.

## Functions and places

```text
fn NAME PARAMETER_COUNT RESULT_TYPE [file FILE_INDEX] [test]
[authority @FILE_INDEX/LINE:COLUMN OPERATION ...]
local NAME TYPE let|mut
...
endfn
```

The optional authority field is an upper bound on the function's conservative
transitive host-operation set. An absent field is unbounded; a present empty
field forbids host operations. The source producer and text reader canonicalize
names as a sorted distinct set. The independent checker validates the vocabulary
and canonical representation, then derives all local operations, including
unreachable instructions, transitive calls and structural/custom cleanup.
Each call edge consumes the callee's declared host set when present, otherwise its
derived set; this also applies to recursive and custom-destructor edges. The
function's own derived host set must be a subset of its declaration. A callee body
change within its declared ceiling leaves callers' host summaries unchanged.
Checking-unit interfaces export that declared host set after containment succeeds;
unbounded functions retain their derived rows. Non-host intrinsic facts remain
part of unit identity for independent computation-policy checks.
Borrowed-callable and dyn-witness coercions likewise use the target's declared set
when present, otherwise its derived set, and independently prove containment
in the selected interface contract. Erased contracts default to the empty set.
Pure intrinsics do not consume authority. Cleanup names such as `file_close` are host
operations even though they are not intrinsic instructions.
The capability-free intrinsic set is `char_from_u32`, `f32_from_bits`,
`f32_to_bits`, `f64_from_bits`, `f64_to_bits`, `array_repeat`, `str_len`,
`str_as_bytes`, `str_from_utf8`, `assert`, `vec_new`, `vec_len`, `vec_push`,
`vec_pop`, `disjoint_mut`, `replace`, `box_new`, `cast`, `clone`, `cell_new`, `cell_into_inner`,
`cell_get`, `cell_replace`, `refcell_try_borrow` and `refcell_try_borrow_mut`.
Their native and interpreter implementations have no user allocator or trap
hooks; allocation and trapping remain outside host-authority accounting.

`E_AUTHORITY` locates the declaration and names the first forbidden operation
in lexical order plus a finite call path from the bounded instance. An imported
callee's authenticated summary is terminal evidence when its body is unavailable.
A call charged to a declared ceiling terminates there with `(declared ceiling)`,
or `(authenticated import; declared ceiling)` for an imported callee, without
claiming the operation occurs in the current callee body.
Source-less text IR locates the declaration at its actual directive; explicit
source records preserve the supplied file/line/column. Function binary framing
(`VVAIRF04`, full program `VVAIRB10`) includes the optional bound and position.
Decoding supplies no admission. Exported unit headers carry the same field;
imports match bound presence and set, and independently checked local closures
use authenticated dependency summaries. Reused body proofs do not skip this
transitive check. Checked-meaning and instance identities retain the bound while
erasing its diagnostic location.

### Function specifications

Generic templates lower these same clauses independently for each demanded
concrete function, including methods after impl, trait and method substitution.
The receiver is an ordinary signature slot; it grants no additional observation.
No template-level or new predicate IR node is admitted. Trait declarations
select inherited graphs by resolved declaration and parameter position. An
explicit implementation restatement must exactly match its declared graph;
concrete bodies preserve the declaration coordinates.

A function carries ordered `requires` and `ensures` lists. Each clause has its
own source file/line/column and a finite scalar node vector. Text IR records one
clause per directive; node positions start at zero:

```text
requires @0/2:1 param:0 int:0 binary:>=:0:1
ensures @0/3:1 result param:0 binary:>:0:1
```

Nodes are `bool:true`, `bool:false`, `int:SIGNED_I64`, `usize:UNSIGNED_64`,
`param:INDEX`, `param_len:INDEX`, `param_owned_len:INDEX`, `result`,
`result_len`, `result_owned_len`, `not:NODE`, or `binary:OP:LEFT:RIGHT`.
The owned-length operations are semantically distinct from view-length reads,
even where one native word happens to contain both counts. Unsigned literals encode the complete fixed 64-bit range.
Every referenced node strictly precedes its user. Parameter indices address the
signature and denote entry snapshots, never body-local values. Both result forms
are legal only in ensures. Scalar reads admit bool and signed/unsigned 64-bit
integers. Length reads require `Ref { mutable: false, inner }`, where inner is
`Slice { mutable: false, .. }` or `Str`; neither matching layout nor a type name
proves this shape. Capture descriptor counts once, without retaining view pointers
or reading elements. Slice counts are elements and string counts are bytes.
Return lengths are captured before result transfer.

Owned-container length is a separately checked, total observation. Only a
concrete `Vec<T>` owner, canonical `String` owner, or an **exclusive**
`&mut Vec<T>` / `&mut String` parameter is admitted; only owned `Vec<T>` or
`String` results are admitted. A shared `&Vec<T>` / `&String`, an unowned
view, nested reference, other nominal with the same layout, or a projected
field is not an owned-container observation. An exclusive parameter must carry
an ordinary valid, live loan; existing loan checking independently refuses
aliasing. The concrete vector type has the checked `Vec { inner }` IR kind.
The canonical String has the exact nominal name `$std::string::String`, one
non-Copy `bytes` field, and that field must be a `Vec<u8>` IR kind. The name
alone or the apparent 24-byte layout never grants read authority. Both IR
checker and raw interpreter validate that complete descriptor independently.
This bound is an IR representation contract, not a call to a potentially
user-defined `len` method. Counts are vector element counts (including ZST) or
String byte counts; no element bytes are inspected.

Parameter observations snapshot the count **once at entry**, before any body
mutation, including through an exclusive receiver. `old(v.len())` in an
`ensures` clause denotes exactly this owned-parameter snapshot and lowers to
`param_owned_len`; it is not a second read at return. Bare `v.len()` already
has entry-snapshot semantics as other parameter observations do. `old` is
refused in preconditions, on results, on non-owned parameters, and on any
other expression; it has no general arbitrary-expression semantics.
`result.len()` reads the owned result count at a normal return, before
transfer/drop. No postcondition follows a body trap. Neither a precondition
nor checked abstract definition may assume a predicate is true.

Each arithmetic node admits a single non-chaining unsigned-word delta:
`usize + usize` or `usize - usize` (including view/owned length words).
Distinct deltas may be compared in the same predicate.
Its value is the **exact mathematical** sum or difference, represented by two
64-bit limbs as a signed widened count: a signed high limb (-1, 0, or +1)
and unsigned low limb. This makes addition above `u64::MAX` and subtraction
below zero ordinary predicate values, not wrapping, saturation, language traps
or an invalid/unknown truth value. A widened value can be compared with another
widened value or a plain `usize` using exact signed-128 ordering/equality; it
cannot be used in another arithmetic operation or coerced into a source
`usize` or `i64`. Each arithmetic input must be a plain `usize`, so the
fixed-width widened representation is sufficient for every admitted graph.
A nonnegative unsuffixed decimal literal representable as `i64` is
contextually treated as `usize` only when it directly participates in `+` or `-` with a `usize` operand.
Signed arithmetic, multiplication, division, nested arithmetic, casts and
other source operators remain outside this fragment. Regular source and
checked-IR integer operations retain their existing overflow policy.

The independent structural checker validates source coordinates, every node,
input/result kinds (including the distinct widened count kind), exact view shapes,
operator membership and a final bool, even in unused functions and bodyless imported headers. Equality requires matching
scalar kinds or a `usize`/widened mix; ordering requires matching i64 operands
or compatible unsigned/widened counts, with signed-high/unsigned-low ordering. Only `! && || == != < <= > >=`
and the strictly typed `usize + usize` /
`usize - usize` operations are admitted; parsing an ordinary BinaryOp alone
grants no fragment membership. Unsigned/widened mixed comparisons are admitted,
while signed/widened mixing and chained arithmetic are independently refused.

Finite acyclic evaluation gives a predicate-local proof of termination, no host
effects, no guest allocation and no language traps. Clause failure is a separate
boundary guard, enforced by each engine at entry or normal return with R0009 or
R0010. The engines enforce every clause, including those the checker can
prove for a particular body or call as described below. Metadata cannot be
bypassed by omitting ordinary assertion instructions. Unit signatures compare
predicate structure, and authenticated restoration rechecks graph membership.

The read-only constant-return proof is narrower than runtime evaluation:
for a checked concrete body with the canonical `usize` result type, every
syntactic return (including unreachable returns) must name a nonparameter,
immutable `usize` local with exactly one static `int` producer, carrying a
nonnegative signed-64 literal. Any other destination writer, assignment to
that local or address-taking of it disqualifies it. Drops/consumption cannot
create a value; checked initialization guarantees a reached return has a
live operand. Repeated execution of the single literal producer gives the
same value. The minimum of those literals proves an existing exact three-node
`result >= usize:N` graph when it is at least N. The maximum proves
`result <= usize:N` when it is at most N. No returns,
imported/bodyless headers, negative literal encodings, copies, arithmetic,
calls, parameter-dependent operands, mutable or borrowed locals, or
unrecognized graph shapes supply evidence. This deliberately incomplete
analysis scans the full body without path pruning or assuming a precondition.
There is no producer proof directive, serialized proof, trait-wide promise,
or guard elision; a graph unsupported by body evidence is still only a
runtime guard. The authenticated query projects the derived proof for the
selected concrete implementation instance.

A reachable direct checked call can additionally discharge one existing
three-node `argP >= usize:N` or `argP <= usize:N` requires clause at its own instruction ordinal.
The parameter and actual slot must be canonical `usize` (`ir::U64`). Literal
and proved-result evidence use the same full-body producer analysis: an
immutable nonparameter slot with exactly one writer, no Assign or address-taking,
and a producer ordinal before the call. A nonnegative literal must satisfy the
required bound. Alternatively the producer is a direct Call whose concrete
target has an existing ensures bound in the same direction, independently
proved above and at least as strong as the required bound. Only a normal
returned value can initialize that destination.

Guard-refinement evidence is derived independently from checked structured
control flow. Its eligible origins are immutable scalar parameters with no body
writer and immutable scalar locals with at most one supported syntactic
initialization, with no address-taking. Nonmoving whole-local reads preserve
scalar identity through temporaries; a whole-local assignment is a fresh value,
not an alias. Initialization, consumption, moving reads, drops (including
conditional drops) and writes discard affected evidence, including aliases and
comparison witnesses of a dead origin. Unsupported writers do not identify an
eligible value. The condition of an If must carry a comparison witness from
canonical unsigned operands, one origin and one nonnegative literal K. Only
true `x >= K`, false `x < K`, true `K <= x`, and false `K > x` establish
`x >= K`. A path takes the maximum of its bounds; a merge retains only agreed
identities and the minimum bound across all reachable predecessors (absent
means zero). Return and Trap have no normal successor. Every loop entry,
backedge and exiting transfer resets scalar evidence; a guard may justify a
call within the same iteration, not across iterations or after exit. Dead calls
receive no proof. The pass is skipped without a candidate direct-call clause
and uses sparse facts rather than an instruction-by-local state matrix.

The query distinguishes `constant-argument-lower-bound`,
`constant-argument-upper-bound`, `proved-result-lower-bound`,
`proved-result-upper-bound`, and `guard-refined-lower-bound`. All retain
`enforcement=runtime`. Caller requires declarations are not assumptions. Signed
or negative encoded constants, casts, narrowing, arithmetic (including wrapping
and saturating forms), strict-bound increment transforms, projections, dereferences,
aggregates, arbitrary call results, indirect and dyn calls, and imported proof
assertions do not supply guard evidence. No proof is serialized. This proves only
that argument predicate when the particular call is reached; it does not remove
either runtime guard, prove other clauses, or establish termination. Runtime
check elision needs a separately hardened admission authority.

The optional signed result query accepts checked unary `i64 -> i64` bodies.
It follows acyclic structured branches, whole-local scalar copies,
assignments, drops and signed comparisons between the entry input and a
literal. It resolves each incoming value using that edge's input interval
before joining unequal numeric facts, including assignments to the same
result slot. A missing fact at any reachable return prevents evidence. The
interval and original return PCs are derived properties of a checked body
and add no serialized IR or admission rule.

A separate guard-refinement analysis proves a lower bound on the length of
one live immutable slice descriptor. It accepts only an immutable local of
shared reference to an immutable slice, with no descriptor storage address
taken, and either a parameter or one supported descriptor initialization
(shared slice borrow, exact shared reborrow, whole-local copy/transfer).
Unsupported producers, mutable storage, repeated writers, changed extents,
and their dependent descriptor producers are excluded. A copy/transfer into
a new local does not inherit the old descriptor's bound.

Only independently admitted `VecLen` of an exact shared dereference borrow
or whole-local copy of that descriptor establishes an observed length.
The observation and the unsigned literals can pass through nonmoving whole
scalar copies and assignments; comparison witnesses can pass through boolean
copies. True `len >= K`, false `len < K`, true `K <= len`, and false
`K > len` establish a minimum K. No arithmetic, signed or negative-encoded
unsigned literal, dynamic index, strict-bound increment, or arbitrary
call result supplies length evidence. The index must be a nonnegative
encoded canonical `usize` literal, possibly copied, and the admitted
nonmoving Read or shared Borrow place must be exactly descriptor, deref,
index. The proof tests `k < minimum` directly, never increments k or K.
An empty minimum or maximum unsigned index cannot yield a proof.

Moving/consuming/dropping a descriptor (including conditional drop),
reassigning it, taking an exclusive loan, and forming a subview discard
affected evidence; loans to descriptor storage disqualify its origin even
when created earlier. Checked ownership and loan admission establish the
remaining shared descriptor's validity. Mutable vectors, subviews, projected
descriptors, pointer/length pairs and nested index projections are not
assumed to preserve length. At reachable merges retain agreed origins and
the minimum of all incoming bounds (absent is zero). Loop entry, backedge
and exiting transfer reset evidence; dead instructions receive no proof.
The pass is demand-driven and uses sparse forward facts.

The contracts query identifies each such proof by instruction ordinal,
descriptor slot, projection ordinal, literal index and minimum with
`scope=checked-index-site rule=guard-refined-slice-index-bound enforcement=runtime`.
This is an independently re-derived checked-IR proposition, not serialized
authority or a proof about a different descriptor, future execution, or
unchecked producer. Native and interpreter bounds checks remain unchanged.
Any future elision requires Track E admission-authority hardening.

Each dyn slot carries ordered `slot-requires` and `slot-ensures` directives
with canonical identity coordinates `@0/1:1`. These are not runtime trap sites.
The independently checked descriptor graph cannot observe the erased receiver.
Every witness, even unused and owning, must have exactly those predicate graphs
on its selected concrete function. The body retains its authored trap sites.
Authenticated type interfaces and checked graph identity include slot predicates.

Binary function/program formats are `VVAIRF04` / `VVAIRB10`. Predicate nodes,
clause order and coordinates are losslessly encoded. Semantic comparisons erase
coordinates but retain graph structure; they do not prove logical equivalence
between different graphs. Checked source edits can require identical ordered
graphs over matching function instances. Graph reads retain their positional
parameter and result types when proving equality. Query rendering names nodes
once, so shared DAGs have linear output rather than recursively expanded expressions.

A `test` function takes no parameters and returns unit. Control cannot fall
through endfn. Slice, str, function and dyn cannot be direct local/result types.
There are no source overloads, trait lookup or inference in checked IR; indirect calls use only sealed callable or interface descriptors.

A place is `LOCAL` followed by zero or more projections:

| Projection | Meaning |
| --- | --- |
| `deref` | Referent of a reference or owned box, or the payload of the refcell a guard holds. |
| `field INDEX` | Struct field or statically bounded fixed-array slot. |
| `variant TAG FIELD` | Enum payload field, requiring a checked active-tag fact. |
| `index LOCAL` | Sequence element at the initialized index local. |

Projection types, mutability and index types are checked. A fixed-array
`field K` requires K < the declared length and selects the element type.
Unlike `index LOCAL`, its identity cannot change when a local is reassigned.
Dynamic indexing retains a runtime bounds check and remains a borrowed access;
moving or dropping through it or a reference rejects. Use replacement for a
borrowed element, or a fixed owned slot for partial array consumption.

### Fixed array slot ownership

Fixed slots use the same initialization state as struct fields. Moving or
strictly dropping a slot makes that path absent; a second extraction, read or
strict drop rejects with E_MOVE. Distinct literal slots are disjoint. A dynamic
index conservatively overlaps every slot, including when it is used to write
through an element's Box. Replacement or partial cleanup may address an exact
absent slot or its known ancestor; it cannot project through an absent or
inexactly aliased owner. Exact-slot assignment restores its initialized state.
Custom-Drop ancestors still forbid partial movement.

A whole-array read, transfer, borrow or call requires all slots initialized.
Structural `drop`/`drop-if` of the original owner destroys only remaining
initialized slots, in declaration order. Branch joins retain possible and
definite absence separately; loop backedges require compatible slot state.
An early exit must explicitly retire the remainder. Returning with its live
owner shell rejects with E_IR, even when an untrusted producer omits cleanup.

No new IR operation, wire variant, array layout or transported presence mask is
introduced. Native flags live in the current frame; the interpreter independently
stores each element in a presence-tracked cell. Both are driven by checked
places, not a producer-supplied claim that a suffix was consumed. The checker
independently validates type, bounds, moves, aliases and complete exit cleanup.
See [qualification and future call contracts](../tests/affine-arrays/README.md).

## Operations

DST, SRC, LEFT, RIGHT and operands in argument lists are local indices.
PLACE follows the grammar above. Constructors, calculations, assignments,
calls and intrinsics consume operand locals even when their types are Copy;
use `read ... copy` to retain a value. Destinations must be uninitialized.

| Text after the source location | Effect |
| --- | --- |
| `unit DST` | Initialize unit. |
| `int DST VALUE` | Initialize an integer, bool (0/1), or valid Unicode scalar. VALUE remains a signed 64-bit bit pattern; a 128-bit destination sign-extends it for both signednesses. |
| `float DST BITS` | Initialize f32 or f64 from an unsigned bit pattern. All bits must fit the destination width. NaN literals are `0x7fc00000` for f32 and `0x7ff8000000000000` for f64. |
| `text DST HEX_BYTES` | Immutable module-lifetime str or exact-length u8-array reference; str bytes must be UTF-8. |
| `read DST copy\|move PLACE` | Copy a Copy value or transfer ownership from PLACE. |
| `borrow DST shared\|mut PLACE` | Create a checked reference and its loan. |
| `slice-borrow DST shared\|mut PLACE` | Borrow array/vector storage as a slice. |
| `view-range DST shared\|mut exclusive\|inclusive START END PLACE` | Consume usize bounds and borrow a range; preserve source/parent loans. |
| `array DST ELEMENT ...` | Build an array of exactly the declared length. |
| `struct DST FIELD ...` | Build fields in declaration order. |
| `variant DST TAG FIELD ...` | Build the selected alternative and establish its tag. |
| `assign SRC PLACE` | Transfer SRC into writable storage. An existing owner needs explicit destruction first. |
| `drop PLACE` | Destroy initialized storage; structural cleanup skips moved children. |
| `drop-if PLACE` | Destroy only if this exact owned storage is initialized; projected ancestors must exist. |
| `unary DST OP SRC` | Typed scalar negation or complement. |
| `binary DST OP LEFT RIGHT` | Typed scalar arithmetic, bit operations, comparison or wrapping arithmetic. |
| `call DST FUNCTION ARG ...` | Direct call with exact parameter/result types. |
| `bind DST FUNCTION ENV` | Consume a thin shared environment reference into a shared function reference. The checked target takes that exact environment type followed by the function signature parameters. |
| `invoke DST CALLEE ARG ...` | Consume a shared function descriptor and exact explicit arguments; invoke its checked target with the borrowed environment as its first argument. |
| `dyn-bind DST WITNESS SOURCE` | Consume a thin reference or concrete Box into the corresponding interface reference or Box. Preserve the loan and mode for references and transfer the allocation for Box. |
| `dyn-call DST CALLEE SLOT ARG ...` | Consume the descriptor and explicit arguments; call the checked slot with its payload as implicit receiver and map every returned loan through the slot contract. |
| `tag DST SRC` | Read an enum discriminant without consuming the enum. |
| `tag-test DST SRC TAG` | Produce a boolean tag witness for a local enum. |
| `tag-test-place DST TAG PLACE` | Produce a witness for a projected enum place. |
| `intrinsic DST NAME ARG ...` | Apply one of the checked signatures below. |
| `if CONDITION`, `else`, `end` | Structured boolean branch. |
| `loop`, `end` | Structured repetition. |
| `break`, `continue` | Transfer to the nearest loop's exit or backedge. |
| `break-to DEPTH`, `continue-to DEPTH` | Select an enclosing loop; zero is nearest, and only loops count. |
| `return SRC` | Transfer the result after checking remaining owners and loans. |
| `trap MESSAGE` | Terminate with a located trap; there is no unwinding. Codes from R0016 use the zero-based lexical order of distinct message strings, so duplicating/reordering instructions preserves them. |

Unary `-` supports signed integers and both float types. Unary `!` supports integers and bool.
Integer binary operations are `+ - * / % & | ^ << >>`, comparisons, and
`wrapping_add wrapping_sub wrapping_mul`. Both float types support `+ - * /`
and IEEE comparisons. Binary32 also supports `%` with a quotient truncated
toward zero. Char supports comparisons. Bool supports equality and logical/bit
operators. Comparisons produce bool. Floating-point negation flips the sign
bit, and binary arithmetic rounds to the declared precision with ties to even
and canonicalizes NaNs. Bit conversions preserve every bit.

For a 128-bit destination, `int DST -1` therefore produces all 128 one bits,
including for an unsigned destination. Other full-width constants compose two
`u64` halves with existing casts, a shift by 64 and bitwise OR; no new literal
instruction or widened textual operand is introduced.

Ordinary integer arithmetic and shifts are checked for every width, independently
of source debug configuration. Overflow, signed minimum negation, signed minimum
divided or reduced by -1, and a negative or excessive shift count trap `R0001`.
A zero divisor traps `R0002`. A 128-bit shift checks the entire count, including
its high half, against 128. Signed right shift extends the sign bit; unsigned
right shift inserts zeroes. Wrapping operations compute modulo the declared
width. Source release-mode choices must already appear as wrapping operations
or an explicitly masked shift count in the admitted IR.
Source scalar layout queries produce ordinary `int` instructions with a
`usize` destination.

Integer casts sign-extend signed inputs and zero-extend unsigned inputs when
widening, and truncate when narrowing; equal-width signedness changes preserve
the bits. Both 128-bit types accept casts from integers, bool, char and floats,
and cast to integers or floats. Integer-to-float and binary64-to-binary32 casts
round once to nearest, ties to even. A finite binary32 value widens exactly.
Between float widths, NaN casts keep the sign and high payload bits and quiet
signaling NaNs. Float-to-integer conversion truncates toward zero, saturates
outside the destination range and maps NaN to zero. The independent interpreter
validates these type and value rules.

The intrinsic signatures are checked in `src/check/kernel.vva` and `src/check/kernel/io.vva`:

| Intrinsics | Contract |
| --- | --- |
| `array_repeat` | Copy one element into a declared array of length at least two. |
| `vec_new vec_len vec_push vec_pop` | Typed array/slice/vector length and vector ownership operations; mutation requires an exclusive vector reference. |
| `disjoint_mut` | Consume `(&mut [T], usize, usize)` and return a non-Copy two-field struct containing the same `&mut T` type in each field; T must be sized. Both indices must differ and be in bounds, otherwise R0003. The checker mints owner-bound sibling loans; no serialized partition identity is accepted. |
| `box_new` | Consume one value into Box of that exact type. |
| `arena_incarnation` | `() -> u64` (unsigned 64-bit scalar): mint the next nonzero execution-local incarnation. One counter shared by all functions and linked units, initially zero; exhaustion traps R0001 before returning or wrapping. No host operation or grant. |
| `cell_new cell_into_inner` | Consume a payload into `cell` or `refcell` storage of that exact type, with an unused borrow word; or consume the owned storage and return its payload. |
| `cell_get cell_replace` | `(&cell T) -> T` copies a Copy payload; `(&cell T, T) -> T` exchanges it. Both take a shared reference. |
| `refcell_try_borrow refcell_try_borrow_mut` | `(&refcell T) -> Option<guard>`: a non-Copy enum `None`, `Some(guard)` whose guard has the matching exclusivity and exactly the argument's reference type. |
| `replace` | Exchange through an exclusive reference and return the old owned value. |
| `clone` | Copy a Copy referent; general source Clone dispatch is an ordinary call. |
| `str_len str_as_bytes str_from_utf8` | Byte length, immutable byte view, or UTF-8 validation preserving the source lifetime. |
| `char_from_u32` | Return None or Some(valid Unicode scalar). |
| `cast` | Checked scalar type combinations, including both 128-bit integers; references and capabilities cannot be cast. |
| `f32_from_bits f32_to_bits`, `f64_from_bits f64_to_bits` | Bit-preserving conversion between floats and unsigned integers of the same width, including NaN payloads. |
| `assert` | Consume bool, returning unit or trapping. |
| `world_stdout world_stdin world_stderr world_process world_clock world_entropy` | Derive the named capability through an exclusive World reference; world_entropy returns owned entropy directly. |
| `entropy_fill` | `(&mut entropy, &mut [u8]) -> Result<(), i64>`: fill the entire slice from the kernel random source. |
| `world_arg_count world_arg_len world_arg_copy` | Read/copy byte arguments, excluding argv0, through an exclusive World or Arguments reference. Empty and non-UTF-8 arguments are preserved. |
| `environment_len` | `(&mut environment) -> i64`: length of the granted variable's value, or -1 when absent. Empty values have length zero. |
| `environment_copy` | `(&mut environment, &mut [u8]) -> usize`: copy at most the destination length from that same value; return bytes copied, zero when absent. No supplied lookup name or enumeration. |
| `world_exit_status` | Set the requested u8 process status through an exclusive World or ExitStatus reference; execution and normal cleanup continue, and the last value wins. |
| `world_directory directory_open directory_open_directory` | Acquire a root Directory from World, or a File/Directory beneath an existing Directory. |
| `world_open_executable` | `(&mut world, &[u8]) -> Result<file,i64>` opens a NUL-terminated path read-only and close-on-exec by ordinary host resolution, exactly as `world_directory` selects a root, so host links such as /bin -> usr/bin and sh -> dash resolve. It grants no Directory and no descendant path authority. The File is ordinary: opened O_RDONLY with no execute-permission check, which `process_spawn` leaves to the kernel. |
| `read_directory_open read_directory_open_directory` | `(&mut read_directory, &[u8] path) -> Result<read_file/read_directory, i64>`: exact read-only kinds; only regular files enter ReadFile. No writable File/Directory result substitution is admitted. |
| `file_seek` | `(&mut file, i64 offset, u8 origin) -> Result<usize,i64>`: origins 0/1/2 are SET/CUR/END; others fail EINVAL. O_APPEND controls writes independently of the seek offset. |
| `file_modified_nanoseconds` | `(&mut file/read_file) -> Result<usize,i64>`: fstat of that held regular inode; Unix mtime nanoseconds, EINVAL for nonregular, EOVERFLOW for pre-epoch or unrepresentable time. |
| `foreign_run` | `(&mut foreign_command, &mut read_directory, &mut null_device, &[u8] argv, usize duration_ns) -> Result<read_file,i64>`: exact typed loans, immutable initial image, fixed kernel profile below, synchronous deadline plus kill/reap. |
| `foreign_image` | `(&mut foreign_command) -> Result<read_file,i64>`: fresh read view of immutable transformed initial ELF; checked code can hash these exact bytes. |
| `foreign_start` | `(&mut foreign_command, &mut read_directory, &mut null_device, &[u8], usize duration_ns) -> Result<foreign_session,i64>`: attached confined session; explicit argv encoding and retained read-only root. |
| `foreign_exchange foreign_finish` | `(&mut foreign_session, &[u8], &mut [u8], usize duration_ns) -> i64` exchanges exact framed bytes transactionally; `(&mut foreign_session, usize duration_ns) -> i64` sends input EOF and returns cached raw wait status. Negative results are errno; [full lifecycle](programs-foreign-session-contract.md). |
| `world_file` | `(&mut world, u8 selector) -> Result<file,i64>`: 0 anonymous file, 1/2/3 owned stdin/stdout/stderr, 4 running executable; closed standard streams produce closed Files. The narrow one-operand form `(&mut temporary_files) -> Result<file,i64>` can only create an anonymous read/write file using existing selector 0. A selector-bearing narrow form, missing World selector, shared receiver or different authority type is invalid IR. |
| `world_pipe` | `(&mut world) -> Result<(file,file),i64>` returns two distinct blocking, close-on-exec owners in read, write order. The runtime releases any partially acquired owner on failure. |
| `world_listen` | `(&mut world, &[u8]) -> Result<listener, i64>`: bind and listen on an exact IPv4 socket address. |
| `world_unix_listen` | `(&mut world, &[u8]) -> Result<listener,i64>` binds and listens on a pathname beginning with `/`, at most 107 bytes followed by exactly one NUL. The listener is nonblocking and close-on-exec. |
| `listener_accept listener_accept_nodelay` | `(&mut listener) -> Result<file, i64>` accepts a blocking, close-on-exec stream. The second requires TCP before accepting and disables Nagle before returning, closing the new stream on configuration failure. |
| `world_connector` | `(&mut world, &[u8]) -> Result<connector, i64>`: authorize one exact numeric IPv4 TCP destination. |
| `world_tcp_port` | `(&mut world, u16 port) -> Result<tcp_port,i64>`: nonzero outbound IPv4 TCP port authority, errno 22 for zero. No socket is opened. |
| `tcp_port_connector` | `(&mut tcp_port, &[u8] host) -> Result<connector,i64>`: exactly four IPv4 octets, with the owned authority supplying the immutable port. Other lengths return 22; caller bytes cannot carry a different port. |
| `connector_connect` | `(&mut connector) -> Result<file, i64>`: connect only to its authorized destination. |
| `connector_connect_deadline` | `(&mut connector, usize deadline) -> Result<file, i64>`: same destination, absolute monotonic nanoseconds; nonblocking connect, readiness and SO_ERROR, returning a blocking owned File or the fresh positive errno. Expiry returns 110 and every unsuccessful attempt closes its private socket. |
| `world_unix_connect directory_unix_connect` | `(&mut world/directory, &[u8] path) -> Result<file,i64>`: exactly one trailing NUL; absolute World path or confined Directory descendant. Returns a nonblocking close-on-exec stream. |
| `file_send_message` | `(&mut file, &[u8], Vec<file>, usize deadline) -> Result<usize,i64>`: consume all input owners on every result; raw bytes and SCM_RIGHTS, without framing. |
| `file_receive_message` | `(&mut file, &mut [u8], usize descriptor_limit, usize deadline) -> Result<(usize,Vec<file>),i64>`: affine success aggregate and File vector; transactional byte output and close-on-truncation ownership. |
| `listener_address` | `(&mut listener, &mut [u8]) -> i64` writes its exact sixteen-byte IPv4 local address and returns zero or negative errno. Invalid sizes and non-IPv4 listeners return -22 without writing the buffer. |
| `world_readiness` | `(&mut world) -> Result<readiness, i64>`: own a kernel readiness set. |
| `world_stop` | `(&mut world) -> Result<stop, i64>`: claim SIGTERM and own a nonblocking signal descriptor. |
| `stop_requested` | `(&mut stop) -> Result<bool, i64>`: consume a pending SIGTERM or return false; true remains sticky for this Stop. |
| `stop_target` | `(&mut stop) -> Result<u32, i64>`: identify the execution's explicit SIGTERM endpoint. |
| `file_set_nonblocking listener_set_nonblocking` | Exclusive handle and bool; set O_NONBLOCK on its open file description, returning Result<(), i64>. |
| `readiness_watch_file` | `(&mut readiness, &mut file, usize token, u8 interest) -> Result<(), i64>`: add or update a watch; interest is 0..3. |
| `readiness_watch_listener` | `(&mut readiness, &mut listener, usize token) -> Result<(), i64>`: add or update an acceptance watch. |
| `readiness_watch_stop` | `(&mut readiness, &mut stop, usize token) -> Result<(), i64>`: add or update a watch for unread SIGTERM. |
| `readiness_unwatch_file readiness_unwatch_listener readiness_unwatch_stop` | Exclusive readiness and corresponding exclusive handle; remove its watch, returning Result<(), i64>. |
| `readiness_wait` | `(&mut readiness, &mut clock, usize deadline) -> Result<Vec<(usize,u8)>, i64>`: owned token/event tuples by an absolute monotonic nanosecond deadline. |
| `directory_create_new directory_open_append directory_create_private` | `(&mut directory, &[u8] path) -> Result<file, i64>`: constrained exclusive create, create/append, or exclusive private create. The path has exactly one trailing NUL. |
| `directory_sync file_sync` | Exclusive Directory or File respectively; fsync its storage, returning Result<(), i64>. |
| `file_truncate` | `(&mut file, usize length) -> Result<(), i64>`: set the file length without changing its offset. |
| `file_lock_exclusive` | `(&mut file) -> Result<(), i64>`: nonblocking advisory exclusive flock, held until the last duplicate closes. |
| `file_lock_wait` | `(&mut file) -> Result<(), i64>`: blocking advisory exclusive flock, retrying EINTR; held until the last duplicate closes. |
| `file_set_private` | `(&mut file) -> Result<(), i64>`: fchmod to exactly 0600. |
| `file_duplicate` | Duplicate an exclusively borrowed File, sharing its offset and preserving closed state. Return Result<File, i64>. |
| `file_readonly` | Reopen an exclusively borrowed File read-only with a fresh offset at zero, preserving closed state. Return Result<File, i64>, with ESPIPE (29) for a pipe or FIFO. No path authority is granted. |
| `file_seal` | `(&mut file) -> i64`: F_ADD_SEALS with SEAL/SHRINK/GROW/WRITE, zero or negative errno; never accepts ReadFile or manufactures image authority. |
| `file_rewind file_executable directory_rewind` | Seek to byte zero or make a File executable; return zero or negative errno. |
| `directory_read` | Exclusively borrow Directory/ReadDirectory and read Linux directory records into mutable bytes; return count or negative errno. |
| `directory_create directory_remove directory_rename` | Mutate NUL-terminated basenames through exclusive Directory references. Reject slash, empty name, dot and dot-dot. Return zero or negative errno. |
| `directory_rename_new` | `(&mut directory, &[u8] old, &[u8] new) -> i64`: same held parent, validated NUL-terminated basenames, atomic absent-only rename. An occupied destination is never replaced; unsupported syscall/filesystem errors have no fallback. |
| `directory_open_regular` | `(&mut directory, &[u8] name) -> Result<file,i64>`: one validated basename; retain its inode without following a final symlink, require a regular file, then reopen that inode read-only. |
| `directory_identity` | `(&mut directory, &mut [u8]) -> i64`: require exactly 16 output bytes; write little-endian device/inode from the held directory. Invalid length, non-directory or any metadata error leaves every output byte unchanged. |
| `clock_read` | Clock plus mutable bytes of length at least 16. Write little-endian i64 seconds/nanoseconds from CLOCK_MONOTONIC; return zero or negative errno. |
| `clock_unix_seconds` | `(&mut clock) -> Result<i64, i64>`: signed CLOCK_REALTIME seconds since Unix epoch; negative successful timestamps remain distinct from positive errno. |
| `clock_unix_nanoseconds` | `(&mut clock) -> Result<usize, i64>`: CLOCK_REALTIME nanoseconds since Unix epoch, which may jump; negative or unrepresentable timestamps return EOVERFLOW (75). |
| `process_spawn` | Exclusive Process, shared executable File, NUL-separated argv, and four shared Files for stdin/stdout/stderr/fd3. Execute with empty environment; return Result<Child, i64>. |
| `child_wait child_terminate` | Exclusive Child. Wait takes a nonblocking bool and returns zero while running, Linux wait status plus one when reaped, or negative errno. Terminate requests SIGKILL; drop terminates and reaps a live direct child. |
| `child_request_stop` | `(&mut child) -> Result<(), i64>`: send SIGTERM only to the owned child without waiting; a reaped child returns ECHILD. |
| `stdin_read file_read file_write` | Use an exclusive authority reference and a byte slice; return i64 count or negative errno. FileRead accepts File/ReadFile; FileWrite requires File. |
| `stdout_write stderr_write` | Write an immutable byte slice through the corresponding exclusive authority reference. |

Listener and Connector addresses contain exactly 16 bytes: bytes 0..2 hold AF_INET (2) as a
little-endian u16, bytes 2..4 hold the port as a big-endian u16, bytes 4..8 hold
the IPv4 octets, and the remaining bytes are padding. A zero port requests a
kernel-selected listener port. Construction rejects another length or family with errno
22. Connector additionally requires zero padding and snapshots the destination. Address queries require an exact 16-byte writable slice and reject another
length without writing it. No DNS lookup or outbound connection is implicit.

Listener is non-Copy and non-Data. Structural destruction closes its owned
handle; accepted Files follow ordinary File read/write/drop rules. Connector is
non-Copy and non-Data, but owns only an immutable endpoint: constructing or dropping
it acquires or releases no socket. Each connect returns a separate owned stream.
Capability acquisition results require a non-Copy enum with two alternatives: one success
field of the declared capability type, then one i64 errno field. Native capability
values occupy eight bytes except Stop, whose descriptor and sticky observation
occupy sixteen bytes. Owned descriptors are close-on-exec and promoted above
standard streams before exposure, preserving any originally closed stdio.
Interrupted operations retry; closing consumes the descriptor without retry.
The kernel determines backlog and resource limits.

Readiness is affine and non-Data. It owns only the wait set; dropping it does not
close watched handles. Registration borrows are temporary and retain no language
views. Tokens are caller data, never descriptors or authority. Interest bits are
1 readable and 2 writable; zero watches full close/error only. Other bits fail
EINVAL. Re-registering the same descriptor updates its token and interests.
Event bits are 1 readable, 2 writable, 4 closed and 8 error. Read interest also
reports peer write-half closure; write-only interest does not repeatedly report
that half-close while a response remains backpressured. Readable data may accompany
closure and must be drained before treating the stream as empty.
A nonblocking operation returns errno 11 when it would block; readiness is a hint,
so another operation must still handle that result. Aliases share O_NONBLOCK.
The kernel removes registrations on final open-file-description closure; when
aliases remain, explicitly unwatch before closing the registered descriptor.
Each wait returns at most 64 events, with no bound on registered handles. A past
deadline polls once without blocking. EINTR recomputes the remaining absolute
time. An empty result means the deadline elapsed without a ready event.

Every descendant path beneath an acquired Directory/ReadDirectory resolves with openat2
RESOLVE_BENEATH|RESOLVE_NO_SYMLINKS|RESOLVE_NO_MAGICLINKS: a symlink at any component
refuses with ELOOP (40), even when its target stays beneath the root, so no host follows
a link during lookup. Only openat2 ENOSYS selects the openat fallback, which also follows
no link and is otherwise stricter: openat2 admits an in-root `..` and empty components
(sub/../file, sub//file, a trailing separator) that the fallback refuses. It acquires every component
with O_NOFOLLOW, keeps each directory inode owned while opening its child, and
rejects absolute paths, parent/empty components and every symlink, including an
O_PATH final symlink; an intermediate link may report ENOTDIR (20) there instead of ELOOP. A `.` component is admitted by both routes. Unix socket lookup opens the leaf O_PATH|O_NOFOLLOW, which Linux lets return a final link even under RESOLVE_NO_SYMLINKS, so `directory_unix_connect` refuses a link identity with ELOOP itself and any other non-socket with ENOTSOCK (88) on both routes. Native execution copies the actual validated path length;
the independent broker splits/restores its private request payload. Both return
host allocation/open errors without a guessed path or component limit.
The two routes differ in what they prove. openat2 is one kernel-scoped lookup beneath
the held descriptor. The fallback authorizes each step from the directory descriptor it
already acquired: it shows descent through those held inodes, not continuous
reachability from the original root while another process renames directories across
its boundary, and neither route removes mount or hard-link aliases. Unlink and rename
act on a basename entry in a resolved parent and never follow that entry.
ReadDirectory and ReadFile are distinct affine, non-Data kinds. Reading and
directory enumeration accept their exact kinds; mutating, lock, executable,
duplicate and writable conversion operations do not. Read opens acquire O_PATH,
check regular-file mode on that inode, and only then reopen the same inode for
reading, so a named FIFO/device is never data-opened. mtime and contents refer to
that same acquired inode even after atomic replacement.

Absent-only rename uses Linux x86-64 renameat2 with RENAME_NOREPLACE in the
same acquired directory. Both names reject slash, empty name, dot, dot-dot,
interior NUL and a missing trailing NUL. It has no check-then-replacing-rename
path. Directory regular-open uses O_PATH|O_NOFOLLOW before fstat and data
access; symlinks, directories, FIFOs and devices refuse without a data open.
The retained identity descriptor stays alive through the read-only reopen.

Directory identity observes st_dev and st_ino from fstat of the same held
descriptor, requires S_IFDIR, and copies only those two u64 values after
successful validation. Kernel metadata is read into private scratch, never
directly into the caller's 16-byte result. The ordinary library helper
`std::io::directory_identity` returns `Result<[u8;16],i64>` and needs an
exclusive Directory borrow. These values describe a held kernel directory;
they may be recycled after release and do not enter semantic/image identities.

Storage creation preserves the Directory's acquired identity and constrains paths
with openat2 RESOLVE_BENEATH|RESOLVE_NO_SYMLINKS|RESOLVE_NO_MAGICLINKS.
create_new and create_private use O_CREAT|O_EXCL|O_RDWR; open_append uses
O_CREAT|O_APPEND|O_RDWR|O_NOFOLLOW, never truncates, starts at offset zero, and places each
write at the current end. A final symlink returns ELOOP (40), even if its target
would remain beneath the granted directory. Ordinary creation requests mode 0666; private creation
requests mode 0600 atomically, both subject to umask. Existing paths cause an
exclusive create to fail. set_private sets exactly 0600 regardless of umask,
restricting future opens but never revoking already-open descriptors. File sync
and directory sync are separate durability effects; directory sync opens a
readable descriptor for the acquired directory and may fail if that access is
unavailable. Advisory locks do not exclude noncooperating writers. Closed File
sentinels return EBADF for these effects without operating on inherited stdin.

Entropy is affine and non-Data. Derivation has no fallible acquisition; fill uses
kernel getrandom with flags zero, blocking until randomness is ready, and retries
EINTR and short reads. Empty slices succeed. On a later error, the filled prefix
remains changed and the rest is untouched; the interpreter preserves this result
rather than rolling back bytes. No userspace generator or entropy fallback is used.
Wall-clock seconds may jump; monotonic clock_read remains the deadline source.

Stop is affine and non-Data. Successful acquisition blocks SIGTERM and owns a
nonblocking, close-on-exec signalfd. It claims the signal for the execution
lifetime: dropping any or the last Stop closes only that descriptor and does not
restore the mask. Failure restores the previous mask and does not claim the
signal. Multiple Stops share the process pending standard-signal queue; delivery
is not broadcast and repeated signals may coalesce. Before its first true,
requested consumes one pending SIGTERM, returning false without blocking if none
is pending; later calls return cached true without consuming another signal.
Readiness reports unread SIGTERM as read bit 1;
after consumption the descriptor need not remain ready despite the cached result.

Native stop_target returns the actual program PID. The interpreter returns the
PID of its owned syscall broker, whose signal mask and queue implement the
interpreted execution's Stop contract. The CLI driver or wrapper PID is not that
endpoint: graceful interpreted stop must address the capability's published
target. The returned integer identifies an endpoint but grants no signal-sending
authority; child_request_stop takes an owned Child, never an arbitrary PID.

On the first successful Stop acquisition, execution records the previous SIGTERM
mask bit. Children spawned after that claim restore exactly this bit before exec,
preserving every other mask bit; executions without a successful claim do not
change it. Thus an originally blocked SIGTERM remains blocked in spawned children.
This rule still applies after all Stops drop. Child stop requests do not wait or
change reaping ownership; live Child destruction still kills and reaps.

Unary, binary and intrinsic names form closed vocabularies. Unknown spellings
reject with E_IR_TEXT; wrong typed signatures reject at the checker. A type name
or integer constant cannot forge authority. Raw memory operations are available only through
the separately checked and sealed runtime interface.

## Ownership, loans and control

Parameters start initialized; other locals start absent. Reads require definite
initialization. Moves consume storage. Reinitialization cannot overwrite a live
owner. A function cannot return while leaking an owned value. Custom destruction
requires all fields it may inspect to remain initialized.

Shared loans prohibit conflicting writes/moves; exclusive loans also prohibit
conflicting reads and loans. A reborrow keeps each ancestor's original storage
and access restrictions alive until its last descendant ends. Moving the
descriptor transfers its ancestry. Dropping or overwriting it gives a later
occupant of the same storage no permission through the old loan. An ended
shared parent restricts a descendant only where their sources overlap; a
descendant reached through a copied shared reference keeps its own loan alone.
A shared `borrow`, `slice-borrow` or `view-range` copies each shared reference
it dereferences, as reading that reference into a local first would. The result
takes the copied loan's sources, parents and permissions. It keeps that loan's
whole footprint while it lives. It does not depend on the reference's holder
or on any holder read before it, so those may end or be written. Where that
holder is one of several places, the result keeps the footprint of the
reference stored in each. An exclusive reference on the path is not copied
and keeps its link; a result reached through a guard stays inside the guard.
The independent interpreter applies the same rule to the loans it tracks.
The checker refuses a shared borrow form with `E_BORROW` where it cannot copy
a shared reference on its path: one that lies inside a recorded source, which
a path that returned to its first holder leaves there, or one whose place is
not a readable `&T`.
A `read` that copies a shared reference gives the copy the loan stored with
that reference. Where the reference is stored in a local place, the copy takes
that loan alone, also when the place is one of several. It keeps no link to
the holders it was read through, shared or exclusive, so those may end, move
or be written. The read of the path is checked once, at the copy. Where the
reference is stored behind an inexact call bound, no loan is stored with it
and its referent is named inside the loans of the holders on the path. The
copy then keeps its links to those holders: they excuse its reads, and an
ended holder's footprint still restricts it.

A `&T` stored behind a parameter has no loan of its own either, but its
referent has a root of its own. The root is named by the path of the reference
and its dereference, the first shared one on the path, and it is not part of
the storage that holds the reference. A loan over that storage does not cover
the referent, and a loan on the referent does not freeze the storage. A copy
of the reference, and a shared borrow form that dereferences it, take the
referent as their source and keep no link to the holders read before it.
Three facts carry this. The caller lent the storage while the stored loan was
live, so no exclusive borrow or write of the storage reaches the referent. A
callee cannot replace a stored reference by one of another origin, so the
name means the entry referent for the whole body. An access that reads the
stored reference reads its storage, and conflicts with a loan over that
storage as a read through a local holder does. Only a `&T` leaves the storage
of a parameter, a `&[T]` among them: the referent of an exclusive reference, a
guard's payload and a cell stay inside it. The root names where a referent came from
and separates nothing else. Two stored references overlap exactly where their
paths did before, and guards of one cell reached through both exclude each
other by the borrow word. [A Lean model](../formal/referent-cut/README.md)
proves from the three facts that an access this test admits touches no cell a
live exclusive loan covers, or an ended one whose footprint is retained,
unless the accessing reference descends from that loan. It also assumes that
exclusive storage is a tree, which prefix overlap already relied on. That a
proven link names a loan the reference descends from is proved for the loans
borrows record, the ends of holders leave and joins and accepted backedges
keep. A holder with a loan on one path into a join only keeps that loan after
it and holds no reference on the other path; the model lists such a loan with
no reference, and the descent it proves between two references a run holds is
one on the path the run took. Such a holder is not live after the join and is
possibly live, so no access goes through it and it is no destination before it
ended; the model derives both from the liveness the kernel keeps. An
access through a holder that a join left several sources is covered: the walk
joins the links of its paths, and a link proven for the end of the path the
reference came by is a descent. A borrow through such a holder, exclusive or
shared, records a loan with the same property. That a proven link is a descent
is assumed for moves and calls, which the model does not have.
The kernel runs the test only against the loans its root index lists for the
roots of the access; the model proves that every loan the test refuses is
listed there, also where only a crossed storage conflicts, and leaves the
upkeep of the index to the kernel.
See the `origin_` [ancestry cases](../tests/conformance/loan_ancestry/);
`tools/origin-rule-test.sh` checks their exact diagnostics.
Provenance tracks each reference leaf, its possible source bounds and its storage
identity. A copied descriptor may outlive the carrier from which it was copied
only while its actual referent and required parents remain valid.

Branches intersect definite initialization and union possible initialization,
moved fields and reference origins. A later operation must be valid for every
possible incoming state. A parent link permits access only to sources that
come from alternatives which proved it. A source that may also come from an
alternative without the link gets no permission from it, unless the linked
holder has no loan on that alternative. Any possible
dependency still restricts changes to reference storage. See the [ancestry cases](../tests/conformance/loan_ancestry/).
Conditional cleanup occurs where `drop-if` appears.
A loop backedge must restore its entry initialization and loan state.
An ended holder's footprint that the descendant's own sources already cover,
at the same or stronger mutability, adds no restriction and is not kept, so a
loop that advances a view restores its entry loan. When a backedge loan
differs from its entry loan only because exact sources became bounds, the
entry loan widens to those bounds and the body is checked again. Exactness
only falls, so this re-check is bounded; there is no other fixed-point
iteration.

Enum payload access requires a tag witness that still identifies the same
storage. Replacing an enum or its witness invalidates that fact. Moves or writes
to an index used by a witness also invalidate it. Joins retain only common facts.
A loop entry keeps only the tags and condition predicates that every backedge
still holds; when they shrink, the body is checked again from the smaller set.
Instruction shapes and type indices are validated even on unreachable paths.

### Sealed nominal declarations

A concrete nominal declaration can choose `struct sealed move`, `struct sealed copy`,
`enum sealed move` or `enum sealed copy`. The binary struct and enum tags are
48 and 49. Tag 47 (`struct consume`) also denotes a sealed declaration.
An optional `seal-members TYPE [FUNCTION ...]` row follows the complete type
declaration. Its local definition slots are strictly increasing. An absent or
empty row grants no access. Binary marker 50 precedes the member slot vector
and the ordinary type tag.
The unit binder assigns a local sealed declaration its manifest principal
and original type-table slot. It binds member slots to local function
identities. The authenticated `VVAUNIT7` interface carries this identity and
the member audit set through export sorting, import remapping, reexport and
restoration. The audit set includes private members without exporting them.
A client cannot select its principal with an instruction, source map, symbol
prefix or type name. A standalone IR input describes a single checking unit.

A client can move, pass, return, and borrow an intact value and use the
type's ordinary whole-value operations. Constructing a struct or variant,
borrowing or reading through a field, destructuring, and inspecting a tag
require a member definition of the defining principal. Every field step in a place has its own
enclosing type. The same rule applies inside image initializers and to
intrinsics that synthesize records from data. An indirect call checks the
selected callee's membership. Admission reports `E_SEAL` and the independent
interpreter traps with `M_SEAL` at unauthorized operations. A function returning an intact sealed
value may carry its checked result loan metadata. It still needs owner access
to select a hidden input reference leaf.

The checker reports `E_SEAL` even for unexecuted body rows. The interpreter
checks accesses as they execute and reports `M_SEAL`. The following commands
select a closed provider and a separate raw client. The caller selects the
two input files. Bodyless client declarations request matching exports
of the admitted provider. This raw-file convenience treats the provider's
definitions as its exports. Source builds select exports through their
manifest and checked interfaces.

```sh
fixtures=tests/fixtures/sealed-units
target/velvalia check "$fixtures/foreign_construct.vvair" --unit-provider "$fixtures/even.vvair"
target/velvalia run "$fixtures/honest.vvair" --unit-provider "$fixtures/even.vvair" --engine interpreter
target/velvalia run "$fixtures/foreign_construct.vvair" --unit-provider "$fixtures/even.vvair" --engine interpreter --unchecked-ir
```

The honest invocation prints 42. The other two invocations locate the same
construction. Both execution routes share authenticated type and function
bindings. Their access checks are implemented independently.
See [unit boundary proofs](../formal/sealed-owners.md).

### Mutable sealed invariants

The ordinary borrowed witness for `dyn $std::marker::Invariant` selects the
sealed payload and its numeric `holds` member. The checker verifies the
signature and interprets the selected body in a total fragment of typed
comparisons over integer values and immutable slice lengths. A predicate
selector addresses initialized fields starting at the shared receiver.

The checker derives live facts on incoming ownership edges. A whole owner
is valid at construction and at an admitted typed input. Writes and
destructive operations invalidate overlapping facts, including transitive
direct-call effects substituted onto the actual loan origins. A guard
evaluates `holds` on this owner and passes the result to an ordinary call
with `requires(Param(0))`. Only the success edge establishes the predicate.
A guard for another owner, a different method, or an invalidated
comparison supplies no coverage. The producer may insert guards at an
unknown observation, construction or normal exit. Raw IR must prove each
boundary or contain a valid guard.

Inferred facts are local to checking. The [authenticated unit
interface](units.md#function-specifications) carries the nominal declaration's
member and predicate identity through remapping and restoration.

### Checked owned-family packages

The unit input extends ordinary Program rows with explicit PackageTemplate and
PackageInstance records. A template supplies stable family/operation keys,
ordered abstract parameter slots, its representation slot and a self-contained
Program.
An instance selects a locally admitted or authenticated imported operation, binds
its ordered actual arguments and representation, maps every template type and
names the concrete function. These descriptors are untrusted checker inputs. Ordinary
.vvair rows without a package descriptor remain concrete code.

The affine package admits one opaque owned type parameter. Its actual must be
sized and free of reference leaves and linear payloads. It may have a
client-defined destructor. The affine sealed family stores one `T`, `Vec<T>`
or prelude `Option<T>` field plus scalar fields. Own-family Drop is excluded.
Operations can borrow the family, index a vector, return a view with a checked
origin, and construct or inspect the selected Option envelope. The permitted
vector intrinsics are new, len, push and pop. Reference and Option auxiliary
types have a maximum nesting depth of five in the package schema.

The two-parameter fragment stores two opaque owned types in two private
direct fields in binder order. Actual bindings may coincide. A result tuple
retains each abstract position through substitution, with Copy derived from
its concrete fields. The ordered arguments participate in seal identity.

An operation can call one distinct helper. The checker binds every call
to the selected concrete body, checks its complete rows, and denies the
abstract helper access to the family representation and the parameter.
The concrete helper must be an ordinary local function. Dynamic dispatch,
callable parameters and recursive package calls are outside this fragment.

One owned parameter may carry an Ord requirement. Its helper may call a
distinguished abstract comparison slot with signature `(&T, &T) -> Ordering`.
The corresponding concrete call row selects an ordinary checked closure.
The checker verifies every reached body and follows its actual typed call
edges. It covers the three relative-order classes for integer input origins
and all pairs of tags for an unsealed fieldless Copy enum of up to three
variants. Only a bounded, acyclic closure of shared-input functions qualifies.
The comparator has no constructor privilege, host operations, mutable loans,
custom cleanup or reached trap. The proof allows at most eight functions,
128 rows and 64 locals per function, and 512 row transfers per input class.

The producer specializes admitted abstract rows directly, preserving moves
and cleanup even for a Copy actual. The checker requires exact correspondence
of signatures, locals, instructions, literals, places, contracts and mapped
types. A name or asserted brand grants no permission. Only the validated
instance frame can manipulate its original owner's family; ordinary client
and destructor frames retain their principals. Distinct family keys do not
unify, including within one owner and through reexports.

The public package contract includes a conservative cleanup bit per binder for
any drop of the parameter, its owning container, result tuple or family shell.
Changing that obligation changes the contract. Every admission also recomputes
concrete cleanup and host effects,
including on a semantic receipt hit. Sized owning capability leaves may be
actuals; references, guards, unsized values and dynamic views remain excluded.

Correspondence is checked afresh before semantic reuse. The consumer receipt
may replace certified instance bodies with their public signatures; native
identity retains concrete code and layout. Complete template bytes remain
authenticated in VVAUNIT7, separately from the public package contract.
The independent unit interpreter consumes validated instance bindings and
still enforces every representation access dynamically. A certified frame is
limited to its concrete family and the Option envelopes selected by its checked
type map. The checker and interpreter share the IR Option classifier, which
recognizes the prelude name prefix and checks the unsealed two-variant shape.
The checker rejects a mapped envelope that aliases the opaque actual.
E_PACKAGE identifies an invalid descriptor or correspondence; E_SEAL/E_MOVE retain their ordinary
access and ownership meanings. See [the bounded judgment](../formal/package-rule.md)
and [unit admission](units.md#checked-generic-families).

The closed `?Drop` package admits one opaque consume type and a sealed struct
with two fields of that type. Its auxiliary owning result may be the exact
two-field tuple `(T, T)`. Its body is checked at the opaque type, may select no
helper, and cannot synthesize or pass the opaque owner to another call. The
authenticated contract binds the linear parameter and the two-field declaration.
Every admission, including receipt restoration, checks the current abstract
body and exact concrete correspondence. Concrete Copy substitutions keep the
abstract moves and use the Copy tuple layout.

### Linear structs and containers

<a id="standalone-must-consume-structs-d5-prototype"></a>

The text type shape `struct consume` is a non-Copy struct with exactly one
scalar or affine payload. It carries an authenticated type flag (binary type
tag 47). The zero-field form represents an opaque owner. IR cannot construct,
call with, or drop a live opaque owner. The checker propagates obligations
through sealed structs, tuples, affine enums and vectors, including direct
function parameters and results. It refuses unsupported storage edges,
dynamic erasure, custom Drop and intrinsics other than the checked vector
transfer operations. Indirect signatures and captured environments also
exclude loans that provide access to a linear owner. An exclusive reference
to a one-field linear owner with a `Vec` payload may live in a direct local or
parameter. The loan starts from a whole local. Its payload can be reborrowed.
At each reachable instruction the
checker resolves descriptor origins and records writes, extraction of affine
storage, and escaping aliases. `vec_push` writes and consumes its receiver
descriptor. `vec_pop` also removes storage from the logical payload. Copies and
releasing a descriptor leave the owner live. Destructive or escaping uses of
a protected loan are refused at the instruction or direct call that performs
them.

Each summary is indexed by input reference leaf, with field and variant paths
for affected storage. A path denotes its subtree. Dynamic or unresolved paths
widen to their visible prefix, and paths longer than 16 steps widen to the
first 16. The checker composes reachable calls to a fixed point using the
numeric callee operand and the resolved argument origins at each site.
Optimizer recheck recomposes these calls even when the caller body is reused.
The same write paths support a frame check at a selected call site. Writing a
field and restoring its value still counts as writing it. See
[unit interface restoration](units.md#what-an-interface-proves)
for separate compilation.

The checker follows the payload's declared type graph, including indirect and
recursive edges. It rejects `cell` and `refcell` because
a shared loan can replace their contents. It also rejects any reachable
`dyn` type: a witness can hide such storage behind a shared receiver method.
This restriction applies even when the current witness is cell-free.

A marked token belongs to its declaring checking unit. A client can receive
and forward it to an exported operation. The exact field move that discharges
the token requires a body in the owner unit. Both unit admission and the
independent interpreter enforce this rule on raw IR.

Normal drop/drop-if requires each possible live owner to have its field
definitely moved. Dropping a live projected payload directly is refused.
A whole-value move transfers the obligation, and a field move explicitly
discharges it. A scalar copy leaves the obligation live. An enum cleanup
considers each variant still possible at the current place. A vector cleanup
requires proven emptiness at that exact origin. `vec_new` establishes the
fact, and a `None` tag on the corresponding `vec_pop` result establishes it
for the resolved local receiver. Writes and possible mutable aliases kill
the fact and its result association. Joins and loop headers intersect facts.
A variant payload stays absent at a join when each incoming edge moves it
or proves that its variant is inactive.
The rule uses existing possible/definite ownership at branch
joins and normal returns, without hidden continuation state. A join may
conservatively refuse when existing facts cannot prove extraction on every
live path. Trap edges are exempt, as with ordinary cleanup. The flag does not
establish a protocol's behavioral law, trap freedom, liveness or cross-process
rollback; those require separate evidence. Backends have no new execution
operation.

The [ownership proof and runner](../formal/check-obligation.sh) replay the
token-bearing delivery rows and their controls with Lean 4.19.0. Set `LEAN`
to the executable and run `bash formal/check-obligation.sh` after bootstrap.
The [provider-law design](../formal/obligation-provider.md) gives the proposed
authenticated-unit and compensation checks for this specimen.

## Interior mutation

A shared reference freezes only the bytes outside cells. `cell_get` and
`cell_replace` are single steps that never produce a view of the payload, so
no loan can observe the exchange. A cell's payload has no place at all: a place
projection through `cell` or directly through `refcell` is invalid IR.

A refcell's borrow word counts live shared guards, or is -1 while its one
exclusive guard lives. `refcell_try_borrow` yields `Some` and adds a reader
when the word is nonnegative and below the 64-bit signed maximum.
`refcell_try_borrow_mut` yields `Some` and stores -1 when the word is zero.
Both otherwise yield `None` and change nothing. A guard is released by the
ordinary `drop` instruction, directly or through structural destruction of an
aggregate that holds it: a shared guard subtracts one reader, an exclusive
guard stores zero. There is no other way to construct, copy or discard a
guard, so the word is zero whenever no guard exists. The reader bound is
implemented by both engines but cannot be reached: every live guard occupies
distinct storage. Conflict is a value; a trapping acquisition is source code
that matches `None` and executes `trap`.

The guard's sealed leaf carries the shared loan of the consumed reference, also
for an exclusive guard. The existing loan rules therefore reject moving,
dropping, assigning or exclusively borrowing the refcell, or an owner that
contains it, while any guard exists. The leaf has a holder identity for
provenance and returned-view contracts (`field 0` of the guard) but is no
place: it can be neither read nor overwritten. Source-region transport checks
use the same provenance-only leaf type and propagate acquisition origins;
accepting that leaf as region evidence never permits an instruction projection.

`GUARD deref` is the payload. Its origin is the guard's own storage, as for the
payload of a Box held there, never the refcell's origin. A view derived from it
is a loan on the guard: the guard cannot be moved or released while that view
lives, and the view cannot be returned unless the guard itself is behind a
parameter reference under an ordinary returned-view contract. The payload is
read-only through a shared guard. Through an exclusive guard it is writable
only by a writable path to that guard. Moving out of or dropping the payload
through a guard is rejected exactly as through a reference. Exclusion between
guards of one refcell is the borrow word's runtime property; the static rules
above bound every payload view by one guard's lifetime.

Native storage places a cell's payload at offset zero and a refcell's payload
after its eight-byte word at the payload's alignment; unit claims derive the
same layout independently. The interpreter keeps each payload as a separate
storage root and gives each guard a lease on it, so it independently refuses a
guard released under a live view, a refcell consumed or destroyed while
borrowed, and a release that disagrees with the word.

## Borrowed calls

A shared function reference is a two-word descriptor: the environment address
and the target address. It owns neither the environment nor an allocation. Bind
preserves the actual environment loan, nested reference dependencies and parent
loans; erasure does not assert equality of the concrete and function referents.
Copy, aggregate storage, reborrowing and ordinary returned-view contracts retain
those dependencies. The environment must remain live through every invocation.
Function referents are unsized and non-Data, and have no mutable reference,
by-value constructor or container representation. Source formatting keeps its
implementation marker and descriptor fields private.

Binding requires a non-destructor target with the exact signature. Its effective
host authority, using its declared ceiling when present and otherwise its derived
closure, must fit the function type's advertised set. This obligation applies to
every Bind, including constructions in unused functions. Construction does not
execute the target. Invoke contributes the advertised set independently of which
concrete target is visible, and checks the descriptor's borrow with all arguments.
Imported signatures and summaries must match authenticated producer interfaces.

The independent interpreter derives concrete body effects and validates every
function declaration before trusting its ceiling. It checks each selected type
contract separately, so success with a broader type cannot authorize a narrower
one. It also validates descriptor metadata, environment cells and signatures.
Native emission and unit linkage retain the existing target relocation and ABI.

An empty interface still permits allocation, mutation through existing cell
access, traps and nontermination. Contracts never supply capabilities. Results
cannot return views; the descriptor's own returned-view contracts remain ordinary
loan contracts. The source form is a shared borrowed closure coerced to
`&fn[OP,...](Args) -> Result`; omitting the list means empty authority. Generic
Fn/FnMut/FnOnce calls keep their concrete specialization route.

## Trait interfaces

An interface is a `type NAME dyn [drop-authority OP ...]` block containing ordered
`slot NAME shared|mut RESULT PARAM ... [authority OP ...]` declarations, followed
by `endtype`. Omitted sets are empty. These canonical operation vectors belong
to type identity and contain no diagnostic locations.
The receiver is implicit input zero; explicit parameters start at one. Each slot
has exact monomorphic parameter/result types and a unique nonempty diagnostic
name. Its return contract follows the slot as `slot-from static`,
`slot-from INPUT [PROJECTION ...]`, or one `slot-return-leaf 0 ...` per
result reference leaf, using the ordinary `bound`, `exact` and `static`
syntax. A contract is present exactly when the result contains views.
Receiver-derived origins must select input zero without projections and remain
bounded: erased and concrete pointees never acquire an exact type identity.

A top-level `witness owned|borrowed INTERFACE PAYLOAD none|DROP_FUNCTION METHOD ...` binds
one exact interface and sized concrete payload to one exact checked function
per slot. Witness indices follow declaration order. The optional drop entry
must equal the payload's registered custom destructor. Its explicit ownership
mode must match the binding destination. An owning binding must
consume a completely initialized `box PAYLOAD` and produce `box INTERFACE`.
The exact concrete box type proves the allocation layout. The allocation's
sealed allocator header supplied by `box_new` remains intact across erasure.
The IR exposes one owner drop, which runs the complete cleanup before release.
Projecting a `dyn` place out of an owner permits borrowing; a standalone drop
of that payload refuses.

The checker validates every witness, including unused records, after validating
the shared type/function graph. Receivers substitute precisely `&Payload`
or `&mut Payload`; every other parameter and result type must match the
slot. Returned-reference leaves may narrow their declared source alternatives,
but cannot widen them, claim exact erased identity or obtain exclusive access
from static/shared storage. A concrete stored-reference origin under the
receiver is shortened to the outer borrowed-object lifetime. All bodies still
obey the ordinary external-view-write restriction.

Capabilities in payloads, parameters and results retain ordinary ownership and
returned-origin checks. Each method target's effective host authority must fit
its slot. Every owning witness, including unused ones, separately proves that
custom destruction plus complete structural payload cleanup fits the interface's
drop set. Nested owning dyn values consume their own drop promises; references
stop cleanup traversal. Borrowed witnesses acquire no owning cleanup obligation.
DynCall consumes the selected slot promise; constructing a descriptor charges
no latent methods. Owning cleanup consumes the type's drop promise even in a
unit with no visible concrete witness. Bare `dyn` has no owned value layout. Ordinary `borrow` reborrows a reference or the payload of
an erased box, preserving its immutable witness and full loan ancestry. Its
receiver mode must exactly match the selected slot at `dyn-call`.

Native dyn references and boxes contain a payload address and an immutable
table address. Tables reside in the read-only code segment and contain checked
relative code entries. The owning table's drop entry runs the usual concrete
cleanup before the allocator releases that same address. Indirect method
dispatch uses the ordinary thin receiver, argument and scalar/aggregate result
ABI. The interpreter independently validates signatures, effects and returned
origins before entry execution, then checks witness IDs, concrete cells and
loans during binding, reborrowing, dispatch and drop. Unit interfaces retain public
slot contracts; serialized implementations, proof reuse and native fragment
identities retain all slot/drop sets, witness ownership modes and linkage.
Canonical source/text set order and diagnostic movement do not change meaning.
A changed witness cannot reuse
an old body proof or table.

## Dynamic disjoint element loans

`intrinsic DST disjoint_mut SLICE_REF FIRST SECOND` is one checked operation.
It consumes an exclusive slice reference and two usize locals. Its result is a
non-Copy struct with exactly two fields of the same exclusive element-reference
type. Slice, str, callable and dyn elements are unsized and refuse this signature.
Both engines check inequality and both bounds before exposing either reference;
zero-sized elements are distinguished by logical indices, not pointer bits.

The checker first proves that the consumed slice has exclusive access to its
actual owner footprint. It gives both result leaves that same conservative
footprint, parent ancestry and scoped permissions, then appends opposite sides
of one checker-private partition to their source bounds. Partition identity is
the intrinsic's instruction position within the checked function, never a source
coordinate, scalar comparison fact, type name or producer annotation. Two bounds
are separated only when their first different partition edges are siblings of
the same operation. Each bound's nested path is conjunctive; alternative bounds
remain separate at joins. Ordinary owner/index access has no such partition and
continues to overlap both leaves.

Moves, reborrows, aggregates and parameter-derived lending retain this metadata.
A static split site cannot execute again while its partition remains in a loan
or retained source-region effect; loop backedges separately require unchanged
loan state. Neither result nor any descendant may outlive its owner. Push, pop,
replacement, movement and destruction of overlapping collection storage refuse
while either result remains live. Ending both loans permits relocation, but a
later operation must check fresh indices against its new exclusive input.
There is no detached witness that can survive owner replacement.

The independent interpreter instead checks actual element cells, occupant
identities and parent loan tags. Native lowering uses guarded slice addresses
and the existing element stride. Neither engine consumes checker partition data.
Ordinary return contracts preserve a caller's existing partition through a
single-input lending helper. The explicit disjoint return mode below transports
a proved relation using a fresh caller-local partition; it never exports the
callee's private site identity. Opaque contracts without that mode remain
conservative. Indexed affine moves and consuming fixed arrays remain separate
from this borrowing rule.

Qualification: `bash tools/disjoint-loans-test.sh target/velvalia` covers source
and raw IR through admission, publication, both engines and unchecked independent
interpretation, with exact payload identity/drop traces and conservative boundary
controls. This is executable qualification, not a formal machine-code proof.

## Returned views

A view result declares its allowed origins, and the checker verifies the body:

```text
fn NAME PARAMETER_COUNT RESULT_TYPE from PARAMETER [PROJECTION ...]
fn NAME PARAMETER_COUNT RESULT_TYPE from static
return-leaf 0 [RESULT_PROJECTION ...] exact INPUT [or INPUT ...]
return-leaf 0 [RESULT_PROJECTION ...] bound INPUT [or INPUT ...]
return-leaf 0 [RESULT_PROJECTION ...] disjoint INPUT
return-leaf 0 [RESULT_PROJECTION ...] static
```

An INPUT is a parameter index followed by projections selecting its stored
reference leaf. Per-leaf contracts cover every result reference leaf exactly
once. `exact` preserves the selected referent; `bound` permits a descendant.
`static` permits immutable module-lifetime storage. A call transports the
actual arguments' provenance through the declared contract. A local owner or
temporary reference carrier cannot become an escaping view's origin.

### Disjoint returned pairs

A function may declare exactly two `disjoint` leaves, for example:

```text
return-leaf 0 field 0 disjoint 0
return-leaf 0 field 1 disjoint 0
```

Both outputs must be unconditional mutable reference leaves, reached only through
struct fields. They must select the same single exclusive input reference leaf.
The mode is bounded, not exact. Duplicate/missing leaves, mixed modes, shared
inputs, incompatible owners and variant-dependent results refuse `E_SEPARATION`
or the ordinary origin/type diagnostic.

`ReturnLeaf.separated` is untrusted interface data. At each reachable `return`,
the checker requires both actual loans and verifies every cross-product of their
possible source bounds is disjoint under the existing origin/partition comparison.
Distinct ordinary fields and opposite private partition siblings can establish
that fact. Ordinary return-origin checks independently bind both leaves to the
same selected input. The checker does not infer this relation from a union of observations
across returns. Missing branch correlation can therefore cause a conservative
refusal, while distinct return instructions are checked separately.

At a direct call, mapped input provenance keeps its existing partition prefixes,
owner, parent loans and scoped permissions. Only then does the checker append
opposite sides at the caller's instruction position, before validating the output
view. That position cannot be reused while a live loan or retained source-region
effect still contains it. Whole-input exclusivity and loop-state checks remain
mandatory. Recursive calls cannot refresh an owner borrowed by an earlier pair.

Text and binary IR retain the claim; binary return-leaf origin tags 2 and 3 add
the separation bit without changing existing unmarked encodings. Checked unit
headers, canonical interface identity and reuse equality include the complete
return-source value. An imported header must match the authenticated current
interface. An implementation edit may reuse a caller only if the checked relation
is unchanged; a changed body must prove its advertised contract again. Dynamic
slots carrying this mode currently refuse `E_SEPARATION`.

This adds a static checker rule and no new execution operation. The independent
interpreter continues to enforce actual cells and loan ancestry; native code
executes the existing guarded split and ordinary calls. Qualification:
`bash tools/transport-test.sh target/velvalia`.

`text` produces a shared loan of immutable UTF-8 text or an exact-length byte
array. `image-ref DST NAME HEX` produces a shared loan of named image storage.
The destination's shared-reference type determines the object's type. Every
occurrence of a name in one program must declare the same type and initializer,
including occurrences in unreachable instructions.

An initializer contains only data. Scalars carry one little-endian 64-bit word,
or two low-word-first words for 128-bit integers. Narrow signed integers are sign
extended. Unit, fixed arrays and structs begin with a zero byte. Arrays contain
exactly their declared number of elements and structs contain fields in declaration
order. A shared text reference carries a 64-bit byte length and UTF-8 bytes. A
shared byte-array reference carries the array encoding. A shared slice of bytes
or shared text references carries a 64-bit element count and its encoded elements.
The checker validates scalar representations, exact decoding, storage types and
layout. Callable, mutable, destructible and capability-bearing storage rejects.
The producer supplies neither native addresses nor instructions to run at startup.

Native image objects and their literal backing storage occupy the read-only
segment. Fixed-image addresses for embedded literals are filled by the emitter.
The interpreter independently materializes immutable cells with the same named
object identity. General references from one image declaration to another
require checked relocations. Source-unit native linking currently requires
pointer-free image data.

An opaque source callable returning argument-derived views lowers to ordinary
closure storage and calls with these same leaf contracts. The frontend checks
that concrete closure origins fit the advertised source signature. The
independent checker verifies the emitted contract and body through this same
returned-view mechanism.

Unix send/receive leaves use one ordinary socket byte stream, never Channel's private framing. Send consumes its Vec<File> and every contained local owner on all results; a positive short write conveys rights exactly once. Receive requires an affine Result whose Ok payload is an affine two-field aggregate (usize, Vec<File>); integer vectors, borrowed owners, Copy result/aggregate substitutions and wrong buffer mutability fail independent checking. Linux may return descriptor-bearing SCM_PIDFD on a previously configured socket; it is handled as an owned File alongside SCM_RIGHTS. Received kernel descriptor kinds are not assumed. Before sendmsg/recvmsg, both hosts independently require SO_DOMAIN=AF_UNIX and SO_TYPE=SOCK_STREAM; incompatible domains/types return EAFNOSUPPORT/EPROTOTYPE and ordinary files return ENOTSOCK. This prevents a different socket family from silently dropping rights. Empty byte buffers fail EINVAL, oversized descriptor-array arithmetic fails EOVERFLOW, and ancillary/data truncation fails EMSGSIZE after closing all delivered rights. Bytes remain unchanged on all receive errors. One nonblocking sendmsg/recvmsg is attempted before waiting, so ready work may succeed even with an expired deadline. EINTR/EAGAIN retry after monotonic deadline recomputation; positive prefixes are never silently retried. Both native sealed leaves and the independent interpreter broker implement acquisition, message transfer, cleanup and errno preservation without importing each other's lowering.

## Host entry and authority reports

A host entry returns unit or a scalar. It may take no parameters, a sole World,
or owned Arguments, Environment, ExitStatus, Stdout/Stdin/Stderr, Unix-connected File, Directory,
ReadDirectory, ForeignCommand, NullDevice, Listener, Connector, Readiness, Process,
Clock, Entropy and Stop parameters.
The sole World entry declares implicit full authority. Every other parameter
requires an explicit invocation grant selected by its distinct, nonempty local
name. ASCII whitespace, control bytes and equals signs cannot occur in grant names.
ReadFile, Child, reference and aggregate parameters cannot be provisioned as entries.
File entry grants connect one explicit Unix pathname; ordinary File paths remain refused.
Use a Directory entry to acquire other files through ordinary checked operations.

Grants are invocation data outside the IR. Directory/ReadDirectory descriptors contain the
NUL-terminated root path; UnixStream File grants contain an absolute NUL-terminated socket path of at most 108 bytes (including NUL); Listener and Connector descriptors contain the sixteen-byte address
above. Environment descriptors contain one exact NUL-terminated variable name; names are nonempty and exclude ASCII whitespace/control bytes and equals signs. ForeignCommand supplies an absolute executable path for immutable snapshot acquisition. Other capabilities, including NullDevice, Arguments and ExitStatus, need no payload.
CLI File grants use NAME=unix:/absolute/path or NAME=unix:env:VARIABLE; the latter resolves only that variable at invocation/startup, with no ambient default. These are connected File owners, never caller-supplied descriptor integers. Both executors reject malformed grant bytes independently.
CLI Environment grants use NAME=VARIABLE. The bound value preserves arbitrary non-NUL bytes; absence is valid and differs from an empty value.
Directory/ReadDirectory also accept NAME=env:VARIABLE, resolving only that variable to its root at invocation/startup. Absence or an empty value fails with errno 2; there is no default or implicit creation. This selector supplies the declared directory kind, not an Environment value. Program-directory relative paths resolve against that program directory for both kinds.
Acquisition starts at the invocation's working directory for relative paths and
at its filesystem root for absolute paths. Both executors use the Linux
4096-byte pathname limit, including NUL, and refuse symlinks in every component
of a directory grant. Each component is acquired as a directory descriptor.
The retained final descriptor determines the granted identity. The invoker
supplies the working directory and trusts the directory entries in the path.
Build retains names for startup resolution. Native run binds only the named environment values and directory selectors before its empty-environment launch; Unix socket environment selectors follow the same rule. Authority queries retain the named grant specification.
Both executors independently validate the complete parameter/grant correspondence
before acquiring handles.
Raw scalar arguments cannot manufacture an address or derived capability.
Missing, duplicate, unknown or malformed CLI grants reject before publication or
execution. Build embeds validated descriptors; acquisition occurs at startup.
Acquisition failure reports R0007 at entry with the grant kind/value, actual failed operation and symbolic/numeric errno, then releases acquired resources. Listener enables SO_REUSEADDR for restart after TIME_WAIT; another active listener still refuses the grant.


Runtime diagnostics use source paths and lines in every execution route. Native
standalone output is bounded to one 2048-byte line built without allocation after
failure, through an already granted output. An entry without World/Stdout/Stderr
exits unsuccessfully without printing. If both output streams are granted and
stderr refuses the diagnostic, stdout receives it. Path/message controls are
escaped; long fields end in `...`. Missing roots, occupied listeners, denied
readiness/signal descriptors and stream failures preserve the original syscall
and errno even when cleanup issues more syscalls. Token-only grants have no
fallible kernel acquisition; ordinary Result-returning calls keep their errors.
Malformed interpreter-host replies are M_INVALID_HOST, not a program R0007.

A private supervisor trap record begins with 32 bytes: `VVATRAP2`, then little-
endian u64 code, file index and line, followed by the complete bounded line.
The decoder validates the same selected main/runtime source and message table,
rejects incomplete/invalid records, and reconstructs the full static identity.
Batch, mutation and authenticated test records preserve that full identity;
only user delivery truncates. Equal visible prefixes cannot merge different
long static messages. The compiler's tooling-only unchecked `--observe` route
emits the existing JSON observation record for independent IR subprocesses.

The authority query starts from a checked entry. It lists all declared grants,
then conservatively follows reachable structured branches, calls and owning
cleanup, including custom destructors and capabilities nested in owned values.
Unreachable instructions after return, trap or a loop transfer do not contribute.
Borrowed values do not cause destruction of their referents. Recursive functions
are listed once. This query reads checked IR alone and does not infer a smaller
grant set from source spelling or a particular runtime branch. Stop ownership
cleanup contributes stop_close; merely borrowing Stop does not close it.

### Foreign execution profile

ForeignCommand provisioning requires one absolute NUL-terminated executable path,
with no environment selector; NullDevice takes no payload and verifies the opened
/dev/null device identity. Neither kind derives from World or a raw scalar.
The initial image is snapshotted immutably; its ELF interpreter path is transformed
to the fixed retained-root descriptor before sealing. Its readable identity is not
an authenticated velvalia entry-authority manifest.
ForeignRun retains the exclusive root and null-device loans until reap. Its kernel
profile permits read/execute access beneath that root, including preexisting
special files and mutable runtime code, and verified null-device read/write without
ioctl. Private readable/writable/seekable stdout/stderr capture memfds are also
explicit handles; their anonymous contents can be reexecuted within the same
confinement. The child may create anonymous memfds and ftruncate them (scratch
and capture memory such as the compiler's interpreter test route needs); they name
no path, so they add no filesystem write. It denies socket syscalls, descendants,
fchmod and the other filesystem metadata mutation syscalls, and credential changes; reexec retains confinement. Zero duration returns EINVAL before a child starts. An absolute monotonic deadline begins before
setup, and parent death kills the attached child. Output/exit/deadline arrive in an
owned readable result only after kill/reap. Outside metadata, clocks and entropy
remain observable; this profile does not claim isolation of all IPC or information
channels or immutability of runtime dependencies.
The environment is exactly LD_LIBRARY_PATH=/proc/self/fd/5/.runtime,
HOME=/proc/self/fd/5, GIT_CONFIG_GLOBAL=/proc/self/fd/5/.no-global-config,
GIT_CONFIG_NOSYSTEM=1, GIT_OPTIONAL_LOCKS=0, GIT_TERMINAL_PROMPT=0 and LC_ALL=C.
There is no PATH lookup or inherited environment; fd5 retains the granted root.
The authority report names each capability and this fixed profile. It is an
invocation template; the checked consumer hashes ForeignImage when it needs an
exact image identity. Optional Rust witness methods return ENOSYS rather than
running an unconfined substitute.

## Backend contract and trust

A backend may assume valid indices and operation shapes, matched types,
initialized reads, legal moves/destruction, checked loans, valid return origins,
and authority values supplied through verified capability operations. It may
not assume that storage behind a shared reference is unchanged across a call
or a cell operation: every read of a place is a load.
It must preserve value, destruction, trap and effect behavior. Admission does
not remove language-defined runtime checks: bounds, arithmetic/division, UTF-8
boundaries, required tag tests and allocation/stack failure remain.

The trusted implementation comprises the IR checker, native selection/encoding,
sealed allocator/runtime and capability bindings, plus the operating system and
hardware they use. The frontend and future IR optimizers are untrusted producers.
The independent interpreter checks behavior without sharing checker or lowering
logic; it is a differential oracle. Optimization output is rechecked and rejected
output discarded, then native behavior is compared with interpretation of the
original IR.

Independent item diagnostics use the same checker on replayed source closures.
Declaration footprints from refused macro transcriptions affect source lookup
and coherence during replay. They contribute no IR or checked declarations.
The report gives no authority to publish the resulting IR or use it for an
executable, interpreter run or checked edit of the refused source root.

## Native CPU profiles and selected IR

CPU profiling is an explicit build option:

```text
velvalia build SOURCE --profile --profile-ir PROGRAM.native.vvair -o PROGRAM
velvalia profile PROGRAM.samples.PID
velvalia profile PROGRAM.samples.PID --copy-sites \
  --profile-ir PROGRAM.native.vvair --limit 100 --bytes 65536
```

`--profile` adds the existing CPU sampler and its output path to the executable.
Each process writes its own `OUTPUT.samples.PID` file. The default `profile`
report shows function self/inclusive counts and instruction-kind counts.

`--profile-ir PATH` on a profiled build writes the exact IR selected for native
emission. Emission and serialization use the same checked selection. Rejection
of an optimization candidate selects the original program for both outputs.
Ordinary `ir` output continues to describe the original admitted program.

A companion request bypasses the early whole-image memo return. Frontend,
checker and native-fragment reuse may still operate. An image-only cache hit
does not supply the requested companion. Ordinary builds do not collect
copy-site metadata or serialize/hash selected IR for this feature.

### Output publication

The driver retains both output directories and rejects destinations with the
same held parent identity and basename, including aliases for the parent.
It stages both contents, publishes the companion, then publishes the image.

These two publications are not an atomic transaction. A failure can leave one
destination replaced. The command returns nonzero and publishes no new image
memo after a partial publication; it does not promise rollback of both paths.
Successful publication requires both renames.

The profile binds the exact companion bytes by SHA-256. A missing or different
companion is refused by the detail reader. Identical companion bytes retained
from an earlier build still satisfy this correspondence. The digest establishes
neither freshness nor a common publication event.

### Copy-site detail and bounds

`--copy-sites` is accepted only by `profile`. It requires `--profile-ir` and
explicit positive `--limit` and `--bytes` values. On this route,
`--profile-ir` names the companion to read.

Each detail row identifies a native copy interval, sample count, selected-IR
function, instruction, subsite and type, fixed byte width, and source/destination
roles. These numeric coordinates belong to the exact companion bytes. They
are not stable source identities. Source locations survive inlining, but the
profile does not reconstruct an inline-call chain.

Rows sort by descending samples, then the complete
`(function, instruction, subsite, start, end)` tuple. Names are quoted
deterministically. The byte bound covers the complete encoded reply, including
both header lines and its continuation. A bound too small for a complete next
row and continuation is refused; rows are never cut in the middle.

A continuation has the form
`4:PROFILE_SHA256:COMPANION_SHA256:NEXT`. Supply it with `--cursor` to resume the
same ordering. Both exact byte digests are part of the selector. Bounds may
change between pages; changed profile or companion bytes invalidate the
continuation. `cursor=none` marks the end. A continuation is a content selector,
not an authenticated store token.

The reader validates the complete profile and companion before returning any
detail output. Parsing, independent IR checking and sorting follow artifact
size; the output bounds do not make this an answer-size-bounded semantic-store
query.

### VVAPROF4 representation

The reader requires `VVAPROF4`; older headers are rejected. Numeric fields are
little-endian u64. Encoded sections are contiguous and appear in this order:

1. The 160-byte header.
2. The 64-byte symbol rows and their UTF-8 name bytes.
3. The 16-byte instruction-kind rows.
4. Sixteen u64 instruction-kind counters.
5. The 72-byte copy-site rows.
6. The 16-byte selected-function map rows, ending exactly at EOF.

The header contains:

| Offset | Bytes | Field |
| ---: | ---: | --- |
| 0 | 8 | `VVAPROF4` |
| 8 | 8 | Symbol-row count |
| 16 | 8 | Requested sample period, 1,000,000 ns |
| 24 | 8 | Handler serial |
| 32 / 40 | 8 each | Kind-table offset / row count |
| 48 | 8 | Kind-counter offset |
| 56 / 64 | 8 each | Code interval start / end |
| 72 | 8 | Reserved zero |
| 80 | 32 | Exact selected-IR companion SHA-256 |
| 112 / 120 | 8 each | Copy-table offset / row count |
| 128 / 136 | 8 each | Function-map offset / row count |
| 144 | 8 | Unmapped-copy sample count |
| 152 | 8 | Reserved zero |

A symbol row contains eight words: native start/end, self count, inclusive
count, last included serial, name offset/length, and frame position.
A kind row contains its native interval start and kind; its end is the next
row's start or the code end.

A copy row contains nine words:

| Offset | Field |
| ---: | --- |
| 0 / 8 | Nonempty half-open native interval start / end |
| 16 | Sample count |
| 24 | Selected-program function index |
| 32 | Selected-IR instruction index |
| 40 | Subsite index |
| 48 | Copied-payload type index |
| 56 | Positive fixed copied byte width |
| 64 | Origin, roles and place flags |

An incoming parameter copy uses the all-ones instruction sentinel and its
parameter index as the subsite. Body copies use the actual selected-IR
instruction index. Constructor subsites retain the original field or element
index, including gaps for elements that emit no copy. Other transfers use
subsite zero.

Each function-map row contains a selected-program function index and the final
symbol-row index. Every selected function has one map row. Unemitted functions
use the all-ones symbol sentinel; a copy site's owner cannot use that sentinel.
The symbol table also includes runtime and profiler helpers, so selected
function indices and symbol-row indices are distinct.

Tag bits are:

| Bits | Meaning |
| --- | --- |
| 0–7 | Origin: 1 body instruction, 2 incoming parameter |
| 8–15 | Source role |
| 16–23 | Destination role |
| 24–26 | Source-place flags |
| 32–34 | Destination-place flags |
| All others | Reserved zero |

Role values are 1 Local, 2 TypedPlace, 3 ConstructorField, 4 ArrayElement,
5 ABIIncoming, 6 ParamLocal, 7 ABIResult, 8 VecElement, 9 ResultVariantField,
10 RepeatedArrayElement, 11 BoxPayload, 12 Referent and 13 ViewHeader.
Place flags may combine: 1 local projection, 2 dereference and 4 collection
projection. Nonzero place flags apply only to TypedPlace.

The parser checks section sizes and arithmetic before indexed access. It
requires valid symbol/function mappings, reserved fields and tags, and ordered
nonoverlapping copy intervals contained within their owner and copy-kind
interval. The detail reader additionally checks instruction, subsite, type,
roles and width against the independently checked companion and native layout.

### Sampling scope and trust

Only intervals classified as the existing copy instruction kind receive
copy-site attribution. Runtime/allocator overrides, variable-width runtime
copy, Replace's byte-swap, and scalar/frame/address work outside those intervals
remain excluded. Zero-size and storage-coalesced transfers emit no copy site.
Unknown copy attribution increments the explicit unmapped counter.

The signal handler increments a site or the unmapped counter before incrementing
the copy-kind counter. Let D be all site counts plus unmapped, K the copy-kind
count, T all completed kind counts and S the handler serial. Valid captures
require `S - T` to be zero or one. Normally `D = K`; `D = K + 1` is accepted
only when `S - T = 1` and is reported as one possibly in-flight detail sample.
Larger differences, reverse differences and sum overflow reject. The reader
does not decrement an arbitrary row to make the totals equal.

The companion is diagnostic IR text. Neither it nor the sample file is an
admission certificate, authenticated store snapshot or proof that a particular
execution occurred. The detail reader independently checks the companion's IR
before validating coordinates and layout. Profile counts remain observations
supplied by the sample file.

A machine copy interval does not prove a Copy type, freshness, nonescape or
removable work. Multiplying samples by width does not measure dynamic byte
traffic or recoverable execution time.

## Structural questions and snapshot identity

`build SOURCE --index --store DIRECTORY --store-key KEY` publishes an immutable
source/checked-IR snapshot and prints `VELVALIA_SNAPSHOT ID`. `query SOURCE`
uses the same source/library selection and store, with `--kind`, `--id`,
`--snapshot ID`, `--depth`, `--limit`, `--bytes` and `--cursor`.
Kinds are outline, item/text, slice, uses, callers, callees, impls, instances,
type, layout, authority and dependents; meta/signature/references expose detail.
Every fact starts with its quoted identity and declares source-claim, checked-ir
or protocol. Layout uses the native target's actual checked-IR layout; reachable
effects include destruction and work for ordinary functions with scalar inputs.
Function authority facts use the checker's all-instruction conservative closure,
including structurally unreachable text and the declared contracts of callees
(which can exceed their current bodies), and include `declared-bound=unbounded`
or a quoted canonical set (empty quotes mean no host operations). This function
fact is distinct from the entry traversal described above.

A captured source signature exceeding 1,024 bytes is split at UTF-8 boundaries.
Its facts carry zero-based fixed-width hexadecimal `chunk`, decimal `chunks`
and total `bytes`; only the last fragment has `complete=true`. Concatenating
`text` fragments in order reconstructs the trimmed declaration header without
its body. Bounded continuation carries all remaining fragments, including across
stored pages. Short signatures retain their single-fact form. Historical pins
retain their original producer's claims; rebuild to publish newly complete facts.

Source identities use semantic paths, independent of physical files and whitespace.
Fields, variants, named parameters, generic parameters and implementations have
named identities. An anonymous `_` parameter uses `OWNER::param:POSITION`, its
zero-based position in the complete signature, including any receiver; named
parameters retain `OWNER::param:NAME`. Anonymous IDs remain stable until signature
positions change, then clients query a fresh outline. Numeric positions cannot
collide with legal names, and there is no `param:_` alias. A semantic rename/move
changes its path; physical reorganization does not. Bindings and calls are scoped
by the token-normalized body digest and a local
ordinal; only an unchanged token body preserves that epoch. Comments/formatting do
not change it. Source byte ranges and file/item hashes are exact stale-edit inputs.
These producer identities never replace the checker's exact proof identities.

Source declaration/signature facts are resolved frontend claims. Solved generic
definition constraints supply binding and expression types, exact lexical binding
targets and nominal field targets. Method selections come from elaboration.
Associated-call member facts use a declared trait-selection contract or a source
choice whose calling function and enclosing implementation have no type or const
parameters and whose owner is not a trait; lifetime parameters do not vary it.
The trait contract can cover an undemanded generic definition. Every accepted
member has an exact terminal-token span, separate from owner-alias qualifications.
Agreeing generic inherent instances, builtin or conflicting choices and missing
terminal-token evidence remain explicit gaps. These source references do not
replace checked monomorphic calls or their authority facts.
Constructor/pattern paths and member labels carry resolved identities and exact
spans; shorthand labels are distinct from the coincident lexical binding use.
Resolved module/type qualifications are separate sites, including grouped/glob
imports and constructor patterns. Alias provenance is retained through lexical
imports, reexports and globs, even when an explicit `as` repeats the original
spelling; alias-value/type/constructor/pattern/qualification/import rows do not
rename the underlying declaration's spelling. Associated suffixes are not guessed
to be references to their owner. Generic/intrinsic qualifications, ancestor-only
visibility paths, unresolved projected/closure types, or-pattern binding joins
and unsampled member choices remain explicit gaps.

The full in-memory catalog also retains solved expression types keyed by exact
file/start/end; an absent value or conflicting same-span expansion is unavailable,
never an inferred default. Refactoring uses this source claim to retain original
numeric/type context before independently checking the candidate. Nominal type
labels use the resolver's already qualified declaration name exactly once.

Source-reference recording is selected before inference and retained by both
the concrete and generic-verification compilers. Ordinary and declaration-only
requests omit only the local-path and binding-export vectors; lexical origins,
constraints, closure capture, method selection and checked IR remain unchanged.
Initial, demanded, fallback and resumed inference obey the retained mode. Asking
for full export after capture-off inference, or mixing compiler/verifier modes,
returns `E_SEMANTIC_CAPTURE` before taking or publishing either catalog.

The current frontend checkpoint omits this evidence, so full reference/type
capture re-infers definitions with recording enabled. An ordinary image or
checkpoint alone cannot satisfy a full index; unchanged indexed image/snapshot
reuse still requires the separately authenticated full semantic snapshot. Declaration-only capture retains item/body/file byte identities and
digests, omits body binding/call-site/reference discovery, and explicitly marks
`references_recorded=false` and every item's reference completeness false.
It may resume the frontend checkpoint and serves whole-item/body operations;
it cannot authorize rename, refactoring, absence-of-uses claims or a full index.
Indexing remains explicit while its measured construction cost is high.

Checked instances name their source mapping and expanded type arguments; source
mappings remain claims. Native sizes are producer measurements of emitted function
instructions, excluding shared runtime, cleanup and literal data; zero means that
instance is absent from this image. IR operation counts refer to the original
checked program; native counts include the selected rechecked optimization.
Generic queries cover current instances, not all future substitutions. Dependents
are conservative recorded signature dependencies; remaining evidence gaps prevent
exhaustive rename proofs.

Version-three snapshots use one immutable-by-publication container. Its fixed
400-byte manifest encodes word 3, five length-framed 64-digit hexadecimal fields
(producing executable digest, source digest, exact checked IR, root-node digest,
selector), fact count, root offset, root envelope length and total container
length. Numeric words are little-endian u64 with checked host conversion.
The snapshot identity is SHA-256 of those exact manifest bytes. A 90-byte reuse
envelope authenticates them under the raw producing compiler, namespace
`semantic-container-v3` and snapshot identity; the fixed front is 490 bytes.

Nodes follow in deterministic postorder. Each is separately authenticated in
`semantic-node-v3` under its payload digest and producing compiler. A reference
contains that digest, physical offset and complete envelope length. Node payloads
are 32–32,768 bytes; offsets begin at 490 and checked ends fit both the signed
total and nonnegative i64. The root ends exactly at the authenticated total.
Every branch descriptor, including an unselected child, must end before or at
its parent's offset. Ordered radix digits, depth, leaf key hashes/prefixes,
framing and fact continuations are checked on the requested path. No whole-file
payload scan or validation of every unselected node is required for a query.

Open an existing regular container and retain its descriptor. Read/authenticate
the fixed manifest and require exact physical EOF before seeking to requested
node extents. Authenticate each fixed node header before allocating its bounded
owned payload, require exact reference-length agreement and verify its digest.
The reader's per-read capacity bounds manifest/node buffers, not the signed
container total; a larger valid container remains queryable with smaller read
settings. Already verified owned bytes may be cached even if another writer
later changes the inode; no filesystem freshness is inferred from that cache.

An explicit pin uses a separately authenticated version-three locator and a
narrow query reader; it does not read or hash the current executable. The locator
binds raw producer, selector and root digest in 104 bytes, under the snapshot key
and protocol producer SHA-256(`velvalia-semantic-locator-3`). The answer reports
the producing digest and `validation=authenticated-producing-compiler`.
These are historical facts admitted by that producer, not an assertion that
the current checker would admit them. This reader cannot create general store
records, return `CheckedProgram`, or supply admission, image authority or gate
reuse. Ordinary builds, current authority and unpinned lookup retain exact
current-producer checks; latest selection must match the actual container front.

The writer exclusively borrows its Store while streaming a newly owned temporary
file. Before each write it reserves the full prospective staged extent, entry/
generation metadata and the larger current/prospective signed index. It seals
nodes, backpatches the fixed front, checks EOF and renames through the held parent
directories. Budget accounting charges the whole physical file, including gaps,
not just its front. Container reconciliation authenticates that bounded front
and requires its total to agree with both physical EOF and signed accounting;
an unindexed container remains an orphan, not an adoptable proof.

Publication orders the container, locator and latest before semantic/input memo
writes. After the final memo writes, a healthy writer, retained full-container
accounting, newly authenticated front/EOF and authenticated locator are required.
Eviction there refuses `E_QUERY_STORE` before printing a snapshot identity.
Later eviction/corruption remains a disposable miss. Each distinct snapshot owns
a complete stream, so physical page deduplication across snapshots is lost.

Under the writer lock, migration retires only canonical old semantic-page,
semantic-root, semantic-latest and old locator names. Old locator recognition
remains for signed budget decoding/retirement; it does not permit old queries.
Unrelated signed entries survive a valid mixed-store migration. The first
migration still visits the old population; subsequent discovery has no trusted
clean marker. Version-two pins/cursors and concurrent old-format writers are
unsupported. Historical producer queries remain supported within version three.

A query reader fixes one snapshot for its lifetime. Raw node cache keys include
digest, offset and length, with extent bounds checked before cache lookup.
Fully validated decoded fact pages and authenticated absence may be cached by
exact kind, identity and page number. Every cache miss traverses authenticated
bytes and performs range, framing and continuation checks; errors invalidate the
snapshot and stay uncached. Unlocked pinned invalidation does not delete latest;
locked invalidation preserves a newer selection.

Cursor state uses query protocol version three and authenticates the exact
snapshot/question/depth under the selected producer. It carries a bounded
depth-first traversal stack; cycles on that path are skipped. A malformed or
missing locator/manifest/node refuses before any answer is written. There is no
fallback from an explicit pin to latest, another producer or an older format.
Invalidation makes the next indexed build repair a damaged selection.

Every answer states `freshness=not-asserted`. A mutable latest pointer cannot prove
freshness against valid old-record replay, and an explicit historical pin makes
no claim about current source bytes. Editing source files does not retarget an
existing snapshot. Text remains the stored repository projection.

## Rechecked optimization and prior proofs

The inliner consumes admitted original IR and produces an untrusted candidate.
The checker validates that candidate before native emission; rejection discards
the whole candidate. Interpretation, authority reports and IR output retain the
original. Differential cases compare optimized native behavior with that original.
Copied instructions retain their original file, line and column, including traps.
A sealed type's member is expanded only into members of the same sealed types;
elsewhere its call stays, because the copied body would need representation access.

A recheck may retain an original body's admission only when its exact body and
shared type/destructor/signature/ownership-contract graph retain their proof
identity. Changed bodies are checked. Stored prior proofs additionally bind
the exact producer and authenticated input/output domain; a decoded payload
or a structural-review digest is not admission authority.

Identity-addressed source transactions, bounded checked comparisons, type
representation identities and diagnostic-preserving gate closures are specified
in [structural operations](structure.md). They preserve the single checked-IR
boundary. Whole-program review equality erases diagnostic labels/positions;
execution reuse still binds exact image, runner and closed input/output contract.
Authenticated transfer-only child entry, stable capability slots and the sealed executable identity contract are specified in [child images](child-image.md). Their manifest is derived from CheckedProgram, never from producer annotations.

## Isolated workers and immutable regions

`image`, `channel`, `worker` and `read_region` are opaque affine IR kinds,
not integer/aggregate aliases, Copy or Data. Their owners can inhabit owned
containers; views of them obey the ordinary checker loan rules. There is no
cross-thread Send/Sync rule or shared mutable address space. Parallel execution
uses separate processes and heaps; the only shared mapping is immutable.

An ordinary Image grant is `--grant name=CHILD_ELF --image-key KEY`. The driver
authenticates the exact compiler producer, ELF bytes and canonical child
manifest, snapshots/seals the admitted descriptor, then embeds those exact bytes
and identities in the parent. Only a manifest with one owned Channel slot is
accepted by this runtime form. No World, root, listener, clock or ambient stream
is silently granted to the worker. Normal entry acquisition cannot construct
Channel, Worker or ReadRegion, and arbitrary File bytes cannot become Image.
The producer key must remain outside every read grant, including hardlink aliases;
runtime-grant overlap exclusion is a documented pending provisioning check.

The parent's report names each image digest and manifest identity, its exact
entry slot and attached lifetime. Entry authority is distinct from later moved
File messages. A Channel permits byte messages and explicitly received File
values; it does not prove that the worker forever holds only its initial slot.
Both IR bodies and implicit drops contribute reachable operations to the report.

All deadlines below are unsigned 64-bit absolute monotonic nanoseconds. The
caller supplies them; progress never extends them. These are separate from
ForeignSession's duration arguments. In this table `R<T>` means structural
`Result<T,i64>`; errors are positive Linux errno.

| Intrinsic | Checked signature |
| --- | --- |
| `image_spawn` | `(&mut image, usize deadline) -> R<worker>` |
| `image_buffer` | `(&mut image, &[u8]) -> R<file>` |
| `channel_send worker_send` | `(&mut channel/worker, &[u8], usize deadline) -> R<usize>` |
| `channel_receive worker_receive` | `(&mut channel/worker, &mut [u8], usize deadline) -> R<usize>` |
| `channel_send_file worker_send_file` | `(&mut channel/worker, file, usize deadline) -> R<()>` |
| `channel_receive_file worker_receive_file` | `(&mut channel/worker, usize deadline) -> R<file>` |
| `worker_wait` | `(&mut worker, usize deadline) -> R<i64>` |
| `worker_terminate` | `(&mut worker) -> R<()>` |
| `worker_result` | `(&mut worker) -> R<read_file>` |
| `file_map_readonly` | `(&mut file) -> R<read_region>` |
| `read_region_bytes read_region_len` | `(&read_region) -> &[u8]` or `usize` |

Spawn creates a private message endpoint and result channel and executes the
same sealed image descriptor. Its deadline covers the pre-exec handshake.
Parent-death SIGKILL plus a post-install parent identity check close the startup
race; unrelated descriptors are closed at exec. Worker drop kills, reaps and
closes its resources. There is no detached operation. Wait retains the actual
exit code or 128+signal for repeat queries; a wait timeout kills/reaps and returns
ETIMEDOUT while retaining that status. Terminate kills/reaps and retains the
actual status. Result returns a fresh readonly result-file view after wait or
terminate has reaped the child (EBUSY until then, even if the OS child exited). A trap ends that worker; interpretation/location of its
private result record is a caller/library decision bound to its admitted image.

Messages are nonempty kernel packets. Send preserves a packet boundary; receive
returns the packet length and changes only that prefix on success. An empty
buffer is EINVAL, oversized packets or unexpected ancillary data reject, and any error leaves
the caller's buffer unchanged. EOF is zero. Descriptor messages accept exactly
one File and reject malformed, extra or truncated ancillary data while closing
received descriptors. A sent File is consumed even when the operation fails;
the sender cannot reuse that value. Explicit duplicates made beforehand remain
separate owners of the same kernel object. No Directory, Listener, Image or
other capability kind can currently travel in a message.

Image.buffer copies bytes once into anonymous storage and permanently seals
write/grow/shrink/seal changes. File.map_readonly requires all four seals, retains
its own descriptor and maps PROT_READ; an unsealed file returns EINVAL without
consuming it. Empty regions are valid. Mapping lifetime does not depend on the
original File or another map. ReadRegion.bytes derives a shared view tied to
that region owner, including the exact interpreter extent; mutable conversion,
owner drop/move while viewed and false static-return metadata reject from IR
alone. Region drop unmaps/closes once. Existing writable File aliases cannot
write or resize sealed storage. The typed view here is a byte slice, not an
unchecked cast to a foreign object layout.

Byte framing is still a library convention. A common std::workers codec avoids
duplicated encoding in its specimens, but does not supply semantic message
identity or generated arbitrary typed codecs. The pending compiler handoff is
`tests/diagnostics/programs_semantic_message_identity.vva`. General capability
messages, structured typed shared views and in-process mutable threads remain
unsupported. The process pool handoff is
`tests/diagnostics/programs_compiler_pool_adoption.vva`; checked-unit serialization
and separate heaps are real adoption costs.

std::workers::ordered_map uses one in-flight job per owned worker, returns input
order only after all replies and successful joins, and drops workers on error.
Its explicit event history is checked by std::process_model; deterministic
seeded histories explore protocol interleavings, not native scheduling or
thread races. Durable publication belongs to the sole parent storage owner:
write a private file, sync it, rename, then sync the directory. The retained
pool publication specimen checks complete old/new results under parent kills;
that is process-kill atomicity, not a sudden-power-loss experiment.


## Residual instruction report

`velvalia residual SOURCE_OR_IR --entry FUNCTION` lists instruction traps and
function specification guards in
any checked function's call and owned-cleanup closure, using the existing
`authority::relations` graph. Arguments are already supplied. Executable entries
start after grant acquisition, before the first user instruction. Grant failures,
including an explicitly granted native profiling prefix, belong to a separate
pre-entry execution phase. They are not synthetic IR sites.

Contract sites use `requires:N` or `ensures:N`, with separate clause origins and
their own source coordinates. They never masquerade as instruction indices.
The witness matches their exact code, location and fixed message.

The report is untrusted metadata. It changes no IR or native code and confers no
checked judgment of trap freedom or functional correctness. The raw inventory
follows both branches and all loop edges. The residual inventory marks a raw row
discharged when the checker's control flow excludes its exact instruction.
Branch refinement requires a matching Boolean literal at the sole predecessor
of the consuming branch. No source exhaustiveness or diagnostic message enters
this decision. A postcondition row is discharged when every normal return is
excluded. Calls and owned cleanup retain the original conservative closure.
The checker also supplies bounds evidence for an exact single-index read or
shared borrow on an immutable slice descriptor. A checked guard relates
the current index to a length observed on that descriptor. Writes and
consumption clear affected facts. A join retains facts common to its
incoming states. A loop boundary retains only order between exact shared slice
parameter extents whose descriptors can never be overwritten or addressed.
Equality of observed lengths supplies both weak orders. An index below one
extent is also below a second extent at least as long as the first.
A projected copy of an immutable slice descriptor starts with its own extent.
A strict bound below a checked `usize` proves an exact checked addition
of one to the current value. The proof can use either a live immutable slice
length or another current `usize` value. Slice access still requires the
extent of its own descriptor.
A checked unsigned 64-bit guard can establish ordering or a literal bound
on the current operand. Subtraction needs an ordered pair. Addition and
multiplication need representable results at both operand maxima. Division
and remainder need a positive divisor. A shift needs an amount below the
operand width. These facts apply to one instruction in the original checked
body and follow the same write, transfer and join rules as the slice facts.
The normal edge of checked unsigned addition, subtraction or multiplication
can supply a result interval for the destination. A direct assignment carries
that numerical bound to its destination after clearing old facts. The proof
interprets an admitted 64-bit unsigned integer literal using its entire bit
pattern.
For a shared half-open view of an immutable slice, the checker can prove
that the endpoints are ordered and the end is at most the exact slice
length. A live exact shared reborrow or copy retains that length. Creating
a narrower view gives the result a different extent.

For a closed sealed byte cursor, the checker replays the constructor and every
function that can construct or write its exact two-field representation. The
input is an already supplied immutable byte slice. Construction starts at zero.
Every normal exit from a transition preserves the original input loan and a
position between zero and its length, inclusive. Replay follows the checked
instruction edges and checks arithmetic, shifts and byte or subrange access.
An unmodeled write, call, escape or custom cleanup prevents discharge. Replay
refusal or exhausted proof fuel leaves the obligations in the report.
`cursor-invariant` gives the checked representation's type index. Its
`cursor-site` rows give the same type index and the exact function and
instruction indices where the representation can be produced or changed.

The table below comes from the language-trap paths in `interpreter.vva`,
`interpreter/scalar.vva` and `interpreter/io.vva`. Invariant errors from malformed
unchecked IR are outside this checked-program contract. Allocation and stack
exhaustion are named exclusions; allocation includes allocation/borrow identity
representation exhaustion in the interpreter.

| Instruction or kind | Report class | Trap condition |
| --- | --- | --- |
| `requires` clause | `precondition` | False predicate before body instructions (R0009). |
| `ensures` clause | `postcondition` | False predicate on a reachable normal return (R0010). |
| `trap` | `explicit-trap` | Every explicit message, including producer fallback messages; text grants no authority. |
| Integer `unary -` | `checked-arithmetic` | Negation overflow. |
| Integer `binary +`, `-`, `*` | `checked-arithmetic` | Checked integer result is unrepresentable. |
| Integer `binary /`, `%` | `division-remainder` | Zero divisor, or signed minimum divided/reduced by -1. |
| Integer `binary <<`, `>>` | `shift` | Amount outside the type width, including a negative signed amount. |
| Indexed `read`, `borrow`, `slice-borrow`, `view-range`, `assign`, `drop`, `drop-if`, `tag-test-place` | `index-bounds` | Any index projection fails during place resolution. |
| `view-range` | `range-bounds` | Reversed/out-of-bounds range or unrepresentable inclusive endpoint. |
| `view-range` on text | `utf8-boundary` | An endpoint is not a UTF-8 character boundary. |
| Intrinsic `disjoint_mut` | `index-bounds` | Equal or out-of-bounds element indices (R0003). |
| Intrinsic `assert` | `assert` | False condition. |
| Intrinsics `world_arg_len`, `world_arg_copy` | `argument-bounds` | Invocation argument index is out of bounds. |
| Intrinsics `stdout_write`, `stderr_write` | `host-write` | A strict output write fails. Other fallible host operations return error values. |
| `call`; owned `drop` and `drop-if` | Follow callee/destructor instructions | The authority graph supplies edges; do not count a call again as a trap site. Structural host-handle cleanup itself returns no language trap. |
| `text`, `int`, `float`, `unit`, `array`, `struct`, `variant`, `discriminant`; non-indexed place operations; remaining unary/binary operations; `if`, `else`, `end`, `loop`, `break`, `continue`, depth-selecting transfers, `return`; remaining intrinsics | None outside resource exclusions and followed cleanup/calls | Wrapping, bitwise and floating arithmetic, comparisons and casts add no language trap. Invalid UTF-8/character construction, empty-vector pop and a refused refcell acquisition return values. |

Rows count instruction/class pairs: one instruction may contribute several
classes, but multiple index projections contribute one index class. `kind` rows
give raw and residual counts. `function` rows give the current index, quoted name
and whether its closure is nonempty before/after the discount. `site` rows give
function/instruction indices, class, disposition, file index, line, column,
quoted path and, for explicit traps, the message. Coordinates describe this
input only and are not persistent site identities.

The tag discount marks an explicit trap `discharged` only when false branches
of direct tag tests on one unchanged enum place exclude every variant. An
immediately preceding tag test with an immutable Boolean result supplies the
fact. Writes, moves, borrows, calls, intrinsics, joins and loop boundaries forget
facts, even when unrelated. False branches use the state from before their
condition, never the true arm's mutations. The trap remains in IR and native code.

In a program with [sealed invariants](#mutable-sealed-invariants), the report can
also discount a single shared-slice index and an integer increment by one. The
checker records these proofs at exact instructions after joining the incoming
states. The index must be strictly below the length of the same resolved slice
descriptor. The increment needs a strict upper bound at its integer width.
Writes to a dependency invalidate the corresponding fact. Both engines retain
their runtime checks. The [Reader control](../tests/fixtures/invariant_reader.vva)
exercises the successful read, the end-of-input exit and the residual index
without a strict bound. Run `bash tools/invariant-reader-test.sh COMPILER`.

The ordinary test batch matches observed trap diagnostics to residual instructions
in each engine's exact checked selection, including rechecked inlining. Its
`--stats` reports instruction matches, pre-entry cases and excluded resources.
Matching uses file/line plus class and complete explicit-trap message; several
instructions may share a line. Fresh execution is needed: reused observations do
not rerun this witness. These finite checks falsify errors; they prove no universal
property.
