#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { printf 'usage: %s COMPILER\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
mkdir -p target
work=$(mktemp -d "$PWD/target/f32-test.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
for mode in off on; do
    "$compiler" test tests/conformance/f32 --library-dir library --debug-assertions "$mode" --jobs 1 --no-store
done
"$compiler" test tests/fixtures/f32/ir --jobs 1 --no-store
for input in tests/fixtures/f32/ir/reject-*.vvair; do
    case "${input##*/}" in
        reject-bit-width.vvair) reason='floating bitcast signature differs' ;;
        reject-nan.vvair) reason='NaN literal must use the canonical representation' ;;
        reject-width.vvair) reason='float bit pattern exceeds f32 width' ;;
        *) exit 1 ;;
    esac
    status=0
    "$compiler" run "$input" --unchecked-ir --engine interpreter --no-store \
        > "$work/unchecked.out" 2> "$work/unchecked.err" || status=$?
    [[ $status == 1 && ! -s $work/unchecked.out ]]
    grep -Fq "M_INVALID_IR $reason" "$work/unchecked.err"
done

# The interpreter validates every store against the declared type. Scalar bits
# take their own path there (src/interpreter.vva valid_bits), so each scalar
# kind needs a refused out-of-range store and an accepted edge twin.
while read -r name ty value; do
    cat > "$work/$name.vvair" <<IR
velvalia-ir 1
type "()" unit
type bool bool
type u8 int 8 unsigned
type char char
type i8 int 8 signed
type i64 int 64 signed
type f32 f32
fn main 0 5
local stored $ty let
local result 5 let
@1 int 0 $value
@2 drop 0
@3 int 1 7
@4 return 1
endfn
IR
    status=0
    "$compiler" run "$work/$name.vvair" --unchecked-ir --engine interpreter --no-store \
        > "$work/store.out" 2> "$work/store.err" || status=$?
    case $name in
        reject-*)
            [[ $status == 1 && ! -s $work/store.out ]] &&
                grep -Fxq "$work/$name.vvair:12: M_INVALID_IR value does not inhabit its declared type" "$work/store.err" ||
                { printf 'f32-test: scalar store %s was not refused as invalid\n' "$name" >&2; cat "$work/store.err" >&2; exit 1; } ;;
        *)
            [[ $status == 0 && $(< "$work/store.out") == 7 ]] ||
                { printf 'f32-test: scalar store %s was not accepted\n' "$name" >&2; cat "$work/store.err" >&2; exit 1; } ;;
    esac
done <<'CASES'
reject-bool 1 2
accept-bool 1 1
reject-u8 2 256
accept-u8 2 255
reject-char 3 55296
accept-char 3 1114111
reject-i8 4 128
accept-i8 4 127
reject-f32 6 4294967296
accept-f32 6 4294967295
CASES

mkdir "$work/src" "$work/store"
head -c 32 /dev/urandom > "$work/key"
cat > "$work/src/units.vva" <<'SOURCE'
const UNITS: &[&str] = &["base=base.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=base"];
const ENTRY: &str = "app::main";
SOURCE
cat > "$work/src/base.vva" <<'SOURCE'
pub struct Packet { pub before: u8, pub value: f32, pub after: u8 }
pub fn filter(input: Packet) -> Packet { input }
pub fn replace(value: &mut f32, replacement: f32) { *value = replacement; }
SOURCE
cat > "$work/src/app.vva" <<'SOURCE'
use crate::base::{Packet, filter, replace};
pub fn main(mut out: Stdout) -> f32 {
    let mut packet = filter(Packet { before: 1, value: 1.0, after: 2 });
    replace(&mut packet.value, f32::from_bits(0xffa04020));
    out.write(format!("{:08x} {} {}\n", packet.value.to_bits(), packet.before, packet.after).as_bytes());
    packet.value
}
SOURCE
printf 'ffa04020 1 2\n' > "$work/expected"
for phase in cold warm; do
    "$compiler" build-units units.vva --source-dir "$work/src" --library-dir library \
        --store "$work/store" --store-key "$work/key" --grant out -o "$work/$phase" > "$work/$phase.stats"
    "$work/$phase" > "$work/$phase.out"
    cmp "$work/expected" "$work/$phase.out"
done
cmp "$work/cold" "$work/warm"
grep -Fq 'checked=2 reused=0' "$work/cold.stats"
grep -Fq 'checked=0 reused=2' "$work/warm.stats"
printf 'ok f32 checked IR, scalar store validation and authenticated unit storage\n'
