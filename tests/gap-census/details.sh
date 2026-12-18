#!/usr/bin/env bash
# Exact minimized check command, exit, streams; successful admission gets
# native and interpreter command, exit, streams as well.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=${VELVALIA_CENSUS_OUT:-target/gap-census}/minimal
while IFS=$'\t' read -r name _; do
    p="$out/$name/minimal"
    printf '\n=== %s ===\n' "$name"
    for phase in check native interpreter; do
        if [[ $phase != check && $(cat "$p/check.status") != 0 ]]; then continue; fi
        printf '$ '; sed 's/ $//' "$p/$phase.cmd"
        printf 'exit: '; cat "$p/$phase.status"
        printf 'stdout:\n'; cat "$p/$phase.stdout"
        printf 'stderr:\n'; cat "$p/$phase.stderr"
    done
done <tests/gap-census/minimal.tsv
