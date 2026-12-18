#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${1:-target/velvalia}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler";; esac
mkdir -p target
fixture=$(mktemp -d target/compiler-refactor-cli.XXXXXX)
trap 'rm -rf "$fixture"' EXIT HUP INT TERM
"$compiler" build src/structure_refactor_cases.vva -o "$fixture/structure-refactor-cases"
"$fixture/structure-refactor-cases"
mkdir "$fixture/project"
head -c 32 /dev/urandom > "$fixture/key"
common=(main.vva --source-dir "$fixture/project" --no-library --no-store --store-key "$fixture/key")
apply() {
    printf '{"version":1,"operations":[%s]}\n' "$1" > "$fixture/request.json"
    "$compiler" edit "${common[@]}" --request "$fixture/request.json" > "$fixture/plan"
    test ! -e "$fixture/project/.velvalia-edit.pending"
}
value() {
    test "$("$compiler" run "$fixture/project/main.vva" --no-library --no-store)" = "$1"
}
cat > "$fixture/project/main.vva" <<'SOURCE'
fn pair(a: i64, b: i64) -> i64 { a * 10i64 + b }
pub fn probe() -> i64 { pair(1i64, 2i64) }
SOURCE
apply '{"op":"change-signature","id":"pair","parameters":["pair::param:b","pair::param:a",{"name":"bias","type":"i64","argument":"9i64"}]}'
value 12
cp "$fixture/project/main.vva" "$fixture/before"
printf '%s\n' '{"version":1,"operations":[{"op":"change-signature","id":"pair","parameters":[]}]}' > "$fixture/request.json"
if "$compiler" edit "${common[@]}" --request "$fixture/request.json" > "$fixture/plan" 2> "$fixture/error"; then exit 1; fi
grep -q E_EDIT_CHECK "$fixture/error"
grep -q pair "$fixture/error"
cmp "$fixture/before" "$fixture/project/main.vva"
cat > "$fixture/project/main.vva" <<'SOURCE'
struct Point { x: i64 }
// untouched:  spacing stays
pub fn probe() -> i64 { let point = Point { x: 7i64 }; point.x }
SOURCE
apply '{"op":"add-field","id":"Point","source":"tag: i64","value":"9i64"}'
value 7
apply '{"op":"remove-field","id":"Point::field:tag"}'
value 7
grep -Fq '// untouched:  spacing stays' "$fixture/project/main.vva"
cat > "$fixture/project/main.vva" <<'SOURCE'
enum Choice { Ready(i64) }
pub fn probe() -> i64 { match Choice::Ready(7i64) { Choice::Ready(value) => value } }
SOURCE
apply '{"op":"add-variant","id":"Choice","source":"Later","arm":"Choice::Later => 0i64"}'
value 7
apply '{"op":"remove-variant","id":"Choice::variant:Ready","replacement":"Choice::Later"}'
value 0
cat > "$fixture/project/main.vva" <<'SOURCE'
enum Choice { Ready(i64), Other }
pub fn probe() -> i64 {
    match Choice::Ready(7i64) {
        #[cfg(unix)]
        Choice::Ready(value) => value,
        #[cfg(unix)]
        _ => 9i64,
    }
}
SOURCE
apply '{"op":"add-variant","id":"Choice","source":"Later","arm":"#[cfg(unix)] Choice::Later => 0i64"}'
value 7
test "$(grep -Fc '#[cfg(unix)]' "$fixture/project/main.vva")" = 3
apply '{"op":"remove-variant","id":"Choice::variant:Ready","replacement":"Choice::Later"}'
value 0
test "$(grep -Fc '#[cfg(unix)]' "$fixture/project/main.vva")" = 2
cat > "$fixture/project/main.vva" <<'SOURCE'
fn increment(value: i64) -> i64 { value + 1i64 }
pub fn probe() -> i64 { increment(41i64) }
SOURCE
apply '{"op":"inline-function","id":"increment","remove":true}'
value 42
if grep -q '^fn increment' "$fixture/project/main.vva"; then exit 1; fi
extract_item='pub fn probe() -> i64 { 20i64 + 22i64 }'
printf '%s\n' "$extract_item" > "$fixture/project/main.vva"
mkdir "$fixture/store"
"$compiler" build main.vva --source-dir "$fixture/project" --no-library --store "$fixture/store" --store-key "$fixture/key" --index -o "$fixture/extract-program" > "$fixture/index" 2>&1
snapshot=$(awk '$1 == "VELVALIA_SNAPSHOT" { print $2 }' "$fixture/index")
test "${#snapshot}" -eq 64
"$compiler" query main.vva --source-dir "$fixture/project" --no-library --store "$fixture/store" --store-key "$fixture/key" --snapshot "$snapshot" --kind meta --id probe > "$fixture/meta"
"$compiler" build tools/structure-refactor-fixture.vva --library-dir library --no-store \
    --grant input --grant source=env:VELVALIA_REFACTOR_FIXTURE_SOURCE --grant output --grant errors --grant status \
    -o "$fixture/extract-request"
VELVALIA_REFACTOR_FIXTURE_SOURCE="$fixture/project" "$fixture/extract-request" < "$fixture/meta" > "$fixture/request.json"
# Reconstruct the exact request from the authored item, independently of query metadata.
extract_expression='20i64 + 22i64'
extract_prefix=${extract_item%%"$extract_expression"*}
extract_digest=$(printf '%s' "$extract_item" | sha256sum)
printf '{"version":1,"operations":[{"op":"extract-function","id":"probe","expect":"%s","name":"calculate","start":%d,"end":%d,"parameters":[],"result":"i64"}]}\n' \
    "${extract_digest%% *}" "${#extract_prefix}" "$((${#extract_prefix} + ${#extract_expression}))" > "$fixture/expected-request.json"
cmp "$fixture/expected-request.json" "$fixture/request.json"
mkdir "$fixture/changed-source"
printf '%s\n' "${extract_item/20i64/21i64}" > "$fixture/changed-source/main.vva"
fixture_status=0
VELVALIA_REFACTOR_FIXTURE_SOURCE="$fixture/changed-source" "$fixture/extract-request" < "$fixture/meta" \
    > "$fixture/extract-refused.out" 2> "$fixture/extract-refused.err" || fixture_status=$?
test "$fixture_status" -eq 1
test ! -s "$fixture/extract-refused.out"
printf 'structure-refactor fixture: item digest mismatch\n' | cmp - "$fixture/extract-refused.err"
"$compiler" edit "${common[@]}" --request "$fixture/request.json" > "$fixture/plan"
value 42
grep -q 'fn calculate' "$fixture/project/main.vva"
# Inferred annotations recognize every capability in the resolver inventory.
# No host values are fabricated: these unused callers are elaborated/checked.
for capability in ForeignSession Image Channel Worker ReadRegion; do
    printf 'fn discard(value: %s) -> i64 { 7i64 }\nfn caller(value: %s) -> i64 { discard(value) }\npub fn probe() -> i64 { 0i64 }\n' "$capability" "$capability" > "$fixture/project/main.vva"
    apply '{"op":"change-signature","id":"discard","parameters":[]}'
    grep -Eq "let .*: $capability =" "$fixture/project/main.vva"
    value 0
done
# A nominal source Data is distinct from the builtin Data predicate.
printf '%s\n' 'struct Data { n: i64 } fn combine(value: &Data, add: i64) -> i64 { value.n + add } fn main() -> i64 { let data = Data { n: 3i64 }; combine(&data, 4i64) }' > "$fixture/project/main.vva"
apply '{"op":"change-signature","id":"combine","parameters":["combine::param:add","combine::param:value"]}'
grep -Fq 'crate::Data' "$fixture/project/main.vva"
value 7
# The existing conservative shadow rule must also cover the new capabilities.
printf '%s\n' 'mod other { pub struct Image { pub value: i64 } } fn discard(value: Image) -> i64 { 7i64 } fn caller(value: Image) -> i64 { discard(value) } pub fn probe() -> i64 { 0i64 }' > "$fixture/project/main.vva"
cp "$fixture/project/main.vva" "$fixture/annotation-before"
printf '%s\n' '{"version":1,"operations":[{"op":"change-signature","id":"discard","parameters":[]}]}' > "$fixture/request.json"
if "$compiler" edit "${common[@]}" --request "$fixture/request.json" > "$fixture/plan" 2> "$fixture/error"; then exit 1; fi
grep -q 'E_EDIT_TYPE_IDENTITY' "$fixture/error"
cmp "$fixture/annotation-before" "$fixture/project/main.vva"
test ! -e "$fixture/project/.velvalia-edit.pending"

printf 'ok structural refactor CLI: seven kinds, exact checked results, untouched bytes and checked refusal\n'
