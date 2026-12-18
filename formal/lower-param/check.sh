#!/usr/bin/env bash
# Optional parameter transfer/cutpoint proof; no production gate dependency.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
started_ns=$(date +%s%N)
out=$root/target/lower-param/check
lean=${LEAN:-lean}
compiler=${VELVALIA_COMPILER:-$root/target/velvalia}
export VELVALIA_GATE_JOBS=4
case "$("$lean" --version)" in "Lean (version 4.19.0,"*) ;; *) exit 1;; esac
lean=$(command -v "$lean")
test -x "$compiler"
mkdir -p "$out"
rm -rf "$out/lean" "$out/replay"
mkdir -p "$out/lean"
export LEAN_PATH="$out/lean"
printf 'phase\tseconds\tpeak_rss_kib\n' > "$out/timings.tsv"
files=(formal/LowerParamStorage.lean formal/LowerParamDecode.lean formal/LowerParamIR.lean formal/LowerParamValidate.lean)
if rg -n '\b(sorry|axiom|native_decide|implemented_by|extern|unsafe)\b' "${files[@]}"; then
    echo 'Forbidden proof form' >&2
    exit 1
fi
compile() {
    /usr/bin/time -a -o "$out/timings.tsv" -f "$1\t%e\t%M" \
        "$lean" -DwarningAsError=true -o "$out/lean/$1.olean" "formal/$1.lean"
}
{
    for module in Scalar Native Input Bundle Calls CallInput CallRules PointFacts PointFrames \
        TransferTable BoundsFacts LendingFacts Lending PointRead IRStepDecode IRStep IRStepConcrete \
        IRStepConcreteRun LowerArith LowerMachine LowerDecode LowerParamStorage LowerParamDecode \
        LowerParamIR LowerParamValidate; do
        compile "$module"
    done
    for script in formal/lower-param/*.mjs; do node --check "$script"; done
    /usr/bin/time -a -o "$out/timings.tsv" -f 'actual-bytes\t%e\t%M' \
        node formal/lower-param/replay.mjs "$compiler" "$lean" "$out/replay"
} 2>&1 | tee "$out/lean.log"
awk -f formal/check-axiom-log.awk "$out/lean.log" "$out/replay/lean.log"
for theorem in Vva.LowerParamDecode.decoded_trace_preserves_protected \
    Vva.LowerParamDecode.cutpoint_unique Vva.LowerParamIR.every_cut_reachable \
    Vva.LowerParamValidate.every_cutpoint Vva.LowerParamValidate.every_execution_at_cut \
    Vva.LowerParamValidate.normal_return Vva.LowerParamValidate.every_terminal_execution \
    Vva.LowerParamValidate.ir_binding; do
    rg -F "'$theorem'" "$out/lean.log" >/dev/null
done
printf "'good' depends on axioms:\n[propext,\n Quot.sound]\n" > "$out/audit-good.log"
awk -f formal/check-axiom-log.awk "$out/audit-good.log"
printf "'bad' depends on axioms:\n[propext,\n Classical.choice]\n" > "$out/audit-bad.log"
if awk -f formal/check-axiom-log.awk "$out/audit-bad.log" > "$out/audit-bad.out" 2>&1; then
    echo 'Wrapped forbidden dependency accepted' >&2
    exit 1
fi
rg -F 'forbidden axiom name' "$out/audit-bad.out" >/dev/null
finished_ns=$(date +%s%N)
awk -v ns="$((finished_ns-started_ns))" 'BEGIN {printf "%.3f\n",ns/1000000000}' > "$out/wall-seconds.txt"
cat "$out/timings.tsv"
