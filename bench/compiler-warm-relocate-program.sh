#!/usr/bin/env bash
# Compare complete replayed and ordinary Programs across the real edit sequence.
# This is a pinned differential publication control, not a timed workload.
set -euo pipefail
[[ $# == 1 ]] || { printf 'usage: %s COMPILER\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
cd "$(dirname "$0")/.."
root=$PWD
mkdir -p target
work=$(mktemp -d "$root/target/relocate-program.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/contracts" "$work/workload" "$work/edits"
git archive 6de4aa35c436a12bb2e4e9549c1af7a7b78863f6 src library | tar -x -C "$work/workload"
bash bench/compiler-warm-edits.sh "$work/workload/src/driver.vva" "$work/edits"
for source in ast diagnostic ir names syntax resolve source; do
    cp "src/$source.vva" "$work/contracts/$source.vva"
done
cp -R src/ast src/syntax src/resolve src/source "$work/contracts/"
cp tests/fixtures/attribute_parser_tests.vva "$work/contracts/syntax/"
cat tests/fixtures/attribute_parser.vva tests/fixtures/parse_relocation_program.vva > "$work/contracts/main.vva"
printf '\npub(crate) mod attribute_parser_tests;\n' >> "$work/contracts/syntax.vva"
"$compiler" run main.vva --source-dir "$work/contracts" --library-dir "$root/library" \
    --entry program_parity --engine native --no-store -- "$work" > "$work/result"
[[ $(cat "$work/result") == 6 ]]
printf 'ok exact Program parity for six real edits (314 unchanged files replayed per edit)\n'
