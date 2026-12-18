#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
case "$("$lean" --version)" in
    'Lean (version 4.19.0,'*) ;;
    *) echo 'expected Lean 4.19.0' >&2; exit 1 ;;
esac
mkdir -p target
tmp=$(mktemp -d "$PWD/target/unit-seal.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"
fixtures=tests/fixtures/sealed-units

compile() {
    local m=$1 path=$2
    "$lean" -DwarningAsError=true -o "$tmp/$m.olean" "$path" | tee "$tmp/$m.log"
    awk '/depends on axioms:/ {
        sub(/^.*depends on axioms: /,"")
        gsub(/\[|\]|,/, " ")
        for (i=1; i<=NF; ++i) if ($i != "propext" && $i != "Quot.sound") exit 1
    }' "$tmp/$m.log"
}

for m in Scalar Native Input UnitSeal OpaqueAdmission UnitSealRows; do compile "$m" "formal/$m.lean"; done


# Quote the exact cases table as well as every raw file. The checked name
# lookup is driven by those quoted manifest rows, independent of file order.
modules=()
entries=()
quote_file() {
    local file=$1 stem=$2 mod
    [[ $stem =~ ^[A-Za-z0-9_]+$ ]] || exit 1
    mod="UnitSealFile_$stem"
    modules+=("$mod")
    entries+=("(\"$stem\", $mod.rows)")
    "$lean" --run formal/QuoteIR.lean "$file" "$tmp/$mod.lean" UnitSealRows "$mod"
    compile "$mod" "$tmp/$mod.lean"
}
for file in "$fixtures"/*.vvair; do
    stem=${file##*/}
    quote_file "$file" "${stem%.vvair}"
done

# Fresh raw imports repeat the owner's current type declaration. Preserve every
# authored client function row across the edit and quote exactly what each engine saw.
compiler=${1:-${VELVALIA_COMPILER:-target/velvalia}}
for phase in half pair open; do
    mkdir -p "$tmp/$phase"
    owner="$tmp/$phase/vault.vvair"
    client="$tmp/$phase/probe.vvair"
    if [[ $phase == open ]]; then
        sed -e 's/struct sealed copy/struct copy/' -e '/^seal-members /d' "$fixtures/vault.vvair" > "$owner"
        source="$fixtures/nested_borrow.vvair"
    else
        cp "formal/fixtures/opaque-reuse/$phase.vvair" "$owner"
        source="$fixtures/nested_whole.vvair"
    fi
    awk 'FNR == NR { if ($1 == "type" && $2 == "\"Token\"") decl=$0; next }
         $1 == "type" && $2 == "\"Token\"" { if (!decl) exit 1; $0=decl } { print }' \
        "$owner" "$source" > "$client"
    "$compiler" check "$client" --unit-provider "$owner"
    [[ $("$compiler" run "$client" --unit-provider "$owner" --engine interpreter) == 42 ]]
    quote_file "$owner" "vault_$phase"
    quote_file "$client" "client_$phase"
done
owner=formal/fixtures/opaque-reuse/remapped-owner.vvair
client=formal/fixtures/opaque-reuse/remapped-client.vvair
"$compiler" check "$client" --unit-provider "$owner"
[[ $("$compiler" run "$client" --unit-provider "$owner" --engine interpreter) == 42 ]]
quote_file "$owner" vault_remapped
quote_file "$client" client_remapped
"$lean" --run formal/QuoteIR.lean "$fixtures/cases.tsv" "$tmp/UnitSealCases.lean" UnitSealRows UnitSealCases
compile UnitSealCases "$tmp/UnitSealCases.lean"
{
    printf 'import %s\n' UnitSealCases "${modules[@]}"
    echo 'namespace UnitSealCases'
    echo 'def files : List (String × List String) := ['
    (IFS=,; echo "${entries[*]}")
    echo ']'
    echo 'end UnitSealCases'
} > "$tmp/UnitSealFiles.lean"
compile UnitSealFiles "$tmp/UnitSealFiles.lean"
compile UnitSealControls formal/UnitSealControls.lean
compile OpaqueControls formal/OpaqueControls.lean
echo 'Unit seals: linked access theorem and decoded two-unit controls checked'
