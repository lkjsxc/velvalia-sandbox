#!/usr/bin/env bash
# Score frozen first submissions. The baseline archive is included automatically.
# Other cohorts: LABEL=DIR or LABEL:MODE=DIR (repeated label permits disjoint shards).
# --explicit-only skips the legacy baseline population, not control checks.
# Optional pre-existing control receipts can be supplied with CONTROL_ROOTS
# (colon-separated directories); use only receipts from this exact oracle.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo"
explicit_only=0
if [[ ${1:-} = --explicit-only ]]; then explicit_only=1; shift; fi
if [[ $# -lt 1 ]]; then echo "usage: $0 [--explicit-only] OUT [LABEL[:MODE]=COHORT ...]" >&2; exit 2; fi
out=$(realpath -m "$1"); shift
mkdir "$out"
mkdir "$out/baseline" "$out/controls" "$out/candidates"
if [[ $explicit_only = 0 ]]; then tar -xzf bench/compiler-stranger-data/baseline-first-proposals.tar.gz -C "$out/baseline"; fi
cases=$(jq -r '.cases[].id' bench/compiler-stranger-cases.json)
# Controls are intentionally explicit; newly qualified cases require a killed near-miss.
for id in $cases; do
    for variant in target parent near-miss; do
        dest="$out/controls/$id-$variant"
        IFS=: read -ra roots <<< "${CONTROL_ROOTS:-}"
        for root in "${roots[@]}"; do
            if [[ -f $root/$id-$variant/result.json ]]; then
                mkdir "$dest"
                cp "$root/$id-$variant/"{result.json,build.log,behavior.log,compiler.sha256} "$dest/" 2>/dev/null || true
                break
            fi
        done
        if [[ ! -e $dest ]]; then printf '%s\t%s\t%s\n' "$dest" "$id" "$variant"; fi
    done
done > "$out/control-plan.tsv"
# Unimplemented oracle cases have explicit unavailable controls; no full builds.
while IFS=$'\t' read -r dest id variant; do
    if [[ $id = 6 ]]; then
        mkdir "$dest"
        jq -n --argjson case "$id" --arg input "$variant" '{case:$case,input:$input,result:"unavailable",stage:"no-oracle"}' > "$dest/result.json"
    else
        printf '%s\0%s\0%s\0' "$dest" "$id" "$variant"
    fi
done < "$out/control-plan.tsv" | xargs -0 -r -n3 -P4 "$repo/bench/compiler-stranger-behavior.sh"
# A near-miss is an additional negative control where implemented. Preserve
# ambiguous or unsuccessful legacy near-misses instead of changing their score.
: > "$out/covered.tsv"
for id in $cases; do
    parent=$(jq -r .result "$out/controls/$id-parent/result.json")
    target=$(jq -r .result "$out/controls/$id-target/result.json")
    near=$(jq -r '.result + ":" + .stage' "$out/controls/$id-near-miss/result.json")
    case "$id" in 4|9|11|12|17|20) [[ $near = fail:behavior ]] || continue;; esac
    if [[ $parent = fail && $target = pass ]]; then printf '%s\t%s\n' "$id" "$near" >> "$out/covered.tsv"; fi
done
# Record one row per archived trial, including unavailable or empty proposals.
record() {
    local label=$1 dir=$2 mode=$3 state trial id checker exact snapshot key changed bytes
    for state in "$dir"/*/state.json; do
        [[ -f $state ]] || continue
        trial=${state%/*}
        [[ $mode = all || $(jq -r .mode "$state") = "$mode" ]] || continue
        id=$(jq -r .case.id "$state")
        checker=$(jq -r 'if .gates[0].checker_pass==true then "P" elif .gates[0].checker_pass==false then "F" else "-" end' "$state")
        exact=$(jq -r 'if .gates[0].canonical_target_pass==true then "P" elif .gates[0].canonical_target_pass==false then "F" else "-" end' "$state")
        bytes=$(jq -r '.payload_bytes // 0' "$state")
        snapshot="$trial/gate-01-files.json"
        key=none
        if [[ -f $snapshot ]]; then
            changed=$(jq 'length' "$snapshot")
            if [[ $changed = 0 ]]; then key=parent; else key=$(jq -cS . "$snapshot" | sha256sum | cut -d' ' -f1); fi
        fi
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$label" "$checker" "$exact" "$key" "$bytes" "$(realpath "$trial")"
    done
}
{
    if [[ $explicit_only = 0 ]]; then
        record Luna-files "$out/baseline/velvalia-stranger-luna-baseline-20261117" files
        record Luna-commands "$out/baseline/velvalia-stranger-luna-baseline-20261117" commands
        record Astra-files "$out/baseline/velvalia-stranger-astra-baseline-20261117" files
        record Astra-commands "$out/baseline/velvalia-stranger-astra-baseline-20261117" commands
    fi
    for cohort in "$@"; do
        label=${cohort%%=*}; dir=${cohort#*=}; mode=all
        if [[ $label = *:* ]]; then mode=${label#*:}; label=${label%%:*}; fi
        [[ $label =~ ^[A-Za-z0-9_-]+$ && -d $dir && $cohort == *=* && $mode =~ ^(all|files|commands|hybrid)$ ]]
        record "$label" "$dir" "$mode"
    done
} > "$out/trials.tsv"
# Duplicate snapshots for the same case are byte-identical JSON values.
# Only the actual execution receipt is reused; no inference from checker/exact.
awk -F '\t' 'NR==FNR {covered[$1]=1;next} $1 in covered && $5!="none" && $5!="parent" && !seen[$1 FS $5]++ {print}' "$out/covered.tsv" "$out/trials.tsv" > "$out/candidate-plan.tsv"
while IFS=$'\t' read -r id label checker exact key bytes trial; do
    printf '%s\0%s\0%s\0' "$out/candidates/$id-$key" "$id" "$trial"
done < "$out/candidate-plan.tsv" | xargs -0 -r -n3 -P4 "$repo/bench/compiler-stranger-behavior.sh"
"$repo/bench/compiler-stranger-score-table.sh" "$out"
