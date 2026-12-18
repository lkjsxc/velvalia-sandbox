#!/usr/bin/env bash
# Proof-only replay on the unmodified detached D3 stack.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
out=$(realpath -m "${1:-target/point-binding}")
stack=$root/target/stack
compiler=$stack/target/velvalia
lean=${LEAN:-lean}
export LEAN_PATH="$out/lean"
mkdir -p "$LEAN_PATH" "$out/cases"
rm -f "$out/verified"
for module in Scalar Native Input Bundle Calls CallInput CallRules PointFacts PointFrames TransferTable BoundsFacts LendingFacts Lending PointRead IRStepDecode IRStep PointBinding; do
    "$lean" -DwarningAsError=true -o "$LEAN_PATH/$module.olean" "formal/$module.lean"
done
node formal/point-binding/audit.mjs "$stack" formal/TransferTable.lean "$out/DecoderAudit.lean"
"$lean" -DwarningAsError=true "$out/DecoderAudit.lean"
mkdir -p "$out/mutant"
sed '/^lean assign /s/move place src/move src place/' tools/ir-effects.table > "$out/mutant/effects.table"
! cmp -s tools/ir-effects.table "$out/mutant/effects.table"
sh tools/ir-effects.sh --only lean --table "$out/mutant/effects.table" --out "$out/mutant"
(
    export LEAN_PATH="$out/mutant:$LEAN_PATH"
    "$lean" -DwarningAsError=true -o "$out/mutant/TransferTable.olean" "$out/mutant/formal/TransferTable.lean"
    "$lean" -DwarningAsError=true -o "$out/mutant/BoundsFacts.olean" formal/BoundsFacts.lean
)
if LEAN_PATH="$out/mutant:$LEAN_PATH" "$lean" -DwarningAsError=true "$out/DecoderAudit.lean" > "$out/mutant.log" 2>&1; then
    echo 'decoder mutant accepted' >&2; exit 1
fi
grep -q 'decodedAudit \["assign", "12", "11"\]' "$out/mutant.log"
cd "$out/cases"
cp "$root/formal/examples/points/range-base.vva" base.vva
sed '/    let mut s/i\    let n = n + 1usize;' base.vva > shadow.vva
sed '/    let mut s/i\    let input = \&input[0usize..1usize];' base.vva > descriptor.vva
sed 's/while k < n/while k <= n/' base.vva > branch.vva
sed '/s += input/i\        k = n;' base.vva > overwrite.vva
sed -e 's/, n: usize/, mut n: usize/' -e '/k += 1usize;/a\        n += 1usize;' base.vva > backedge.vva
# Same image with a second, unsafe read in a different function and entries
# exercising count 0, count 1, the complete slice, and an entry-contract trap.
cp base.vva matrix.vva
cat >> matrix.vva <<'SRC'
pub fn zero() -> i64 { total(&[20i64, 22i64], 0usize) }
pub fn one() -> i64 { total(&[20i64, 22i64], 1usize) }
pub fn many() -> i64 { total(&[10i64, -2i64, 34i64], 3usize) }
pub fn bad_entry() -> i64 { total(&[20i64, 22i64], 3usize) }
#[requires(n <= input.len())]
fn wrong(input: &[i64], n: usize) -> i64 {
    let mut s = 0i64;
    let mut k = 0usize;
    while k <= n {
        s += input[k];
        k += 1usize;
    }
    s
}
pub fn retarget() -> i64 { wrong(&[20i64, 22i64], 2usize) }
fn identity(x: i64) -> i64 { x }
pub fn optimized_other() -> i64 { identity(42i64) }
SRC
# Profile companions are the actual post-optimization selected IR, even if
# the optimizer falls back. Run/build later from those exact canonical bytes
# with --no-opt (no second optimization or stored code replay).
site() {
    awk -v name="\"$2\"" '$1=="fn" {fid++; pc=0; active=($2==name)}
        /^@/ {if(active && $2=="read" && $4=="copy" && $6=="deref" && $7=="index" && NF==8) {
            print fid-1,pc,$5,$8; n++
        } pc++} END{exit n!=1}' "$1"
}
quote() {
    local name=$1 image=$2
    "$lean" --run "$root/formal/QuoteIR.lean" "$image" "$LEAN_PATH/${name}IR.lean" Init
    sed -i "/^def rows/i namespace $name" "$LEAN_PATH/${name}IR.lean"
    printf 'end %s\n' "$name" >> "$LEAN_PATH/${name}IR.lean"
    (cd "$root"; "$lean" -DwarningAsError=true -o "$LEAN_PATH/${name}IR.olean" "$LEAN_PATH/${name}IR.lean")
}
# Distinct original and post-selection images in the matrix control: the
# unrelated tiny identity call is inlined, not the bounded loop.
for case in base shadow descriptor branch overwrite backedge matrix; do
    "$compiler" ir "$case.vva" --no-store -o "$case.original.vvair"
    opts=(); if [[ $case == matrix ]]; then opts=(--inline-limit 12); fi
    "$compiler" build "$case.original.vvair" --entry probe --no-store --profile --profile-ir "$case.selected.vvair" -o "$case.profile" "${opts[@]}"
    "$compiler" check "$case.selected.vvair" --no-store
    site "$case.selected.vvair" total > "$case.site"
    quote "${case^}" "$case.selected.vvair"
done
site matrix.selected.vvair wrong > matrix.retarget.site
quote MatrixOriginal matrix.original.vvair
printf 'case\tseconds\trss_kib\n' > "$out/replay.tsv"
prove() {
    local name=$1 proof=$2
    (cd "$root"; /usr/bin/time -a -o "$out/replay.tsv" -f "$name\t%e\t%M" "$lean" -DwarningAsError=true -o "$LEAN_PATH/${name}Proof.olean" "$proof") | tee "$out/$name.log"
    awk '/depends on axioms:/ { names=substr($0,index($0,"axioms:")+7); gsub(/propext|Quot[.]sound|,| |\[|\]/,"",names); if(length(names))exit 1 }' "$out/$name.log"
}
site_literal() { local f pc d i; read -r f pc d i < "$1"; printf '⟨%s, %s, %s, %s⟩' "$f" "$pc" "$d" "$i"; }
for case in base matrix; do
    name=${case^}; loc=$(site_literal "$case.site")
    cat > "$out/$name.lean" <<PROOF
import ${name}IR
import PointBinding
set_option maxRecDepth 65536
set_option maxHeartbeats 30000000
open Vva.PointBinding
namespace ${name}Proof
def site : Site := $loc
def cert : Certificate := ⟨$name.rows, site⟩
theorem verified : bind cert $name.rows site = true := by decide
def agreement := bound_read cert $name.rows site verified
def reached := bound_reached cert $name.rows site verified
#print axioms verified
#print axioms agreement
#print axioms reached
example : bind cert $name.rows {site with function := site.function + 1} = false := by decide
example : bind cert $name.rows {site with pc := site.pc + 1} = false := by decide
example : bind cert $name.rows {site with descriptor := site.descriptor + 1} = false := by decide
example : bind cert $name.rows {site with index := site.index + 1} = false := by decide
-- Editing the certificate metadata too cannot authorize another actual site:
-- reparsing the exact image must independently recover the site.
example : let moved := {site with function := site.function + 1};
    bind ⟨$name.rows, moved⟩ $name.rows moved = false := by decide
example : let moved := {site with pc := site.pc + 1};
    bind ⟨$name.rows, moved⟩ $name.rows moved = false := by decide
example : let moved := {site with descriptor := site.descriptor + 1};
    bind ⟨$name.rows, moved⟩ $name.rows moved = false := by decide
example : let moved := {site with index := site.index + 1};
    bind ⟨$name.rows, moved⟩ $name.rows moved = false := by decide

end ${name}Proof
PROOF
    prove "$name" "$out/$name.lean"
done
for case in shadow descriptor branch overwrite backedge; do
    name=${case^}; loc=$(site_literal "$case.site")
    cat > "$out/$name.lean" <<PROOF
import BaseProof
import ${name}IR
set_option maxRecDepth 65536
set_option maxHeartbeats 30000000
open Vva.Bounds Vva.PointBinding
def site : Site := $loc
theorem stale : bind BaseProof.cert $name.rows site = false := by decide
theorem own : bind ⟨$name.rows, site⟩ $name.rows site = false := by decide
#print axioms stale
#print axioms own
PROOF
    if [[ $case == descriptor ]]; then
        cat >> "$out/$name.lean" <<PROOF
theorem unsupportedView : Vva.IRStep.decodeProgram $name.rows site.function = none := by decide
#print axioms unsupportedView
PROOF
    else
        cat >> "$out/$name.lean" <<PROOF
def program : Vva.IRStep.Program := (Vva.IRStep.decodeProgram $name.rows site.function).getD ⟨.point,[],[]⟩
theorem decoded : Vva.IRStep.decodeProgram $name.rows site.function = some program := by decide
theorem rejectedAtRead : Vva.IRStep.unsafeAt program site.pc = true := by decide
def reachedUnsafe := Vva.IRStep.unsafe_witness rejectedAtRead
#print axioms reachedUnsafe
PROOF
    fi
    prove "$name" "$out/$name.lean"
done
wrong=$(site_literal matrix.retarget.site)
cat > "$out/Retarget.lean" <<PROOF
import MatrixProof
import MatrixOriginalIR
set_option maxRecDepth 65536
set_option maxHeartbeats 30000000
open Vva.Bounds Vva.PointBinding
def wrongSite : Site := $wrong
def wrongProgram : Vva.IRStep.Program := (Vva.IRStep.decodeProgram Matrix.rows wrongSite.function).getD ⟨.point,[],[]⟩
theorem decoded : Vva.IRStep.decodeProgram Matrix.rows wrongSite.function = some wrongProgram := by decide
theorem rejectedAtRead : Vva.IRStep.unsafeAt wrongProgram wrongSite.pc = true := by decide
def reachedUnsafe := Vva.IRStep.unsafe_witness rejectedAtRead
#print axioms reachedUnsafe
example : bind MatrixProof.cert Matrix.rows wrongSite = false := by decide
example : bind ⟨Matrix.rows, wrongSite⟩ Matrix.rows wrongSite = false := by decide
-- The original pre-optimization file must not authorize a selected-site proof.
example : bind MatrixProof.cert MatrixOriginal.rows MatrixProof.site = false := by decide
example : bind ⟨MatrixOriginal.rows, MatrixProof.site⟩ Matrix.rows MatrixProof.site = false := by decide
PROOF
prove Retarget "$out/Retarget.lean"
# This marker records only proof replay, never authorization to omit a guard.
printf 'verified\n' > "$out/verified"
