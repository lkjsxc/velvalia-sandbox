#!/usr/bin/env bash
# Inherited Self associated types: source/IR values, exact refusals and Rust.
set -euo pipefail
[[ $# == 1 || $# == 2 ]] || { printf 'usage: %s COMPILER [RUSTC]\n' "$0" >&2; exit 2; }
cd "$(dirname "$0")/.."
compiler=$(realpath -- "$1")
witness=${2:-}
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/self-item.XXXXXX")
start=$(date +%s%N)
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then [[ ! -f $work/error ]] || tail -n 40 "$work/error" >&2; fi
    if [[ ${VELVALIA_SELF_ITEM_KEEP:-0} == 1 ]]; then printf 'retained_fixture=%s\n' "$work"; else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'self-item: %s\n' "$*" >&2; exit 1; }
cases=(tests/conformance/self_item/*.vva)
[[ ${#cases[@]} == 32 ]] || fail 'expected 32 source cases'
exports=0 values=0 refusals=0 rust=0
for mode in off on; do
    "$compiler" test tests/conformance/self_item --library-dir "$library" --debug-assertions "$mode" --jobs 1 --no-store
    for source in tests/conformance/self_item/*.vva; do
        expectation=$(sed -n 's|^// expect: ||p' "$source")
        if [[ $expectation == 'reject '* ]]; then
            status=0
            "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$source/$mode refusal status"
            expected=$(sed -n 's|^// exact: ||p' "$source")
            [[ -n $expected ]] || fail "$source missing exact diagnostic"
            expected=${expected//\$SOURCE/$source}; expected=${expected//\$LIBRARY/$library}
            IFS= read -r primary < "$work/error"
            [[ $primary == "$expected" ]] || fail "$source/$mode exact primary diagnostic: $primary"
            count=$(sed -n 's|^// diagnostics: ||p' "$source")
            [[ $(wc -l < "$work/error") == "$count" ]] || fail "$source/$mode diagnostic count"
            refusals=$((refusals + 1))
        else
            [[ $expectation == 'value 42' ]] || fail "$source unsupported value expectation"
            ir=$work/$(basename "$source" .vva).$mode.vvair
            "$compiler" ir "$source" --library-dir "$library" --debug-assertions "$mode" --no-store -o "$ir" > "$work/output" 2> "$work/error" || fail "$source/$mode IR export"
            [[ -s $ir && ! -s $work/output && ! -s $work/error ]] || fail "$source/$mode IR export streams"
            exports=$((exports + 1))
            for engine in native interpreter; do
                "$compiler" run "$ir" --engine "$engine" --no-store > "$work/output" 2> "$work/error" || fail "$source/$mode/$engine"
                [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$source/$mode/$engine output"
                values=$((values + 1))
            done
        fi
    done
done
if [[ -n $witness ]]; then
    witness=$(command -v -- "$witness")
    witness=$(realpath -s -- "$witness")
    for level in 0 3; do
        {
            printf '#!/usr/bin/env bash\nset -euo pipefail\narguments=()\n'
            printf 'for argument in "$@"; do\n if [[ $argument == opt-level=* ]]; then argument=opt-level=%s; fi\n arguments+=("$argument")\ndone\n' "$level"
            printf 'exec %q "${arguments[@]}"\n' "$witness"
        } > "$work/rustc-$level"
        chmod 700 "$work/rustc-$level"
        for mode in off on; do
            "$compiler" test tests/conformance/self_item --library-dir "$library" --debug-assertions "$mode" --witness "$work/rustc-$level" --jobs 1 --no-store
            rust=$((rust + 1))
        done
    done
fi
[[ $exports == 32 && $values == 64 && $refusals == 32 ]] || fail 'source/IR/refusal inventory differs'
elapsed=$(awk -v ns="$(($(date +%s%N)-start))" 'BEGIN {printf "%.3f", ns/1000000000}')
printf 'ok self-item: %d IR exports, %d native/interpreter IR values, %d exact refusals, %d optional Rust suites (%s s)\n' "$exports" "$values" "$refusals" "$rust" "$elapsed"
