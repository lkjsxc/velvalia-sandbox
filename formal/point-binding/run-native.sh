#!/usr/bin/env bash
# Only the separately built experiment may remove the certified read guard.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
out=$(realpath "${1:-target/point-binding}")
stock=$root/target/stack/target/velvalia
experiment=$root/target/stack/target/point-binding-experiment
cd "$out/cases"
run_case() {
    local image=$1 entry=$2 expected=$3 label=$4 rc tool engine
    for mode in interpreter stock experiment; do
        if [[ $mode == experiment ]]; then tool=$experiment; else tool=$stock; fi
        if [[ $mode == interpreter ]]; then engine=interpreter; else engine=native; fi
        rc=0
        "$tool" run "$image" --entry "$entry" --engine "$engine" --no-store --no-opt > "$label.$mode.out" 2> "$label.$mode.err" || rc=$?
        if [[ $expected == R* ]]; then
            [[ $rc == 1 && ! -s "$label.$mode.out" ]]
            grep -q " $expected " "$label.$mode.err"
        else
            [[ $rc == 0 && ! -s "$label.$mode.err" ]]
            cmp <(printf '%s\n' "$expected") "$label.$mode.out"
        fi
    done
    for mode in stock experiment; do
        cmp "$label.interpreter.out" "$label.$mode.out"
        cmp "$label.interpreter.err" "$label.$mode.err"
    done
    printf '%s %s: all three engines %s\n' "$image" "$entry" "$expected"
}
trap_site() {
    local image=$1 site=$2 label=$3 f pc d i line
    read -r f pc d i < "$site"
    line=$(awk -v f="$f" -v pc="$pc" '$1=="fn" {fn++; n=0} /^@/ {if(fn-1==f && n==pc){split(substr($1,2),loc,":"); print loc[1]; exit} n++}' "$image")
    test -n "$line"
    grep -Eq ":$line: R0003 index out of bounds$" "$label.interpreter.err"
}
build_pair() {
    local image=$1 entry=$2 label=$3 mode tool
    for mode in stock experiment; do
        if [[ $mode == experiment ]]; then tool=$experiment; else tool=$stock; fi
        "$tool" build "$image" --entry "$entry" --no-store --no-opt -o "$label.$mode.elf"
    done
}
run_case base.selected.vvair probe 42 base
for c in shadow descriptor branch overwrite backedge; do
    run_case "$c.selected.vvair" probe R0003 "$c"
    trap_site "$c.selected.vvair" "$c.site" "$c"
    build_pair "$c.selected.vvair" probe "$c"
    cmp "$c.stock.elf" "$c.experiment.elf"
    printf '%s: complete guarded native ELF byte-identical\n' "$c"
done
for tuple in 'probe 42' 'zero 0' 'one 20' 'many 42' 'bad_entry R0009' 'retarget R0003'; do
    read -r entry expected <<< "$tuple"
    run_case matrix.selected.vvair "$entry" "$expected" "matrix.$entry"
    # Optimization must also agree with original interpreter on these inputs.
    rc=0
    "$stock" run matrix.original.vvair --entry "$entry" --engine interpreter --no-store --no-opt > "matrix.$entry.original.out" 2> "matrix.$entry.original.err" || rc=$?
    if [[ $expected == R* ]]; then [[ $rc == 1 ]]; else [[ $rc == 0 ]]; fi
    cmp "matrix.$entry.original.out" "matrix.$entry.interpreter.out"
    cmp "matrix.$entry.original.err" "matrix.$entry.interpreter.err"
done
# Same certified matrix bytes, another numeric function/site; guard unchanged.
trap_site matrix.selected.vvair matrix.retarget.site matrix.retarget
build_pair matrix.selected.vvair retarget matrix.retarget
cmp matrix.retarget.stock.elf matrix.retarget.experiment.elf
printf 'retarget: complete guarded native ELF byte-identical\n'
# Different image, identical total body/site: the certificate cannot follow it.
run_case matrix.original.vvair probe 42 matrix.original
build_pair matrix.original.vvair probe matrix.original
cmp matrix.original.stock.elf matrix.original.experiment.elf
printf 'pre-optimization image: complete guarded native ELF byte-identical\n'
# Input-file identity is not canonicalization of arbitrary raw input.
rm -f noncanonical.elf
{ cat base.selected.vvair; printf '# trailing comment\n'; } > base.noncanonical.vvair
rc=0
"$experiment" build base.noncanonical.vvair --no-store --no-opt --entry probe -o noncanonical.elf > noncanonical.out 2> noncanonical.err || rc=$?
[[ $rc != 0 && ! -e noncanonical.elf ]]
grep -q 'E_POINT_EXPERIMENT input is not the exact canonical checked text' noncanonical.err
for c in base matrix; do
    build_pair "$c.selected.vvair" probe "$c"
    ! cmp -s "$c.stock.elf" "$c.experiment.elf"
    for mode in stock experiment; do
        bin="$c.$mode.elf"
        read -r start size < <(readelf -W -l "$bin" | awk '$1=="LOAD" && $7=="R" && $8=="E" {print $3,$5; exit}')
        objdump -D -b binary -m i386:x86-64 -M intel --adjust-vma="$start" \
            --start-address="$((start + 0x1000))" --stop-address="$((start + size))" "$bin" > "$c.$mode.asm"
        # For this scalar read the complete unique descriptor load/index/load
        # sequence is identifiable in the stripped ELF; no source line match.
        awk '/mov[[:space:]]+r11,QWORD PTR \[r10\+0x8\]/{capture=1; block=""}
            capture{block=block $0 "\n"}
            capture && /mov[[:space:]]+r[a-z0-9]+,QWORD PTR \[rsi\]/{if(block ~ /imul[[:space:]]+rax,rcx/ && block ~ /add[[:space:]]+r10,rax/){printf "%s",block; found++} capture=0}
            END{exit found!=1}' "$c.$mode.asm" > "$c.$mode.read.asm"
    done
    grep -qE 'cmp[[:space:]]+rax,r11' "$c.stock.read.asm"
    grep -qE 'jb[[:space:]]' "$c.stock.read.asm"
    grep -qE 'mov[[:space:]]+eax,0x3' "$c.stock.read.asm"
    ! grep -qE 'cmp[[:space:]]+rax,r11|jb[[:space:]]|mov[[:space:]]+eax,0x3' "$c.experiment.read.asm"
    # Compare unchanged instruction bytes for the descriptor/index load and
    # stride/address/element load, with the exact guard block cut out.
    awk -F '\t' '/cmp[[:space:]]+rax,r11/{skip=1} /mov[[:space:]]+ecx,0x8/{skip=0} !skip{print $2}' "$c.stock.read.asm" > "$c.stock.backing.bytes"
    awk -F '\t' '{print $2}' "$c.experiment.read.asm" > "$c.experiment.backing.bytes"
    cmp "$c.stock.backing.bytes" "$c.experiment.backing.bytes"
    printf '%s: unique native read guard removed; backing bytes identical\n' "$c"
done
