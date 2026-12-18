#!/usr/bin/env bash
# Wide source values, selected overflow modes, direct IR, and independent model.
# The required stage has no Rust or Node dependency; Rust is an optional witness.
set -euo pipefail
usage() { printf 'usage: %s COMPILER [RUSTC]\n' "$0" >&2; exit 2; }
[[ $# == 1 || $# == 2 ]] || usage
cd "$(dirname "$0")/.."
compiler=$(realpath -- "$1")
[[ -x $compiler ]] || usage
witness=
if [[ $# == 2 ]]; then
    witness=$(command -v -- "$2")
    witness=$(realpath -s -- "$witness")
    [[ -x $witness ]] || usage
fi
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/wide-scalars.XXXXXX")
cp -- "$compiler" "$work/compiler"
compiler=$work/compiler
started_ns=$(date +%s%N)
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)) && [[ -s $work/error ]]; then
        sed '/^VELVALIA_ITEMS /d' "$work/error" | head -n 25 >&2 || true
    fi
    if [[ ${VELVALIA_WIDE_SCALARS_KEEP:-0} == 1 ]]; then
        printf 'retained_fixture=%s\n' "$work" >&2
    else
        rm -rf -- "$work"
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'wide-scalars: %s\n' "$*" >&2; exit 1; }
base_sources=(tests/conformance/wide_scalars/*.vva)
mode_inputs=(tests/fixtures/wide_scalars/modes/*.vva)
refusal_inputs=(tests/fixtures/wide_scalars/refusals/*.vva)
[[ -f ${base_sources[0]} && -f ${mode_inputs[0]} && -f ${refusal_inputs[0]} ]] || fail 'missing scalar matrix'
exports=0 ir_values=0 ir_traps=0 refusals=0 rust_suites=0 rust_verdicts=0

exact_refusal() {
    local source=$1 expected=$2 mode=$3 status=0 primary
    local flags=()
    [[ $source == *.vvair ]] || flags=(--library-dir "$library" --debug-assertions "$mode")
    "$compiler" check "$source" "${flags[@]}" --no-store > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "$source/$mode refusal status/output"
    IFS= read -r primary < "$work/error" || fail "$source/$mode missing refusal"
    expected=${expected//\$SOURCE/$source}
    [[ $primary == "$expected" ]] || fail "$source/$mode primary mismatch; expected: $expected"
    if tail -n +2 "$work/error" | grep -E ': E_[A-Z_]+ ' | grep -v ': E_BLOCKED '; then
        fail "$source/$mode unexpected secondary diagnostic"
    fi
    refusals=$((refusals + 1))
}

for mode in off on; do
    mkdir -p "$work/modes/$mode"
    for source in "${mode_inputs[@]}"; do
        expectation=$(sed -n "s|^// expect-$mode: ||p" "$source")
        [[ -n $expectation ]] || fail "$source missing $mode expectation"
        { printf '// expect: %s\n' "$expectation"; cat "$source"; } > "$work/modes/$mode/${source##*/}"
    done
    for suite in tests/conformance/wide_scalars "$work/modes/$mode"; do
        "$compiler" test "$suite" --library-dir "$library" --debug-assertions "$mode" \
            --jobs 1 --no-store > "$work/output" 2> "$work/error" || fail "$suite/$mode source routes"
        cat "$work/output"
    done
    mode_sources=("$work/modes/$mode"/*.vva)
    for source in "${base_sources[@]}" "${mode_sources[@]}"; do
        expectation=$(sed -n 's|^// expect: ||p' "$source")
        case $expectation in
            'value '*) printf '%s\n' "${expectation#value }" > "$work/expected" ;;
            'trap '*) : > "$work/expected" ;;
            *) fail "$source unsupported matrix expectation: $expectation" ;;
        esac
        ir=$work/$(basename "$source" .vva).$mode.vvair
        "$compiler" ir "$source" --library-dir "$library" --debug-assertions "$mode" \
            --no-store -o "$ir" > "$work/output" 2> "$work/error" || fail "$source/$mode export"
        [[ -s $ir && ! -s $work/output && ! -s $work/error ]] || fail "$source/$mode export streams"
        exports=$((exports + 1))
        for engine in native interpreter; do
            status=0
            "$compiler" run "$ir" --engine "$engine" --no-store > "$work/output" 2> "$work/error" || status=$?
            if [[ $expectation == 'trap '* ]]; then
                [[ $status == 1 && ! -s $work/output && $(wc -l < "$work/error") == 1 ]] || fail "$source/$mode/$engine trap streams"
                code=$(sed -nE 's/^.*: (R[0-9]{4}) .*/\1/p' "$work/error")
                [[ $code == "${expectation#trap }" ]] || fail "$source/$mode/$engine trap identity"
                if [[ $code == R0001 ]]; then message='integer overflow'; else message='division by zero'; fi
                [[ $(< "$work/error") == *" $message" ]] || fail "$source/$mode/$engine trap message"
                if [[ $engine == native ]]; then cp "$work/error" "$work/native-trap";
                else cmp "$work/native-trap" "$work/error" || fail "$source/$mode trap locations differ"; fi
                ir_traps=$((ir_traps + 1))
            else
                [[ $status == 0 && ! -s $work/error ]] || fail "$source/$mode/$engine execution"
                cmp "$work/expected" "$work/output" || fail "$source/$mode/$engine value"
                ir_values=$((ir_values + 1))
            fi
        done
    done
    for source in "${refusal_inputs[@]}"; do
        expected=$(sed -n 's|^// exact: ||p' "$source")
        [[ -n $expected ]] || fail "$source missing exact diagnostic"
        exact_refusal "$source" "$expected" "$mode"
    done
    if [[ -n $witness ]]; then
        # The shared Rust trap harness calls main(World), whereas source scalar
        # fixtures deliberately expose a capability-free probe. Adapt only the
        # Rust specimen; it invokes the exact same authored probe body.
        mkdir -p "$work/rust-modes/$mode"
        for source in "${mode_sources[@]}"; do
            target=$work/rust-modes/$mode/${source##*/}
            cp -- "$source" "$target"
            if [[ $(sed -n 's|^// expect: ||p' "$source") == 'trap '* ]]; then
                printf '\npub fn main(_world: World) { let _ = probe(); }\n' >> "$target"
            fi
        done
        if [[ $mode == on ]]; then assertion=yes; else assertion=no; fi
        for optimization in 0 3; do
            wrapper=$work/rustc-$mode-$optimization
            {
                printf '#!/usr/bin/env bash\nset -euo pipefail\narguments=()\nfor argument in "$@"; do\n'
                printf '    case $argument in opt-level=*) argument=opt-level=%s ;; overflow-checks=*) argument=overflow-checks=%s ;; esac\n' "$optimization" "$assertion"
                printf '    arguments+=("$argument")\ndone\nexec %q "${arguments[@]}"\n' "$witness"
            } > "$wrapper"
            chmod 700 "$wrapper"
            for suite in tests/conformance/wide_scalars "$work/rust-modes/$mode"; do
                "$compiler" test "$suite" --library-dir "$library" --debug-assertions "$mode" \
                    --witness "$wrapper" --jobs 1 --no-store > "$work/output" 2> "$work/error" \
                    || fail "$suite/$mode/Rust-opt$optimization"
                cat "$work/output"
                rust_suites=$((rust_suites + 1))
            done
            for source in "${refusal_inputs[@]}"; do
                expected=$(sed -n 's|^// rust-accept: ||p' "$source")
                [[ $expected == yes || $expected == no ]] || fail "$source missing Rust verdict"
                status=0
                "$witness" --edition=2024 --crate-name wide_refusal --crate-type lib --emit metadata -A warnings \
                    -C opt-level="$optimization" -C debug-assertions="$assertion" -C overflow-checks="$assertion" \
                    "$source" -o "$work/refusal.rmeta" > "$work/output" 2> "$work/error" || status=$?
                if [[ $expected == yes ]]; then [[ $status == 0 ]] || fail "$source Rust should accept";
                else [[ $status != 0 ]] || fail "$source Rust should reject"; fi
                rust_verdicts=$((rust_verdicts + 1))
            done
        done
    fi
done

# These authored fixtures exercise the independent checker and the original IR
# directly. Their checked arithmetic does not inherit a source configuration.
"$compiler" test tests/fixtures/wide_scalars/ir --jobs 1 --no-store > "$work/output" 2> "$work/error" \
    || fail 'direct IR source-independent matrix'
cat "$work/output"
for source in tests/fixtures/wide_scalars/ir/reject_*.vvair; do
    expected=$(sed -n 's|^# exact: ||p' "$source")
    [[ -n $expected ]] || fail "$source missing exact IR diagnostic"
    exact_refusal "$source" "$expected" ir
 done

# Inlining must preserve wide call storage and aliasing, not only the baseline
# scalar emitter. The full optional Rust matrix is registered in witness/check.sh.
mkdir "$work/inline"
for source in scalar_storage scalar_aliases scalar_float_casts scalar_bits; do
    cp "tests/conformance/wide_scalars/$source.vva" "$work/inline/"
done
"$compiler" test "$work/inline" --library-dir "$library" --inline-limit 64 --jobs 1 --no-store \
    > "$work/output" 2> "$work/error" || fail 'inlined source matrix'
cat "$work/output"
bash tools/wide-scalars-unit-test.sh "$compiler" > "$work/output" 2> "$work/error" || fail 'authenticated narrow and wide unit layouts'
cat "$work/output"
bash tools/wide-scalars-interpreter-test.sh "$compiler" > "$work/output" 2> "$work/error" || fail 'independent unchecked interpreter model'
cat "$work/output"
elapsed_ns=$(( $(date +%s%N) - started_ns ))
elapsed=$(awk -v ns="$elapsed_ns" 'BEGIN { printf "%.3f", ns / 1000000000 }')
printf 'ok wide-scalars: %d ordinary + %d mode-selected source cases in both modes; %d IR exports, %d IR values, %d located IR traps; %d exact refusals; 13 direct IR cases, 26 unchecked model controls; %d Rust suites, %d Rust verdicts (%s s)\n' \
    "${#base_sources[@]}" "${#mode_inputs[@]}" "$exports" "$ir_values" "$ir_traps" "$refusals" "$rust_suites" "$rust_verdicts" "$elapsed"
