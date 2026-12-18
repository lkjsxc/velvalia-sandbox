#!/usr/bin/env bash
# Stable non-authorizing item IDs across roots, library growth and expansions.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -le 2 ]] || { printf 'usage: %s [compiler [baseline-compiler]]\n' "$0" >&2; exit 2; }
compiler=$(realpath "${1:-target/velvalia}")
baseline=${2:-}
[[ -z $baseline ]] || baseline=$(realpath "$baseline")
mkdir -p target
work=$(mktemp -d "$PWD/target/census-identity.XXXXXX")
cleanup() {
    local status=$?
    if ((status)); then
        tail -n 20 "$work/error" "$work/verifier-error" 2>/dev/null >&2 || :
        printf 'census identity fixtures: %s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
fail() { printf 'census-identity: %s\n' "$*" >&2; exit 1; }
mkdir "$work/root-a" "$work/root-b" "$work/mounts" "$work/providers" "$work/namespace"
cp -a library "$work/library"
library=$work/library
for root in root-a root-b mounts providers; do cp tests/fixtures/census_identity/shared.vva "$work/$root/shared.vva"; done
cp tests/fixtures/census_identity/namespace.vva "$work/namespace/lib.vva"
cat > "$work/root-a/main.vva" <<'CASE'
mod shared;
fn probe() -> i64 { shared::first() + shared::second() }
CASE
cat > "$work/root-b/main.vva" <<'CASE'
fn unrelated() -> i64 { 99 }
macro_rules! unrelated_pair { () => { fn extra() -> i64 { 1 } fn more() -> i64 { 2 } }; }
unrelated_pair!();
mod shared;
fn probe() -> i64 { shared::first() + shared::second() }
CASE
cp "$work/root-a/main.vva" "$work/providers/main.vva"
cat > "$work/mounts/main.vva" <<'CASE'
mod shared;
mod shared;
fn probe() -> i64 { 42 }
CASE
"${baseline:-$compiler}" build tests/fixtures/census_identity_verify.vva --library-dir "$library" --no-store \
    -o "$work/verify" > "$work/output" 2> "$work/verifier-error" || fail 'independent verifier build'
inventories=0
capture() {
    local producer=$1 root=$2 label=$3 mode=$4 kind=$5 path=$6 status=0
    shift 6
    (cd "$work/$root"; "$producer" check "$@" --debug-assertions "$mode" --no-store) \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "$label/$mode did not retain refusal"
    grep -Fq 'E_UNSUPPORTED unsupported construct: unsafe' "$work/error" || fail 'lost unsafe cause'
    cp "$work/error" "$work/$label-$mode.raw"
    "$work/verify" "$kind" "$path" < "$work/error" > "$work/$label-$mode.ids" \
        2> "$work/verifier-error" || fail "$label/$mode identity oracle"
    inventories=$((inventories + 1))
}
cp "$library/lib.vva" "$work/library-before"
for phase in before grown restored source-grown; do
    kind=shared
    if [[ $phase == grown ]]; then
        printf '\npub fn __census_unrelated_library() -> i64 { 123i64 }\n' >> "$library/lib.vva"
    elif [[ $phase == restored ]]; then cp "$work/library-before" "$library/lib.vva"
    elif [[ $phase == source-grown ]]; then
        kind=source-grown
        for root in root-a root-b; do
            printf 'pub fn unrelated_tail() -> i64 { 99i64 }\n' >> "$work/$root/shared.vva"
        done
    fi
    for mode in off on; do
        for root in root-a root-b; do
            capture "$compiler" "$root" "$root-$phase" "$mode" "$kind" ./shared.vva \
                main.vva --source-dir . --library-dir "$library"
            if [[ $root != root-a || $phase != before ]]; then
                cmp "$work/root-a-before-$mode.ids" "$work/$root-$phase-$mode.ids" || fail 'root/library growth renamed an item or dependency'
            fi
        done
    done
done
cmp "$work/library-before" "$library/lib.vva" || fail 'library restoration'
for mode in off on; do
    capture "$compiler" mounts mounts "$mode" mounts ./shared.vva main.vva --source-dir . --library-dir "$library"
    capture "$compiler" providers providers "$mode" providers ./shared.vva main.vva --source-dir . --library-dir "$library" \
        --macro-provider mount:mount=shared.vva
    for source in none shared; do
        flags=(--no-library)
        [[ $source != shared ]] || flags=(--library-dir "$work/namespace")
        capture "$compiler" namespace "namespace-$source" "$mode" namespace "$work/namespace/lib.vva" \
            lib.vva --source-dir "$work/namespace" "${flags[@]}"
    done
    cmp "$work/namespace-none-$mode.ids" "$work/namespace-shared-$mode.ids" || fail 'library/user namespace collision'
done
# Reject a corrupted identity even when both the row and its references change.
for expression in 's/#item=0/#item=999/g' 's/#item=1/#item=0/g'; do
    sed "$expression" "$work/root-a-before-off.raw" > "$work/mutant"
    if "$work/verify" shared ./shared.vva < "$work/mutant" > "$work/output" 2> "$work/verifier-error"; then
        fail 'identity mutant escaped independent oracle'
    fi
done
if [[ -n $baseline ]]; then
    status=0
    (cd "$work/root-a"; "$baseline" check main.vva --source-dir . --library-dir "$library" --no-store) \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail 'baseline source refusal'
    if "$work/verify" source-grown ./shared.vva < "$work/error" > "$work/output" 2> "$work/verifier-error"; then
        fail 'old global identity unexpectedly passed'
    fi
    status=0
    (cd "$work/namespace"; "$baseline" check lib.vva --source-dir "$work/namespace" --library-dir "$work/namespace" --no-store) \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail 'baseline namespace refusal'
    if "$work/verify" namespace "$work/namespace/lib.vva" < "$work/error" > "$work/output" 2> "$work/verifier-error"; then
        fail 'old cross-namespace identity unexpectedly passed'
    fi
fi
printf 'ok census-identity: %s inventories, both configurations, two roots, library growth/restoration, same-file growth, macro/derive/bodyless siblings, repeated mounts, distinct provider dependencies, library namespace, cross-file dependency IDs, two oracle mutants\n' "$inventories"
