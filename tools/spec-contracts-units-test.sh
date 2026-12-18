#!/usr/bin/env bash
# Function specifications cross authenticated unit, query and meaning boundaries.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { printf 'usage: %s COMPILER\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/spec-contracts-units.XXXXXX")
started=$(date +%s%N)
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for log in "$work/error" "$work/output" "$work/query" "$work/compare"; do
            [[ ! -s $log ]] || tail -n 60 "$log" >&2
        done
    fi
    if [[ ${VELVALIA_SPEC_KEEP:-0} == 1 ]]; then
        printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'spec-contracts-units: %s\n' "$*" >&2; exit 1; }
values=0 traps=0

umask 077
mkdir "$work/source" "$work/unit-store" "$work/source-store" "$work/old" "$work/new"
head -c 32 /dev/urandom > "$work/key"
cat > "$work/source/units.vva" <<'SOURCE'
const UNITS: &[&str] = &["provider=provider.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=provider"];
const ENTRY: &str = "app::main";
SOURCE
cat > "$work/source/provider.vva" <<'SOURCE'
#[authority()]
#[requires(x >= 0)]
#[ensures(result > x)]
pub fn advance(mut x: i64) -> i64 { x = x + 1i64; x }
SOURCE
cat > "$work/source/app.vva" <<'SOURCE'
pub fn main(mut out: Stdout) {
    let answer = crate::provider::advance(41i64);
    let _ = out.write(format!("{answer}\n").as_bytes());
}
SOURCE
cat > "$work/source/whole.vva" <<'SOURCE'
mod provider;
mod app;
pub fn main(out: Stdout) { app::main(out); }
SOURCE
common=(--source-dir "$work/source" --library-dir "$library" --store-key "$work/key")
# Whole-source snapshots can evict the unit records needed for reuse and tampering.
unit_options=("${common[@]}" --store "$work/unit-store")
source_options=("${common[@]}" --store "$work/source-store")

unit_build() {
    local phase=$1
    shift
    "$compiler" build-units units.vva "${unit_options[@]}" --grant out -o "$work/$phase" "$@" \
        > "$work/$phase.stats" 2> "$work/error" || fail "$phase unit build"
}
image_value() {
    local image=$1 expected=$2
    "$image" > "$work/output" 2> "$work/error" || fail "$image execution"
    [[ $(< "$work/output") == "$expected" && ! -s $work/error ]] || fail "$image value"
    values=$((values + 1))
}
source_values() {
    local phase=$1 expected=$2
    for engine in native interpreter; do
        "$compiler" run whole.vva "${source_options[@]}" --grant out --engine "$engine" \
            > "$work/output" 2> "$work/error" || fail "$phase/$engine execution"
        [[ $(< "$work/output") == "$expected" && ! -s $work/error ]] || fail "$phase/$engine value"
        values=$((values + 1))
    done
}
index_source() {
    "$compiler" build whole.vva "${source_options[@]}" --grant out --index -o "$work/whole" \
        > "$work/output" 2> "$work/error" || fail 'whole-source index build'
}
query_contracts() {
    local identity=$1
    "$compiler" query whole.vva "${source_options[@]}" --kind contracts --id "$identity" \
        > "$work/query" 2> "$work/error" || fail "$identity contract query"
    grep -Fq 'fragment=checked enforcement=runtime truth=not-statically-proven parameters=entry' "$work/query" \
        || fail 'query confused fragment checking with static truth'
    grep -Fq '= arg0;' "$work/query" || fail 'query omitted entry parameter'
    grep -Fq '= result;' "$work/query" || fail 'query omitted result'
    grep -Fq 'kind=requires' "$work/query" || fail 'query omitted precondition'
    grep -Fq 'kind=ensures' "$work/query" || fail 'query omitted postcondition'
}

for phase in cold warm; do
    unit_build "$phase"
    image_value "$work/$phase" 42
done
grep -Fq 'checked=2 reused=0' "$work/cold.stats" || fail 'cold unit admission'
grep -Fq 'checked=0 reused=2 emitted=0' "$work/warm.stats" || fail 'warm unit reuse'
cmp -s "$work/cold" "$work/warm" || fail 'warm unit image differs'
source_values cold 42
index_source
image_value "$work/whole" 42
query_contracts provider::advance
grep 'fact=contract' "$work/query" > "$work/contracts.before"
instance=$(sed -n 's/^"\([^"]*\)"[[:space:]].*fact=contract.*/\1/p' "$work/query" | head -n 1)
[[ -n $instance ]] || fail 'query omitted checked-instance identity'
query_contracts "$instance"
grep 'fact=contract' "$work/query" > "$work/contracts.instance"
cmp -s "$work/contracts.before" "$work/contracts.instance" || fail 'source and checked-instance contract facts differ'

# This same-line edit changes the implementation while preserving every
# declaration, contract, source projection and exported computation fact.
# A postcondition reads entry x even after the parameter has been assigned.
sed -i 's/x + 1i64/x + 2i64/' "$work/source/provider.vva"
"$compiler" check-units units.vva "${unit_options[@]}" --stats \
    > "$work/body-check.stats" 2> "$work/error" || fail 'body-only unit check'
grep -Fq 'checked=1 reused=1' "$work/body-check.stats" || fail 'body edit invalidated caller'
unit_build body
# The preceding check admitted the new provider body. Building needs its new
# native object and can reuse both current body receipts.
grep -Fq 'checked=0 reused=2 emitted=1' "$work/body.stats" || fail 'checked body receipt did not link fresh provider'
image_value "$work/body" 43
source_values body 43
index_source
query_contracts provider::advance
grep 'fact=contract' "$work/query" > "$work/contracts.body"
cmp -s "$work/contracts.before" "$work/contracts.body" || fail 'body edit changed contract facts'

# Predicate structure is part of the checked interface, independently of whether
# the unchanged body happens to satisfy both the old and new predicates.
sed -i 's/ensures(result > x)/ensures(result >= x)/' "$work/source/provider.vva"
unit_build contract
grep -Fq 'checked=2 reused=0' "$work/contract.stats" || fail 'contract edit reused stale caller'
image_value "$work/contract" 43
source_values contract 43
index_source
query_contracts provider::advance
grep 'fact=contract' "$work/query" > "$work/contracts.changed"
! cmp -s "$work/contracts.before" "$work/contracts.changed" || fail 'predicate edit preserved old query facts'
grep 'kind=ensures' "$work/query" | grep -Fq ' >= ' || fail 'query did not print changed predicate'

assert_discharge_refusal() {
    local reason=$1 phase=$2 route
    local -a command
    for route in unit whole; do
        if [[ $route == unit ]]; then
            command=(build-units units.vva "${unit_options[@]}")
        else
            command=(build whole.vva "${source_options[@]}")
        fi
        if "$compiler" "${command[@]}" --grant out -o "$work/$phase-refused" > "$work/output" 2> "$work/error"; then
            fail "$phase/$route published"
        fi
        grep -Eq ":[0-9]+:[0-9]+: E_CONTRACT cannot prove $reason" "$work/error" || fail "$phase/$route refusal"
        [[ ! -e $work/$phase-refused ]] || fail "$phase/$route wrote image"
    done
}
# False predicates are well-formed contracts, not static proofs. Both engines
# and the separately linked callee enforce the same contract at runtime.
assert_trap() {
    local phase=$1 code=$2 line=$3 message=$4 status=0
    unit_build "$phase"
    "$work/$phase" > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/error ]] || fail "$phase linked trap status"
    grep -Fxq "$work/source/provider.vva:$line: $code $message" "$work/output" \
        || fail "$phase linked trap location"
    traps=$((traps + 1))
    for engine in native interpreter; do
        status=0
        "$compiler" run whole.vva "${source_options[@]}" --grant out --engine "$engine" \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$phase/$engine trap status"
        grep -Fxq "$work/source/provider.vva:$line: $code $message" "$work/error" \
            || fail "$phase/$engine trap location"
        traps=$((traps + 1))
    done
}
sed -i 's/requires(x >= 0)/requires(x > 41)/' "$work/source/provider.vva"
assert_trap require R0009 2 'precondition failed'
# Coordinates may conservatively invalidate an interface. Cached executable
# diagnostics must nevertheless name the current callee location on every route.
{ printf '// moved clause\n\n'; cat "$work/source/provider.vva"; } > "$work/provider.moved"
mv "$work/provider.moved" "$work/source/provider.vva"
assert_trap moved R0009 4 'precondition failed'
sed -i 's/requires(x > 41)/requires(x >= 0)/; s/ensures(result >= x)/ensures(result == x)/' "$work/source/provider.vva"
assert_trap ensure R0010 5 'postcondition failed'

# Checked meaning retains predicates and clause order, while diagnostic
# movement remains presentation. No source-language arithmetic enters a clause.
cat > "$work/old/main.vva" <<'SOURCE'
#[requires(x >= 0)]
#[ensures(result > x)]
fn advance(mut x: i64) -> i64 { x = x + 1i64; x }
pub fn main() -> i64 { advance(41i64) }
SOURCE
{ printf '\n// only contract positions move\n'; cat "$work/old/main.vva"; } > "$work/new/main.vva"
compare() {
    "$compiler" compare "$work/new/main.vva" --against "$work/old/main.vva" --no-library --no-store \
        > "$work/compare" 2> "$work/error" || fail 'checked meaning comparison'
}
compare
grep -Fq 'verdict="text differs, checked IR identical"' "$work/compare" || fail 'contract positions changed checked meaning'
"$compiler" compare "$work/new/main.vva" --against "$work/old/main.vva" --no-library --no-store --id ir:advance \
    > "$work/compare" 2> "$work/error" || fail 'instance meaning comparison'
! grep -Fq 'changed=instance' "$work/compare" || fail 'contract positions changed instance meaning'
sed -i 's/ensures(result > x)/ensures(result >= x)/' "$work/new/main.vva"
compare
grep -Fq 'verdict="checked IR differs"' "$work/compare" || fail 'predicate was erased from checked meaning'
grep -Fq 'changed=instance' "$work/compare" || fail 'predicate was erased from instance meaning'


# The same authenticated unit and query paths carry length observations and
# unsigned literals; returned views exercise the separately linked fat-result ABI.
cat > "$work/source/provider.vva" <<'SOURCE'
#[authority()]
#[requires(n <= input.len())]
#[requires(input.len() <= 4usize)]
#[ensures(result.len() == n)]
pub fn prefix(input: &[u8], n: usize) -> &[u8] { &input[..n] }

#[authority()]
#[requires(n <= input.len())]
#[ensures(result <= input.len())]
pub fn used(input: &[u8], other: &[u8], n: usize) -> usize { n + 0usize }
SOURCE
cat > "$work/source/app.vva" <<'SOURCE'
pub fn main(mut out: Stdout) {
    let bytes = [1u8, 2u8, 3u8];
    let count = crate::provider::used(&bytes, &bytes[..2usize], 1usize);
    let view = crate::provider::prefix(&bytes, count);
    let _ = out.write(format!("{}:{}\n", count, view.len()).as_bytes());
}
SOURCE
length_query() {
    "$compiler" query whole.vva "${source_options[@]}" --kind contracts --id "$1" \
        > "$work/query" 2> "$work/error" || fail 'length contract query'
    grep -Fq 'fragment=checked enforcement=runtime truth=not-statically-proven parameters=entry' "$work/query" \
        || fail 'length query lost enforcement labels'
}
for phase in length-cold length-warm; do
    unit_build "$phase"
    image_value "$work/$phase" '1:1'
done
grep -Fq 'checked=2 reused=0' "$work/length-cold.stats" || fail 'length cold admission'
grep -Fq 'checked=0 reused=2 emitted=0' "$work/length-warm.stats" || fail 'length warm reuse'
cmp -s "$work/length-cold" "$work/length-warm" || fail 'length warm image differs'
source_values length-cold '1:1'
index_source
length_query provider::prefix
grep -Fq '= arg0.len();' "$work/query" || fail 'query omitted input length'
grep -Fq '= result.len();' "$work/query" || fail 'query omitted returned length'
grep -Fq '= 4usize;' "$work/query" || fail 'query omitted typed unsigned bound'
grep 'fact=contract' "$work/query" > "$work/length-contracts.before"
instance=$(sed -n 's/^"\([^"]*\)"[[:space:]].*fact=contract.*/\1/p' "$work/query" | head -n 1)
[[ -n $instance ]] || fail 'length checked-instance identity missing'
length_query "$instance"
grep 'fact=contract' "$work/query" > "$work/length-contracts.instance"
cmp -s "$work/length-contracts.before" "$work/length-contracts.instance" || fail 'length source/instance facts differ'

sed -i 's/n + 0usize/n + 1usize/' "$work/source/provider.vva"
unit_build length-body
grep -Fq 'checked=1 reused=1 emitted=1' "$work/length-body.stats" || fail 'length body edit invalidated caller'
image_value "$work/length-body" '2:2'
source_values length-body '2:2'
index_source
length_query provider::prefix
grep 'fact=contract' "$work/query" > "$work/length-contracts.body"
cmp -s "$work/length-contracts.before" "$work/length-contracts.body" || fail 'length body edit changed predicates'

sed -i 's/input.len() <= 4usize/input.len() <= 3usize/' "$work/source/provider.vva"
unit_build length-bound
grep -Fq 'checked=2 reused=0' "$work/length-bound.stats" || fail 'length bound edit reused stale caller'
image_value "$work/length-bound" '2:2'
index_source
length_query provider::prefix
grep -Fq '= 3usize;' "$work/query" || fail 'length query reused old bound'
grep 'fact=contract' "$work/query" > "$work/length-contracts.bound"
! cmp -s "$work/length-contracts.before" "$work/length-contracts.bound" || fail 'length bound absent from query identity'

# Change which signature input a clause observes, preserving its node kinds.
sed -i '8s/n <= input.len()/n <= other.len()/' "$work/source/provider.vva"
unit_build length-observation
grep -Fq 'checked=2 reused=0' "$work/length-observation.stats" || fail 'changed length receiver reused stale caller'
image_value "$work/length-observation" '2:2'
index_source
length_query provider::used
grep -Fq '= arg1.len();' "$work/query" || fail 'query omitted changed input observation'

sed -i 's/ensures(result.len() == n)/ensures(result.len() < n)/' "$work/source/provider.vva"
assert_trap length-ensure R0010 4 'postcondition failed'
sed -i 's/ensures(result.len() < n)/ensures(result.len() == n)/; s/input.len() <= 3usize/input.len() <= 2usize/' "$work/source/provider.vva"
assert_discharge_refusal precondition length-require
# Empty requests bypass the provider. Nonempty requests reach its guard.
sed -i 's/crate::provider::prefix/send_prefix/g' "$work/source/app.vva"
cat >> "$work/source/app.vva" <<'SOURCE'
fn send_prefix(input: &[u8], n: usize) -> &[u8] {
    if n == 0usize { return &input[..0usize]; }
    crate::provider::prefix(input, n)
}
SOURCE
assert_trap length-require R0009 3 'precondition failed'

cat > "$work/old/main.vva" <<'SOURCE'
#[requires(input.len() <= 4usize)]
#[ensures(result == 42usize)]
fn capacity(input: &[u8]) -> usize { 42usize }
pub fn main() -> i64 { 42i64 }
SOURCE
{ printf '\n// move length contract\n'; cat "$work/old/main.vva"; } > "$work/new/main.vva"
compare
grep -Fq 'verdict="text differs, checked IR identical"' "$work/compare" || fail 'length position changed meaning'
sed -i 's/input.len() <= 4usize/input.len() <= 3usize/' "$work/new/main.vva"
compare
grep -Fq 'verdict="checked IR differs"' "$work/compare" || fail 'unsigned bound erased from checked meaning'

# Imported generic templates are authenticated producer inputs, not proofs
# for every possible T. The consumer specializes and checks all three views.
cat > "$work/source/provider.vva" <<'SOURCE'
#[authority()]
#[requires(n <= input.len())]
#[requires(input.len() <= 4usize)]
#[ensures(result.len() == n)]
pub fn prefix<T>(input: &[T], n: usize) -> &[T] { &input[..n] }

#[authority()]
#[requires(value == value)]
#[ensures(result == value)]
pub fn identity<T>(value: T) -> T { value }
SOURCE
cat > "$work/source/app.vva" <<'SOURCE'
pub fn main(mut out: Stdout) {
    let bytes = [1u8, 2u8, 3u8];
    let words = [10i64, 20i64, 30i64];
    let units = [(), (), ()];
    let a = crate::provider::prefix::<u8>(&bytes, 1usize);
    let b = crate::provider::prefix::<i64>(&words, 2usize);
    let c = crate::provider::prefix::<()>(&units, 3usize);
    let d = crate::provider::identity::<i64>(42i64);
    let _ = out.write(format!("{}:{}:{}:{}\n", a.len(), b.len(), c.len(), d).as_bytes());
}
SOURCE
for phase in generic-cold generic-warm; do
    unit_build "$phase"
    image_value "$work/$phase" '1:2:3:42'
done
grep -Fq 'checked=2 reused=0' "$work/generic-cold.stats" || fail 'generic cold admission'
grep -Fq 'checked=0 reused=2 emitted=0' "$work/generic-warm.stats" || fail 'generic warm reuse'
cmp -s "$work/generic-cold" "$work/generic-warm" || fail 'generic warm image differs'
source_values generic-cold '1:2:3:42'
index_source
length_query provider::prefix
grep -E 'fact=contract[[:space:]]' "$work/query" > "$work/generic-contracts"
[[ $(grep -c 'kind=requires' "$work/generic-contracts") == 6 ]] || fail 'missing three generic precondition pairs'
[[ $(grep -c 'kind=ensures' "$work/generic-contracts") == 3 ]] || fail 'missing three generic postconditions'
[[ $(grep -c '= arg0.len();' "$work/generic-contracts") == 6 ]] || fail 'missing generic length observations'
[[ $(grep -c '= result.len();' "$work/generic-contracts") == 3 ]] || fail 'missing generic result observations'
sed -n 's/^"\([^"]*\)"[[:space:]].*fact=contract[[:space:]].*/\1/p' "$work/generic-contracts" | sort -u > "$work/generic-instances"
[[ $(wc -l < "$work/generic-instances") == 3 ]] || fail 'generic contracts lack distinct instance identities'
while IFS= read -r instance; do
    length_query "$instance"
    grep -E 'fact=contract[[:space:]]' "$work/query" > "$work/generic-instance"
    [[ $(wc -l < "$work/generic-instance") == 3 ]] || fail 'instance query omitted clauses'
    grep -F "\"$instance\"" "$work/generic-contracts" > "$work/generic-source-instance"
    cmp -s "$work/generic-instance" "$work/generic-source-instance" || fail 'generic source and instance facts differ'
done < "$work/generic-instances"

# A template predicate edit invalidates the consumer even though the provider
# need not instantiate prefix itself.
sed -i 's/input.len() <= 4usize/input.len() <= 3usize/' "$work/source/provider.vva"
unit_build generic-bound
grep -Fq 'checked=2 reused=0' "$work/generic-bound.stats" || fail 'generic predicate reused stale consumer'
image_value "$work/generic-bound" '1:2:3:42'
index_source
length_query provider::prefix
[[ $(grep -c '= 3usize;' "$work/query") == 3 ]] || fail 'generic query reused old predicate'

# A corrupted authenticated projection must be a miss, including for templates.
unit_build generic-before-corruption
grep -Fq 'checked=0 reused=2 emitted=0' "$work/generic-before-corruption.stats" \
    || fail 'generic projections were already cold before corruption'
cmp -s "$work/generic-bound" "$work/generic-before-corruption" || fail 'warm generic image differs'
source tools/fixture-bytes.sh
projections=("$work/unit-store"/unit-source-*)
[[ -f ${projections[0]} ]] || fail 'missing retained generic projections'
for projection in "${projections[@]}"; do fixture_flip_last_byte "$projection"; done
unit_build generic-recovered --stats
grep -Fq 'checked=0 reused=2 emitted=0' "$work/generic-recovered.stats" || fail 'reconstructed projection lost independent body or native reuse'
grep -Fq '"unit_elaborate_ms":' "$work/error" || fail 'corrupt projection was not reconstructed'
image_value "$work/generic-recovered" '1:2:3:42'
cmp -s "$work/generic-bound" "$work/generic-recovered" || fail 'recovered generic image differs'

# Existing i64 admission does not license a u8 instance. Refuse before replacing
# the linked executable and before admitting any incompatible predicate node.
cp "$work/source/app.vva" "$work/generic-app.saved"
sed -i 's/identity::<i64>(42i64)/identity::<u8>(42u8)/' "$work/source/app.vva"
if "$compiler" build-units units.vva "${unit_options[@]}" --grant out -o "$work/generic-recovered" \
        > "$work/refused.stats" 2> "$work/error"; then
    fail 'incompatible imported generic instance admitted'
fi
grep -Fq 'E_CONTRACT' "$work/error" || fail 'generic instance refusal code'
grep -Fq 'a specification can read only bool, i64 or usize parameters' "$work/error" || fail 'generic instance refusal reason'
image_value "$work/generic-recovered" '1:2:3:42'
mv "$work/generic-app.saved" "$work/source/app.vva"

# False, well-typed clauses trap at the authored template location, including
# in the separately linked consumer object.
sed -i 's/input.len() <= 3usize/input.len() <= 2usize/' "$work/source/provider.vva"
assert_discharge_refusal precondition generic-require
# Empty requests bypass the provider. Nonempty requests reach its guard.
sed -i 's/crate::provider::prefix/send_prefix/g' "$work/source/app.vva"
cat >> "$work/source/app.vva" <<'SOURCE'
fn send_prefix<T>(input: &[T], n: usize) -> &[T] {
    if n == 0usize { return &input[..0usize]; }
    crate::provider::prefix::<T>(input, n)
}
SOURCE
assert_trap generic-require R0009 3 'precondition failed'
sed -i 's/input.len() <= 2usize/input.len() <= 3usize/; s/result.len() == n/result.len() < n/' "$work/source/provider.vva"
assert_trap generic-ensure R0010 4 'postcondition failed'

# Authenticated method templates retain both impl-level and method-level
# substitutions. A guard reads the signature slot following the receiver.
cat > "$work/source/provider.vva" <<'SOURCE'
pub struct Gate<T>(pub T);
impl<T> Gate<T> {
    #[requires(n <= input.len())]
    #[ensures(result == n)]
    pub fn count(&self, input: &[T], n: usize) -> usize { input[..n].len() }

    #[requires(value == value)]
    #[ensures(result == value)]
    pub fn identity<U>(&self, value: U) -> U { value }
}
SOURCE
cat > "$work/source/app.vva" <<'SOURCE'
use crate::provider::Gate;
pub fn main(mut out: Stdout) {
    let bytes = [1u8, 2u8, 3u8];
    let units = [(), (), ()];
    let a = Gate(0u8).count(&bytes, 2usize);
    let b = Gate(()).count(&units, 3usize);
    let c = Gate(()).identity::<i64>(42i64);
    let _ = out.write(format!("{}:{}:{}\n", a, b, c).as_bytes());
}
SOURCE
for phase in method-cold method-warm; do
    unit_build "$phase"
    image_value "$work/$phase" '2:3:42'
done
grep -Fq 'checked=2 reused=0' "$work/method-cold.stats" || fail 'method cold admission'
grep -Fq 'checked=0 reused=2 emitted=0' "$work/method-warm.stats" || fail 'method warm reuse'
cmp -s "$work/method-cold" "$work/method-warm" || fail 'method warm image differs'
source_values method-cold '2:3:42'
index_source
length_query 'provider::Gate<T>::count'
grep -E 'fact=contract[[:space:]]' "$work/query" > "$work/method-contracts"
[[ $(grep -c '= arg1.len();' "$work/method-contracts") == 2 ]] || fail 'method length did not skip receiver slot'
[[ $(grep -c '= arg2;' "$work/method-contracts") == 4 ]] || fail 'method scalar slot changed'
sed -n 's/^"\([^"]*\)"[[:space:]].*fact=contract[[:space:]].*/\1/p' "$work/method-contracts" | sort -u > "$work/method-instances"
[[ $(wc -l < "$work/method-instances") == 2 ]] || fail 'method impl instances lost identity'
while IFS= read -r instance; do
    length_query "$instance"
    grep -E 'fact=contract[[:space:]]' "$work/query" > "$work/method-instance"
    grep -F "\"$instance\"" "$work/method-contracts" > "$work/method-source-instance"
    cmp -s "$work/method-instance" "$work/method-source-instance" || fail 'method instance facts differ'
done < "$work/method-instances"
length_query 'provider::Gate<T>::identity'
grep -Fq 'T=(),U=i64>' "$work/query" || fail 'combined impl and method substitutions missing'
grep -Fq '= arg1;' "$work/query" || fail 'method scalar observation missing'
cp "$work/source/app.vva" "$work/method-app.saved"
sed -i 's/identity::<i64>(42i64)/identity::<u8>(42u8)/' "$work/source/app.vva"
if "$compiler" build-units units.vva "${unit_options[@]}" --grant out -o "$work/method-warm" \
        > "$work/refused.stats" 2> "$work/error"; then
    fail 'incompatible imported method instance admitted'
fi
grep -Fq 'E_CONTRACT' "$work/error" || fail 'method instance refusal code'
grep -Fq 'a specification can read only bool, i64 or usize parameters' "$work/error" || fail 'method instance refusal reason'
image_value "$work/method-warm" '2:3:42'
mv "$work/method-app.saved" "$work/source/app.vva"
sed -i 's/ensures(result == n)/ensures(result < n)/' "$work/source/provider.vva"
assert_trap method-ensure R0010 4 'postcondition failed'
grep -Fq 'checked=2 reused=0' "$work/method-ensure.stats" || fail 'method predicate reused stale consumer'

# An imported trait and generic implementation preserve declaration
# predicates and source sites independently of implementation bindings.
cat > "$work/source/provider.vva" <<'SOURCE'
pub trait Count<T> {
    #[requires(n <= input.len())]
    #[requires(input.len() <= 4usize)]
    #[ensures(result == n)]
    fn count_typed(&self, input: &[T], n: usize) -> usize;
}
pub struct Gate<T>(pub T);
impl<T> Count<T> for Gate<T> {
    fn count_typed(&self, values: &[T], count: usize) -> usize { values[..count].len() }
}
SOURCE
cat > "$work/source/app.vva" <<'SOURCE'
use crate::provider::{Count, Gate};
pub fn main(mut out: Stdout) {
    let bytes = [1u8, 2u8, 3u8];
    let units = [(), (), ()];
    let words = [1i64, 2i64, 3i64];
    let a = Gate(0u8).count_typed(&bytes, 2usize);
    let b = Gate(()).count_typed(&units, 3usize);
    let c = Gate(0i64).count_typed(&words, 1usize);
    let _ = out.write(format!("{}:{}:{}\n", a, b, c).as_bytes());
}
SOURCE
for phase in trait-cold trait-warm; do
    unit_build "$phase"
    image_value "$work/$phase" '2:3:1'
done
grep -Fq 'checked=2 reused=0' "$work/trait-cold.stats" || fail 'trait cold admission'
grep -Fq 'checked=0 reused=2 emitted=0' "$work/trait-warm.stats" || fail 'trait warm reuse'
cmp -s "$work/trait-cold" "$work/trait-warm" || fail 'trait warm image differs'
source_values trait-cold '2:3:1'
index_source
trait_id='<provider::Gate<T> as provider::Count<T>>::count_typed'
length_query "$trait_id"
grep -E 'fact=contract[[:space:]]' "$work/query" > "$work/trait-contracts"
[[ $(grep -c 'kind=requires' "$work/trait-contracts") == 6 ]] || fail 'trait instances lost inherited preconditions'
[[ $(grep -c 'kind=ensures' "$work/trait-contracts") == 3 ]] || fail 'trait instances lost inherited postconditions'
[[ $(grep -c '= arg1.len();' "$work/trait-contracts") == 6 ]] || fail 'trait signature positions changed'
sed -n 's/^"\([^"]*\)"[[:space:]].*fact=contract[[:space:]].*/\1/p' "$work/trait-contracts" | sort -u > "$work/trait-instances"
[[ $(wc -l < "$work/trait-instances") == 3 ]] || fail 'trait instances lost identity'
while IFS= read -r instance; do
    length_query "$instance"
    grep -E 'fact=contract[[:space:]]' "$work/query" > "$work/trait-instance"
    grep -F "\"$instance\"" "$work/trait-contracts" > "$work/trait-source-instance"
    cmp -s "$work/trait-instance" "$work/trait-source-instance" || fail 'trait source and instance facts differ'
done < "$work/trait-instances"
sed -i 's/input.len() <= 4usize/input.len() <= 3usize/' "$work/source/provider.vva"
unit_build trait-bound
grep -Fq 'checked=2 reused=0' "$work/trait-bound.stats" || fail 'trait contract edit reused stale consumer'
image_value "$work/trait-bound" '2:3:1'
index_source
length_query "$trait_id"
[[ $(grep -c '= 3usize;' "$work/query") == 3 ]] || fail 'trait query reused stale predicate'
cp "$work/source/provider.vva" "$work/trait-provider.saved"
sed -i '/^    fn count_typed(\&self, values/i\    #[requires(count < values.len())]' "$work/source/provider.vva"
if "$compiler" build-units units.vva "${unit_options[@]}" --grant out -o "$work/trait-warm" \
        > "$work/refused.stats" 2> "$work/error"; then
    fail 'stronger imported generic trait precondition admitted'
fi
grep -Fq 'implementation preconditions must exactly match the trait declaration' "$work/error" || fail 'trait instance refusal reason'
image_value "$work/trait-warm" '2:3:1'
mv "$work/trait-provider.saved" "$work/source/provider.vva"
sed -i 's/ensures(result == n)/ensures(result < n)/' "$work/source/provider.vva"
assert_discharge_refusal 'inherited postcondition' trait-ensure
# The empty-input alternative makes the return depend on the input shape.
sed -i 's/{ values\[\.\.count\].len() }/{ if values.len() == 0usize { return 0usize; } values[..count].len() }/' "$work/source/provider.vva"
assert_trap trait-ensure R0010 4 'postcondition failed'
grep -Fq 'checked=2 reused=0' "$work/trait-ensure.stats" || fail 'trait predicate reused stale consumer'

elapsed=$(awk -v ns="$(($(date +%s%N)-started))" 'BEGIN {printf "%.3f", ns/1000000000}')
printf 'ok spec-contracts-units: %d values, %d located traps, cold/warm and body/contract invalidation, authenticated query facts and checked meaning (%s s)\n' \
    "$values" "$traps" "$elapsed"
