#!/usr/bin/env bash
# Compare the loan model with the production checker and exercise each rule.
set -euo pipefail
[[ $# == 1 ]] || { echo "usage: $0 COMPILER" >&2; exit 2; }
compiler=$(realpath "$1")
cd "$(dirname "$0")/.."
mkdir -p target
work=$(mktemp -d "$PWD/target/ir-loan-model.XXXXXX")
trap 'rm -rf "$work"' EXIT
fixtures=tools/fixtures/ir-effects

check_model() {
    local fixture=$1 expected=$2 controls=$3 engine actual
    (cd "$fixtures" && "$compiler" ir "$fixture.vva" --no-store -o "$work/$fixture.vvair")
    "$compiler" check "$work/$fixture.vvair" --no-store
    for engine in native interpreter; do
        actual=$("$compiler" run "$fixtures/$fixture.vva" --no-store --engine "$engine")
        [[ "$actual" == "$expected" ]] || {
            printf '%s %s printed %s, expected %s\n' "$fixture" "$engine" "$actual" "$expected" >&2
            return 1
        }
    done
    VELVALIA_LOAN_TABLE=tools/ir-effects.table VELVALIA_LOAN_COMPILER="$compiler" \
        VELVALIA_LOAN_WORK="$work" awk -v ablations="$controls" -f tools/ir-loan-model.awk "$work/$fixture.vvair"
}

source_mutant() {
    local name=$1 fixture=$2 code=$3 engine source original needle replacement file
    shift 3
    file="$work/$name.vva"
    source=$(< "$fixtures/$fixture.vva")
    while (( $# )); do
        needle=$1
        replacement=$2
        original=$source
        source=${source/"$needle"/"$replacement"}
        if [[ "$source" == "$original" ]]; then
            printf 'mutation %s did not replace %s\n' "$name" "$needle" >&2
            return 1
        fi
        shift 2
    done
    printf '%s\n' "$source" > "$file"
    if [[ $code == R* ]]; then
        for engine in native interpreter; do
            if "$compiler" run "$file" --no-store --engine "$engine" > /dev/null 2> "$work/$name.err" ||
                ! grep -q " $code " "$work/$name.err"; then
                printf 'mutation %s did not trap with %s on %s\n' "$name" "$code" "$engine" >&2
                cat "$work/$name.err" >&2
                return 1
            fi
        done
    elif "$compiler" check "$file" --no-store > /dev/null 2> "$work/$name.err" ||
        ! head -1 "$work/$name.err" | grep -q ": $code "; then
        printf 'mutation %s was not refused with %s\n' "$name" "$code" >&2
        cat "$work/$name.err" >&2
        return 1
    fi
    printf 'mutant %s: %s\n' "$name" "$code"
}

check_model loans 33 holder-scope,deref-chain,reference-crossing,shared-shared,field-split,dynamic-index

check_model disjoint 72 pair-carries
source_mutant disjoint-overlap disjoint E_BORROW \
    '*a = *a + 1;' $'let c = &mut owner[0];\n    *c = 1;\n    *a = *a + 1;'
source_mutant disjoint-owner-move disjoint E_BORROW \
    '*b = *b + 2;' $'let moved = owner;\n    *b = *b + 2;'
source_mutant disjoint-equal disjoint R0003 'direct(0, 2)' 'direct(1, 1)'
source_mutant transport-index-split disjoint E_BORROW \
    'values.disjoint_mut(i, j)' '(&mut values[i], &mut values[j])'
source_mutant transport-duplicate-leaf disjoint E_BORROW \
    $'    values.disjoint_mut(i, j)\n' $'    let (a, _b) = values.disjoint_mut(i, j);\n    (a, a)\n'
source_mutant transport-caller-owner disjoint E_BORROW \
    '    *a = total;' $'    owner[1] = 0;\n    *a = total;'
source_mutant transport-wrong-input disjoint E_BORROW \
    "fn split<'a>(values: &'a mut [u64], i: usize, j: usize) -> (&'a mut u64, &'a mut u64)" \
    "fn split<'a, 'b>(values: &'a mut [u64], other: &'b mut u64, i: usize, j: usize) -> (&'b mut u64, &'b mut u64)" \
    'split(&mut owner, i, j)' 'split(&mut owner, &mut spare, i, j)' \
    '    let mut owner = [1u64' $'    let mut spare = 0u64;\n    let mut owner = [1u64'

check_model slots 70 slot-moves,exact-slot,slot-bounds
source_mutant slot-reuse slots E_BORROW \
    'take(c) + take(a) + take(b)' 'take(c) + take(a) + take(b) + take(arr[0])'
source_mutant slot-field slots E_MOVE 'take(last) * 10' 'arr[0].id + take(last) * 10'
source_mutant slot-whole slots E_MOVE 'take(last) * 10 + take(first)' \
    '{ let whole = &arr; take(last) * 10 + take(first) + whole.len() as u64 }'

# The interpreter's own loan check on unchecked IR. It indexes live loans by
# cell, so a loan on a field must still stop an access to the whole value, a
# loan on the whole value must still stop a write to a field, and the lowest
# conflicting loan tag is the one reported. Each refusal has an accepted twin
# that ends the loan first. A value that owns cells is reparented when it is
# stored or allocated (a boxed pair here), so a loan on its second field still
# stops an access to the whole boxed value and to the box's owner. An empty
# range view (`whole[1..1]`, also nested inside `tail[1..1]`) keeps its own
# zero-length extent and never widens to the whole sequence.
interpreter_loans=tools/fixtures/interpreter-loans
while read -r name line expected; do
    status=0
    "$compiler" run "$interpreter_loans/$name.vvair" --unchecked-ir --engine interpreter --no-store \
        > "$work/loan.out" 2> "$work/loan.err" || status=$?
    if [[ $expected == value ]]; then
        [[ $status == 0 && $(< "$work/loan.out") == 7 ]] ||
            { printf 'interpreter loan %s was not accepted\n' "$name" >&2; cat "$work/loan.err" >&2; exit 1; }
    else
        grep -Fxq "$interpreter_loans/$name.vvair:$line: M_CONFLICTING_ACCESS $expected" "$work/loan.err" &&
            [[ $status == 1 && ! -s $work/loan.out ]] ||
            { printf 'interpreter loan %s was not refused as expected\n' "$name" >&2; cat "$work/loan.err" >&2; exit 1; }
    fi
done <<'CASES'
whole-after-field 16 access to location 2 conflicts with loan 0 on location 5
whole-after-field-twin - value
first-of-two-fields 18 access to location 2 conflicts with loan 0 on location 7
field-under-shared 16 access to location 4 conflicts with loan 0 on location 2
field-under-shared-twin - value
boxed-field 23 access to location 10 conflicts with loan 0 on location 9
boxed-field-twin - value
boxed-owner 21 access to location 3 conflicts with loan 0 on location 8
boxed-owner-twin - value
empty-range-extent - value
CASES

echo "ok ir-loan model: checker agrees on every probe, ablations and mutants refused; interpreter loan index and reparent refusals exact, empty extents kept"
