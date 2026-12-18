#!/bin/sh
# LEAN=/absolute/path/to/lean-4.19.0/bin/lean sh formal/check-effect-composition.sh
# Trust the selected Lean parser, kernel and bundled Init. No Lake workspace,
# prebuilt project modules, production compiler or shared target directory.
set -eu
umask 077
unset LEAN_PATH LEAN_SRC_PATH LEAN_SYSROOT
export LEAN

refuse() {
    printf 'effect composition: %s\n' "$1" >&2
    exit 1
}

case ${LEAN:-} in
    /*) ;;
    *) refuse 'set LEAN to the absolute path of Lean 4.19.0' ;;
esac
[ "$("$LEAN" --short-version)" = 4.19.0 ] || refuse 'expected Lean 4.19.0'
"$LEAN" --version
here=$(CDPATH= cd "$(dirname "$0")" && pwd -P)
out=$(mktemp -d /tmp/velvalia-effects.XXXXXXXX)
trap 'rm -rf "$out"' 0
trap 'exit 1' HUP INT TERM
cd "$out"
mkdir src deps
policy=$here/ProofSourcePolicy.lean

# Each line specifies one module and its explicit direct imports in order.
cat >modules <<'EOF'
UnitEffects Init
UnitEffectsCheck UnitEffects
UnitEffectLink UnitEffects UnitEffectsCheck
UnitEffectsControls UnitEffects UnitEffectsCheck UnitEffectLink
EOF
set -- "$here"/UnitEffects*.lean "$here"/UnitEffectLink*.lean
[ "$#" -eq 4 ] || refuse 'unexpected effect proof source inventory'
set --
while read -r module imports; do
    cp "$here/$module.lean" src/
    printf '%s %s\n' "$out/src/$module.lean" "$imports" >>policy.manifest
    set -- "$@" "$module"
done <modules
[ "$#" -eq 4 ] || refuse 'expected four modules'
"$LEAN" -j1 -DwarningAsError=true --run "$policy" "$out/policy.manifest"

# Lean adds an implicit Init even to a file that explicitly imports it.
# Check the exact dependencies as resolved, including their locations.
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
    if ! "$LEAN" -j1 --root=src -DwarningAsError=true -o "deps/$module.olean" \
        "src/$module.lean" >"$module.log" 2>&1 || [ -s "$module.log" ]; then
        cat "$module.log" >&2
        refuse "failed to build $module cleanly"
    fi
done <modules
"$LEAN" -j1 -DwarningAsError=true --run "$policy" kernel "$@"

printf '%s\n' "$@" >audit.imports
cat >audit.names <<'EOF'
Vva.UnitEffects.check_effects_sound
Vva.UnitEffects.walk_effects_bounded
Vva.UnitEffects.declared_ceiling_preserved
Vva.UnitEffects.exact_import_substitution
Vva.UnitEffects.linked_effect_closure
Vva.UnitEffects.disjoint_union_closed
Vva.UnitEffects.linked_trace_bounded
Vva.UnitEffects.Controls.empty_graph
Vva.UnitEffects.Controls.pure_leaf
Vva.UnitEffects.Controls.host_leaf
Vva.UnitEffects.Controls.declared_promise
Vva.UnitEffects.Controls.direct_metadata
Vva.UnitEffects.Controls.custom_destructor
Vva.UnitEffects.Controls.structural_cleanup
Vva.UnitEffects.Controls.child_cleanup
Vva.UnitEffects.Controls.drop_if_dormant
Vva.UnitEffects.Controls.close_vocabulary
Vva.UnitEffects.Controls.indirect_promise
Vva.UnitEffects.Controls.indirect_target
Vva.UnitEffects.Controls.dyn_slot_target
Vva.UnitEffects.Controls.owning_dyn_cleanup
Vva.UnitEffects.Controls.owning_dyn_target
Vva.UnitEffects.Controls.hidden_nonhost
Vva.UnitEffects.Controls.recursive_closed
Vva.UnitEffects.Controls.cyclic_ceiling
Vva.UnitEffects.Controls.bad_vocabulary
Vva.UnitEffects.Controls.bad_reference
Vva.UnitEffects.Controls.exact_substitution
Vva.UnitEffects.Controls.stale_import
Vva.UnitEffects.Controls.reexport_opaque
Vva.UnitEffects.Controls.dependency_selection
EOF
[ "$(wc -l <audit.names)" -eq 31 ] || refuse 'expected 31 named results'
sh "$here/check-axioms.sh" "$out/audit.imports" "$out/audit.names" "$out/audit"
cat audit.log

# Flip the expectation on the same stale non-host contract as the closed
# control. Missing imports, timeouts or other Lean failures cannot pass.
mkdir negative
cat >negative/Wrong.lean <<'EOF'
import UnitEffectsControls
example : Vva.UnitEffects.Controls.staleNonhostAccepted = true := by decide +kernel
EOF
status=0
"$LEAN" -j1 -DwarningAsError=true negative/Wrong.lean >wrong.log 2>&1 || status=$?
if [ "$status" -ne 1 ] ||
    ! grep -Fq "error: tactic 'decide' proved that the proposition" wrong.log ||
    ! grep -Fq 'staleNonhostAccepted = true' wrong.log ||
    ! grep -Fxq 'is false' wrong.log; then
    cat wrong.log >&2
    refuse 'expected kernel reduction to reject the wrong stale-import expectation'
fi
echo 'wrong stale-import expectation refused by kernel reduction'

# Bypass the source gate only for a separate negative build. Sweep just the
# apparently clean consumer so the refusal has to follow a transitive axiom.
cat >negative/Layer.lean <<'EOF'
import Init
axiom Layer.bad : True
theorem Layer.certificate : True := Layer.bad
EOF
cat >negative/Probe.lean <<'EOF'
import Layer
theorem Probe.result : True := Layer.certificate
EOF
export LEAN_PATH="$out/negative"
for module in Layer Probe; do
    "$LEAN" -j1 --root=negative -DwarningAsError=true -o "negative/$module.olean" \
        "negative/$module.lean"
done
status=0
"$LEAN" -j1 -DwarningAsError=true --run "$policy" kernel Probe >probe.log 2>&1 || status=$?
if [ "$status" -ne 1 ] || ! grep -Fxq 'kernel sweep: Probe: Probe.result depends on Layer.bad' probe.log; then
    cat probe.log >&2
    refuse 'expected strict sweep to reject the transitive axiom'
fi
echo 'transitive axiom refused by strict sweep'
unset LEAN_PATH

# The shared suite recreates target/axiom-audit relative to its own path.
# Run it unchanged in a private tree with the same parser and fixtures.
mkdir -p regress/formal/sem-byte
for file in check-axioms.sh check-axiom-records.awk check-axiom-audit-regressions.sh \
    ProofSourcePolicy.lean sem-byte/inventory.txt; do
    cp "$here/$file" "regress/formal/$file"
done
(cd regress && sh formal/check-axiom-audit-regressions.sh)
for module do
    cmp "src/$module.lean" "$here/$module.lean" || refuse "source changed during check: $module"
done
echo 'effect composition passed (7 theorems, 24 controls)'
