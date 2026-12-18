#!/usr/bin/env bash
# Additional well-formed programs that challenge point provenance and CFG coverage.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 2 ]] || { echo "usage: $0 FIXTURE_DIR OLEAN_DIR" >&2; exit 2; }
fixtures=$(realpath "$1")
export LEAN_PATH
LEAN_PATH=$(realpath "$2")
compiler=$(realpath "${VELVALIA_COMPILER:-target/velvalia}")
lean=$(command -v "${LEAN:-lean}")
quote=$PWD/formal/QuoteIR.lean
mkdir -p "$fixtures/edits"
cd "$fixtures/edits"
base="$fixtures/source/range-base.vva"
sed -e 's/n <= input.len()/n >= input.len()/' -e 's/, 2usize)/, 3usize)/' "$base" > entry.vva
sed '/s += input/i\        k = n;' "$base" > overwrite.vva
sed -e 's/, n: usize/, mut n: usize/' -e '/k += 1usize;/a\        n += 1usize;' "$base" > backedge.vva
sed '/s += input/i\        let _ = observe(k);' "$base" > call.vva
echo 'fn observe(x: usize) -> usize { x }' >> call.vva
sed '/>= 4usize { return/s/accept_four(input)/accept_eight(input)/' "$fixtures/source/d3a.vva" > stronger.vva
cat >> stronger.vva <<'SRC'
#[requires(input >= 8usize)]
fn accept_eight(input: usize) -> i64 { 42i64 }
SRC
cat > bypass.vva <<'SRC'
#[requires(input >= 4usize)]
fn accept_four(input: usize) -> i64 { 42i64 }
fn guard_join(input: usize) -> i64 {
    if input < 4usize { () }
    accept_four(input)
}
pub fn probe() -> i64 { guard_join(1usize) }
SRC
for edit in overwrite backedge call entry stronger bypass; do
    "$compiler" ir "$edit.vva" --no-store -o "$edit.vvair"
    "$compiler" check "$edit.vvair" --no-store
    case "$edit" in
        overwrite) pc=17; line=7; module=BoundsFacts; trap='R0003 index out of bounds';;
        backedge) pc=13; line=6; module=BoundsFacts; trap='R0003 index out of bounds';;
        entry) pc=13; line=6; module=BoundsFacts; trap='R0003 index out of bounds';;
        call) pc=16; module=BoundsFacts; trap='';;
        stronger) pc=7; line=$(awk '$0=="#[requires(input >= 8usize)]" {print NR}' stronger.vva); module=LendingFacts; trap='R0009 precondition failed';;
        bypass) pc=14; line=1; module=LendingFacts; trap='R0009 precondition failed';;
    esac
    for engine in interpreter native; do
        rc=0
        "$compiler" run "$edit.vvair" --entry probe --engine "$engine" --no-store > "$edit.out" 2> "$edit.err" || rc=$?
        if [[ -z $trap ]]; then
            [[ $rc == 0 && ! -s $edit.err ]]; cmp <(printf '42\n') "$edit.out"
        else
            [[ $rc == 1 && ! -s $edit.out ]]; cmp <(printf '%s.vva:%s: %s\n' "$edit" "$line" "$trap") "$edit.err"
        fi
    done
    "$lean" --run "$quote" "$edit.vvair" Actual.lean "$module"
    if [[ $module == BoundsFacts ]]; then
        # Also bind the selected PC when the analyzer refuses the entry clause or call shape.
        awk -v site="$pc" '$1=="fn" {active=($2=="\"total\""); i=0}
            active && /^@/ {if (i==site && $0 ~ /read [0-9]+ copy [0-9]+ deref index [0-9]+$/) ok++; i++}
            END {exit ok!=1}' "$edit.vvair"
        echo 'open Vva.Bounds' >> Actual.lean
        echo "example : checkAt rows 0 $pc = false := by decide" >> Actual.lean
        case "$edit" in
            overwrite) echo "example : (parseLoop rows 0).map (fun p => (p.access, decide (origin p.toCmp p.lhs = origin p.prefixOps p.idx))) = some ($pc, false) := by decide" ;;
            backedge) echo "example : (parseLoop rows 0).map (fun p => (p.access, decide (KeepsInputs p.back))) = some ($pc, false) := by decide" ;;
            call|entry) echo 'example : (parseLoop rows 0).isNone = true := by decide' ;;
        esac >> Actual.lean
    else
        if [[ $edit == stronger ]]; then caller=guard_true; arg=4; else caller=guard_join; arg=1; fi
        echo 'open Vva.LendingFacts' >> Actual.lean
        echo "example : decision rows \"$caller\" = some ($pc, false) := by decide" >> Actual.lean
        echo "example : failedAt rows \"$caller\" $arg = some $pc := by decide" >> Actual.lean
    fi
    "$lean" -DwarningAsError=true Actual.lean
    printf '%s: certificate refused at PC %d; both engines %s\n' "$edit" "$pc" "${trap:-42}"
done
