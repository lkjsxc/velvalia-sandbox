#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
case "$("$lean" --version)" in
    "Lean (version 4.19.0,"*) ;;
    *) echo "expected Lean 4.19.0" >&2; exit 1 ;;
esac
mkdir -p target
tmp=$(mktemp -d "$PWD/target/formal-safety.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"
"$lean" -DwarningAsError=true -o "$tmp/Scalar.olean" formal/Scalar.lean
"$lean" -DwarningAsError=true -o "$tmp/SafetyControls.olean" formal/SafetyControls.lean
cat > "$tmp/FalseClaim.lean" <<'EOF'
import SafetyControls
example : Vva.admit SafetyControls.moved = true := by decide
EOF
if "$lean" "$tmp/FalseClaim.lean" > "$tmp/diagnostic" 2>&1; then
    echo "unexpected proof of the move-after-consumption mutant" >&2; exit 1
fi
grep -F "tactic 'decide' proved that the proposition" "$tmp/diagnostic" >/dev/null
grep -F "Vva.admit SafetyControls.moved = true" "$tmp/diagnostic" >/dev/null
echo "ok initialization safety; false admission claim rejected"
