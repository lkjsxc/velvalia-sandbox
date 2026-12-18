#!/bin/sh
# Replay the qualified M1 artifact and build only its Lean witnesses.
set -eu
cd "$(dirname "$0")/.."
compiler=${VELVALIA_COMPILER:-target/velvalia}
lean=$(command -v "${LEAN:-lean}")
case "$("$lean" --version)" in
    "Lean (version 4.19.0,"*) ;;
    *) echo "expected Lean 4.19.0" >&2; exit 1 ;;
esac
bin=$(cd "$(dirname "$lean")" && pwd)
mkdir -p target
tmp=$(mktemp -d "$PWD/target/formal-m1.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

"$compiler" ir platform/uefi/kernel.vva --no-store -o "$tmp/kernel.vvair"
"$compiler" check "$tmp/kernel.vvair" --no-store
"$compiler" build tests/uefi/user/success.vva --target velvalia-user --no-store -o "$tmp/success.vvauser"
"$compiler" build "$tmp/kernel.vvair" --target x86_64-uefi --grant serial/com1 --grant timer \
    --user-image "$tmp/success.vvauser" --no-store -o "$tmp/success.efi"
python3 formal/m1-input.py "$tmp"

# Keep generated input and the entire Lake package under the ignored target.
cp formal/M1Frames.lean formal/M1Contract.lean formal/M1Census.lean \
    formal/M1Native.lean formal/M1Binding.lean "$tmp/"
cat > "$tmp/lakefile.toml" <<'LAKE'
name = "m1"
defaultTargets = ["M1Proof"]
[leanOptions]
warningAsError = true
[[lean_lib]]
name = "M1Proof"
roots = ["M1Frames", "M1Contract", "M1Census", "M1Native", "M1Input", "M1Binding"]
LAKE
(cd "$tmp" && "$bin/lake" build)
export LEAN_PATH="$tmp/.lake/build/lib/lean"

{
    echo "import M1Census"
    echo "import M1Binding"
    awk '/^namespace / {ns=$2} /^theorem / {print "#print axioms " ns "." $2}' "$tmp"/M1*.lean
} > "$tmp/Audit.lean"
"$lean" -DwarningAsError=true "$tmp/Audit.lean" > "$tmp/axioms" || { cat "$tmp/axioms"; exit 1; }
cat "$tmp/axioms"
test "$(grep -c '^#print axioms ' "$tmp/Audit.lean")" -eq "$(grep -c 'axioms' "$tmp/axioms")"
awk -f formal/check-axiom-log.awk "$tmp/axioms"

for mutant in bypass late; do
    cat > "$tmp/FalseClaim.lean" <<LEAN
import M1Binding
open M1.Native
set_option maxRecDepth 8192
example : checked $mutant = true := by decide +kernel
LEAN
    if "$lean" -DwarningAsError=true "$tmp/FalseClaim.lean" > "$tmp/refusal" 2>&1; then
        echo "false claim accepted for $mutant" >&2; exit 1
    fi
    grep -F "tactic 'decide' proved that the proposition" "$tmp/refusal" >/dev/null
    grep -F "checked $mutant = true" "$tmp/refusal" >/dev/null
    echo "ok rejected false M1 claim for $mutant"
done
echo "ok M1 conservation, map and run, retirement, 14 open partitions and 6144 map decisions"
