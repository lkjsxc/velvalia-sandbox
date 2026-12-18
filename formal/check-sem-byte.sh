#!/bin/sh
# SemByte proof suite: Velvalia Rank 3 semantic-to-byte refinement.
#
#   LEAN=/absolute/path/to/lean-4.19.0/bin/lean sh formal/check-sem-byte.sh
#
# Optional: VELVALIA_COMPILER=target/velvalia additionally rebuilds the
# hand-authored fixture source and requires the checked-in IR and captures to
# be byte-identical (freshness only; the proofs never call the compiler).
#
# Phases: the closed proof-source policy over the pinned closure (Lean's own
# header and command parser: exact imports, allowlisted commands, no proof,
# kernel or elaboration escapes), the reviewed fixture census and identities,
# quotation, an isolated warning-as-error build of every module, the kernel
# sweep of every built declaration, the 32-name audit through the shared
# runner, exact interface identity with the shadow-name control, and the shared
# auditor and policy regressions.
set -u

here=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$here")
out=$root/target/sem-byte
deps=$out/deps
gen=$out/gen
fixtures=$here/sem-byte/fixtures
inventory=$here/sem-byte/inventory.txt

refuse() {
    printf 'sem-byte: %s\n' "$1" >&2
    exit 1
}
step() { printf 'sem-byte: %s\n' "$1"; }

[ -n "${LEAN:-}" ] || refuse "set LEAN to a Lean 4.19.0 executable"
version=$("$LEAN" --version 2>&1) || refuse "cannot run $LEAN"
case $version in
    *"version 4.19.0"*) ;;
    *) refuse "expected Lean 4.19.0, got: $version" ;;
esac

# The one pinned proof-source closure, in build order. Generated modules are
# marked with a leading '+'. Every module may import only earlier modules.
closure='Scalar Native Input Bundle Calls CallInput CallRules PointFacts PointFrames
TransferTable BoundsFacts LendingFacts Lending PointRead IRStepDecode IRStep
IRStepConcrete IRStepConcreteRun LowerArith LowerMachine LowerDecode
LowerParamStorage LowerParamIR ProofEvidence SemByteStorage SemByteMachine
SemByteDecode SemByteIR SemByteSchedule SemByteValidate SemByteBindings
SemByteConcrete SemBytePlanner +SemByteRows +SemByteFixtureData SemByteControls
SemByteInterface'

rm -rf "$out"
mkdir -p "$deps" "$gen" || refuse "cannot create $out"

source_of() {
    case $1 in
        +*) printf '%s/%s.lean' "$gen" "${1#+}" ;;
        *) printf '%s/%s.lean' "$here" "$1" ;;
    esac
}

# Every checked-in SemByte module must be in the closure.
for file in "$here"/SemByte*.lean; do
    module=$(basename "$file" .lean)
    case " $(echo $closure) " in
        *" $module "*) ;;
        *) refuse "module $module is outside the pinned closure" ;;
    esac
done

# ---------------------------------------------------------------------------
# Closed proof-source policy (formal/ProofSourcePolicy.lean). Each manifest line
# is a file followed by the exact modules it may import: Scalar only Init, and
# every other module only earlier modules of the closure.
policy() { # policy MANIFEST
    "$LEAN" --run "$here/ProofSourcePolicy.lean" "$1"
}

step "proof-source policy over the checked-in closure"
seen=''
: > "$out/policy.manifest"
for module in $closure; do
    name=${module#+}
    case $module in
        +*) ;;
        *)
            file=$(source_of "$module")
            [ -f "$file" ] || refuse "missing closure module $file"
            if [ "$name" = Scalar ]; then allowed=Init; else allowed=$seen; fi
            echo "$file" $allowed >> "$out/policy.manifest"
            ;;
    esac
    seen="$seen $name"
done
policy "$out/policy.manifest" || refuse "proof-source policy refused the closure"

# ---------------------------------------------------------------------------
step "fixture census and identities"
census=$here/sem-byte/census.txt
quote_captures() { # quote_captures CENSUS CAPTURES -> generated module on stdout
    awk -f "$fixtures/quote-captures.awk" "$gen/irsha" "$gen/pdir" "$1" "$2"
}
sha256sum "$fixtures/sem-byte.vvair" | cut -c1-64 > "$gen/irsha" || refuse "cannot hash IR"
printf '%s\n' "$fixtures" > "$gen/pdir"
quote_captures "$census" "$fixtures/captures.txt" > /dev/null || refuse "fixture census failed"
# Census regressions: every mutation must refuse, for its own reason.
expect_census_refusal() { # LABEL REASON CENSUS CAPTURES
    if quote_captures "$3" "$4" > /dev/null 2> "$out/census.err"; then
        refuse "census accepted $1"
    fi
    grep -q "$2" "$out/census.err" || { cat "$out/census.err" >&2; refuse "census refused $1 for the wrong reason"; }
}
c=$out/census-tests
mkdir -p "$c"
awk '$1 == "capture" { skip = ($2 == "pressure_sum") } !skip { print }' "$fixtures/captures.txt" > "$c/missing.txt"
expect_census_refusal "a missing pressure_sum capture" "label pressure_sum has no capture" "$census" "$c/missing.txt"
# pick_a's valid capture relabeled pressure (its own ordinal, then the pressure ordinal).
awk '$1 == "capture" { skip = ($2 == "pressure") } !skip { print }' "$fixtures/captures.txt" > "$c/base.txt"
awk '$1 == "capture" && $2 == "pick_a" { print "capture pressure", $3, $4, $5, $6, $7, $8, $9, $10, $11; getline; print; next }' \
    "$fixtures/captures.txt" > "$c/pick_as_pressure.txt"
cat "$c/base.txt" "$c/pick_as_pressure.txt" > "$c/substituted.txt"
expect_census_refusal "pick_a's capture substituted for pressure" "selects function 2, census ordinal is 6" "$census" "$c/substituted.txt"
awk '{ if ($1 == "capture") $3 = 6; print }' "$c/pick_as_pressure.txt" > "$c/pick_as_pressure6.txt"
cat "$c/base.txt" "$c/pick_as_pressure6.txt" > "$c/relabeled.txt"
expect_census_refusal "pick_a's bytes relabeled to the pressure ordinal" "identical function bytes" "$census" "$c/relabeled.txt"
sed 's/^pressure 6 /pressure 2 /' "$census" > "$c/dup-ordinal.txt"
expect_census_refusal "two labels selecting one function" "selected by both pick_a and pressure" "$c/dup-ordinal.txt" "$fixtures/captures.txt"
grep -v '^pick_b ' "$census" > "$c/short-census.txt"
expect_census_refusal "a capture outside the census" "pick_b is not in the census" "$c/short-census.txt" "$fixtures/captures.txt"
{ cat "$census"; echo 'extra 11 0 none'; } > "$c/long-census.txt"
expect_census_refusal "a census label without a capture" "label extra has no capture" "$c/long-census.txt" "$fixtures/captures.txt"

awk '$1 == "capture" { name = $2; sha = $11; next }
     $1 == "bytes" { print name, sha, $2 }' "$fixtures/captures.txt" |
while read -r name sha hex; do
    got=$(printf '%s' "$hex" | xxd -r -p | sha256sum | cut -c1-64)
    [ "$got" = "$sha" ] || { echo "function byte identity mismatch for $name" >&2; exit 1; }
done || refuse "function byte identities do not match captures"

if [ -n "${VELVALIA_COMPILER:-}" ]; then
    step "fixture freshness against $VELVALIA_COMPILER"
    fresh=$out/fresh
    mkdir -p "$fresh"
    cp "$fixtures/sem-byte.vva" "$fresh/sb.vva"
    "$VELVALIA_COMPILER" ir "$fresh/sb.vva" --no-store -o "$fresh/sb.vvair" || refuse "fixture IR build failed"
    sed 's|^source "[^"]*sb.vva"$|source "target/sb/sb.vva"|' "$fresh/sb.vvair" | cmp -s - "$fixtures/sem-byte.vvair" ||
        refuse "checked-in IR differs from a fresh build"
    : > "$fresh/captures.txt"
    for spec in $(awk '!/^#/ && NF { print $1 ":" $2 ":" $4 }' "$census"); do
        name=${spec%%:*}; rest=${spec#*:}; id=${rest%%:*}; entry=${rest#*:}
        "$VELVALIA_COMPILER" build "$fresh/sb.vvair" --entry "$entry" --no-opt --no-store -o "$fresh/$entry.elf" ||
            refuse "fixture build failed for $entry"
        node "$fixtures/locate-local.mjs" "$name" "$id" "$fresh/$entry.elf" >> "$fresh/captures.txt" ||
            refuse "local locator failed for $entry"
    done
    # The whole-ELF digest (field 10) embeds the build's source path, so it is
    # masked; function bytes, offsets, addresses and function digests must match.
    mask() { awk '$1 == "capture" { $10 = "-" } { print }'; }
    grep -v '^#' "$fixtures/captures.txt" | mask > "$fresh/expected.txt"
    mask < "$fresh/captures.txt" | cmp -s "$fresh/expected.txt" - || refuse "checked-in captures differ from a fresh build"
fi

step "quoting fixtures"
"$LEAN" --run "$here/QuoteIR.lean" "$fixtures/sem-byte.vvair" "$gen/SemByteRows.lean" Init SemByteRows ||
    refuse "IR quotation failed"
quote_captures "$census" "$fixtures/captures.txt" > "$gen/SemByteFixtureData.lean" ||
    refuse "capture quotation failed"
{
    echo "$gen/SemByteRows.lean" Init
    echo "$gen/SemByteFixtureData.lean" SemByteBindings SemByteRows
} > "$out/policy-gen.manifest"
policy "$out/policy-gen.manifest" || refuse "proof-source policy refused a generated module"

# ---------------------------------------------------------------------------
step "building the pinned closure (warningAsError)"
export LEAN_PATH=$deps
for module in $closure; do
    name=${module#+}
    file=$(source_of "$module")
    "$LEAN" -DwarningAsError=true -o "$deps/$name.olean" "$file" > "$out/build-$name.log" 2>&1 ||
        { tail -n 30 "$out/build-$name.log" >&2; refuse "build failed: $name"; }
    case $module in
        SemByte*|ProofEvidence|+*)
            # Proof modules of this suite must build silently.
            if [ -s "$out/build-$name.log" ]; then
                cat "$out/build-$name.log" >&2
                refuse "unexpected output while building $name"
            fi ;;
        *)
            # Pre-existing dependencies may print their own axiom reports;
            # any diagnostic still refuses (warnings are already errors).
            if grep -qE '(^|: )(error|warning)' "$out/build-$name.log"; then
                cat "$out/build-$name.log" >&2
                refuse "diagnostics while building $name"
            fi ;;
    esac
done

step "kernel sweep of every built declaration"
# Every declaration of every closure module, audited by name or not: no axiom,
# unsafe or partial declaration; SemByte proof modules (strict) depend only on
# propext and Quot.sound, the pre-existing dependencies may add Classical.choice.
strict=''; classical=''
for module in $closure; do
    name=${module#+}
    case $module in
        SemByte*|ProofEvidence|+*) strict="$strict $name" ;;
        *) classical="$classical $name" ;;
    esac
done
"$LEAN" --run "$here/ProofSourcePolicy.lean" kernel $strict classical $classical || refuse "kernel sweep failed"

step "32-name axiom audit"
printf 'SemByteControls\nSemByteInterface\n' > "$out/audit.imports"
sh "$here/check-axioms.sh" "$out/audit.imports" "$inventory" "$out/audit" || refuse "axiom audit failed"

step "interface identity and shadow-name controls"
# The interface's exact references are the literal inventory, each once.
grep -oE '@_root_\.[A-Za-z_][A-Za-z0-9_.]*' "$here/SemByteInterface.lean" | sed 's/^@_root_\.//' | sort > "$out/interface.names"
sort "$inventory" | cmp -s - "$out/interface.names" || {
    sort "$inventory" | diff - "$out/interface.names" >&2
    refuse "interface references differ from the audited inventory"
}
# Shadow control: Vva.Shadow plays the audited namespace with a weakened
# selected_refinement, and a correctly typed nearer declaration sits at the
# interface path. The unqualified form of the review accepts the weak constant;
# the actual interface text (exact root reference) refuses it.
block=$out/selected-block.lean
awk '/^example/ { buf = "" }
     { buf = buf $0 "\n" }
     /^  @_root_\.Vva\.SemByte\.selected_refinement$/ { printf "%s", buf; found = 1; exit }
     END { if (!found) exit 1 }' "$here/SemByteInterface.lean" > "$block" ||
    refuse "cannot extract the selected_refinement ascription"
[ "$(grep -c '^example' "$block")" -eq 1 ] || refuse "extracted ascription is not a single example"
shadow() { # shadow FILE REFERENCE
    {
        printf 'import SemByteControls\n'
        printf 'set_option pp.fullNames true\n'
        printf 'theorem Vva.Shadow.selected_refinement : True := trivial\n'
        printf 'namespace Vva.SemByte.Interface\n'
        printf 'open Vva.Shadow\n'
        sed 's/^example :/theorem selected_refinement :/' "$block"
        sed "s/^  @_root_\\.Vva\\.SemByte\\.selected_refinement\$/  $2/" "$block"
        printf 'end Vva.SemByte.Interface\n'
    } > "$1"
}
shadow "$out/ShadowOpen.lean" '@selected_refinement'
"$LEAN" "$out/ShadowOpen.lean" > "$out/ShadowOpen.log" 2>&1 ||
    { cat "$out/ShadowOpen.log" >&2; refuse "shadow control: the unqualified form did not take the nearer declaration"; }
shadow "$out/ShadowExact.lean" '@_root_.Vva.Shadow.selected_refinement'
if "$LEAN" "$out/ShadowExact.lean" > "$out/ShadowExact.log" 2>&1; then
    refuse "shadow control: a nearer declaration stood in for the weakened audited constant"
fi
# The one error is the type mismatch of the exact weakened constant (`True`).
[ "$(grep -c ': error:' "$out/ShadowExact.log")" -eq 1 ] && grep -q ': error: type mismatch$' "$out/ShadowExact.log" &&
    grep -qx '  Vva.Shadow.selected_refinement' "$out/ShadowExact.log" && grep -qx '  True : Prop' "$out/ShadowExact.log" ||
    { cat "$out/ShadowExact.log" >&2; refuse "shadow control failed for the wrong reason"; }

step "shared auditor regressions"
sh "$here/check-axiom-audit-regressions.sh" || refuse "auditor regressions failed"

step "ok: 32 audited results; controls and audit regressions passed"
