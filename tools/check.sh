#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
check_started_ns=$(date +%s%N)
check_jobs="${VELVALIA_GATE_JOBS:-4}"
check_watchdog_scale="${VELVALIA_GATE_WATCHDOG_SCALE:-1}"
if [[ ! "$check_watchdog_scale" =~ ^[1-9][0-9]?$ ]]; then
    echo 'VELVALIA_GATE_WATCHDOG_SCALE must be an integer from 1 to 99' >&2
    exit 1
fi
# Scale the outer wall-clock watchdogs for slow hosts. The test programs
# and the mutator keep their own nontermination checks.
declare -a check_timeout=()
for check_seconds in 270 300 600 900 1200 1500 1800 2700; do
    check_timeout[$check_seconds]="$((check_seconds * check_watchdog_scale))s"
done
if [[ "$check_jobs" != 4 ]]; then
    echo 'VELVALIA_GATE_JOBS must be four (the process pool specimens exercise four workers)' >&2
    exit 1
fi
check_suite_jobs=$((check_jobs < 4 ? check_jobs : 4))
source tools/gate-suites.sh
source tools/gate-plan.sh
gate_shard=
gate_mode=run
case $#:${1:-} in
    0:) ;;
    1:--matrix) gate_mode=matrix ;;
    1:--list-suites) gate_mode=list ;;
    2:--list-suites) gate_mode=list; gate_shard=$2 ;;
    2:--shard) gate_shard=$2 ;;
    *) echo 'usage: check.sh [--shard NAME | --matrix | --list-suites [NAME]]' >&2; exit 2 ;;
esac
if [[ $# == 2 && -z $gate_shard ]]; then
    echo 'gate shard name must not be empty' >&2
    exit 2
fi
gate_plan tools/gate-shards.txt
if [[ -n $gate_shard ]] && { [[ ! $gate_shard =~ ^[a-z][a-z0-9-]*$ ]] || [[ ! -v gate_known_shards[$gate_shard] ]]; }; then
    echo "unknown gate shard: $gate_shard" >&2
    exit 2
fi
case $gate_mode in
    matrix) gate_matrix; exit ;;
    list) gate_list; exit ;;
esac
sh tools/ir-effects.sh --check
read -r check_load_start _ < /proc/loadavg
export VELVALIA_STORE="${VELVALIA_STORE:-target/store}"
export VELVALIA_STORE_KEY="${VELVALIA_STORE_KEY:-$(sh tools/store-key.sh || true)}"
mkdir -p "$VELVALIA_STORE"
check_reuse=()
if [[ -n "$VELVALIA_STORE_KEY" ]]; then check_reuse=(--store "$VELVALIA_STORE" --store-key "$VELVALIA_STORE_KEY"); fi
mkdir -p target/gate
step() {
    local label=$1
    shift
    local started_ns elapsed_ns offset_ns load_start load_end result=0
    read -r load_start _ < /proc/loadavg
    started_ns=$(date +%s%N)
    offset_ns=$((started_ns - check_started_ns))
    local details="target/gate/details-$label.log"
    local TIMEFORMAT="VELVALIA_GATE_CPU user_s=%U system_s=%S"
    { time "$@" >"$details" 2>&1; } 2>>"$details" || result=$?
    if ((result)); then
        local ended_ns failure_timing=
        if ended_ns=$(date +%s%N) && ((ended_ns >= started_ns)) && read -r load_end _ < /proc/loadavg; then
            printf -v failure_timing '; elapsed_ns=%s offset_ns=%s load=%s -> %s' \
                "$((ended_ns - started_ns))" "$offset_ns" "$load_start" "$load_end"
        fi
        printf 'FAIL %s (status %d, details %s)%s\n' "$label" "$result" "$details" "$failure_timing" >&2 || :
        cat "$details" >&2
        return "$result"
    fi
    elapsed_ns=$(($(date +%s%N)-started_ns))
    read -r load_end _ < /proc/loadavg
    awk -v label="$label" -v elapsed_ns="$elapsed_ns" -v before="$load_start" -v after="$load_end" -v offset_ns="$offset_ns" '
        label ~ /^macro-origins-/ && /^macro-origins (shard |scope=|entry=)/ { print }
        label == "bootstrap" && /^ok bootstrap handoff / { print }
        /^VELVALIA_GATE_WORKER / { sub(/^VELVALIA_GATE_WORKER /, ""); printf "gate worker suite=%s %s\n", label, $0 }
        /^VELVALIA_GATE_CPU / { sub(/^VELVALIA_GATE_CPU /, ""); printf "gate cpu suite=%s %s\n", label, $0 }
        /^VELVALIA_STATS / {
            if (match($0, /"test_reused":[0-9]+/)) {
                value=substr($0, RSTART, RLENGTH); sub(/^[^:]*:/, "", value)
                reused += value; counted=1
            }
            if (match($0, /"test_rerun":[0-9]+/)) {
                value=substr($0, RSTART, RLENGTH); sub(/^[^:]*:/, "", value)
                rerun += value
            }
        }
        /^VELVALIA_CLOSED_GATE / {
            for (i=1; i<=NF; i++) {
                if ($i ~ /^reused=/) { value=$i; sub(/^reused=/, "", value); reused += value }
                if ($i ~ /^rerun=/) { value=$i; sub(/^rerun=/, "", value); rerun += value }
            }
            counted=1; closed=1
        }
        END {
            printf "ok %s (%.3f s, load %s -> %s; gate+%.3f..%.3f s)", label, elapsed_ns / 1000000000, before, after, offset_ns / 1000000000, (offset_ns + elapsed_ns) / 1000000000
            if (closed) printf "; cases reused=%d rerun=%d (authenticated exact stable runner, sealed ELF, checked closure and closed input contract)", reused, rerun
            else if (counted && reused + rerun > 0) printf "; cases reused=%d rerun=%d (authenticated producer and input closure; misses/open effects rerun)", reused, rerun
            else printf "; rerun suite (live host observations or fresh admission)"
            printf "\n"
        }
    ' "$details"
}
shared_step() { step "$@"; }
serial_step() {
    if gate_selected "$1"; then step "$@"; fi
}
gate_before_bootstrap
check_binary=target/velvalia
toolchain() (
    toolchain_directory=target/gate/toolchain-work
    mkdir "$toolchain_directory" || { echo "toolchain fixture directory is already claimed" >&2; exit 1; }
    trap 'rm -rf "$toolchain_directory"' EXIT HUP INT TERM
    timeout --kill-after=10s "${check_timeout[900]}" target/gate/toolchain-test "$check_binary" "$toolchain_directory" "${check_reuse[@]}"
)
world_cases() (
    world_directory=$(mktemp -d target/gate/world.XXXXXX)
    trap 'rm -rf "$world_directory"' EXIT HUP INT TERM
    timeout --kill-after=10s "${check_timeout[600]}" target/gate/world-test "$check_binary" "$world_directory"
)
diagnostic_cases() {
    bash tools/gate-worker-profile.sh timeout --kill-after=10s "${check_timeout[600]}" "$check_binary" test tests/diagnostics --stats "${check_reuse[@]}" || return 1
    timeout --kill-after=10s "${check_timeout[600]}" sh tests/diagnostics/test_library_directory.sh "$check_binary" || return 1
    sh tests/diagnostics/mutation_no_store.sh "$check_binary"
}
semantics() {
    timeout --kill-after=10s "${check_timeout[600]}" target/gate/closed/live
}

generate() {
    rm -rf target/gate/generated
    mkdir -p target/gate/generated
    "$check_binary" generate --self-test || return 1
    "$check_binary" generate values 601 100 -o target/gate/generated/values || return 1
    "$check_binary" generate ownership 601 100 -o target/gate/generated/ownership || return 1
    "$check_binary" generate output 601 50 -o target/gate/generated/output || return 1
    "$check_binary" generate drops 1201 100 -o target/gate/generated/drops || return 1
    "$check_binary" generate sugar 1301 216 -o target/gate/generated/sugar || return 1
    "$check_binary" generate closures 1501 44 -o target/gate/generated/closures || return 1
    "$check_binary" generate integers 0 0 -o target/gate/generated/integers || return 1
}
gate_prepare
# Each suite declares its worker count. The scheduler never exceeds the shared
# host allowance; a worker's native child runs while its compiler waits.
check_logs=()
declare -A check_weights=()
check_active=0
check_failed=0
wait_finished() {
    local finished= status=0
    # Do not leave idle workers behind a long-running earlier suite.
    wait -n -p finished "${!check_weights[@]}" || status=$?
    if [[ -z "${finished:-}" ]]; then
        # Bash may already have reaped every completed child before wait -n.
        # Explicit wait still retrieves its status; all registered PIDs are ours.
        for finished in "${!check_weights[@]}"; do break; done
        status=0
        wait "$finished" || status=$?
    fi
    if ((status)); then check_failed=1; fi
    check_active=$((check_active - check_weights[$finished]))
    unset 'check_weights[$finished]'
}
parallel_step() {
    local weight=$1
    shift
    if ! gate_selected "$1"; then return 0; fi
    while ((check_active + weight > check_jobs)); do wait_finished; done
    local log="target/gate/$1.log"
    (step "$@") >"$log" 2>&1 &
    check_weights[$!]=$weight
    check_logs+=("$log")
    check_active=$((check_active + weight))
}
macro_origin_step() {
    local engine=${1#--} entry=${2:-main} started_ns status=0
    started_ns=$(date +%s%N)
    timeout --kill-after=10s "${check_timeout[1800]}" bash tools/macro-origin-test.sh "$check_binary" "$@" || status=$?
    printf 'macro-origins shard path=tests/fixtures/macro_origins.vva#%s engine=%s status=%d elapsed_ns=%d\n' \
        "$entry" "$engine" "$status" "$(($(date +%s%N) - started_ns))"
    return "$status"
}
macro_origin_type_fragment_lexical() {
    local scope status=0
    for scope in type_origins fragment_token_origins lexical_origins pattern_origins; do
        macro_origin_step --interpreter "$scope" || status=$?
    done
    return "$status"
}
gate_parallel_suites
while ((check_active)); do wait_finished; done
for log in "${check_logs[@]}"; do cat "$log"; done
awk '
    /; cases reused=/ {
        for (i=1; i<=NF; i++) {
            if ($i ~ /^reused=/) { value=$i; sub(/^reused=/, "", value); reused += value }
            if ($i ~ /^rerun=/) { value=$i; sub(/^rerun=/, "", value); rerun += value }
        }
    }
    END { printf "ok gate selection: skipped %d case requests on authenticated exact compiler/input closure or stable runner/sealed ELF/checked closure/closed contract equality; reran %d misses/open effects; host suites rerun\n", reused, rerun }
' "${check_logs[@]}" </dev/null
if ((check_failed)); then exit 1; fi
# These four suites stay together; the plan validator enforces that dependency.
if gate_selected macro-origins-native; then
    if ! awk '
        /^macro-origins scope=/ && $3 ~ /^cases=[0-9]+$/ {
            scopes[$2]++
            records++
            total += substr($3, length("cases=") + 1)
        }
        END {
            if (records != 6 || total != 131) exit 1
            if (scopes["scope=expression_origins"] != 1 || scopes["scope=statement_origins"] != 1 ||
                scopes["scope=type_origins"] != 1 || scopes["scope=fragment_token_origins"] != 1 ||
                scopes["scope=lexical_origins"] != 1 || scopes["scope=pattern_origins"] != 1) exit 1
        }
    ' "${check_logs[@]}"; then
        echo 'FAIL macro-origins (expected six interpreter scopes and 131 controls)' >&2
        exit 1
    fi
    printf 'ok macro-origins (131 malformed origins; statement and pattern positions/splices/roles/rules; both engines)\n'
fi
gate_after_parallel
check_elapsed_ns=$(($(date +%s%N)-check_started_ns))
read -r check_load_end _ < /proc/loadavg
awk -v elapsed_ns="$check_elapsed_ns" -v before="$check_load_start" -v after="$check_load_end" 'BEGIN { printf "ok gate (%.3f s, load %s -> %s)\n", elapsed_ns / 1000000000, before, after }'
