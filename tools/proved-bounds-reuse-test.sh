#!/usr/bin/env bash
# First indexed builds must derive the same proof from fresh and reused admission.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { echo "usage: $0 COMPILER" >&2; exit 2; }
compiler=$(realpath "$1")
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/proved-bounds-reuse.XXXXXX")
cleanup() {
    local status=$?
    if ((status)); then
        for log in "$work"/*.err; do [[ ! -s $log ]] || tail -n 30 "$log" >&2; done
    fi
    if [[ ${VELVALIA_SPEC_KEEP:-0} == 1 ]]; then echo "retained_fixture=$work" >&2; else rm -rf "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { echo "proved-bounds-reuse: $*" >&2; exit 1; }
umask 077
mkdir "$work/source" "$work/cold" "$work/warm"
head -c 32 /dev/urandom > "$work/key"
cat > "$work/source/main.vva" <<'SOURCE'
fn guarded(s: &[i64]) -> i64 {
    if s.len() < 4usize { return 42i64; }
    s[3]
}
pub fn main(mut out: Stdout) {
    let answer = guarded(&[42i64; 4]);
    let _ = out.write(format!("{answer}\n").as_bytes());
}
SOURCE
common=(--source-dir "$work/source" --library-dir "$library" --store-key "$work/key")
"$compiler" check main.vva "${common[@]}" --store "$work/warm" --stats > "$work/prime.out" 2> "$work/prime.err" || fail 'prime admission'
for phase in cold warm; do
    options=("${common[@]}" --store "$work/$phase")
    "$compiler" build main.vva "${options[@]}" --grant out --index --stats -o "$work/image-$phase" > "$work/$phase.out" 2> "$work/$phase.err" || fail "$phase first indexed build"
    "$compiler" query main.vva "${options[@]}" --kind contracts --id guarded > "$work/$phase.query" 2> "$work/query.err" || fail "$phase query"
    grep 'scope=checked-index-site' "$work/$phase.query" > "$work/$phase.proofs" || fail "$phase proof missing"
    [[ $(wc -l < "$work/$phase.proofs") == 1 ]] || fail "$phase proof count"
    grep -Eq 'index=3 minimum=4 rule=guard-refined-slice-index-bound enforcement=runtime' "$work/$phase.proofs" || fail "$phase proof rule"
    grep -Eq '"build_reused":0([,}])' "$work/$phase.out" "$work/$phase.err" || fail "$phase unexpectedly reused image"
    grep -Eq '"checked_reused":0([,}])' "$work/$phase.out" "$work/$phase.err" || fail 'untrusted admission was reused'
    grep -Eq '"checked_rechecked":[1-9][0-9]*([,}])' "$work/$phase.out" "$work/$phase.err" || fail 'body recheck was not counted'
    "$work/image-$phase" > "$work/$phase.value" 2> "$work/run.err" || fail "$phase image execution"
    [[ $(< "$work/$phase.value") == 42 && ! -s "$work/run.err" ]] || fail "$phase image value"
done
cmp "$work/cold.proofs" "$work/warm.proofs" || fail 'proof rows differ'
cmp "$work/image-cold" "$work/image-warm" || fail 'whole images differ'
# Checked units are a separate reuse boundary, not a proof export format.
mkdir "$work/unit-source" "$work/unit-store" "$work/unit-whole-store"
cat > "$work/unit-source/units.vva" <<'SOURCE'
const UNITS: &[&str] = &["provider=provider.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=provider"];
const ENTRY: &str = "app::main";
SOURCE
cat > "$work/unit-source/provider.vva" <<'SOURCE'
#[authority()]
pub fn guarded(s: &[i64]) -> i64 {
    if s.len() < 4usize { return 42i64; }
    s[3]
}
SOURCE
cat > "$work/unit-source/app.vva" <<'SOURCE'
pub fn main(mut out: Stdout) {
    let answer = crate::provider::guarded(&[42i64; 4]);
    let _ = out.write(format!("{answer}\n").as_bytes());
}
SOURCE
cat > "$work/unit-source/whole.vva" <<'SOURCE'
mod provider;
mod app;
pub fn main(out: Stdout) { app::main(out); }
SOURCE
unit_common=(--source-dir "$work/unit-source" --library-dir "$library" --store-key "$work/key" --grant out)
for phase in cold warm; do
    "$compiler" build-units units.vva "${unit_common[@]}" --store "$work/unit-store" --stats -o "$work/unit-$phase" > "$work/unit-$phase.out" 2> "$work/unit-$phase.err" || fail "$phase unit build"
    "$work/unit-$phase" > "$work/unit-$phase.value" 2> "$work/run.err" || fail "$phase unit image execution"
    [[ $(< "$work/unit-$phase.value") == 42 && ! -s "$work/run.err" ]] || fail "$phase unit value"
done
grep -Fq 'checked=2 reused=0' "$work/unit-cold.out" || fail 'cold unit admission'
grep -Fq 'checked=0 reused=2 emitted=0' "$work/unit-warm.out" || fail 'warm unit reuse'
cmp "$work/unit-cold" "$work/unit-warm" || fail 'unit images differ'
for engine in native interpreter; do
    "$compiler" run whole.vva "${unit_common[@]}" --store "$work/unit-whole-store" --engine "$engine" > "$work/$engine.out" 2> "$work/$engine.err" || fail "whole $engine"
    cmp "$work/unit-cold.value" "$work/$engine.out" && [[ ! -s "$work/$engine.err" ]] || fail "whole $engine output"
done
echo 'ok proved bounds reuse: first cold/warm indexed proof rows and image identical; authenticated units 2 checked -> 2 reused; unit image identical; both whole engines agree'
