#!/usr/bin/env bash
# Frozen producer workload. Run serially on a reserved CPU and keep the raw observations.
set -euo pipefail
usage() {
    echo "usage: $0 COMPILER BASELINE NEW-RESULT-DIRECTORY [--repeat] [GRAPH-DIRECTORY]" >&2
    exit 2
}
(( $# >= 3 )) || usage
candidate=$(realpath "$1")
baseline=$(realpath "$2")
out=$(realpath -m "$3")
shift 3
graphs=
kinds=(http map compiler)
pairs=6
if [[ ${1:-} == --repeat ]]; then
    kinds=(http map)
    pairs=18
    shift
fi
(( $# <= 1 )) || usage
if (( $# )); then
    graphs=$(realpath "$1")
    kinds=(ascending descending fanout sparse alternating)
fi
cd "$(dirname "$0")/.."
mkdir "$out"
mkdir "$out/source" "$out/raw"
parent=e597fad99463f97bd5ae608f779e407e62e41b36
git archive "$parent" src library bench/{common,http_parse,string_map}.vva | tar -x -C "$out/source"
{
    git rev-parse HEAD
    git diff --stat HEAD -- src library
    git ls-files -s -- src library | sha256sum
    sha256sum "$baseline" "$candidate"
    uname -a
    grep -m1 'model name' /proc/cpuinfo
    grep -E 'Cpus_allowed_list|Mems_allowed_list' /proc/self/status
    head -3 /proc/meminfo
    head -1 /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor || true
} > "$out/host"
cp "$baseline" "$out/A"
cp "$candidate" "$out/B"
cd "$out/source"
mkdir http
cp bench/http_parse.vva http/main.vva
cp bench/common.vva library/http_protocol.vva http/
compare() {
    local reference=$1 file=$2
    if [[ -e "$reference" ]]; then cmp "$reference" "$file"; else cp "$file" "$reference"; fi
}
measure() {
    local label=$1
    shift
    local prefix="$out/raw/$label"
    cat /proc/loadavg > "$prefix.load"
    printf '%q ' "$@" > "$prefix.command"
    /usr/bin/time -f '%e %U %S %M %x' -o "$prefix.time" "$@" > "$prefix.out" 2> "$prefix.err" ||
        { cat "$prefix.err" >&2; return 1; }
    cat /proc/loadavg >> "$prefix.load"
    printf '%s ' "$label"
    cat "$prefix.time"
}
run() {
    local kind=$1 label="$1-$2-$3" side=$3 source small full check default
    local args=(--inline-limit 64 --library-dir library --runtime-source library/runtime.vva)
    case $kind in
        compiler) source=src/main.vva ;;
        http) source=http/main.vva ;;
        map) source=bench/string_map.vva ;;
        *)
            source="$graphs/$kind.vvair"
            local entry=f0
            if [[ $kind == descending || $kind == sparse ]]; then entry=f4095; fi
            args=(--inline-limit 0 --entry "$entry")
            ;;
    esac
    measure "$label" "$out/$side" build "$source" "${args[@]}" --no-store --stats -o "$out/image"
    test ! -s "$out/raw/$label.out"
    test "$(wc -l < "$out/raw/$label.err")" -eq 1
    grep -q '^VELVALIA_STATS .*"stopped_stage":"done".*"build_reused":0' "$out/raw/$label.err"
    compare "$out/$kind.image" "$out/image"
    if [[ -n $graphs ]]; then
        cmp "$out/image" "$graphs/$kind-4096.bytes"
        measure "$label-run" "$out/$side" run "$source" "${args[@]}" --no-store --engine native
        printf '42\n' | cmp - "$out/raw/$label-run.out"
    elif [[ $kind == compiler ]]; then
        measure "$label-run" "$out/image" ir bench/string_map.vva --library-dir library --no-store
    else
        if [[ $kind == http ]]; then
            small=(13 7)
            full=(200000 7)
            check=2617
            default=40100000
        else
            small=(13 19 7)
            full=(500000 4096 7)
            check=15034779078021385243
            default=404003134370447142
        fi
        measure "$label-small" "$out/image" "${small[@]}"
        test ! -s "$out/raw/$label-small.err"
        printf '%s\n' "$check" | cmp - "$out/raw/$label-small.out"
        compare "$out/$kind.small" "$out/raw/$label-small.out"
        measure "$label-run" "$out/image" "${full[@]}"
        printf '%s\n' "$default" | cmp - "$out/raw/$label-run.out"
    fi
    test ! -s "$out/raw/$label-run.err"
    test -s "$out/raw/$label-run.out"
    compare "$out/$kind.stdout" "$out/raw/$label-run.out"
}
for kind in "${kinds[@]}"; do
    run "$kind" warm A
    run "$kind" warm B
    for ((pair=1; pair<=pairs; pair++)); do
        if ((pair % 2)); then order=(A B); else order=(B A); fi
        for side in "${order[@]}"; do run "$kind" "$pair" "$side"; done
    done
done
sha256sum "$out"/*.image "$out"/*.stdout
