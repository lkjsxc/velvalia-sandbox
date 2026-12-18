#!/usr/bin/env bash
# Fresh kernel builds of the concrete semantics and universal refinement.
# The previous combined replay supplies the actual, audited selected images
# and positive binding sources, not a cached proof for this check.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
replay=$root/target/ir-step
out=$replay/refine-check
lean=${LEAN:-lean}
export VELVALIA_GATE_JOBS=4
case "$("$lean" --version)" in "Lean (version 4.19.0,"*) ;; *) exit 1;; esac
test -f "$replay/verified"
test -f "$replay/point-replay/verified"
test -f "$replay/vector-replay/verified"
test "$(git -C target/stack rev-parse HEAD)" = be4fe391788a97a34fdd28a30cd2a9dd65ee89e2
test -z "$(git -C target/stack status --short)"
mkdir -p "$out"
rm -f "$out/verified"
rm -rf "$out/lean" "$out/point" "$out/vector"
mkdir -p "$out/lean" "$out/point" "$out/vector"
printf 'phase\tseconds\tpeak_rss_kib\n' > "$out/timings.tsv"
timed() {
    local phase=$1; shift
    /usr/bin/time -a -o "$out/timings.tsv" -f "$phase\t%e\t%M" "$@"
}
compile() {
    local module=$1 source=$2 dest=$3
    timed "$module" "$lean" -DwarningAsError=true -o "$dest/$module.olean" "$source"
}
# No untrusted proof escapes in the new modules or the changed transfer.
files=(formal/IRStep.lean formal/IRStepConcrete.lean formal/IRStepRefine.lean
       formal/IRStepSafety.lean formal/IRStepRefineBindings.lean formal/IRStepRefineControls.lean
       formal/IRStepConcreteRun.lean formal/ir-step/ConcretePoint.lean formal/ir-step/ConcreteVector.lean)
if grep -nE '(^|[^[:alnum:]_])(sorry|axiom|native_decide|implemented_by|extern|unsafe)([^[:alnum:]_]|$)' "${files[@]}"; then
    echo 'Forbidden proof escape' >&2
    exit 1
fi

{
    export LEAN_PATH=$out/lean
    for module in Scalar Native Input Bundle Calls CallInput CallRules PointFacts PointFrames TransferTable BoundsFacts LendingFacts Lending PointRead IRStepDecode IRStep PointBinding MovingVec MovingVecPerm AllocatorRefinement AllocatorPhysical AllocatorNative AllocatorSource AllocatorNativeSource VectorPoint VectorFlow VectorBinding IRStepTrace VectorControls IRStepConcrete IRStepRefine IRStepSafety IRStepRefineBindings IRStepRefineControls IRStepConcreteRun; do
        compile "$module" "formal/$module.lean" "$out/lean"
    done

    # Namespaces overlap in the historical replay; isolate the two images.
    export LEAN_PATH=$out/point:$out/lean
    compile BaseIR "$replay/point-replay/lean/BaseIR.lean" "$out/point"
    compile BaseProof "$replay/point-replay/Base.lean" "$out/point"
    compile ConcretePoint formal/ir-step/ConcretePoint.lean "$out/point"

    export LEAN_PATH=$out/vector:$out/lean
    for module in BaseIR RefreshIR VectorInputs BaseProof RefreshProof; do
        compile "$module" "$replay/vector-replay/lean/$module.lean" "$out/vector"
    done
    compile ConcreteVector formal/ir-step/ConcreteVector.lean "$out/vector"
} 2>&1 | tee "$out/lean.log"

# Count the required theorems individually and reject any unexpected axiom
# reported by the kernel, including transitive dependencies.
for theorem in Vva.IRStepConcrete.entry_refines Vva.IRStepConcrete.step_refines \
    Vva.IRStepConcrete.reachable_refines Vva.IRStepConcrete.verified_concrete_safety \
    Vva.IRStepConcrete.checked_word_exact Vva.IRStepConcrete.checked_word_trap_iff \
    Vva.IRStepRefineControls.rank_mutant_breaks Vva.IRStepRefineControls.underflow_mutant_breaks \
    Vva.IRStepRefineControls.overflow_mutant_breaks Vva.IRStepRefineControls.signed_underflow_mutant_breaks \
    Vva.IRStepRefineControls.stamp_mutant_breaks Vva.PointBinding.bound_concrete \
    Vva.VectorBinding.bound_concrete ConcretePoint.safety ConcreteVector.safety ConcreteVector.refreshSafety \
    Vva.IRStepConcrete.advance_reachable Vva.IRStepConcrete.no_bounds_fault \
    ConcretePoint.path ConcretePoint.returns42 ConcreteVector.basePath ConcreteVector.refreshPath \
    ConcreteVector.firstFailedPath ConcreteVector.growthFailedPath ConcreteVector.returns45 \
    ConcreteVector.returns15 ConcreteVector.firstAllocationTraps ConcreteVector.growthAllocationTraps; do
    grep -F "'$theorem' " "$out/lean.log" > /dev/null
done
awk '/depends on axioms:/ {
    n++; sub(/^.*depends on axioms: \[/,""); sub(/\]$/,"");
    count=split($0,a,", ");
    for (i=1;i<=count;i++) if (a[i]!="propext" && a[i]!="Quot.sound") {
        print "Unexpected axiom: " a[i] > "/dev/stderr"; bad=1
    }
} END { if (n<16 || bad) exit 1 }' "$out/lean.log"
test -z "$(git -C target/stack status --short)"
cat "$out/timings.tsv"
printf 'verified\n' > "$out/verified"
