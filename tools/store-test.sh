#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${1:-target/velvalia}
test_directory=$(mktemp -d target/store-test.XXXXXX)
children=()
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    for child in "${children[@]}"; do kill "$child" 2>/dev/null || :; done
    for child in "${children[@]}"; do wait "$child" 2>/dev/null || :; done
    if (( status != 0 )); then
        printf 'store test failed; recent compiler diagnostics:\n' >&2
        while IFS= read -r log; do
            printf '%s\n' "$log" >&2
            tail -8 "$log" >&2
        done < <(ls -t "$test_directory"/*.log 2>/dev/null | head -3)
    fi
    rm -rf "$test_directory"
    exit "$status"
}
trap cleanup EXIT HUP INT TERM
umask 077
store="$test_directory/store"
key="$test_directory/key"
source_directory="$test_directory/source"
source_file="$source_directory/main.vva"
mkdir "$store" "$source_directory"
head -c 32 /dev/urandom > "$key"
cp "$key" "$test_directory/key-copy"
cat > "$source_file" <<'SOURCE'
mod dependency;
fn add(value: i64) -> i64 { value + 2 }
pub fn probe() -> i64 { add(dependency::answer()) }
SOURCE
printf 'pub fn answer() -> i64 { 40 }\n' > "$source_directory/dependency.vva"
cat > "$test_directory/invalid.vvair" <<'IR'
velvalia-ir 1
type "()" unit
type "i64" int 64 signed
fn "probe" 0 1
local "result" 1 let
@1 return 0
endfn
IR
fail() { printf 'store: %s\n' "$*" >&2; exit 1; }
field() {
    sed -n "s/.*\"$2\":\\([0-9][0-9]*\\).*/\\1/p" "$1" |
        awk '{ count += $1 } END { print count + 0 }'
}
cached_build() {
    local label=$1
    shift
    "$compiler" build main.vva --source-dir "$source_directory" --store "$store" --store-key "$key" --stats \
        -o "$test_directory/result" "$@" > "$test_directory/$label.out" 2> "$test_directory/$label.log"
}
without_image() {
    if [[ -d "$store" ]]; then find "$store" -maxdepth 1 -name 'inputs-image-*' -type f -delete; fi
}
same_build() {
    local label=$1
    without_image
    cached_build "$label"
    cmp "$test_directory/expected" "$test_directory/result"
}
restore() { rm -rf "$store"; cp -a "$test_directory/snapshot" "$store"; }
rejected() {
    (( $(field "$test_directory/$1.log" store_rejected) > 0 )) ||
        fail "$1 did not reject an altered entry"
}
entries() { find "$store" -maxdepth 1 -type f ! -name '.*' -print; }

# All emitted bytes are independent of an absent, cold or warm store.
"$compiler" build main.vva --source-dir "$source_directory" -o "$test_directory/expected"
same_build cold
(( $(field "$test_directory/cold.log" store_writes) > 0 )) || fail "cold store wrote no entries"
same_build warm
(( $(field "$test_directory/warm.log" store_hits) > 0 )) || fail "warm store reused no entries"
(( $(field "$test_directory/warm.log" checked_reused) == 0 )) || fail "untrusted body record was reused"
(( $(field "$test_directory/warm.log" checked_rechecked) > 0 )) || fail "warm bodies were not rechecked"
(( $(field "$test_directory/warm.log" parse_files_parsed) == 0 )) || fail "unchanged authored files were parsed again"
(( $(field "$test_directory/warm.log" parse_files_reused) > 0 )) || fail "authored file parsing was not reused"
(( $(field "$test_directory/warm.log" emitted_reused) > 0 )) || fail "warm native functions were not reused"
cached_build image-warm
cmp "$test_directory/expected" "$test_directory/result"
(( $(field "$test_directory/image-warm.log" build_reused) > 0 )) || fail "warm complete image was not reused"
cp -a "$store" "$test_directory/snapshot"
front_entry=$(find "$store" -maxdepth 1 -type f -name 'front-*' -print -quit)
native_entry=$(find "$store" -maxdepth 1 -type f -name 'native-*' -print -quit)
[[ -n "$front_entry" && -n "$native_entry" ]] || fail "need independently authenticated frontend and native entries"
[[ -z $(find "$store" -maxdepth 1 -name 'check-*' -print -quit) ]] || fail "build published a body admission record"

restore
while IFS= read -r entry; do printf 'forged image\n' > "$entry"; done < <(entries)
cached_build image-forged
cmp "$test_directory/expected" "$test_directory/result"
rejected image-forged
(( $(field "$test_directory/image-forged.log" build_reused) == 0 )) || fail "forged image was reused"

for attack in truncated corrupted forged stale-root truncated-payload hostile-length; do
    restore
    while IFS= read -r entry; do
        case "$attack" in
            truncated) truncate -s 1 "$entry" ;;
            corrupted) printf '\377untrusted suffix\000' >> "$entry" ;;
            forged) printf 'checked\n42\nvalid\n' > "$entry" ;;
            # These preserve the signed root while changing the promised bytes.
            stale-root)
                attack_byte=$(od -An -tu1 -N1 -j90 "$entry")
                [[ -n "$attack_byte" ]] || fail "retained-root fixture has no payload"
                printf -v attack_escape '\\%03o' "$((attack_byte ^ 1))"
                printf '%b' "$attack_escape" | dd of="$entry" bs=1 seek=90 conv=notrunc status=none
                ;;
            truncated-payload) truncate -s 90 "$entry" ;;
            # Unsigned lengths are rejected before they can drive allocation.
            hostile-length)
                printf '\377\377\377\377\377\377\377\377' | dd of="$entry" bs=1 seek=18 conv=notrunc status=none
                ;;
        esac
    done < <(entries)
    same_build "$attack"
    rejected "$attack"
done

restore
cp "$front_entry" "$test_directory/swap"
cp "$native_entry" "$front_entry"
cp "$test_directory/swap" "$native_entry"
same_build swapped
rejected swapped

# A hostile store writer cannot overwrite a separately granted signing key.
restore
rm "$front_entry"
ln -s "$(realpath "$key")" "$front_entry"
same_build symlink
cmp "$key" "$test_directory/key-copy"

# Old results cannot survive a changed source dependency, even at the same path.
restore
printf 'pub fn answer() -> i64 { 41 }\n' > "$source_directory/dependency.vva"
"$compiler" build main.vva --source-dir "$source_directory" -o "$test_directory/changed-expected"
cached_build replayed
(( $(field "$test_directory/replayed.log" front_reused) > 0 )) || fail "body edit did not reuse unaffected front-end definitions"
(( $(field "$test_directory/replayed.log" front_definitions) == 1 )) || fail "body edit elaborated more than its changed definition"
cmp "$test_directory/changed-expected" "$test_directory/result"
"$compiler" run main.vva --source-dir "$source_directory" --store "$store" --store-key "$key" > "$test_directory/changed-value"
[[ $(cat "$test_directory/changed-value") == 43 ]] || fail "changed dependency replayed old native code"
printf 'pub fn answer() -> i64 { 42 }\n' > "$source_directory/dependency.vva"
"$compiler" build main.vva --source-dir "$source_directory" --no-store -o "$test_directory/changed-next-expected"
cached_build replayed-next
(( $(field "$test_directory/replayed-next.log" front_reused) > 0 )) || fail "successive body edit did not reuse the advanced checkpoint"
(( $(field "$test_directory/replayed-next.log" front_definitions) == 1 )) || fail "successive body edit elaborated more than one definition"
cmp "$test_directory/changed-next-expected" "$test_directory/result"
"$compiler" run main.vva --source-dir "$source_directory" --store "$store" --store-key "$key" > "$test_directory/changed-next-value"
[[ $(cat "$test_directory/changed-next-value") == 44 ]] || fail "successive dependency edit replayed an earlier body"
printf 'pub fn answer() -> i64 { 40 }\n' > "$source_directory/dependency.vva"

# Signature, constant-control and source-span changes cannot replay an old front end.
cp "$source_file" "$test_directory/front-original.vva"
for variant in generic control length; do
    cp "$test_directory/front-original.vva" "$source_file"
    printf 'pub fn answer() -> i64 { 40 }\n' > "$source_directory/dependency.vva"
    case "$variant" in
        generic)
            cat > "$source_file" <<'SOURCE'
mod dependency;
fn add<T>(value: T) -> T { value }
pub fn probe() -> i64 { add::<i64>(dependency::answer()) + 2 }
SOURCE
            ;;
        control)
            cat > "$source_file" <<'SOURCE'
mod dependency;
const EXTRA: i64 = 3;
fn add(value: i64) -> i64 { value + EXTRA }
pub fn probe() -> i64 { add(dependency::answer()) }
SOURCE
            ;;
        length)
            printf 'pub fn answer() -> i64 { 400 }\n' > "$source_directory/dependency.vva"
            ;;
    esac
    "$compiler" build main.vva --source-dir "$source_directory" --no-store -o "$test_directory/front-expected"
    cached_build "front-$variant"
    cmp "$test_directory/front-expected" "$test_directory/result"
    (( $(field "$test_directory/front-$variant.log" front_reused) == 0 )) ||
        fail "$variant context change reused an inapplicable front end"
done
cp "$test_directory/front-original.vva" "$source_file"
printf 'pub fn answer() -> i64 { 40 }\n' > "$source_directory/dependency.vva"

# A generic item target edit rebuilds all of its saved concrete instances.
# Keep both applications and both declarations live. A same-width local import
# or item path edit changes the caller's storage and call skeleton.
(
    source_directory="$source_directory/function-items"
    store="$test_directory/function-item-store"
    source_file="$source_directory/main.vva"
    mkdir "$source_directory" "$store"
    cat > "$source_file" <<'SOURCE'
mod a { pub type Tag = i64; }
mod b { pub type Tag = u64; }
fn value<T>() -> i64 { 20 }
fn other<T>() -> i64 { 10 }
pub fn probe() -> i64 {
    use a::Tag;
    let first = value::<i64>;
    let right = value::<u64>;
    let spare = other::<u64>;
    let left = value::<Tag>;
    left() + first() + right() + spare()
}
SOURCE
    cached_build function-item-cold
    for edit in target application declaration; do
        case "$edit" in
            target) sed -i 's/{ 20 }/{ 21 }/' "$source_file"; expected=73 ;;
            application) sed -i 's/use a::Tag/use b::Tag/' "$source_file"; expected=73 ;;
            declaration) sed -i 's/left = value::<Tag>/left = other::<Tag>/' "$source_file"; expected=62 ;;
        esac
        "$compiler" build main.vva --source-dir "$source_directory" --no-store -o "$test_directory/function-item-expected"
        label="function-item-$edit"
        cached_build "$label"
        cmp "$test_directory/function-item-expected" "$test_directory/result"
        if [[ "$edit" == target ]]; then
            (( $(field "$test_directory/$label.log" front_reused) > 0 )) || fail "generic item target edit did not replay"
            (( $(field "$test_directory/$label.log" front_definitions) == 1 )) || fail "generic item edit elaborated more than its target"
            (( $(field "$test_directory/$label.log" front_functions) == 2 )) || fail "generic item edit did not rebuild both applications"
        else
            (( $(field "$test_directory/$label.log" front_reused) == 0 )) || fail "item $edit switch reused stale frontend state"
        fi
        "$compiler" run main.vva --source-dir "$source_directory" --store "$store" --store-key "$key" > "$test_directory/$label.value"
        [[ $(cat "$test_directory/$label.value") == "$expected" ]] || fail "item $edit edit used an earlier target"
    done
)

# A same-width nested import edit reuses peers while recomputing its own body.
# Equal declaration coordinates in two module files keep the existing IR source
# locations and call skeleton stable while the selected constant changes.
block_source="$source_directory/block-import"
block_store="$test_directory/block-import-store"
mkdir "$block_source" "$block_store"
printf 'pub const VALUE: i64 = 1;\n' > "$block_source/a.vva"
printf 'pub const VALUE: i64 = 2;\n' > "$block_source/b.vva"
for block_module in a b; do
    cat > "$block_source/main.vva" <<SOURCE
mod a;
mod b;
fn peer() -> i64 { 0 }
pub fn probe() -> i64 { { use $block_module::VALUE; VALUE + peer() } }
SOURCE
    "$compiler" build main.vva --source-dir "$block_source" --no-store -o "$test_directory/block-expected"
    "$compiler" build main.vva --source-dir "$block_source" --store "$block_store" --store-key "$key" \
        --stats -o "$test_directory/block-result" > "$test_directory/block-$block_module.out" 2> "$test_directory/block-$block_module.log"
    cmp "$test_directory/block-expected" "$test_directory/block-result"
    "$compiler" run main.vva --source-dir "$block_source" --store "$block_store" --store-key "$key" > "$test_directory/block-value"
    if [[ "$block_module" == a ]]; then
        [[ $(cat "$test_directory/block-value") == 1 ]] || fail "cold local import selected the wrong declaration"
    else
        (( $(field "$test_directory/block-b.log" front_reused) > 0 )) || fail "same-width local import discarded unchanged peers"
        (( $(field "$test_directory/block-b.log" front_definitions) == 1 )) || fail "local import edit did not isolate its body"
        [[ $(cat "$test_directory/block-value") == 2 ]] || fail "warm local import retained its old declaration"
    fi
done

# An unchanged closure can keep its helper identity when a method body is
# replayed. A changed call target or helper requires full elaboration.
method_source="$source_directory/method"
method_store="$test_directory/method-store"
mkdir "$method_source" "$method_store"
for variant in base literal helper callee; do
    number=1
    helper_literal=1
    callee=first
    case "$variant" in
        literal) number=2 ;;
        helper) number=2; helper_literal=2 ;;
        callee) number=2; helper_literal=2; callee=other ;;
    esac
    cat > "$method_source/main.vva" <<SOURCE
struct Counter { value: i64 }
trait Count { fn count(&self) -> i64; }
impl Count for Counter {
    fn count(&self) -> i64 {
        let offset = 1;
        let add = |value: i64| value + offset + $helper_literal;
        $callee(add(self.value)) + $number
    }
}
fn first(value: i64) -> i64 { value + 1 }
fn other(value: i64) -> i64 { value + 2 }
pub fn probe() -> i64 { Counter { value: 40 }.count() }
SOURCE
    "$compiler" ir main.vva --source-dir "$method_source" --no-library --no-store -o "$test_directory/method-cold.vvair"
    "$compiler" ir main.vva --source-dir "$method_source" --no-library --store "$method_store" --store-key "$key" \
        --stats -o "$test_directory/method-warm.vvair" > "$test_directory/method-$variant.out" 2> "$test_directory/method-$variant.log"
    cmp "$test_directory/method-cold.vvair" "$test_directory/method-warm.vvair"
done
(( $(field "$test_directory/method-literal.log" front_definitions) == 1 )) || fail 'method literal edit did not isolate its body'
(( $(field "$test_directory/method-helper.log" front_reused) == 0 )) || fail 'changed closure helper reused an inapplicable front end'
(( $(field "$test_directory/method-callee.log" front_reused) == 0 )) || fail 'changed method call reused an inapplicable front end'

# Includes can read a file which is also parsed as a module. The included
# literal is a peer dependency, including equal-span and successive body edits.
include_source="$source_directory/parsed-includes"
mkdir "$include_source"
for kind in str bytes; do
    include_store="$test_directory/include-$kind-store"
    mkdir "$include_store"
    if [[ "$kind" == str ]]; then
        expression='include_str!("dependency.vva").as_bytes()[26usize]'
    else
        expression='include_bytes!("dependency.vva")[26usize]'
    fi
    cat > "$include_source/main.vva" <<SOURCE
mod dependency;
pub fn main(mut world: World) {
    let byte = $expression;
    world.stdout().write(&[byte]);
}
SOURCE
    for value in 40 41 42; do
        printf 'pub fn answer() -> i64 { %s }\n' "$value" > "$include_source/dependency.vva"
        "$compiler" build main.vva --source-dir "$include_source" --no-library --no-store \
            -o "$test_directory/include-expected"
        "$compiler" build main.vva --source-dir "$include_source" --no-library \
            --store "$include_store" --store-key "$key" --stats -o "$test_directory/include-result" \
            > "$test_directory/include-$kind-$value.out" 2> "$test_directory/include-$kind-$value.log"
        cmp "$test_directory/include-expected" "$test_directory/include-result"
        [[ $("$test_directory/include-result") == "$((value - 40))" ]] ||
            fail "$kind parsed-source include retained old bytes after body $value"
        (( $(field "$test_directory/include-$kind-$value.log" front_reused) == 0 )) ||
            fail "$kind changed include payload resumed stale peer IR"
        "$compiler" build main.vva --source-dir "$include_source" --no-library \
            --store "$include_store" --store-key "$key" --stats -o "$test_directory/include-result" \
            > "$test_directory/include-$kind-$value-warm.out" 2> "$test_directory/include-$kind-$value-warm.log"
        cmp "$test_directory/include-expected" "$test_directory/include-result"
        (( $(field "$test_directory/include-$kind-$value-warm.log" build_reused) > 0 )) ||
            fail "$kind unchanged include image was not reused"
    done
done

# A previously absent alternate module is also an input dependency.
# Compare build refusals directly; check additionally reports independent item diagnostics.
restore
mkdir "$source_directory/dependency"
printf 'pub fn answer() -> i64 { 9 }\n' > "$source_directory/dependency/mod.vva"
cp "$test_directory/result" "$test_directory/ambiguous-before"
if "$compiler" build main.vva --source-dir "$source_directory" --no-store -o "$test_directory/result" \
    > "$test_directory/ambiguous.out" 2> "$test_directory/ambiguous.expected"; then
    fail "alternate module fixture was not ambiguous"
fi
[[ ! -s $test_directory/ambiguous.out ]] || fail "uncached ambiguous module build wrote ordinary output"
cmp "$test_directory/ambiguous-before" "$test_directory/result" || fail "uncached ambiguous module build replaced its destination"
if cached_build absent-alternative; then fail "cached source plan ignored a newly present module"; fi
[[ ! -s $test_directory/absent-alternative.out ]] || fail "cached ambiguous module build wrote ordinary output"
cmp "$test_directory/ambiguous-before" "$test_directory/result" || fail "cached ambiguous module build replaced its destination"
sed '/^VELVALIA_STATS /d; /^VELVALIA_STORE_IO /d' "$test_directory/absent-alternative.log" > "$test_directory/ambiguous.actual"
cmp "$test_directory/ambiguous.expected" "$test_directory/ambiguous.actual"
rm "$source_directory/dependency/mod.vva"
rmdir "$source_directory/dependency"

# A cached build never expands the source Directory grant. This sibling is
# harmless fixture data; the signing key is never included in source.
printf 'outside source grant\\n' > "$test_directory/outside"
cat > "$source_directory/escape.vva" <<'SOURCE'
pub fn probe() -> i64 { include_bytes!("../outside")[0] as i64 }
SOURCE
if "$compiler" check escape.vva --source-dir "$source_directory" --store "$store" --store-key "$key" \
    > "$test_directory/escape.out" 2> "$test_directory/escape.log"; then
    fail "source include escaped its Directory"
fi

# Options also identify code. Use the same output path because profile output
# embeds its sample-file prefix.
restore
"$compiler" build main.vva --source-dir "$source_directory" --profile -o "$test_directory/profile"
cp "$test_directory/profile" "$test_directory/profile-expected"
"$compiler" build main.vva --source-dir "$source_directory" --profile --store "$store" --store-key "$key" \
    -o "$test_directory/profile"
cmp "$test_directory/profile-expected" "$test_directory/profile"

# Invalid direct IR remains rejected with valid, corrupted and warm entries.
if "$compiler" check "$test_directory/invalid.vvair" > "$test_directory/reject.out" 2> "$test_directory/reject.expected"; then
    fail "invalid fixture was accepted without a store"
fi
for attempt in cold warm corrupted; do
    if [[ $attempt == corrupted ]]; then
        while IFS= read -r entry; do printf 'forged verdict\n' > "$entry"; done < <(entries)
    fi
    if "$compiler" check "$test_directory/invalid.vvair" --store "$store" --store-key "$key" \
        > "$test_directory/reject.out" 2> "$test_directory/reject.actual"; then
        fail "$attempt store admitted invalid IR"
    fi
    cmp "$test_directory/reject.expected" "$test_directory/reject.actual"
done

restore
head -c 32 /dev/urandom > "$key"
same_build wrong-key
rejected wrong-key
cp "$test_directory/key-copy" "$key"
restore
rm "$key"
same_build missing-key
(( $(field "$test_directory/missing-key.log" store_hits) == 0 )) || fail "cache used without key"
(( $(field "$test_directory/missing-key.log" store_writes) == 0 )) || fail "cache written without key"
head -c 31 "$test_directory/key-copy" > "$key"
same_build short-key
(( $(field "$test_directory/short-key.log" store_hits) == 0 )) || fail "cache used with short key"
cp "$test_directory/key-copy" "$key"

# Appending ignored ELF bytes makes a different producer, although the old
# executable's behavior is otherwise unchanged.
restore
cp "$compiler" "$test_directory/another-compiler"
printf 'different compiler identity\n' >> "$test_directory/another-compiler"
"$test_directory/another-compiler" build main.vva --source-dir "$source_directory" --store "$store" --store-key "$key" --stats \
    -o "$test_directory/result" > "$test_directory/producer.out" 2> "$test_directory/producer.log"
cmp "$test_directory/expected" "$test_directory/result"
(( $(field "$test_directory/producer.log" store_hits) == 0 )) || fail "another producer reused entries"
cached_build producer-a-repeat
cmp "$test_directory/expected" "$test_directory/result"
(( $(field "$test_directory/producer-a-repeat.log" build_reused) > 0 )) ||
    fail "another producer displaced the original producer's image"
"$test_directory/another-compiler" build main.vva --source-dir "$source_directory" --store "$store" --store-key "$key" --stats \
    -o "$test_directory/result" > "$test_directory/producer-b-repeat.out" 2> "$test_directory/producer-b-repeat.log"
cmp "$test_directory/expected" "$test_directory/result"
(( $(field "$test_directory/producer-b-repeat.log" build_reused) > 0 )) ||
    fail "producer entries do not coexist"


# Refused writes are merely misses. Ignore SIGXFSZ so the kernel returns EFBIG
# instead of killing the process; this command publishes no ordinary output.
rm -rf "$store"
mkdir "$store"
( trap '' XFSZ; ulimit -f 0; "$compiler" check main.vva --source-dir "$source_directory" --store "$store" --store-key "$key" )
same_build after-refusal

rm -rf "$store"
printf 'not a directory\n' > "$store"
same_build unavailable
rm "$store"
mkdir "$store"

# Both writers publish exactly the same independently checked bytes.
"$compiler" build main.vva --source-dir "$source_directory" --store "$store" --store-key "$key" -o "$test_directory/race-a" \
    > "$test_directory/race-a.out" 2> "$test_directory/race-a.log" &
children+=("$!")
"$compiler" build main.vva --source-dir "$source_directory" --store "$store" --store-key "$key" -o "$test_directory/race-b" \
    > "$test_directory/race-b.out" 2> "$test_directory/race-b.log" &
children+=("$!")
for child in "${children[@]}"; do wait "$child"; done
children=()
cmp "$test_directory/expected" "$test_directory/race-a"
cmp "$test_directory/expected" "$test_directory/race-b"
same_build after-race
(( $(field "$test_directory/after-race.log" store_hits) > 0 )) || fail "concurrent publication left no usable entries"

# Test observations are reusable only with their complete pure input closure.
mkdir "$source_directory/cases"
cat > "$source_directory/cases/pure.vva" <<'SOURCE'
// expect: value 42
pub fn probe() -> i64 { 42 }
SOURCE
for pass in cold warm; do
    "$compiler" test "$source_directory/cases" --jobs 2 --store "$store" --store-key "$key" --stats \
        > "$test_directory/test-$pass.out" 2> "$test_directory/test-$pass.log"
    sed 's/ ([0-9][0-9]*[.][0-9][0-9]* s)$//' "$test_directory/test-$pass.out" > "$test_directory/test-$pass.summary"
done
cmp "$test_directory/test-cold.summary" "$test_directory/test-warm.summary"
(( $(field "$test_directory/test-warm.log" test_reused) > 0 )) || fail "warm pure test was not reused"
sed -i 's/42/43/g' "$source_directory/cases/pure.vva"
"$compiler" test "$source_directory/cases" --jobs 2 --store "$store" --store-key "$key" \
    > "$test_directory/test-changed.out" 2> "$test_directory/test-changed.log"
sed -i 's/expect: value 43/expect: value 44/' "$source_directory/cases/pure.vva"
if "$compiler" test "$source_directory/cases" --jobs 2 --store "$store" --store-key "$key" \
    > "$test_directory/test-expectation.out" 2> "$test_directory/test-expectation.log"; then
    fail "changed test expectation replayed an old pass"
fi

# One input, two independent choices of inlining. A same-size dependency
# edit invalidates both outcomes even when the root and refusal are unchanged.
pair="$source_directory/paired"
mkdir "$pair"
cp tests/conformance/ir/dead_bad_operand.vvair "$pair/invalid.vvair"
cat > "$pair/value.vva" <<'SOURCE'
// expect: value 42
mod answer;
pub fn probe() -> i64 { answer::value() }
SOURCE
printf 'pub fn value() -> i64 { 42 }\n' > "$pair/answer.vva"
cat > "$pair/reject.vva" <<'SOURCE'
// expect: reject E_PARSE
pub fn probe( {
SOURCE
paired() {
    "$compiler" test "$pair" --also-default --inline-limit 64 --stats --store "$store" --store-key "$key" \
        > "$test_directory/pair-$1.out" 2> "$test_directory/pair-$1.log"
}
for option in --stats --no-opt; do
    if "$compiler" test "$pair" --also-default "$option" > /dev/null 2> "$test_directory/pair-usage.log"; then
        fail 'accepted paired policies without a positive inline limit'
    fi
    grep -Fq 'E_USAGE --also-default' "$test_directory/pair-usage.log" || fail 'missing pairing usage error'
done
paired cold
grep -Fq '3 cases, 12 route checks, 0 pending' "$test_directory/pair-cold.out" || fail 'missing paired observations'
(( $(field "$test_directory/pair-cold.log" test_shared_front) == 2 &&
   $(field "$test_directory/pair-cold.log" test_rerun) == 6 &&
   $(field "$test_directory/pair-cold.log" check_attempts) == 4 + $(field "$test_directory/pair-cold.log" inline_attempts) &&
   $(field "$test_directory/pair-cold.log" inline_accepted) > 0 )) || fail 'paired cold checks'
paired warm
(( $(field "$test_directory/pair-warm.log" test_reused) == 6 )) || fail 'paired warm outcomes'
sed -i 's/42/43/' "$pair/answer.vva"
if paired changed; then fail 'changed paired module replayed a stale result'; fi
(( $(field "$test_directory/pair-changed.log" test_rerun) == 2 &&
   $(field "$test_directory/pair-changed.log" test_reused) == 4 &&
   $(field "$test_directory/pair-changed.log" test_shared_front) == 1 )) || fail 'paired module invalidation'
for engine in native interpreter; do
    [[ $(grep -Fc "value.vva $engine: expected value 42, got 43" "$test_directory/pair-changed.log") == 2 ]] ||
        fail "missing changed module verdicts on $engine"
done

# With either policy cached, compile only the missing policy.
# Compare each reference against the observation at the same limit.
ref="$test_directory/ref"
mkdir "$ref"
printf '// expect: compare\n// reference: %s/model.vva\npub fn probe() -> i64 { 42 }\n' "$ref" > "$ref/a.vva"
printf 'pub fn probe() -> i64 { 42 }\n' > "$ref/model.vva"
for policy in default explicit; do
    partition="$test_directory/$policy"
    mkdir "$partition"
    flags=()
    if [[ $policy = explicit ]]; then flags=(--inline-limit 64); fi
    run_ref() {
        "$compiler" test "$ref" --store "$partition" --store-key "$key" --stats "$@" > "$test_directory/ref.out" 2> "$test_directory/ref.log"
    }
    run_ref "${flags[@]}"
    run_ref --also-default --inline-limit 64
    grep -Fq '1 cases, 8 route checks, 0 pending' "$test_directory/ref.out"
    (( $(field "$test_directory/ref.log" test_reused) == 2 &&
       $(field "$test_directory/ref.log" test_rerun) == 2 &&
       $(field "$test_directory/ref.log" test_shared_front) == 0 )) || fail "partially warm $policy"
    run_ref --also-default --inline-limit 64
    (( $(field "$test_directory/ref.log" test_reused) == 4 )) || fail 'missing warmed reference observations'
done
sed -i 's/42/44/' "$ref/model.vva"
if run_ref --also-default --inline-limit 64; then fail 'reference mismatch accepted'; fi
(( $(field "$test_directory/ref.log" test_reused) == 2 &&
   $(field "$test_directory/ref.log" test_rerun) == 2 )) || fail 'reference-only edit did not invalidate exactly both affected requests'
for variant in default 'inline-limit 64'; do
    grep -Fq "FAIL [$variant] $ref/a.vva: independent reference $ref/model.vva differs" "$test_directory/ref.log" || fail "missing reference mismatch for $variant"
done

# Fixed private stdout/stderr captures are closed observations, including writes
# reached through calls and custom cleanup. Both checked graphs must prove this.
mkdir "$source_directory/captured"
cat > "$source_directory/captured/output.vva" <<'SOURCE'
// expect: output 6162
// stderr: 6364
struct Tail { errors: Stderr }
impl Drop for Tail { fn drop(&mut self) { self.errors.write(b"d"); } }
fn speak(world: &mut World) {
    world.stdout().write(b"a");
    world.stderr().write(b"c");
}
pub fn main(mut world: World) {
    let tail = Tail { errors: world.stderr() };
    speak(&mut world);
    world.stdout().write(b"b");
}
SOURCE
cat > "$source_directory/captured/trap.vva" <<'SOURCE'
// expect: trap R0005
// stdout: 78
// stderr: 79
pub fn main(mut world: World) {
    world.stdout().write(b"x");
    world.stderr().write(b"y");
    assert!(false);
}
SOURCE
for limit in 0 64; do
    for pass in cold warm; do
        "$compiler" test "$source_directory/captured" --jobs 2 --inline-limit "$limit" \
            --store "$store" --store-key "$key" --stats \
            > "$test_directory/captured-$limit-$pass.out" 2> "$test_directory/captured-$limit-$pass.log"
        sed 's/ ([0-9][0-9]*[.][0-9][0-9]* s)$//' "$test_directory/captured-$limit-$pass.out" \
            > "$test_directory/captured-$limit-$pass.summary"
    done
    cmp "$test_directory/captured-$limit-cold.summary" "$test_directory/captured-$limit-warm.summary"
    (( $(field "$test_directory/captured-$limit-warm.log" test_reused) == 2 )) ||
        fail "fixed stdout/stderr success and trap were not reused at inline $limit"
done
sed -i 's/write(b"b")/write(b"e")/' "$source_directory/captured/output.vva"
if "$compiler" test "$source_directory/captured/output.vva" --jobs 1 --inline-limit 0 \
    --store "$store" --store-key "$key" --stats \
    > "$test_directory/captured-changed.out" 2> "$test_directory/captured-changed.log"; then
    fail "changed output body replayed an old passing capture"
fi
(( $(field "$test_directory/captured-changed.log" test_reused) == 0 )) ||
    fail "changed output body was reused"
sed -i 's/expect: output 6162/expect: output 6165/' "$source_directory/captured/output.vva"
"$compiler" test "$source_directory/captured/output.vva" --jobs 1 --inline-limit 0 \
    --store "$store" --store-key "$key" --stats \
    > "$test_directory/captured-corrected.out" 2> "$test_directory/captured-corrected.log"
sed -i 's/expect: output 6165/expect: output 6166/' "$source_directory/captured/output.vva"
if "$compiler" test "$source_directory/captured/output.vva" --jobs 1 --inline-limit 0 \
    --store "$store" --store-key "$key" --stats \
    > "$test_directory/captured-expectation.out" 2> "$test_directory/captured-expectation.log"; then
    fail "changed output expectation replayed an old pass"
fi
(( $(field "$test_directory/captured-expectation.log" test_reused) == 0 )) ||
    fail "changed output expectation was reused"

# A fixed observed value cannot make external authority deterministic. Effects
# in a callee, an owned destructor, and either checked branch all prevent replay.
mkdir "$source_directory/external"
cat > "$source_directory/external/clock.vva" <<'SOURCE'
// expect: output
pub fn main(mut world: World) { let _ = world.clock().nanoseconds().unwrap(); }
SOURCE
cat > "$source_directory/external/args.vva" <<'SOURCE'
// expect: output
pub fn main(mut world: World) { let _ = world.args(); }
SOURCE
cat > "$source_directory/external/entropy.vva" <<'SOURCE'
// expect: output
pub fn main(mut world: World) {
    let mut bytes = [0u8; 1];
    world.entropy().fill(&mut bytes).unwrap();
}
SOURCE
cat > "$source_directory/external/callee.vva" <<'SOURCE'
// expect: output
fn hidden(world: &mut World) { let _ = world.args(); }
pub fn main(mut world: World) { hidden(&mut world); }
SOURCE
cat > "$source_directory/external/destructor.vva" <<'SOURCE'
// expect: output
struct Hidden { world: World }
impl Drop for Hidden { fn drop(&mut self) { let _ = self.world.args(); } }
pub fn main(world: World) { let hidden = Hidden { world }; }
SOURCE
cat > "$source_directory/external/branch.vva" <<'SOURCE'
// expect: output 42
pub fn main(mut world: World) {
    if false { let _ = world.args(); }
    world.stdout().write(b"B");
}
SOURCE
for limit in 0 64; do
    for pass in cold warm; do
        "$compiler" test "$source_directory/external" --jobs 2 --inline-limit "$limit" \
            --store "$store" --store-key "$key" --stats \
            > "$test_directory/external-$limit-$pass.out" 2> "$test_directory/external-$limit-$pass.log"
        (( $(field "$test_directory/external-$limit-$pass.log" test_reused) == 0 )) ||
            fail "external effect was reused at inline $limit ($pass)"
        (( $(field "$test_directory/external-$limit-$pass.log" test_rerun) == 6 )) ||
            fail "external effect case did not execute at inline $limit ($pass)"
    done
done

# Closed language traps are deterministic observations on both execution routes.
# Resource/host failures remain observations to rerun, even with trap-looking paths.
mkdir "$source_directory/traps"
cp tests/conformance/trap/integer_shift_width.vva "$source_directory/traps/overflow.vva"
cat > "$source_directory/traps/division.vva" <<'SOURCE'
// expect: trap R0002
pub fn probe() -> i64 {
    let divisor = 0i64;
    7i64 / divisor
}
SOURCE
cat > "$source_directory/traps/bounds.vva" <<'SOURCE'
// expect: trap R0003
pub fn probe() -> i64 {
    let values = vec![1i64];
    values[1]
}
SOURCE
cat > "$source_directory/traps/assertion.vva" <<'SOURCE'
// expect: trap R0005
pub fn probe() { assert!(false); }
SOURCE
cat > "$source_directory/traps/explicit.vva" <<'SOURCE'
// expect: trap R0004
pub fn probe() { panic!("a closed semantic trap\nR0006 is message text"); }
SOURCE
for pass in cold warm; do
    "$compiler" test "$source_directory/traps" --jobs 2 --store "$store" --store-key "$key" --stats \
        > "$test_directory/traps-$pass.out" 2> "$test_directory/traps-$pass.log"
    sed 's/ ([0-9][0-9]*[.][0-9][0-9]* s)$//' "$test_directory/traps-$pass.out" > "$test_directory/traps-$pass.summary"
done
cmp "$test_directory/traps-cold.summary" "$test_directory/traps-warm.summary"
(( $(field "$test_directory/traps-warm.log" test_reused) == 5 )) || fail "closed semantic traps were not reused"

cat > "$source_directory/R0003-native-resource.vva" <<'SOURCE'
pub fn probe() -> i64 { 42 }
SOURCE
printf 'run\tprobe\t%s/R0003-native-resource.vva\n' "$source_directory" > "$test_directory/resource-batch"
for pass in first repeated; do
    (
        # The ten slots include only stdin, stdout and stderr at entry.
        # Do not charge inherited timer and job locks to this fixture.
        exec 3>&- 4>&- 5>&- 6>&- 7>&- 8>&- 9>&-
        ulimit -n 10
        exec "$compiler" batch "$test_directory/resource-batch" --engines native \
            --store "$store" --store-key "$key" --stats
    ) \
        > "$test_directory/resource-$pass.out" 2> "$test_directory/resource-$pass.log"
    grep -Eq '"checkStatus":0,"status":[1-9][0-9]*.*E_(IO|HOST)' "$test_directory/resource-$pass.out" ||
        fail "descriptor refusal did not reach native execution setup"
    (( $(field "$test_directory/resource-$pass.log" test_reused) == 0 )) ||
        fail "transient resource failure was reused"
    if [[ "$pass" == repeated ]]; then
        (( $(field "$test_directory/resource-$pass.log" store_hits) > 0 )) ||
            fail "descriptor refusal disabled the store"
    fi
done
"$compiler" batch "$test_directory/resource-batch" --engines native \
    --store "$store" --store-key "$key" --stats \
    > "$test_directory/resource-recovered.out" 2> "$test_directory/resource-recovered.log"
grep -q '"checkStatus":0,"status":0,"stdoutHex":"34320a"' "$test_directory/resource-recovered.out" ||
    fail "restored descriptor limit replayed a resource failure"
(( $(field "$test_directory/resource-recovered.log" test_reused) == 0 )) ||
    fail "resource failure became a reusable observation"

# An explicit raw runtime can inspect kernel allocation outcomes. Its code and
# body checking remains independent, but its executions are not closed observations.
for pass in cold warm; do
    "$compiler" batch "$test_directory/resource-batch" --engines native,interpreter --roundtrip \
        --runtime-source library/runtime.vva --store "$store" --store-key "$key" --stats \
        > "$test_directory/runtime-$pass.out" 2> "$test_directory/runtime-$pass.log"
    grep -q '"checkStatus":0,"status":0,"stdoutHex":"34320a"' "$test_directory/runtime-$pass.out" ||
        fail "explicit runtime probe did not complete"
    (( $(field "$test_directory/runtime-$pass.log" test_reused) == 0 )) ||
        fail "explicit runtime execution was reused"
done
(( $(field "$test_directory/runtime-warm.log" checked_reused) == 0 )) ||
    fail "explicit runtime reused untrusted admission"
(( $(field "$test_directory/runtime-warm.log" checked_rechecked) > 0 )) ||
    fail "explicit runtime did not recheck bodies"

# Whole-image identity includes exact runtime-source bytes, even a harmless edit.
cp library/runtime.vva "$test_directory/runtime.vva"
cached_build runtime-image-cold --runtime-source "$test_directory/runtime.vva"
cp "$test_directory/result" "$test_directory/runtime-image-expected"
cached_build runtime-image-warm --runtime-source "$test_directory/runtime.vva"
(( $(field "$test_directory/runtime-image-warm.log" build_reused) > 0 )) ||
    fail "explicit runtime image was not reused"
printf '\n// changed runtime input closure\n' >> "$test_directory/runtime.vva"
cached_build runtime-image-changed --runtime-source "$test_directory/runtime.vva"
cmp "$test_directory/runtime-image-expected" "$test_directory/result"
(( $(field "$test_directory/runtime-image-changed.log" build_reused) == 0 )) ||
    fail "runtime-source edit replayed an old image"

# Directory effects must run even if source and expected output are unchanged.
cat > "$source_directory/effect.vva" <<SOURCE
// expect: output
pub fn main(mut world: World) {
    let mut directory = world.directory("$test_directory").unwrap();
    let mut file = directory.create("effect").unwrap();
    file.write_all(b"executed").unwrap();
}
SOURCE
for pass in cold warm; do
    rm -f "$test_directory/effect"
    "$compiler" test "$source_directory/effect.vva" --jobs 1 --store "$store" --store-key "$key" --stats \
        > "$test_directory/effect-$pass.out" 2> "$test_directory/effect-$pass.log"
    [[ $(cat "$test_directory/effect") == executed ]] || fail "$pass effectful test was skipped"
    (( $(field "$test_directory/effect-$pass.log" test_reused) == 0 )) ||
        fail "$pass Directory effect was reused"
done

# Function fragments remain relocatable across mixed hits, changing earlier
# control flow, literal interning and demanded owning cleanup.
relocation_store="$test_directory/relocation-store"
mkdir "$relocation_store"
cat > "$source_directory/relocation.vva" <<'SOURCE'
struct Owner { value: i64 }
impl Drop for Owner {
    fn drop(&mut self) { assert!(self.value == 7); }
}
fn earlier(x: i64) -> i64 {
    let shared = "reused literal";
    if x > 2 { shared.len() as i64 } else { x }
}
fn later(x: i64) -> i64 {
    let shared = "reused literal";
    let fresh = "new literal";
    if shared.len() > 3 { x + fresh.len() as i64 } else { 0 }
}
fn cleanup() -> i64 {
    let mut values = Vec::new();
    values.push(Box::new(Owner { value: 7 }));
    values.len() as i64
}
pub fn probe() -> i64 { earlier(4) + later(30) + cleanup() }
SOURCE
relocation_build() {
    local label=$1
    rm -f "$relocation_store"/inputs-image-*
    "$compiler" build relocation.vva --source-dir "$source_directory" --store "$relocation_store" --store-key "$key" --stats \
        -o "$test_directory/relocation-result" > "$test_directory/relocation-$label.out" 2> "$test_directory/relocation-$label.log"
    cmp "$test_directory/relocation-expected" "$test_directory/relocation-result"
}
"$compiler" build relocation.vva --source-dir "$source_directory" --no-store -o "$test_directory/relocation-expected"
relocation_build cold
relocation_build warm
warm_emitted=$(field "$test_directory/relocation-warm.log" emitted_reused)
(( warm_emitted > 1 )) || fail "relocation fixture did not reuse multiple functions"
# A pack authenticates several fragments together. Changing one equal-span
# body leaves its peers reusable while requiring one new native fragment.
sed -i 's/if shared.len() > 3/if shared.len() > 4/' "$source_directory/relocation.vva"
"$compiler" build relocation.vva --source-dir "$source_directory" --no-store -o "$test_directory/relocation-expected"
relocation_build mixed
mixed_emitted=$(field "$test_directory/relocation-mixed.log" emitted_reused)
(( mixed_emitted > 0 && mixed_emitted < warm_emitted )) || fail "mixed emission did not combine hits and misses"
# Preserve line numbers so unchanged bodies retain their exact diagnostic input.
sed -i 's/if x > 2 { shared.len() as i64 } else { x }/if x > 2 { if x > 3 { let extra = "earlier extra literal"; shared.len() as i64 + extra.len() as i64 - extra.len() as i64 } else { x } } else { x }/' "$source_directory/relocation.vva"
"$compiler" build relocation.vva --source-dir "$source_directory" --no-store -o "$test_directory/relocation-expected"
relocation_build changed
changed_emitted=$(field "$test_directory/relocation-changed.log" emitted_reused)
(( changed_emitted > 0 && changed_emitted < warm_emitted )) || fail "body change did not retain unchanged function fragments"
"$compiler" run relocation.vva --source-dir "$source_directory" --engine native --store "$relocation_store" --store-key "$key" \
    > "$test_directory/relocation-native"
"$compiler" run relocation.vva --source-dir "$source_directory" --engine interpreter --no-store \
    > "$test_directory/relocation-interpreted"
cmp "$test_directory/relocation-native" "$test_directory/relocation-interpreted"
[[ $(cat "$test_directory/relocation-native") == 56 ]] || fail "relocated fragments changed observable behavior"

# The same store implementation uses a tiny bound here; exercise real signed
# entries and oldest-generation eviction without hashing hundreds of MiB.
bounded="$test_directory/bounded"
mkdir "$bounded"
mkdir "$test_directory/capacity-source"
sh tools/harness-closure.sh tools/store-capacity.vva "$test_directory/capacity-source"
"$compiler" build main.vva --source-dir "$test_directory/capacity-source" --no-store -o "$test_directory/capacity-a"
"$test_directory/capacity-a" "$bounded" "$key" 4096 0 3 > "$test_directory/capacity-a.log"
mapfile -t generation_a < <(find "$bounded" -maxdepth 1 -type f -name 'capacity-*')
(( ${#generation_a[@]} == 3 )) || fail "capacity fixture did not retain its first generation"
cp "$test_directory/capacity-a" "$test_directory/capacity-b"
printf 'another bounded-store generation\n' >> "$test_directory/capacity-b"
"$test_directory/capacity-b" "$bounded" "$key" 4096 100 3 > "$test_directory/capacity-b.log"
for entry in "${generation_a[@]}"; do
    [[ ! -e "$entry" ]] || fail "capacity evicted the new generation before the old one"
done
"$test_directory/capacity-b" "$bounded" "$key" 4096 200 32 > "$test_directory/capacity-many.log"
grep -Eq 'evicted=[1-9][0-9]*' "$test_directory/capacity-many.log" || fail "capacity fixture did not cross its bound"
bounded_bytes=$(find "$bounded" -maxdepth 1 -type f -printf '%s\n' | awk '{ sum += $1 } END { print sum+0 }')
(( bounded_bytes <= 4096 )) || fail "authenticated bytes plus index exceed the store bound"
printf 'forged size index\n' > "$bounded/.budget-index"
"$test_directory/capacity-b" "$bounded" "$key" 4096 300 1 > "$test_directory/capacity-forged.log"
bounded_bytes=$(find "$bounded" -maxdepth 1 -type f -printf '%s\n' | awk '{ sum += $1 } END { print sum+0 }')
(( bounded_bytes <= 4096 )) || fail "forged policy metadata escaped bounded publication"

# Losing a process before its index checkpoint leaves only disposable misses.
stale_entry=$(find "$bounded" -maxdepth 1 -type f -name 'capacity-*' | head -1)
cp "$bounded/.budget-index" "$test_directory/budget-before"
find "$bounded" -maxdepth 1 -type f -name 'capacity-*' | sort > "$test_directory/budget-files-before"
if "$test_directory/capacity-b" "$bounded" "$key" 4096 400 1 interrupt > "$test_directory/capacity-interrupt.log" 2>&1; then
    fail "interrupted publisher ran its normal checkpoint"
fi
grep -q 'interrupted before store index checkpoint' "$test_directory/capacity-interrupt.log" ||
    fail "publisher failed before the intended interruption"
cmp "$bounded/.budget-index" "$test_directory/budget-before"
find "$bounded" -maxdepth 1 -type f -name 'capacity-*' | sort > "$test_directory/budget-files-after"
orphan=$(comm -13 "$test_directory/budget-files-before" "$test_directory/budget-files-after")
[[ -n "$orphan" && -f "$orphan" ]] || fail "interrupted publisher left no owned orphan"
"$test_directory/capacity-b" "$bounded" "$key" 4096 500 1 > "$test_directory/capacity-recovered.log"
[[ ! -e "$orphan" ]] || fail "writer retained an unindexed owned orphan"
cp "$bounded/.budget-index" "$test_directory/budget-before"
if "$test_directory/capacity-b" "$bounded" "$key" 4096 300 1 interrupt 1536 > "$test_directory/capacity-stale-size.log" 2>&1; then
    fail "enlarged publisher ran its normal checkpoint"
fi
grep -q 'interrupted before store index checkpoint' "$test_directory/capacity-stale-size.log" ||
    fail "enlarged publisher failed before the intended interruption"
cmp "$bounded/.budget-index" "$test_directory/budget-before"
(( $(wc -c < "$stale_entry") > 1536 )) || fail "stale-size fixture did not grow"
"$test_directory/capacity-b" "$bounded" "$key" 4096 600 1 > "$test_directory/capacity-size-recovered.log"
[[ ! -e "$stale_entry" ]] || fail "writer trusted stale byte accounting for a larger pack"
bounded_bytes=$(find "$bounded" -maxdepth 1 -type f -printf '%s\n' | awk '{ sum += $1 } END { print sum+0 }')
(( bounded_bytes <= 4096 )) || fail "checkpoint interruption escaped the publication bound"
"$compiler" build main.vva --source-dir "$source_directory" --store "$bounded" --store-key "$key" --store-bytes 4096 -o "$test_directory/capacity-result"
cmp "$test_directory/expected" "$test_directory/capacity-result"
bounded_bytes=$(find "$bounded" -maxdepth 1 -type f -printf '%s\n' | awk '{ sum += $1 } END { print sum+0 }')
(( bounded_bytes <= 4096 )) || fail "ordinary build exceeded its explicit disposable-store bound"

# Hostile FIFOs must miss without waiting for a reader or writer, including
# old-generation metadata that this compilation would not otherwise request.
fifo_build() {
    local label=$1 executable=$2
    if ! timeout --kill-after=2s 30s "$executable" build main.vva --source-dir "$source_directory" \
        --store "$store" --store-key "$key" -o "$test_directory/result" \
        > "$test_directory/fifo-$label.out" 2> "$test_directory/fifo-$label.log"; then
        fail "FIFO $label blocked or changed an ordinary build"
    fi
    cmp "$test_directory/expected" "$test_directory/result"
}
for attack in raw index lock old-generation; do
    restore
    without_image
    executable="$compiler"
    case "$attack" in
        index) rm -f "$store/.budget-index"; mkfifo "$store/.budget-index" ;;
        lock) rm -f "$store/.budget-lock"; mkfifo "$store/.budget-lock" ;;
        raw|old-generation)
            entry=$(find "$store" -maxdepth 1 -type f -name 'native-*' | head -1)
            [[ -n "$entry" ]] || fail "FIFO fixture found no native pack"
            rm "$entry"
            mkfifo "$entry"
            if [[ "$attack" == old-generation ]]; then
                cp "$compiler" "$test_directory/fifo-compiler"
                printf 'different FIFO-scan producer\n' >> "$test_directory/fifo-compiler"
                executable="$test_directory/fifo-compiler"
            fi
            ;;
    esac
    fifo_build "$attack" "$executable"
done

# Remove the directory after the compiler has actually opened its capability.
# Bodies are deliberately independent; the test exercises store disappearance,
# not large-program acceptance limits.
awk 'BEGIN { for (i=0;i<1000;i++) print "fn f" i "() -> i64 { " i " }"; print "pub fn probe() -> i64 { f0() + 42 }" }' > "$source_directory/many.vva"
rm -rf "$store"
mkdir "$store"
absolute_store=$(realpath "$store")
"$compiler" check many.vva --source-dir "$source_directory" --store "$store" --store-key "$key" \
    > "$test_directory/disappeared.out" 2> "$test_directory/disappeared.log" &
children=("$!")
observed=0
while kill -0 "${children[0]}" 2>/dev/null; do
    for descriptor in /proc/"${children[0]}"/fd/*; do
        if [[ $(readlink "$descriptor" 2>/dev/null || :) == "$absolute_store" ]]; then
            rm -rf "$store"
            observed=1
            break 2
        fi
    done
done
wait "${children[0]}"
children=()
(( observed == 1 )) || fail "disappearance test did not observe the open store"
bash tools/parse-cache-test.sh "$compiler"

# A checkpoint must reconsider direct calls when either the actuals or the
# callee operation changes, before advancing the checkpoint or replacing an ELF.
mkdir "$store"
printf 'mod dependency;\npub fn probe() -> u16 { dependency::price(200, 200) }\n' > "$source_file"
printf 'pub fn price(a: u16, b: u16) -> u16 { a * b }\n' > "$source_directory/dependency.vva"
cached_build range-product
[[ $("$compiler" run main.vva --source-dir "$source_directory" --no-store) == 40000 ]]

reject_source_edit() {
    local label=$1 diagnostic=$2 route
    cp "$test_directory/result" "$test_directory/prior-image"
    if cached_build "$label-warm"; then fail "$label edit was admitted from the checkpoint"; fi
    local warm_log="$test_directory/$label-warm.log"
    (( $(field "$warm_log" front_reused) > 0 )) || fail "$label edit did not resume the authenticated checkpoint"
    (( $(field "$warm_log" front_definitions) == 1 )) || fail "$label edit did not isolate one definition"
    cmp "$test_directory/result" "$test_directory/prior-image"
    if "$compiler" build main.vva --source-dir "$source_directory" --no-store \
        -o "$test_directory/result" > "$test_directory/$label-cold.out" \
        2> "$test_directory/$label-cold.log"; then
        fail "$label edit was admitted in cold elaboration"
    fi
    cmp "$test_directory/result" "$test_directory/prior-image"
    for route in warm cold; do
        grep -E "$diagnostic" \
            "$test_directory/$label-$route.log" > "$test_directory/$route-diagnostic"
    done
    cmp "$test_directory/warm-diagnostic" "$test_directory/cold-diagnostic"
}
overflow='^.*main\.vva:2:.*: E_OVERFLOW .*dependency\.vva:1:.*: 300 \* 300 does not fit u16$'
sed -i 's/200/300/g' "$source_file"
reject_source_edit range-caller "$overflow"
sed -i 's/\*/+/' "$source_directory/dependency.vva"
cached_build range-sum
[[ $("$compiler" run main.vva --source-dir "$source_directory" --no-store) == 600 ]]
sed -i 's/+/\*/' "$source_directory/dependency.vva"
reject_source_edit range-callee "$overflow"

cat > "$source_file" <<'SOURCE'
mod dependency;
use dependency::{Codec, Plain};
pub fn probe() -> usize { dependency::need(4usize) + Plain.width(8usize) }
SOURCE
cat > "$source_directory/dependency.vva" <<'SOURCE'
#[requires(n >= 4usize)]
pub fn need(n: usize) -> usize { n }
pub trait Codec {
    #[ensures(result <= n)]
    fn width(&self, n: usize) -> usize;
}
pub struct Plain;
impl Codec for Plain {
    fn width(&self, n: usize) -> usize { n / 2usize }
}
SOURCE
cached_build spec-valid
sed -i 's/need(4usize)/need(3usize)/' "$source_file"
reject_source_edit spec-caller 'main\.vva:3:[0-9]+: E_CONTRACT cannot prove precondition .*arg0 >= 4usize .*dependency\.vva:1:1'
sed -i 's/need(3usize)/need(4usize)/' "$source_file"
sed -i 's,n / 2usize,n + 2usize,' "$source_directory/dependency.vva"
reject_source_edit spec-inherited 'dependency\.vva:9:[0-9]+: E_CONTRACT cannot prove inherited postcondition .*result <= arg1 .*dependency\.vva:4:5'
printf 'ok authenticated store (identity, byte reproduction, rejection, hostile entries, unavailable storage, concurrent publication)\n'
