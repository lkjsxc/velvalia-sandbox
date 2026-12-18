#!/usr/bin/env bash
# The published producer is extracted from its exact seed; no changed library is used.
set -euo pipefail
cd "$(dirname "$0")/../../.."
work=target/anonymous-baseline
mkdir -p "$work"
git show ca749bd44e1cece139fe5f875adc57b27bcfadd8:seed/velvalia.gz > "$work/ca749bd44-velvalia.gz"
gzip -dc "$work/ca749bd44-velvalia.gz" > "$work/velvalia"
chmod +x "$work/velvalia"
for source in main stdout; do
    if "$work/velvalia" build "bench/anonymous-files-data/baseline/$source.vva" --no-store \
        --grant "$([[ $source == main ]] && printf storage || printf output)" \
        -o "$work/refused-$source" > "$work/$source.out" 2> "$work/$source.err"; then
        printf 'baseline unexpectedly admitted %s\n' "$source" >&2
        exit 1
    fi
    [[ ! -e $work/refused-$source ]]
    cat "$work/$source.err"
done
sha256sum "$work/ca749bd44-velvalia.gz" "$work/velvalia"
