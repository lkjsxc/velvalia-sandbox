#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
fixture=$(realpath "$(mktemp -d target/semantic-query-file.XXXXXX)")
trap 'rm -rf "$fixture"' EXIT
umask 077
source="$fixture/source@project"
mkdir -p "$source/renamed" "$fixture/store"
head -c 32 /dev/urandom > "$fixture/key"
cat > "$source/main.vva" <<'SOURCE'
mod renamed;
mod empty;
pub fn probe() -> i64 { renamed::increment(4) }
SOURCE
cat > "$source/renamed/mod.vva" <<'SOURCE'
pub fn increment(value: i64) -> i64 { value + 1 }
pub fn double(value: i64) -> i64 { value * 2 }
mod inline { pub fn hidden() -> i64 { 3 } }
SOURCE
touch "$source/empty.vva" "$source/unselected.vva"
common=(main.vva --source-dir "$source" --no-library --store "$fixture/store" --store-key "$fixture/key")
"$compiler" build "${common[@]}" --index -o "$fixture/program" > "$fixture/build"
snapshot=$(sed -n 's/^VELVALIA_SNAPSHOT \([0-9a-f]*\) .*/\1/p' "$fixture/build")
[[ ${#snapshot} == 64 ]]
query() { "$compiler" query "${common[@]}" --snapshot "$snapshot" "$@"; }
outline() { query --kind file-outline --id "$@"; }
refuse() {
    if "$@" > "$fixture/refused.out" 2> "$fixture/refused.err"; then
        echo 'file outline accepted a missing file, foreign cursor or inadequate byte bound' >&2
        exit 1
    fi
    test ! -s "$fixture/refused.out"
}

outline main.vva > "$fixture/root"
grep -Fq $'"type@renamed"\tlevel=source-claim\tfact=signature' "$fixture/root"
grep -Fq $'"value@probe"\tlevel=source-claim\tfact=signature' "$fixture/root"
if grep -Fq 'renamed::increment' "$fixture/root"; then exit 1; fi
outline renamed/mod.vva > "$fixture/math"
grep -Fq $'"value@renamed::increment"\tlevel=source-claim\tfact=signature' "$fixture/math"
grep -Fq $'"value@renamed::double"\tlevel=source-claim\tfact=signature' "$fixture/math"
grep -Fq $'"type@renamed::inline"\tlevel=source-claim\tfact=signature' "$fixture/math"
if grep -Eq '::param:|::inline::hidden' "$fixture/math"; then exit 1; fi
grep -Fq "query --kind neighborhood --id math::increment" "$fixture/math"
query --kind outline --id renamed > "$fixture/module"
grep -Fq "query --kind neighborhood --id math::increment" "$fixture/module"
for kind in text item slice; do
    query --kind "$kind" --id renamed::increment > "$fixture/navigation"
    grep -Fq 'next-query=' "$fixture/navigation"
    grep -Fq 'query --kind neighborhood --id ' "$fixture/navigation"
    grep -Fq 'value@renamed::increment' "$fixture/navigation"
done
refuse query --kind item --id renamed::missing
grep -Fq 'then --kind neighborhood --id math::increment' "$fixture/refused.err"
outline "$source/renamed/mod.vva" > "$fixture/absolute"
cmp "$fixture/math" "$fixture/absolute"
"$compiler" query "${common[@]}" --kind file-outline --id renamed/mod.vva > "$fixture/latest"
sed 's/selection=stored-pointer/selection=explicit/' "$fixture/latest" > "$fixture/latest.explicit"
cmp "$fixture/math" "$fixture/latest.explicit"
outline empty.vva > "$fixture/empty"
grep -Fq 'cursor=none facts=0' "$fixture/empty"
refuse outline unselected.vva
grep -Fq 'E_QUERY_ID no file outline' "$fixture/refused.err"
refuse query --kind item --id renamed/mod.vva
grep -Fq 'use --kind neighborhood --id src/math.vva' "$fixture/refused.err"
refuse outline renamed/mod.vva --bytes 64
grep -Fq 'E_QUERY_BOUND' "$fixture/refused.err"

outline renamed/mod.vva --limit 1 > "$fixture/first"
cursor=$(sed -n 's/.*cursor=\([0-9a-f]*\) facts=.*/\1/p' "$fixture/first")
test -n "$cursor"
refuse outline main.vva --cursor "$cursor"
grep -Fq 'E_QUERY_CURSOR' "$fixture/refused.err"
grep $'\tfact=signature\t' "$fixture/first" > "$fixture/paged"
for _ in 1 2 3; do
    outline renamed/mod.vva --limit 1 --cursor "$cursor" > "$fixture/page"
    grep $'\tfact=signature\t' "$fixture/page" >> "$fixture/paged" || true
    if grep -q 'cursor=none' "$fixture/page"; then break; fi
    cursor=$(sed -n 's/.*cursor=\([0-9a-f]*\) facts=.*/\1/p' "$fixture/page")
    test -n "$cursor"
done
grep -q 'cursor=none' "$fixture/page"
grep $'\tfact=signature\t' "$fixture/math" > "$fixture/whole"
cmp "$fixture/whole" "$fixture/paged"

identity=$(sed -n 's/^"\(value@renamed::increment\)".*/\1/p' "$fixture/math")
printf '{"version":1,"operations":[{"op":"replace-body","id":"%s","source":"{ value + 2 }"}]}\n' \
    "$identity" > "$fixture/request"
"$compiler" edit "${common[@]}" --request "$fixture/request" > "$fixture/edit"
for engine in native interpreter; do
    test "$("$compiler" run "${common[@]}" --engine "$engine")" = 6
done
mv "$source" "$fixture/detached"
outline renamed/mod.vva > "$fixture/historical"
cmp "$fixture/math" "$fixture/historical"
printf 'ok file outlines authenticate scoped declaration identities and address checked edits\n'
