#!/usr/bin/env bash
# Run an isolated observation against a compiler built from the submitted sources.
# Exit 1 is a failed observation; 2 means the case has no oracle.
set -euo pipefail
id=$1
compiler=$(realpath "$2")
library=$(realpath "$3")
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
cd "$fixture"
mkdir source store
head -c 32 /dev/urandom > key
common=(main.vva --source-dir "$fixture/source" --no-library)
store=(--store "$fixture/store" --store-key "$fixture/key")
fail() { echo "behavior case $id: $*" >&2; exit 1; }
index() {
    "$compiler" build "${common[@]}" "${store[@]}" --index -o image > build.log 2>&1 || { cat build.log >&2; fail index; }
    snapshot=$(awk '$1=="VELVALIA_SNAPSHOT"{print $2}' build.log)
    [[ ${#snapshot} == 64 ]] || fail snapshot
}
query() { "$compiler" query "${common[@]}" "${store[@]}" --snapshot "$snapshot" --kind "$1" --id "$2" --limit 80; }
expect() { grep -Eq -- "$1" "$2" || { cat "$2" >&2; fail "missing: $1"; }; }
reject() { if grep -Eq -- "$1" "$2"; then cat "$2" >&2; fail "unexpected: $1"; fi; }
apply() {
    printf '%s\n' "$1" > request
    "$compiler" edit "${common[@]}" --no-store --store-key "$fixture/key" --request "$fixture/request" > plan 2> error || { cat error >&2; fail edit; }
    test ! -e source/.velvalia-edit.pending
}
case "$id" in
1)
    # Historical capability-annotation regression and independent shadow control.
    for capability in ForeignSession Image Channel Worker ReadRegion; do
        printf 'fn discard(value: %s) -> i64 { 7i64 }\nfn caller(value: %s) -> i64 { discard(value) }\npub fn probe() -> i64 { 0i64 }\n' "$capability" "$capability" > source/main.vva
        apply '{"version":1,"operations":[{"op":"change-signature","id":"discard","parameters":[]}]}'
        expect "let .*: $capability =" source/main.vva
        test "$("$compiler" run source/main.vva --no-library --no-store)" = 0
    done
    printf '%s\n' 'mod other { pub struct Image { pub value: i64 } } fn discard(value: Image) -> i64 { 7i64 } fn caller(value: Image) -> i64 { discard(value) } pub fn probe() -> i64 { 0i64 }' > source/main.vva
    cp source/main.vva before
    printf '%s\n' '{"version":1,"operations":[{"op":"change-signature","id":"discard","parameters":[]}]}' > request
    if "$compiler" edit "${common[@]}" --no-store --store-key "$fixture/key" --request "$fixture/request" > plan 2> error; then fail 'shadow accepted'; fi
    expect E_EDIT_TYPE_IDENTITY error
    cmp before source/main.vva
    test ! -e source/.velvalia-edit.pending
    ;;
4)
    # Instrumented pages-read counts decoded logical requests, not raw reads.
    printf 'fn leaf() -> i64 { 1i64 }\nfn empty() -> i64 { 0i64 }\nfn main() -> i64 { 0i64' > source/main.vva
    for ((i=0;i<35;i++)); do printf ' + leaf()' >> source/main.vva; done
    printf ' }\n' >> source/main.vva
    index
    query references main > facts
    cat facts
    read -r count work <<< "$(sed -n 's/.*cursor=none facts=\([0-9]*\) pages-read=\([0-9]*\).*/\1 \2/p' facts)"
    test "$count" -gt 16
    test "$work" -eq "$(((count+15)/16))"
    query references empty > facts
    cat facts
    expect 'fact=empty-indexed-result' facts
    expect 'cursor=none facts=1 pages-read=2' facts
    ;;
5)
    cat > source/main.vva <<'SOURCE'
struct Record { number: i64 }
pub fn observe(value: Record) -> i64 { let Record { ref number } = value; *number }
pub fn ordinary(value: Record) -> i64 { let Record { number } = value; number }
pub fn explicit(value: Record) -> i64 { let Record { number: ref renamed } = value; *renamed }
pub fn main() -> i64 { observe(Record { number: 9i64 }) }
SOURCE
    index
    for name in observe ordinary explicit; do
        query references "$name" > facts
        if [[ $name = explicit ]]; then kind=pattern-field; else kind=pattern-field-shorthand; fi
        expect "^\"Record::field:number\".*kind=$kind( |$)" facts
        while read -r begin end; do
            test "$(dd if=source/main.vva bs=1 skip="$begin" count="$((end-begin))" status=none)" = number
        done < <(sed -n 's/^"Record::field:number".*start=\([0-9]*\) end=\([0-9]*\) kind=pattern-field[^ ]*.*/\1 \2/p' facts)
    done
    ;;
7)
    cat > source/main.vva <<'SOURCE'
mod helpers { pub struct Counter { pub value: i64 } }
use helpers::Counter as CounterAlias;
pub fn borrowed_type<'a>(value: &'a mut helpers::Counter) -> i64 { value.value }
pub fn double_borrowed(value: &&helpers::Counter) -> i64 { value.value }
pub fn borrowed_alias(value: &CounterAlias) -> i64 { value.value }
pub fn main() -> i64 { 0i64 }
SOURCE
    index
    for name in borrowed_type double_borrowed; do
        query references "$name" > facts
        expect '"helpers::Counter".*kind=type' facts
        expect '"helpers".*kind=qualification' facts
        reject 'kind=implicit-source' facts
    done
    query references borrowed_alias > facts
    expect '"helpers::Counter".*kind=alias-type' facts
    ;;
12)
    printf '%s\n' 'struct Data { n: i64 } fn combine(value: &Data, add: i64) -> i64 { value.n + add } fn main() -> i64 { let data = Data { n: 3i64 }; combine(&data, 4i64) }' > source/main.vva
    apply '{"version":1,"operations":[{"op":"change-signature","id":"combine","parameters":["combine::param:add","combine::param:value"]}]}'
    expect 'crate::Data' source/main.vva
    test "$("$compiler" run source/main.vva --no-library --no-store)" = 7
    ;;
3)
    mkdir source/library
    cp "$library/bytes.vva" source/library/bytes.vva
    cp source/library/bytes.vva original
    printf '%s\n' 'fn main() -> i64 { let _ = include_bytes!("library/bytes.vva"); 42i64 }' > source/main.vva
    cp source/main.vva before
    # Preserve the following AST spans so unrelated span checks cannot hide origin confusion.
    body_length=$(awk '/^pub fn append_bytes/{inside=1; first=1} inside{if(first){sub(/^[^{]*/, "");first=0} n+=length($0)+1;if($0=="}"){print n-1;exit}}' original)
    test "$body_length" -ge 13
    printf -v padded '%-*s' "$body_length" '{ missing() }'
    jq -n --arg padded "$padded" '{version:1,operations:[{op:"replace-body",id:"std::bytes::append_bytes",source:$padded}]}' > request
    for mode in dry apply; do
        options=(--dry-run)
        if [[ $mode = apply ]]; then options=(--store-key "$fixture/key"); fi
        if (cd source; "$compiler" edit main.vva --no-store --request "$fixture/request" "${options[@]}" > "$fixture/plan" 2> "$fixture/error"); then fail 'embedded edit accepted'; fi
        expect E_EDIT_EMBEDDED error
        expect --library-dir error
        cmp original source/library/bytes.vva
        cmp before source/main.vva
        test ! -e source/.velvalia-edit.pending
    done
    ;;
8)
    cat > source/main.vva <<'SOURCE'
mod types { pub struct Item { pub value: i64 } impl Item { pub fn new() -> Self { Self { value: 21i64 } } } }
mod generic { pub struct Record<T> { pub value: T } impl<T> Record<T> { pub fn new(value: T) -> Self { Self { value } } } }
fn main() -> i64 { types::Item::new().value + generic::Record::new(5i64).value }
SOURCE
    index
    query references types::Item::new > facts
    expect '^"types::Item".*kind=alias-constructor$' facts
    expect '^"types::Item::field:value".*kind=constructor-field$' facts
    read -r begin end <<< "$(sed -n 's/^"types::Item".*start=\([0-9]*\) end=\([0-9]*\) kind=alias-constructor$/\1 \2/p' facts)"
    test "$(dd if=source/main.vva bs=1 skip="$begin" count="$((end-begin))" status=none)" = Self
    query references 'generic::Record<T>::new' > facts
    expect '^"generic::Record".*kind=alias-constructor$' facts
    mkdir lib
    printf '%s\n' 'fn main() -> i64 { 0i64 }' > source/main.vva
    cat > lib/lib.vva <<'SOURCE'
pub struct Actual { pub value: i64 }
impl Actual {
    pub fn construct() -> Self { Self { value: 1i64 } }
    pub fn outer() -> i64 { fn nested_self_constructor() -> i64 { let _ = Self { value: 2i64 }; 0i64 } 0i64 }
}
pub trait Abstract { fn make() -> Self { Self { value: 3i64 } } }
SOURCE
    rm -rf store; mkdir store
    common=(main.vva --source-dir "$fixture/source" --library-dir "$fixture/lib")
    index
    for identity in std::nested_self_constructor std::Abstract::make; do
        query references "$identity" > facts
        expect 'kind=constructor claim=partial' facts
        reject 'kind=alias-constructor' facts
    done
    query references std::Actual::construct > facts
    expect '^"std::Actual".*kind=alias-constructor$' facts
    ;;
9)
    mkdir lib
    printf '%s\n' 'fn main() -> i64 { 0i64 }' > source/main.vva
    cat > lib/lib.vva <<'SOURCE'
pub mod scope {
    pub fn target() -> i64 { 7i64 }
    pub fn unshadowed(target: i64) -> i64 { target }
    pub fn top_local() -> i64 { let target = 3i64; target }
    pub fn shadowed(target: i64) -> i64 { let target = target + 1i64; target }
    pub fn before() -> i64 { let first = target(); let target = 1i64; first + target }
    pub fn initializer() -> i64 { let target = target(); target }
    pub fn nested_block() -> i64 { { let target = 1i64; let _ = target; } target() }
    pub fn closure_shadow(target: i64) -> i64 { (|target: i64| -> i64 { target })(1i64) }
    pub fn outer(target: i64) -> i64 { fn inner() -> i64 { target() } inner() + target }
    pub const SOURCE: i64 = 9i64;
    pub fn item_boundary(SOURCE: i64) -> i64 { const N: i64 = SOURCE; N + SOURCE }
}
SOURCE
    common=(main.vva --source-dir "$fixture/source" --library-dir "$fixture/lib")
    index
    query references std::scope::unshadowed > facts
    expect '^"std::scope::unshadowed::param:target".*kind=local-value' facts
    reject 'kind=lexical-name' facts
    query references std::scope::top_local > facts
    local_identity=$(sed -n 's/^"\(std::scope::top_local::body:[^"]*::binding:target:0\)".*kind=local-value.*/\1/p' facts)
    test -n "$local_identity"
    query type "$local_identity" > facts
    expect 'fact=type-unavailable' facts
    for identity in shadowed before initializer nested_block closure_shadow; do
        query references "std::scope::$identity" > facts
        expect 'kind=lexical-name.*claim=partial' facts
    done
    query references std::scope::shadowed > facts
    reject 'kind=local-value' facts
    query references std::scope::outer > facts
    expect '^"std::scope::outer::param:target".*kind=local-value' facts
    query uses std::scope::target > facts
    expect 'inner".*kind=value' facts
    query uses std::scope::SOURCE > facts
    expect '::N".*kind=value' facts
    ;;
10)
    printf '%s\n' 'fn main() -> i64 { 42i64 }' > source/main.vva
    index
    "$compiler" query "${common[@]}" "${store[@]}" --snapshot "$snapshot" --kind outline --stats > facts 2> stats
    expect snapshot_auth stats
    expect 'producer_bytes_hashed[^0-9]*0([^0-9]|$)' stats
    "$compiler" query "${common[@]}" "${store[@]}" --kind outline --stats > facts 2> stats
    expect 'producer_hash_ms' stats
    rm "store/semantic-locator-$snapshot"
    index
    test -f "store/semantic-locator-$snapshot"
    query meta main > facts
    ;;
13)
    printf '%s\n' 'fn main() -> i64 { 42i64 }' > source/main.vva
    index
    first=$snapshot
    "$compiler" query "${common[@]}" "${store[@]}" --snapshot "$snapshot" --kind meta --id main > facts
    producer=$(sha256sum "$compiler" | cut -d' ' -f1)
    expect "version=2 producer=$producer validation=authenticated-producing-compiler current-check=not-performed" facts
    cp "$compiler" other
    printf 'independent producer\n' >> other
    chmod +x other
    compiler="$fixture/other"
    rm -rf store; mkdir store
    index
    test "$snapshot" != "$first"
    producer=$(sha256sum "$compiler" | cut -d' ' -f1)
    query meta main > facts
    expect "version=2 producer=$producer validation=authenticated-producing-compiler current-check=not-performed" facts
    ;;
14)
    mkdir source/lib
    printf '%s\n' 'fn main() -> i64 { 0i64 }' > source/main.vva
    cat > source/lib/lib.vva <<'SOURCE'
pub fn unused(value: i64) -> i64 { value + 1i64 }
pub fn unused_generic<T>(value: T) -> i64 { 1i64 }
SOURCE
    common=(main.vva --source-dir "$fixture/source" --library-dir "$fixture/source/lib")
    cp source/main.vva before-main
    cp source/lib/lib.vva before-lib
    for mode in cold warm; do
        if [[ $mode = warm ]]; then
            "$compiler" check "${common[@]}" "${store[@]}" --inline-limit 0 > /dev/null
            options=("${store[@]}")
            operation='{"op":"replace-body","id":"std::unused_generic","source":"{ missing() }"}'
        else
            options=(--no-store --store-key "$fixture/key")
            operation='{"op":"replace-body","id":"main","source":"{ 9i64 }"},{"op":"replace-body","id":"std::unused","source":"{ missing() }"}'
        fi
        printf '{"version":1,"operations":[%s]}\n' "$operation" > request
        if "$compiler" edit "${common[@]}" "${options[@]}" --request "$fixture/request" > plan 2> error; then fail 'invalid unused library edit accepted'; fi
        expect E_EDIT_CHECK error
        expect missing error
        cmp before-main source/main.vva
        cmp before-lib source/lib/lib.vva
        test ! -e source/.velvalia-edit.pending
    done
    ;;
15)
    cat > source/main.vva <<'SOURCE'
mod items {
    pub fn first() -> i64 { 3i64 }
    pub fn last() -> i64 { 4i64 }
}
fn main() -> i64 { items::first() }
SOURCE
    apply '{"version":1,"operations":[{"op":"add-item","id":"items","before":"items::last","source":"pub fn middle() -> i64 { 5i64 }"}]}'
    middle=$(grep -n 'fn middle' source/main.vva | cut -d: -f1)
    last=$(grep -n 'fn last' source/main.vva | cut -d: -f1)
    test "$middle" -lt "$last"
    apply '{"version":1,"operations":[{"op":"remove-item","id":"items::last"}]}'
    reject '^[[:blank:]]+$' source/main.vva
    apply '{"version":1,"operations":[{"op":"rename","id":"items::first","name":"renamed"},{"op":"replace-body","id":"items::middle","source":"{ 6i64 }"}]}'
    test "$("$compiler" run source/main.vva --no-library --no-store)" = 3
    ;;
16)
    cat > source/main.vva <<'SOURCE'
mod helpers { pub fn square(value: i64) -> i64 { value * value } pub fn identity<T>(v: T) -> T { v } }
mod self_function { use crate::helpers::square::{self}; pub fn run() -> i64 { square(3) } }
mod self_terminal { use crate::helpers::{square::self}; pub fn run() -> i64 { square(3) } }
mod self_transparent { use crate::helpers::square::{{self}}; pub fn run() -> i64 { square(3) } }
mod self_alias { use crate::helpers::{square::{self as renamed}}; pub fn run() -> i64 { renamed(3) } }
pub fn turbofish_probe() -> i64 { helpers::identity::<i64>(1i64) }
fn main() -> i64 { self_function::run() }
SOURCE
    index
    for identity in self_function self_terminal self_transparent self_alias; do
        query references "$identity" > facts
        expect '^"helpers::square".*kind=(alias-)?import( |$)' facts
        reject 'unresolved-reference' facts
        read -r begin end <<< "$(sed -n 's/^"helpers::square".*start=\([0-9]*\) end=\([0-9]*\) kind=\(alias-\)\?import$/\1 \2/p' facts)"
        test "$(dd if=source/main.vva bs=1 skip="$begin" count="$((end-begin))" status=none)" = square
    done
    query references self_alias::run > facts
    expect '^"helpers::square".*kind=alias-value' facts
    query references turbofish_probe > facts
    expect '^"helpers::identity".*kind=value' facts
    reject 'unresolved-namespace-qualification' facts
    ;;
18)
    cat > source/main.vva <<'SOURCE'
fn offset() -> i64 { 7i64 }
mod old { pub fn helper(n: i64) -> i64 { if n == 0i64 { crate::offset() } else { helper(n - 1i64) } } }
mod fresh {}
pub fn probe() -> i64 { old::helper(2i64) }
SOURCE
    cp source/main.vva before.vva
    apply '{"version":1,"operations":[{"op":"move","id":"old::helper","parent":"fresh"},{"op":"replace-body","id":"offset","source":"{ 8i64 }"}]}'
    test "$("$compiler" run source/main.vva --no-library --no-store)" = 8
    "$compiler" compare source/main.vva --against before.vva --no-library --no-store --limit 1 > report
    test "$(wc -l < report)" -eq 4
    "$compiler" compare source/main.vva --against before.vva --no-library --no-store --limit 0 > report
    test "$(wc -l < report)" -eq 3
    ;;
19)
    cat > source/main.vva <<'SOURCE'
mod helpers { pub struct Counter { pub value: i64 } pub fn square(value: i64) -> i64 { value * value } }
mod same_alias { use crate::helpers::square as square; pub fn run() -> i64 { square(3) } }
mod direct_import { use crate::helpers::square; pub fn run() -> i64 { square(3) } }
mod exports { pub use crate::helpers::square as square; }
mod wildcard { use crate::exports::*; pub fn run() -> i64 { square(3) } }
mod same_type { use crate::helpers::Counter as Counter; pub fn run(value: Counter) -> i64 { value.value } }
mod module_alias { use crate::helpers as helpers; pub fn run() -> i64 { helpers::square(3) } }
fn main() -> i64 { helpers::square(3) }
SOURCE
    index
    query references main > facts
    expect '"helpers".*kind=qualification' facts
    query references same_alias::run > facts
    expect '"helpers::square".*kind=alias-value' facts
    query references direct_import::run > facts
    expect '"helpers::square".*kind=value' facts
    query references wildcard::run > facts
    expect '"helpers::square".*kind=alias-value' facts
    query references same_type::run > facts
    expect '"helpers::Counter".*kind=alias-type' facts
    query references module_alias::run > facts
    expect '"helpers".*kind=alias-qualification' facts
    expect '"helpers::square".*kind=value' facts
    ;;
2)
    printf '%s\n' 'fn main() -> i64 { 42i64 }' > source/main.vva
    index
    query meta main > facts
    charged=$(find store -maxdepth 1 -type f -printf '%s\n' | awk '{n+=$1} END{print n+0}')
    plan=$(find store -maxdepth 1 -type f -name 'inputs-semantic-*' -printf '%s\n')
    [[ $plan =~ ^[0-9]+$ && $plan -gt 0 && $charged -gt $plan ]]
    budget=$((charged-plan))
    rm -rf store; mkdir store
    if "$compiler" build "${common[@]}" "${store[@]}" --index --store-bytes "$budget" -o image > build.log 2> error; then
        cat build.log >&2
        fail "announced snapshot after memo eviction at $budget bytes"
    fi
    expect 'E_QUERY_STORE.*--store-bytes' error
    reject VELVALIA_SNAPSHOT build.log
    ;;
17)
    set -x
    # The behavior includes instruction selection, not only arithmetic equality.
    # A noncomplementary pair must not be fused.
    for form in exact32 exact64 mismatch32 mismatch64; do
        case "$form" in
        exact32) type=u32; amount=7; other=25; input=0x81234567; expected=3473032842;;
        exact64) type=u64; amount=17; other=47; input=0x8123456789abcdef; expected=16642982679703438549;;
        mismatch32) type=u32; amount=7; other=24; input=0x81234567; expected=1728202378;;
        mismatch64) type=u64; amount=17; other=46; input=0x8123456789abcdef; expected=17544828505084380373;;
        esac
        # Use a separate function and disable inlining so both engine values
        # and emitted rotate instructions actually exercise the selection.
        printf 'fn rotate(value: %s) -> %s { (value >> %s%s) | (value << %s%s) }\nfn main() -> %s { rotate(%s%s) }\n' "$type" "$type" "$amount" "$type" "$other" "$type" "$type" "$input" "$type" > source/main.vva
        "$compiler" build source/main.vva --no-library --no-store --no-opt --inline-limit 0 -o "$form"
        # Compare native/interpreter results against arithmetic in the host below.
        actual=$("$compiler" run source/main.vva --no-library --no-store --no-opt --inline-limit 0)
        interpreted=$("$compiler" run source/main.vva --no-library --no-store --no-opt --engine interpreter)
        test "$actual" = "$interpreted"
        test "$actual" = "$expected"
        # Sectionless ELF: decode the executable segment starting at the entry.
        read -r offset base size <<< "$(readelf -lW "$form" | awk '$1=="LOAD" && $0 ~ / R E / {print $2,$3,$5; exit}')"
        entry=$(readelf -h "$form" | awk '/Entry point address:/ {print $NF}')
        [[ -n $offset && -n $base && -n $size && -n $entry ]] || exit 2
        start=$((offset+entry-base)); stop=$((offset+size))
        [[ $start -ge $((offset)) && $start -lt $stop ]] || exit 2
        objdump -D -b binary -m i386:x86-64 --start-address="$start" --stop-address="$stop" "$form" > "$form.asm"
    done
    exact32=$(grep -Ec '[[:space:]]ror[lq]?[[:space:]]+\$0x7,%e|[[:space:]]ror[lq]?[[:space:]]+\$0x7,%r[0-9]+d' exact32.asm || true)
    mismatch32=$(grep -Ec '[[:space:]]ror[lq]?[[:space:]]+\$0x7,%e|[[:space:]]ror[lq]?[[:space:]]+\$0x7,%r[0-9]+d' mismatch32.asm || true)
    exact64=$(grep -Ec '[[:space:]]ror[lq]?[[:space:]]+\$0x11,%r' exact64.asm || true)
    mismatch64=$(grep -Ec '[[:space:]]ror[lq]?[[:space:]]+\$0x11,%r' mismatch64.asm || true)
    test "$exact32" -gt "$mismatch32"
    test "$exact64" -gt "$mismatch64"
    ;;
*)
    echo "case $id: no executable oracle" >&2; exit 2;;
esac
echo "behavior case $id: pass"
