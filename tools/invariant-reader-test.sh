#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { printf 'usage: %s COMPILER\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/invariant-reader.XXXXXX")
trap 'rm -rf -- "$work"' EXIT

reader=$PWD/tests/fixtures/invariant_reader.vva
"$compiler" ir "$reader" --library-dir "$library" --no-store -o "$work/reader.vvair"
"$compiler" residual "$work/reader.vvair" --entry main --no-store -o "$work/reader.residual"
"$compiler" residual "$work/reader.vvair" --entry peek --no-store -o "$work/peek.residual"
awk -F '\t' '
    function require_site(report, line, kind, disposition, opcode, key) {
        key = report SUBSEP line SUBSEP kind SUBSEP disposition
        expected[key] = opcode
    }
    BEGIN {
        require_site(ARGV[2], 14, "index-bounds", "discharged", "read")
        require_site(ARGV[2], 15, "checked-arithmetic", "discharged", "binary")
        require_site(ARGV[3], 19, "index-bounds", "residual", "read")
        function_id = -1
    }
    FILENAME == ARGV[1] {
        if ($0 ~ /^fn "/) {
            function_id++
            pc = 0
        } else if ($0 ~ /^@/) {
            split($0, instruction, /[[:space:]]+/)
            operations[function_id, pc++] = instruction[2]
        }
        next
    }
    $1 == "site" {
        key = FILENAME SUBSEP ($7 + 0) SUBSEP $4 SUBSEP $5
        if (key in expected) {
            count[key]++
            seen[key] = operations[$2 + 0, $3 + 0]
        }
    }
    END {
        for (key in expected) {
            if (count[key] == 1 && seen[key] == expected[key])
                continue
            split(key, site, SUBSEP)
            printf "%s:%s: expected one %s %s for %s, got %d matching sites (%s)\n",
                site[1], site[2], site[4], site[3], expected[key], count[key], seen[key] > "/dev/stderr"
            failed = 1
        }
        exit failed
    }
' "$work/reader.vvair" "$work/reader.residual" "$work/peek.residual"
for engine in native interpreter; do
    [[ $("$compiler" run "$work/reader.vvair" --engine "$engine" --no-store) == 42 ]]
done
"$compiler" build "$reader" --library-dir "$library" --no-store -o "$work/reader-source"
"$compiler" build "$work/reader.vvair" --no-store -o "$work/reader-ir"
cmp "$work/reader-source" "$work/reader-ir"
printf 'ok Reader sites, both engines and identical native bytes\n'
