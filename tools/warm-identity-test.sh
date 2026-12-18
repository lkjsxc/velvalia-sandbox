#!/usr/bin/env bash
# Located IR and independently checked bodies after a width-only edit;
# declaration-relative closure labels after a preceding arena shift.
set -euo pipefail
cd "$(dirname "$0")/.."
C=$(realpath "${1:-target/velvalia}")
W=$(mktemp -d "$PWD/target/warm-identity-test.XXXXXX")
trap 'rm -rf "$W"' EXIT
umask 077
head -c 32 /dev/urandom > "$W/key"
mkdir "$W/store"
cd "$W"
field() { sed -n "s/^VELVALIA_STATS .*\"$2\":\([0-9][0-9]*\).*/\1/p" "$1"; }
for variant in base width header line; do
    value=1
    visibility=
    extra=
    case "$variant" in
        width) value=123 ;;
        header) value=123; visibility="pub " ;;
        line) value=123; visibility="pub "; extra=$'\n' ;;
    esac
    cat > main.vva <<SOURCE
${visibility}fn value() -> i64 {
    ${value}i64${extra}
}
fn peer() -> i64 { 5i64 }
pub fn probe() -> i64 { value() + peer() }
SOURCE
    "$C" ir main.vva --store "$W/store" --store-key "$W/key" --stats -o warm.vvair >"$variant.out" 2>"$variant.log"
    "$C" ir main.vva --no-store -o cold.vvair >"$variant.cold.out" 2>"$variant.cold.log"
    cmp warm.vvair cold.vvair
    cmp "$variant.out" "$variant.cold.out"
    grep -v '^VELVALIA_' "$variant.log" > "$variant.diag" || true
    cmp "$variant.diag" "$variant.cold.log"
    if [[ "$variant" == width ]]; then
        [[ $(field "$variant.log" front_definitions) == 1 ]]
        [[ $(field "$variant.log" front_functions) == 1 ]]
        (( $(field "$variant.log" checked_reused) == 0 ))
        (( $(field "$variant.log" checked_rechecked) == $(field "$variant.log" ir_functions) ))
        for engine in native interpreter; do
            "$C" run warm.vvair --entry probe --engine "$engine" --no-store >"$engine.value"
            [[ $(cat "$engine.value") == 128 ]]
        done
    elif [[ "$variant" != base ]]; then
        [[ $(field "$variant.log" front_reused) == 0 ]]
    fi
    printf 'ok width %s: exact ordinary IR and diagnostics\n' "$variant"
done
for variant in base shifted; do
    extra=
    if [[ "$variant" == shifted ]]; then extra='let unused = 4i64;'; fi
    cat > main.vva <<SOURCE
fn before() -> i64 {
    $extra
    1i64
}
fn after() -> i64 {
    let offset = 2i64;
    let add = |value: i64| value + offset;
    add(3i64)
}
pub fn probe() -> i64 { before() + after() }
SOURCE
    "$C" ir main.vva --no-store -o "$variant.vvair"
    grep -E '^(type|fn) "\$closure:' "$variant.vvair" |
        sed -E 's/^((type|fn) "[^"]+").*/\1/' > "$variant.names"
    [[ -s "$variant.names" ]]
    for engine in native interpreter; do
        "$C" run "$variant.vvair" --entry probe --engine "$engine" --no-store >"$variant-$engine.value"
        [[ $(cat "$variant-$engine.value") == 6 ]]
    done
done
cmp base.names shifted.names
printf 'ok declaration-relative closure labels and both engines\n'
