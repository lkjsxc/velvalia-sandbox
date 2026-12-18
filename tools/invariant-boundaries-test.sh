#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { printf 'usage: %s COMPILER\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
fixture=$PWD/tests/fixtures/invariant_boundaries.vva
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/invariant-boundaries.XXXXXX")
trap 'rm -rf -- "$work"' EXIT

"$compiler" ir "$fixture" --library-dir "$library" --no-store -o "$work/lawful.vvair"
awk -v work="$work" '
    function with_operand(row, position, operand, tokens, count, field, result) {
        count = split(row, tokens, /[[:space:]]+/)
        tokens[position] = operand
        result = tokens[1]
        for (field = 2; field <= count; field++)
            result = result " " tokens[field]
        return result
    }
    /^fn "/ {
        if ($0 ~ /^fn "decoy\$/) {
            decoy = functions
            decoys++
        }
        functions++
    }
    /^@0\/12:13 borrow / && !first { first = NR }
    /^@0\/15:13 borrow / && !second { second = NR }
    /^@11:13 assign / && !write { write = NR }
    { lines[NR] = $0 }
    END {
        if (decoys != 1 || !write || write >= first || first + 4 > second || second + 3 > NR) {
            print "unexpected invariant control layout" > "/dev/stderr"
            exit 1
        }
        split("borrow call call drop", opcodes)
        for (offset = 0; offset < 4; offset++) {
            split(lines[first + offset], instruction, /[[:space:]]+/)
            if (instruction[2] != opcodes[offset + 1]) {
                print "unexpected invariant guard opcode: " instruction[2] > "/dev/stderr"
                exit 1
            }
        }
        missing = work "/missing.vvair"
        owner = work "/wrong-owner.vvair"
        stale = work "/stale.vvair"
        redirected = work "/decoy.vvair"
        for (line = 1; line <= NR; line++) {
            if (line < second || line >= second + 4)
                print lines[line] > missing
            print (line == first ? with_operand(lines[line], 5, 1) : lines[line]) > owner
            print (line == first + 1 ? with_operand(lines[line], 4, decoy) : lines[line]) > redirected
            if (line == write) {
                print with_operand(lines[first], 5, 0) > stale
                for (offset = 1; offset < 4; offset++)
                    print lines[first + offset] > stale
            }
            if (line < first || line >= first + 4)
                print lines[line] > stale
        }
    }
' "$work/lawful.vvair"

mkdir "$work/core"
sh tools/harness-closure.sh tests/fixtures/invariant_binary_verify.vva "$work/core"
"$compiler" build main.vva --source-dir "$work/core" --library-dir "$library" --no-store -o "$work/binary"
"$work/binary" 0 < "$work/lawful.vvair"
for engine in native interpreter; do
    [[ $("$compiler" run "$fixture" --engine "$engine" --library-dir "$library" --no-store) == 60 ]]
    [[ $("$compiler" run "$work/lawful.vvair" --engine "$engine" --no-store) == 60 ]]
    while read -r name line; do
        if "$compiler" run "$work/$name.vvair" --engine "$engine" --no-store > "$work/out" 2> "$work/error"; then
            printf 'accepted %s through %s\n' "$name" "$engine" >&2
            exit 1
        fi
        [[ ! -s $work/out ]]
        if ! grep -Fq "$work/$name.vvair:$line:13: E_CONTRACT " "$work/error"; then
            cat "$work/error" >&2
            exit 1
        fi
    done <<'CASES'
missing 15
wrong-owner 12
stale 12
decoy 12
CASES
done
while read -r name line; do
    "$work/binary" "$line" < "$work/$name.vvair"
done <<'CASES'
missing 15
wrong-owner 12
stale 12
decoy 12
CASES
printf 'ok invariant boundaries, both engines and binary round trips\n'
