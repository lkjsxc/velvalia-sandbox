#!/usr/bin/env bash
# Catalog provenance, generated-source edit boundaries and independent AST mutants.
set -euo pipefail
[[ $# == 1 || ( $# == 2 && $2 == --interpreter ) ]] || { printf 'usage: %s COMPILER [--interpreter]\n' "$0" >&2; exit 2; }
cd "$(dirname "$0")/.."
compiler=$(realpath -- "$1")
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/derive-hash-origins.XXXXXX")
start=$(date +%s%N)
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then [[ ! -f $work/error ]] || tail -n 40 "$work/error" >&2; fi
    if [[ ${VELVALIA_DERIVE_HASH_KEEP:-0} == 1 ]]; then printf 'retained_fixture=%s\n' "$work"; else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'derive-hash-origins: %s\n' "$*" >&2; exit 1; }
mkdir "$work/project" "$work/store" "$work/contracts"
head -c 32 /dev/urandom > "$work/key"
project=$work/project
common=(main.vva --source-dir "$project" --library-dir "$library" --store "$work/store" --store-key "$work/key")
publish() {
    "$compiler" build "${common[@]}" --index -o "$work/image" > "$work/index" 2> "$work/error" || fail 'indexed build'
    snapshot=$(awk '$1=="VELVALIA_SNAPSHOT" { print $2 }' "$work/index")
    [[ ${#snapshot} == 64 ]] || fail 'snapshot missing'
}
query() { "$compiler" query "${common[@]}" --snapshot "$snapshot" --kind "$1" --id "$2" --depth 2 --limit 128 --bytes 65536; }
value() {
    for engine in native interpreter; do
        "$compiler" run main.vva --source-dir "$project" --library-dir "$library" --no-store --engine "$engine" > "$work/output" 2> "$work/error" || fail "value/$engine"
        [[ $(< "$work/output") == "$1" && ! -s $work/error ]] || fail "value/$engine output"
    done
}
edit() {
    "$compiler" edit "${common[@]}" --request "$work/request" > "$work/plan" 2> "$work/error" || fail 'checked edit'
    grep -Fq 'mode=apply' "$work/plan" || fail 'edit not applied'
}
cat > "$project/main.vva" <<'PROGRAM'
use std::hash::{Hash, Hasher};
use std::collections::hash_map::DefaultHasher;
#[derive(Hash, Debug, Default)] struct Key { value: i64 }
#[derive(Hash)] struct Wrapper<T> { value: T }
#[derive(Hash)] enum Choice<T> { Empty, Value(T) }
fn derive_hash_value<T: Hash>(value: &T) -> u64 { let mut state = DefaultHasher::new(); value.hash(&mut state); state.finish() }
fn amount() -> i64 { 41 }
fn main() -> i64 {
    assert_eq!(derive_hash_value(&Key { value: 42 }), derive_hash_value(&Wrapper { value: 42i64 }));
    assert!(derive_hash_value(&Choice::Value(42i64)) != derive_hash_value(&Choice::<i64>::Empty));
    amount()
}
PROGRAM
publish
value 41
for target in Key 'Wrapper<T>' 'Choice<T>'; do
    generated="<$target as std::hash::Hash>::hash"
    query meta "$generated" > "$work/meta"
    grep -Fq 'expansion=derive-hash source-projection=false' "$work/meta" || fail "generated metadata/$target"
    query text "$generated" > "$work/text"
    grep -Fq 'fact=text-unavailable' "$work/text" || fail "generated text/$target"
    query impls "${target%%<*}" > "$work/impls"
    grep -Fq 'Hash' "$work/impls" || fail "implementation/$target"
    cp "$project/main.vva" "$work/unchanged"
    printf '{"version":1,"operations":[{"op":"replace-body","id":"%s","source":"{}"}]}\n' "$generated" > "$work/request"
    if "$compiler" edit "${common[@]}" --request "$work/request" > "$work/plan" 2> "$work/error"; then fail "generated edit accepted/$target"; fi
    grep -Fq E_EDIT_GENERATED_SOURCE "$work/error" || fail "generated edit diagnostic/$target"
    cmp "$work/unchanged" "$project/main.vva" || fail 'generated refusal changed source'
    [[ ! -e $project/.velvalia-edit.pending ]] || fail 'generated refusal pending file'
done
cat > "$work/request" <<'REQUEST'
{"version":1,"operations":[{"op":"rename","id":"derive_hash_value","name":"derive_hash_renamed"}]}
REQUEST
edit
value 41
publish
cat > "$work/request" <<'REQUEST'
{"version":1,"operations":[{"op":"replace-body","id":"amount","source":"{ 42 }"}]}
REQUEST
edit
value 42
publish
cp "$project/main.vva" "$work/unchanged"
cat > "$work/request" <<'REQUEST'
{"version":1,"operations":[{"op":"replace-body","id":"amount","source":"{ unknown_value }"}]}
REQUEST
if "$compiler" edit "${common[@]}" --request "$work/request" > "$work/plan" 2> "$work/error"; then fail 'invalid replacement accepted'; fi
cmp "$work/unchanged" "$project/main.vva" || fail 'invalid replacement changed source'
[[ ! -e $project/.velvalia-edit.pending ]] || fail 'invalid replacement pending file'
value 42
sh tools/harness-closure.sh tests/fixtures/hash_origins.vva "$work/contracts" main.vva origins=semantic/origins
"$compiler" build main.vva --source-dir "$work/contracts" --library-dir "$library" --no-store -o "$work/contracts-image" > "$work/output" 2> "$work/error" || fail 'origin contract build'
"$work/contracts-image" > "$work/output" 2> "$work/error" || fail 'origin contract execution'
if [[ ${2:-} == --interpreter ]]; then
    "$compiler" run main.vva --source-dir "$work/contracts" --library-dir "$library" --engine interpreter --no-store > "$work/output" 2> "$work/error" || fail 'interpreted origin contracts'
fi
elapsed=$(awk -v ns="$(($(date +%s%N)-start))" 'BEGIN {printf "%.3f", ns/1000000000}')
printf 'ok derive-hash origins: three generated catalogs/edit refusals; checked rename/body/rollback; 37 independent malformed origins (%s s)\n' "$elapsed"
