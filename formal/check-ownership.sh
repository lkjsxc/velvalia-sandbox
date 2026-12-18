#!/usr/bin/env bash
# Independent ownership models and focused correspondence specimens.
set -euo pipefail
cd "$(dirname "$0")/.."
lean=$(command -v "${LEAN:-lean}")
compiler=$(realpath "${VELVALIA_COMPILER:-target/velvalia}")
LEAN="$lean" sh formal/check-split-partitions.sh
mkdir -p target
out=$(mktemp -d "$PWD/target/formal-ownership.XXXXXX")
printf 'ownership proof output %s\n' "$out"
export LEAN_PATH="$out/lean"
mkdir "$LEAN_PATH"

models=(SplitPartitions SplitPartitionControls SpatialPaths PairTransport DisjointSelection
    AffineSlots OwnershipControls)
for model in "${models[@]}" Scalar Native Input Bundle OwnershipBinding; do
    "$lean" -DwarningAsError=true -o "$LEAN_PATH/$model.olean" "formal/$model.lean"
done

# Audit public results and each named control. Keep wrap-aware checking shared.
{
    printf '%s\n' 'import OwnershipControls'
    awk '/^namespace / {name=$2}
        /^theorem / {sub(/:$/, "", $2); print "#print axioms " name "." $2}' \
        formal/{SpatialPaths,PairTransport,DisjointSelection,AffineSlots,OwnershipControls}.lean
} > "$out/Audit.lean"
"$lean" -DwarningAsError=true "$out/Audit.lean" | tee "$out/axioms.log"
[[ $(grep -c '^#print axioms ' "$out/Audit.lean") == $(grep -c "^'" "$out/axioms.log") ]]
awk -f formal/check-axiom-log.awk "$out/axioms.log"

# Recompile just the changed model. A mutant is caught only when its designated
# theorem has a false proposition, with the module itself compiled successfully.
mutate() {
    local model=$1 label=$2 edit=$3 proposition=$4 dir="$out/$2"
    mkdir "$dir"
    # Compile the identical executable definitions independently of their
    # proofs so earlier proof failures cannot mask the named closed test.
    awk '/^theorem / {proof=1}
        /^(def|abbrev|structure|inductive|end) |^\/--/ {proof=0}
        !proof' "formal/$model.lean" > "$dir/baseline"
    sed "$edit" "$dir/baseline" > "$dir/$model.lean"
    ! cmp -s "$dir/baseline" "$dir/$model.lean" || return 1
    LEAN_PATH="$dir:$LEAN_PATH" "$lean" -DwarningAsError=true \
        -o "$dir/$model.olean" "$dir/$model.lean"
    if LEAN_PATH="$dir:$LEAN_PATH" "$lean" -DwarningAsError=true formal/OwnershipControls.lean \
            > "$dir/failure.log" 2>&1; then
        printf 'ownership mutant escaped %s\n' "$label" >&2
        return 1
    fi
    grep -Fq "tactic 'decide' proved that the proposition" "$dir/failure.log"
    grep -Fq "$proposition" "$dir/failure.log"
    printf 'ownership mutant rejected %s\n' "$label"
}
mutate DisjointSelection inclusive-index-bounds \
    's/left < n then/left < n + 1 then/; s/right < n then/right < n + 1 then/' \
    '(select 3 1 3).isNone = true'
mutate PairTransport incomplete-cross-product \
    's/left.all (fun a => right.all (different a))/(left.take 1).all (fun a => right.all (different a))/' \
    'admitted contract (outputs [field 0, field 1] [field 1, field 2]) = false'
mutate PairTransport lost-caller-prefix \
    's/(parent : Path) (event : Event) : Option Live/(_parent : Path) (event : Event) : Option Live/; s/some (mint live parent event)/some (mint live [] event)/' \
    'some [[(10, 0), (11, 0)], [(10, 0), (11, 1)], [(10, 0)]]'
mutate AffineSlots refill-possibly-moved \
    's/decide (k < n) \&\& s.definitelyMoved k/decide (k < n) \&\& s.moved k/' \
    'refillable 2 joined (Place.slot 0) [] = false'

quoted="$out/OwnershipIR.lean"
printf '%s\n' 'import OwnershipBinding' 'set_option maxRecDepth 16384' > "$quoted"
quote() {
    local label=$1 ir=$2
    "$lean" --run formal/QuoteIR.lean "$ir" "$out/$label.lean" Init "$label"
    sed -n '/^namespace /,$p' "$out/$label.lean" >> "$quoted"
}
checked() {
    "$compiler" check "$1" --no-store
}
accept() {
    local ir=$1 label=$2 value=$3 engine
    checked "$ir"
    for engine in native interpreter; do
        "$compiler" run "$ir" --engine "$engine" --no-store > "$out/$label.$engine.out"
        cmp <(printf '%s\n' "$value") "$out/$label.$engine.out"
    done
    quote "$label" "$ir"
    printf 'admitted %s, both engines returned %s\n' "$label" "$value"
}
trap_case() {
    local ir=$1 label=$2 engine reason
    checked "$ir"
    for engine in native interpreter; do
        reason='index out of bounds'
        [[ $engine == native ]] || reason='disjoint indices must differ and be in bounds'
        if "$compiler" run "$ir" --engine "$engine" --no-store \
                > "$out/$label.$engine.out" 2> "$out/$label.$engine.err"; then
            printf 'expected a trap in %s (%s)\n' "$label" "$engine" >&2
            return 1
        fi
        [[ ! -s "$out/$label.$engine.out" ]]
        grep -Fqx "$ir:39: R0003 $reason" "$out/$label.$engine.err"
    done
    quote "$label" "$ir"
    printf 'admitted %s, both engines trapped at the intrinsic\n' "$label"
}
refuse() {
    local ir=$1 label=$2 reason=$3
    if checked "$ir" > "$out/$label.log" 2>&1; then
        printf 'expected a checker refusal in %s\n' "$label" >&2
        return 1
    fi
    grep -Fqx "$ir:$reason" "$out/$label.log"
    quote "$label" "$ir"
    printf 'refused %s at %s\n' "$label" "$reason"
}

for name in disjoint slots; do
    "$compiler" ir "tools/fixtures/ir-effects/$name.vva" -o "$out/$name.vvair" --no-store
done
accept "$out/disjoint.vvair" Disjoint 72
accept "$out/slots.vvair" Slots 70
fixtures=tests/conformance
accept "$fixtures/disjoint_loans/raw_pair.vvair" RawSplit 42
trap_case "$fixtures/disjoint_loans/raw_equal.vvair" Equal
trap_case "$fixtures/disjoint_loans/raw_left_oob.vvair" LeftOob
trap_case "$fixtures/disjoint_loans/raw_right_oob.vvair" RightOob
accept "$fixtures/transport/raw_pair.vvair" RawPair 42
refuse "$fixtures/transport/raw_wrong_owner_contract.vvair" WrongOwner \
    '1:1: E_SEPARATION invalid disjoint return contract: expected two mutable leaves from one exclusive input'
refuse "$fixtures/transport/raw_same_output.vvair" RepeatedLeaf \
    '1:1: E_SEPARATION invalid disjoint return contract: expected two mutable leaves from one exclusive input'
accept "$fixtures/affine_arrays/raw_slots.vvair" RawSlots 42
accept "$fixtures/affine_arrays/raw_reinitialize.vvair" Refill 42
accept "$fixtures/affine_arrays/raw_conditional_drop.vvair" Conditional 42
accept "$fixtures/affine_arrays/raw_zero_shell_drop.vvair" ZeroDrop 42
refuse "$fixtures/affine_arrays/raw_duplicate.vvair" Duplicate \
    '36:1: E_MOVE slots[0] contains slots[0] which may have been moved'
refuse "$fixtures/affine_arrays/raw_oob_slot.vvair" SlotOob '34:1: E_TYPE invalid place projection'
refuse "$fixtures/affine_arrays/raw_loan_conflict.vvair" Loan \
    '36:1: E_BORROW slots[0] conflicts with shared borrow held by loan (created at 35:1)'
refuse "$fixtures/affine_arrays/raw_dynamic_write_after_move.vvair" DynamicWrite \
    '37:1: E_MOVE slots[index].* contains slots[0] which may have been moved'
refuse "$fixtures/affine_arrays/raw_zero_live_return.vvair" ZeroLeak \
    '19:1: E_IR return leaves a value without an explicit drop'

"$lean" -DwarningAsError=true -o "$LEAN_PATH/OwnershipIR.olean" "$quoted"
"$lean" -DwarningAsError=true formal/ownership/Bindings.lean | tee "$out/bindings.log"
awk -f formal/check-axiom-log.awk "$out/bindings.log"
printf 'ok ownership models, mutants and IR bindings (%s)\n' "$out"
