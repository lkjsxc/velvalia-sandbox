#!/bin/sh
# Check the pinned artifacts, re-emissions and drop controls.
# LEAN=/absolute/path/to/lean-4.19.0/bin/lean sh formal/check-direct-call-refinement.sh
set -eu
umask 077
unset LEAN_PATH LEAN_SRC_PATH LEAN_SYSROOT
case ${LEAN:-} in
    /*) ;;
    *) echo 'set LEAN to the absolute path of Lean 4.19.0' >&2; exit 1 ;;
esac
[ "$("$LEAN" --short-version)" = 4.19.0 ] || { echo 'expected Lean 4.19.0' >&2; exit 1; }
"$LEAN" --version
here=$(CDPATH= cd "$(dirname "$0")" && pwd -P)
out=$(mktemp -d /tmp/velvalia-direct.XXXXXXXX)
trap 'rm -rf "$out"' EXIT
trap 'exit 1' HUP INT TERM
cd "$out"
mkdir src deps
cp "$here/../tests/fixtures/authority_ceiling/direct.vvair" .
cp "$here/fixtures/direct-inferred.vvair" "$here/fixtures/direct-inferred-if.vvair" .
cp "$here/fixtures/spare-if.vvair" "$here/fixtures/spare-off.vvair" "$here/fixtures/spare-off-empty.vvair" .
cp "$here/fixtures/field-drop.vvair" "$here/fixtures/optional-ceilings.vvair" .
cp "$here/fixtures/two-level.vvair" "$here/fixtures/grid-same.vvair" "$here/fixtures/grid-mixed.vvair" .
packet_file=language__check__tests__payload_moves_and_field_writes_preserve_the_enclosing_enum_tag_0002.vvair
cp "$here/../tests/semantics/ir/$packet_file" packet.vvair
cp "$here/fixtures/packet-twin.vvair" .
cp "$here/fixtures/array-first.vvair" "$here/fixtures/array-second.vvair" "$here/fixtures/array-empty.vvair" .
cp "$here/fixtures/array-first-if.vvair" .
gzip -dc "$here/../seed/velvalia.gz" >velvalia
chmod 700 velvalia
sha256sum -c <<'PIN'
4d83237f3b1ebfe6ee6e8814d427609607aa90c3d4c8d1f1fcba2e9b60abcdd1  velvalia
f2631fcde17b7b6255b55c72ffee9ad4ede306337311f4d5dd59dd946994c838  direct.vvair
eb11257a760047b1e1412d217c4c05b3b33029ee1af3e575b63ac03f6f90b417  direct-inferred.vvair
91ab2a337d84cfc979f42e3c7e83ff2aaef88c15d3d6c9ad2f320b246246ad83  direct-inferred-if.vvair
9fc642fcbb4a543f8ac2bf32df1e391390113c49116c369cb51b12486e1b7b98  spare-if.vvair
a955ea726b8ca0d21098c1ebc482e9ebfc459611fce912e99ede44dbc264fa72  spare-off.vvair
6298a4552116def98ce41af20f1b29bc6ac5c2e602b62cde6a701ff08adf2da0  spare-off-empty.vvair
0855b02dee581d36648cfd52d23f0d59e84039f59f98aa4574a206f8dafc3d15  field-drop.vvair
a44c131efde7b4aba2c7e67d67f2a35fd23d05c032e00e7f51428bb2886a9d30  optional-ceilings.vvair
c93b9a40243387838c8797d50f8a098365181bbd63aee61e79c97737a3b02971  two-level.vvair
f50e5939e831e0c5cf8f0c0c0b3d6f88d53070eb17c17c132f9cc5ff6e11acd9  grid-same.vvair
22a77355d12bc74f98f26bf0651f4b16475e77368b98f66a55e9c1d0ce8c0a0e  grid-mixed.vvair
618ab4103f731afccb225c836a7d714245b0aab6f9b22274245c719eee562605  packet.vvair
9de4c218d2c13d318317bc16890b85a29a244d8aece500d14ae0c9eb130fb058  packet-twin.vvair
5a3b44d31bfd897f8a9eb918b8ffce7946094e668eaec92df3c164b7d2ee215d  array-first.vvair
b4de5245987cecf1025864dd4be635c01cc171351854dd9892e9a5731944668d  array-second.vvair
33ef85a9927178b7bc81b9345b83eba8b169ee01e7381e13eaeb02da15adc186  array-empty.vvair
de5ad557e3cf87974494d36595b4b535ec0bd90f53181665447bb921bd665af0  array-first-if.vvair
PIN
direct_roundtrip() {
    ./velvalia ir "$1.vvair" --no-store -o "$2.vvair"
    sed -e 's/ file_close$/ "file_close"/' -e 's/^@\([0-9]*\) /@\1:1 /' "$1.vvair" >canonical
    cmp canonical "$2.vvair"
}
direct_roundtrip direct reemitted
direct_roundtrip direct-inferred inferred-roundtrip
direct_roundtrip direct-inferred-if inferred-if-roundtrip
for name in spare-if spare-off spare-off-empty; do
    direct_roundtrip "$name" "$name-roundtrip"
done
for name in field-drop two-level grid-same grid-mixed \
    array-first array-second array-empty array-first-if; do
    ./velvalia ir "$name.vvair" --no-store -o "$name-roundtrip.vvair"
    cmp "$name.vvair" "$name-roundtrip.vvair"
done
# The measured packet inputs have comments and no source record. Re-emission
# fills in the filename and physical line numbers. Keep the originals pinned.
packet_roundtrip() {
    name=$1
    ./velvalia ir "$name.vvair" --no-store -o "$name-roundtrip.vvair"
    awk -v file="$name.vvair" '
        NR == 2 { print "source \"" file "\""; next }
        /^@1:1 / { sub(/^@1:1 /, "@" NR ":1 ") }
        { print }
    ' "$name.vvair" >canonical
    cmp canonical "$name-roundtrip.vvair"
}
packet_roundtrip packet
packet_roundtrip packet-twin
./velvalia ir optional-ceilings.vvair --no-store -o optional-roundtrip.vvair
sed 's/"file_read" file_close file_read$/"file_close" "file_read"/' optional-ceilings.vvair >sorted
cmp sorted optional-roundtrip.vvair
sha256sum -c <<'PIN'
f23863ce4b650bad3fc5410c90ccd662bcbce64a8f8c9da267eb4714889ea7a9  reemitted.vvair
abcf60f44cdb274585923a5e5af9d73b173d02038e3162e287b257601c279b03  inferred-roundtrip.vvair
d25b3c904ce224b7b3695e801d9ddc146fca0763598b38d6e984fa2e03d39942  inferred-if-roundtrip.vvair
dcda79b7f5fa14a465a09051cccac6c4068249e4f895da05b81c0041dc186f79  spare-if-roundtrip.vvair
2f209b8037837724f017ec37ef1f461378f02eff0858ddc45242600fcc8288fe  spare-off-roundtrip.vvair
6c485c4a2288b0a2695424633c07a4d1d3f4285587f09bd8816bba1d9b095928  spare-off-empty-roundtrip.vvair
PIN

# The only changes are the local types of the caller and callee parameters.
# Keep the scalar comparison outside Pinned.checkedText's accepted inputs.
sed 's/^local "owned" 7 let$/local "owned" 6 let/' direct.vvair >scalar-drop.vvair
./velvalia ir scalar-drop.vvair --no-store -o scalar-roundtrip.vvair
sed 's/^local "owned" 7 let$/local "owned" 6 let/' reemitted.vvair >scalar-canonical
cmp scalar-canonical scalar-roundtrip.vvair

# Check each file standalone, without a unit provider or export manifest.
# Check, hash and quote the same private copy. The final LF is significant.
# Keep the direct principal across re-emission. Lean holds the expected pins.
quote_artifact() {
    ./velvalia check "$2" --no-store
    digest=$(sha256sum "$2")
    printf 'def %sScope : UnitKey := ⟨"fixture/%s", "sha256:%s"⟩\n' "$1" "$3" "${digest%% *}"
    printf 'def %sText : String := "' "$1"
    [ "$(tail -c 1 "$2" | wc -l)" -eq 1 ]
    LC_ALL=C awk '
        /[^ -~]|[\\]/ {exit 1}
        { gsub(/"/, "\\\""); printf "%s\\n", $0 }
        END {print "\""}
    ' "$2"
    printf '%s\n' "$digest" | sha256sum --status -c
}
{
    echo 'import UnitEffects'
    echo 'namespace Vva.UnitEffects.Coverage'
    quote_artifact direct direct.vvair direct.vvair
    quote_artifact inferred direct-inferred.vvair direct.vvair
    quote_artifact inferredIf direct-inferred-if.vvair direct.vvair
    quote_artifact spareIf spare-if.vvair direct.vvair
    quote_artifact spareOff spare-off.vvair direct.vvair
    quote_artifact spareOffEmpty spare-off-empty.vvair direct.vvair
    quote_artifact field field-drop.vvair field-drop.vvair
    quote_artifact twoLevel two-level.vvair two-level.vvair
    quote_artifact grid grid-same.vvair grid-same.vvair
    quote_artifact mixed grid-mixed.vvair grid-mixed.vvair
    quote_artifact packet packet.vvair "$packet_file"
    quote_artifact twin packet-twin.vvair packet-twin.vvair
    quote_artifact arrayFirst array-first.vvair array-first.vvair
    quote_artifact arraySecond array-second.vvair array-second.vvair
    quote_artifact arrayEmpty array-empty.vvair array-empty.vvair
    quote_artifact arrayFirstIf array-first-if.vvair array-first.vvair
    quote_artifact optional optional-ceilings.vvair optional-ceilings.vvair
    quote_artifact reemitted reemitted.vvair direct.vvair
    quote_artifact scalarControl scalar-drop.vvair direct.vvair
    echo 'end Vva.UnitEffects.Coverage'
} >src/CoverageInput.lean

cat >manifest <<'MODULES'
src/Scalar.lean Init
src/Native.lean Scalar
src/Input.lean Native
src/Bundle.lean Input
src/UnitEffects.lean Init
src/UnitEffectsCheck.lean UnitEffects
src/DirectCallRefinement.lean UnitEffects UnitEffectsCheck
src/TypedDropRefinement.lean UnitEffects UnitEffectsCheck DirectCallRefinement
src/FieldDropRefinement.lean UnitEffects UnitEffectsCheck TypedDropRefinement
src/CoverageInput.lean UnitEffects
src/InstructionCoverage.lean Bundle UnitEffectsCheck CoverageInput DirectCallRefinement TypedDropRefinement FieldDropRefinement
src/InstructionSites.lean InstructionCoverage
src/CleanupInventory.lean InstructionCoverage
src/PinnedInventory.lean InstructionCoverage
src/ReaderFraming.lean PinnedInventory
src/ScopedDeclarations.lean ReaderFraming InstructionSites CleanupInventory
src/ScopedDrop.lean ScopedDeclarations
src/ScopedDropControls.lean ScopedDrop
src/OrderedDropControls.lean ScopedDrop
src/VariantDropControls.lean ScopedDrop
src/ArrayDropControls.lean ScopedDrop
src/SiteControls.lean ScopedDeclarations
src/CleanupControls.lean ScopedDeclarations
src/ConstructionControls.lean ScopedDeclarations
src/PublicationControls.lean ScopedDeclarations
src/DeclaredCeilings.lean ScopedDeclarations
src/WholeLocalDrop.lean ScopedDrop
src/SpareLocalDrop.lean WholeLocalDrop
MODULES
set -- Scalar Native Input Bundle UnitEffects UnitEffectsCheck DirectCallRefinement \
    TypedDropRefinement FieldDropRefinement CoverageInput InstructionCoverage InstructionSites \
    CleanupInventory PinnedInventory ReaderFraming ScopedDeclarations ScopedDrop \
    ScopedDropControls OrderedDropControls VariantDropControls ArrayDropControls SiteControls \
    CleanupControls ConstructionControls PublicationControls DeclaredCeilings WholeLocalDrop SpareLocalDrop
for module do
    [ "$module" = CoverageInput ] || cp "$here/$module.lean" src/
done
policy=$here/ProofSourcePolicy.lean
"$LEAN" -j1 -DwarningAsError=true --run "$policy" manifest
export LEAN LEAN_PATH="$out/deps"
for module do
    "$LEAN" -j1 --root=src -DwarningAsError=true -o "deps/$module.olean" "src/$module.lean"
done
"$LEAN" -j1 -DwarningAsError=true --run "$policy" kernel "$@"

printf '%s\n' "$@" >imports
cat >names <<'RESULTS'
Vva.UnitEffects.Direct.CallsAt.edge
Vva.UnitEffects.Direct.Exact.preserves_target
Vva.UnitEffects.Direct.Exact.decoded_edge
Vva.UnitEffects.Direct.Fixture.original
Vva.UnitEffects.Direct.Fixture.same_row_swap
Vva.UnitEffects.Direct.Fixture.inventory_controls
Vva.UnitEffects.Direct.Fixture.alias_target
Vva.UnitEffects.TypedDrop.DropsAt.edge
Vva.UnitEffects.TypedDrop.Exact.typed_cleanup
Vva.UnitEffects.TypedDrop.Exact.file_charge
Vva.UnitEffects.TypedDrop.Fixture.original
Vva.UnitEffects.TypedDrop.Fixture.wrong_key
Vva.UnitEffects.TypedDrop.Fixture.wrong_shape
Vva.UnitEffects.TypedDrop.Fixture.place_controls
Vva.UnitEffects.TypedDrop.Fixture.inventory_controls
Vva.UnitEffects.TypedDrop.Fixture.alias_target
Vva.UnitEffects.FieldDrop.Exact.preserves_place
Vva.UnitEffects.FieldDrop.Aggregate.child
Vva.UnitEffects.FieldDrop.Exact.site
Vva.UnitEffects.FieldDrop.Exact.whole
Vva.UnitEffects.FieldDrop.Exact.projected
Vva.UnitEffects.FieldDrop.Fixture.original
Vva.UnitEffects.FieldDrop.Fixture.swapped_index
Vva.UnitEffects.FieldDrop.Fixture.wrong_resource
Vva.UnitEffects.FieldDrop.Fixture.wrong_target
Vva.UnitEffects.FieldDrop.Fixture.child_order
Vva.UnitEffects.FieldDrop.Fixture.child_alias
Vva.UnitEffects.FieldDrop.Fixture.root_identity
Vva.UnitEffects.Coverage.coverage
Vva.UnitEffects.Coverage.Fixture.original
Vva.UnitEffects.Coverage.Fixture.missing_instruction
Vva.UnitEffects.Coverage.Fixture.common_omission
Vva.UnitEffects.Coverage.Fixture.out_of_body_ordinal
Vva.UnitEffects.Coverage.Fixture.order
Vva.UnitEffects.Coverage.Fixture.wrong_scope
Vva.UnitEffects.Coverage.Fixture.graph_refusal
Vva.UnitEffects.Pinned.changed_bytes
Vva.UnitEffects.Pinned.accepted
Vva.UnitEffects.Pinned.call_edge
Vva.UnitEffects.Pinned.Fixture.pins
Vva.UnitEffects.Pinned.Fixture.extraction
Vva.UnitEffects.Pinned.Fixture.original
Vva.UnitEffects.Pinned.Fixture.reemission
Vva.UnitEffects.Pinned.Fixture.common_substitution
Vva.UnitEffects.Pinned.Fixture.wrong_principal
Vva.UnitEffects.Pinned.Fixture.type_changes
Vva.UnitEffects.Pinned.Fixture.inventory_and_sites
Vva.UnitEffects.Pinned.Fixture.same_graph
Vva.UnitEffects.Framing.originals
Vva.UnitEffects.Framing.optional_measured
Vva.UnitEffects.Framing.code_row
Vva.UnitEffects.Framing.accepted
Vva.UnitEffects.Framing.Controls.sections
Vva.UnitEffects.Framing.Controls.refused
Vva.UnitEffects.Framing.Controls.source_edits
Vva.UnitEffects.Sites.correspondence
Vva.UnitEffects.Cleanup.Exact.typeSlot
Vva.UnitEffects.Cleanup.Exact.node
Vva.UnitEffects.Scoped.accepted
Vva.UnitEffects.Scoped.no_construction_rows
Vva.UnitEffects.Scoped.constructions
Vva.UnitEffects.Scoped.witnesses_iff
Vva.UnitEffects.Scoped.publications
Vva.UnitEffects.Scoped.publications_iff
Vva.UnitEffects.Scoped.Exact.declaration
Vva.UnitEffects.Scoped.Exact.function
Vva.UnitEffects.Scoped.Bound.declared
Vva.UnitEffects.Scoped.Bound.trace
Vva.UnitEffects.Scoped.Bound.slots
Vva.UnitEffects.Scoped.Bound.contract
Vva.UnitEffects.Scoped.measured
Vva.UnitEffects.Scoped.cleanups
Vva.UnitEffects.Scoped.ceiling
Vva.UnitEffects.Scoped.actions
Vva.UnitEffects.Scoped.call
Vva.UnitEffects.Coverage.Covered.bodies_eq
Vva.UnitEffects.Scoped.place_type
Vva.UnitEffects.Scoped.drop
Vva.UnitEffects.Scoped.Fixture.direct_drop
Vva.UnitEffects.Scoped.Fixture.mismatch
Vva.UnitEffects.Scoped.Fixture.direct_path
Vva.UnitEffects.Scoped.Fixture.field_claims
Vva.UnitEffects.Scoped.Fixture.field_drop
Vva.UnitEffects.Scoped.DropControls.target
Vva.UnitEffects.Scoped.DropControls.shape
Vva.UnitEffects.Scoped.DropControls.scalar_pair
Vva.UnitEffects.Scoped.DropControls.sibling
Vva.UnitEffects.Scoped.duplicate
Vva.UnitEffects.Scoped.Fixture.originals
Vva.UnitEffects.Scoped.Fixture.direct_contract
Vva.UnitEffects.Scoped.Fixture.wrong_signature
Vva.UnitEffects.Scoped.Fixture.duplicate_target
Vva.UnitEffects.Scoped.Fixture.identities
Vva.UnitEffects.Scoped.Fixture.call_types
Vva.UnitEffects.Scoped.SiteControls.returns
Vva.UnitEffects.Scoped.SiteControls.missing
Vva.UnitEffects.Scoped.SiteControls.surplus
Vva.UnitEffects.Scoped.SiteControls.targets
Vva.UnitEffects.Scoped.CleanupControls.surplus
Vva.UnitEffects.Scoped.CleanupControls.identity
Vva.UnitEffects.Scoped.CleanupControls.shape
Vva.UnitEffects.Scoped.CleanupControls.fields
Vva.UnitEffects.Scoped.ConstructionControls.surplus
Vva.UnitEffects.Scoped.ConstructionControls.occupied
Vva.UnitEffects.Scoped.ConstructionControls.reemitted
Vva.UnitEffects.Scoped.PublicationControls.surplus
Vva.UnitEffects.Scoped.PublicationControls.definitions
Vva.UnitEffects.Scoped.PublicationControls.reemitted
Vva.UnitEffects.Scoped.Ceilings.no_bindings
Vva.UnitEffects.Scoped.Ceilings.no_publications
Vva.UnitEffects.Scoped.Ceilings.removal
Vva.UnitEffects.Scoped.Ceilings.widening
Vva.UnitEffects.Scoped.Ceilings.substitution
Vva.UnitEffects.Scoped.Ceilings.spelling
Vva.UnitEffects.Scoped.Ceilings.no_cleanups
Vva.UnitEffects.Scoped.Ceilings.presence
Vva.UnitEffects.Scoped.Ceilings.coordinated
Vva.UnitEffects.FieldDrop.fits_sound
Vva.UnitEffects.FieldDrop.Matches.edge
Vva.UnitEffects.FieldDrop.Decoded.read_sound
Vva.UnitEffects.Coverage.retained
Vva.UnitEffects.Framing.type_row
Vva.UnitEffects.Scoped.Walk.start
Vva.UnitEffects.Scoped.Walk.step
Vva.UnitEffects.Scoped.Selection.walk
Vva.UnitEffects.Scoped.ordered_drop
Vva.UnitEffects.Scoped.Ordered.measurements
Vva.UnitEffects.Scoped.Ordered.originals
Vva.UnitEffects.Scoped.Ordered.whole_only
Vva.UnitEffects.Scoped.Ordered.two_level
Vva.UnitEffects.Scoped.Ordered.grid_inner
Vva.UnitEffects.Scoped.Ordered.grid_outer
Vva.UnitEffects.Scoped.Ordered.grid_transpose
Vva.UnitEffects.Scoped.Ordered.mixed_inner_both
Vva.UnitEffects.Scoped.Ordered.invalid_steps
Vva.UnitEffects.Scoped.Ordered.aliases
Vva.UnitEffects.Scoped.Ordered.mixed_binding
Vva.UnitEffects.FieldDrop.flatten_slot
Vva.UnitEffects.FieldDrop.Matches.variant
Vva.UnitEffects.Scoped.shape_at
Vva.UnitEffects.Scoped.Walk.variantStep
Vva.UnitEffects.Scoped.Variants.measurements
Vva.UnitEffects.Scoped.Variants.originals
Vva.UnitEffects.Scoped.Variants.packet_boundary
Vva.UnitEffects.Scoped.Variants.packet_retag
Vva.UnitEffects.Scoped.Variants.twin_retag
Vva.UnitEffects.Scoped.Variants.packet_binding
Vva.UnitEffects.Scoped.Variants.twin_binding
Vva.UnitEffects.Scoped.Variants.positions
Vva.UnitEffects.Scoped.Variants.twin_offset
Vva.UnitEffects.Scoped.Variants.payloads
Vva.UnitEffects.Scoped.Variants.aliases
Vva.UnitEffects.Scoped.Variants.framing
Vva.UnitEffects.Scoped.Variants.grammar
Vva.UnitEffects.Pinned.distinct_files
Vva.UnitEffects.FieldDrop.Matches.array
Vva.UnitEffects.FieldDrop.Matches.array_slot
Vva.UnitEffects.FieldDrop.Ty.field_cases
Vva.UnitEffects.FieldDrop.select_array
Vva.UnitEffects.Scoped.array_binding
Vva.UnitEffects.Scoped.Walk.arrayStep
Vva.UnitEffects.Scoped.Arrays.measurements
Vva.UnitEffects.Scoped.Arrays.originals
Vva.UnitEffects.Scoped.Arrays.siblings
Vva.UnitEffects.Scoped.Arrays.extents
Vva.UnitEffects.Scoped.Arrays.first_binding
Vva.UnitEffects.Scoped.Arrays.second_binding
Vva.UnitEffects.Scoped.Arrays.empty_binding
Vva.UnitEffects.Scoped.Arrays.crossing_zero
Vva.UnitEffects.Scoped.Arrays.aliases
Vva.UnitEffects.Scoped.Arrays.bounds
Vva.UnitEffects.Scoped.Arrays.grammar
Vva.UnitEffects.Scoped.Arrays.conditional_measurement
Vva.UnitEffects.Scoped.Arrays.conditional_binding
Vva.UnitEffects.Scoped.Arrays.mode_pair
Vva.UnitEffects.Scoped.Arrays.mode_positions
Vva.UnitEffects.Scoped.WholeLocal.pair
Vva.UnitEffects.Scoped.WholeLocal.measurements
Vva.UnitEffects.Scoped.WholeLocal.originals
Vva.UnitEffects.Scoped.WholeLocal.roots
Vva.UnitEffects.Scoped.WholeLocal.caller_effect
Vva.UnitEffects.Scoped.WholeLocal.mode_change
Vva.UnitEffects.Scoped.WholeLocal.charges
Vva.UnitEffects.Scoped.WholeLocal.aliases
Vva.UnitEffects.Scoped.Spare.pair
Vva.UnitEffects.Scoped.Spare.measurements
Vva.UnitEffects.Scoped.Spare.originals
Vva.UnitEffects.Scoped.Spare.roots
Vva.UnitEffects.Scoped.Spare.route
Vva.UnitEffects.Scoped.Spare.guarded
Vva.UnitEffects.Scoped.Spare.omitted
Vva.UnitEffects.Scoped.Spare.empty_ceiling
Vva.UnitEffects.Scoped.Spare.forced
Vva.UnitEffects.Scoped.Spare.swap
Vva.UnitEffects.Scoped.Spare.assignments
Vva.UnitEffects.Scoped.Spare.unused
RESULTS
sh "$here/check-axioms.sh" imports names audit
cat audit.log
for module do
    [ "$module" = CoverageInput ] || cmp "src/$module.lean" "$here/$module.lean"
done

# Exercise the same layouts and mutations through the actual text reader.
# This I/O driver is outside the proof. Compare the complete serializations
# to the checked files before using its variants.
cat >WriteFrames.lean <<'DRIVER'
import ReaderFraming
import OrderedDropControls
import VariantDropControls
import ArrayDropControls
import WholeLocalDrop
import SpareLocalDrop
open Vva.UnitEffects.Framing
open Vva.UnitEffects.Scoped.Ordered
open Vva.UnitEffects.Scoped.Variants
open Vva.UnitEffects.Scoped.Arrays
def main : IO Unit := do
  for (name, mode) in [("direct-inferred", false), ("direct-inferred-if", true)] do
    IO.FS.writeFile (name ++ ".original") (render (Vva.UnitEffects.Scoped.WholeLocal.layout mode).rows)
  for (name, s) in [("spare-if", Vva.UnitEffects.Scoped.Spare.Specimen.guarded),
      ("spare-off", .omitted false), ("spare-off-empty", .omitted true)] do
    IO.FS.writeFile (name ++ ".original") (render (Vva.UnitEffects.Scoped.Spare.layout s).rows)
  IO.FS.writeFile "optional.original" (render optional.rows)
  IO.FS.writeFile "packet.original" (render packet.rows)
  IO.FS.writeFile "packet-twin.original" (render twin.rows)
  IO.FS.writeFile "packet-boundary.vvair" (render packetBoundary)
  IO.FS.writeFile "packet-retag.vvair" (render packetRetag)
  IO.FS.writeFile "twin-retag.vvair" (render twinRetag)
  IO.FS.writeFile "array-first-if.original" (render (layout 2 (some 0) true).rows)
  for (name, len, slot) in [("array-first.original", 2, some 0),
      ("array-second.original", 2, some 1), ("array-empty.original", 0, none),
      ("array-shrink.vvair", 1, some 0), ("array-grow.vvair", 3, some 0),
      ("array-last.vvair", 3, some 2), ("array-zero-slot.vvair", 0, some 0),
      ("array-one-past.vvair", 1, some 1), ("array-two-past.vvair", 2, some 2),
      ("array-max-slot.vvair", 2, some 18446744073709551615),
      ("array-max-last.vvair", 18446744073709551615, some 18446744073709551614),
      ("array-max-past.vvair", 18446744073709551615, some 18446744073709551615),
      ("array-whole-one.vvair", 1, none)] do
    IO.FS.writeFile name (render (layout len slot).rows)
  for (name, layout) in [("two-level", twoLevel), ("grid-same", grid), ("grid-mixed", mixed)] do
    IO.FS.writeFile (name ++ ".original") (render layout.rows)
  for (name, layout) in [("direct", direct), ("field-drop", field)] do
    IO.FS.writeFile (name ++ ".original") (render layout.rows)
    for p in Controls.probes layout do
      IO.FS.writeFile (name ++ "-" ++ p.label ++ ".vvair") (render p.rows)
DRIVER
"$LEAN" -j1 -DwarningAsError=true --run WriteFrames.lean
cmp direct.original direct.vvair
cmp field-drop.original field-drop.vvair
cmp optional.original optional-ceilings.vvair

refusal() {
    file=$1-$2.vvair
    status=0
    ./velvalia check "$file" --no-store >actual 2>&1 || status=$?
    printf '%s:%s:%s: %s\n' "$file" "$3" "${5:-1}" "$4" >expected
    if [ "$status" -ne 1 ] || ! cmp expected actual; then
        echo "unexpected checker result for $file (exit $status)" >&2
        cat actual >&2
        exit 1
    fi
}
for specimen in direct field-drop; do
    case $specimen in
        direct) bound=13; last=25; fn=provider::release ;;
        field-drop) bound=15; last=21; fn=release ;;
    esac
    # Source records and bounds are optional. At top level sources and
    # types can follow functions, and a file can have no functions at all.
    for label in no-source two-sources late-source twice-types late-types no-bound repeat-op no-bodies extra-body; do
        ./velvalia check "$specimen-$label.vvair" --no-store
    done
    for label in empty-bound changed-bound; do
        refusal "$specimen" "$label" 7 \
            "E_AUTHORITY function $fn exceeds declared authority: file_close; call path: $fn -> file_close" 3
    done
    refusal "$specimen" nonhost-bound 7 'E_AUTHORITY unknown authority operation str_len' 3
    refusal "$specimen" no-header 1 'E_IR_TEXT expected velvalia-ir 1 header'
    refusal "$specimen" two-headers 2 'E_IR_TEXT expected type or function'
    refusal "$specimen" lost-quote 2 'E_IR_TEXT unterminated quoted string'
    refusal "$specimen" no-types 1 'E_IR primitive types are missing'
    refusal "$specimen" two-bounds "$bound" 'E_IR_TEXT repeated authority bound'
    refusal "$specimen" repeat-body 1 'E_IR duplicate function name'
    refusal "$specimen" no-end "$((last - 1))" 'E_IR_TEXT missing endfn'
    refusal "$specimen" two-ends "$((last + 1))" 'E_IR_TEXT expected type or function'
    refusal "$specimen" late-op "$((last + 1))" 'E_IR_TEXT expected type or function'
done
refusal direct joined 18 'E_IR_TEXT instruction needs @[file/]source-line[:column]'
./velvalia check field-drop-wide-bound.vvair --no-store
refusal direct wide-bound 17 \
    'E_AUTHORITY function app::close exceeds declared authority: file_read; call path: app::close -> provider::release (declared ceiling) -> file_read' 2
echo 'reader framing: matched three files, 19 checker successes and 26 exact refusals'

for name in two-level grid-same grid-mixed; do
    cmp "$name.original" "$name.vvair"
done

# These are valid *different* files. The Lean controls instead keep the
# authorized bytes fixed while changing the claims and supplied inventory.
swap_paths() {
    sed -e "s/^@12:1 drop 0 field 0 field 0$/@12:1 drop 0 field $3 field $4/" \
        -e "s/^@12:$2 drop 0 field $3 field $4$/@12:$2 drop 0 field 0 field 0/" \
        "$1.vvair" >"$5.vvair"
    if cmp -s "$1.vvair" "$5.vvair"; then exit 1; fi
    ./velvalia check "$5.vvair" --no-store
    ./velvalia ir "$5.vvair" --no-store -o "$5-roundtrip.vvair"
    cmp "$5.vvair" "$5-roundtrip.vvair"
}
swap_paths grid-same 2 0 1 grid-inner
swap_paths grid-same 3 1 0 grid-outer
swap_paths grid-mixed 2 0 1 mixed-inner-both
bad_step() {
    sed "s/^@12:1 drop 0 .*/@12:1 drop 0 field $2/" grid-same.vvair >"grid-same-$1.vvair"
    refusal grid-same "$1" "$3" "$4"
}
bad_step outer '2 field 0' 12 'E_TYPE invalid place projection'
bad_step inner '0 field 2' 12 'E_TYPE invalid place projection'
bad_step past-file '0 field 0 field 1' 12 'E_TYPE invalid place projection'
bad_step truncated '0 field' 19 'E_IR_TEXT missing operand'
bad_step malformed '0 field x' 19 'E_IR_TEXT invalid index or extent'
echo 'ordered drops: matched three files, three checked swaps and five exact refusals'

# Compare the actual Lean serializations, including the comment, all variant
# rows, the guard, the read and both functions. Check the changed texts too.
cmp packet.original packet.vvair
cmp packet-twin.original packet-twin.vvair
refusal packet boundary 28 'E_TYPE invalid place projection'
refusal packet retag 27 'E_TYPE enum field needs a matching checked tag branch'
refusal twin retag 27 'E_TYPE enum field needs a matching checked tag branch'
bad_variant() {
    sed "s/^@1:1 drop 0 variant 0 0$/@1:1 drop 0 variant $2/" packet.vvair >"packet-$1.vvair"
    refusal packet "$1" "$3" "$4"
}
bad_variant empty '1 0' 27 'E_TYPE invalid place projection'
bad_variant tag-oob '2 0' 27 'E_TYPE invalid place projection'
bad_variant field-oob '0 2' 27 'E_TYPE invalid place projection'
bad_variant field '0 1' 28 'E_MOVE local 0::Data.tag contains local 0::Data.tag which may have been moved'
bad_variant truncated '0' 27 'E_IR_TEXT missing operand'
bad_variant malformed 'x 0' 27 'E_IR_TEXT invalid index or extent'

# The altered payloads and tag 1 projections occur in valid *different*
# files when their guards and subsequent reads agree. Leave these unpinned.
sed 's/read 3 copy 0 variant 0 1/int 3 0/' packet-boundary.vvair >boundary-valid.vvair
sed -e 's/tag-test-place 1 0 0/tag-test-place 1 1 0/' \
    -e 's/read 3 copy 0 variant 0 1/read 3 copy 0 variant 1 1/' packet-retag.vvair >retag-valid.vvair
sed -e 's/tag-test-place 1 0 0/tag-test-place 1 1 0/' \
    -e 's/read 3 copy 0 variant 0 1/int 3 0/' twin-retag.vvair >twin-valid.vvair
for specimen in boundary-valid retag-valid twin-valid; do
    ./velvalia check "$specimen.vvair" --no-store
    packet_roundtrip "$specimen"
done
echo 'variant drops: matched two files, three checked alternatives and nine exact refusals'

# The two checked projections differ only in the literal field. Positive
# extents 1 and 3 also admit slot 0 as distinct, unpinned inputs.
for name in array-first array-second array-empty; do
    cmp "$name.original" "$name.vvair"
done
sed 's/^@12:1 drop 0 field 0$/@12:1 drop 0 field 1/' array-first.vvair | cmp - array-second.vvair
for name in zero-slot one-past two-past max-slot max-past; do
    refusal array "$name" 12 'E_TYPE invalid place projection'
done
sed 's/^type "Slots" array 7 0$/type "Slots" array 9 0/' array-empty.vvair >array-unresolved.vvair
refusal array unresolved 1 'E_IR unknown type reference'
refusal array whole-one 7 \
    'E_AUTHORITY function release exceeds declared authority: file_close; call path: release -> file_close' 3
sed 's/^authority @0\/7:3$/authority @0\/7:3 "file_close"/' array-whole-one.vvair >array-charged.vvair
for name in array-shrink array-grow array-last array-max-last array-charged; do
    ./velvalia check "$name.vvair" --no-store
    ./velvalia ir "$name.vvair" --no-store -o "$name-roundtrip.vvair"
    cmp "$name.vvair" "$name-roundtrip.vvair"
done
bad_array() {
    sed "s/^type \"Slots\" array 7 2$/type \"Slots\" array $2/" array-first.vvair >"array-$1.vvair"
    refusal array "$1" 11 "E_IR_TEXT $3"
}
bad_array short 7 'wrong number of operands'
bad_array extra '7 2 1' 'wrong number of operands'
bad_array negative '7 -1' 'invalid index or extent'
bad_array overflow '7 18446744073709551616' 'invalid index or extent'
sed 's/field 0$/field 18446744073709551616/' array-first.vvair >array-slot-overflow.vvair
refusal array slot-overflow 17 'E_IR_TEXT invalid index or extent'
echo 'array drops: matched three files, five checked alternatives and twelve exact refusals'

# Same owner, ordinal and path. Keep the whole drop at @12:1 unchanged.
cmp array-first-if.original array-first-if.vvair
sed 's/^@12:1 drop 0 field 0$/@12:1 drop-if 0 field 0/' array-first.vvair |
    cmp - array-first-if.vvair
bad_conditional() {
    sed "s/^@12:1 drop-if 0 field 0$/@12:1 drop-if$2/" array-first-if.vvair >"conditional-$1.vvair"
    refusal conditional "$1" "$3" "$4"
}
bad_conditional missing '' 17 'E_IR_TEXT missing operand'
bad_conditional short ' 0 field' 17 'E_IR_TEXT missing operand'
bad_conditional extra ' 0 field 0 trailing' 17 'E_IR_TEXT unknown place projection'
bad_conditional overflow ' 0 field 18446744073709551616' 17 'E_IR_TEXT invalid index or extent'
bad_conditional past ' 0 field 2' 12 'E_TYPE invalid place projection'

# Give both files the same earlier drop. These checker controls stay unpinned.
awk '/^@12:1 drop-if 0 field 0$/ {print "@12:1 drop 0 field 0"} {print}' \
    array-first-if.vvair >conditional-repeat-if.vvair
sed 's/^@12:1 drop-if 0 field 0$/@12:1 drop 0 field 0/' \
    conditional-repeat-if.vvair >conditional-repeat.vvair
./velvalia check conditional-repeat-if.vvair --no-store
./velvalia ir conditional-repeat-if.vvair --no-store -o repeat-roundtrip.vvair
cmp conditional-repeat-if.vvair repeat-roundtrip.vvair
refusal conditional repeat 12 'E_MOVE cannot drop slots[0]: slots[0] was moved or already dropped'
echo 'drop modes: matched the one-opcode pair, one checked repeat and six exact refusals'

# The checked closure changes with the opcode. Each report must survive
# re-emission and name the provider as the structural source of file_close.
cat >authority-body <<'REPORT'
entry app::close
declared authority:
  owned: File Unix stream (--grant owned=unix:/PATH|unix:env:NAME)
reachable operations (conservative checked-IR branches and owned cleanup):
  provider::release:
    file_close [structural cleanup]
reachable functions (2; each listed once):
  app::close
  provider::release
REPORT

# With an empty caller ceiling the diagnostic distinguishes inference at
# the provider from using its original declared ceiling. Check both modes.
sed 's/^@8 drop 0$/@8 drop-if 0/' direct.vvair >direct-if.vvair
./velvalia check direct-if.vvair --no-store
direct_roundtrip direct-if declared-if-roundtrip
for suffix in '' -if; do
    declared=direct$suffix
    inferred=direct-inferred$suffix
    cmp "$inferred.original" "$inferred.vvair"
    sed '/^authority @0\/7:3 file_close$/d' "$declared.vvair" | cmp - "$inferred.vvair"
    case $suffix in
        '')  closure=1dac784ec343a7190ebcf6ad79a7fdd83d8c2ea4d90b19b93dcdc43ebd9ebf40 ;;
        -if) closure=9bea7e2a5c8c2118a9ff54eb7b37abecc7c2448ccbf2ec1e5c15c0a9aac6fb68 ;;
    esac
    cp authority-body expected
    printf 'checked-closure-sha256 %s\n' "$closure" >>expected
    for name in "$inferred" "inferred$suffix-roundtrip"; do
        ./velvalia authority "$name.vvair" --no-store --entry app::close >actual 2>&1
        cmp expected actual
    done
    for name in "$declared" "$inferred"; do
        sed 's/^authority @0\/17:2 file_close$/authority @0\/17:2/' "$name.vvair" >"$name-empty.vvair"
    done
    reason='E_AUTHORITY function app::close exceeds declared authority: file_close; call path: app::close -> provider::release'
    refusal "$inferred" empty 17 "$reason -> file_close" 2
    refusal "$declared" empty 17 "$reason (declared ceiling) -> file_close" 2
done
echo 'whole-local drops: matched both inferred files, four authority reports and four exact caller refusals'

# Keep the unused File local, parameter count and caller fixed. Delete only
# the drop-if, then only the operation in the caller's ceiling.
for name in spare-if spare-off spare-off-empty; do
    cmp "$name.original" "$name.vvair"
    ./velvalia check "$name-roundtrip.vvair" --no-store
done
sed '/^@8 drop-if 1$/d' spare-if.vvair | cmp - spare-off.vvair
sed 's/^authority @0\/17:2 file_close$/authority @0\/17:2/' spare-off.vvair | cmp - spare-off-empty.vvair
sed 's/^authority @0\/17:2 file_close$/authority @0\/17:2/' spare-if.vvair >spare-if-empty.vvair
refusal spare-if empty 17 \
    'E_AUTHORITY function app::close exceeds declared authority: file_close; call path: app::close -> provider::release -> file_close' 2
sed 's/^@8 drop-if 1$/@8 drop 1/' spare-if.vvair >spare-drop.vvair
refusal spare drop 8 'E_MOVE cannot drop spare: its owner is uninitialized or moved'
sed 's/^@8 drop-if 1$/@8 drop-if 0/' spare-if.vvair >spare-param.vvair
refusal spare param 10 'E_MOVE value is uninitialized or moved on a reachable path'
sed 's/^@8 drop-if 1$/@8 drop-if 2/' spare-if.vvair >spare-past.vvair
refusal spare past 8 'E_TYPE invalid place projection'

# Unit parameters cannot be entry grants. These separate CLI controls use a
# zero-parameter caller that constructs unit. They stay outside the Lean pins.
for suffix in if off off-empty; do
    entry=entry-$suffix
    sed -e 's/^fn "app::close" 1 0$/fn "app::close" 0 0/' -e '/^@18 call 1 0 0$/i\
@17 unit 0' "spare-$suffix.vvair" >"$entry.vvair"
    direct_roundtrip "$entry" "$entry-roundtrip"
    case $suffix in
        if)        closure=0259bb9326c242944c6afc6e1d2e02fbcf116d4e1786133f3d8ed0c9448f10fe ;;
        off)       closure=94e1db12eb5e166eea8a02825724e7d683dbc6da58866547bfee8888f965faeb ;;
        off-empty) closure=e1b2618926db6cc1628040047baa12c59fddd2ad8c931499f10bf2c55eb173d0 ;;
    esac
    {
        echo 'entry app::close'
        echo 'declared authority:'
        echo '  none'
        echo 'reachable operations (conservative checked-IR branches and owned cleanup):'
        if [ "$suffix" = if ]; then
            echo '  provider::release:'
            echo '    file_close [structural cleanup]'
        else
            echo '  none'
        fi
        echo 'reachable functions (2; each listed once):'
        echo '  app::close'
        echo '  provider::release'
        echo "checked-closure-sha256 $closure"
    } >expected
    for name in "$entry" "$entry-roundtrip"; do
        ./velvalia authority "$name.vvair" --no-store --entry app::close >actual 2>&1
        cmp expected actual
    done
done
echo 'spare local: matched three files, four exact refusals and six separate authority reports'
