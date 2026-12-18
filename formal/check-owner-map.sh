#!/bin/sh
# LEAN=/absolute/path/to/lean-4.19.0/bin/lean sh formal/check-owner-map.sh
set -eu
umask 077
unset LEAN_PATH LEAN_SRC_PATH LEAN_SYSROOT
export LEAN

refuse() {
    printf 'Owner map: %s\n' "$1" >&2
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
out=$(mktemp -d /tmp/velvalia-owner-map.XXXXXXXX)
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
ac8d67546130ee49467db0bb4076924385017e44b82ac9373d46fe957ec96f99  harness/drop_contract.vvair
PIN

# Keep every original check. Record the Owner split after the whole-program
# cleanup control, reusing the unit recorder from the File measurement.
sed -e '/^    cleanup_contracts();$/a\
    capture_owner(\&mut out);' original >harness/main.vva
grep -Fxq '    capture_owner(&mut out);' harness/main.vva || refuse 'the harness entry changed'
sed -e '/^fn capture_split(/,$d' "$here/file-link/capture.vva" >>harness/main.vva
cat "$here/owner-map/capture.vva" >>harness/main.vva
set -- main.vva --source-dir "$out/harness" --library-dir "$root/library" --grant out --no-store
./velvalia build "$@" -o measure
./measure >capture
./velvalia run "$@" --engine interpreter >interpreted
cmp capture interpreted
sha256sum capture
# Exact production results in order, before any proof reads the capture.
grep -E '^(candidate|refused|admitted|control)' capture >results
cmp results - <<'EOF' || refuse 'unexpected production results'
candidate
refused E_UNIT 0/1:1 imported destructor was omitted, replaced or newly introduced
candidate omitted
refused E_UNIT 0/1:1 imported destructor was omitted, replaced or newly introduced
candidate untranslated
refused E_UNIT 0/1:1 import omits a referenced type or function
candidate added
refused E_UNIT 0/1:1 imported destructor was omitted, replaced or newly introduced
candidate conflicting
refused E_UNIT 0/1:1 imported type has conflicting destructor claims
candidate diamond
admitted
candidate plain-first
refused E_UNIT 0/1:1 imported type has conflicting destructor claims
control absent rows 3 empty 3
control bare admitted
candidate diamond-app-first
admitted
candidate unused-provider
admitted
candidate unused-provider-omitted
refused E_UNIT 0/1:1 imported destructor was omitted, replaced or newly introduced
candidate unused-plain-added
refused E_UNIT 0/1:1 imported destructor was omitted, replaced or newly introduced
candidate unused-plain
admitted
candidate missing-child
refused E_UNIT 0/1:1 import omits a referenced type or function
EOF
"$LEAN" -j1 -DwarningAsError=true --run "$here/QuoteIR.lean" capture src/OwnerMapInput.lean \
    Init Vva.UnitEffects.OwnerMap.Capture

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
OwnerMap Bundle
OwnerMapInput Init
OwnerMapFixture UnitEffects OwnerMap OwnerMapInput
OwnerMapLink UnitEffectLink TypedDropRefinement OwnerMapFixture
EOF
policy=$here/ProofSourcePolicy.lean
set --
while read -r module imports; do
    if [ "$module" != OwnerMapInput ]; then cp "$here/$module.lean" src/; fi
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
Vva.UnitEffects.OwnerMap.Preserved.registered
Vva.UnitEffects.OwnerMap.Preserved.absent
Vva.UnitEffects.OwnerMap.verdict_none
Vva.UnitEffects.OwnerMap.preserved_iff
Vva.UnitEffects.OwnerMap.Fixture.measured
Vva.UnitEffects.OwnerMap.Fixture.decoded
Vva.UnitEffects.OwnerMap.Fixture.operands
Vva.UnitEffects.OwnerMap.Fixture.projections
Vva.UnitEffects.OwnerMap.Fixture.required_target
Vva.UnitEffects.OwnerMap.Fixture.single_target
Vva.UnitEffects.OwnerMap.Fixture.no_new_target
Vva.UnitEffects.OwnerMap.Fixture.only_registration
Vva.UnitEffects.OwnerMap.Fixture.pair
Vva.UnitEffects.OwnerMap.Fixture.refusals_read
Vva.UnitEffects.OwnerMap.Fixture.refused
Vva.UnitEffects.OwnerMap.Fixture.wellformed
Vva.UnitEffects.OwnerMap.Fixture.imports_alone
Vva.UnitEffects.OwnerMap.Fixture.twins
Vva.UnitEffects.OwnerMap.Fixture.only_verdict
Vva.UnitEffects.OwnerMap.Fixture.admission_read
Vva.UnitEffects.OwnerMap.Fixture.agreed
Vva.UnitEffects.OwnerMap.Fixture.app_first_read
Vva.UnitEffects.OwnerMap.Fixture.app_first_agreed
Vva.UnitEffects.OwnerMap.Fixture.unused_read
Vva.UnitEffects.OwnerMap.Fixture.unused_agreed
Vva.UnitEffects.OwnerMap.Fixture.translation_sites
Vva.UnitEffects.OwnerMap.Link.selections
Vva.UnitEffects.OwnerMap.Link.results
Vva.UnitEffects.OwnerMap.Link.same_row
Vva.UnitEffects.OwnerMap.Link.open_charge
Vva.UnitEffects.OwnerMap.Link.accepted
Vva.UnitEffects.OwnerMap.Link.closed_trace
Vva.UnitEffects.OwnerMap.Link.linked
Vva.UnitEffects.OwnerMap.Link.ties
Vva.UnitEffects.OwnerMap.Link.tied
EOF
[ "$(wc -l <audit.names)" -eq 36 ] || refuse 'expected 36 named results'
sh "$here/check-axioms.sh" "$out/audit.imports" "$out/audit.names" "$out/audit"
cat audit.log

# Require the precise false-proposition diagnostic for each false admission.
wrong() {
    cat >Wrong.lean <<EOF
import OwnerMapFixture
set_option maxRecDepth 8192
open Vva.UnitEffects.OwnerMap Fixture
example : $1 := by decide +kernel
EOF
    status=0
    "$LEAN" -j1 -DwarningAsError=true Wrong.lean >wrong.log 2>&1 || status=$?
    if [ "$status" -ne 1 ] ||
        ! grep -Fq "error: tactic 'decide' proved that the proposition" wrong.log ||
        ! grep -Fxq "  $1" wrong.log ||
        ! grep -Fxq 'is false' wrong.log; then
        cat wrong.log >&2
        refuse "expected the model to reject $2"
    fi
}
wrong 'decoyAccepted = true' 'the local stand-in destructor'
wrong 'verdict [(exposed, imports), (bare, selective)] (client 1) = none' 'two conflicting imports'
for module do
    if [ "$module" != OwnerMapInput ]; then cmp "src/$module.lean" "$here/$module.lean"; fi
done
echo 'Owner map passed, 5 admissions and 9 refusals including unused Owner twins and a missing reference child'
