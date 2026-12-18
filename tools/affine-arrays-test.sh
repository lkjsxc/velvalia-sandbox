#!/usr/bin/env bash
# Four public routes, emitted images, and independently authored byte oracles.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { printf 'usage: %s COMPILER\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
[[ -x $compiler ]] || exit 2
out=${VELVALIA_AFFINE_OUT:-target/affine-arrays}
mkdir -p "$out"
out=$(realpath "$out")
limit=${VELVALIA_AFFINE_TIMEOUT:-120}
printf 'case\tphase\tstatus\tverdict\n' > "$out/results.tsv"
sha256sum "$compiler" > "$out/compiler.sha256"
failures=0
phase() {
    local action=$1; shift
    local status=0 okay=0 log="$out/$name/$action"
    printf '%q ' "$@" > "$log.cmd"; printf '\n' >> "$log.cmd"
    timeout --kill-after=5s "$limit" "$@" > "$log.stdout" 2> "$log.stderr" || status=$?
    printf '%s\n' "$status" > "$log.status"
    if [[ $kind == reject ]]; then
        [[ $status == 1 ]] && rg -q -F "$expected" "$log.stderr" && okay=1
    elif [[ $action == check || $action == build || ( $action == image && $kind == value ) ]]; then
        [[ $status == 0 && ! -s $log.stdout && ! -s $log.stderr ]] && okay=1
    else
        [[ $status == 0 && ! -s $log.stderr ]] && cmp -s "$out/$name/expected" "$log.stdout" && okay=1
    fi
    if ((okay)); then
        printf '%s\t%s\t%s\tPASS\n' "$name" "$action" "$status" >> "$out/results.tsv"
    else
        printf '%s\t%s\t%s\tFAIL\n' "$name" "$action" "$status" >> "$out/results.tsv"
        printf 'FAIL %s %s (expected %s %s), exit %s\n' "$name" "$action" "$kind" "$expected" "$status" >&2
        head -n 5 "$log.stderr" >&2
        failures=$((failures+1))
    fi
}
public_routes() {
    local source=$1
    phase check "$compiler" check "$source" --no-store
    rm -f "$out/$name/image"
    phase build "$compiler" build "$source" --no-store -o "$out/$name/image"
    phase native "$compiler" run "$source" --no-store
    phase interpreter "$compiler" run "$source" --engine interpreter --no-store
    if [[ $kind == reject ]]; then
        test ! -e "$out/$name/image" || { printf 'FAIL rejected image exists: %s\n' "$name" >&2; failures=$((failures+1)); }
    elif [[ -x $out/$name/image ]]; then phase image "$out/$name/image"; fi
}
for source in tests/conformance/affine_arrays/*.vva tests/conformance/affine_arrays/*.vvair; do
    name=${source##*/}; name=${name%.vva}; name=${name%.vvair}
    read -r kind expected _ < <(sed -n -E 's@^(//|#) expect: @@p' "$source")
    mkdir -p "$out/$name"
    : > "$out/$name/expected"
    if [[ $kind == value ]]; then printf '%s\n' "$expected" > "$out/$name/expected"
    elif [[ $kind == output ]]; then
        for ((index=0; index<${#expected}; index+=2)); do printf '%b' "\\x${expected:index:2}" >> "$out/$name/expected"; done
    fi
    public_routes "$source"
done
# These source refusals must name the cleanup site and the mixed moves.
while IFS='|' read -r variant site; do
    name="affine_optional_whole_root_$variant"
    source="tests/conformance/fail/$name.vva"
    mkdir -p "$out/$name"
    kind=reject
    expected="$source:$site: E_UNSUPPORTED fixed array cleanup after both whole and partial moves on different paths is unsupported"
    public_routes "$source"
done <<'CASES'
closure|5:48
drop_order|12:1
loop_exit|4:1
reverse|4:1
CASES
# Independent execution model: no unchecked native execution is used.
while IFS='|' read -r name kind expected; do
    if [[ $kind == value ]]; then printf '%s\n' "$expected" > "$out/$name/expected"; fi
    phase unchecked-interpreter "$compiler" run "tests/conformance/affine_arrays/$name.vvair" --engine interpreter --unchecked-ir --no-store
done <<'CASES'
raw_slots|value|42
raw_reinitialize|value|42
raw_conditional_drop|value|42
raw_duplicate|reject|M_USE_AFTER_MOVE
raw_use_after_move|reject|M_USE_AFTER_MOVE
raw_drop_after_move|reject|M_DOUBLE_DROP
raw_leaked_suffix|reject|M_MISSING_DROP
raw_dynamic_write_after_move|reject|M_USE_AFTER_MOVE
raw_zero_live_return|reject|M_MISSING_DROP
raw_zero_shell_drop|value|42
raw_zero_duplicate_drop|reject|M_DOUBLE_DROP
raw_zero_move_after_drop|reject|M_USE_AFTER_MOVE
raw_zero_oob_slot|reject|M_INVALID_IR
CASES
# A panic is not an ordinary conformance value/refusal: check the chosen
# destructor directly in both engines, using the exact Rust-authored source.
for engine in native interpreter; do
    status=0
    "$compiler" run tests/affine-arrays/partial_drop_order.vva --engine "$engine" --no-store > "$out/partial_drop_order.$engine.stdout" 2> "$out/partial_drop_order.$engine.stderr" || status=$?
    if [[ $status == 1 && ! -s $out/partial_drop_order.$engine.stdout ]] &&
        rg -q 'R0017 second element' "$out/partial_drop_order.$engine.stderr" &&
        ! rg -q 'first element' "$out/partial_drop_order.$engine.stderr"; then
        printf 'partial_drop_order\t%s\t%s\tPASS\n' "$engine" "$status" >> "$out/results.tsv"
    else
        printf 'FAIL partial_drop_order %s (exit %s)\n' "$engine" "$status" >&2
        head -n 5 "$out/partial_drop_order.$engine.stderr" >&2
        failures=$((failures+1))
    fi
done
(( failures == 0 )) || { printf '%s phase failures; logs: %s\n' "$failures" "$out" >&2; exit 1; }
"$compiler" test tests/conformance/affine_arrays --jobs 1 --no-store --inline-limit 64 > "$out/optimized.log" 2>&1
sh tools/check-independence.sh
printf 'ok affine arrays (%s phase checks; optimized conformance); logs: %s\n' "$(($(wc -l < "$out/results.tsv")-1))" "$out"
