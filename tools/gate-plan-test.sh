#!/usr/bin/env bash
# Exercise the actual planner and CLI without building the compiler.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/tools"
cp tools/{check.sh,gate-plan.sh,gate-suites.sh,gate-shards.txt} "$scratch/tools/"
cd "$scratch"
manifest=tools/gate-shards.txt
cp "$manifest" original
bash tools/check.sh --list-suites > full
matrix=$(bash tools/check.sh --matrix)
# Names come from the checked manifest, and must occur in exactly that matrix.
expected_matrix=$(awk '
    /^[[:space:]]*#/ || NF == 0 { next }
    { printf "%s\"%s\"", separator, $1; separator="," }
' "$manifest")
[[ $matrix == '{"shard":['"$expected_matrix"']}' ]]
: > selected
while read -r shard _; do
    [[ -z $shard || $shard == \#* ]] && continue
    bash tools/check.sh --list-suites "$shard" > shard
    diff -u <(grep '^shared ' full) <(grep '^shared ' shard)
    grep '^suite ' shard >> selected
done < "$manifest"
diff -u <(grep '^suite ' full | LC_ALL=C sort) <(LC_ALL=C sort selected)
# Matrix/listing must not create a store or run any suite.
[[ ! -e target ]]
expect_failure() {
    local message=$1
    shift
    if bash tools/check.sh "$@" > out 2> error; then
        echo "FAIL accepted invalid gate plan: $message" >&2
        exit 1
    fi
    grep -F "$message" error
    [[ ! -e target ]]
}
expect_failure 'unknown gate shard:' --shard missing-shard
expect_failure 'gate shard name must not be empty' --shard ''
# Mutate a real suite assignment, not a separately maintained list.
remove_suite() {
    awk -v suite="$1" '
        /^[[:space:]]*#/ || NF == 0 { print; next }
        { separator=""; for (i=1; i<=NF; i++) {
            if (i > 1 && $i == suite) continue
            printf "%s%s", separator, $i; separator=" "
        }; print "" }
    ' original > "$manifest"
}
remove_suite trait-constants
expect_failure 'missing suite: trait-constants' --matrix
cp original "$manifest"
printf 'duplicate trait-constants\n' >> "$manifest"
expect_failure 'repeated suite: trait-constants' --matrix
cp original "$manifest"
printf 'unknown not-a-gate-suite\n' >> "$manifest"
expect_failure 'unknown, shared or repeated suite: not-a-gate-suite' --matrix
cp original "$manifest"
printf 'shared bootstrap\n' >> "$manifest"
expect_failure 'unknown, shared or repeated suite: bootstrap' --matrix
cp original "$manifest"
first_shard=$(awk '!/^[[:space:]]*#/ && NF { print $1; exit }' original)
printf '%s not-a-gate-suite\n' "$first_shard" >> "$manifest"
expect_failure "invalid, empty or repeated shard: $first_shard" --matrix
# A complete partition still fails if it separates a build from its consumers.
remove_suite toolchain
printf 'split toolchain\n' >> "$manifest"
expect_failure 'tool-build and toolchain must share a runner' --matrix
# Ditto for the cross-suite macro-origin scope audit.
remove_suite macro-origins-expression
printf 'split macro-origins-expression\n' >> "$manifest"
expect_failure 'macro-origins-native and macro-origins-expression must share a runner' --matrix
cp original "$manifest"
# A new actual suite with no assignment is rejected, even with a stale manifest.
sed -i '/^gate_after_parallel() {/a\    serial_step new-declaration true' tools/gate-suites.sh
expect_failure 'missing suite: new-declaration' --matrix
printf 'ok exact gate partition and fail-closed dependency validation\n'
