#!/usr/bin/env bash
# Declared host-operation ceilings: source, untrusted IR, independent units,
# authenticated reuse, semantic facts and atomic checked-edit refusal.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { printf 'usage: %s COMPILER\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
library=$PWD/library
fixtures=tests/fixtures/authority_ceiling
mkdir -p target
work=$(mktemp -d "$PWD/target/authority-ceiling.XXXXXX")
started=$(date +%s%N)
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for log in "$work/error" "$work/output" "$work/contracts.err"; do
            [[ ! -s $log ]] || tail -n 60 "$log" >&2
        done
    fi
    if [[ ${VELVALIA_CEILING_KEEP:-0} == 1 ]]; then
        printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'authority-ceiling: %s\n' "$*" >&2; exit 1; }
values=0 refusals=0
for name in empty effect methods generic_good borrowed_dyn borrowed_callable; do
    for engine in native interpreter; do
        "$compiler" run "$fixtures/$name.vva" --library-dir "$library" --no-store --engine "$engine" \
            > "$work/output" 2> "$work/error" || fail "$name/$engine source"
        [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$name/$engine result"
        values=$((values + 1))
    done
    "$compiler" ir "$fixtures/$name.vva" --library-dir "$library" --no-store -o "$work/$name.vvair" \
        > "$work/output" 2> "$work/error" || fail "$name IR export"
    grep -q '^authority ' "$work/$name.vvair" || fail "$name lost its bound in text IR"
    for engine in native interpreter; do
        "$compiler" run "$work/$name.vvair" --no-store --engine "$engine" \
            > "$work/output" 2> "$work/error" || fail "$name/$engine IR"
        [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$name/$engine IR result"
        values=$((values + 1))
    done
done
# Optimizer rechecking retains bounds and cannot erase a pre-optimization refusal.
"$compiler" run "$fixtures/effect.vva" --library-dir "$library" --no-store --inline-limit 64 \
    > "$work/output" 2> "$work/error" || fail 'bounded inlined source'
[[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail 'bounded inlined result'
values=$((values + 1))

refuse_source() {
    local name=$1 location=$2 operation=$3 path=$4 engine=$5
    shift 5
    local input=$fixtures/$name.vva status=0
    "$compiler" run "$input" --library-dir "$library" --no-store --engine "$engine" "$@" \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "$name/$engine refusal status"
    grep -Fq "$input:$location: E_AUTHORITY " "$work/error" || fail "$name/$engine attribute location"
    grep -Fq "exceeds declared authority: $operation; call path: $path" "$work/error" \
        || fail "$name/$engine operation/path"
    case "$name" in
        transitive|contract_transitive)
            grep -Fq ' -> middle -> leaf' "$work/error" || fail 'two-call witness path' ;;
        recursive|contract_recursive)
            grep -Fq ' -> cycle -> ' "$work/error" || fail 'recursive component witness path' ;;
        inherent_bad|trait_impl_bad)
            grep -Eq 'function .*emit.* exceeds declared authority: stdout_write' "$work/error" || fail 'bounded method refusal' ;;
        custom_drop)
            grep -Eq 'call path: bounded -> .*drop.* -> .*stdout_write' "$work/error" || fail 'custom cleanup witness path' ;;
        generic_bad)
            grep -Eq 'function release<T=t[0-9]+;> exceeds declared authority: file_close' "$work/error" \
                || fail 'generic refusal does not identify its instance' ;;
    esac
    refusals=$((refusals + 1))
}
while IFS='|' read -r name location operation path; do
    for engine in native interpreter; do refuse_source "$name" "$location" "$operation" "$path" "$engine"; done
done <<'CASES'
direct|1:1|stdout_write|bounded
transitive|3:1|stdout_write|bounded
recursive|1:1|stdout_write|bounded
cleanup|2:1|file_close|bounded
custom_drop|3:1|stdout_write|bounded
generic_bad|1:1|file_close|release<T=t
unreachable|1:1|stdout_write|bounded
inherent_bad|3:5|stdout_write|
trait_impl_bad|4:5|stdout_write|
contract_direct|3:1|stdout_write|bounded
contract_transitive|4:1|stdout_write|bounded
contract_recursive|7:1|stdout_write|bounded
CASES
refuse_source unreachable 1:1 stdout_write bounded native --inline-limit 64
refuse_source contract_direct 3:1 stdout_write bounded native --inline-limit 64

# Unknown operation names point to the identifier; structural attribute errors
# use the same stable code and never silently discard a declared bound.
for name in unknown duplicate misplaced malformed; do
    status=0
    "$compiler" check "$fixtures/$name.vva" --library-dir "$library" --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "$name attribute refusal status"
    grep -Fq 'E_AUTHORITY ' "$work/error" || fail "$name attribute refusal code"
    if [[ $name == unknown ]]; then
        grep -Fq "$fixtures/$name.vva:1:13: E_AUTHORITY " "$work/error" || fail 'unknown identifier location'
        grep -Fq 'file_reed' "$work/error" || fail 'unknown identifier reason'
    fi
    refusals=$((refusals + 1))
done

"$compiler" check "$fixtures/trait_declaration.vva" --library-dir "$library" --no-store > "$work/output" 2> "$work/error" || fail 'trait declaration ceiling'

# A small native harness calls the independent checker directly. Neither text
# nor binary encoding is an admission proof, and imports must retain their
# authenticated bounds. The harness compares complete public fact bytes.
mkdir "$work/contracts"
sh tools/harness-closure.sh tests/fixtures/authority_ceiling.vva "$work/contracts"
cp "$fixtures/direct.vvair" "$work/contracts/direct.vvair"
cp "$fixtures/contracts.vvair" "$work/contracts/contracts.vvair"
cp "$fixtures/drop_contract.vvair" "$work/contracts/drop_contract.vvair"
cp tests/conformance/cells/ir_callable_cell.vvair "$work/contracts/callable.vvair"
cp tests/fixtures/dyn_trait/ir/dispatch.vvair "$work/contracts/dyn.vvair"
"$compiler" build main.vva --source-dir "$work/contracts" --library-dir "$library" \
    --grant out --no-store -o "$work/contracts-program" > "$work/output" 2> "$work/error" || fail 'core contract build'
"$work/contracts-program" > "$work/output" 2> "$work/contracts.err" || fail 'core contract execution'
grep -Fxq 'ok authority ceiling IR and units: text/binary refusals, honest twins, authenticated imports and exact fact/verdict parity' \
    "$work/output" || fail 'core contract result'
cat "$work/output"
"$compiler" run main.vva --source-dir "$work/contracts" --library-dir "$library" \
    --grant out --entry unit_contracts --engine interpreter --no-store \
    > "$work/output" 2> "$work/error" || fail 'unit contract identities in interpreter'
[[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail 'interpreter unit contract result'
values=$((values + 1))

# A declared ceiling is the contract charged at every call edge. Changing a
# provider body within that contract preserves the checked caller's authority.
umask 077
mkdir "$work/source" "$work/store"
head -c 32 /dev/urandom > "$work/key"
cat > "$work/source/units.vva" <<'SOURCE'
const UNITS: &[&str] = &["provider=provider.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=provider"];
const ENTRY: &str = "app::main";
SOURCE
cat > "$work/source/provider.vva" <<'SOURCE'
#[authority(stdout_write)]
pub fn emit(out: &mut Stdout) -> i64 { let _ = out; 42i64 }
#[authority()]
pub fn release<T>(value: T) { let _held = value; }
SOURCE
cat > "$work/source/app.vva" <<'SOURCE'
#[authority(stdout_write)]
pub fn bounded(out: &mut Stdout) -> i64 { crate::provider::emit(out) }
pub fn main(mut out: Stdout) {
    crate::provider::release(0i64);
    let value = bounded(&mut out);
    let _ = out.write(format!("{value}\n").as_bytes());
}
SOURCE
cat > "$work/source/whole.vva" <<'SOURCE'
mod provider;
mod app;
pub fn main(out: Stdout) { app::main(out); }
SOURCE
common=(--source-dir "$work/source" --library-dir "$library" --store "$work/store" --store-key "$work/key")
for phase in cold warm; do
    "$compiler" build-units units.vva "${common[@]}" --grant out -o "$work/$phase" \
        > "$work/$phase.stats" 2> "$work/error" || fail "$phase source units"
    "$work/$phase" > "$work/output" 2> "$work/error" || fail "$phase unit image"
    [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$phase unit value"
done
grep -Fq 'checked=2 reused=0' "$work/cold.stats" || fail 'cold units were not independently checked'
grep -Fq 'checked=0 reused=2' "$work/warm.stats" || fail 'warm units did not reuse authenticated interfaces'
cmp -s "$work/cold" "$work/warm" || fail 'warm unit image differs'
"$compiler" build whole.vva "${common[@]}" --grant out --index -o "$work/whole" \
    > "$work/output" 2> "$work/error" || fail 'whole source/index build'
"$work/whole" > "$work/whole.out"
[[ $(< "$work/whole.out") == 42 ]] || fail 'whole/unit value parity'
for id in provider::emit app::bounded; do
    "$compiler" query whole.vva "${common[@]}" --kind authority --id "$id" \
        > "$work/query" 2> "$work/error" || fail "$id authority query"
    if [[ $id == provider::emit ]]; then effects=; else effects=stdout_write; fi
    grep -Fq "reachable-effects=\"$effects\" declared-bound=\"stdout_write\" ownership-cleanup=included" "$work/query" \
        || fail "$id public fact contract"
    if [[ $id == app::bounded ]]; then
        grep 'fact=authority' "$work/query" > "$work/caller.before"
        [[ -s $work/caller.before ]] || fail 'missing caller authority fact'
    fi
done
# The provider now performs the operation its unchanged contract already
# advertises. Both whole and independent-unit callers remain admitted.
cp "$work/source/provider.vva" "$work/provider.before"
sed -i 's/let _ = out;/let _ = out.write(b"");/' "$work/source/provider.vva"
"$compiler" check-units units.vva "${common[@]}" --stats \
    > "$work/changed-check.stats" 2> "$work/error" || fail 'bounded body check-units'
grep -Fq 'checked=1 reused=1' "$work/changed-check.stats" || fail 'bounded host edit invalidated its caller'
"$compiler" build-units units.vva "${common[@]}" --grant out -o "$work/changed" \
    > "$work/changed.stats" 2> "$work/error" || fail 'callee body change within declared ceiling'
# check-units above already admitted the provider's changed body.
grep -Fq 'checked=0 reused=2 emitted=1' "$work/changed.stats" || fail 'bounded admission did not emit the fresh provider'
"$work/changed" > "$work/output" 2> "$work/error" || fail 'changed unit image'
[[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail 'changed unit value'
"$compiler" build whole.vva "${common[@]}" --grant out --index -o "$work/changed-whole" \
    > "$work/output" 2> "$work/error" || fail 'whole callee body change within declared ceiling'
"$work/changed-whole" > "$work/output" 2> "$work/error" || fail 'changed whole image'
[[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail 'changed whole value'
"$compiler" query whole.vva "${common[@]}" --kind authority --id app::bounded \
    > "$work/query" 2> "$work/error" || fail 'changed caller authority query'
grep 'fact=authority' "$work/query" > "$work/caller.after"
cmp -s "$work/caller.before" "$work/caller.after" || fail 'declared callee body changed caller authority fact'
"$compiler" query whole.vva "${common[@]}" --kind authority --id provider::emit \
    > "$work/query" 2> "$work/error" || fail 'changed provider authority query'
grep -Fq 'reachable-effects="stdout_write" declared-bound="stdout_write" ownership-cleanup=included' "$work/query" \
    || fail 'provider body summary did not reflect its new actual operation'

# Independent unit acceptance: reject an out-of-ceiling body before even opening
# a missing app source. Establish the empty-ceiling baseline before the body edit.
cp "$work/source/app.vva" "$work/app.valid"
cp "$work/source/provider.vva" "$work/provider.changed"
cp "$work/provider.before" "$work/source/provider.vva"
sed -i '1s/authority(stdout_write)/authority()/' "$work/source/provider.vva"
"$compiler" check-units units.vva "${common[@]}" > "$work/output" 2> "$work/error" \
    || fail 'empty-ceiling unit baseline'
sed -i 's/let _ = out;/let _ = out.write(b"");/' "$work/source/provider.vva"
mv "$work/source/app.vva" "$work/app.not-visited"
status=0
"$compiler" check-units units.vva "${common[@]}" > "$work/output" 2> "$work/error" || status=$?
[[ $status == 1 && ! -s $work/output ]] || fail 'excess provider body was admitted'
grep -Fq 'provider.vva:1:1: E_AUTHORITY function provider::emit exceeds declared authority: stdout_write' \
    "$work/error" || fail 'provider refusal did not precede the absent caller'
mv "$work/app.not-visited" "$work/source/app.vva"
refusals=$((refusals + 1))

# Widen only the declared provider ceiling: the effect-free body still forces
# its previously admitted narrower caller to be checked and refused.
cp "$work/provider.before" "$work/source/provider.vva"
sed -i '1s/authority(stdout_write)/authority(stderr_write, stdout_write)/' "$work/source/provider.vva"
status=0
"$compiler" check-units units.vva "${common[@]}" > "$work/output" 2> "$work/error" || status=$?
[[ $status == 1 && ! -s $work/output ]] || fail 'widened provider reused a narrower caller'
grep -Fq 'app.vva:1:1: E_AUTHORITY function app::bounded exceeds declared authority: stderr_write' \
    "$work/error" || fail 'widened contract did not reach the caller'
refusals=$((refusals + 1))
cp "$work/provider.changed" "$work/source/provider.vva"

# Both source engines observe the baseline and edited bodies; the native unit
# image above separately proves that a reused caller links the new implementation.
for phase in before changed; do
    cp "$work/provider.$phase" "$work/source/provider.vva"
    for engine in native interpreter; do
        "$compiler" run whole.vva "${common[@]}" --grant out --engine "$engine" \
            > "$work/output" 2> "$work/error" || fail "$phase/$engine bounded unit source"
        [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$phase/$engine bounded unit value"
        values=$((values + 1))
    done
done

# Even an effect-free provider charges its declared envelope. A caller with an
# empty ceiling must refuse in both routes; the prior published image stays intact.
cp "$work/provider.before" "$work/source/provider.vva"
cp "$work/source/app.vva" "$work/app.before"
cp "$work/changed" "$work/published.before"
sed -i '1s/authority(stdout_write)/authority()/' "$work/source/app.vva"
for route in whole units; do
    status=0
    if [[ $route == whole ]]; then
        "$compiler" check whole.vva "${common[@]}" > "$work/output" 2> "$work/$route.error" || status=$?
    else
        "$compiler" build-units units.vva "${common[@]}" --grant out -o "$work/changed" \
            > "$work/output" 2> "$work/$route.error" || status=$?
    fi
    [[ $status == 1 && ! -s $work/output ]] || fail "$route ignored an effect-free callee's declared ceiling"
    grep -Fq 'app.vva:1:1: E_AUTHORITY ' "$work/$route.error" || fail "$route source-unit attribute location"
    grep -Fq 'function app::bounded exceeds declared authority: stdout_write; call path: app::bounded -> provider::emit' \
        "$work/$route.error" || fail "$route declared imported effect"
    grep -Fq 'declared ceiling' "$work/$route.error" || fail "$route omitted the declared witness"
    refusals=$((refusals + 1))
done
cmp -s "$work/published.before" "$work/changed" || fail 'refused unit rebuild published over the prior image'
cp "$work/app.before" "$work/source/app.vva"
cp "$work/provider.before" "$work/source/provider.vva"
printf '\npub fn consume(file: File) { crate::provider::release(file); }\n' >> "$work/source/app.vva"
for route in whole units; do
    status=0
    if [[ $route == whole ]]; then
        "$compiler" check whole.vva "${common[@]}" > "$work/output" 2> "$work/error" || status=$?
    else
        "$compiler" check-units units.vva "${common[@]}" > "$work/output" 2> "$work/error" || status=$?
    fi
    [[ $status == 1 && ! -s $work/output ]] || fail "$route admitted the File instance of an imported generic"
    grep -Fq 'provider.vva:3:1: E_AUTHORITY ' "$work/error" || fail "$route imported generic attribute location"
    grep -Eq 'function .*release<.*> exceeds declared authority: file_close' "$work/error" || fail "$route imported generic instance"
    refusals=$((refusals + 1))
done

# Nongeneric trait declarations and raw implementation linkage both carry
# explicit bounds; changing the method body preserves both exported contracts.
mkdir "$work/methods" "$work/method-store"
cp "$work/source/units.vva" "$work/methods/units.vva"
cat > "$work/methods/provider.vva" <<'SOURCE'
pub trait Action {
    #[authority(stdout_write)]
    fn emit(&self, out: &mut Stdout) -> i64;
}
pub struct Handler {}
impl Action for Handler {
    #[authority(stdout_write)]
    fn emit(&self, out: &mut Stdout) -> i64 { let _ = out; 42i64 }
}
SOURCE
cat > "$work/methods/app.vva" <<'SOURCE'
use crate::provider::Action;
#[authority(stdout_write)]
pub fn main(mut out: Stdout) { let value = crate::provider::Handler {}.emit(&mut out); out.write(format!("{value}\n").as_bytes()); }
SOURCE
cat > "$work/methods/whole.vva" <<'SOURCE'
mod provider;
mod app;
pub fn main(out: Stdout) { app::main(out); }
SOURCE
method_common=(--source-dir "$work/methods" --library-dir "$library" --store "$work/method-store" --store-key "$work/key")
for phase in before changed; do
    if [[ $phase == changed ]]; then
        sed -i 's/let _ = out;/let _ = out.write(b"");/' "$work/methods/provider.vva"
    fi
    "$compiler" check-units units.vva "${method_common[@]}" --stats \
        > "$work/method-$phase.stats" 2> "$work/error" || fail "$phase trait-unit check"
    if [[ $phase == before ]]; then expected='checked=2 reused=0'; else expected='checked=1 reused=1'; fi
    grep -Fq "$expected" "$work/method-$phase.stats" || fail "$phase trait-unit reuse"
    "$compiler" build-units units.vva "${method_common[@]}" --grant out -o "$work/method-$phase" \
        > "$work/output" 2> "$work/error" || fail "$phase trait-unit link"
    "$work/method-$phase" > "$work/output" 2> "$work/error" || fail "$phase trait-unit execution"
    [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$phase trait-unit value"
    values=$((values + 1))
    for engine in native interpreter; do
        "$compiler" run whole.vva "${method_common[@]}" --grant out --engine "$engine" \
            > "$work/output" 2> "$work/error" || fail "$phase/$engine trait-unit source"
        [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$phase/$engine trait-unit value"
        values=$((values + 1))
    done
done

# Applying an ordinary body edit to an unbounded callee cannot publish a source
# tree that violates its caller's bound, even with no explicit edit predicate.
mkdir "$work/edit"
cat > "$work/edit/main.vva" <<'SOURCE'
fn leaf(out: &mut Stdout) -> i64 { let _ = out; 42i64 }
#[authority()]
fn bounded(out: &mut Stdout) -> i64 { leaf(out) }
pub fn main(mut out: Stdout) -> i64 { bounded(&mut out) }
SOURCE
edit_common=(main.vva --source-dir "$work/edit" --library-dir "$library" --no-store --store-key "$work/key")
"$compiler" edit "${edit_common[@]}" --recover > "$work/output" 2> "$work/error" || fail 'writer initialization'
state() {
    (cd "$work/edit" && find . -printf '%P\t%y\t%s\t%m\n' | LC_ALL=C sort \
        && find . -type f -exec sha256sum {} + | LC_ALL=C sort)
}
cat > "$work/edit.json" <<'JSON'
{"version":1,"operations":[{"op":"replace-body","id":"leaf","source":"{ let _ = out.write(b\"changed\\n\"); 42i64 }"}]}
JSON
state > "$work/before"
status=0
"$compiler" edit "${edit_common[@]}" --request "$work/edit.json" > "$work/output" 2> "$work/error" || status=$?
[[ $status == 1 && ! -s $work/output ]] || fail 'bounded-caller edit was published'
grep -Fq 'E_AUTHORITY ' "$work/error" || fail 'edit lost ceiling diagnostic'
grep -Fq 'exceeds declared authority: stdout_write; call path: bounded -> leaf' "$work/error" || fail 'edit effect witness'
state > "$work/after"
cmp -s "$work/before" "$work/after" || fail 'refused edit changed source or writer state'
refusals=$((refusals + 1))

# Bounds are checked meaning, but their source locations and set ordering are
# diagnostic/source presentation. Absent, empty and nonempty remain distinct.
mkdir "$work/old" "$work/new"
printf 'pub fn main() -> i64 { 42i64 }\n' > "$work/old/main.vva"
printf '#[authority()]\npub fn main() -> i64 { 42i64 }\n' > "$work/new/main.vva"
compare() {
    "$compiler" compare "$work/new/main.vva" --against "$work/old/main.vva" --no-library --no-store \
        > "$work/output" 2> "$work/error" || fail 'checked meaning comparison'
}
compare
grep -Fq 'verdict="checked IR differs"' "$work/output" || fail 'absent and empty bound have the same meaning'
cp "$work/new/main.vva" "$work/old/main.vva"
printf '#[authority(stdout_write)]\npub fn main() -> i64 { 42i64 }\n' > "$work/new/main.vva"
compare
grep -Fq 'verdict="checked IR differs"' "$work/output" || fail 'ceiling operations were treated as labels'
printf '#[authority(file_read, file_close)]\npub fn main() -> i64 { 42i64 }\n' > "$work/old/main.vva"
printf '\n// diagnostic positions and repeated set members are not meaning\n    #[authority(file_close, file_read, file_close)]\npub fn main() -> i64 { 42i64 }\n' > "$work/new/main.vva"
compare
grep -Fq 'verdict="text differs, checked IR identical"' "$work/output" || fail 'ceiling positions/order changed meaning'

elapsed=$(awk -v ns="$(($(date +%s%N)-started))" 'BEGIN {printf "%.3f", ns/1000000000}')
printf 'ok authority-ceiling: %d source/IR values, %d located refusals, text/binary and unit contracts, cold/warm reuse, public facts, edit rollback and meaning (%s s)\n' \
    "$values" "$refusals" "$elapsed"
