#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
sh formal/check-package-axiom-audit.sh
lean=${LEAN:-lean}
case "$("$lean" --version)" in
  'Lean (version 4.19.0,'*) ;;
  *) echo 'expected Lean 4.19.0' >&2; exit 1 ;;
esac
mkdir -p target
tmp=$(mktemp -d "$PWD/target/package-rule-proof.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"
compile() {
  local name=$1 path=$2
  "$lean" -DwarningAsError=true -o "$tmp/$name.olean" "$path" 2>&1 | tee "$tmp/$name.log"
  awk -f formal/check-axiom-log.awk "$tmp/$name.log"
}
for name in Scalar Native Input; do compile "$name" "formal/$name.lean"; done
compile PackageRule formal/PackageRule.lean
compile PackageRows formal/PackageRows.lean
modules=()
entries=()
for path in tests/fixtures/package-rule/*.vvair; do
  stem=${path##*/}; stem=${stem%.vvair}
  name=PackageFile_${stem//-/_}
  "$lean" --run formal/QuoteIR.lean "$path" "$tmp/$name.lean" PackageRows "$name"
  compile "$name" "$tmp/$name.lean"
  modules+=("$name"); entries+=("(\"$stem\", $name.rows)")
done
"$lean" --run formal/QuoteIR.lean tests/fixtures/package-rule/descriptors.tsv "$tmp/PackageDescriptors.lean" PackageRows PackageDescriptors
compile PackageDescriptors "$tmp/PackageDescriptors.lean"
{
  printf 'import %s\n' PackageDescriptors "${modules[@]}"
  echo 'namespace PackageFiles'
  echo 'def files : List (String × List String) := ['
  (IFS=,; echo "${entries[*]}")
  echo ']'
  echo 'end PackageFiles'
} > "$tmp/PackageFiles.lean"
compile PackageFiles "$tmp/PackageFiles.lean"
compile PackageControls formal/PackageControls.lean
echo 'Package rule: decoded templates, exact correspondence, isolated brands and affine cleanup pass.'
