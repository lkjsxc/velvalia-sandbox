#!/usr/bin/env bash
# External witness suite. Use a compiler with D3a and D3b query support.
set -euo pipefail
cd "$(dirname "$0")/.."
if (( $# > 1 )); then echo "usage: $0 [OUTPUT_PARENT]" >&2; exit 2; fi
parent=$(realpath -m "${1:-target}")
mkdir -p "$parent"
out=$(mktemp -d "$parent/point-run.XXXXXX")
lean=${LEAN:-lean}
export LEAN="$lean"
export VELVALIA_COMPILER
VELVALIA_COMPILER=$(realpath "${VELVALIA_COMPILER:-target/velvalia}")
export LEAN_PATH="$out/lean"
mkdir -p "$LEAN_PATH"
printf 'point witness work directory %s\n' "$out"
"$lean" --version
printf 'stage\tcase\twall_seconds\tmax_rss_kib\n' > "$out/cost.tsv"
measure() {
    local stage=$1 label=$2
    shift 2
    /usr/bin/time -a -o "$out/cost.tsv" -f "$stage\t$label\t%e\t%M" "$@"
}
measure production all bash formal/emit-point-fixtures.sh "$out/ir"
for module in Scalar Native Input Bundle Calls CallInput CallRules PointFacts PointFrames TransferTable BoundsFacts LendingFacts Lending PointRead PointTrace; do
    measure compile "$module" "$lean" -DwarningAsError=true -o "$LEAN_PATH/$module.olean" "formal/$module.lean"
done
check_file() {
    local label=$1 path=$2
    local log="$out/$label.log"
    measure replay "$label" "$lean" -DwarningAsError=true -o "$LEAN_PATH/$label.olean" "$path" | tee "$log"
    # Every certificate printed here must be checked without additional axioms.
    awk '/depends on axioms:/ {
      names=substr($0,index($0,"axioms:")+7)
      gsub(/propext|Quot[.]sound|,| |\[|\]/, "", names)
      if (length(names)) exit 1
    }' "$log"
}
printf 'case\tir_bytes\tquoted_source_bytes\tproof_source_bytes\tproof_module_bytes\n' > "$out/sizes.tsv"
for fixture in range-base range-shadow range-descriptor range-branch d3a d3b; do
    case "$fixture" in
        range-base)       label=RangeBase;       pc=13; outcome='(.returned 42)' ;;
        range-shadow)     label=RangeShadow;     pc=17; outcome='(.bounds 0 17 2 2)' ;;
        range-descriptor) label=RangeDescriptor; pc=19; outcome='(.bounds 0 19 1 1)' ;;
        range-branch)     label=RangeBranch;     pc=13; outcome='(.bounds 0 13 2 2)' ;;
        d3a)              label=ScalarGuard; yes=7; no=16; bad=7 ;;
        d3b)              label=SliceGuard; yes=10; no=19; bad=10 ;;
    esac
    ir="$out/ir/$fixture.vvair"
    data="$LEAN_PATH/${label}IR.lean"
    proof="$LEAN_PATH/$label.lean"
    measure quote "$label" "$lean" --run formal/QuoteIR.lean "$ir" "$data" Init
    measure input "$label" "$lean" -DwarningAsError=true -o "$LEAN_PATH/${label}IR.olean" "$data"
    if [[ $fixture == range-* ]]; then
        cat > "$proof" <<EOF
import ${label}IR
import PointRead
set_option maxRecDepth 32768
set_option maxHeartbeats 2400000
open Vva Vva.Bounds
theorem selectedAccess : (parseLoop rows 0).map Loop.access = some $pc := by decide
#print axioms selectedAccess
EOF
        if [[ $fixture == range-base ]]; then
            cat >> "$proof" <<EOF
theorem certifiedAt : checkAt rows 0 $pc = true := by decide
theorem accessSafe : ∃ p, parseLoop rows 0 = some p ∧ p.access = $pc ∧
    PointFacts.Holds (Start p) (Edge p) $pc (InBounds p) :=
  file_bounds rows 0 $pc certifiedAt
#print axioms accessSafe
def everySlotVisit := file_slot_bounds rows 0 $pc certifiedAt
#print axioms everySlotVisit
def readAgreement := PointRead.file_read_agreement rows 0 $pc certifiedAt
#print axioms readAgreement
def twoRealVisits := file_two_visits rows 0 $pc (by decide)
#print axioms twoRealVisits
example : checkAt rows 0 ($pc + 1) = false := by decide
EOF
        else
            echo "theorem rejectedAtAccess : checkAt rows 0 $pc = false := by decide" >> "$proof"
            echo '#print axioms rejectedAtAccess' >> "$proof"
        fi
        cat > "$LEAN_PATH/${label}Run.lean" <<EOF
import ${label}IR
import PointTrace
set_option maxRecDepth 32768
set_option maxHeartbeats 2400000
theorem closedProbe : Vva.PointTrace.probe rows 180 = some $outcome := by decide
#print axioms closedProbe
EOF
        check_file "${label}Run" "$LEAN_PATH/${label}Run.lean"
    else
        cat > "$proof" <<EOF
import ${label}IR
import LendingFacts
set_option maxRecDepth 32768
set_option maxHeartbeats 2400000
open Vva.LendingFacts
def trueGuard := file_holds rows "guard_true" $yes (by decide)
def falseGuard := file_holds rows "guard_false" $no (by decide)
def reversedTrue := file_holds rows "guard_rev_true" $yes (by decide)
def reversedFalse := file_holds rows "guard_rev_false" $no (by decide)
theorem inverted : decision rows "guard_bad" = some ($bad,false) := by decide
def invertedCounterexample := file_counterpath rows "guard_bad" $bad 1 (by decide)
#print axioms trueGuard
#print axioms falseGuard
#print axioms reversedTrue
#print axioms reversedFalse
#print axioms inverted
#print axioms invertedCounterexample
EOF
        if [[ $fixture == d3b ]]; then
            cat >> "$proof" <<EOF
def guardedBorrow := file_holds rows "guard_borrow" 10 (by decide)
#print axioms guardedBorrow
EOF
        fi
    fi
    check_file "$label" "$proof"
    printf '%s\t%d\t%d\t%d\t%d\n' "$fixture" "$(wc -c < "$ir")" "$(wc -c < "$data")" \
        "$(wc -c < "$proof")" "$(wc -c < "$LEAN_PATH/$label.olean")" >> "$out/sizes.tsv"
done
measure controls edits bash formal/check-point-edits.sh "$out/ir" "$LEAN_PATH"
measure controls transfer bash formal/check-transfer.sh "$out/ir" "$LEAN_PATH"
printf 'ok program-point certificates, concrete controls and production comparisons\n'
cat "$out/cost.tsv" "$out/sizes.tsv"
