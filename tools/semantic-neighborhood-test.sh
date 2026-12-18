#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
fixture=$(realpath "$(mktemp -d target/semantic-neighborhood.XXXXXX)")
trap 'rm -rf "$fixture"' EXIT
umask 077
mkdir -p "$fixture/source" "$fixture/store"
head -c 32 /dev/urandom > "$fixture/key"
cat > "$fixture/source/main.vva" <<'SOURCE'
mod api;
pub fn main() -> i64 { api::add(2) }
pub fn another() -> i64 { api::add(3) }
SOURCE
cat > "$fixture/source/api.vva" <<'SOURCE'
pub fn util(value: i64) -> i64 { value + 4 }
pub fn helper(value: i64) -> i64 { util(value) }
pub fn add(value: i64) -> i64 { helper(value) }
pub fn undemanded(value: i64) -> i64 { value - 5 }
SOURCE
cat > "$fixture/source/unindexed.vva" <<'SOURCE'
pub fn absent() -> i64 { 1 }
SOURCE
common=(main.vva --source-dir "$fixture/source" --no-library --store "$fixture/store" --store-key "$fixture/key")
"$compiler" build "${common[@]}" --index -o "$fixture/app" > "$fixture/build"
snapshot=$(sed -n 's/^VELVALIA_SNAPSHOT \([0-9a-f]*\) .*/\1/p' "$fixture/build")
[[ ${#snapshot} == 64 ]]
query() { "$compiler" query "${common[@]}" --snapshot "$snapshot" --kind neighborhood --id "$1" "${@:2}"; }
refuse() {
    if "$@" > "$fixture/refused.out" 2> "$fixture/refused.err"; then echo 'neighborhood accepted invalid query' >&2; exit 1; fi
    test ! -s "$fixture/refused.out"
    grep -Eq 'E_QUERY_(CURSOR|INDEX|SNAPSHOT|ID|BOUND)' "$fixture/refused.err"
}
"$compiler" query --help > "$fixture/help"
grep -Fq 'kind neighborhood --id src/math.vva' "$fixture/help"
query api::add > "$fixture/item"
grep -Fq $'"value@api::add"\tlevel=source-claim\tfact=item' "$fixture/item"
grep -Fq $'"value@api::add"\tlevel=source-claim\tfact=text' "$fixture/item"
grep -Fq $'"value@api::add"\tlevel=source-claim\tfact=direct-neighborhood' "$fixture/item"
grep -Fq $'"value@api::helper"\tlevel=source-claim\tfact=references' "$fixture/item"
grep -Fq $'"value@api::helper"\tlevel=source-claim\tfact=signature' "$fixture/item"
grep -Fq $'"value@main"\tlevel=source-claim\tfact=uses' "$fixture/item"
grep -F 'fact=checked-signature' "$fixture/item" | grep -Fq 'source-claim="value@api::add"'
if grep -Fq $'"value@api::helper"\tlevel=source-claim\tfact=text' "$fixture/item"; then
    echo 'neighborhood expanded another body' >&2; exit 1
fi
if grep -Fq $'"value@api::util"\tlevel=source-claim\tfact=references' "$fixture/item"; then
    echo 'neighborhood traversed dependency transitively' >&2; exit 1
fi
query api::undemanded > "$fixture/undemanded"
grep -Fq 'reason=no-demanded-checked-instance' "$fixture/undemanded"
query api.vva --limit 100 --bytes 80000 > "$fixture/file"
grep -Fq $'"value@api::helper"\tlevel=source-claim\tfact=signature' "$fixture/file"
grep -Fq $'"value@api::add"\tlevel=source-claim\tfact=signature' "$fixture/file"
refuse query unindexed.vva
refuse query api::add --depth 2
refuse query api::add --bytes 120
query api::add --limit 1 > "$fixture/first"
cursor=$(sed -n 's/.*cursor=\([0-9a-f]*\) facts=.*/\1/p' "$fixture/first")
[[ -n "$cursor" && "$cursor" != none ]]
refuse query api::helper --limit 1 --cursor "$cursor"
query api::add --limit 1 --cursor "$cursor" > "$fixture/second"
grep -Eq 'fact=|cursor=' "$fixture/second"
cp -a "$fixture/store" "$fixture/retained"
container=$(find "$fixture/store" -maxdepth 1 -type f -name "semantic-container-v3-*-$snapshot" -print -quit)
[[ -f "$container" ]]
printf '\376' | dd of="$container" bs=1 seek=500 conv=notrunc status=none
refuse query api::add
rm -rf "$fixture/store"
cp -a "$fixture/retained" "$fixture/store"
locator="$fixture/store/semantic-locator-v3-$snapshot"
[[ -f "$locator" ]]
printf '\376' | dd of="$locator" bs=1 seek=110 conv=notrunc status=none
refuse query api::add
rm -rf "$fixture/store"
cp -a "$fixture/retained" "$fixture/store"
# A stale but valid pin must not claim current-source freshness.
sed -i 's/value + 4/value + 6/' "$fixture/source/api.vva"
query api::add > "$fixture/stale"
grep -Fq 'freshness=not-asserted' "$fixture/stale"
grep -Fq 'helper(value)' "$fixture/stale"
"$compiler" build "${common[@]}" --index -o "$fixture/app2" > "$fixture/build2"
next=$(sed -n 's/^VELVALIA_SNAPSHOT \([0-9a-f]*\) .*/\1/p' "$fixture/build2")
[[ ${#next} == 64 && "$next" != "$snapshot" ]]
snapshot=$next
refuse query api::add --limit 1 --cursor "$cursor"
query api::util > "$fixture/fresh"
grep -Fq 'value + 6' "$fixture/fresh"
# Authenticated file paths keep working after their source tree disappears.
mv "$fixture/source" "$fixture/hidden"
query api.vva --limit 100 --bytes 80000 > "$fixture/historical"
grep -Fq $'"value@api::add"\tlevel=source-claim\tfact=signature' "$fixture/historical"
printf 'ok semantic-neighborhood: direct typed/source facts, file membership, unavailable, bounded cursors, forged store, stale pins\n'
