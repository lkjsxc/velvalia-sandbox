#!/usr/bin/env bash
# Optional fresh byte-refinement replay; no production gate dependency.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
gate_started_ns=$(date +%s%N)
out=$root/target/lower-refine/check
lean=${LEAN:-lean}
compiler=${VELVALIA_COMPILER:-$root/target/velvalia}
export VELVALIA_GATE_JOBS=4
case "$("$lean" --version)" in "Lean (version 4.19.0,"*) ;; *) exit 1;; esac
lean=$(command -v "$lean")
test -x "$compiler"
mkdir -p "$out"
rm -f "$out/verified"
rm -rf "$out/lean" "$out/replay"
mkdir -p "$out/lean"
export LEAN_PATH="$out/lean"
printf 'phase\tseconds\tpeak_rss_kib\n' > "$out/timings.tsv"
files=(formal/LowerArith.lean formal/LowerMachine.lean formal/LowerDecode.lean formal/LowerValidate.lean formal/LowerGuard.lean formal/lower-refine/Controls.lean)
if rg -n '\b(sorry|axiom|native_decide|implemented_by|extern|unsafe)\b' "${files[@]}"; then
    echo 'Forbidden proof escape' >&2
    exit 1
fi
compile() {
    /usr/bin/time -a -o "$out/timings.tsv" -f "$1\t%e\t%M" \
        "$lean" -DwarningAsError=true -o "$out/lean/$1.olean" "formal/$1.lean"
}
{
    for module in Scalar Native Input Bundle Calls CallInput CallRules PointFacts PointFrames \
        TransferTable BoundsFacts LendingFacts Lending PointRead IRStepDecode IRStep IRStepConcrete \
        IRStepRefine IRStepSafety IRStepConcreteRun LowerArith LowerMachine LowerDecode LowerValidate LowerGuard; do
        compile "$module"
    done
    "$lean" -DwarningAsError=true -o "$out/lean/LowerControls.olean" formal/lower-refine/Controls.lean
    /usr/bin/time -a -o "$out/timings.tsv" -f 'actual-bytes\t%e\t%M' \
        node formal/lower-refine/replay.mjs "$compiler" "$lean" "$out/replay"
    if [[ ${VELVALIA_OBSERVE_ELF:-0} == 1 ]]; then
        /usr/bin/time -a -o "$out/timings.tsv" -f 'exact-image-observation\t%e\t%M' \
            node formal/lower-refine/observe.mjs "$out/replay"
    fi
} 2>&1 | tee "$out/lean.log"
awk -f formal/check-axiom-log.awk "$out/lean.log" "$out/replay/lean.log"
for theorem in Vva.LowerArith.native_checked_correct Vva.LowerArith.native_trap_iff \
    Vva.LowerMachine.track_sound Vva.LowerMachine.run_sound Vva.LowerMachine.every_prefix \
    Vva.LowerDecode.decoded_targets Vva.LowerDecode.decoded_frame_preserved \
    Vva.LowerValidate.every_finite_execution_refines \
    Vva.LowerValidate.validated_terminal_exists \
    Vva.LowerGuard.checked_execution_refines Vva.LowerGuard.every_guard_execution; do
    rg -F "'$theorem'" "$out/lean.log" >/dev/null
done
printf "'good' depends on axioms:\n[propext,\n Quot.sound]\n" > "$out/audit-good.log"
awk -f formal/check-axiom-log.awk "$out/audit-good.log"
printf "'bad' depends on axioms:\n[propext,\n Classical.choice]\n" > "$out/audit-bad.log"
if awk -f formal/check-axiom-log.awk "$out/audit-bad.log" > "$out/audit-bad.out" 2>&1; then
    echo 'Wrapped forbidden axiom accepted' >&2
    exit 1
fi
rg -F 'forbidden axiom name' "$out/audit-bad.out" >/dev/null
gate_finished_ns=$(date +%s%N)
awk -v ns="$((gate_finished_ns - gate_started_ns))" 'BEGIN { printf "%.3f\n", ns / 1000000000 }' > "$out/wall-seconds.txt"
printf 'verified\n' > "$out/verified"
cat "$out/timings.tsv"
