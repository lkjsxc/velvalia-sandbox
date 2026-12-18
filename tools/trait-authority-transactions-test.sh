#!/usr/bin/env bash
# Authenticated trait/callable/dyn contracts across units, edits and checked meaning.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { printf 'usage: %s COMPILER\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
library=$PWD/library
mkdir -p target
umask 077
work=$(mktemp -d "$PWD/target/trait-authority-transactions.XXXXXX")
started=$(date +%s%N)
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for log in "$work/error" "$work/whole.error" "$work/units.error" "$work/output"; do
            [[ ! -s $log ]] || tail -n 60 "$log" >&2
        done
    fi
    if [[ ${VELVALIA_TRAIT_AUTHORITY_KEEP:-0} == 1 ]]; then
        printf 'retained_fixture=%s\n' "$work" >&2
    else
        rm -rf -- "$work"
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'trait-authority-transactions: %s\n' "$*" >&2; exit 1; }
values=0 refusals=0 meanings=0 facts=0
head -c 32 /dev/urandom > "$work/key"
mkdir "$work/source" "$work/store"

cat > "$work/source/units.vva" <<'SOURCE'
const UNITS: &[&str] = &["provider=provider.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=provider"];
const ENTRY: &str = "app::main";
SOURCE
cat > "$work/source/provider.vva" <<'SOURCE'
#[drop_authority(file_close)]
pub trait Action {
    #[authority(stdout_write)]
    fn value(&self, out: &mut Stdout) -> i64;
}
pub struct Quiet {}
impl Action for Quiet {
    #[authority()]
    fn value(&self, out: &mut Stdout) -> i64 { let _ = out; 42i64 }
}
pub struct Device { file: File }
impl Drop for Device {
    #[authority()]
    fn drop(&mut self) {}
}
impl Action for Device {
    #[authority(stdout_write)]
    fn value(&self, out: &mut Stdout) -> i64 { leaf(out) }
}
fn leaf(out: &mut Stdout) -> i64 { let _ = out; 42i64 }
pub fn make(file: File) -> Box<dyn Action> { Box::new(Device { file }) }
#[authority(stdout_write)]
pub fn generic<T: Action>(value: &T, out: &mut Stdout) -> i64 { value.value(out) }
#[authority(stdout_write)]
pub fn dynamic(value: &dyn Action, out: &mut Stdout) -> i64 { value.value(out) }
#[authority(stdout_write)]
pub fn callable(value: &fn[stdout_write](&mut Stdout) -> i64, out: &mut Stdout) -> i64 { value(out) }
pub trait Release<T> {
    #[authority()]
    fn release(&self, value: T);
}
pub struct Disposer {}
impl<T> Release<T> for Disposer {
    fn release(&self, value: T) { let _held = value; }
}
pub fn release<T>(value: T) { Disposer {}.release(value); }
SOURCE
cat > "$work/source/app.vva" <<'SOURCE'
use crate::provider::{Action, Quiet};
#[authority(stdout_write)]
pub fn selected(value: &Quiet, out: &mut Stdout) -> i64 { crate::provider::generic(value, out) }
#[authority(file_close, stdout_write)]
pub fn owned(value: Box<dyn Action>, out: &mut Stdout) -> i64 {
    let answer = crate::provider::dynamic(&*value, out);
    drop(value);
    answer
}
pub fn main(mut world: World) {
    let mut out = world.stdout();
    let quiet = Quiet {};
    assert_eq!(selected(&quiet, &mut out), 42i64);
    assert_eq!(crate::provider::dynamic(&quiet, &mut out), 42i64);
    let callback = |stream: &mut Stdout| { let _ = stream; 42i64 };
    assert_eq!(crate::provider::callable(&callback, &mut out), 42i64);
    crate::provider::release(0i64);
    let file = world.temporary_file().unwrap();
    let value = crate::provider::make(file);
    let answer = owned(value, &mut out);
    let _ = out.write(format!("{answer}\n").as_bytes());
}
SOURCE
cat > "$work/source/whole.vva" <<'SOURCE'
mod provider;
mod app;
pub fn main(world: World) { app::main(world); }
SOURCE
common=(--source-dir "$work/source" --library-dir "$library" --store "$work/store" --store-key "$work/key")
observe_image() {
    "$1" > "$work/output" 2> "$work/error" || fail "$2 image"
    [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$2 image value"
    values=$((values + 1))
}
observe_whole() {
    local engine
    for engine in native interpreter; do
        "$compiler" run whole.vva "${common[@]}" --engine "$engine" > "$work/output" 2> "$work/error" \
            || fail "$1 whole/$engine"
        [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$1 whole/$engine value"
        values=$((values + 1))
    done
}
for phase in cold warm; do
    "$compiler" build-units units.vva "${common[@]}" -o "$work/$phase" \
        > "$work/$phase.stats" 2> "$work/error" || fail "$phase independent units"
    observe_image "$work/$phase" "$phase"
done
grep -Fq 'checked=2 reused=0' "$work/cold.stats" || fail 'cold unit admission count'
grep -Fq 'checked=0 reused=2' "$work/warm.stats" || fail 'warm authenticated interface reuse'
cmp -s "$work/cold" "$work/warm" || fail 'warm unit image differs'
# Only provider.vva constructs the owning dyn witness. The app's cleanup must
# consume its imported drop promise, without enumerating local concrete owners.
[[ $(grep -c 'Box::new' "$work/source/provider.vva") == 1 ]] || fail 'owning witness provider control'
! grep -Fq 'Box::new' "$work/source/app.vva" || fail 'consumer unexpectedly constructs an owning witness'
observe_whole initial

index_whole() {
    "$compiler" build whole.vva "${common[@]}" --index -o "$work/whole" \
        > "$work/output" 2> "$work/error" || fail "$1 whole index"
}
authority_fact() {
    local id=$1 expected=$2 output=$3
    "$compiler" query whole.vva "${common[@]}" --kind authority --id "$id" \
        > "$work/query" 2> "$work/error" || fail "$id authority query"
    grep -Fq "reachable-effects=\"$expected\" declared-bound=\"$expected\" ownership-cleanup=included" "$work/query" \
        || fail "$id advertised authority fact"
    grep 'fact=authority' "$work/query" > "$output"
    [[ -s $output ]] || fail "$id missing authority fact"
    facts=$((facts + 1))
}
index_whole initial
authority_fact app::selected stdout_write "$work/selected.before"
authority_fact app::owned 'file_close,stdout_write' "$work/owned.before"
authority_fact provider::dynamic stdout_write "$work/dynamic.before"
# Selecting the trait declaration exposes its promise adapter; selecting the
# implementation exposes the narrower concrete declaration as a separate fact.
"$compiler" query whole.vva "${common[@]}" --kind authority --id provider::Action::value \
    > "$work/query" 2> "$work/error" || fail 'selected trait declaration authority query'
grep 'fact=authority' "$work/query" > "$work/promise.fact"
grep -F 'ir:trait-authority:provider::Action::value=><provider::Quiet as provider::Action>::value<' \
    "$work/promise.fact" > "$work/quiet-promise.fact" || fail 'selected trait promise lost adapter identity'
grep -Fq 'reachable-effects="" declared-bound="stdout_write" ownership-cleanup=included' "$work/quiet-promise.fact" \
    || fail 'selected trait promise was narrowed to its concrete body'
"$compiler" query whole.vva "${common[@]}" --kind authority --id '<provider::Quiet as provider::Action>::value' \
    > "$work/query" 2> "$work/error" || fail 'concrete implementation authority query'
grep 'fact=authority' "$work/query" > "$work/concrete.fact"
grep -Fq 'ir:<provider::Quiet as provider::Action>::value<' "$work/concrete.fact" \
    || fail 'concrete declaration lost its own identity'
grep -Fq 'reachable-effects="" declared-bound="" ownership-cleanup=included' "$work/concrete.fact" \
    || fail 'concrete declaration was overwritten by the trait promise'
! grep -Fq 'ir:trait-authority:' "$work/concrete.fact" || fail 'adapter was associated with the concrete declaration'
cp "$work/source/provider.vva" "$work/provider.before"
# The explicit narrow Quiet implementation is unchanged. Device gains a real
# stdout operation within the same method promise by changing only its leaf.
sed -i 's/fn leaf(out: \&mut Stdout) -> i64 { let _ = out; 42i64 }/fn leaf(out: \&mut Stdout) -> i64 { let _ = out.write(b""); 42i64 }/' "$work/source/provider.vva"
! cmp -s "$work/provider.before" "$work/source/provider.vva" || fail 'within-promise body mutation did not apply'
"$compiler" build-units units.vva "${common[@]}" -o "$work/changed" \
    > "$work/changed.stats" 2> "$work/error" || fail 'within-promise independent rebuild'
observe_image "$work/changed" changed
observe_whole changed
index_whole changed
authority_fact app::selected stdout_write "$work/selected.after"
authority_fact app::owned 'file_close,stdout_write' "$work/owned.after"
authority_fact provider::dynamic stdout_write "$work/dynamic.after"
for id in selected owned dynamic; do
    cmp -s "$work/$id.before" "$work/$id.after" || fail "$id caller authority changed with an honest method body"
done

# A downstream use instantiates the provider's bounded generic trait implementation
# with an owning File. A failed rebuild must leave the previously emitted image.
cp "$work/source/app.vva" "$work/app.before"
cp "$work/changed" "$work/published.before"
cat >> "$work/source/app.vva" <<'SOURCE'
pub fn consume_file(file: File) { crate::provider::release(file); }
SOURCE
for route in whole units; do
    status=0
    if [[ $route == whole ]]; then
        "$compiler" check whole.vva "${common[@]}" > "$work/output" 2> "$work/$route.error" || status=$?
    else
        "$compiler" build-units units.vva "${common[@]}" -o "$work/changed" \
            > "$work/output" 2> "$work/$route.error" || status=$?
    fi
    [[ $status == 1 && ! -s $work/output ]] || fail "$route admitted an empty-promised File disposal"
    grep -Fq 'E_AUTHORITY ' "$work/$route.error" || fail "$route generic authority diagnostic"
    grep -Fq 'file_close' "$work/$route.error" || fail "$route generic structural cleanup"
    grep -Fq 'release' "$work/$route.error" || fail "$route generic trait instance"
    refusals=$((refusals + 1))
done
cmp -s "$work/published.before" "$work/changed" || fail 'refused rebuild replaced the published image'
cp "$work/app.before" "$work/source/app.vva"

mkdir "$work/edit-refuse" "$work/edit-accept" "$work/edit-refuse-store" "$work/edit-accept-store"
cat > "$work/edit-refuse/main.vva" <<'SOURCE'
fn leaf(out: &mut Stdout) -> i64 { let _ = out; 42i64 }
trait Contract {
    #[authority()]
    fn value(&self, out: &mut Stdout) -> i64;
}
struct Value {}
impl Contract for Value {
    fn value(&self, out: &mut Stdout) -> i64 { leaf(out) }
}
#[authority()]
fn caller(out: &mut Stdout) -> i64 { Value {}.value(out) }
pub fn main(mut world: World) -> i64 {
    let mut out = world.stdout();
    caller(&mut out)
}
SOURCE
cat > "$work/edit-accept/main.vva" <<'SOURCE'
fn leaf(out: &mut Stdout) -> i64 { let _ = out; 42i64 }
trait Contract {
    #[authority(stdout_write)]
    fn value(&self, out: &mut Stdout) -> i64;
}
struct Value {}
impl Contract for Value {
    fn value(&self, out: &mut Stdout) -> i64 { leaf(out) }
}
#[authority(stdout_write)]
fn caller(out: &mut Stdout) -> i64 {
    let value = Value {};
    let contract: &dyn Contract = &value;
    contract.value(out)
}
pub fn main(mut world: World) -> i64 {
    let mut out = world.stdout();
    caller(&mut out)
}
SOURCE
cat > "$work/edit.json" <<'JSON'
{"version":1,"operations":[{"op":"replace-body","id":"leaf","source":"{ let _ = out.write(b\"\"); 42i64 }"}]}
JSON
writer_state() {
    (cd "$1" && find . -printf '%P\t%y\t%s\t%m\n' | LC_ALL=C sort \
        && find . -type f -exec sha256sum {} + | LC_ALL=C sort)
}
for verdict in refuse accept; do
    edit_common=(main.vva --source-dir "$work/edit-$verdict" --library-dir "$library" --store "$work/edit-$verdict-store" --store-key "$work/key")
    "$compiler" edit "${edit_common[@]}" --recover > "$work/output" 2> "$work/error" || fail "$verdict writer initialization"
    if [[ $verdict == accept ]]; then
        "$compiler" build "${edit_common[@]}" --index -o "$work/edit-image" > "$work/output" 2> "$work/error" \
            || fail 'accepted-edit original index'
        "$compiler" query "${edit_common[@]}" --kind authority --id caller > "$work/query" 2> "$work/error" \
            || fail 'accepted-edit original caller fact'
        grep 'fact=authority' "$work/query" > "$work/edit-caller.before"
        grep -Fq 'reachable-effects="stdout_write" declared-bound="stdout_write"' "$work/edit-caller.before" \
            || fail 'accepted-edit original interface promise'
    fi
    writer_state "$work/edit-$verdict" > "$work/edit-$verdict.before"
    status=0
    "$compiler" edit "${edit_common[@]}" --request "$work/edit.json" > "$work/output" 2> "$work/error" || status=$?
    writer_state "$work/edit-$verdict" > "$work/edit-$verdict.after"
    if [[ $verdict == refuse ]]; then
        [[ $status == 1 && ! -s $work/output ]] || fail 'trait-promise edit refusal status'
        grep -Fq 'E_AUTHORITY ' "$work/error" || fail 'trait-promise edit lost authority diagnostic'
        grep -Fq 'stdout_write' "$work/error" || fail 'trait-promise edit lost offending operation'
        cmp -s "$work/edit-refuse.before" "$work/edit-refuse.after" || fail 'refused edit changed source or writer state'
        refusals=$((refusals + 1))
    else
        [[ $status == 0 ]] || fail 'honest edit within trait promise'
        ! cmp -s "$work/edit-accept.before" "$work/edit-accept.after" || fail 'accepted edit did not publish'
        grep -Fq 'out.write(b"")' "$work/edit-accept/main.vva" || fail 'accepted edit body is missing'
        "$compiler" build "${edit_common[@]}" --index -o "$work/edit-image" > "$work/output" 2> "$work/error" \
            || fail 'accepted-edit changed index'
        "$compiler" query "${edit_common[@]}" --kind authority --id caller > "$work/query" 2> "$work/error" \
            || fail 'accepted-edit changed caller fact'
        grep 'fact=authority' "$work/query" > "$work/edit-caller.after"
        cmp -s "$work/edit-caller.before" "$work/edit-caller.after" || fail 'honest edit changed caller host fact'
        facts=$((facts + 2))
        for engine in native interpreter; do
            "$compiler" run "${edit_common[@]}" --engine "$engine" > "$work/output" 2> "$work/error" \
                || fail "accepted edit/$engine"
            [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "accepted edit/$engine value"
            values=$((values + 1))
        done
    fi
done

mkdir "$work/old" "$work/new"
compare_meaning() {
    local expected=$1 label=$2
    "$compiler" compare "$work/new/main.vva" --against "$work/old/main.vva" --library-dir "$library" --no-store \
        > "$work/output" 2> "$work/error" || fail "$label meaning comparison"
    grep -Fq "verdict=\"$expected\"" "$work/output" || fail "$label meaning verdict"
    meanings=$((meanings + 1))
}
cat > "$work/old/main.vva" <<'SOURCE'
fn invoke(value: &fn[stdout_write]() -> i64) -> i64 { value() }
pub fn main() -> i64 { let value = || 42i64; invoke(&value) }
SOURCE
sed 's/fn\[stdout_write\]/fn[clock_read]/' "$work/old/main.vva" > "$work/new/main.vva"
compare_meaning 'checked IR differs' 'callable operation change'
grep -Eq '"ir:main".*changed=authority' "$work/output" || fail 'callable operation change omitted comparison authority'
sed 's/fn\[stdout_write\]/fn[stdout_write,clock_read]/' "$work/old/main.vva" > "$work/callable-ordered"
cp "$work/callable-ordered" "$work/old/main.vva"
{
    printf '\n// source position and canonical set presentation\n'
    sed 's/fn\[stdout_write,clock_read\]/fn[clock_read,stdout_write,stdout_write,]/' "$work/old/main.vva"
} > "$work/new/main.vva"
compare_meaning 'text differs, checked IR identical' 'callable canonical set and location'
sed 's/fn\[stdout_write,clock_read\]/fn/' "$work/old/main.vva" > "$work/callable-empty"
cp "$work/callable-empty" "$work/old/main.vva"
sed 's/\&fn()/\&fn[]()/' "$work/old/main.vva" > "$work/new/main.vva"
compare_meaning 'text differs, checked IR identical' 'callable omitted versus empty contract'

cat > "$work/old/main.vva" <<'SOURCE'
#[drop_authority(file_close)]
trait Contract {
    #[authority(stdout_write)]
    fn value(&self) -> i64;
}
struct Value {}
impl Contract for Value {
    #[authority()]
    fn value(&self) -> i64 { 42i64 }
}
pub fn main() -> i64 {
    let value = Value {};
    let contract: &dyn Contract = &value;
    contract.value()
}
SOURCE
sed 's/authority(stdout_write)/authority(clock_read)/' "$work/old/main.vva" > "$work/new/main.vva"
compare_meaning 'checked IR differs' 'dyn method operation change'
grep -Eq '"ir:main".*changed=authority' "$work/output" || fail 'dyn operation change omitted comparison authority'
sed 's/drop_authority(file_close)/drop_authority(directory_close)/' "$work/old/main.vva" > "$work/new/main.vva"
compare_meaning 'checked IR differs' 'dyn drop operation change'
sed -e 's/drop_authority(file_close)/drop_authority(file_close,directory_close)/' \
    -e 's/authority(stdout_write)/authority(stdout_write,clock_read)/' "$work/old/main.vva" > "$work/dyn-ordered"
cp "$work/dyn-ordered" "$work/old/main.vva"
{
    printf '\n// contract locations are diagnostic metadata\n\n'
    sed -e 's/drop_authority(file_close,directory_close)/drop_authority(directory_close,file_close,file_close)/' \
        -e 's/authority(stdout_write,clock_read)/authority(clock_read,stdout_write,stdout_write)/' "$work/old/main.vva"
} > "$work/new/main.vva"
compare_meaning 'text differs, checked IR identical' 'dyn canonical method/drop sets and locations'

# Comparison authority facts must use the same conservative contracts as queries.
# World main has an entry authority row even though the ordinary consume helpers
# do not themselves have a host entry signature.
for surface in trait dyn callable; do
    "$compiler" compare "tests/fixtures/trait_authority/${surface}_stable_effect.vva" \
        --against "tests/fixtures/trait_authority/${surface}_stable_empty.vva" \
        --library-dir "$library" --no-store --id ir:main > "$work/output" 2> "$work/error" \
        || fail "$surface stable comparison"
    grep -Fq 'verdict="checked IR differs"' "$work/output" || fail "$surface body edit comparison control"
    if grep -Eq '"ir:main".*changed=authority|authority-(gained|lost)="[^"]+' "$work/output"; then
        fail "$surface honest body edit changed compared caller authority"
    fi
    meanings=$((meanings + 1))
done

elapsed=$(awk -v ns="$(($(date +%s%N)-started))" 'BEGIN {printf "%.3f", ns/1000000000}')
printf 'ok trait-authority transactions: %d values, %d refusals, %d stable public facts, %d meaning controls, authenticated cold/warm units and edit publication (%s s)\n' \
    "$values" "$refusals" "$facts" "$meanings" "$elapsed"
