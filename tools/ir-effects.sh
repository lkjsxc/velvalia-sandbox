#!/bin/sh
# Generate scalar fact invalidation and the bounded-loop transfer decoder.
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
table=$root/tools/ir-effects.table
out=$root
check=false
only=

usage() {
    printf '%s\n' 'usage: sh tools/ir-effects.sh [--check] [--table PATH] [--out DIR] [--only kernel|lean]' >&2
    exit "$1"
}

while [ "$#" -gt 0 ]; do
    case $1 in
        --check) check=true; shift ;;
        --table) [ "$#" -ge 2 ] || usage 2; table=$2; shift 2 ;;
        --out) [ "$#" -ge 2 ] && [ -n "$2" ] || usage 2; out=$2; shift 2 ;;
        --only)
            [ "$#" -ge 2 ] || usage 2
            case $2 in kernel|lean) only=$2 ;; *) usage 2 ;; esac
            shift 2
            ;;
        --help) usage 0 ;;
        *) usage 2 ;;
    esac
done
[ -f "$table" ] || { printf 'ir-effects: cannot read table %s\n' "$table" >&2; exit 1; }
# Keep the second input an awk filename even when the caller passes x=y or -x.
case $table in /*) ;; *) table=./$table ;; esac

scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
trap 'exit 1' HUP INT TERM
LC_ALL=C awk -v kernel="$scratch/kernel" -v lean="$scratch/lean" \
    -f "$root/tools/ir-effects.awk" "$root/src/ir.vva" "$table"

failed=0
outputs=
write_output() {
    generated=$1
    path=$2
    target=$out/$path
    if "$check"; then
        if ! cmp -s "$scratch/$generated" "$target"; then
            printf 'ir-effects: %s differs from tools/ir-effects.table; run sh tools/ir-effects.sh\n' "$path" >&2
            failed=1
        fi
    else
        mkdir -p -- "$(dirname -- "$target")"
        cp -- "$scratch/$generated" "$target"
    fi
    outputs=$outputs${outputs:+, }$path
}

[ "$only" = lean ] || write_output kernel src/check/kernel/spec_flow/effects.vva
[ "$only" = kernel ] || write_output lean formal/TransferTable.lean
[ "$failed" -eq 0 ] || exit "$failed"
if "$check"; then
    printf 'ok ir-effects: %s match the table\n' "$outputs"
else
    printf 'ok ir-effects: %s generated from the table\n' "$outputs"
fi
