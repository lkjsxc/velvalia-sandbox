#!/usr/bin/env bash
# D3b source and synthetic raw IR proof/engine agreement. One indexed build
# covers all source queries; do not rebuild the index once per variant.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 || ( $# == 2 && ( $2 == --source-only || $2 == --core-only ) ) ]] || { echo "usage: $0 COMPILER [--source-only|--core-only]" >&2; exit 2; }
compiler=$(realpath "$1")
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/proved-bounds.XXXXXX")
cleanup() {
    local status=$?
    if ((status)); then
        for log in "$work"/{query,build.err,native.err,interpreter.err,native.out,interpreter.out,core-native.err,core-interpreter.err,core-native.out,core-interpreter.out}; do
            [[ ! -s $log ]] || tail -n 30 "$log" >&2
        done
    fi
    if [[ ${VELVALIA_SPEC_KEEP:-0} == 1 ]]; then echo "retained_fixture=$work" >&2; else rm -rf "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { echo "proved-bounds: $*" >&2; exit 1; }
umask 077
if [[ ${2:-} != --core-only ]]; then
mkdir "$work/source" "$work/store"
cp tests/fixtures/proved_bounds.vva "$work/source/main.vva"
head -c 32 /dev/urandom > "$work/key"
options=(--source-dir "$work/source" --library-dir "$library" --store "$work/store" --store-key "$work/key")
"$compiler" build main.vva "${options[@]}" --index -o "$work/image" > "$work/build.out" 2> "$work/build.err" || fail 'source index build'
query() {
    "$compiler" query main.vva "${options[@]}" --kind contracts --id "$1" > "$work/query" 2> "$work/build.err" || fail "query $1"
}
positive=0
absent=0
rows=0
for id in guard_true guard_false guard_reversed_true guard_reversed_false guard_stronger guard_merge guard_copy guard_loop guard_multiple guard_local guard_descriptor_copy guard_borrow_index guard_local_loop \
    no_boundary no_empty no_max no_dynamic no_vec no_subview no_reassign no_other no_one_merge no_prior_iteration no_implicit_backedge no_post_loop no_inverted no_overwrite no_forged_length no_projection no_strict \
    no_loan no_capture no_strict_max no_subview_guard no_copy_after_guard no_projected_length no_index_chain no_forged_call; do
    query "$id"
    grep -Fq 'fact=contracts' "$work/query" || fail "no admitted instance $id"
    expected=1
    case "$id" in
        guard_true|guard_multiple) expected=2 ;;
        no_*) expected=0 ;;
    esac
    count=$(grep -c 'scope=checked-index-site' "$work/query" || :)
    [[ $count == "$expected" ]] || fail "$id expected $expected, got $count"
    if (( expected )); then
        positive=$((positive + 1))
        rows=$((rows + count))
        grep -Eq 'kind=index-bounds scope=checked-index-site site=[0-9a-f]{16} descriptor=[0-9]+ projection=1 index=[0-9]+ minimum=[0-9]+ rule=guard-refined-slice-index-bound enforcement=runtime' "$work/query" || fail "$id proof rule"
        case "$id" in
            guard_true)
                grep -Fq 'index=0 minimum=4' "$work/query" || fail 'first index'
                grep -Fq 'index=3 minimum=4' "$work/query" || fail 'last index' ;;
            guard_multiple)
                grep -Fq 'index=3 minimum=4' "$work/query" || fail 'first descriptor'
                grep -Fq 'index=1 minimum=2' "$work/query" || fail 'second descriptor'
                [[ $(sed -n 's/.*scope=checked-index-site.*descriptor=\([0-9]*\).*/\1/p' "$work/query" | sort -u | wc -l) == 2 ]] || fail 'descriptor identity' ;;
            guard_stronger) grep -Fq 'index=7 minimum=8' "$work/query" || fail 'stronger path bound' ;;
            *) grep -Fq 'index=3 minimum=4' "$work/query" || fail "$id bound" ;;
        esac
    else
        absent=$((absent + 1))
    fi
done
query guard_true
instance=$(sed -n 's/^"\([^"]*\)".*scope=checked-index-site.*/\1/p' "$work/query" | sort -u)
[[ -n $instance && $(printf '%s\n' "$instance" | wc -l) == 1 ]] || fail 'instance identity'
query "$instance"
[[ $(grep -c 'scope=checked-index-site' "$work/query") == 2 ]] || fail 'instance proof coverage'

routes=0
for entry in main trap_boundary trap_empty trap_max trap_dynamic trap_vec trap_subview trap_reassign trap_other trap_one_merge trap_inverted trap_overwrite trap_forged_length trap_loan trap_capture trap_forged_call; do
    for engine in native interpreter; do
        status=0
        "$compiler" run main.vva "${options[@]}" --entry "$entry" --engine "$engine" > "$work/$engine.out" 2> "$work/$engine.err" || status=$?
        if [[ $entry == main ]]; then
            [[ $status == 0 && $(< "$work/$engine.out") == 42 && ! -s "$work/$engine.err" ]] || fail "$entry/$engine value"
        else
            [[ $status == 1 && ! -s "$work/$engine.out" ]] || fail "$entry/$engine trap status/output"
            grep -Fq 'R0003 ' "$work/$engine.err" || fail "$entry/$engine trap code"
        fi
        routes=$((routes + 1))
    done
    cmp "$work/native.out" "$work/interpreter.out" || fail "$entry stdout disagreement"
    cmp "$work/native.err" "$work/interpreter.err" || fail "$entry stderr disagreement"
done
mkdir "$work/refused"
cp tests/fixtures/proved_bounds_capture_refused.vva "$work/refused/main.vva"
status=0
"$compiler" check main.vva --source-dir "$work/refused" --library-dir "$library" --no-store > "$work/refused.out" 2> "$work/build.err" || status=$?
[[ $status == 1 ]] && grep -Fq "E_BORROW write changes external view provenance without a declared mutation contract" "$work/build.err" || fail "captured descriptor mutation not refused"
echo "ok proved bounds capture: 1 checker refusal; admitted captured-length overwrite has zero proof"
echo "ok proved bounds source: $positive positive functions, $rows index proof rows, $absent proof-absence functions, $routes differential execution routes"
fi
[[ ${2:-} != --source-only ]] || exit 0

mkdir "$work/core"
sh tools/harness-closure.sh tests/fixtures/proved_bounds_core.vva "$work/core"
for engine in native interpreter; do
    "$compiler" run main.vva --source-dir "$work/core" --library-dir "$library" --grant out --engine "$engine" --no-store > "$work/core-$engine.out" 2> "$work/core-$engine.err" || fail "raw checker $engine"
    grep -Fxq 'proved bounds core: 15 positive, 39 unsupported, 9 rejected checker routes; text and 2 binary proof forgeries refused' "$work/core-$engine.out" || fail "raw checker $engine output"
    [[ ! -s "$work/core-$engine.err" ]] || fail "raw checker $engine stderr"
done
cmp "$work/core-native.out" "$work/core-interpreter.out" || fail 'raw harness output disagreement'
grep '^proved bounds core:' "$work/core-native.out"
awk -v dir="$work" '
    $1=="BEGIN_RAW" { file=dir "/raw-" $2 ".vvair"; print $2, $3 >> (dir "/raw-cases"); next }
    $0=="END_RAW" { close(file); file=""; next }
    file!="" { print > file }
' "$work/core-native.out"
[[ $(wc -l < "$work/raw-cases") == 18 ]] || fail 'raw fixture population'
raw_routes=0
while read -r variant expected; do
    [[ -s "$work/raw-$variant.vvair" ]] || fail "$variant raw fixture missing"
    for engine in native interpreter; do
        status=0
        "$compiler" run "$work/raw-$variant.vvair" --no-store --engine "$engine" > "$work/$engine.out" 2> "$work/$engine.err" || status=$?
        if [[ $expected == OK ]]; then
            [[ $status == 0 && $(< "$work/$engine.out") == 42 && ! -s "$work/$engine.err" ]] || fail "$variant raw/$engine value"
        else
            [[ $status == 1 && ! -s "$work/$engine.out" ]] || fail "$variant raw/$engine status"
            grep -Fq "$expected " "$work/$engine.err" || fail "$variant raw/$engine trap"
        fi
        raw_routes=$((raw_routes + 1))
    done
    cmp "$work/native.out" "$work/interpreter.out" || fail "$variant raw stdout disagreement"
    cmp "$work/native.err" "$work/interpreter.err" || fail "$variant raw stderr disagreement"
done < "$work/raw-cases"
echo "ok proved bounds raw: 126 checker routes across outer engines, 6 decoder refusals, $raw_routes direct raw engine routes; runtime bounds retained"
