#!/usr/bin/env bash
# Authenticated source units preserve the relation and invalidate changed claims.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 2 ]] || { printf 'usage: %s COMPILER OUTPUT\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
mkdir -p "$2"
work=$(realpath "$2")
mkdir -p "$work/source" "$work/store"
umask 077
head -c 32 /dev/urandom > "$work/key"
fail() { printf 'transport units: %s; logs: %s\n' "$*" "$work" >&2; exit 1; }
cat > "$work/source/units.vva" <<'SOURCE'
const UNITS: &[&str] = &["provider=provider.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=provider"];
const ENTRY: &str = "app::main";
SOURCE
cat > "$work/source/provider.vva" <<'SOURCE'
#[authority()]
pub fn split<'a,'b>(values: &'a mut [i64], spare: &'b mut [i64]) -> (&'a mut i64, &'a mut i64) {
    values.disjoint_mut(0usize, 1)
}
SOURCE
cp "$work/source/provider.vva" "$work/provider.saved"
cat > "$work/source/app.vva" <<'SOURCE'
pub fn main(mut out: Stdout) {
    let mut values = [20i64,22];
    let mut spare = [1i64,2];
    let answer = {
        let (a,b) = crate::provider::split(&mut values, &mut spare);
        *a + *b
    };
    let _ = out.write(format!("{answer}\n").as_bytes());
}
SOURCE
cat > "$work/source/whole.vva" <<'SOURCE'
mod provider; mod app;
pub fn main(out: Stdout) { app::main(out); }
SOURCE
options=(--source-dir "$work/source" --library-dir "$PWD/library" --store "$work/store" --store-key "$work/key" --grant out)
build() {
    "$compiler" build-units units.vva "${options[@]}" -o "$work/image" > "$work/$1.stats" 2> "$work/$1.err" || { cat "$work/$1.err" >&2; fail "$1 build"; }
    "$work/image" > "$work/$1.out" 2> "$work/$1.runerr" || fail "$1 image"
    [[ $(< "$work/$1.out") == 42 && ! -s $work/$1.runerr ]] || fail "$1 output"
}
build cold
build warm
grep -Fq 'checked=2 reused=0' "$work/cold.stats" || fail 'cold admission counts'
grep -Fq 'checked=0 reused=2 emitted=0' "$work/warm.stats" || fail 'warm admission counts'
for engine in native interpreter; do
    "$compiler" run whole.vva --source-dir "$work/source" --library-dir "$PWD/library" --grant out --engine "$engine" --no-store > "$work/whole-$engine.out" 2> "$work/whole-$engine.err" || fail "$engine whole-source run"
    [[ $(< "$work/whole-$engine.out") == 42 && ! -s $work/whole-$engine.err ]] || fail "$engine value"
done
sed -i 's/disjoint_mut(0usize, 1)/disjoint_mut(1usize, 0)/' "$work/source/provider.vva"
build body
grep -Fq 'checked=1 reused=1' "$work/body.stats" || fail 'body edit did not retain the checked caller contract'
cp "$work/image" "$work/prior-image"
# Widening the lifetime-selected origin removes the unique-input relation,
# even though the parameter/result IR types and provider body remain the same.
sed -i "s/spare: &'b mut/spare: \&'a mut/" "$work/source/provider.vva"
status=0
"$compiler" build-units units.vva "${options[@]}" -o "$work/image" > "$work/stale.stats" 2> "$work/stale.err" || status=$?
[[ $status == 1 ]] || fail 'widened origin unexpectedly admitted'
grep -Eq 'E_BORROW|E_UNIT' "$work/stale.err" || { cat "$work/stale.err" >&2; fail 'stale caller refusal code'; }
cmp "$work/image" "$work/prior-image" || fail 'refusal replaced prior linked image'
# An unchanged signature cannot authorize a changed overlapping body.
cp "$work/provider.saved" "$work/source/provider.vva"
sed -i 's/values.disjoint_mut(0usize, 1)/\(\&mut values[0], \&mut values[0]\)/' "$work/source/provider.vva"
status=0
"$compiler" build-units units.vva "${options[@]}" -o "$work/image" > "$work/changed.stats" 2> "$work/changed.err" || status=$?
[[ $status == 1 ]] || fail 'changed overlapping callee unexpectedly admitted'
grep -Eq 'E_BORROW|E_SEPARATION' "$work/changed.err" || { cat "$work/changed.err" >&2; fail 'changed callee refusal code'; }
cmp "$work/image" "$work/prior-image" || fail 'changed callee replaced prior linked image'
cp "$work/provider.saved" "$work/source/provider.vva"
build restored
printf 'ok transport source units: cold/warm/body reuse, both engines, stale caller and changed callee refusals\n'
