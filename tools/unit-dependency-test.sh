#!/bin/sh
# Exercise the private input in the staged kernel without a production test API.
set -eu
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
mkdir -p target
work=$(mktemp -d "$PWD/target/unit-dependency.XXXXXX")
trap 'rm -rf "$work"' EXIT
fixture=tests/fixtures/unit-dependency
sh tools/harness-closure.sh "$fixture/main.vva" "$work"
printf '\npub(crate) mod controls;\n' >> "$work/check/kernel/units.vva"
cp "$fixture/controls.vva" "$work/check/kernel/units/controls.vva"
"$compiler" build main.vva --source-dir "$work" --library-dir library --no-store -o "$work/controls"
"$work/controls"
