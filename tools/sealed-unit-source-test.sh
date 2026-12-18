#!/usr/bin/env bash
# Source emission, ordinary manifest admission, exact reuse, and a changed by-value ABI.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
mkdir -p target
work=$(mktemp -d "$PWD/target/sealed-source.XXXXXX")
trap 'rm -rf "$work"' EXIT
umask 077
mkdir "$work/src" "$work/store" "$work/fresh" "$work/check-store"
head -c 32 /dev/urandom > "$work/key"
cat > "$work/src/types.vva" <<'VVA'
pub struct Private { value: i64 }
#[derive(Clone)] pub struct Derived { value: Vec<i64> }
#[derive(Clone)] pub sealed struct SealedDerived { value: Vec<i64> }
pub struct Mixed { pub value: i64, word: i64 }
pub struct Empty;
pub struct Wrap<T> { value: T }
pub sealed enum Hidden { Ready(i64), Gone }
pub sealed struct Explicit { pub value: i64 }
pub linear struct Pending { payload: Vec<i64> }
pub fn probe() -> i64 {
    let x = Wrap { value: 42i64 };
    x.value
}
VVA
"$compiler" ir types.vva --source-dir "$work/src" --library-dir library -o "$work/types.vvair"
grep -Eq '^type "Private" struct move' "$work/types.vvair"
grep -Eq '^type "Derived" struct move' "$work/types.vvair"
grep -Eq '^type "SealedDerived" struct sealed move' "$work/types.vvair"
grep -Eq '^type "Explicit" struct sealed move' "$work/types.vvair"
grep -Eq '^type "Hidden" enum sealed move' "$work/types.vvair"
grep -Eq '^type "Pending" struct consume' "$work/types.vvair"
grep -Eq '^type "Mixed" struct move' "$work/types.vvair"
grep -Eq '^type "Empty" struct move' "$work/types.vvair"
grep -Eq '^type "Wrap[^"]*" struct move' "$work/types.vvair"
# The bounded owned-family rule admits a sealed one-field generic struct.
cat > "$work/src/generic.vva" <<'VVA'
pub sealed struct Item<T> { value: T }
impl<T> Item<T> {
    pub fn make(value: T) -> Self { Item { value: value } }
    pub fn take(value: Self) -> T { value.value }
}
pub fn main() -> i64 { Item::<i64>::take(Item::<i64>::make(42i64)) }
VVA
"$compiler" check generic.vva --source-dir "$work/src" --library-dir library
[[ $("$compiler" run generic.vva --source-dir "$work/src" --library-dir library --engine interpreter) == 42 ]]
# Generic enums remain outside this package rule; preserve that refusal.
cat > "$work/src/generic.vva" <<'VVA'
pub sealed enum Item<T> { Full(T) }
pub fn make<T>(value: T) -> Item<T> { Item::Full(value) }
pub fn main() { drop(make(42i64)); }
VVA
if "$compiler" check generic.vva --source-dir "$work/src" --library-dir library > "$work/generic.log" 2>&1; then exit 1; fi
grep -q 'E_SEAL.*sealed generic enums' "$work/generic.log"

# A concrete derive first called by a client links to the owner. Local members
# of RangeInclusive use the ordinary nominal rule despite its package shape.
derive_fixture=tests/fixtures/sealed-derive-units
mkdir "$work/derive" "$work/derive-parent"
for file in owner app units; do
    cp "$derive_fixture/$file.vva" "$work/derive/$file.vva"
    sed 's/ sealed struct / struct /g' "$derive_fixture/$file.vva" > "$work/derive-parent/$file.vva"
done
derive_store=(--store "$work/store" --store-key "$work/key")
"$compiler" build-units units.vva --source-dir "$work/derive" --library-dir library \
    "${derive_store[@]}" --grant out -o "$work/derive-image"
[[ $("$work/derive-image") == 42 ]]
"$compiler" certificate units.vva --against units.vva --unit-builds \
    --source-dir "$work/derive" --against-source-dir "$work/derive-parent" \
    --library-dir library --against-library-dir library "${derive_store[@]}" \
    --format json --limit 100000 > "$work/derive.json"
jq -e --arg clone 'ir:$builtin:clone<owner::Item>' '
    .counts.omitted == 0 and
    any(.changes[]; .kind == "instance" and .identity == $clone and .unit == "owner"
        and .before == "absent" and .after != "absent") and
    any(.changes[]; .kind == "instance" and .identity == $clone and .unit == "app"
        and .before != "absent" and .after == "absent") and
    any(.changes[]; .kind == "type-identity" and .identity == "ir:type:owner::RangeInclusive<i64>"
        and .unit == "owner" and .after != "absent")
' "$work/derive.json" >/dev/null

cp "$derive_fixture/app-client-derive.vva" "$work/derive/app.vva"
if "$compiler" check-units units.vva --source-dir "$work/derive" --library-dir library \
    "${derive_store[@]}" > "$work/derive-refusal.log" 2>&1; then
    echo 'client-specialized sealed derive unexpectedly accepted' >&2; exit 1
fi
grep -Eq 'app\.vva:[0-9]+:[0-9]+: E_SEAL only the defining unit may access a sealed representation.*RangeInclusive.*emitted in unit app' \
    "$work/derive-refusal.log" || { cat "$work/derive-refusal.log" >&2; exit 1; }


cat > "$work/src/units.vva" <<'VVA'
const UNITS: &[&str] = &["even=even.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=even"];
const ENTRY: &str = "app::emit";
VVA
cat > "$work/src/even.vva" <<'VVA'
pub sealed struct Even { value: i64 }
impl Even {
    pub fn make(value: i64) -> Option<Even> {
        if value % 2 == 0 { Some(Even { value }) } else { None }
    }
    pub fn half(e: &Even) -> i64 { e.value / 2 }
    pub fn value(e: &Even) -> i64 { e.value }
}
pub fn make(value: i64) -> Option<Even> { Even::make(value) }
pub fn half(e: &Even) -> i64 { Even::half(e) }
pub fn value(e: &Even) -> i64 { Even::value(e) }
VVA
cat > "$work/src/app.vva" <<'VVA'
use crate::even::{Even, half, make, value};
fn pass(e: Even) -> Even { e }
pub fn main() -> i64 {
    match make(84i64) {
        Some(e) => { let e = pass(e); half(&e) * 2 - value(&e) + 42 }
        None => 0,
    }
}
pub fn emit(mut out: Stdout) {
    let value = main();
    out.write(format!("{value}\n").as_bytes());
}
VVA
run() {
    local phase=$1 store=$2
    case "$phase" in
        cold|unchanged|same-layout|by-value|changed-layout)
            "$compiler" check-units units.vva --source-dir "$work/src" --library-dir library \
                --store "$work/check-store" --store-key "$work/key" --stats > "$work/check-$phase.log" 2>&1 || { cat "$work/check-$phase.log" >&2; return 1; }
            printf 'check-only %s ' "$phase"
            grep '^VELVALIA_UNITS ' "$work/check-$phase.log"
            ;;
    esac
    "$compiler" build-units units.vva --source-dir "$work/src" --library-dir library \
        --store "$store" --store-key "$work/key" --grant out -o "$work/image" --stats > "$work/$phase.log" 2>&1 || { cat "$work/$phase.log" >&2; return 1; }
    [[ $("$work/image") == 42 ]]
    printf '%s ' "$phase"
    grep '^VELVALIA_UNITS ' "$work/$phase.log"
    case "$phase" in
        by-value|changed-layout|changed-layout-cold)
            awk -v phase="$phase" '/^VELVALIA_UNIT_DETAIL name=app / {
                for (i=1; i<=NF; ++i) if ($i ~ /^object_code_bytes=/) print phase, "app", $i
            }' "$work/$phase.log"
            ;;
    esac
}
# Counters distinguish checking a body from materializing its native object.
# Read the per-unit receipt as well: an aggregate hit alone cannot identify the client.
field() {
    awk -v name="name=$2" -v key="$3=" '
        $1 == "VELVALIA_UNIT_DETAIL" && $2 == name {
            for (i=3; i<=NF; ++i) if (index($i, key) == 1) { print substr($i, length(key)+1); found++ }
        }
        END { if (found != 1) exit 1 }
    ' "$work/$1.log"
}
expect() {
    local phase=$1 checked=$2 reused=$3 emitted=$4 disposition=$5
    grep -Fqx "VELVALIA_UNITS checked=$checked reused=$reused emitted=$emitted total=2" "$work/$phase.log" ||
        { cat "$work/$phase.log" >&2; return 1; }
    [[ $(field "$phase" app disposition) == "$disposition" ]]
    if [[ $phase != check-* ]]; then
        [[ $(field "$phase" app object) =~ ^[0-9a-f]{64}$ ]]
        [[ $(field "$phase" app object_key) =~ ^[0-9a-f]{64}$ ]]
        (( $(field "$phase" app object_code_bytes) > 0 ))
    fi
    if [[ $disposition == reused ]]; then
        [[ $(field "$phase" app checked_bodies) == 0 ]]
    else
        (( $(field "$phase" app checked_bodies) > 0 ))
    fi
}
# A check-only store contains both semantic admissions and no native objects.
mkdir "$work/check-then-build"
"$compiler" check-units units.vva --source-dir "$work/src" --library-dir library \
    --store "$work/check-then-build" --store-key "$work/key" --stats > "$work/check-no-objects.log" 2>&1 ||
    { cat "$work/check-no-objects.log" >&2; exit 1; }
expect check-no-objects 2 0 0 checked
run materialize "$work/check-then-build"
expect materialize 0 2 2 reused
[[ $(field materialize even disposition) == reused ]]
[[ $(field materialize even checked_bodies) == 0 ]]
run cold "$work/store"
expect cold 2 0 2 checked
expect check-cold 2 0 0 checked
run unchanged "$work/store"
expect unchanged 0 2 0 reused
expect check-unchanged 0 2 0 reused
# P3: replace the stored even value with its half, keeping the ABI and client.
cat > "$work/src/even.vva" <<'VVA'
pub sealed struct Even { half: i64 }
impl Even {
    pub fn make(value: i64) -> Option<Even> {
        if value % 2 == 0 { Some(Even { half: value / 2 }) } else { None }
    }
    pub fn half(e: &Even) -> i64 { e.half }
    pub fn value(e: &Even) -> i64 { e.half * 2 }
}
pub fn make(value: i64) -> Option<Even> { Even::make(value) }
pub fn half(e: &Even) -> i64 { Even::half(e) }
pub fn value(e: &Even) -> i64 { Even::value(e) }
VVA
run same-layout "$work/store"
expect same-layout 1 1 1 reused
expect check-same-layout 1 1 0 reused
[[ $(field cold app object_key) == "$(field same-layout app object_key)" ]]
[[ $(field cold app object) == "$(field same-layout app object)" ]]
[[ $(field cold even object) != "$(field same-layout even object)" ]]
cp "$work/image" "$work/p3-image"
mkdir "$work/p3-fresh"
run same-layout-cold "$work/p3-fresh"
expect same-layout-cold 2 0 2 checked
cmp "$work/p3-image" "$work/image"
# R2-P13's by-value client and both provider representations. The stdout adapter
# makes the linked result observable in a standalone Linux image.
cat > "$work/src/app.vva" <<'VVA'
use crate::even::Even;
fn pass(even: Even) -> Even { even }
pub fn main() -> i64 {
    let even = pass(crate::even::make(21i64));
    crate::even::read(&even)
}
pub fn emit(mut out: Stdout) {
    let value = main();
    out.write(format!("{value}\n").as_bytes());
}
VVA
cat > "$work/src/even.vva" <<'VVA'
pub sealed struct Even { value: i64 }
impl Even {
    pub fn make(half: i64) -> Even { Even { value: half + half } }
    pub fn read(even: &Even) -> i64 { even.value }
}
pub fn make(half: i64) -> Even { Even::make(half) }
pub fn read(even: &Even) -> i64 { Even::read(even) }
VVA
run by-value "$work/store"
expect by-value 2 0 2 checked
expect check-by-value 2 0 0 checked
cat > "$work/src/even.vva" <<'VVA'
pub sealed struct Even { half: i64, spare: i64 }
impl Even {
    pub fn make(half: i64) -> Even { Even { half: half, spare: 0i64 } }
    pub fn read(even: &Even) -> i64 { even.half + even.half }
}
pub fn make(half: i64) -> Even { Even::make(half) }
pub fn read(even: &Even) -> i64 { Even::read(even) }
VVA
run changed-layout "$work/store"
expect changed-layout 1 1 2 reused
expect check-changed-layout 1 1 0 reused
[[ $(field changed-layout app object_key) != "$(field by-value app object_key)" ]]
[[ $(field changed-layout app object) != "$(field by-value app object)" ]]
[[ $(field changed-layout app object_code_bytes) != "$(field by-value app object_code_bytes)" ]]
cp "$work/image" "$work/warm-image"
run changed-layout-cold "$work/fresh"
expect changed-layout-cold 2 0 2 checked
for key in object_key object object_code_bytes; do
    [[ $(field changed-layout app "$key") == "$(field changed-layout-cold app "$key")" ]]
done
cmp "$work/warm-image" "$work/image"
# Put the old one-word caller object at the new filename. A valid envelope for
# another native key cannot authorize the stale frame or its relocation table.
old_object=("$work/store"/unit-native-3-*-"$(field by-value app object_key)")
new_object=("$work/store"/unit-native-3-*-"$(field changed-layout app object_key)")
[[ ${#old_object[@]} == 1 && -f ${old_object[0]} && ${#new_object[@]} == 1 && -f ${new_object[0]} ]]
cp "${old_object[0]}" "${new_object[0]}"
run stale-native-object "$work/store"
grep -Eq '^VELVALIA_UNITS .* emitted=1 total=2$' "$work/stale-native-object.log"
[[ $(field stale-native-object app object) == "$(field changed-layout-cold app object)" ]]
cmp "$work/warm-image" "$work/image"
echo 'ok sealed unit source and native layouts'


# Ordinary templates can be instantiated in the dependent. Test each
# template separately so a declaration-site refusal cannot mask its peer.
cat > "$work/even-template-base.vva" <<'VVA'
pub struct Even { value: i64 }
impl Even {
    pub fn make(half: i64) -> Even { Even { value: half + half } }
}
pub fn make(half: i64) -> Even { Even::make(half) }
VVA
for choice in scaled map; do
    cp "$work/even-template-base.vva" "$work/src/even.vva"
    case "$choice" in
        scaled)
            call='crate::even::scaled(&even, 7u8)'
            cat >> "$work/src/even.vva" <<'VVA'
pub fn scaled<T>(even: &Even, _tag: T) -> i64 { even.value }
VVA
            ;;
        map)
            call='even.map(|word: i64| -> i64 { word })'
            cat >> "$work/src/even.vva" <<'VVA'
impl Even {
    pub fn map<F: Fn(i64) -> i64>(&self, f: F) -> i64 { f(self.value) }
}
VVA
            ;;
    esac
    cat > "$work/src/app.vva" <<VVA
pub fn emit(mut out: Stdout) {
    let even = crate::even::make(21i64);
    let value = $call;
    out.write(format!("{value}\n").as_bytes());
}
VVA
    run "ordinary-$choice" "$work/store"
    sed -i '1s/^pub struct /pub sealed struct /' "$work/src/even.vva"
    if "$compiler" check-units units.vva --source-dir "$work/src" --library-dir library \
        --store "$work/store" --store-key "$work/key" > "$work/refusal.log" 2>&1; then exit 1; fi
    grep -Eq "even.vva:[0-9]+:[0-9]+: E_SEAL .*$choice" "$work/refusal.log" || { cat "$work/refusal.log" >&2; exit 1; }
done
# A generic body can call an owner-defined operation on the sealed value.
cat > "$work/src/even.vva" <<'VVA'
pub sealed struct Even { value: i64 }
pub fn make(half: i64) -> Even { Even::make(half) }
pub fn value(e: &Even) -> i64 { Even::value(e) }
impl Even {
    pub fn make(half: i64) -> Even { Even { value: half + half } }
    pub fn value(e: &Even) -> i64 { e.value }
    pub fn map<F: Fn(i64) -> i64>(&self, f: F) -> i64 { f(value(self)) }
}
VVA
run sealed-template-export "$work/store"

# Demand an owner-only diagnostic even when no consumer instantiates anything.
cat > "$work/src/units.vva" <<'VVA'
const UNITS: &[&str] = &["even=even.vva"];
const DEPENDS: &[&str] = &[];
const ENTRY: &str = "even::main";
VVA
cat > "$work/src/even.vva" <<'VVA'
pub linear struct Pending { payload: Vec<i64> }
pub fn finish<T>(token: Pending, _tag: T) -> Vec<i64> { token.payload }
pub fn main() {}
VVA
if "$compiler" check-units units.vva --source-dir "$work/src" --library-dir library \
    --store "$work/store" --store-key "$work/key" > "$work/refusal.log" 2>&1; then exit 1; fi
grep -Eq 'even.vva:2:[0-9]+: E_SEAL .*finish' "$work/refusal.log" || { cat "$work/refusal.log" >&2; exit 1; }
echo 'ok ordinary generic owners, opaque generic calls and owner-site diagnostics'

cat > "$work/src/even.vva" <<'VVA'
pub sealed struct Even { value: i64 }
impl Even {
    pub fn make() -> Even { Even { value: 42i64 } }
    pub fn read(e: &Even) -> i64 { e.value }
}
pub fn sibling(e: &Even) -> i64 { Even::read(e) }
pub fn main(mut out: Stdout) {
    let value = sibling(&Even::make());
    out.write(format!("{value}\n").as_bytes());
}
VVA
build_member() {
    "$compiler" build-units units.vva --source-dir "$work/src" --library-dir library \
        --store "$1" --store-key "$work/key" --grant out -o "$work/member-image" --stats
}
mkdir "$work/member-warm" "$work/member-cold"
build_member "$work/member-warm"
build_member "$work/member-warm" > "$work/member.log"
grep -F 'checked=0 reused=1 emitted=0' "$work/member.log"
[[ $("$work/member-image") == 42 ]]
cp "$work/member-image" "$work/member-good"
sed -i 's/{ e.value }/{ 42i64 }/;s/{ Even::read(e) }/{ e.value }/' "$work/src/even.vva"
for state in warm cold; do
    if build_member "$work/member-$state" > "$work/member.log" 2>&1; then exit 1; fi
    grep -E 'even.vva:6:[0-9]+: E_SEAL .*member of .*Even.*sibling' "$work/member.log" || { cat "$work/member.log" >&2; exit 1; }
    cmp "$work/member-good" "$work/member-image"
done
bash tools/opaque-unit-contract-test.sh "$compiler" "${2:-}"
