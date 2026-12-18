#!/usr/bin/env bash
# Real loader/cache controls: exact bytes, configuration, includes, discovery,
# topology changes, refusal replay, and authenticated corruption.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
unset VELVALIA_STORE VELVALIA_STORE_KEY
umask 077
mkdir -p target
work=$(mktemp -d "$PWD/target/parse-cache.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
mkdir "$work/source" "$work/store"
head -c 32 /dev/urandom > "$work/key"
source="$work/source"
args=(main.vva --source-dir "$source" --no-library)
reuse=(--store "$work/store" --store-key "$work/key")
fail() { printf 'parse-cache: %s\n' "$*" >&2; cat "$work"/*.err >&2; exit 1; }
cat > "$source/main.vva" <<'VVA'
mod leaf;
mod peer;
#[cfg(debug_assertions)] const EXTRA: i64 = 1;
#[cfg(not(debug_assertions))] const EXTRA: i64 = 2;
fn main() -> i64 { leaf::value() + peer::value() + include_bytes!("data.bin")[0] as i64 + EXTRA }
VVA
cat > "$source/leaf.vva" <<'VVA'
macro_rules! answer { () => { 30 }; }
pub fn value() -> i64 { answer!() }
VVA
cat > "$source/peer.vva" <<'VVA'
pub fn value() -> i64 { 10 }
VVA
printf '\001' > "$source/data.bin"
cp "$source/leaf.vva" "$work/leaf.base"
stat_value() {
    sed -n "s/^VELVALIA_STATS .*\"$2\":\([0-9][0-9]*\)[,}].*/\1/p" "$work/$1.err"
}
export_pair() {
    local label=$1
    shift
    "$compiler" ir "${args[@]}" "${reuse[@]}" --stats "$@" -o "$work/$label.warm.vvair" > "$work/$label.out" 2> "$work/$label.err"
    "$compiler" ir "${args[@]}" --no-store "$@" -o "$work/$label.cold.vvair" > "$work/$label.cold.out" 2> "$work/$label.cold.err"
    cmp "$work/$label.warm.vvair" "$work/$label.cold.vvair" || fail "$label changed IR"
}
expect_parse() {
    [[ $(stat_value "$1" parse_files_parsed) == "$2" && $(stat_value "$1" parse_files_reused) == "$3" ]] ||
        fail "$1 unexpected file selection"
}
export_pair initial
expect_parse initial 3 0
export_pair unchanged
expect_parse unchanged 0 3
sed -i 's/{ 30 }/{ 31 }/' "$source/leaf.vva"
export_pair changed
expect_parse changed 1 2
printf '\002' > "$source/data.bin"
export_pair include
expect_parse include 0 3
! cmp -s "$work/changed.warm.vvair" "$work/include.warm.vvair" || fail "changed include did not change IR"
for engine in native interpreter; do
    "$compiler" run "$work/include.warm.vvair" --engine "$engine" --no-store > "$work/$engine.out" 2> "$work/$engine.err"
    [[ $(<"$work/$engine.out") == 44 ]] || fail "include/macro value $engine"
done
export_pair config --debug-assertions off
expect_parse config 3 0
export_pair config-warm --debug-assertions off
expect_parse config-warm 0 3
! cmp -s "$work/config.warm.vvair" "$work/include.warm.vvair" || fail "configuration did not change IR"

# A count-changing edit may change subsequent absolute arena bases.
printf 'pub fn value() -> i64 { let n = 31; n }\n' > "$source/leaf.vva"
export_pair topology
# Reusing a clean prefix must not change refused diagnostics or discovery.
refused() {
    local label=$1
    local rc=0
    "$compiler" check "${args[@]}" "${reuse[@]}" > "$work/$label.warm.out" 2> "$work/$label.warm.err" || rc=$?
    [[ $rc == 1 ]] || fail "$label warm accepted"
    rc=0
    "$compiler" check "${args[@]}" --no-store > "$work/$label.cold.out" 2> "$work/$label.cold.err" || rc=$?
    [[ $rc == 1 ]] || fail "$label cold accepted"
    cmp "$work/$label.warm.err" "$work/$label.cold.err" || fail "$label diagnostic changed"
    cmp "$work/$label.warm.out" "$work/$label.cold.out" || fail "$label output changed"
}
printf 'pub fn value() -> i64 { let = ; }\n' > "$source/leaf.vva"
refused syntax
cp "$work/leaf.base" "$source/leaf.vva"
mkdir "$source/leaf"
cp "$source/leaf.vva" "$source/leaf/mod.vva"
refused discovery
rm -rf "$source/leaf"
# A clean restored input must work after refusals. Pack replacement can
# discard old versions or a suffix not visited by a refused invocation.
export_pair restored
export_pair restored-warm
expect_parse restored-warm 0 3
# A corrupt authenticated envelope must be a miss, not a partial arena write.
find "$work/store" -maxdepth 1 -name 'parse-*' -type f -exec sh -c 'printf corrupt > "$1"' -- {} \;
export_pair corrupt
expect_parse corrupt 3 0
[[ $(stat_value corrupt store_rejected) -gt 0 ]] || fail "corruption was not rejected"
printf 'ok authored parse cache (file reuse, include/macro/config changes, topology, exact refusal, corruption)\n'

# The producer-only resolution checkpoint must preserve current literal bytes
# and refuse to cross declaration/header changes and authenticated corruption.
cat > "$source/main.vva" <<'VVA'
mod leaf;
fn main() -> i64 { leaf::value() }
VVA
cat > "$source/leaf.vva" <<'VVA'
pub fn value() -> i64 { let _label = "alpha"; 42 }
VVA
export_pair resolve-base
sed -i 's/alpha/bravo/' "$source/leaf.vva"
export_pair resolve-edit
[[ $(stat_value resolve-edit resolve_reused) == 1 ]] || fail "neutral edit did not reuse resolution"
expect_parse resolve-edit 1 1
sed -i 's/pub fn value()/pub(crate) fn value()/' "$source/leaf.vva"
export_pair resolve-header
[[ $(stat_value resolve-header resolve_reused) == 0 ]] || fail "header edit reused resolution"
# A fresh, valid entry must exist for the changed header; corrupt all entries.
find "$work/store" -maxdepth 1 -name 'resolve-*' -type f -exec sh -c 'printf corrupt > "$1"' -- {} \;
export_pair resolve-corrupt
[[ $(stat_value resolve-corrupt resolve_reused) == 0 ]] || fail "corrupt resolution replayed"
[[ $(stat_value resolve-corrupt store_rejected) -gt 0 ]] || fail "resolution corruption was not rejected"
printf 'ok resolution cache (neutral edit, header miss, authenticated corruption)\n'

# Unlike an ordinary string literal, selected include data must be exact.
cat > "$source/leaf.vva" <<'VVA'
pub fn value() -> i64 { include_bytes!("data.bin")[0] as i64 }
VVA
export_pair resolve-include-base
printf '\003' > "$source/data.bin"
export_pair resolve-include-change
[[ $(stat_value resolve-include-change resolve_reused) == 0 ]] || fail "changed include reused resolution"
! cmp -s "$work/resolve-include-base.warm.vvair" "$work/resolve-include-change.warm.vvair" || fail "include did not change checked IR"
sed -i 's/pub fn value()/fn value()/' "$source/leaf.vva"
refused resolve-private
printf 'ok resolution cache (include identity and exact private-interface refusal)\n'

# The loop's implicit unit annotation is not authored type text. Changes to
# arithmetic and binding names must still build the fresh body and local names.
cat > "$source/leaf.vva" <<'VVA'
pub fn value() -> i64 {
    let mut start = 10i64;
    for i in 0i64..2i64 { start += i + 1; }
    start
}
VVA
export_pair resolve-loop-base
sed -i 's/i + 1/i - 1/' "$source/leaf.vva"
export_pair resolve-arithmetic
[[ $(stat_value resolve-arithmetic resolve_reused) == 1 &&
   $(stat_value resolve-arithmetic front_definitions) == 1 ]] ||
    fail "arithmetic edit did not re-elaborate one definition"
sed -i 's/\<start\>/begin/g' "$source/leaf.vva"
export_pair resolve-rename
[[ $(stat_value resolve-rename resolve_reused) == 1 &&
   $(stat_value resolve-rename front_definitions) == 1 ]] ||
    fail "rename edit did not re-elaborate one definition"
for engine in native interpreter; do
    "$compiler" run "$work/resolve-rename.warm.vvair" --engine "$engine" --no-store > "$work/$engine.out" 2> "$work/$engine.err"
    [[ $(<"$work/$engine.out") == 9 ]] || fail "arithmetic/rename value $engine"
done
sed -i 's/^    begin$/    bogus/' "$source/leaf.vva"
refused resolve-missing-local
printf 'ok resolution cache (loop arithmetic, binding rename and exact missing-local refusal)\n'

cat > "$source/main.vva" <<'VVA'
mod leaf;
mod peer;
fn main() -> i64 { leaf::value() + peer::value() }
VVA
printf 'pub fn value() -> i64 { 31 }\n' > "$source/leaf.vva"
printf 'pub fn value() -> i64 { let n = 10; n }\n' > "$source/peer.vva"
export_pair relocation-base
printf 'pub fn value() -> i64 { let n = 31; { n + 1 } }\n' > "$source/leaf.vva"
export_pair relocation-grow
expect_parse relocation-grow 1 2
printf 'pub fn value() -> i64 { 31 }\n' > "$source/leaf.vva"
export_pair relocation-shrink
expect_parse relocation-shrink 1 2
printf 'ok relocated body arenas (growing and shrinking prefixes, exact IR)\n'
