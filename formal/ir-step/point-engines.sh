#!/usr/bin/env bash
# Replay the point controls without changing native code generation.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
out=$(realpath "${1:-target/ir-step/point-replay}")
stock=$root/target/stack/target/velvalia
test -f "$out/verified"
cd "$out/cases"
run_case() {
    local image=$1 entry=$2 expected=$3 label=$4 rc engine
    for engine in native interpreter; do
        rc=0
        "$stock" run "$image" --entry "$entry" --engine "$engine" --no-store --no-opt > "$label.$engine.out" 2> "$label.$engine.err" || rc=$?
        if [[ $expected == R* ]]; then
            [[ $rc == 1 && ! -s "$label.$engine.out" ]]
            grep -q " $expected " "$label.$engine.err"
        else
            [[ $rc == 0 && ! -s "$label.$engine.err" ]]
            cmp <(printf '%s\n' "$expected") "$label.$engine.out"
        fi
    done
    cmp "$label.native.out" "$label.interpreter.out"
    cmp "$label.native.err" "$label.interpreter.err"
    printf '%s %s: native=%s interpreter=%s\n' "$image" "$entry" "$expected" "$expected"
}
trap_site() {
    local image=$1 site=$2 label=$3 f pc d i line
    read -r f pc d i < "$site"
    line=$(awk -v f="$f" -v pc="$pc" '$1=="fn" {fn++; n=0} /^@/ {if(fn-1==f && n==pc){split(substr($1,2),loc,":"); print loc[1]; exit} n++}' "$image")
    test -n "$line"
    grep -Eq ":$line: R0003 index out of bounds$" "$label.interpreter.err"
    printf '  function=%s pc=%s descriptor=%s index=%s source-line=%s\n' "$f" "$pc" "$d" "$i" "$line"
}
run_case base.selected.vvair probe 42 base
for c in shadow descriptor branch overwrite backedge; do
    run_case "$c.selected.vvair" probe R0003 "$c"
    trap_site "$c.selected.vvair" "$c.site" "$c"
done
for tuple in 'probe 42' 'zero 0' 'one 20' 'many 42' 'bad_entry R0009' 'retarget R0003' 'optimized_other 42'; do
    read -r entry expected <<< "$tuple"
    run_case matrix.selected.vvair "$entry" "$expected" "matrix.$entry"
    run_case matrix.original.vvair "$entry" "$expected" "original.$entry"
done
trap_site matrix.selected.vvair matrix.retarget.site matrix.retarget
