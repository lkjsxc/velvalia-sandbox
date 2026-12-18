#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
out=$root/target/ir-step/audit
lean=${LEAN:-lean}
export LEAN_PATH=$root/target/ir-step/vector-replay/lean
test -f "$LEAN_PATH/IRStep.olean"
mkdir -p "$out/assign-mutant" "$out/stamp-mutant"
node formal/ir-step/audit.mjs target/stack "$out/DecoderAudit.lean"
"$lean" -DwarningAsError=true "$out/DecoderAudit.lean"
"$lean" -DwarningAsError=true -o "$out/IRStepAudit.olean" formal/IRStepAudit.lean

# Both mutants must compile. Their independently expected effects must fail.
sed 's/\["assign", a, d\]/["assign", d, a]/' formal/IRStepDecode.lean > "$out/assign-mutant/IRStepDecode.lean"
! cmp -s formal/IRStepDecode.lean "$out/assign-mutant/IRStepDecode.lean"
"$lean" -DwarningAsError=true -o "$out/assign-mutant/IRStepDecode.olean" "$out/assign-mutant/IRStepDecode.lean"
if LEAN_PATH="$out/assign-mutant:$LEAN_PATH" "$lean" -DwarningAsError=true "$out/DecoderAudit.lean" > "$out/assign-mutant.log" 2>&1; then
    echo 'swapped assignment decoder accepted' >&2; exit 1
fi
grep -F 'decodeRow auditDecls ["assign", "4", "3"]' "$out/assign-mutant.log"

sed 's/\.num (\.exact xs.length) (\.seen base rev)/.num (.exact xs.length) .plain/' formal/IRStep.lean > "$out/stamp-mutant/IRStep.lean"
! cmp -s formal/IRStep.lean "$out/stamp-mutant/IRStep.lean"
"$lean" -DwarningAsError=true -o "$out/stamp-mutant/IRStep.olean" "$out/stamp-mutant/IRStep.lean"
if LEAN_PATH="$out/stamp-mutant:$LEAN_PATH" "$lean" -DwarningAsError=true formal/IRStepAudit.lean > "$out/stamp-mutant.log" 2>&1; then
    echo 'extent stamp erasure accepted' >&2; exit 1
fi
grep -F 'one (Op.len 6 12) shared' "$out/stamp-mutant.log"
echo 'row/edge audit and both mutation refusals passed'
