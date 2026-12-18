#!/bin/sh
# Derive copied roots, or fail early for explicit in-tree roots.
set -eu
project=$(cd "$(dirname "$0")/.." && pwd)
cd "$project"
if [ "$#" -eq 0 ]; then
    mode=check
    harness=
    fixture_dir=
    mounts=
elif [ "$#" -ge 2 ]; then
    mode=derive
    harness=$(realpath --relative-to="$project" "$1")
    fixture_dir=$(dirname "$harness")
    destination=$2
    shift 2
    root_name=${1-main.vva}
    if [ "$#" -gt 0 ]; then shift; fi
    mounts="$*"
else
    echo 'usage: harness-closure.sh [FIXTURE DESTINATION [ROOT_NAME [MODULE=SOURCE_MODULE ...]]]' >&2
    exit 2
fi
# Native gate intentionally needs no compiler, Rust, Node or witness.
# Source and fixture module paths are compiler-owned, without whitespace.
# Include file symlinks such as the stored-seed SHA bridge; cp stages their bytes.
set -- $(find src -name '*.vva' -xtype f | LC_ALL=C sort)
if [ "$mode" = derive ]; then
    case "$fixture_dir" in
        src|src/*) ;;
        *) set -- "$@" $(find "$fixture_dir" -name '*.vva' -xtype f | LC_ALL=C sort) ;;
    esac
fi
plan=$(LC_ALL=C awk -v mode="$mode" -v harness="$harness" -v fixture_dir="$fixture_dir" -v mounts="$mounts" -f tools/harness-closure.awk "$@")
if [ "$mode" = check ]; then
    printf 'ok isolated compiler harness closure (%s roots)\n' "$plan"
    exit 0
fi
if [ "$(realpath "$harness")" != "$(realpath -m "$destination/$root_name")" ]; then
    cp "$harness" "$destination/$root_name"
fi
printf '%s\n' "$plan" | LC_ALL=C sort | while read -r operation relative value; do
    case "$operation" in
        declare) printf '\nmod %s;\n' "$relative" >> "$destination/$root_name" ;;
        copy)
            if [ "$(realpath "$value")" != "$(realpath -m "$destination/$relative")" ]; then
                mkdir -p "$destination/$(dirname "$relative")"
                cp "$value" "$destination/$relative"
            fi ;;
        '') ;;
        *) echo "invalid harness closure plan: $operation" >&2; exit 1 ;;
    esac
done
