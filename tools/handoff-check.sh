#!/usr/bin/env bash
# Fast current-source fixed point and regression surface; the full gate is separate.
set -euo pipefail
usage() { printf 'usage: %s COMPILER [BASELINE]\n' "$0" >&2; exit 2; }
[[ $# == 1 || $# == 2 ]] || usage
producer=$(realpath -- "$1")
baseline=
[[ $# == 1 ]] || baseline=$(realpath -- "$2")
[[ -f $producer && -x $producer ]] || { printf 'not an executable compiler: %s\n' "$producer" >&2; exit 2; }
[[ -z $baseline || ( -f $baseline && -x $baseline ) ]] || {
    printf 'not an executable baseline: %s\n' "$baseline" >&2; exit 2;
}
jobs=${VELVALIA_GATE_JOBS:-4}
[[ $jobs =~ ^[2-4]$ ]] || { printf 'VELVALIA_GATE_JOBS must be between two and four\n' >&2; exit 2; }
watchdog_scale=${VELVALIA_GATE_WATCHDOG_SCALE:-1}
if [[ ! "$watchdog_scale" =~ ^[1-9][0-9]?$ ]]; then
    echo 'VELVALIA_GATE_WATCHDOG_SCALE must be an integer from 1 to 99' >&2
    exit 1
fi
cd "$(dirname "$0")/.."
mkdir -p target
umask 077
work=$(mktemp -d "$PWD/target/handoff-check.XXXXXX")
started_ns=$(date +%s%N)
declare -A weights=() labels=() starts=()
active=0 failed=0 completed=0
printf 'suite\tseconds\tstatus\tworkers\n' > "$work/timings.tsv"

cleanup() {
    local status=$? pid attempt live
    trap - EXIT HUP INT TERM
    # Each registered child owns its process group, including timeout and all of
    # the suite's compilers. Reap our groups only; leave other worktrees alone.
    for pid in "${!weights[@]}"; do kill -TERM -- "-$pid" 2>/dev/null || :; done
    if ((active)); then
        for attempt in {1..20}; do
            live=0
            for pid in "${!weights[@]}"; do
                if kill -0 -- "-$pid" 2>/dev/null; then live=1; fi
            done
            ((live)) || break
            sleep 0.1
        done
        for pid in "${!weights[@]}"; do kill -KILL -- "-$pid" 2>/dev/null || :; done
        for pid in "${!weights[@]}"; do wait "$pid" 2>/dev/null || :; done
    fi
    rm -f -- "$work/producer" "$work/baseline" "$work"/generation-* "$work"/baseline-generation-*
    if ((status)); then printf 'handoff-check failed; logs: %s\n' "$work" >&2; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM

# Snapshot inputs before any build, including when both arguments name the same
# target/velvalia. This command never publishes over the caller's compiler.
cp -- "$producer" "$work/producer"
[[ -z $baseline ]] || cp -- "$baseline" "$work/baseline"

handoff_build() {
    "$1" build src/main.vva --library-dir library --runtime-source library/runtime.vva \
        --inline-limit 64 --no-store -o "$2"
}
handoff_bootstrap() {
    local directory=$1
    handoff_build "$directory/producer" "$directory/generation-1"
    handoff_build "$directory/generation-1" "$directory/generation-2"
    if ! cmp -s "$directory/generation-1" "$directory/generation-2"; then
        # As in bootstrap.sh, one stale-emitter bridge is allowed, followed by
        # two consecutive current-emitter generations that must be identical.
        handoff_build "$directory/generation-2" "$directory/generation-3"
        cmp "$directory/generation-2" "$directory/generation-3"
        printf 'ok handoff bootstrap: current-emitter bridge, then byte-identical generations\n'
    else
        printf 'ok handoff bootstrap: two byte-identical generations\n'
    fi
    "$directory/generation-2" check-library --library-dir library --no-store
}
handoff_baseline() {
    local directory=$1
    # BASELINE is an alternate producer, not the historical "before" oracle in
    # recovery fixtures. Its output must reach the already proved fixed point.
    handoff_build "$directory/baseline" "$directory/baseline-generation-1"
    if ! cmp -s "$directory/baseline-generation-1" "$directory/generation-2"; then
        handoff_build "$directory/baseline-generation-1" "$directory/baseline-generation-2"
        cmp "$directory/baseline-generation-2" "$directory/generation-2"
    fi
    printf 'ok handoff baseline: same current-source compiler bytes\n'
}
handoff_macro_imports() {
    local compiler=$1 mode limit
    # The complete provider/origin matrix is split between check.sh and the witness. These ordinary
    # import cases cover both engines, both configurations and inline limits.
    for mode in off on; do
        for limit in 0 64; do
            "$compiler" test tests/conformance/macro_imports --library-dir library \
                --debug-assertions "$mode" --inline-limit "$limit" --jobs 1 --no-store
        done
    done
}
handoff_join_order() {
    local compiler=$1 mode
    for mode in off on; do
        "$compiler" test tests/conformance/join_order --library-dir library \
            --debug-assertions "$mode" --jobs 1 --no-store
    done
}
export -f handoff_build handoff_bootstrap handoff_baseline handoff_macro_imports handoff_join_order

wait_finished() {
    local finished= status=0 label begin end recorded elapsed_ns weight
    wait -n -p finished "${!weights[@]}" || status=$?
    if [[ -z ${finished:-} ]]; then
        # Bash may already have reaped completed jobs before wait -n sees them.
        for finished in "${!weights[@]}"; do break; done
        status=0
        wait "$finished" || status=$?
    fi
    label=${labels[$finished]}
    begin=${starts[$finished]}
    end=$(date +%s%N)
    weight=${weights[$finished]}
    if [[ -f $work/$label.time ]]; then
        read -r begin end recorded < "$work/$label.time"
        # A signal can arrive after the command wrote its timing.
        if ((status == 0 && recorded != 0)); then status=$recorded; fi
    fi
    elapsed_ns=$((end - begin))
    awk -v name="$label" -v ns="$elapsed_ns" -v status="$status" -v workers="$weight" \
        'BEGIN { printf "%s\t%.3f\t%d\t%d\n", name, ns/1000000000, status, workers }' >> "$work/timings.tsv"
    awk -v name="$label" -v ns="$elapsed_ns" -v status="$status" -v workers="$weight" \
        'BEGIN { printf "%s handoff %s (%.3f s; status=%d; workers=%d)\n", status ? "FAIL" : "ok", name, ns/1000000000, status, workers }'
    if ((status)); then
        failed=1
        tail -n 60 "$work/$label.log" >&2
    fi
    active=$((active - weight))
    completed=$((completed + 1))
    unset 'weights[$finished]' 'labels[$finished]' 'starts[$finished]'
}
launch() {
    local weight=$1 label=$2
    shift 2
    local watchdog=1200s
    if [[ $1 == --watchdog ]]; then
        watchdog=$2
        shift 2
    fi
    # Scale both the outer watchdog and any shorter timeout prefixed to
    # the suite. Leave the kill grace and the suite's own arguments alone.
    local whole_seconds='^([1-9][0-9]*)s$'
    if [[ $watchdog =~ $whole_seconds ]]; then
        watchdog="$((BASH_REMATCH[1] * watchdog_scale))s"
    fi
    if [[ $1 == timeout && ${2-} == --kill-after=* && ${3-} =~ $whole_seconds ]]; then
        set -- "$1" "$2" "$((BASH_REMATCH[1] * watchdog_scale))s" "${@:4}"
    fi
    while ((active + weight > jobs)); do wait_finished; done
    local begin pid
    begin=$(date +%s%N)
    # setsid makes cancellation reach the whole suite; timeout is a generous
    # nontermination watchdog, not the measured ten-minute performance target.
    # The default stays above the longest inner watchdog (900 s). Matrices
    # also include parser, cache, edit and unit controls after their case runs.
    setsid timeout --kill-after=10s "$watchdog" bash -c '
        timing=$1
        shift
        begin=$(date +%s%N)
        status=0
        "$@" || status=$?
        end=$(date +%s%N)
        printf "%s %s %s\n" "$begin" "$end" "$status" > "$timing"
        exit "$status"
    ' -- "$work/$label.time" "$@" > "$work/$label.log" 2>&1 &
    pid=$!
    weights[$pid]=$weight
    labels[$pid]=$label
    starts[$pid]=$begin
    active=$((active + weight))
}

launch 1 driver-roots sh tools/check-roots.sh
wait_finished
((failed == 0)) || exit 1
launch 1 harness-closure sh tools/harness-closure.sh
wait_finished
((failed == 0)) || exit 1
launch 1 harness-closure-test sh tools/harness-closure-test.sh
launch 1 parallel-suites bash tools/parallel-suites-test.sh
while ((active)); do wait_finished; done
((failed == 0)) || exit 1
launch 1 bootstrap bash -euc 'handoff_bootstrap "$@"' -- "$work"
wait_finished
((failed == 0)) || exit 1
compiler=$work/generation-2

# Longest measured independent suites first. Every process pool is included in
# its declared weight; the remaining shell suites use one worker each.
# The combined specification suite took about 34 minutes on its own after D3a.
# Start it first and leave headroom for overlap with the other suites.
launch 2 specification-contracts --watchdog 3600s bash tools/spec-contracts-test.sh "$compiler"
launch 1 attributes-cfg bash tools/attributes-cfg-test.sh "$compiler"
launch 1 block-items timeout --kill-after=10s 270s bash tools/block-items-test.sh "$compiler"
launch 1 inherent-locality bash tools/inherent-locality-test.sh "$compiler"
launch 1 cells timeout --kill-after=10s 600s bash tools/cells-test.sh "$compiler"
launch 1 no-std bash tools/no-std-test.sh "$compiler"
launch 1 immutable-statics bash tools/immutable-statics-test.sh "$compiler"
launch 2 macro-patterns env VELVALIA_MACRO_PATTERN_JOBS=2 bash tools/macro-pattern-parity.sh "$compiler"
launch 1 macro-imports bash -euc 'handoff_macro_imports "$@"' -- "$compiler"
launch 1 generated-macro-definitions timeout --kill-after=10s 270s bash tools/generated-macro-definitions-test.sh "$compiler"
launch 1 impl-member-macros bash tools/impl-member-macros-test.sh "$compiler"
launch 1 qualified-recovery bash tools/qualified-recovery-test.sh "$compiler"
launch 1 fragment-integrity bash tools/fragment-integrity-test.sh "$compiler"
launch 1 match-footprint bash tools/match-footprint-test.sh "$compiler"
[[ -z $baseline ]] || launch 1 baseline-bootstrap bash -euc 'handoff_baseline "$@"' -- "$work"
launch 1 partial-import bash tools/partial-import-test.sh "$compiler"
launch 1 macro-statements bash tools/macro-statement-test.sh "$compiler"
launch 1 partial-check bash tools/partial-check-test.sh --core-only "$compiler"
launch 1 trait-default bash tools/trait-default-test.sh "$compiler"
launch 1 trait-contract timeout --kill-after=10s 300s bash tools/trait-contract-test.sh "$compiler"
launch 1 trait-regions bash tools/trait-regions-test.sh "$compiler"
launch 1 lending-callables bash tools/lending-callables-test.sh "$compiler"
launch 1 dyn-traits timeout --kill-after=10s 270s bash tools/dyn-trait-test.sh "$compiler"
launch 1 partial-nominal timeout --kill-after=10s 300s bash tools/partial-nominal-test.sh "$compiler"
launch 1 nominal-derive timeout --kill-after=10s 600s bash tools/nominal-derive-test.sh "$compiler"
launch 1 census-identity bash tools/census-identity-test.sh "$compiler"
launch 1 f32 bash tools/f32-test.sh "$compiler"
launch 1 join-order bash -euc 'handoff_join_order "$@"' -- "$compiler"
launch 1 container-closure timeout --kill-after=10s 900s bash tools/container-closure-test.sh "$compiler"
launch 1 structure-refactor bash tools/structure-refactor-test.sh "$compiler"
launch 1 authority-ceiling timeout --kill-after=10s 600s bash tools/authority-ceiling-test.sh "$compiler"
launch 1 trait-authority timeout --kill-after=10s 600s bash tools/trait-authority-test.sh "$compiler"
launch 1 semantic-query bash tools/semantic-query-test.sh "$compiler"
launch 1 qualified-paths bash tools/qualified-paths-test.sh "$compiler"
launch 1 self-item bash tools/self-item-test.sh "$compiler"
launch 1 declarative-macros bash tools/declarative-macro-test.sh "$compiler"
launch 1 macro-pattern-recovery bash tools/macro-pattern-recovery-test.sh "$compiler"
launch 1 independence sh tools/check-independence.sh
launch 2 import-precedence bash tools/import-precedence-test.sh "$compiler"
# All three partial-check parts ran once. attributes-cfg includes attribute-parser
# (48 controls on both engines plus two native depth checks).
while ((active)); do wait_finished; done
((failed == 0)) || exit 1
elapsed_ns=$(($(date +%s%N) - started_ns))
awk -v ns="$elapsed_ns" -v jobs="$jobs" -v suites="$completed" -v logs="$work" \
    'BEGIN { printf "ok handoff-check (%.3f s; jobs=%d; suites=%d); logs: %s\n", ns/1000000000, jobs, suites, logs }'
