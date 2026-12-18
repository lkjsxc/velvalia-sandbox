#!/usr/bin/env bash
# Independently checked units: a client-owned behavioural law is not yet a
# publication requirement. The same unchanged client observes a mutant.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=tests/gap-census/units
compiler=$(realpath "${VELVALIA_CENSUS_COMPILER:-target/velvalia}")
out=${VELVALIA_CENSUS_OUT:-target/gap-census}
mkdir -p "$out"
work=$(mktemp -d "$(realpath "$out")/units.XXXXXX")
mkdir "$work/source" "$work/store"
cp "$root"/{app,whole,units}.vva "$work/source/"
head -c 32 /dev/urandom >"$work/key"
common=(--source-dir "$work/source" --store "$work/store" --store-key "$work/key")
printf 'phase\tbuild_counts\tnative\tinterpreter\n'
for phase in good layout good-restored wrong; do
    provider=$phase; [[ $phase != good-restored ]] || provider=good
    cp "$root/provider-$provider.vva" "$work/source/provider.vva"
    printf '%q ' "$compiler" build-units units.vva "${common[@]}" --grant output -o "$work/$phase" --stats >"$work/$phase.build.cmd"
    "$compiler" build-units units.vva "${common[@]}" --grant output -o "$work/$phase" --stats >"$work/$phase.stats" 2>"$work/$phase.err"
    "$work/$phase" >"$work/$phase.native" 2>"$work/$phase.native.err"
    printf '%q ' "$compiler" run whole.vva "${common[@]}" --grant output --engine interpreter >"$work/$phase.interpreter.cmd"
    "$compiler" run whole.vva "${common[@]}" --grant output --engine interpreter >"$work/$phase.interpreted" 2>"$work/$phase.interpreter.err"
    cmp "$work/$phase.native" "$work/$phase.interpreted"
    printf '%s\t%s\t%s\t%s\n' "$phase" "$(grep -Eo 'checked=[0-9]+ reused=[0-9]+ emitted=[0-9]+' "$work/$phase.stats" | head -1)" "$(cat "$work/$phase.native")" "$(cat "$work/$phase.interpreted")"
done
