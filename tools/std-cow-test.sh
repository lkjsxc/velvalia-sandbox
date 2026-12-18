#!/usr/bin/env bash
# Ordinary borrowing/collection values, serialized IR, and exact misuse owners.
set -euo pipefail
usage() { printf 'usage: %s COMPILER [RUSTC]\n' "$0" >&2; exit 2; }
[[ $# == 1 || $# == 2 ]] || usage
cd "$(dirname "$0")/.."
compiler=$(realpath -- "$1")
[[ -f $compiler && -x $compiler ]] || usage
witness=
if [[ $# == 2 ]]; then
    witness=$(command -v -- "$2")
    # Keep rustup-style executable names: following their symlink changes argv[0].
    witness=$(realpath -s -- "$witness")
    [[ -f $witness && -x $witness ]] || usage
fi
library=$PWD/library
mkdir -p target
umask 077
work=$(mktemp -d "$PWD/target/std-cow.XXXXXX")
started_ns=$(date +%s%N)
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        [[ ! -s $work/error ]] || tail -n 30 "$work/error" >&2
    fi
    if [[ ${VELVALIA_STD_COW_KEEP:-0} == 1 ]]; then
        printf 'retained_fixture=%s\n' "$work" >&2
    else
        rm -rf -- "$work"
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'std-cow: %s\n' "$*" >&2; exit 1; }
suites=(tests/conformance/std_cow tests/conformance/std_collections)
sources=()
for suite in "${suites[@]}"; do
    found=("$suite"/*.vva)
    [[ -f ${found[0]} ]] || fail "missing cases in $suite"
    sources+=("${found[@]}")
done
exports=0 ir_values=0 refusals=0 rust_suites=0

expected_output() {
    local expectation=$1 hex index
    case $expectation in
        'value '*) printf '%s\n' "${expectation#value }" > "$work/expected" ;;
        output|'output '*)
            hex=${expectation#output}
            hex=${hex# }
            [[ $hex =~ ^([[:xdigit:]]{2})*$ ]] || fail 'malformed expected output hex'
            : > "$work/expected"
            for ((index = 0; index < ${#hex}; index += 2)); do
                printf '%b' "\\x${hex:index:2}" >> "$work/expected"
            done
            ;;
        unit) : > "$work/expected" ;;
        *) fail "unsupported accepted-case expectation: $expectation" ;;
    esac
}
exact_refusal() {
    local source=$1 expected=$2 mode=$3 status=0 primary
    "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" \
        --no-store > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "$source/$mode refusal status/output"
    IFS= read -r primary < "$work/error" || fail "$source/$mode missing diagnostic"
    [[ $primary == "$expected" ]] || fail "$source/$mode changed exact primary diagnostic; expected: $expected"
    [[ $(wc -l < "$work/error") == 2 ]] || fail "$source/$mode unexpected diagnostic population"
    grep -Fq -- "$source:1:1: E_BLOCKED remaining semantic analysis:" "$work/error" \
        || fail "$source/$mode missing dependent IR refusal"
    cp "$work/error" "$work/$(basename "$source").$mode.refusal"
    refusals=$((refusals + 1))
}

# The existing witness driver owns the source adapters, output oracle, and
# Rust verdict checks. Only the optimization setting differs between these
# optional external producers; required verification never invokes Rust.
if [[ -n $witness ]]; then
    for optimization in 0 3; do
        {
            printf '#!/usr/bin/env bash\nset -euo pipefail\n'
            printf 'arguments=()\nfor argument in "$@"; do\n'
            printf '    if [[ $argument == opt-level=* ]]; then argument=opt-level=%s; fi\n' "$optimization"
            printf '    arguments+=("$argument")\ndone\n'
            printf 'exec %q "${arguments[@]}"\n' "$witness"
        } > "$work/rustc-$optimization"
        chmod 700 "$work/rustc-$optimization"
    done
fi

for mode in off on; do
    for suite in "${suites[@]}"; do
        "$compiler" test "$suite" --library-dir "$library" --debug-assertions "$mode" \
            --jobs 1 --no-store > "$work/output" 2> "$work/error" || fail "$suite/$mode source suite"
        cat "$work/output"
    done
    for source in "${sources[@]}"; do
        expectation=$(sed -n 's|^// expect: ||p' "$source")
        case $expectation in 'reject '*) continue ;; esac
        [[ -n $expectation ]] || fail "$source missing expectation"
        expected_output "$expectation"
        entry=$(sed -n 's|^// entry: ||p' "$source")
        entry_flags=()
        [[ -z $entry ]] || entry_flags=(--entry "$entry")
        name=$(basename "$(dirname "$source")").$(basename "$source" .vva).$mode
        ir=$work/$name.vvair
        "$compiler" ir "$source" --library-dir "$library" --debug-assertions "$mode" \
            --no-store "${entry_flags[@]}" -o "$ir" > "$work/output" 2> "$work/error" \
            || fail "$source/$mode IR export"
        [[ -s $ir && ! -s $work/output && ! -s $work/error ]] || fail "$source/$mode IR export streams/artifact"
        exports=$((exports + 1))
        for engine in native interpreter; do
            "$compiler" run "$ir" --engine "$engine" --no-store "${entry_flags[@]}" \
                > "$work/output" 2> "$work/error" || fail "$source/$mode/$engine IR execution"
            [[ ! -s $work/error ]] || fail "$source/$mode/$engine unexpected stderr"
            if ! cmp -s "$work/expected" "$work/output"; then
                printf 'expected bytes:\n' >&2
                od -An -v -tx1 "$work/expected" >&2
                printf 'actual bytes:\n' >&2
                od -An -v -tx1 "$work/output" >&2
                fail "$source/$mode/$engine IR output"
            fi
            ir_values=$((ir_values + 1))
        done
    done
    collection=tests/conformance/std_collections
    exact_refusal "$collection/deque_borrow_conflict.vva" \
        "$collection/deque_borrow_conflict.vva:8:5: E_BORROW deque conflicts with shared borrow held by value (created at 7:17)" "$mode"
    exact_refusal "$collection/deque_heap_view.vva" \
        "$library/vec_deque.vva:7:12: E_BORROW views cannot be stored in Box, Vec, or owned arrays; help: store an owned String/value or an owner index, and keep views in locals or view structs" "$mode"
    exact_refusal "$collection/rev_owner_drop.vva" \
        "$collection/rev_owner_drop.vva:8:10: E_BORROW values conflicts with shared borrow held by value (created at 6:17)" "$mode"
    exact_refusal "$collection/rev_requires_both_ends.vva" \
        "$library/iter.vva:649:6: E_TRAIT Forward does not implement \$std::iter::DoubleEndedIterator" "$mode"
    cow=tests/conformance/std_cow
    exact_refusal "$cow/reject_borrow_escape.vva" \
        "$cow/reject_borrow_escape.vva:5:17: E_UNSUPPORTED mixed static and dynamic result constraints need reference-leaf contracts" "$mode"
    exact_refusal "$cow/reject_clone_without_bound.vva" \
        "$cow/reject_clone_without_bound.vva:8:35: E_TRAIT NoClone does not implement \$std::borrow::ToOwned" "$mode"
    exact_refusal "$cow/reject_from_escape.vva" \
        "$cow/reject_from_escape.vva:4:1: E_BORROW returned view differs from its declared source" "$mode"
    exact_refusal "$cow/reject_owned_after_move.vva" \
        "$cow/reject_owned_after_move.vva:8:5: E_MOVE value is uninitialized or moved on a reachable path" "$mode"
    exact_refusal "$cow/reject_owned_mismatch.vva" \
        "$cow/reject_owned_mismatch.vva:7:31: E_TYPE variant field 0 type differs" "$mode"
    exact_refusal "$cow/reject_intrinsic_vec_import.vva" \
        "$cow/reject_intrinsic_vec_import.vva:3:1: E_UNSUPPORTED import aliases for intrinsic types or functions are not implemented" "$mode"
    exact_refusal "$cow/reject_shared_mutation.vva" \
        "$cow/reject_shared_mutation.vva:8:5: E_BORROW assignment through an immutable place" "$mode"
    if [[ -n $witness ]]; then
        for optimization in 0 3; do
            for suite in "${suites[@]}"; do
                "$compiler" test "$suite" --library-dir "$library" --debug-assertions "$mode" \
                    --witness "$work/rustc-$optimization" --jobs 1 --no-store \
                    > "$work/output" 2> "$work/error" || fail "$suite/$mode/Rust-opt$optimization"
                cat "$work/output"
                rust_suites=$((rust_suites + 1))
            done
        done
    fi
done
elapsed_ns=$(( $(date +%s%N) - started_ns ))
elapsed=$(awk -v ns="$elapsed_ns" 'BEGIN { printf "%.3f", ns / 1000000000 }')
printf 'ok std-cow: %d source cases in both debug modes; %d IR exports, %d native/interpreter IR values; %d exact refusals; %d optional Rust suites (%s s)\n' \
    "${#sources[@]}" "$exports" "$ir_values" "$refusals" "$rust_suites" "$elapsed"
