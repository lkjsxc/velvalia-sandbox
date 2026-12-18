#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { printf 'usage: %s COMPILER\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
passing=tests/conformance/pass/lending_callables
refused=tests/conformance/fail/lending_callables
items=tests/conformance/fail/function_items
mkdir -p target
work=$(mktemp -d "$PWD/target/lending-callables.XXXXXX")
trap 'rm -rf -- "$work"' EXIT

expect_refusal() {
    local input=$1 expected=$2 actual status=0
    shift 2
    "$compiler" check "$input" --no-store "$@" > "$work/output" 2> "$work/error" || status=$?
    IFS= read -r actual < "$work/error" || true
    if [[ $status != 1 || $actual != "$input:$expected" ]]; then
        cat "$work/error" >&2
        printf 'FAIL %s expected status 1 and %s, got status %s\n' "$input" "$expected" "$status" >&2
        exit 1
    fi
}

for mode in off on; do
    source_args=(--library-dir library --debug-assertions "$mode")
    while IFS='|' read -r name expected; do
        expect_refusal "$refused/$name.vva" "$expected" "${source_args[@]}"
        if [[ $name == local ]]; then
            grep -Fqx "$refused/local.vva:2:9: E_BORROW returned view differs from its declared source" "$work/error"
        fi
    done <<'CASES'
01-hrtb-associated|10:6: E_UNSUPPORTED regional trait arguments require independent trait parameters and no associated members or supertraits
03-lending-family|3:15: E_UNSUPPORTED associated family lifetime and const parameters require a separate source contract
05-opaque-method|3:25: E_UNSUPPORTED impl Trait in trait method results requires an associated opaque contract and is not implemented yet
13-heap-view|3:35: E_BORROW views cannot be stored in Box, Vec, or owned arrays; help: store an owned String/value or an owner index, and keep views in locals or view structs
14-private-record|8:18: E_PRIVACY field ticket::Ticket::serial is private
16-provider-macro|4:5: E_UNSUPPORTED_MACRO unsupported macro: atom!; no visible declarative definition
18-ambient-clock|2:23: E_CAPABILITY `std::time::Instant` is unavailable; help: this capability is not implemented; pass required values explicitly
capture|8:10: E_BORROW returned view differs from its declared source
erased_result|2:13: E_TYPE borrowed callable requires sized parameters and an owned result
escape|2:1: E_BORROW local conflicts with shared borrow held by $ (created at 4:7)
exclusive_twice|5:19: E_BORROW a conflicts with exclusive borrow held by left (created at 4:18)
fixed_input|4:5: E_TRAIT fixed-region callable does not establish a fresh higher-ranked input
heap|3:22: E_BORROW views cannot be stored in Box, Vec, or owned arrays; help: store an owned String/value or an owner index, and keep views in locals or view structs
local|4:28: E_BORROW local conflicts with shared borrow held by $ (created at 4:49)
once_result|2:12: E_UNSUPPORTED higher-ranked callable lifetime must occur once on a direct input reference
outlives_binder|2:18: E_UNSUPPORTED unsupported construct: outlives bounds on higher-ranked lifetime parameters
static_closure|3:9: E_UNSUPPORTED static return origins are unsupported for lending callables
static_result|2:35: E_UNSUPPORTED static lifetime constraints are implemented only for wholly static function outputs
struct_result|3:12: E_UNSUPPORTED higher-ranked callable lifetime must occur on one direct input and optionally its direct result
tied_inputs|2:12: E_UNSUPPORTED higher-ranked callable lifetime must occur on one direct input and optionally its direct result
tuple_result|2:12: E_UNSUPPORTED higher-ranked callable lifetime must occur on one direct input and optionally its direct result
two_binders|2:20: E_UNSUPPORTED unsupported construct: multiple higher-ranked lifetime parameters
CASES

    while IFS='|' read -r name location; do
        expect_refusal "$items/$name.vva" "$location: E_TYPE type mismatch: expected i64, found u8; help: make the expression and its declared context use the same type" "${source_args[@]}"
    done <<'CASES'
bound_argument|5:30
bound_borrowed_argument|7:10
bound_method_argument|8:39
CASES
    while IFS='|' read -r name expected; do
        expect_refusal "$items/$name.vva" "$expected" "${source_args[@]}"
        # The generic body already detects this conflict on its own. Check
        # that the caller also got past the old blanket item refusal.
        if [[ $name == named_exclusive_overlap ]] && grep -Eq 'named function item has a fixed input region|returned view differs from its declared source' "$work/error"; then
            cat "$work/error" >&2
            exit 1
        fi
    done <<'CASES'
generic_loan_escape|4:1: E_BORROW local conflicts with shared borrow held by the result of `lend` (created at 7:10)
generic_static_input|2:20: E_UNSUPPORTED static lifetime constraints are implemented only for wholly static function outputs
named_abstract|5:16: E_BORROW named item input needs a concrete view-free referent
named_alias|6:16: E_BORROW named function item has a fixed input region
named_bound|5:16: E_BORROW named function item has a fixed input region
named_escape|4:1: E_BORROW local conflicts with shared borrow held by the result of `lend` (created at 7:10)
named_exclusive_overlap|7:19: E_BORROW a conflicts with exclusive borrow held by left (created at 6:18)
named_explicit|5:16: E_BORROW a fresh function item lifetime cannot be supplied explicitly
named_fixed_helper|6:37: E_BORROW reference origin does not outlive named local region 'x (annotation at 6:5)
named_method|8:16: E_TYPE unknown value Value::read
named_nested|7:16: E_BORROW named item input needs a concrete view-free referent
named_outlives|5:16: E_BORROW named function item has a fixed input region
named_result_aggregate|5:16: E_BORROW named item result must be owned or borrow its one input
named_result_only|5:9: E_BORROW returned view differs from its declared source
named_static_body|5:9: E_UNSUPPORTED static return origins are unsupported for lending callables
named_tied|5:16: E_BORROW named function item has a fixed input region
CASES

    for source in "$passing"/*.vva tests/conformance/pass/function_items/{generic_lending,generic_named_input,named_*}.vva; do
        ir=$work/${source##*/}ir
        "$compiler" ir "$source" "${source_args[@]}" --entry probe --no-store > "$ir"
        "$compiler" check "$ir" --no-store
        "$compiler" ir "$ir" --no-store | cmp "$ir" -
        for engine in native interpreter; do
            from_source=$("$compiler" run "$source" "${source_args[@]}" --entry probe --engine "$engine" --no-store)
            from_ir=$("$compiler" run "$ir" --entry probe --engine "$engine" --no-store)
            if [[ $from_source != 42 || $from_ir != "$from_source" ]]; then
                printf 'FAIL %s %s source value %s, IR value %s\n' "$source" "$engine" "$from_source" "$from_ir" >&2
                exit 1
            fi
        done
    done
    grep -Fqx 'return-leaf 0 exact 1' "$work/02-hrtb-return.vvair"
    grep -Fqx 'return-leaf 0 bound 1' "$work/27-hrtb-slice.vvair"
    grep -Fqx 'return-leaf 0 exact 2' "$work/alpha_equivalent.vvair"
    # An array element borrows its input but is not the whole input.
    grep -Fqx 'return-leaf 0 bound 1' "$work/named_elision.vvair"

    # A named lifetime must keep the argument's origin across the empty
    # function-item environment. Replacing it with the receiver must fail.
    for name in named_lending named_exclusive; do
        mutant=$work/$name-receiver.vvair
        awk '
            /^fn / { item = ($2 ~ /^"\$fn-item:.*:Fn"$/) }
            /^endfn$/ { item = 0 }
            item && $0 == "return-leaf 0 exact 1" {
                $0 = "return-leaf 0 exact 0"
                changes++
            }
            { print }
            END { if (changes != 1) exit 1 }
        ' "$work/$name.vvair" > "$mutant"
        expect_refusal "$mutant" '1:1: E_BORROW invalid returned-view source contract'
    done

    # Mutate only the concrete closure body contract, and pass each new file
    # straight to the checker. No source producer participates in admission.
    original=$work/26-hrtb-exclusive.vvair
    for contract in 'exact 0' static; do
        mutant=$work/contract-${contract%% *}.vvair
        awk -v contract="$contract" '
            /^fn "\$closure:[^" ]+" / { closure = ($2 !~ /:FnMut"$/) }
            /^endfn$/ { closure = 0 }
            closure && $0 == "return-leaf 0 exact 1" {
                $0 = "return-leaf 0 " contract
                changes++
            }
            { print }
            END { if (changes != 1) exit 1 }
        ' "$original" > "$mutant"
        expect_refusal "$mutant" '1:1: E_BORROW invalid returned-view source contract'
    done
    mutant=$work/exclusive-overlap.vvair
    awk '
        $0 == "@8:19 borrow 10 mut 4" { $0 = "@8:19 borrow 10 mut 2"; changes++ }
        { print }
        END { if (changes != 1) exit 1 }
    ' "$original" > "$mutant"
    expect_refusal "$mutant" '8:19: E_BORROW a conflicts with exclusive borrow held by left (created at 7:18)'
    printf 'ok lending callables debug=%s\n' "$mode"
done

# A restored item must retain its argument's origin. Edit each side of
# the call without changing the declarations or moving the other body.
umask 077
mkdir "$work/source" "$work/store"
head -c 32 /dev/urandom > "$work/key"
cat > "$work/valid.vva" <<'SOURCE'
fn lend<'x>(input: &'x i64) -> &'x i64 {
    let local = 1i64;
    let spare = &local;
    input
}
fn pass<'a>(input: &'a i64) -> &'a i64 {
    let local = 2i64;
    let spare = &local;
    let item = lend;
    item(input)
}
pub fn probe() -> i64 { *pass(&42i64) }
SOURCE
build=(build main.vva --source-dir "$work/source" --library-dir library -o "$work/image")
store=(--store "$work/store" --store-key "$work/key")
sed 's/42i64/41i64/' "$work/valid.vva" > "$work/source/main.vva"
"$compiler" "${build[@]}" "${store[@]}"
cp "$work/valid.vva" "$work/source/main.vva"
"$compiler" "${build[@]}" "${store[@]}" --stats 2> "$work/stats"
grep -Eq '"front_reused":[1-9]' "$work/stats" || { cat "$work/stats" >&2; exit 1; }
cp "$work/image" "$work/prior"
"$compiler" "${build[@]}" --no-store
cmp "$work/prior" "$work/image"
for edit in 's/item(input)/item(spare)/' 's/^    input$/    spare/'; do
    sed "$edit" "$work/valid.vva" > "$work/source/main.vva"
    for route in warm cold; do
        args=("${store[@]}")
        if [[ $route == cold ]]; then args=(--no-store); fi
        status=0
        "$compiler" "${build[@]}" "${args[@]}" 2> "$work/$route" || status=$?
        if [[ $status != 1 ]] || ! grep -Fq 'E_BORROW' "$work/$route"; then
            cat "$work/$route" >&2
            printf 'FAIL %s item edit %s, expected a borrow refusal\n' "$route" "$edit" >&2
            exit 1
        fi
        cmp "$work/prior" "$work/image"
    done
    cmp "$work/warm" "$work/cold"
done
printf 'ok lending item edits preserve the prior executable\n'
