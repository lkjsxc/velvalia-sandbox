#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
case "$("$lean" --version)" in
    "Lean (version 4.19.0,"*) ;;
    *) echo "expected Lean 4.19.0" >&2; exit 1 ;;
esac
# Drift tripwire for the manually modeled source, not a translation proof.
runtime=${VELVALIA_MOVING_VEC_RUNTIME:-library/runtime.vva}
digest=$(awk '/^(pub )?fn (add_extent|payload_class|take_region|allocate|release|reallocate)\(/ { printing=1 } printing { print } printing && /^}$/ {printing=0}' "$runtime" | sha256sum)
case "$digest" in
    "6e3281588fa9873578c539d50b099bda6065a3fc80fbaff1a527a6cb9b3edb1a  -") ;;
    *) echo "modeled runtime functions changed; review correspondence before replay" >&2; exit 1 ;;
esac
mkdir -p target
tmp=$(mktemp -d "$PWD/target/formal-moving-vec.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"
"$lean" -DwarningAsError=true -o "$tmp/MovingVec.olean" formal/MovingVec.lean
"$lean" -DwarningAsError=true -o "$tmp/MovingVecPerm.olean" formal/MovingVecPerm.lean
"$lean" -DwarningAsError=true -o "$tmp/MovingVecControls.olean" formal/MovingVecControls.lean > "$tmp/axioms"
cat "$tmp/axioms"
# The printed axiom dependencies of all exported acceptance theorems must
# be a subset of the two permitted axioms. A missing report is a failure.
[ "$(grep -c 'depends on axioms:' "$tmp/axioms")" -eq 15 ]
if grep 'depends on axioms:' "$tmp/axioms" | grep -Ev 'depends on axioms: \[(propext|Quot\.sound)(, (propext|Quot\.sound))?\]$'; then
    echo "unexpected axiom dependency" >&2; exit 1
fi
for control in useAfterFree doubleFree loanAcrossGrow p7Accepted transposeAccepted; do
    printf 'import MovingVecControls\nexample : MovingVec.Controls.%s = true := by decide\n' "$control" > "$tmp/FalseClaim.lean"
    if "$lean" -DwarningAsError=true "$tmp/FalseClaim.lean" > "$tmp/diagnostic" 2>&1; then
        echo "unexpected positive proof: $control" >&2; exit 1
    fi
    grep -F "tactic 'decide' proved that the proposition" "$tmp/diagnostic" >/dev/null
    grep -F "MovingVec.Controls.$control = true" "$tmp/diagnostic" >/dev/null
    printf 'refused false positive: %s\n' "$control"
done
wc -l -c formal/MovingVec.lean formal/MovingVecPerm.lean formal/MovingVecControls.lean
wc -c "$tmp/MovingVec.olean" "$tmp/MovingVecPerm.olean" "$tmp/MovingVecControls.olean"
echo 'ok moving vector: universal good contract; both mutants impossible; permission and failure/drop trace controls'
