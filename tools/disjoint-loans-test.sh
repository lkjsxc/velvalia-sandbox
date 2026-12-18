#!/usr/bin/env bash
# Four public CLI phases plus built-image execution, exact owner-drop oracles,
# raw producer controls and direct independent-interpreter controls.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { printf 'usage: %s COMPILER\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
[[ -x $compiler ]] || exit 2
mkdir -p target
out=${VELVALIA_DISJOINT_OUT:-$(mktemp -d "$PWD/target/disjoint-loans.XXXXXX")}
mkdir -p "$out"
out=$(realpath "$out")
limit=${VELVALIA_DISJOINT_TIMEOUT:-120}
printf 'case\tphase\tstatus\tverdict\n' > "$out/results.tsv"
sha256sum "$compiler" > "$out/compiler.sha256"
failed=0
phase() {
    local name=$1 kind=$2 expected=$3 action=$4; shift 4
    local log="$out/$name/$action" status=0 ok=0
    mkdir -p "$out/$name"
    printf '%q ' "$@" > "$log.cmd"; printf '\n' >> "$log.cmd"
    timeout --kill-after=5s "$limit" "$@" > "$log.stdout" 2> "$log.stderr" || status=$?
    printf '%s\n' "$status" > "$log.status"
    if [[ $kind == reject ]]; then
        [[ $status == 1 ]] && rg -q -F "$expected" "$log.stderr" && ok=1
    elif [[ $action == check || $action == build ]]; then
        [[ $status == 0 && ! -s $log.stdout && ! -s $log.stderr ]] && ok=1
    elif [[ $action == image && $kind == value ]]; then
        # Standalone images discard scalar entry results; the run driver prints them.
        [[ $status == 0 && ! -s $log.stdout && ! -s $log.stderr ]] && ok=1
    elif [[ $action == image && $kind == trap ]]; then
        # A capability-free image has no stderr authority. The driver routes
        # above independently assert the complete located trap identity.
        [[ $status == 1 && ! -s $log.stdout ]] && ok=1
    elif [[ $kind == trap ]]; then
        if [[ $expected == R0004 ]]; then
            [[ $status != 0 && $status != 124 && $status != 137 ]] && rg -q 'R0004|R00(1[6-9]|[2-9][0-9])' "$log.stderr" && ok=1
        else
            [[ $status != 0 && $status != 124 && $status != 137 ]] && rg -q -F "$expected" "$log.stderr" && ok=1
        fi
        [[ ! -s $log.stdout ]] || ok=0
    else
        [[ $status == 0 && ! -s $log.stderr ]] && cmp -s "$out/$name/expected" "$log.stdout" && ok=1
    fi
    if ((ok)); then
        printf '%s\t%s\t%s\tPASS\n' "$name" "$action" "$status" >> "$out/results.tsv"
    else
        printf '%s\t%s\t%s\tFAIL\n' "$name" "$action" "$status" >> "$out/results.tsv"
        printf 'FAIL %s %s (%s %s), exit %s\n' "$name" "$action" "$kind" "$expected" "$status" >&2
        head -n 6 "$log.stderr" >&2
        failed=$((failed+1))
    fi
}
check_case() {
    local source=$1 kind=$2 expected=$3 name=${1##*/}
    name=${name%.vva}; name=${name%.vvair}
    mkdir -p "$out/$name"
    local grants=()
    if [[ $kind == output ]]; then
        : > "$out/$name/expected"
        local offset
        for ((offset=0; offset<${#expected}; offset+=2)); do
            printf '%b' "\\x${expected:offset:2}" >> "$out/$name/expected"
        done
    elif [[ $kind == value ]]; then printf '%s\n' "$expected" > "$out/$name/expected"; fi
    phase "$name" "$kind" "$expected" check "$compiler" check "$source" --no-store "${grants[@]}"
    rm -f "$out/$name/image"
    phase "$name" "$kind" "$expected" build "$compiler" build "$source" --no-store "${grants[@]}" -o "$out/$name/image"
    phase "$name" "$kind" "$expected" native "$compiler" run "$source" --engine native --no-store "${grants[@]}"
    phase "$name" "$kind" "$expected" interpreter "$compiler" run "$source" --engine interpreter --no-store "${grants[@]}"
    if [[ $kind == reject ]]; then
        [[ ! -e $out/$name/image ]] || { printf 'FAIL rejected image published: %s\n' "$name" >&2; failed=$((failed+1)); }
    elif [[ -x $out/$name/image ]]; then
        phase "$name" "$kind" "$expected" image "$out/$name/image"
    fi
}
for source in tests/conformance/disjoint_loans/*.vva tests/conformance/disjoint_loans/*.vvair; do
    read -r kind expected _ < <(sed -n -E 's@^(//|#) expect: @@p' "$source")
    check_case "$source" "$kind" "$expected"
done
for source in tests/disjoint-loans/corpus/*.vva tests/gap-census/minimal/swap-remove.vva tests/gap-census/minimal/vec-insert.vva; do
    check_case "$source" value 42
done
# Fixed slots now support owned consumption; dynamic indexed moves still refuse.
check_case tests/gap-census/desired/32-owned-array.vva value 42
check_case tests/gap-census/minimal/affine-array-destructure.vva value 42
check_case tests/gap-census/minimal/owned-array-iterator.vva value 42

# This route bypasses checker admission deliberately. It must independently
# check the primitive, cell identity and active loans; no native unchecked run.
while IFS='|' read -r name kind expected; do
    [[ -n $name ]] || continue
    if [[ $kind == value ]]; then printf '%s\n' "$expected" > "$out/$name/expected"; fi
    phase "$name" "$kind" "$expected" unchecked-interpreter "$compiler" run \
        "tests/conformance/disjoint_loans/$name.vvair" --engine interpreter --unchecked-ir --no-store
done <<'CASES'
raw_pair|value|42
raw_equal|trap|R0003
raw_left_oob|trap|R0003
raw_right_oob|trap|R0003
raw_shared_input|reject|M_INVALID_IR
raw_wrong_element|reject|M_INVALID_IR
raw_copy_pair|reject|M_INVALID_IR
raw_duplicate_ref_type|reject|M_INVALID_IR
raw_one_field|reject|M_INVALID_IR
raw_three_fields|reject|M_INVALID_IR
raw_drop_owner|reject|M_CONFLICTING_ACCESS
raw_reborrow_owner|reject|M_CONFLICTING_ACCESS
raw_copy_reference|reject|M_INVALID_IR
CASES
# A warm frontend checkpoint must preserve the new operation while checker
# admission remains fresh. The generic case also demands both library methods.
mkdir -p "$out/checkpoint/store"
(umask 077; head -c 32 /dev/urandom > "$out/checkpoint/key")
trap 'rm -f "$out/checkpoint/key"' EXIT
for reuse in cold warm; do
    "$compiler" ir tests/conformance/disjoint_loans/generic_affine.vva \
        --library-dir library --store "$out/checkpoint/store" --store-key "$out/checkpoint/key" \
        --stats -o "$out/checkpoint-$reuse.vvair" \
        > "$out/checkpoint/$reuse.stdout" 2> "$out/checkpoint/$reuse.stderr"
    check_case "$out/checkpoint-$reuse.vvair" value 42
done
cmp "$out/checkpoint-cold.vvair" "$out/checkpoint-warm.vvair"
if ! rg -q '"front_reused":[1-9][0-9]*' "$out/checkpoint/warm.stderr" \
    || ! rg -q '"checked_reused":0([,}])' "$out/checkpoint/warm.stderr" \
    || ! rg -q '"checked_rechecked":[1-9][0-9]*' "$out/checkpoint/warm.stderr"; then
    printf 'FAIL warm checkpoint reuse or fresh checker admission\n' >&2
    cat "$out/checkpoint/warm.stderr" >&2
    exit 1
fi
sh tools/check-independence.sh
if ((failed)); then printf '%s failures; logs: %s\n' "$failed" "$out" >&2; exit 1; fi
# Exercise ordinary round-trip admission, optimizer rechecking and residual trap witnesses.
"$compiler" test tests/conformance/disjoint_loans --no-store --jobs "${VELVALIA_GATE_JOBS:-4}" --inline-limit 64 > "$out/conformance.log" 2>&1 || {
    cat "$out/conformance.log" >&2; exit 1;
}
printf 'ok disjoint loans: %s phase checks; logs: %s\n' "$(($(wc -l < "$out/results.tsv")-1))" "$out"
