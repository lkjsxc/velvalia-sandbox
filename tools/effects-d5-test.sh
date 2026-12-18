#!/bin/bash
# Reproduce every authored current/proposed program, including expected refusals
# and explicitly expected protocol counterexamples. Outputs remain under target/.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${1:-target/velvalia}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler";; esac
output=${2:-target/effects-d5/latest}
mkdir -p "$output"
output=$(cd "$output" && pwd)
root="$PWD/experiments/effects-d5"
export VELVALIA_GATE_JOBS=4
bash "$root/oracle-test.sh" > "$output/oracle-controls.log"
fail() { echo "FAIL effects-d5: $*" >&2; exit 1; }
first_code() { sed -n 's/.*: \(E_[A-Z_0-9]*\) .*/\1/p' "$1" | head -n 1; }
run_command() {
    local name=$1
    shift
    set +e
    timeout 120 "$@" > "$output/$name.out" 2> "$output/$name.err"
    command_status=$?
    set -e
}
# A new fixture cannot silently fall out of the report.
find "$root" -maxdepth 1 -type f \( -name 'c_*.vva' -o -name 'p_*.vva' \) -printf '%f\n' |
    sed 's/\.vva$//' | sort > "$output/files"
awk '!/^#/ && NF {print $1}' "$root/cases.tsv" | sort > "$output/listed"
cmp "$output/files" "$output/listed" || fail "fixture inventory differs from manifest"
test -z "$(uniq -d "$output/listed")" || fail "duplicate manifest program"
printf 'program\tcheck\tnative\tinterpreter\tir\toracle\n' | tee "$output/results.tsv"
while IFS=$'\t' read -r name expected_check profile expected oracle_expectation; do
    [[ -z "$name" || "$name" == \#* ]] && continue
    source="$root/$name.vva"
    run_command "$name.check" "$compiler" check "$source"
    if [[ "$expected_check" != accept ]]; then
        [[ $command_status == 1 ]] || fail "$name expected a checker refusal, exit=$command_status"
        [[ "$(first_code "$output/$name.check.err")" == "$expected_check" ]] ||
            fail "$name wrong check diagnostic: $(head -n 1 "$output/$name.check.err")"
        for engine in native interpreter; do
            run_command "$name.$engine" "$compiler" run "$source" --engine "$engine"
            [[ $command_status == 1 ]] || fail "$name/$engine was not refused before execution"
            [[ "$(first_code "$output/$name.$engine.err")" == "$expected_check" ]] ||
                fail "$name/$engine wrong refusal"
            [[ ! -s "$output/$name.$engine.out" ]] || fail "$name/$engine emitted program output"
        done
        printf '%s\t%s\trefused:%s\trefused:%s\tnot-emitted\t-\n' \
            "$name" "$expected_check" "$expected_check" "$expected_check" | tee -a "$output/results.tsv"
        continue
    fi
    [[ $command_status == 0 ]] || fail "$name did not check: $(head -n 1 "$output/$name.check.err")"
    for engine in native interpreter; do
        run_command "$name.$engine" "$compiler" run "$source" --engine "$engine"
        [[ $command_status == 0 ]] || fail "$name/$engine exited $command_status: $(head -n 1 "$output/$name.$engine.err")"
        [[ ! -s "$output/$name.$engine.err" ]] || fail "$name/$engine unexpected stderr"
    done
    cmp "$output/$name.native.out" "$output/$name.interpreter.out" || fail "$name engine divergence"
    run_command "$name.export" "$compiler" ir "$source" -o "$output/$name.vvair"
    [[ $command_status == 0 ]] || fail "$name IR export failed"
    run_command "$name.ir-check" "$compiler" check "$output/$name.vvair"
    [[ $command_status == 0 ]] || fail "$name independently serialized IR refused"
    for engine in native interpreter; do
        run_command "$name.ir-$engine" "$compiler" run "$output/$name.vvair" --engine "$engine"
        [[ $command_status == 0 ]] || fail "$name IR/$engine exited $command_status"
        cmp "$output/$name.native.out" "$output/$name.ir-$engine.out" || fail "$name source/IR mismatch"
    done
    set +e
    awk -v profile="$profile" -v expected="$expected" -f "$root/oracle.awk" \
        "$output/$name.native.out" > "$output/$name.oracle.out" 2> "$output/$name.oracle.err"
    oracle_status=$?
    set -e
    if [[ "$oracle_expectation" == pass ]]; then
        [[ $oracle_status == 0 ]] || fail "$name protocol violation: $(cat "$output/$name.oracle.err")"
        oracle_result=pass
    else
        [[ $oracle_status == 1 ]] || fail "$name known counterexample no longer violates the oracle"
        bash "$root/check-counterexample.sh" "$oracle_expectation" \
            "$output/$name.native.out" "$output/$name.oracle.err" ||
            fail "$name does not reproduce its specific counterexample"
        oracle_result=E_D5_PROTOCOL-expected
    fi
    printf '%s\taccept\texit0\texit0\tparity\t%s\n' "$name" "$oracle_result" | tee -a "$output/results.tsv"
done < "$root/cases.tsv"
# Compare identical workload observations across the two authored surfaces.
for pair in 'c_delivery_join p_delivery_join' 'c_delivery_cancel p_delivery_cancel' \
    'c_delivery_cancel p_delivery_abandon' 'c_delivery_wrong p_delivery_wrong' \
    'c_race_timeout p_race_timeout' 'c_race_work p_race_work' \
    'c_generator p_generator' 'c_abort p_abort' 'c_callback p_callback' \
    'c_batch_workaround p_batch'; do
    read -r current proposed <<< "$pair"
    cmp "$output/$current.native.out" "$output/$proposed.native.out" ||
        fail "surface observation mismatch: $pair"
done
# The corresponding source refusal also holds at the independent raw-IR boundary.
awk -f "$root/raw-control.awk" "$output/p_suspend_basic.vvair" > "$output/ir_suspension_use_after_move.vvair"
run_command ir_suspension_use_after_move.check "$compiler" check "$output/ir_suspension_use_after_move.vvair"
[[ $command_status == 1 ]] && [[ "$(first_code "$output/ir_suspension_use_after_move.check.err")" == E_MOVE ]] ||
    fail "raw suspension use-after-move was not refused"
for engine in native interpreter; do
    run_command "ir_suspension_use_after_move.$engine" "$compiler" run "$output/ir_suspension_use_after_move.vvair" --engine "$engine"
    [[ $command_status == 1 ]] && [[ "$(first_code "$output/ir_suspension_use_after_move.$engine.err")" == E_MOVE ]] ||
        fail "raw suspension mutation/$engine was not refused"
    [[ ! -s "$output/ir_suspension_use_after_move.$engine.out" ]] || fail "raw rejected mutation produced output"
done
printf 'ir_suspension_use_after_move\tE_MOVE\trefused:E_MOVE\trefused:E_MOVE\tmutated\t-\n' | tee -a "$output/results.tsv"
printf 'ok effects-d5 %s source programs plus one raw-IR control; both engines agree; protocol limits reproduced\n' \
    "$(wc -l < "$output/listed")"
