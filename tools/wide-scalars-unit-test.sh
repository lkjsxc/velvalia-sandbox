#!/usr/bin/env bash
# Unit layout is independently authenticated, including unused appended types.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -le 1 ]] || { printf 'usage: %s [COMPILER]\n' "$0" >&2; exit 2; }
compiler=$(realpath "${1:-target/velvalia}")
mkdir -p target
work=$(mktemp -d "$PWD/target/wide-units.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for log in "$work"/*.err; do
            [[ ! -s $log ]] || tail -n 20 "$log" >&2
        done
    fi
    if [[ ${VELVALIA_WIDE_UNITS_KEEP:-0} == 1 ]]; then
        printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'wide-units: %s\n' "$*" >&2; exit 1; }
cp "$compiler" "$work/compiler"
compiler=$work/compiler
head -c 32 /dev/urandom > "$work/key"
for specimen in narrow wide; do
    mkdir "$work/$specimen" "$work/$specimen-store"
    cat > "$work/$specimen/units.vva" <<'SOURCE'
const UNITS: &[&str] = &["base=base.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=base"];
const ENTRY: &str = "app::main";
SOURCE
done
# Neither source mentions a wide type. Unit claims must still authenticate all
# appended library primitive types without inventing a one-register wide ABI.
cat > "$work/narrow/base.vva" <<'SOURCE'
pub fn advance(value: u64) -> u64 { value + 1u64 }
SOURCE
cat > "$work/narrow/app.vva" <<'SOURCE'
pub fn main(mut out: Stdout) -> u64 {
    let answer = crate::base::advance(41u64);
    assert_eq!(answer, 42u64);
    out.write(format!("narrow {}\n", answer).as_bytes());
    answer
}
SOURCE
printf 'narrow 42\n' > "$work/narrow.expected"
cat > "$work/wide/base.vva" <<'SOURCE'
#[derive(Clone, Copy)]
pub struct Packed { pub before: u8, pub unsigned: u128, pub signed: i128, pub after: u16 }
pub fn make() -> Packed {
    Packed { before: 7u8, unsigned: 340282366920938463463374607431768211455u128,
        signed: -170141183460469231731687303715884105728i128, after: 65535u16 }
}
pub fn roundtrip(value: Packed) -> Packed { value }
pub fn unsigned(value: u128) -> u128 { value }
pub fn signed(value: i128) -> i128 { value }
pub fn replace(values: &mut [u128; 3], value: u128) { values[1] = value; }
SOURCE
cat > "$work/wide/app.vva" <<'SOURCE'
pub fn main(mut out: Stdout) -> u128 {
    let packed = crate::base::roundtrip(crate::base::make());
    let unsigned = crate::base::unsigned(packed.unsigned);
    let signed = crate::base::signed(packed.signed);
    assert_eq!(packed.before, 7u8); assert_eq!(packed.after, 65535u16);
    assert_eq!(unsigned, 340282366920938463463374607431768211455u128);
    assert_eq!(signed, -170141183460469231731687303715884105728i128);
    let mut values = [0u128; 3];
    crate::base::replace(&mut values, unsigned);
    assert_eq!(values[0], 0u128); assert_eq!(values[1], unsigned); assert_eq!(values[2], 0u128);
    out.write(format!("wide {} {}\n", unsigned, signed).as_bytes());
    unsigned
}
SOURCE
printf 'wide 340282366920938463463374607431768211455 -170141183460469231731687303715884105728\n' > "$work/wide.expected"
for specimen in narrow wide; do
    for phase in cold warm; do
        "$compiler" build-units units.vva --source-dir "$work/$specimen" --library-dir "$PWD/library" \
            --store "$work/$specimen-store" --store-key "$work/key" --grant out --stats \
            -o "$work/$specimen-$phase" > "$work/$specimen-$phase.out" 2> "$work/$specimen-$phase.err" \
            || fail "$specimen/$phase unit build"
        "$work/$specimen-$phase" > "$work/$specimen-$phase.actual" 2> "$work/$specimen-$phase.run.err" \
            || fail "$specimen/$phase execution"
        [[ ! -s $work/$specimen-$phase.run.err ]] || fail "$specimen/$phase unexpected stderr"
        cmp "$work/$specimen.expected" "$work/$specimen-$phase.actual" || fail "$specimen/$phase value"
    done
    grep -Fq 'checked=2 reused=0' "$work/$specimen-cold.out" || fail "$specimen cold check accounting"
    grep -Fq 'checked=0 reused=2 emitted=0' "$work/$specimen-warm.out" || fail "$specimen warm object reuse"
    cmp "$work/$specimen-cold" "$work/$specimen-warm" || fail "$specimen warm image changed"
done
printf 'ok wide-units: narrow appended types and wide signed/unsigned ABI, mixed-width aggregate fields and array mutation; four cold/warm builds\n'
