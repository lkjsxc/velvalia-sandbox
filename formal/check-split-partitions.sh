#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
case "$("$lean" --version)" in
    "Lean (version 4.19.0,"*) ;;
    *) echo "expected Lean 4.19.0" >&2; exit 1 ;;
esac

# Drift tripwire for the handwritten checker transcription and guard.
# This is a correspondence review trigger, not a proof of source translation.
digest=$(
    {
        awk '/^fn disjoint_partitions\(/,/^}/; /^fn overlaps_sources\(/,/^}/; /^                if \*name == IntrinsicOp::DisjointMut \{/,/^                } else if /' src/check/kernel.vva
        awk '/^    pub\(super\) fn has_partition\(/,/^    }/' src/check/kernel/scoped.vva
        awk '/^pub\(super\) fn fresh_site\(/,/^}/' src/check/kernel/separation.vva
    } | sha256sum
)
case "$digest" in
    "f21e605f78dd528e43a5edd1e44f0906503ea7d40c82e5e829994343a58e4a3d  -") ;;
    *) echo "modeled partition rules changed; review correspondence before replay" >&2; exit 1 ;;
esac

mkdir -p target
tmp=$(mktemp -d "$PWD/target/formal-split-partitions.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"
"$lean" -DwarningAsError=true -o "$tmp/SplitPartitions.olean" formal/SplitPartitions.lean
"$lean" -DwarningAsError=true -o "$tmp/SplitPartitionControls.olean" formal/SplitPartitionControls.lean

# Audit all public acceptance results and each checked counterexample.
# Check the exact report count and names, including axiom-free results.
theorems='SplitPartitions.child_within
SplitPartitions.children_separate
SplitPartitions.indexedSplit
SplitPartitions.flatSplit
SplitPartitions.common_prefix
SplitPartitions.prefix_refused
SplitPartitions.unrelated_refused
SplitPartitions.checker_witness
SplitPartitions.reachable_coherent
SplitPartitions.reachable_valid
SplitPartitions.valid_prefix_denotation
SplitPartitions.checker_sound
SplitPartitions.reachable_sound
SplitPartitions.unique_live_child
SplitPartitions.unique_live_prefix
SplitPartitions.Controls.prefix_counterexample
SplitPartitions.Controls.empty_prefix_counterexample
SplitPartitions.Controls.nested_siblings_positive
SplitPartitions.Controls.unrelated_counterexample
SplitPartitions.Controls.unrelated_first_mismatch
SplitPartitions.Controls.flat_reuse_counterexample
SplitPartitions.Controls.flat_reuse_rejected
SplitPartitions.Controls.singleton_overlap_eq
SplitPartitions.Controls.region_reuse_counterexample
SplitPartitions.Controls.region_reuse_rejected
SplitPartitions.Controls.descendant_blocks_reuse
SplitPartitions.Controls.reuse_after_retirement'
{
    printf '%s\n' 'import SplitPartitionControls'
    for theorem in $theorems; do
        printf '#print axioms %s\n' "$theorem"
    done
} > "$tmp/Audit.lean"
"$lean" -DwarningAsError=true "$tmp/Audit.lean" > "$tmp/axioms"
cat "$tmp/axioms"
for theorem in $theorems; do
    [ "$(grep -Fc "'$theorem' " "$tmp/axioms")" -eq 1 ]
done
[ "$(wc -l < "$tmp/axioms")" -eq "$(printf '%s\n' "$theorems" | wc -l)" ]
if grep -Ev "^['][^']+['] (does not depend on any axioms|depends on axioms: \[(propext|Quot\.sound)(, (propext|Quot\.sound))?\])$" "$tmp/axioms"; then
    echo "unexpected axiom dependency or missing audit result" >&2
    exit 1
fi
echo 'ok split partitions: guarded live-site identity, separation, and checked counterexamples'
