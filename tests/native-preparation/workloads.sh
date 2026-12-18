#!/usr/bin/env bash
# Observe the exact selected IR on the same frozen paths as the timed commands.
set -euo pipefail
if (( $# != 2 )); then echo "usage: $0 REPRESENTATIVE-DIRECTORY CAPTURE-DIRECTORY" >&2; exit 2; fi
pairs=$(realpath "$1")
captures=$(realpath "$2")
check=$(realpath "$(dirname "$0")/check.py")
cd "$pairs/source"
mkdir "$captures/workloads"
for kind in http map compiler; do
    case $kind in
        http) source=http/main.vva ;;
        map) source=bench/string_map.vva ;;
        compiler) source=src/main.vva ;;
    esac
    d="$captures/workloads/$kind"
    mkdir "$d"
    for side in A B; do
        "$pairs/$side" ir "$source" --library-dir library --runtime-source library/runtime.vva --no-store > "$d/$side.original"
        "$pairs/$side" build "$source" --library-dir library --runtime-source library/runtime.vva \
            --no-store --inline-limit 64 --profile --profile-ir "$d/workload.vvair" -o "$d/profile"
        "$pairs/$side" runtime-ir > "$d/runtime.vvair"
        (
            cd "$d"
            "$captures/probe-$side" workload > "$side.counts"
            test ! -s workload.accepted
            cmp "$pairs/$kind.image" workload.bytes
            mv workload.bytes "$side.bytes"
            mv runtime.vvair "$side.runtime"
            mv workload.trace "$side.trace"
            mv profile "$side.profile"
            mv workload.vvair "$side.vvair"
            cat "$side.counts"
        )
    done
    for file in original vvair profile runtime trace bytes; do cmp "$d/A.$file" "$d/B.$file"; done
    if [[ $kind == compiler ]]; then
        cmp "$d/A.original" "$d/A.vvair"
    elif cmp -s "$d/A.original" "$d/A.vvair"; then
        echo "$kind did not exercise a rewritten program" >&2
        exit 1
    fi
    sha256sum "$d"/A.{original,vvair,profile,trace}
done
python3 -I "$check" "$captures"
