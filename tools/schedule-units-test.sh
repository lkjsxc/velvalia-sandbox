#!/usr/bin/env bash
# Eight independently checked units, whole-program parity, incremental review.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
library=$PWD/library
umask 077
mkdir -p target
work=$(mktemp -d "$PWD/target/schedule-units.XXXXXX")
cleanup() {
    local status=$?
    if ((status)) || [[ ${VELVALIA_SCHEDULE_UNITS_KEEP:-0} == 1 ]]; then
        printf 'schedule-units fixture: %s\n' "$work" >&2
        if ((status)); then
            for log in "$work"/*.err; do
                [[ ! -s $log ]] || { echo "$log" >&2; tail -n 40 "$log" >&2; }
            done
        fi
    else
        rm -rf -- "$work"
    fi
}
trap cleanup EXIT
fail() { printf 'schedule-units: %s\n' "$*" >&2; exit 1; }
mkdir "$work/source" "$work/parent" "$work/store"
cp examples/schedule_units/*.vva "$work/source/"
cp "$work/source/"*.vva "$work/parent/"
cp examples/schedule_units/expected.txt "$work/expected"
head -c 32 /dev/urandom > "$work/key"
common=(--source-dir "$work/source" --library-dir "$library")
store=(--store "$work/store" --store-key "$work/key")
build() {
    local phase=$1 counts=$2
    /usr/bin/time -f '%e' -o "$work/$phase.time" \
        "$compiler" build-units units.vva "${common[@]}" "${store[@]}" --grant output \
        -o "$work/$phase" --stats > "$work/$phase.stats" 2> "$work/$phase.err" \
        || fail "$phase unit build"
    grep -Fx "VELVALIA_UNITS $counts total=8" "$work/$phase.stats" || fail "$phase reuse counts"
    printf '%s wall_seconds=%s\n' "$phase" "$(cat "$work/$phase.time")"
}
image_value() {
    local image=$1 expected=$2
    "$image" > "$image.output" 2> "$image.run.err" || fail "$image native execution"
    [[ ! -s "$image.run.err" ]] || fail "$image native stderr"
    cmp "$expected" "$image.output" || fail "$image output"
}
whole_values() {
    local phase=$1 expected=$2
    "$compiler" build whole.vva "${common[@]}" --no-store --grant output \
        -o "$work/$phase.whole" > "$work/$phase.whole.out" 2> "$work/$phase.whole.err" \
        || fail "$phase whole native build"
    image_value "$work/$phase.whole" "$expected"
    "$compiler" run whole.vva "${common[@]}" --no-store --grant output --engine interpreter \
        > "$work/$phase.interpreted" 2> "$work/$phase.interpreter.err" \
        || fail "$phase whole interpreter"
    [[ ! -s "$work/$phase.interpreter.err" ]] || fail "$phase interpreter stderr"
    cmp "$expected" "$work/$phase.interpreted" || fail "$phase interpreter output"
}

build cold 'checked=8 reused=0 emitted=8'
image_value "$work/cold" "$work/expected"
whole_values cold "$work/expected"
build warm 'checked=0 reused=8 emitted=0'
cmp "$work/cold" "$work/warm" || fail 'unchanged build bytes'
image_value "$work/warm" "$work/expected"

# An actual observable body edit in the pure core (same-line, same signature).
sed -i 's/{} days/{} DAYS/' "$work/source/core.vva"
sed 's/Horizon: 12 days/Horizon: 12 DAYS/' "$work/expected" > "$work/edited-expected"
build edited 'checked=1 reused=7 emitted=1'
image_value "$work/edited" "$work/edited-expected"
whole_values edited "$work/edited-expected"

"$compiler" certificate whole.vva --against whole.vva "${common[@]}" \
    --against-source-dir "$work/parent" --against-library-dir "$library" \
    --units units.vva --against-units units.vva "${store[@]}" \
    --format json --limit 100000 > "$work/certificate.json" 2> "$work/certificate.err" \
    || fail 'checked certificate'
jq -e '.all_other_instances_identical and .counts.omitted == 0
    and .counts.modified == 1 and .counts.added == 0 and .counts.removed == 0
    and .counts.parent_instances == (.counts.identical + 1)
    and .counts.candidate_instances == .counts.parent_instances
    and (.changes | length) == 1
    and .changes[0].kind == "instance" and .changes[0].identity == "ir:core::days"' \
    "$work/certificate.json" > /dev/null || { cat "$work/certificate.json"; fail 'certificate scope'; }
jq -c '{counts: .counts, changes: [.changes[] | {kind, identity}]}' "$work/certificate.json"

# A widened advertised pure-core ceiling must be refused by its pure consumer.
cp "$work/edited" "$work/published"
sed -i '/^#\[authority()\]$/{N;/pub fn days(/s/authority()/authority(stdout_write)/;P;D;}' "$work/source/core.vva"
grep -A1 -Fx '#[authority(stdout_write)]' "$work/source/core.vva" | grep -Fq 'pub fn days(' \
    || fail 'authority mutation missing'
if "$compiler" build-units units.vva "${common[@]}" "${store[@]}" --grant output \
    -o "$work/edited" > "$work/widened.out" 2> "$work/widened.err"; then
    fail 'pure import admitted widened authority'
fi
grep -Fq 'E_AUTHORITY' "$work/widened.err" || fail 'wrong authority refusal'
cmp "$work/published" "$work/edited" || fail 'refusal overwrote published image'
printf '%s\n' 'ok schedule units: eight checked units, three execution routes, core-only recheck and certificate, widened pure import refused'
