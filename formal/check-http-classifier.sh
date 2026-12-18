#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 3 || ! $2 =~ ^[0-9]+$ || ! $3 =~ ^[0-9]+$ ]]; then
    echo "usage: $0 CHECKED_IR CALLER_INDEX CALL_PC" >&2
    exit 2
fi
ir=$(realpath "$1")
caller=$2
pc=$3
lean=$(command -v "${LEAN:-lean}")
cd "$(dirname "$0")/.."
compiler=${VELVALIA_COMPILER:-target/velvalia}
mkdir -p target
work=$(mktemp -d "$PWD/target/http-classifier.XXXXXX")
export LEAN_PATH=$work
cp -- "$ir" "$work/input.vvair"

"$compiler" check "$work/input.vvair" --no-store
for module in Scalar Native Input Bundle StructuredControl HttpRejection HttpClassifier; do
    "$lean" -DwarningAsError=true -o "$work/$module.olean" "formal/$module.lean"
done
"$lean" --run formal/QuoteHttpClassifier.lean "$work/input.vvair" "$caller" "$pc" "$work/Actual.lean"
cat >> "$work/Actual.lean" <<'EOF'
set_option maxRecDepth 16384
set_option maxHeartbeats 1600000
theorem actualClassifier :
  ∃ fn, decodeClassifier target block = some fn ∧ ∀ byte, fn.eval byte = some (token byte) :=
  classifier_token (by decide +kernel : checkClassifier target block = true)
#print axioms actualClassifier
EOF
"$lean" -DwarningAsError=true "$work/Actual.lean" | tee "$work/axioms"
if grep -E 'sorryAx|Lean.ofReduceBool' "$work/axioms"; then
    exit 1
fi
sha256sum "$work/input.vvair"
printf 'classifier witness for function %s instruction %s in %s\n' "$caller" "$pc" "$work"
