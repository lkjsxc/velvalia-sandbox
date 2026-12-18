#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
case "$("$lean" --version)" in
    "Lean (version 4.19.0,"*) ;;
    *) echo "expected Lean 4.19.0" >&2; exit 1 ;;
esac
mkdir -p target
tmp=$(mktemp -d "$PWD/target/formal-allocator-refinement.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"
runtime=library/runtime.vva

# The following source correspondence is a manual bridge, not a machine-code
# certificate. Refuse drift of the helper and native emission slices.
awk '/^(pub )?fn (add_extent|payload_class|take_region|allocate|release)\(/ {p=1} p{print} p&&/^}$/ {p=0}' "$runtime" > "$tmp/helpers"
awk '/^    fn intrinsic_vec_push\(/ {p=1} p{print} p&&/^    }$/ {exit}' src/native/intrinsics.vva > "$tmp/native-push"
awk '/^        TypeKind::Vec \{ inner \} \| TypeKind::Array \{ inner, \.\. \} => \{/ {p=1} p{print} p&&/^        }$/ {exit}' src/native.vva > "$tmp/native-cleanup"
awk '/^            TypeKind::Vec \{ \.\. \} => \{/ {p=1} p{print} p&&/^            }$/ {exit}' src/native/layout.vva > "$tmp/native-layout"
awk '/^    a.bind\(p.remap\);/ {p=1} p{print} p&&/^    a.ret\(\);$/ {exit}' src/native/platform.vva > "$tmp/native-remap"
(cd "$tmp" && sha256sum -c <<'HASH'
9927e88ffcc9cc49a58233bb43c43057772438eeb57267daad383ceaad89defc  helpers
d6eed1386959a84a400d6c39e43a8bcb3b7ae0986e7151c09229beafd148227e  native-push
1f49ab16d432fed0a00e34ae4f315f7b440e1b4122cb35261b9a6fd55a1dda97  native-cleanup
77da153ccf81bb2024997395546a2f1e6447b17bb989529f77c81b7a27b3df81  native-layout
d32af0bda9da59782f20a18f5a1d910cca0892f3d1b536475360bee2532965f5  native-remap
HASH
)
cp "$runtime" "$tmp/baseline.vva"
sed 's/if bytes <= old_size {/if bytes <= old_size * 2 {/' "$runtime" > "$tmp/p7.vva"
# When the historical file is available, verify byte-for-byte identity and
# use the actual historical input. Default replay is standalone.
if [ -n "${VELVALIA_P7_RUNTIME:-}" ]; then
    cmp "$tmp/p7.vva" "$VELVALIA_P7_RUNTIME"
    cp "$VELVALIA_P7_RUNTIME" "$tmp/p7.vva"
    echo 'P7 historical mutant: exact source match'
fi
sed '/raw_memory_copy(replacement, pointer, old_size);/a\
    let first = raw_load64(replacement);\
    let second = raw_load64(replacement + 8);\
    raw_store64(replacement, second);\
    raw_store64(replacement + 8, first);' "$runtime" > "$tmp/transpose.vva"
sed 's/raw_memory_copy(replacement, pointer, old_size);/raw_memory_copy(replacement, pointer, old_size - 1);/' "$runtime" > "$tmp/short.vva"
sed '/^    release(pointer);$/d' "$runtime" > "$tmp/missing.vva"
sed -e '/let replacement = raw_remap(block, add_extent(old_size, 16), add_extent(size, 16));/i\
        raw_store64(block, class);' -e '/^        raw_store64(replacement, class);$/d' "$runtime" > "$tmp/early.vva"
sed 's/if bytes <= old_size {/if old_size >= bytes {/' "$runtime" > "$tmp/benign.vva"

# Quote the complete body. Exactly one top-level definition and closing brace
# are required. The closed Lean grammar rejects every unrecognized line.
emit_text() {
    printf 'def %s : List String := [\n' "$1"
    awk '{ if ($0 ~ /["\\]/) exit 1; line=$0; sub(/^[[:space:]]*/, "", line); printf "  %c%s%c,\n", 34,line,34 }' "$2"
    printf ']\n'
}
emit() {
    printf 'def %s : List String := [\n' "$1"
    awk '
      /^pub fn reallocate\(/ {p=1; n++}
      p {
        if ($0 ~ /["\\]/) {bad=1}
        line=$0; sub(/^[[:space:]]*/, "", line)
        printf "  %c%s%c,\n", 34,line,34
      }
      p&&/^}$/ {p=0; closed++}
      END {if(n!=1 || closed!=1 || bad) exit 1}
    ' "$2"
    printf ']\n'
}
{
    echo 'import Std'
    echo 'namespace AllocatorRefinement.Inputs'
    emit baseline "$tmp/baseline.vva"
    emit p7Source "$tmp/p7.vva"
    emit transposeSource "$tmp/transpose.vva"
    emit shortSource "$tmp/short.vva"
    emit missingSource "$tmp/missing.vva"
    emit earlySource "$tmp/early.vva"
    emit benignSource "$tmp/benign.vva"
    emit_text nativePushLines "$tmp/native-push"
    emit_text nativeCleanupLines "$tmp/native-cleanup"
    emit_text nativeLayoutLines "$tmp/native-layout"
    echo 'end AllocatorRefinement.Inputs'
} > "$tmp/AllocatorInputs.lean"

for module in MovingVec MovingVecPerm AllocatorRefinement AllocatorPhysical AllocatorNative AllocatorSource AllocatorNativeSource; do
    "$lean" -DwarningAsError=true -o "$tmp/$module.olean" "formal/$module.lean"
done
"$lean" --root="$tmp" -DwarningAsError=true -o "$tmp/AllocatorInputs.olean" "$tmp/AllocatorInputs.lean"
"$lean" -DwarningAsError=true -o "$tmp/AllocatorControls.olean" formal/AllocatorControls.lean > "$tmp/axioms" || { cat "$tmp/axioms"; exit 1; }
cat "$tmp/axioms"
[ "$(grep -c 'depends on axioms:' "$tmp/axioms")" -eq 18 ]
if grep 'depends on axioms:' "$tmp/axioms" | grep -Ev 'depends on axioms: \[(propext|Quot\.sound)(, (propext|Quot\.sound))?\]$'; then
    echo 'unexpected axiom dependency' >&2; exit 1
fi
for control in p7_capacity_fails transpose_order_fails short_initialized_fails missing_retirement_fails early_refusal_fails; do
    # Negation proof already checked above; verify its public Boolean law
    # really reduces to false in a fresh independent kernel invocation.
    case "$control" in
      p7_capacity_fails) expr='capacityCheck 64 p7Out' ;;
      transpose_order_fails) expr='orderedCheck pairCells transposeOut' ;;
      short_initialized_fails) expr='initializedCheck fullCells shortOut' ;;
      missing_retirement_fails) expr='retirementCheck ptr missingOut' ;;
      early_refusal_fails) expr='refusalCheck bigHeap earlyOut' ;;
    esac
    printf 'import AllocatorControls\nopen AllocatorRefinement.Controls\nexample : %s = true := by decide\n' "$expr" > "$tmp/FalseClaim.lean"
    if "$lean" --root="$tmp" -DwarningAsError=true "$tmp/FalseClaim.lean" > "$tmp/diagnostic" 2>&1; then
        echo "unexpected positive proof: $control" >&2; exit 1
    fi
    grep -F "tactic 'decide' proved that the proposition" "$tmp/diagnostic" >/dev/null
    printf 'refused false positive: %s\n' "$control"
done
wc -l -c formal/Allocator*.lean
wc -c "$tmp"/*.olean
echo 'ok allocator refinement: decoded real body, physical and native laws, five mutants'
