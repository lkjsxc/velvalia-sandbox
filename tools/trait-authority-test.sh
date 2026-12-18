#!/usr/bin/env bash
# Trait, dyn and shared erased-callable promises, independent of implementations.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { printf 'usage: %s COMPILER\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
library=$PWD/library
fixtures=tests/fixtures/trait_authority
mkdir -p target
work=$(mktemp -d "$PWD/target/trait-authority.XXXXXX")
started=$(date +%s%N)
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if (( status )); then
        for log in "$work/error" "$work/output" "$work/contracts.err"; do
            [[ ! -s $log ]] || tail -n 45 "$log" >&2
        done
    fi
    if [[ ${VELVALIA_TRAIT_AUTHORITY_KEEP:-0} == 1 ]]; then printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'trait-authority: %s\n' "$*" >&2; exit 1; }
values=0 refusals=0
for source in "$fixtures"/*.vva; do
    name=$(basename "$source" .vva)
    expectation=$(sed -n 's|^// expect: ||p' "$source")
    if [[ $expectation == 'reject '* ]]; then
        status=0
        "$compiler" check "$source" --library-dir "$library" --no-store > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$name refusal status"
        grep -Fq "${expectation#reject } " "$work/error" || fail "$name refusal code"
        reason=$(sed -n 's|^// reason: ||p' "$source")
        [[ -z $reason ]] || grep -Fq "$reason" "$work/error" || fail "$name refusal reason"
        refusals=$((refusals + 1))
        continue
    fi
    [[ $expectation == 'value 42' ]] || fail "$name missing pinned value"
    for engine in native interpreter; do
        "$compiler" run "$source" --library-dir "$library" --no-store --engine "$engine" > "$work/output" 2> "$work/error" || fail "$name/$engine source"
        [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$name/$engine source value"
        values=$((values + 1))
    done
    "$compiler" ir "$source" --library-dir "$library" --no-store -o "$work/$name.vvair" > "$work/output" 2> "$work/error" || fail "$name text export"
    for engine in native interpreter; do
        "$compiler" run "$work/$name.vvair" --no-store --engine "$engine" > "$work/output" 2> "$work/error" || fail "$name/$engine IR"
        [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$name/$engine IR value"
        values=$((values + 1))
    done
done
for name in dyn_owned_custom callable_effectful_parameter trait_required_effect; do
    [[ -f $fixtures/$name.vva ]] || continue
    "$compiler" run "$fixtures/$name.vva" --library-dir "$library" --no-store --debug-assertions off --inline-limit 64 > "$work/output" 2> "$work/error" || fail "$name optimized/off"
    [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$name optimized/off value"
    values=$((values + 1))
done
mkdir "$work/contracts"
sh tools/harness-closure.sh tests/fixtures/trait_authority_core.vva "$work/contracts"
cp tests/fixtures/dyn_trait/ir/owned-box.vvair "$work/contracts/owned.vvair"
"$compiler" build main.vva --source-dir "$work/contracts" --library-dir "$library" --grant out --no-store -o "$work/contracts-program" > "$work/output" 2> "$work/error" || fail 'independent contract harness build'
"$work/contracts-program" > "$work/output" 2> "$work/contracts.err" || fail 'independent contract harness execution'
grep -Fxq 'trait-authority-core: passed' "$work/output" || fail 'independent contract harness result'
cat "$work/output"

# Caller facts consume the selected promise even when today's implementation is narrower.
umask 077
head -c 32 /dev/urandom > "$work/key"
mkdir "$work/store"
for surface in trait dyn callable; do
    [[ -f $fixtures/${surface}_stable_empty.vva ]] || continue
    mkdir "$work/$surface"
    common=(main.vva --source-dir "$work/$surface" --library-dir "$library" --store "$work/store" --store-key "$work/key")
    for variant in empty effect; do
        cp "$fixtures/${surface}_stable_$variant.vva" "$work/$surface/main.vva"
        "$compiler" build "${common[@]}" --index -o "$work/$surface-$variant" > "$work/output" 2> "$work/error" || fail "$surface/$variant indexed build"
        "$compiler" query "${common[@]}" --kind authority --id consume > "$work/query" 2> "$work/error" || fail "$surface/$variant caller fact"
        grep 'fact=authority' "$work/query" > "$work/$surface-$variant.fact"
        [[ -s $work/$surface-$variant.fact ]] || fail "$surface/$variant missing caller fact"
    done
    cmp -s "$work/$surface-empty.fact" "$work/$surface-effect.fact" || fail "$surface implementation changed caller host fact"
done

tools/trait-authority-transactions-test.sh "$compiler"

elapsed=$(awk -v ns="$(($(date +%s%N)-started))" 'BEGIN {printf "%.3f", ns/1000000000}')
printf 'ok trait-authority: %d source/IR values, %d refusals, independent contracts/units and stable interface facts (%s s)\n' "$values" "$refusals" "$elapsed"
