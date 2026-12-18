#!/usr/bin/env bash
# Signed intent publication is complete after authenticated recovery.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${1:-target/velvalia}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler";; esac
fixture=$(mktemp -d target/compiler-structure-test.XXXXXX)
trap 'rm -rf "$fixture"' EXIT HUP INT TERM
mkdir "$fixture/source"
head -c 32 /dev/urandom > "$fixture/key"
cat > "$fixture/source/main.vva" <<'SOURCE'
mod a;
mod b;
pub fn probe() -> i64 { a::first(20) + b::second(20) }
SOURCE
printf '%s\n' 'pub fn first(value: i64) -> i64 { value + 1 }' > "$fixture/source/a.vva"
printf '%s\n' '// untouched byte projection: π' 'pub fn second(value: i64) -> i64 { value + 1 }' > "$fixture/source/b.vva"
cp "$fixture/source/b.vva" "$fixture/untouched"
common=(main.vva --source-dir "$fixture/source" --no-library --no-store)
edit() { "$compiler" edit "${common[@]}" --request "$fixture/request" "$@" > "$fixture/plan" 2> "$fixture/error"; }
snapshot() { (cd "$fixture/source"; sha256sum *.vva); }
refuse() {
    snapshot > "$fixture/before"
    if edit --store-key "$fixture/key"; then
        printf 'unexpected accepted structural transaction\n' >&2; exit 1
    fi
    snapshot > "$fixture/after"
    cmp "$fixture/before" "$fixture/after"
    test ! -e "$fixture/source/.velvalia-edit.pending"
    test -s "$fixture/error"
}
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"a::first","source":"{ value + 2 }"}]}' > "$fixture/request"
snapshot > "$fixture/before"
edit --dry-run
snapshot > "$fixture/after"
cmp "$fixture/before" "$fixture/after"
grep -q 'mode=dry-run' "$fixture/plan"
grep -Fxq '"value@a::first" level=source-claim reference-coverage=complete targets=["value@a::first::param:value"]' "$fixture/plan"
edit --store-key "$fixture/key"
if grep -q ' reference-coverage=' "$fixture/plan"; then exit 1; fi
test "$("$compiler" run "$fixture/source/main.vva" --no-library --no-store)" = 43
cmp "$fixture/source/b.vva" "$fixture/untouched"
# The same added identity can call either of two declarations with the same name.
mkdir "$fixture/targets"
cat > "$fixture/targets/main.vva" <<'SOURCE'
mod a { pub fn norm(value: i64) -> i64 { value + 1 } }
mod b { pub fn norm(value: i64) -> i64 { value + 1 } }
use a::norm as saved;
macro_rules! via { () => { a::norm(5i64) }; }
fn old() -> i64 { 6i64 }
pub fn probe() -> i64 { 42i64 }
SOURCE
preview() {
    "$compiler" edit main.vva --source-dir "$fixture/targets" --no-library --no-store --dry-run "$@"
}
check_plan() {
    preview "$@" > "$fixture/plan"
    preview "$@" --plan-only > "$fixture/only"
    grep -v ' level=source-claim reference-coverage=' "$fixture/plan" > "$fixture/expected"
    diff -u "$fixture/expected" "$fixture/only"
}
check_targets() {
    check_plan --request "$fixture/request"
    grep ' level=source-claim reference-coverage=' "$fixture/plan" > "$fixture/rows"
    diff -u - "$fixture/rows"
}
refuse_preview() {
    if preview --request "$fixture/request" > "$fixture/plan" 2> "$fixture/error"; then exit 1; fi
    if preview --request "$fixture/request" --plan-only > "$fixture/only" 2> "$fixture/only-error"; then exit 1; fi
    if preview --request "$fixture/request" --join-evidence-v1 > "$fixture/evidence" 2> "$fixture/evidence-error"; then exit 1; fi
    test ! -s "$fixture/evidence"
    grep -Fq "$1" "$fixture/evidence-error"
    test ! -s "$fixture/plan"
    test ! -s "$fixture/only"
    grep -Fq "$1" "$fixture/error"
    diff -u "$fixture/error" "$fixture/only-error"
}
for module in a b; do
    printf '{"version":1,"operations":[{"op":"add-item","id":"crate","source":"pub fn extra() -> i64 { %s::norm(5) }"}]}\n' "$module" > "$fixture/request"
    check_targets <<ROWS
"value@extra" level=source-claim reference-coverage=complete targets=["type@$module","value@${module}::norm"]
ROWS
done
# The machine projection is mutually exclusive with the human plan. Relative
# inputs make the same checked edit reproducible across fresh checkout roots.
if edit --join-evidence-v1 --store-key "$fixture/key"; then exit 1; fi
if preview --request "$fixture/request" --join-evidence-v1 --plan-only > "$fixture/rejected" 2>&1; then exit 1; fi
grep -Fq 'E_USAGE --join-evidence-v1' "$fixture/rejected"
preview --request "$fixture/request" --join-evidence-v1 > "$fixture/evidence"
test "$(head -c 8 "$fixture/evidence")" = VVAJOIN1
cp -R "$fixture/targets" "$fixture/copy"
"$compiler" edit main.vva --source-dir "$fixture/copy" --no-library --no-store --dry-run \
    --request "$fixture/request" --join-evidence-v1 > "$fixture/again"
cmp "$fixture/evidence" "$fixture/again"
# Sort and deduplicate after alias resolution. Only surviving owners get a row.
cat > "$fixture/request" <<'REQUEST'
{"version":1,"operations":[
  {"op":"replace-body","id":"probe","source":"{ b::norm(saved(b::norm(5))) }"},
  {"op":"remove-item","id":"old"},
  {"op":"add-item","id":"crate","source":"pub fn literal() -> i64 { 3i64 }"}
]}
REQUEST
check_targets <<'ROWS'
"value@literal" level=source-claim reference-coverage=complete targets=[]
"value@probe" level=source-claim reference-coverage=complete targets=["type@b","value@a::norm","value@b::norm"]
ROWS
# Generated calls belong to the expansion. Preserve known edges and coverage.
printf '%s\n' '{"version":1,"operations":[{"op":"replace-item","id":"probe","source":"pub fn probe() -> i64 { via!() }"}]}' > "$fixture/request"
check_targets <<'ROWS'
"macro-expansion:0" level=source-claim reference-coverage=partial-unavailable targets=["macro-definition:0:via","macro-invocation:0","value@a::norm"]
"macro-invocation:0" level=source-claim reference-coverage=partial-unavailable targets=[]
"value@probe" level=source-claim reference-coverage=complete targets=[]
ROWS
# Lexical type parameters shadow the imported nominal. The owner keeps
# known edges even when the catalog lacks a target for its type parameter.
cat > "$fixture/targets/main.vva" <<'SOURCE'
mod other { pub struct T { pub n: i64 } }
use other::T;
struct Wrap<T> { inner: T }
pub fn probe() -> i64 { 42i64 }
SOURCE
cat > "$fixture/request" <<'REQUEST'
{"version":1,"operations":[
  {"op":"add-item","id":"crate","source":"fn id<T>(x: T) -> T { x }"},
  {"op":"add-item","id":"crate","source":"impl<T> Wrap<T> { fn pass(x: T) -> T { x } }"},
  {"op":"add-item","id":"crate","source":"fn nominal(x: T) -> T { x }"}
]}
REQUEST
check_targets <<'ROWS'
"Wrap<T>::pass" level=source-claim reference-coverage=partial-unavailable targets=["Wrap<T>::pass::param:x"]
"Wrap<T>::pass::param:x" level=source-claim reference-coverage=complete targets=[]
"impl:Wrap<T>#722993f1856978d3" level=source-claim reference-coverage=partial-unavailable targets=["type@Wrap"]
"impl:Wrap<T>#722993f1856978d3::generic:T" level=source-claim reference-coverage=complete targets=[]
"value@id" level=source-claim reference-coverage=partial-unavailable targets=["value@id::param:x"]
"value@id::generic:T" level=source-claim reference-coverage=complete targets=[]
"value@id::param:x" level=source-claim reference-coverage=complete targets=[]
"value@nominal" level=source-claim reference-coverage=complete targets=["type@other::T","value@nominal::param:x"]
"value@nominal::param:x" level=source-claim reference-coverage=complete targets=[]
ROWS
# Two public hops and a glob lead to the same declaration. A method in
# an idle or twice-instantiated generic denotes the trait's method.
cat >> "$fixture/targets/main.vva" <<'SOURCE'
mod base { pub fn real() -> i64 { 17i64 } }
mod relay { pub use crate::base::real as first; }
mod facade { pub use crate::relay::first as second; }
use facade::*;
fn facade() -> i64 { 21i64 }
trait Score { fn score(&self) -> i64; }
struct A {}
struct B {}
impl Score for A { fn score(&self) -> i64 { 1i64 } }
impl Score for B { fn score(&self) -> i64 { 2i64 } }
SOURCE
cat > "$fixture/request" <<'REQUEST'
{"version":1,"operations":[
  {"op":"add-item","id":"crate","source":"fn via_glob() -> i64 { second() }"},
  {"op":"add-item","id":"crate","source":"fn via_path() -> i64 { facade::second() + facade() }"},
  {"op":"add-item","id":"crate","source":"fn rated<T: Score>(x: T) -> i64 { x.score() }"},
  {"op":"add-item","id":"crate","source":"fn idle<T: Score>(x: T) -> i64 { x.score() }"},
  {"op":"replace-body","id":"probe","source":"{ rated(A {}) + rated(B {}) }"}
]}
REQUEST
check_targets <<'ROWS'
"value@idle" level=source-claim reference-coverage=partial-unavailable targets=["Score::score","type@Score","value@idle::param:x"]
"value@idle::generic:T" level=source-claim reference-coverage=complete targets=[]
"value@idle::param:x" level=source-claim reference-coverage=complete targets=[]
"value@probe" level=source-claim reference-coverage=complete targets=["type@A","type@B","value@rated"]
"value@rated" level=source-claim reference-coverage=partial-unavailable targets=["Score::score","type@Score","value@rated::param:x"]
"value@rated::generic:T" level=source-claim reference-coverage=complete targets=[]
"value@rated::param:x" level=source-claim reference-coverage=complete targets=[]
"value@via_glob" level=source-claim reference-coverage=complete targets=["value@base::real"]
"value@via_path" level=source-claim reference-coverage=complete targets=["type@facade","value@base::real","value@facade"]
ROWS
cat > "$fixture/request" <<'REQUEST'
{"version":1,"operations":[
  {"op":"add-item","id":"crate","source":"fn rated<T: Score>(x: T) -> i64 { x.score() }"},
  {"op":"replace-body","id":"probe","source":"{ rated(T { n: 2i64 }) }"}
]}
REQUEST
refuse_preview 'E_TRAIT other::T does not implement Score'
# A checked plan keeps verdicts and the final replay proof. Reject --plan-only
# before opening a writer, even if the caller supplied an application key.
if edit --plan-only --store-key "$fixture/key"; then exit 1; fi
grep -Fq 'E_USAGE --plan-only requires edit --dry-run' "$fixture/error"
cat > "$fixture/request" <<'REQUEST'
{"version":1,"operations":[{"op":"replace-body","id":"probe","source":"{ 43i64 }"}],
 "require":[{"id":"probe","predicate":"same-signature"}]}
REQUEST
check_plan --request "$fixture/request"
grep -Fq 'predicate=same-signature verdict=PROVEN level=checked-ir' "$fixture/only"
mkdir "$fixture/desired"
sed 's/{ 42i64 }/{ 43i64 }/' "$fixture/targets/main.vva" > "$fixture/desired/main.vva"
check_plan --against main.vva --against-source-dir "$fixture/desired"
grep -Eq '^replay desired=([0-9a-f]{64}) candidate=\1 verified=true operations=1$' "$fixture/only"
cat > "$fixture/request" <<'REQUEST'
{"version":1,"operations":[{"op":"replace-item","id":"probe","source":"pub fn probe(n: i64) -> i64 { n }"}],
 "require":[{"id":"probe","predicate":"same-signature"}]}
REQUEST
refuse_preview 'predicate=same-signature verdict=VIOLATED level=checked-ir'
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"probe","source":"{ missing() }"}]}' > "$fixture/request"
refuse_preview E_EDIT_CHECK
# Changing this captured identifier selects a different rule. Also exercise
# the successful path, which needs a real after catalog to verify the capture.
cat > "$fixture/targets/main.vva" <<'SOURCE'
macro_rules! choose { (renamed) => { 42i64 }; ($value:ident) => { $value }; }
pub fn probe(value: i64) -> i64 { choose!(value) }
SOURCE
cp "$fixture/targets/main.vva" "$fixture/capture"
printf '%s\n' '{"version":1,"operations":[{"op":"rename","id":"value@probe::param:value","name":"other"}]}' > "$fixture/request"
check_plan --request "$fixture/request"
printf '%s\n' '{"version":1,"operations":[{"op":"rename","id":"value@probe::param:value","name":"renamed"}]}' > "$fixture/request"
refuse_preview 'E_EDIT_REFERENCES capture rule or expansion topology changed'
cmp "$fixture/capture" "$fixture/targets/main.vva"
# Insertions select one complete authored statement in its real lexical block.
cp "$fixture/source/main.vva" "$fixture/main-before-insert"
cat > "$fixture/source/main.vva" <<'SOURCE'
fn marker() {}
macro_rules! hidden { () => { let _generated = 0i64; }; }
fn sample(value: i64) -> i64 {
    let _text = "inside_string();";
    // π comment_anchor();
    fn local() { let _local_value = 0i64; }
    #[cfg(not(debug_assertions))]
    let _inactive = 0i64;
    hidden!();
    marker();
    {
        let mut total = value;
        marker();
        total
    }
}
pub fn probe() -> i64 { sample(39i64) }
SOURCE
cp "$fixture/source/main.vva" "$fixture/insertion-original"
while IFS='|' read -r code operation; do
    printf '{"version":1,"operations":[%s]}\n' "$operation" > "$fixture/request"
    refuse
    grep -q "$code" "$fixture/error"
done <<'OPERATIONS'
E_EDIT_STATEMENT|{"op":"insert-statements","id":"sample","after":"marker();","source":"marker();"}
E_EDIT_STATEMENT|{"op":"insert-statements","id":"sample","after":"inside_string();","source":"marker();"}
E_EDIT_STATEMENT|{"op":"insert-statements","id":"sample","after":"comment_anchor();","source":"marker();"}
E_EDIT_STATEMENT|{"op":"insert-statements","id":"sample","after":"let _local_value = 0i64;","source":"marker();"}
E_EDIT_STATEMENT|{"op":"insert-statements","id":"sample","after":"#[cfg(not(debug_assertions))]\n    let _inactive = 0i64;","source":"marker();"}
E_EDIT_STATEMENT|{"op":"insert-statements","id":"sample","after":"let _generated = 0i64;","source":"marker();"}
E_EDIT_STATEMENT|{"op":"insert-statements","id":"sample","after":"let mut total = value","source":"total += 1i64;"}
E_EDIT_STATEMENT|{"op":"insert-statements","id":"sample","after":"let mut total = value;","source":"total + 1i64"}
E_EDIT_STATEMENT|{"op":"insert-statements","id":"sample","after":"let mut total = value;","source":"} fn escape() { marker();"}
E_EDIT_CHECK|{"op":"insert-statements","id":"sample","after":"let mut total = value;","source":"total = false;"}
E_EDIT_STALE|{"op":"insert-statements","id":"sample","after":"let mut total = value;","source":"total += 1i64;","expect":"stale"}
E_EDIT_OVERLAP|{"op":"insert-statements","id":"sample","after":"let mut total = value;","source":"total += 1i64;"},{"op":"replace-body","id":"sample","source":"{ value }"}
OPERATIONS
cat > "$fixture/request" <<'REQUEST'
{"version":1,"operations":[
  {"op":"insert-statements","id":"sample","after":"let mut total = value;","source":"total += 1i64; // keep the separator"},
  {"op":"insert-statements","id":"sample","after":"let mut total = value;","source":"total *= 2i64; total -= 38i64;"}
]}
REQUEST
edit --dry-run
cmp "$fixture/source/main.vva" "$fixture/insertion-original"
edit --store-key "$fixture/key"
awk '{print} /let mut total = value;/ {
    print "        total += 1i64; // keep the separator"
    print "        total *= 2i64; total -= 38i64;"
}' "$fixture/insertion-original" > "$fixture/insertion-expected"
cmp "$fixture/source/main.vva" "$fixture/insertion-expected"
for engine in native interpreter; do
    test "$("$compiler" run "${common[@]}" --engine "$engine")" = 42
done
mv "$fixture/main-before-insert" "$fixture/source/main.vva"
cp -a "$fixture/source" "$fixture/before-rename"
printf '%s\n' '{"version":1,"operations":[{"op":"rename","id":"a::first","name":"increment"}]}' > "$fixture/request"
edit --store-key "$fixture/key"
test "$("$compiler" run "$fixture/source/main.vva" --no-library --no-store)" = 43
cmp "$fixture/source/b.vva" "$fixture/untouched"
"$compiler" compare "$fixture/source/main.vva" --against "$fixture/before-rename/main.vva" --no-library --no-store > "$fixture/comparison"
grep -q 'text differs, checked IR identical' "$fixture/comparison"
test "$(wc -l < "$fixture/comparison")" -le 30
cp -a "$fixture/source" "$fixture/before-comment"
printf '%s\n' '// a comment has no checked operation' >> "$fixture/source/main.vva"
"$compiler" compare "$fixture/source/main.vva" --against "$fixture/before-comment/main.vva" --no-library --no-store > "$fixture/comparison"
grep -q 'text differs, checked IR identical' "$fixture/comparison"
while IFS= read -r operation; do
    printf '{"version":1,"operations":[%s]}\n' "$operation" > "$fixture/request"
    refuse
done <<'OPERATIONS'
{"op":"replace-body","id":"a::increment","source":"{ missing(value) }"}
{"op":"replace-item","id":"a::increment","source":"pub fn increment(value: i64) -> i64 { false }"}
{"op":"add-item","id":"a","source":"pub fn bad() -> i64 { missing() }"}
{"op":"remove-item","id":"a::increment"}
{"op":"rename","id":"a::increment","name":"not-an-identifier"}
{"op":"move","id":"a::increment","parent":"missing_module"}
{"op":"replace-body","id":"a::increment","expect":"wrong","source":"{ value }"}
OPERATIONS
printf '%s\n' '{"version":1,"snapshot":"wrong","operations":[{"op":"replace-body","id":"a::increment","source":"{ value }"}]}' > "$fixture/request"
refuse
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"a::increment","source":"{ value }"},{"op":"replace-body","id":"a::increment","source":"{ value + 7 }"}]}' > "$fixture/request"
refuse
# A copied or hardlinked private key is refused before candidate elaboration.
ln "$fixture/key" "$fixture/source/private.vva"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"a::increment","source":"{ let _ = include_bytes!(\"private.vva\"); value }"}]}' > "$fixture/request"
refuse
grep -q 'private.*key' "$fixture/error"
rm "$fixture/source/private.vva"
# Planted data and FIFO intents neither mutate sources nor block indefinitely.
snapshot > "$fixture/before"
printf '%s\n' 'untrusted journal' > "$fixture/source/.velvalia-edit.pending"
if "$compiler" edit "${common[@]}" --recover --store-key "$fixture/key" > "$fixture/plan" 2> "$fixture/error"; then exit 1; fi
snapshot > "$fixture/after"
cmp "$fixture/before" "$fixture/after"
rm "$fixture/source/.velvalia-edit.pending"
mkfifo "$fixture/source/.velvalia-edit.pending"
if timeout --kill-after=2s 10s "$compiler" edit "${common[@]}" --recover --store-key "$fixture/key" > "$fixture/plan" 2> "$fixture/error"; then exit 1; else code=$?; test "$code" -ne 124; fi
snapshot > "$fixture/after"
cmp "$fixture/before" "$fixture/after"
rm "$fixture/source/.velvalia-edit.pending"
# Nonoverlapping edits and independent insertions share one checked candidate.
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"a::increment","source":"{ value + 3 }"},{"op":"replace-body","id":"b::second","source":"{ value + 4 }"},{"op":"add-item","id":"crate","source":"fn added_one() -> i64 { 1 }"},{"op":"add-item","id":"crate","source":"fn added_two() -> i64 { 2 }"}]}' > "$fixture/request"
edit --store-key "$fixture/key"
test "$("$compiler" run "$fixture/source/main.vva" --no-library --no-store)" = 47
test ! -e "$fixture/source/.velvalia-edit.pending"
# A missing spelling span for a known, unrelated standard-library intrinsic
# does not make a user free function ambiguous.
cp -a "$fixture/source" "$fixture/before-library-rename"
common=(main.vva --source-dir "$fixture/source" --library-dir "$PWD/library" --no-store)
printf '%s\n' '{"version":1,"operations":[{"op":"rename","id":"a::increment","name":"increase"}]}' > "$fixture/request"
edit --store-key "$fixture/key" || { cat "$fixture/error" >&2; exit 1; }
test "$("$compiler" run "$fixture/source/main.vva" --no-library --no-store)" = 47
"$compiler" compare "$fixture/source/main.vva" --against "$fixture/before-library-rename/main.vva" --library-dir "$PWD/library" --against-library-dir "$PWD/library" --no-store > "$fixture/comparison"
grep -q 'text differs, checked IR identical' "$fixture/comparison"
# A mixed request proves its move subset independently while allowing the
# explicitly requested body replacement to change the complete candidate.
cat > "$fixture/source/main.vva" <<'SOURCE'
fn offset() -> i64 { 7i64 }
mod old { pub fn helper(n: i64) -> i64 { if n == 0i64 { crate::offset() } else { helper(n - 1i64) } } }
mod fresh {}
pub fn probe() -> i64 { old::helper(2i64) }
SOURCE
common=(main.vva --source-dir "$fixture/source" --no-library --no-store)
printf '%s\n' '{"version":1,"operations":[{"op":"move","id":"old::helper","parent":"fresh"},{"op":"replace-body","id":"offset","source":"{ 8i64 }"}]}' > "$fixture/request"
edit --store-key "$fixture/key" || { cat "$fixture/error" >&2; exit 1; }
test "$("$compiler" run "$fixture/source/main.vva" --no-library --no-store)" = 8
grep -q 'mode=apply' "$fixture/plan"
# An edited, previously undemanded library body must still be elaborated.
mkdir -p "$fixture/library-edit/library"
printf '%s\n' 'fn main() -> i64 { 0i64 }' > "$fixture/library-edit/main.vva"
printf '%s\n' 'pub fn unused(value: i64) -> i64 { value + 1i64 }' > "$fixture/library-edit/library/lib.vva"
cp "$fixture/library-edit/main.vva" "$fixture/library-main-before"
library_common=(main.vva --source-dir "$fixture/library-edit" --library-dir "$fixture/library-edit/library" --no-store --store-key "$fixture/key")
(cd "$fixture/library-edit"; sha256sum main.vva library/lib.vva) > "$fixture/library-before"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"std::unused","source":"{ missing() }"}]}' > "$fixture/library-request"
if "$compiler" edit "${library_common[@]}" --request "$fixture/library-request" > "$fixture/library-plan" 2> "$fixture/library-error"; then
    printf 'unexpected accepted invalid undemanded library body\n' >&2; exit 1
fi
grep -q 'E_EDIT_CHECK' "$fixture/library-error"
grep -q 'missing' "$fixture/library-error"
(cd "$fixture/library-edit"; sha256sum main.vva library/lib.vva) > "$fixture/library-after"
cmp "$fixture/library-before" "$fixture/library-after"
test ! -e "$fixture/library-edit/.velvalia-edit.pending"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"std::unused","source":"{ value + 2i64 }"}]}' > "$fixture/library-request"
"$compiler" edit "${library_common[@]}" --request "$fixture/library-request" > "$fixture/library-plan" 2> "$fixture/library-error" || { cat "$fixture/library-error" >&2; exit 1; }
grep -q 'library-validation=all' "$fixture/library-plan"
grep -q 'mode=apply' "$fixture/library-plan"
grep -Fq '{ value + 2i64 }' "$fixture/library-edit/library/lib.vva"
cmp "$fixture/library-main-before" "$fixture/library-edit/main.vva"
test ! -e "$fixture/library-edit/.velvalia-edit.pending"
printf '%s\n' 'fn main() -> i64 { std::unused(40i64) }' > "$fixture/library-edit/probe.vva"
test "$("$compiler" run "$fixture/library-edit/probe.vva" --library-dir "$fixture/library-edit/library" --no-store)" = 42
# Promotion keeps mixed transactions atomic, bypasses warm demanded-only
# checkpoints, and compares replay targets in the same all-library mode.
mkdir -p "$fixture/promotion/library" "$fixture/promotion-store"
printf '%s\n' 'fn main() -> i64 { 0i64 }' > "$fixture/promotion/main.vva"
cat > "$fixture/promotion/library/lib.vva" <<'SOURCE'
pub fn unused(value: i64) -> i64 { value + 1i64 }
pub fn unused_generic<T>(value: T) -> i64 { 1i64 }
SOURCE
promotion_common=(main.vva --source-dir "$fixture/promotion" --library-dir "$fixture/promotion/library")
promotion_snapshot() { (cd "$fixture/promotion"; sha256sum main.vva library/lib.vva); }
promotion_snapshot > "$fixture/promotion-before"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"main","source":"{ 9i64 }"},{"op":"replace-body","id":"std::unused","source":"{ missing() }"}]}' > "$fixture/promotion-request"
if "$compiler" edit "${promotion_common[@]}" --no-store --store-key "$fixture/key" --request "$fixture/promotion-request" > "$fixture/promotion-plan" 2> "$fixture/promotion-error"; then
    printf 'unexpected accepted mixed invalid library transaction\n' >&2; exit 1
fi
grep -q 'E_EDIT_CHECK' "$fixture/promotion-error"
grep -q 'missing' "$fixture/promotion-error"
promotion_snapshot > "$fixture/promotion-after"
cmp "$fixture/promotion-before" "$fixture/promotion-after"
test ! -e "$fixture/promotion/.velvalia-edit.pending"
for pass in 1 2; do
    "$compiler" check "${promotion_common[@]}" --store "$fixture/promotion-store" --store-key "$fixture/key" --inline-limit 0 --stats > "$fixture/promotion-warm" 2> "$fixture/promotion-warm-stats"
done
grep -Eq 'front_reused[^0-9]*[1-9][0-9]*' "$fixture/promotion-warm-stats"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"std::unused_generic","source":"{ missing() }"}]}' > "$fixture/promotion-request"
if "$compiler" edit "${promotion_common[@]}" --store "$fixture/promotion-store" --store-key "$fixture/key" --request "$fixture/promotion-request" > "$fixture/promotion-plan" 2> "$fixture/promotion-error"; then
    printf 'unexpected accepted invalid unused generic library body after warm check\n' >&2; exit 1
fi
grep -q 'E_EDIT_CHECK' "$fixture/promotion-error"
grep -q 'std::unused_generic' "$fixture/promotion-error"
grep -q 'missing' "$fixture/promotion-error"
promotion_snapshot > "$fixture/promotion-after"
cmp "$fixture/promotion-before" "$fixture/promotion-after"
test ! -e "$fixture/promotion/.velvalia-edit.pending"
mkdir -p "$fixture/promotion-desired/library"
cp "$fixture/promotion/main.vva" "$fixture/promotion-desired/main.vva"
sed 's/value + 1i64/value + 2i64/' "$fixture/promotion/library/lib.vva" > "$fixture/promotion-desired/library/lib.vva"
"$compiler" edit "${promotion_common[@]}" --no-store --store-key "$fixture/key" --against "$fixture/promotion-desired/main.vva" --against-library-dir "$fixture/promotion-desired/library" > "$fixture/promotion-plan" 2> "$fixture/promotion-error" || { cat "$fixture/promotion-error" >&2; exit 1; }
grep -q 'library-validation=all' "$fixture/promotion-plan"
grep -q 'mode=apply' "$fixture/promotion-plan"
grep -Eq '^replay desired=([0-9a-f]{64}) candidate=\1 verified=true operations=[1-9][0-9]*$' "$fixture/promotion-plan"
before_identity=$(sed -n 's/^program level=checked-ir before=\([^ ]*\).*/\1/p' "$fixture/promotion-plan")
after_identity=$(sed -n 's/^program level=checked-ir .* after=\([^ ]*\).*/\1/p' "$fixture/promotion-plan")
test -n "$before_identity"
test "$before_identity" != "$after_identity"
cmp "$fixture/promotion/main.vva" "$fixture/promotion-desired/main.vva"
cmp "$fixture/promotion/library/lib.vva" "$fixture/promotion-desired/library/lib.vva"
test ! -e "$fixture/promotion/.velvalia-edit.pending"
printf 'ok structural transactions: checks, refusals, untouched bytes, rename/comment identity, authenticated recovery\n'
