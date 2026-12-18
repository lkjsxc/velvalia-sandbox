#!/usr/bin/env bash
# Replay imports from exact source inputs, including malformed structural parents.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
engines=(native interpreter)
if [[ ${2:-} == --native ]]; then
    [[ $# == 2 ]] || exit 2
    engines=(native)
elif (( $# > 1 )); then exit 2; fi
root=$PWD
parent=${VELVALIA_MACRO_IMPORT_OUTPUT:-$root/target}
mkdir -p "$parent"
work=$(mktemp -d "$parent/macro-import-origins.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then [[ ! -f $work/error ]] || tail -n 40 "$work/error" >&2; fi
    if [[ -n ${VELVALIA_MACRO_IMPORT_OUTPUT:-} ]]; then printf 'macro_import_origin_results=%s\n' "$work"
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
sh tools/harness-closure.sh tests/fixtures/macro_import_origins.vva "$work"
for engine in "${engines[@]}"; do
    "$compiler" run main.vva --source-dir "$work" --library-dir "$root/library" --no-store \
        --engine "$engine" > "$work/output" 2> "$work/error"
    [[ $(<"$work/output") == 23 ]] || { cat "$work/output" >&2; exit 1; }
    printf 'ok macro-import origins: 23 controls (%s)\n' "$engine"
done
