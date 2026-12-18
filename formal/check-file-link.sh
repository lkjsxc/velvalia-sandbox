#!/bin/sh
# LEAN=/absolute/path/to/lean-4.19.0/bin/lean sh formal/check-file-link.sh
set -eu
umask 077
unset LEAN_PATH LEAN_SRC_PATH LEAN_SYSROOT
export LEAN

refuse() {
    printf 'File split: %s\n' "$1" >&2
    exit 1
}

case ${LEAN:-} in
    /*) ;;
    *) refuse 'set LEAN to the absolute path of Lean 4.19.0' ;;
esac
[ "$("$LEAN" --short-version)" = 4.19.0 ] || refuse 'expected Lean 4.19.0'
"$LEAN" --version
here=$(CDPATH= cd "$(dirname "$0")" && pwd -P)
root=$(CDPATH= cd "$here/.." && pwd -P)
out=$(mktemp -d /tmp/velvalia-file-link.XXXXXXXX)
trap 'rm -rf "$out"' 0
trap 'exit 1' HUP INT TERM
cd "$out"
mkdir harness src deps
gzip -dc "$root/seed/velvalia.gz" >velvalia
chmod 700 velvalia
sh "$root/tools/harness-closure.sh" tests/fixtures/authority_ceiling.vva "$out/harness"
for name in direct contracts drop_contract; do
    cp "$root/tests/fixtures/authority_ceiling/$name.vvair" harness/
done
cp "$root/tests/conformance/cells/ir_callable_cell.vvair" harness/callable.vvair
cp "$root/tests/fixtures/dyn_trait/ir/dispatch.vvair" harness/dyn.vvair
mv harness/main.vva original
sha256sum -c <<'PIN'
4d83237f3b1ebfe6ee6e8814d427609607aa90c3d4c8d1f1fcba2e9b60abcdd1  velvalia
698c970221418c36ec1ceb1261462ceefa169b86664f982ea515f123e380fc59  original
f2631fcde17b7b6255b55c72ffee9ad4ede306337311f4d5dd59dd946994c838  harness/direct.vvair
PIN

# Keep the original checks. Name the exact map passed into check_unit and
# inspect both CheckedUnits immediately after the consumer is admitted.
sed -e 's/^fn unit_controls() {$/fn unit_controls(out: \&mut Stdout) {/' \
    -e 's/^    unit_controls();$/    unit_controls(\&mut out);/' \
    -e '/^    let unit = units::check_unit("app", "app-input",/ {
        i\
    let maps = [imports(\&interface)];
        s/\&\[imports(\&interface)\]/\&maps/
        a\
    capture_split(out, \&provider, \&unit, \&maps[0]);
    }' original >harness/main.vva
cat "$here/file-link/capture.vva" >>harness/main.vva
set -- main.vva --source-dir "$out/harness" --library-dir "$root/library" --grant out --no-store
./velvalia build "$@" -o measure
./measure >capture
./velvalia run "$@" --engine interpreter >interpreted
cmp capture interpreted
sha256sum capture
"$LEAN" -j1 -DwarningAsError=true --run "$here/QuoteIR.lean" capture src/FileLinkInput.lean \
    Init Vva.UnitEffects.FileLink.Capture

cat >modules <<'EOF'
Scalar Init
Native Scalar
Input Native
Bundle Input
UnitEffects Init
UnitEffectsCheck UnitEffects
UnitEffectLink UnitEffects UnitEffectsCheck
DirectCallRefinement UnitEffects UnitEffectsCheck
TypedDropRefinement UnitEffects UnitEffectsCheck DirectCallRefinement
FileLink UnitEffectLink DirectCallRefinement TypedDropRefinement
FileLinkInput Init
FileLinkFixture FileLink FileLinkInput Bundle
FileLinkControls FileLinkFixture
EOF
policy=$here/ProofSourcePolicy.lean
set --
while read -r module imports; do
    if [ "$module" != FileLinkInput ]; then cp "$here/$module.lean" src/; fi
    printf '%s %s\n' "$out/src/$module.lean" "$imports" >>manifest
    set -- "$@" "$module"
done <modules
"$LEAN" -j1 -DwarningAsError=true --run "$policy" "$out/manifest"
export LEAN_PATH="$out/deps"
lib=$("$LEAN" --print-libdir)
while read -r module imports; do
    for dep in Init $imports; do
        case "$dep" in
            Init) printf '%s\n' "$lib/Init.olean" ;;
            *) printf '%s\n' "$out/deps/$dep.olean" ;;
        esac
    done >expected
    "$LEAN" -j1 --deps "src/$module.lean" >actual
    cmp expected actual || refuse "unexpected imports in $module"
    "$LEAN" -j1 --root=src -DwarningAsError=true -o "deps/$module.olean" "src/$module.lean"
done <modules
"$LEAN" -j1 -DwarningAsError=true --run "$policy" kernel "$@"
printf '%s\n' "$@" >audit.imports
cat >audit.names <<'EOF'
Vva.UnitEffects.linked_effect_closure
Vva.UnitEffects.linked_trace_bounded
Vva.UnitEffects.FileLink.agrees_iff
Vva.UnitEffects.FileLink.transport
Vva.UnitEffects.FileLink.Fixture.measured
Vva.UnitEffects.FileLink.Fixture.measured_slots
Vva.UnitEffects.FileLink.Fixture.correspondence
Vva.UnitEffects.FileLink.Fixture.linked
Vva.UnitEffects.FileLink.Controls.real_split
Vva.UnitEffects.FileLink.Controls.same_row_twin
Vva.UnitEffects.FileLink.Controls.different_body
Vva.UnitEffects.FileLink.Controls.publications
Vva.UnitEffects.FileLink.Controls.cleanup_shape
Vva.UnitEffects.FileLink.Controls.wrong_mapping
Vva.UnitEffects.FileLink.Controls.changed_input
EOF
[ "$(wc -l <audit.names)" -eq 15 ] || refuse 'expected 15 named results'
sh "$here/check-axioms.sh" "$out/audit.imports" "$out/audit.names" "$out/audit"
cat audit.log

# Require the precise false-proposition diagnostic for the stale candidate.
cat >Wrong.lean <<'EOF'
import FileLinkControls
set_option maxRecDepth 4096
example : Vva.UnitEffects.FileLink.Controls.wrongBody = true := by decide +kernel
EOF
status=0
"$LEAN" -j1 -DwarningAsError=true Wrong.lean >wrong.log 2>&1 || status=$?
if [ "$status" -ne 1 ] ||
    ! grep -Fq "error: tactic 'decide' proved that the proposition" wrong.log ||
    ! grep -Fq 'wrongBody = true' wrong.log ||
    ! grep -Fxq 'is false' wrong.log; then
    cat wrong.log >&2
    refuse 'expected the original measurement to reject the other provider'
fi
for module do
    if [ "$module" != FileLinkInput ]; then cmp "src/$module.lean" "$here/$module.lean"; fi
done
echo 'File split passed, wrong same-row provider refused'
