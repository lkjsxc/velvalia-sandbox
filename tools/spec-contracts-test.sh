#!/usr/bin/env bash
# Total specification predicates, runtime contracts, independent IR and units.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { printf 'usage: %s COMPILER\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
library=$PWD/library
fixtures=$PWD/tests/fixtures
mkdir -p target
work=$(mktemp -d "$PWD/target/spec-contracts.XXXXXX")
started=$(date +%s%N)
lanes=()
# Stop a lane and every process it started; the hosted image has no procps.
kill_tree() {
    local child
    for child in $(cat /proc/"$1"/task/*/children 2>/dev/null); do kill_tree "$child"; done
    kill "$1" 2>/dev/null || true
}
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    local lane
    for lane in "${lanes[@]}"; do [[ -z $lane ]] || kill_tree "$lane"; done
    wait 2>/dev/null || true
    if ((status)); then
        for log in "$work/error" "$work/output" "$work/core.build.err" "$work/core.out" "$work/core.err"; do
            [[ ! -s $log ]] || tail -n 60 "$log" >&2
        done
    fi
    if [[ ${VELVALIA_SPEC_KEEP:-0} == 1 ]]; then
        printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'spec-contracts: %s\n' "$*" >&2; exit 1; }
# The suite is charged two gate workers (tools/gate-suites.sh, handoff-check.sh)
# and uses exactly two: the longest independent section (proved requires) runs
# as a lane beside this shell, which runs the fixture loops and then the other
# lanes one at a time. Each lane owns its files and its log; logs print in a
# fixed order, and any lane failure fails the suite naming that lane.
lane() {
    local name=$1; shift
    ( "$@" ) > "$work/lane-$name.log" 2>&1 &
    lanes+=("$!")
    lane_names+=("$name")
}
join_lane() {
    local index=$1 status=0
    wait "${lanes[index]}" || status=$?
    # A reaped PID may be reused; cleanup only stops lanes that are still running.
    lanes[index]=
    if ((status)); then
        cat "$work/lane-${lane_names[index]}.log" >&2
        fail "${lane_names[index]} lane"
    fi
}
lane_names=()
core_lane() {
    # These independently authored IR programs run the ordinary checker and raw
    # interpreter directly. A successful text/binary parse is never an admission.
    mkdir "$work/core"
    sh tools/harness-closure.sh tests/fixtures/spec_contracts_core.vva "$work/core"
    "$compiler" build main.vva --source-dir "$work/core" --library-dir "$library" --grant out --no-store \
        -o "$work/core-program" > "$work/core.out" 2> "$work/core.build.err" || fail 'independent core build'
    "$work/core-program" > "$work/core.out" 2> "$work/core.err" || fail 'independent core execution'
    grep -Fxq 'specification-core: 66 scalar, 75 length, 72 owned-length, 18 arithmetic and 24 dyn malformed routes, runtime truths/traps, encodings and authenticated units passed' \
        "$work/core.out" || fail 'independent core result'
    grep -Fxq "constant-return proof: 3 positive, 12 forged or unsupported checker routes passed" "$work/core.out" || fail "independent core proof result"
    grep -Fxq "signed result range: 3 clamped and 3 bypass checker routes passed" "$work/core.out" || fail "independent signed range result"
    cat "$work/core.out"
    "$compiler" run main.vva --source-dir "$work/core" --library-dir "$library" --grant out \
        --engine interpreter --no-store > "$work/core.out" 2> "$work/core.build.err" || fail 'independent core interpreted execution'
    grep -Fxq 'specification-core: 66 scalar, 75 length, 72 owned-length, 18 arithmetic and 24 dyn malformed routes, runtime truths/traps, encodings and authenticated units passed' \
        "$work/core.out" || fail 'independent core interpreted result'
    grep -Fxq "constant-return proof: 3 positive, 12 forged or unsupported checker routes passed" "$work/core.out" || fail "independent core interpreted proof result"
    grep -Fxq "signed result range: 3 clamped and 3 bypass checker routes passed" "$work/core.out" || fail "independent signed range result"
}
proofs_lane() {
    bash tools/proved-bound-test.sh "$compiler"
    bash tools/signed-result-range-test.sh "$compiler"
}
lane requires bash tools/proved-requires-test.sh "$compiler"
values=0 traps=0 refusals=0
for name in values extra owned lengths generic methods methods_views traits containers arith; do
    for debug in on off; do
        for inline in 0 64; do
            for engine in native interpreter; do
                "$compiler" run "$fixtures/spec_contracts_$name.vva" --library-dir "$library" --no-store \
                    --engine "$engine" --debug-assertions "$debug" --inline-limit "$inline" \
                    > "$work/output" 2> "$work/error" || fail "$name/$engine/$debug/$inline"
                [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$name result"
                values=$((values + 1))
            done
        done
    done
    "$compiler" ir "$fixtures/spec_contracts_$name.vva" --library-dir "$library" --no-store \
        -o "$work/$name.vvair" > "$work/output" 2> "$work/error" || fail "$name IR export"
    grep -q '^requires ' "$work/$name.vvair" || fail 'text IR lost preconditions'
    grep -q '^ensures ' "$work/$name.vvair" || fail 'text IR lost postconditions'
    if [[ $name == traits ]]; then
        grep -q '^slot-requires @0/1:1 ' "$work/$name.vvair" || fail "trait slot lost precondition graph"
        grep -q '^slot-ensures @0/1:1 ' "$work/$name.vvair" || fail "trait slot lost postcondition graph"
    fi
    for engine in native interpreter; do
        "$compiler" run "$work/$name.vvair" --no-store --engine "$engine" \
            > "$work/output" 2> "$work/error" || fail "$name/$engine text IR"
        [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$name IR result"
        values=$((values + 1))
    done
done

while IFS='|' read -r name code line message expected grants; do
    options=()
    [[ $grants != out ]] || options=(--grant out)
    path="$fixtures/spec_contracts_$name.vva"
    "$compiler" ir "$path" --library-dir "$library" --no-store \
        -o "$work/$name.vvair" > "$work/output" 2> "$work/error" || fail "$name trap IR export"
    for route in source ir; do
        input=$path
        [[ $route == source ]] || input="$work/$name.vvair"
        for debug in on off; do
            [[ $route == source || $debug == on ]] || continue
            source_options=()
            [[ $route != source ]] || source_options=(--library-dir "$library" --debug-assertions "$debug")
            for engine in native interpreter; do
                status=0
                "$compiler" run "$input" --no-store "${options[@]}" "${source_options[@]}" \
                    --engine "$engine" --inline-limit 64 \
                    > "$work/output" 2> "$work/error" || status=$?
                [[ $status == 1 && $(< "$work/output") == "$expected" ]] || fail "$name/$route/$engine trap or effect"
                grep -Fxq "$path:$line: $code $message" "$work/error" || fail "$name/$route/$engine trap location"
                traps=$((traps + 1))
            done
        done
    done
done <<'CASES'
pre_failure|R0009|1|precondition failed||out
post_failure|R0010|1|postcondition failed|body ran|out
entry_failure|R0009|1|precondition failed||
unit_failure|R0010|1|postcondition failed||
dead_call|R0009|1|precondition failed||
owned_post|R0010|3|postcondition failed||
opaque_post|R0010|5|postcondition failed||
const_post|R0010|3|postcondition failed||
lengths_pre|R0009|1|precondition failed||
lengths_post|R0010|1|postcondition failed||
lengths_unsigned|R0009|1|precondition failed||
generic_pre|R0009|1|precondition failed||
generic_post|R0010|1|postcondition failed||
methods_pre|R0009|3|precondition failed||
methods_post|R0010|3|postcondition failed||
methods_impl_pre|R0009|3|precondition failed||
methods_generic_post|R0010|3|postcondition failed||
methods_combined_post|R0010|3|postcondition failed||
traits_static_pre|R0009|2|precondition failed||
traits_static_post|R0010|2|postcondition failed||
traits_borrowed_pre|R0009|2|precondition failed||
traits_borrowed_post|R0010|2|postcondition failed||
traits_owned_pre|R0009|2|precondition failed||
traits_owned_post|R0010|2|postcondition failed||
traits_generic_post|R0010|2|postcondition failed||
containers_pre|R0009|1|precondition failed||
containers_post|R0010|3|postcondition failed||
containers_loan_post|R0010|3|postcondition failed||
arith_pre|R0009|1|precondition failed||
arith_borrow|R0009|1|precondition failed||
arith_post|R0010|1|postcondition failed||
arith_growth_post|R0010|1|postcondition failed||
CASES

for engine in native interpreter; do
    status=0
    "$compiler" run "$fixtures/spec_contracts_lengths_body_trap.vva" --library-dir "$library" --no-store \
        --engine "$engine" > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "length body trap/$engine status"
    grep -Fq "length body trap" "$work/error" || fail "length body trap/$engine missing"
    ! grep -Fq "R0010" "$work/error" || fail "body trap ran length postcondition"
done

for engine in native interpreter; do
    status=0
    "$compiler" run "$fixtures/spec_contracts_containers_body_trap.vva" --library-dir "$library" --no-store \
        --engine "$engine" > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "owned container body trap/$engine status"
    grep -Fq "owned length body trap" "$work/error" || fail "owned container body trap/$engine missing"
    ! grep -Fq "R0010" "$work/error" || fail "owned container body trap ran postcondition"
done

for engine in native interpreter; do
    status=0
    "$compiler" run "$fixtures/spec_contracts_traits_body_trap.vva" --library-dir "$library" --no-store \
        --engine "$engine" > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "trait body trap/$engine status"
    grep -Fq "trait body trap" "$work/error" || fail "trait body trap/$engine missing"
    ! grep -Fq "R0010" "$work/error" || fail "body trap ran trait postcondition"
done

# Source refusal checks bind the diagnostic code, source coordinate and reason.
while IFS='|' read -r name location reason code; do
    [[ -n $name ]] || continue
    input="$fixtures/spec_contracts_refused/$name"
    status=0
    "$compiler" check "$input" --library-dir "$library" --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "$name refusal status"
    grep -Fq "$input:$location: $code " "$work/error" || fail "$name refusal location/code"
    grep -Fq "$reason" "$work/error" || fail "$name refusal reason"
    refusals=$((refusals + 1))
done < "$fixtures/spec_contracts_refused/expected.tsv"
for expression in 'x + 1 > 0' 'helper(x)' 'result == 0' 'x / 0 == 1' 'x as bool'; do
    cat > "$work/refused.vva" <<SOURCE
#[requires($expression)]
fn restricted(x: i64) -> i64 { x }
fn helper(x: i64) -> bool { x > 0 }
fn main() -> i64 { restricted(42) }
SOURCE
    status=0
    "$compiler" check "$work/refused.vva" --library-dir "$library" --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "non-fragment $expression admitted"
    grep -Eq "^$work/refused.vva:1:[0-9]+: E_CONTRACT " "$work/error" || fail "non-fragment $expression location"
    refusals=$((refusals + 1))
done

# This worker: the remaining lanes, one at a time, while proved requires runs.
lane core core_lane
join_lane 1
lane units bash tools/spec-contracts-units-test.sh "$compiler"
join_lane 2
lane proofs proofs_lane
join_lane 3
join_lane 0
for name in core requires units proofs; do cat "$work/lane-$name.log"; done
elapsed=$(awk -v start="$started" -v end="$(date +%s%N)" 'BEGIN { printf "%.3f", (end-start)/1000000000 }')
printf 'ok specification contracts: %s values, %s located traps, %s source refusals, raw IR and units (%ss)\n' "$values" "$traps" "$refusals" "$elapsed"
