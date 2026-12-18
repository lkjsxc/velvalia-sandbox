#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
case "$("$lean" --version)" in
    'Lean (version 4.19.0,'*) ;;
    *) echo 'expected Lean 4.19.0' >&2; exit 1 ;;
esac
mkdir -p target
tmp=$(mktemp -d "$PWD/target/generic-owner-proof.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"
compile() {
    local name=$1 path=$2
    "$lean" -DwarningAsError=true -o "$tmp/$name.olean" "$path" | tee "$tmp/$name.log"
    awk '/depends on axioms:/ {
        sub(/^.*depends on axioms: /,""); gsub(/\[|\]|,/, " ")
        for (i=1;i<=NF;i++) if ($i!="propext" && $i!="Quot.sound") exit 1
    }' "$tmp/$name.log"
}
for name in Scalar Native Input UnitSeal OpaqueAdmission UnitSealRows GenericOwners GenericOwnerRows; do
    compile "$name" "formal/$name.lean"
done
modules=()
entries=()
for path in tests/fixtures/generic-owners/*.vvair; do
    stem=${path##*/}; stem=${stem%.vvair}
    name=GenericOwnerFile_${stem//-/_}
    "$lean" --run formal/QuoteIR.lean "$path" "$tmp/$name.lean" GenericOwnerRows "$name"
    compile "$name" "$tmp/$name.lean"
    modules+=("$name"); entries+=("(\"$stem\", $name.rows)")
done
"$lean" --run formal/QuoteIR.lean tests/fixtures/generic-owners/cases.tsv "$tmp/GenericOwnerCases.lean" GenericOwnerRows GenericOwnerCases
compile GenericOwnerCases "$tmp/GenericOwnerCases.lean"
{
    printf 'import %s\n' GenericOwnerCases "${modules[@]}"
    echo 'namespace GenericOwnerFiles'
    echo 'def files : List (String × List String) := ['
    (IFS=,; echo "${entries[*]}")
    echo ']'
    echo 'end GenericOwnerFiles'
} > "$tmp/GenericOwnerFiles.lean"
compile GenericOwnerFiles "$tmp/GenericOwnerFiles.lean"
compile GenericOwnerControls formal/GenericOwnerControls.lean
echo 'Generic owners: authenticated call provenance and decoded D1 controls pass.'
