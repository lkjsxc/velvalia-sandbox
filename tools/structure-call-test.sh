#!/usr/bin/env bash
# Authored call identities select exact checked edits through the existing writer.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
authored="$PWD/tools/fixtures/structure-call"
mkdir -p target
fixture=$(mktemp -d "$PWD/target/compiler-structure-call.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for output in "$fixture/plan" "$fixture/error"; do
            [[ ! -f "$output" ]] || cat "$output" >&2
        done
    fi
    rm -rf -- "$fixture"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
umask 077
head -c 32 /dev/urandom > "$fixture/key"
mkdir "$fixture/store"
fail() { printf 'structure-call: %s\n' "$*" >&2; exit 1; }
replace_fixture() {
    local name=$1 source=$2
    if ! cmp -s -- "$source" "$authored/$name.before.vva"; then
        printf 'structure-call fixture: %s: unexpected input bytes\n' "$name" >&2
        return 1
    fi
    cat < "$authored/$name.after.vva" > "$source"
}
setup() {
    project="$fixture/$1"
    mkdir -p "$project"
    common=(main.vva --source-dir "$project" --no-library)
}
index() {
    "$compiler" build "${common[@]}" --index --store "$fixture/store" --store-key "$fixture/key" \
        -o "$fixture/image" > "$fixture/index" 2> "$fixture/error"
    pin=$(awk '$1=="VELVALIA_SNAPSHOT" { print $2 }' "$fixture/index")
    [[ ${#pin} == 64 ]] || fail 'missing snapshot identity'
}
query() {
    "$compiler" query "${common[@]}" --store "$fixture/store" --store-key "$fixture/key" \
        --snapshot "$pin" --kind "$1" --id "$2" --depth 2 --limit 256 --bytes 131072
}
call_id() {
    query outline "$1" > "$fixture/outline"
    grep -q 'cursor=none' "$fixture/outline" || fail 'fixture outline needs continuation'
    perl -MJSON::PP - "$2" "${3:-1}" "$fixture/outline" <<'PERL'
use strict; use warnings;
my ($wanted, $ordinal, $path) = @ARGV;
open my $file, '<:raw', $path or die "$path: $!";
my @ids;
while (<$file>) {
    my ($id, $rest) = split /\t/, $_, 2;
    next unless defined $rest && $rest =~ /\bfact=signature\tkind=call-site text=("(?:[^"\\]|\\.)*")/;
    push @ids, decode_json($id) if decode_json($1) eq $wanted;
}
die "call not found: $wanted occurrence $ordinal\n" unless $ordinal > 0 && $ordinal <= @ids;
print $ids[$ordinal - 1], "\n";
PERL
}
generated_id() {
    query outline "$1" > "$fixture/generated.out"
    grep -q 'cursor=none' "$fixture/generated.out" || fail 'generated outline needs continuation'
    perl -MJSON::PP -ne 'if (/\bkind=call-site\b/ && /origin=generated/) { my ($id)=split /\t/; print decode_json($id), "\n"; $found=1; last } END { die "missing generated call\n" unless $found }' "$fixture/generated.out"
}
digest() {
    query meta "$1" > "$fixture/meta"
    sed -n 's/.* item-sha256=\([0-9a-f]*\).*/\1/p' "$fixture/meta"
}
operation() {
    perl -MJSON::PP -e 'my ($id,$source,$expect)=@ARGV; my %op=(op=>"replace-call",id=>$id,source=>$source); $op{expect}=$expect if length $expect; print encode_json(\%op)' "$1" "$2" "${3:-}"
}
request() { printf '{"version":1,"operations":[%s]}\n' "$1" > "$fixture/request.json"; }
snapshot() {
    (
        cd "$project"
        find . \( -name '*.vva' -o -name '.velvalia-edit.generation' \) -printf '%y %P %l\n'
        find . -type f \( -name '*.vva' -o -name '.velvalia-edit.generation' \) -exec sha256sum {} +
    ) | LC_ALL=C sort > "$1"
}
edit() {
    "$compiler" edit "${common[@]}" --no-store --store-key "$fixture/key" \
        --request "$fixture/request.json" "$@" > "$fixture/plan" 2> "$fixture/error"
}
apply() {
    edit
    grep -q 'mode=apply' "$fixture/plan" || fail 'missing apply receipt'
    [[ ! -e "$project/.velvalia-edit.pending" ]] || fail 'successful edit left pending state'
}
refuse() {
    local expected=$1 status=0
    shift
    snapshot "$fixture/before"
    edit "$@" || status=$?
    [[ $status == 1 ]] || fail "expected refusal $expected, got exit $status"
    [[ ! -s "$fixture/plan" ]] || fail 'refusal emitted a success plan'
    grep -Fq "$expected" "$fixture/error" || fail "missing refusal $expected"
    snapshot "$fixture/after"
    cmp "$fixture/before" "$fixture/after"
    [[ ! -e "$project/.velvalia-edit.pending" ]] || fail 'refusal left pending state'
}
value() {
    local engine actual
    for engine in native interpreter; do
        actual=$("$compiler" run "${common[@]}" --no-store --engine "$engine")
        [[ $actual == "$1" ]] || fail "$engine returned $actual, expected $1"
    done
}

# One of two equal calls, precedence, a trailing comment, and three files.
setup primary
cat > "$project/main.vva" <<'SOURCE'
mod left;
mod right;
mod untouched;
fn step(value: i64) -> i64 { value + 1i64 }
fn main() -> i64 { left::run() + right::run() + step(4i64) + step(4i64) }
SOURCE
printf '%s\n' 'pub fn run() -> i64 { 2i64 * crate::step(1i64) }' > "$project/left.vva"
printf '%s\n' 'pub fn run() -> i64 { crate::step(2i64) }' > "$project/right.vva"
printf '%s\n' '// untouched bytes: π' 'pub fn unused() -> i64 { 7i64 }' > "$project/untouched.vva"
index
left=$(call_id left::run 'crate::step(1i64)')
right=$(call_id right::run 'crate::step(2i64)')
second=$(call_id main 'step(4i64)' 2)
expected=$(digest "$second")
[[ ${#expected} == 64 ]] || fail 'missing call item digest'
original_source=$(awk '{ for (i=1;i<=NF;i++) if ($i ~ /^source=[0-9a-f]+$/) print substr($i,8) }' "$fixture/meta")
[[ ${#original_source} == 64 ]] || fail 'missing original source digest'
request "$(operation "$left" '3i64 + 4i64'),$(operation "$right" 'crate::step(4i64) // keep the closing group on its own line'),$(operation "$second" '10i64' "$expected")"
snapshot "$fixture/before"
edit --dry-run
grep -q 'mode=dry-run' "$fixture/plan"
snapshot "$fixture/after"
cmp "$fixture/before" "$fixture/after"
[[ ! -e "$project/.velvalia-edit.pending" ]]
apply
mkdir "$fixture/desired"
cat > "$fixture/desired/main.vva" <<'SOURCE'
mod left;
mod right;
mod untouched;
fn step(value: i64) -> i64 { value + 1i64 }
fn main() -> i64 { left::run() + right::run() + step(4i64) + (
10i64
) }
SOURCE
cat > "$fixture/desired/left.vva" <<'SOURCE'
pub fn run() -> i64 { 2i64 * (
3i64 + 4i64
) }
SOURCE
cat > "$fixture/desired/right.vva" <<'SOURCE'
pub fn run() -> i64 { (
crate::step(4i64) // keep the closing group on its own line
) }
SOURCE
printf '%s\n' '// untouched bytes: π' 'pub fn unused() -> i64 { 7i64 }' > "$fixture/desired/untouched.vva"
for file in main left right untouched; do cmp "$project/$file.vva" "$fixture/desired/$file.vva"; done
"$compiler" compare "${common[@]}" --against main.vva --against-source-dir "$fixture/desired" \
    --no-store > "$fixture/comparison"
grep -Fq 'verdict="text identical, checked IR identical"' "$fixture/comparison"
value 34

# Every refusal checks all source files, not only the selected one.
index
current=$(call_id main 'step(4i64)')
right=$(call_id right::run 'crate::step(4i64)')
printf '{"version":1,"snapshot":"%s","operations":[%s]}\n' "$original_source" "$(operation "$current" '0i64')" > "$fixture/request.json"
refuse E_EDIT_STALE
request "$(operation "$current" '0i64' wrong)"
refuse E_EDIT_STALE
request "$(operation main '0i64')"
refuse E_EDIT_CALL_SITE
request "$(operation "$current" '0i64'),$(operation "$right" 'false')"
refuse E_EDIT_CHECK
request "{\"op\":\"replace-call\",\"id\":\"$current\",\"source\":\"0i64\",\"unexpected\":true}"
refuse E_EDIT_REQUEST
while IFS= read -r fragment; do
    request "$(operation "$current" "$fragment")"
    refuse E_EDIT_EXPRESSION
done <<'FRAGMENTS'

1i64; 2i64
1i64;
1i64 2i64
{ let broken = ; 1i64 }
let value = 1i64;
fn escaped() -> i64 { 9i64 }
1i64 } // escaped wrapper
1i64) } // escaped parenthesized wrapper
1i64) + 2i64 + (3i64
(1i64
{ 1i64 } ) + (2i64
FRAGMENTS
# A token edit elsewhere in the same function invalidates the old body epoch.
replace_fixture body-epoch "$project/main.vva"
request "$(operation "$current" '0i64')"
refuse E_EDIT_IDENTITY


# Token epochs survive trivia, while expect still binds exact selected bytes.
setup trivia
cat > "$project/main.vva" <<'SOURCE'
fn step(value: i64) -> i64 { value + 1i64 }
fn main() -> i64 { step(1i64) }
SOURCE
# A one-byte change outside the trivia insertion point must leave the input intact.
changed_source='fn step(value: i64) -> i64 { value + 2i64 }
fn main() -> i64 { step(1i64) }'
printf '%s\n' "$changed_source" > "$fixture/changed.vva"
substitution_status=0
substitution_error=$(replace_fixture body-trivia "$fixture/changed.vva" 2>&1) || substitution_status=$?
[[ $substitution_status == 1 ]] || fail "expected changed source refusal, got exit $substitution_status"
[[ $substitution_error == 'structure-call fixture: body-trivia: unexpected input bytes' ]] ||
    fail "unexpected substitution diagnostic: $substitution_error"
cmp "$fixture/changed.vva" <(printf '%s\n' "$changed_source")
index
selected=$(call_id main 'step(1i64)')
expected=$(digest "$selected")
replace_fixture body-trivia "$project/main.vva"
request "$(operation "$selected" 'step(2i64)' "$expected")"
apply
value 3
index
selected=$(call_id main 'step(2i64)')
expected=$(digest "$selected")
replace_fixture call-trivia "$project/main.vva"
request "$(operation "$selected" 'step(4i64)' "$expected")"
refuse E_EDIT_STALE
request "$(operation "$selected" 'step(4i64)')"
apply
value 5

setup nested
cat > "$project/main.vva" <<'SOURCE'
fn step(value: i64) -> i64 { value + 1i64 }
fn main() -> i64 { step(step(1i64)) }
SOURCE
index
outer=$(call_id main 'step(step(1i64))')
inner=$(call_id main 'step(1i64)')
request "$(operation "$outer" '8i64'),$(operation "$inner" '4i64')"
refuse E_EDIT_OVERLAP

# Projection parentheses must not turn a bare comma list into a tuple expression.
setup tuple
cat > "$project/main.vva" <<'SOURCE'
fn pair() -> (i64, i64) { (1i64, 2i64) }
fn main() -> i64 { let values = pair(); values.0 + values.1 }
SOURCE
index
selected=$(call_id main 'pair()')
request "$(operation "$selected" '40i64, 2i64')"
refuse E_EDIT_EXPRESSION
request "$(operation "$selected" '(40i64, 2i64)')"
apply
value 42

# A value slot admits block-led arithmetic and casts; statement parsing does not.
while IFS='|' read -r name fragment; do
    setup "expression_$name"
    printf '%s\n' 'fn step() -> i64 { 0i64 }' 'fn main() -> i64 { step() }' > "$project/main.vva"
    index
    selected=$(call_id main 'step()')
    request "$(operation "$selected" "$fragment")"
    apply
    mkdir "$fixture/desired_$name"
    printf 'fn step() -> i64 { 0i64 }\nfn main() -> i64 { (\n%s\n) }\n' "$fragment" > "$fixture/desired_$name/main.vva"
    cmp "$project/main.vva" "$fixture/desired_$name/main.vva"
    "$compiler" compare "${common[@]}" --against main.vva --against-source-dir "$fixture/desired_$name" \
        --no-store > "$fixture/comparison"
    grep -Fq 'verdict="text identical, checked IR identical"' "$fixture/comparison"
    value 42
done <<'EXPRESSIONS'
block|{ 40i64 } + 2i64
if|if true { 40i64 } else { 0i64 } + 2i64
match|match 0i64 { 0i64 => 40i64, _ => 0i64 } + 2i64
cast|{ 42i32 } as i64
closure|(|value| value)(42i64)
EXPRESSIONS

# The parser's grouping-free AST must not authorize an incomplete written span.
setup grouped
cat > "$project/main.vva" <<'SOURCE'
struct Number { value: i64 }
impl Number { fn read(&self) -> i64 { self.value } }
fn step(value: i64) -> i64 { value + 1i64 }
fn main() -> i64 { let value = Number { value: 2i64 }; (step)(1i64) + (value).read() }
SOURCE
index
for text in 'step)(1i64)' 'value).read()'; do
    selected=$(call_id main "$text")
    request "$(operation "$selected" '3i64')"
    refuse E_EDIT_CALL_SITE
done

# Generic and method scopes are checked in place, with no detached name resolution.
setup scoped
cat > "$project/main.vva" <<'SOURCE'
struct Number { value: i64 }
impl Number { fn plus(&self, extra: i64) -> i64 { self.value + extra } }
fn identity<T>(value: T) -> T { value }
fn transform<T>(value: T) -> T { identity(value) }
fn main() -> i64 { let number = Number { value: 2i64 }; number.plus(transform(3i64)) }
SOURCE
index
generic=$(call_id transform 'identity(value)')
method=$(call_id main 'number.plus(transform(3i64))')
request "$(operation "$generic" value),$(operation "$method" 'number.plus(transform(5i64))')"
apply
value 7

setup macro_replacement
cat > "$project/main.vva" <<'SOURCE'
macro_rules! increase { ($value:expr) => { $value + 1i64 }; }
fn step(value: i64) -> i64 { value }
fn main() -> i64 { step(1i64) }
SOURCE
index
selected=$(call_id main 'step(1i64)')
request "$(operation "$selected" 'increase!(5i64)')"
apply
value 6

# Expansion anchors, including derive calls, are never writable call expressions.
setup generated
common=(main.vva --source-dir "$project" --library-dir "$PWD/library")
cat > "$project/main.vva" <<'SOURCE'
macro_rules! make { () => { fn generated() -> i64 { step(1i64) } }; }
make!();
#[derive(Debug)]
struct Packet { value: i64 }
fn step(value: i64) -> i64 { value + 1i64 }
fn main() -> i64 { let _ = format!("{:?}", Packet { value: 0i64 }); generated() }
SOURCE
index
for owner in macro-expansion:0 '<Packet as std::fmt::Debug>::fmt'; do
    selected=$(generated_id "$owner")
    request "$(operation "$selected" '0i64')"
    refuse E_EDIT_GENERATED_SOURCE
done

# Editing an undemanded library call promotes the full library checking frontier.
setup library_promotion
mkdir "$project/library"
common=(main.vva --source-dir "$project" --library-dir "$project/library")
printf '%s\n' 'fn main() -> i64 { 0i64 }' > "$project/main.vva"
cat > "$project/library/lib.vva" <<'SOURCE'
pub fn helper(value: i64) -> i64 { value + 1i64 }
pub fn unused() -> i64 { helper(1i64) }
SOURCE
index
selected=$(call_id std::unused 'helper(1i64)')
request "$(operation "$selected" false)"
refuse E_EDIT_CHECK
request "$(operation "$selected" 'helper(4i64)')"
apply
grep -q 'library-validation=all' "$fixture/plan"
printf '%s\n' 'fn main() -> i64 { std::unused() }' > "$project/probe.vva"
for engine in native interpreter; do
    [[ $("$compiler" run probe.vva --source-dir "$project" --library-dir "$project/library" --no-store --engine "$engine") == 5 ]]
done
# Value-expression validation retains its first refusal before any candidate edit.
qualified_refusals=0
for configuration in off on; do
    setup "qualified_fragments_$configuration"
    common+=(--debug-assertions "$configuration")
    printf '%s\n' 'fn step() -> i64 { 0i64 }' 'fn main() -> i64 { step() }' > "$project/main.vva"
    index
    selected=$(call_id main 'step()')
    while IFS='|' read -r fragment cause; do
        request "$(operation "$selected" "$fragment")"
        refuse E_EDIT_EXPRESSION --dry-run
        grep -Fq "$cause" "$fixture/error" || fail 'qualified dry-run changed first cause'
        refuse E_EDIT_EXPRESSION
        grep -Fq "$cause" "$fixture/error" || fail 'qualified apply changed first cause'
        qualified_refusals=$((qualified_refusals + 2))
    done <<'QUALIFIED'
{ unsafe fn denied() {} 1i64 }|unsupported construct: unsafe
{ #[cfg(all())] unsafe fn denied() {} 1i64 }|unsupported construct: unsafe
{ #[doc = "["] unsafe fn denied() {} 1i64 }|ordinary statements support only cfg or rustfmt::skip attributes
{ pub static SLOT: fn() = sibling; fn sibling() {} 1i64 }|static type requires storage outside immutable image data
{ unsafe impl Marker { fn denied() {} } 1i64 }|unsupported construct: unsafe
{ unsafe trait Guard { fn denied() {} } 1i64 }|unsupported construct: unsafe
{ unsafe fn malformed(value: ) {} fn sibling() {} 1i64 }|unsupported construct: unsafe
QUALIFIED
    request "$(operation "$selected" '{ let plain = |value: i64| value; plain(42i64) }')"
    apply
    value 42
done
printf 'ok qualified expression edits: %s exact-cause dry-run/apply refusals and accepted closure twins in both configurations\n' "$qualified_refusals"
printf 'ok call transactions: exact checked meaning, source bytes, both engines, scopes, epochs, generated origins and atomic refusals\n'
