#!/usr/bin/env bash
# External formal experiment; no production change or shared gate.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
stack=$root/target/stack
compiler=$stack/target/velvalia
out=$root/target/ir-step/vector-replay
lean=${LEAN:-lean}
export VELVALIA_GATE_JOBS=4
export LEAN_PATH=$out/lean
mkdir -p "$LEAN_PATH"
test "$(git -C "$stack" rev-parse HEAD)" = be4fe391788a97a34fdd28a30cd2a9dd65ee89e2
test -z "$(git -C "$stack" status --short)"
test -x "$compiler"
case "$("$lean" --version)" in "Lean (version 4.19.0,"*) ;; *) exit 1;; esac
rm -f "$out/verified"
printf 'case\tseconds\tpeak_rss_kib\n' > "$out/replay.tsv"
timed() {
    local name=$1; shift
    /usr/bin/time -a -o "$out/replay.tsv" -f "$name\t%e\t%M" "$@"
}
# The formal6 correspondence guards, on the actual detached D3 stack.
runtime=$stack/library/runtime.vva
awk '/^(pub )?fn (add_extent|payload_class|take_region|allocate|release)\(/ {p=1} p{print} p&&/^}$/ {p=0}' "$runtime" > "$out/helpers"
awk '/^    fn intrinsic_vec_push\(/ {p=1} p{print} p&&/^    }$/ {exit}' "$stack/src/native/intrinsics.vva" > "$out/native-push"
awk '/^        TypeKind::Vec \{ inner \} \| TypeKind::Array \{ inner, \.\. \} => \{/ {p=1} p{print} p&&/^        }$/ {exit}' "$stack/src/native.vva" > "$out/native-cleanup"
awk '/^            TypeKind::Vec \{ \.\. \} => \{/ {p=1} p{print} p&&/^            }$/ {exit}' "$stack/src/native/layout.vva" > "$out/native-layout"
awk '/^    a.bind\(p.remap\);/ {p=1} p{print} p&&/^    a.ret\(\);$/ {exit}' "$stack/src/native/platform.vva" > "$out/native-remap"
(cd "$out" && sha256sum --check --strict <<'HASH'
9927e88ffcc9cc49a58233bb43c43057772438eeb57267daad383ceaad89defc  helpers
d6eed1386959a84a400d6c39e43a8bcb3b7ae0986e7151c09229beafd148227e  native-push
1f49ab16d432fed0a00e34ae4f315f7b440e1b4122cb35261b9a6fd55a1dda97  native-cleanup
77da153ccf81bb2024997395546a2f1e6447b17bb989529f77c81b7a27b3df81  native-layout
d32af0bda9da59782f20a18f5a1d910cca0892f3d1b536475360bee2532965f5  native-remap
HASH
)
sed 's/if bytes <= old_size {/if bytes <= old_size * 2 {/' "$runtime" > "$out/p7-runtime.vva"
if [[ -n ${VELVALIA_P7_RUNTIME:-} ]]; then
    cmp "$out/p7-runtime.vva" "$VELVALIA_P7_RUNTIME"
    echo 'P7 historical mutant: byte-identical'
fi
sed '/^pub fn reallocate(pointer: u64, bytes: u64) -> u64 {/a\    if pointer != 0 { return raw_fail(); }' "$runtime" > "$out/refuse-runtime.vva"
# Quote the complete body and exact native emitter slices, as in formal6.
emit_text() {
    printf 'def %s : List String := [\n' "$1"
    awk '{ if ($0 ~ /["\\]/) exit 1; line=$0; sub(/^[[:space:]]*/, "", line); printf "  %c%s%c,\n",34,line,34 }' "$2"
    printf ']\n'
}
emit_runtime() {
    awk '/^pub fn reallocate\(/ {p=1;n++} p{print} p&&/^}$/ {p=0;closed++} END{if(n!=1 || closed!=1)exit 1}' "$2" > "$out/runtime-body"
    emit_text "$1" "$out/runtime-body"
}
{
    echo 'import VectorBinding'
    echo 'namespace VectorInputs'
    emit_runtime baseline "$runtime"
    emit_runtime p7Source "$out/p7-runtime.vva"
    emit_runtime refusalSource "$out/refuse-runtime.vva"
    emit_text nativePush "$out/native-push"
    emit_text nativeCleanup "$out/native-cleanup"
    emit_text nativeLayout "$out/native-layout"
    echo 'def text : AllocatorRefinement.NativeText := ⟨nativePush,nativeCleanup,nativeLayout⟩'
    echo 'end VectorInputs'
} > "$LEAN_PATH/VectorInputs.lean"

for name in base stale refresh; do
    source="formal/vector-binding/$name.vva"
    if [[ $name == refresh ]]; then source=formal/ir-step/loan-refresh.vva; fi
    "$compiler" ir "$source" --no-store -o "$out/$name.original.vvair"
    "$compiler" build "$out/$name.original.vvair" --entry probe --no-store --profile --profile-ir "$out/$name.selected.vvair" -o "$out/$name.profile"
    "$compiler" check "$out/$name.selected.vvair" --no-store
done
for name in p7 refuse; do
    "$compiler" build "$out/base.original.vvair" --entry probe --no-store --profile --profile-ir "$out/$name.selected.vvair" --runtime-source "$out/$name-runtime.vva" -o "$out/$name.profile"
    cmp "$out/base.selected.vvair" "$out/$name.selected.vvair"
done
# An admitted, benign instruction outside the subset must still be refused.
sed 's/binary 19 "+" 18 17/binary 19 "wrapping_add" 18 17/' "$out/base.selected.vvair" > "$out/outside.selected.vvair"
! cmp -s "$out/base.selected.vvair" "$out/outside.selected.vvair"
"$compiler" check "$out/outside.selected.vvair" --no-store
# Raw IR twin of the rejected source, with live shared projected reference
# held across the push and read afterwards. No admitted image is produced.
awk '
/^destructor 20 1$/ {print "type \"&t20\" ref shared 20"}
/^@5:28 intrinsic/ {print "local \"$\" 4 let\nlocal \"$\" 24 let\nlocal \"$\" 3 let"}
/^@9:9 borrow 15 mut 1$/ {print "@9:1 int 30 0\n@9:1 borrow 31 shared 1 index 30"}
{print}
/^@9:9 intrinsic 16 "vec_push" 15 14$/ {print "@9:1 read 32 copy 31 deref field 0\n@9:1 drop 32\n@9:1 drop 31\n@9:1 drop 30"}
' "$out/base.selected.vvair" > "$out/loan.raw.vvair"
if "$compiler" check "$out/loan.raw.vvair" --no-store > "$out/loan.check.log" 2>&1; then
    echo "unexpected loan admission" >&2; exit 1
fi
grep -F E_BORROW "$out/loan.check.log"
run_case() {
    local name=$1 source=$2 engine=$3 expected_status=$4 expected_output=$5; shift 5
    local status=0
    "$compiler" run "$source" --entry probe --engine "$engine" --no-store "$@" > "$out/$name.$engine.stdout" 2> "$out/$name.$engine.stderr" || status=$?
    echo "$name $engine status=$status"
    cat "$out/$name.$engine.stdout" "$out/$name.$engine.stderr"
    test "$status" = "$expected_status"
    test "$(cat "$out/$name.$engine.stdout")" = "$expected_output"
}
{
    for e in native interpreter; do
        run_case base "$out/base.selected.vvair" "$e" 0 45 --no-opt
        run_case stale "$out/stale.selected.vvair" "$e" 0 45 --no-opt
        run_case refresh "$out/refresh.selected.vvair" "$e" 0 15 --no-opt
        run_case outside "$out/outside.selected.vvair" "$e" 0 45 --no-opt
        run_case p7 "$out/p7.selected.vvair" "$e" 0 45 --no-opt --runtime-source "$out/p7-runtime.vva"
        run_case loan-source formal/vector-binding/loan.vva "$e" 1 ''
        grep -F 'E_BORROW' "$out/loan-source.$e.stderr"
        run_case loan-raw "$out/loan.raw.vvair" "$e" 1 '' --no-opt
        grep -F 'E_BORROW' "$out/loan-raw.$e.stderr"
    done
    run_case refuse "$out/refuse.selected.vvair" native 1 '' --no-opt --runtime-source "$out/refuse-runtime.vva"
    grep -F 'R0006' "$out/refuse.native.stderr"
    run_case refuse "$out/refuse.selected.vvair" interpreter 0 45 --no-opt --runtime-source "$out/refuse-runtime.vva"
    # Exact historical P7 shape (Copy i64, a distinct experiment).
    for e in native interpreter; do
        run_case historical-good formal/vector-binding/p7-historical.vva "$e" 0 2080 --runtime-source "$runtime"
    done
    run_case historical-p7 formal/vector-binding/p7-historical.vva native 0 1662 --runtime-source "$out/p7-runtime.vva"
    run_case historical-p7 formal/vector-binding/p7-historical.vva interpreter 0 2080 --runtime-source "$out/p7-runtime.vva"
} | tee "$out/engines.log"

{
for m in Scalar Native Input Bundle Calls CallInput CallRules PointFacts PointFrames TransferTable BoundsFacts LendingFacts Lending PointRead IRStepDecode IRStep PointBinding MovingVec MovingVecPerm AllocatorRefinement AllocatorPhysical AllocatorNative AllocatorSource AllocatorNativeSource VectorPoint VectorFlow VectorBinding IRStepTrace VectorControls; do
    timed "$m" "$lean" -DwarningAsError=true -o "$LEAN_PATH/$m.olean" "formal/$m.lean"
done
quote() {
    local name=$1 path=$2
    "$lean" --run formal/QuoteIR.lean "$path" "$LEAN_PATH/$name.lean" Init
    sed -i "/^def rows/i namespace $name" "$LEAN_PATH/$name.lean"
    printf 'end %s\n' "$name" >> "$LEAN_PATH/$name.lean"
    timed "$name" "$lean" -DwarningAsError=true -o "$LEAN_PATH/$name.olean" "$LEAN_PATH/$name.lean"
}
quote BaseIR "$out/base.selected.vvair"
quote StaleIR "$out/stale.selected.vvair"
quote RefreshIR "$out/refresh.selected.vvair"
quote LoanIR "$out/loan.raw.vvair"
quote OutsideIR "$out/outside.selected.vvair"
timed VectorInputs "$lean" -DwarningAsError=true -o "$LEAN_PATH/VectorInputs.olean" "$LEAN_PATH/VectorInputs.lean"

# Read numeric operands independently from the selected text. The Lean
# decoder and witness check them again; no site extractor establishes a fact.
push_site() {
    awk '$1=="fn" {f++;pc=0;active=($2=="\"probe\"");prev=""}
      /^@/ {if(active && $2=="intrinsic" && $4=="\"vec_push\"") {
        if(split(prev,b," ")!=5 || b[2]!="borrow" || b[3]!=$5 || b[4]!="mut") exit 2
        site=sprintf("⟨%d,%d,%s,%s,%s⟩",f-1,pc,b[5],$5,$6)
      } prev=$0;pc++} END{if(site=="")exit 1;print site}' "$1"
}
read_site() {
    awk '$1=="fn" {f++;pc=0;active=($2=="\"probe\"");pushed=0}
      /^@/ {if(active && $2=="intrinsic" && $4=="\"vec_push\"") pushed=1
        if(active && pushed && $2=="read" && $4=="copy" && $6=="index" && $8=="field") {
          print pc,$3,$5,$7;exit
        } pc++}' "$1"
}
proof() {
    local name=$1
    timed "$name" "$lean" -DwarningAsError=true -o "$LEAN_PATH/$name.olean" "$LEAN_PATH/$name.lean"
}
for case in base refresh; do
    name=${case^}
    site=$(push_site "$out/$case.selected.vvair")
    read -r readpc dst desc ix < <(read_site "$out/$case.selected.vvair")
    readlen=6; readtag=".plain"; if [[ $case == refresh ]]; then readlen=5; readtag="(.seen $desc $readlen)"; fi
    printf '%s push=%s read=%s/%s/%s/%s\n' "$case" "$site" "$readpc" "$dst" "$desc" "$ix"
    cat > "$LEAN_PATH/${name}Proof.lean" <<PROOF
import ${name}IR
import VectorInputs
import VectorControls
set_option maxRecDepth 65536
set_option maxHeartbeats 40000000
namespace ${name}Proof
open Vva Vva.VectorBinding Vva.VectorBinding.Controls Vva.VectorPoint Vva.IRStepTrace Vva.PointFacts
open AllocatorRefinement VectorInputs
def site : PushSite := $site
def cert : Binding := ⟨${name}IR.rows,site,baseline,text⟩
def p : IRStep.Program := model ${name}IR.rows site.function
theorem decodedModel : IRStep.decodeProgram ${name}IR.rows site.function = some p := by decide
theorem verified : bind cert ${name}IR.rows site baseline text = true := by decide
theorem verifiedProgram : IRStep.verify p = true := program_verified verified decodedModel
def exactPoint := bound_point cert ${name}IR.rows site baseline text verified referenceLaws referenceNativeLaws
def full := bound_full cert ${name}IR.rows site baseline text verified referenceLaws referenceNativeLaws
theorem growFound : (witness p baseline text (atLength site.pc 4)).isSome = true := by decide
def growVisit := certified_visit verified decodedModel growFound
theorem postFound : (witness p baseline text (atLength site.pc 5)).isSome = true := by decide
def backedgeVisit := certified_visit verified decodedModel postFound
theorem actualRead : p.code[$readpc]? = some (.op (.readVec $dst $desc $ix)) := by decide
theorem readFound : (witness p baseline text (atIndex $readpc $readlen $ix 4 $readtag)).isSome = true := by decide
def exactIndexVisit := indexed_witness readFound
#print axioms exactIndexVisit
theorem readCertified :
    ∃ s fr, Reach (VectorPoint.Start p) (VectorPoint.Edge p baseline text referenceHost referenceNative) $readpc s ∧
      s.backing = some fr ∧ ∃ i tag, IRStep.exactIndex s.logical $ix = some (i,tag) ∧
      IRStep.stampCurrent tag $desc fr.desc.length = true ∧
      IndexCurrent (observation {fr with origin := $desc}) i {fr with origin := $desc} := by
  obtain ⟨s,fr,path,back,_,_,_⟩ := indexed_witness readFound
  exact ⟨s,fr,path,back,reached_index verifiedProgram (by decide) (by decide)
    referenceLaws referenceNativeLaws path actualRead back⟩
#print axioms verified
#print axioms exactPoint
#print axioms full
#print axioms growVisit
#print axioms backedgeVisit
#print axioms readCertified
end ${name}Proof
PROOF
    # Both positive specimens instantiate the same generated proof.
    # readCertified theorem instantiates the actual read-site proof.
    proof "${name}Proof"
done

staleSite=$(push_site "$out/stale.selected.vvair")
loanSite=$(push_site "$out/loan.raw.vvair")
outsideSite=$(push_site "$out/outside.selected.vvair")
read -r staleRead _ _ _ < <(read_site "$out/stale.selected.vvair")
loanBorrow=$(awk '$1=="fn" {pc=0;active=($2=="\"probe\"")} /^@/{if(active && $2=="borrow" && $4=="mut" && prev~/borrow .* shared .* index/) {print pc;exit} prev=$0;pc++}' "$out/loan.raw.vvair")
test -n "$loanBorrow"
printf 'stale push=%s bad read=%s; loan push=%s bad borrow=%s; outside push=%s\n' "$staleSite" "$staleRead" "$loanSite" "$loanBorrow" "$outsideSite"
cat > "$LEAN_PATH/NegativeProof.lean" <<PROOF
import BaseProof
import StaleIR
import LoanIR
import OutsideIR
import VectorControls
set_option maxRecDepth 65536
set_option maxHeartbeats 40000000
namespace NegativeProof
open Vva Vva.VectorBinding Vva.VectorBinding.Controls Vva.VectorPoint Vva.IRStepTrace Vva.PointFacts
open AllocatorRefinement VectorInputs
def staleSite : PushSite := $staleSite
def loanSite : PushSite := $loanSite
def outsideSite : PushSite := $outsideSite
def staleP : IRStep.Program := model StaleIR.rows staleSite.function
def loanP : IRStep.Program := model LoanIR.rows loanSite.function
theorem staleDecoded : IRStep.decodeProgram StaleIR.rows staleSite.function = some staleP := by decide
theorem loanDecoded : IRStep.decodeProgram LoanIR.rows loanSite.function = some loanP := by decide
theorem staleRefused : bind ⟨StaleIR.rows,staleSite,baseline,text⟩ StaleIR.rows staleSite baseline text = false := by decide
theorem loanRefused : bind ⟨LoanIR.rows,loanSite,baseline,text⟩ LoanIR.rows loanSite baseline text = false := by decide
theorem outsideRefused : bind ⟨OutsideIR.rows,outsideSite,baseline,text⟩ OutsideIR.rows outsideSite baseline text = false := by decide
theorem outsideDecode : IRStep.decodeProgram OutsideIR.rows outsideSite.function = none := by decide
theorem staleFound : (witness staleP baseline text (badAt staleP $staleRead)).isSome = true := by decide
def staleAtRead := bad_witness staleFound
theorem loanFound : (witness loanP baseline text (stuckAt loanP $loanBorrow)).isSome = true := by decide
def loanAtBorrow := stuck_witness loanFound
theorem p7Refused : bind ⟨BaseIR.rows,BaseProof.site,p7Source,text⟩ BaseIR.rows BaseProof.site p7Source text = false := by decide
theorem forcedRefused : bind ⟨BaseIR.rows,BaseProof.site,refusalSource,text⟩ BaseIR.rows BaseProof.site refusalSource text = false := by decide
theorem p7Found : (witness BaseProof.p p7Source text (p7At p7Source text BaseProof.site.pc)).isSome = true := by decide
def p7AtGrowth := p7_witness p7Found
def failAtFull (v : Visit) := atLength BaseProof.site.pc 4 v
theorem trapFound : (witness BaseProof.p baseline text (atLength (IRStep.trapPC BaseProof.p BaseProof.site.pc) 4) failAtFull).isSome = true := by decide
def failureAtOwnSite := failure_witness trapFound
-- Rewritten metadata may identify a different valid push only if a NEW
-- certificate independently proves it; exact-image/site reuse is refused.
example : bind BaseProof.cert BaseIR.rows {BaseProof.site with pc := 5} baseline text = false := by decide
example : bind BaseProof.cert StaleIR.rows staleSite baseline text = false := by decide
example : bind BaseProof.cert BaseIR.rows BaseProof.site p7Source text = false := by decide
example : bind ⟨BaseIR.rows,{BaseProof.site with receiver := 4},baseline,text⟩ BaseIR.rows {BaseProof.site with receiver := 4} baseline text = false := by decide
#print axioms staleRefused
#print axioms loanRefused
#print axioms outsideRefused
#print axioms outsideDecode
#print axioms staleAtRead
#print axioms loanAtBorrow
#print axioms p7Refused
#print axioms forcedRefused
#print axioms p7AtGrowth
#print axioms failureAtOwnSite
end NegativeProof
PROOF
proof NegativeProof
} | tee "$out/lean.log"
# No native_decide, sorryAx or classical choice anywhere in the audit.
awk '/depends on axioms:/ {
    n++; sub(/^.*depends on axioms: \[/,""); sub(/\]$/,"");
    count=split($0,a,", ");
    for (i=1;i<=count;i++) if (a[i]!="propext" && a[i]!="Quot.sound") { print "Unexpected axiom: " a[i] > "/dev/stderr"; bad=1 }
} END { if (n<10 || bad) exit 1 }' "$out/lean.log"
wc -l -c formal/IRStep*.lean formal/PointBinding.lean formal/Vector*.lean
wc -c "$LEAN_PATH"/*.olean | tail -1
echo 'verified' > "$out/verified"
