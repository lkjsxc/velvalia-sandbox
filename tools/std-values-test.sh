#!/usr/bin/env bash
# Inert std values, serialized IR, and exact ambient-capability refusals.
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
work=$(mktemp -d "$PWD/target/std-values.XXXXXX")
cp -- "$compiler" "$work/compiler"
compiler=$work/compiler
started_ns=$(date +%s%N)
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        [[ ! -s $work/error ]] || tail -n 30 "$work/error" >&2
    fi
    if [[ ${VELVALIA_STD_VALUES_KEEP:-0} == 1 ]]; then
        printf 'retained_fixture=%s\n' "$work" >&2
    else
        rm -rf -- "$work"
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'std-values: %s\n' "$*" >&2; exit 1; }
suites=(tests/conformance/std_values)
sources=()
for suite in "${suites[@]}"; do
    found=("$suite"/*.vva)
    [[ -f ${found[0]} ]] || fail "missing cases in $suite"
    sources+=("${found[@]}")
done
exports=0 ir_values=0 ir_traps=0 refusals=0 rust_suites=0 authority_checks=0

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
        unit|'trap '*) : > "$work/expected" ;;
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
    # Parser-owned capability refusals retain their recovery catalog; semantic
    # refusals retain the dependent-IR line. Neither may hide another error.
    if tail -n +2 "$work/error" | grep -E ": E_[A-Z_]+ " | grep -v ": E_BLOCKED "; then
        fail "$source/$mode unexpected secondary error"
    fi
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
    for source in tests/conformance/std_values/namespaces.vva tests/conformance/std_values/io_slice.vva; do
        "$compiler" authority "$source" --library-dir "$library" --debug-assertions "$mode" \
            --no-store --entry probe > "$work/authority" 2> "$work/error" \
            || fail "$source/$mode authority query"
        [[ ! -s $work/error ]] || fail "$source/$mode authority stderr"
        awk '
            /^declared authority:$/ {
                if (getline <= 0 || $0 != "  none") exit 1
                declared++
            }
            /^reachable operations .*:$/ {
                if (getline <= 0 || $0 != "  none") exit 1
                operations++
            }
            END { if (declared != 1 || operations != 1) exit 1 }
        ' "$work/authority" || fail "$source/$mode unexpected authority"
        authority_checks=$((authority_checks + 1))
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
            status=0
            "$compiler" run "$ir" --engine "$engine" --no-store "${entry_flags[@]}" \
                > "$work/output" 2> "$work/error" || status=$?
            if [[ $expectation == 'trap '* ]]; then
                [[ $status == 1 && ! -s $work/output ]] || fail "$source/$mode/$engine trap status/output"
                code=$(sed -nE 's/^.*: (R[0-9]{4}) .*/\1/p' "$work/error")
                [[ $code =~ ^R[0-9]{4}$ && $(wc -l < "$work/error") == 1 ]] || fail "$source/$mode/$engine located trap"
                if ((10#${code#R} >= 16)); then code=R0004; fi
                [[ $code == "${expectation#trap }" ]] || fail "$source/$mode/$engine trap code"
                message=$(sed -n 's|^// runtime-message: ||p' "$source")
                [[ -n $message && $(< "$work/error") == *" $message" ]] || fail "$source/$mode/$engine trap message"
                ir_traps=$((ir_traps + 1))
                continue
            fi
            [[ $status == 0 && ! -s $work/error ]] || fail "$source/$mode/$engine IR execution/stderr"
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
    for source in "${sources[@]}"; do
        expectation=$(sed -n 's|^// expect: ||p' "$source")
        [[ $expectation == 'reject '* ]] || continue
        expected=$(sed -n 's|^// exact: ||p' "$source")
        [[ -n $expected ]] || fail "$source missing exact primary diagnostic"
        expected=${expected//\$SOURCE/$source}
        expected=${expected//\$LIBRARY/$library}
        exact_refusal "$source" "$expected" "$mode"
    done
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
printf 'ok std-values: %d source cases in both debug modes; %d IR exports, %d native/interpreter IR values, %d located IR traps; %d exact refusals; %d authority-free closures; %d optional Rust suites (%s s)\n' \
    "${#sources[@]}" "$exports" "$ir_values" "$ir_traps" "$refusals" "$authority_checks" "$rust_suites" "$elapsed"
