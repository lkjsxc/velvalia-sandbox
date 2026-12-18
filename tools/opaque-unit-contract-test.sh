#!/usr/bin/env bash
# Semantic contracts and cold object selection across source-unit store transitions.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
previous=${2:-}
if [[ -n $previous ]]; then previous=$(realpath "$previous"); fi
mkdir -p target
work=$(mktemp -d "$PWD/target/opaque-contracts.XXXXXX")
trap 'status=$?; if ((status)) && [[ -f $work/log ]]; then cat "$work/log" >&2; fi; rm -rf "$work"' EXIT
umask 077
mkdir "$work/src" "$work/store"
head -c 32 /dev/urandom > "$work/key"
common=(units.vva --source-dir "$work/src" --library-dir library --store-key "$work/key" --stats)
build() {
    local store=$1 expected=$2
    "$compiler" build-units "${common[@]}" --store "$store" --grant out -o "$work/image" > "$work/log" 2>&1
    [[ $("$work/image") == "$expected" ]]
    grep '^VELVALIA_UNITS ' "$work/log"
}
checked() {
    grep -Eq "^VELVALIA_UNIT_DETAIL name=$1 disposition=checked checked_bodies=[1-9][0-9]* " "$work/log"
}
refuse() {
    local diagnostic=$1
    cp "$work/image" "$work/published"
    if "$compiler" build-units "${common[@]}" --store "$work/store" --grant out -o "$work/image" > "$work/log" 2>&1; then
        echo "expected refusal $diagnostic" >&2
        exit 1
    fi
    grep -Eq "$diagnostic" "$work/log"
    cmp "$work/published" "$work/image"
}
cat > "$work/src/units.vva" <<'VVA'
const UNITS: &[&str] = &["owner=owner.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=owner"];
const ENTRY: &str = "app::main";
VVA
cat > "$work/src/owner.vva" <<'VVA'
pub struct Word { pub value: i64 }
impl Word { pub fn make() -> Word { Word { value: 42i64 } } }
pub fn make() -> Word { Word::make() }
VVA
cat > "$work/src/app.vva" <<'VVA'
pub fn main(mut out: Stdout) {
    let word = crate::owner::make();
    let field = &word.value;
    out.write(format!("{}\n", *field).as_bytes());
}
VVA
# A client really took and dereferenced a field loan before the seal existed.
build "$work/store" 42
sed -i -e 's/{ pub value: i64 }/{ pub spare: i64, pub value: i64 }/' \
       -e 's/{ value: 42i64 }/{ spare: 7i64, value: 42i64 }/' "$work/src/owner.vva"
build "$work/store" 42
checked app
sed -i '1s/^pub struct /pub sealed struct /' "$work/src/owner.vva"
refuse 'app.vva:[0-9]+:[0-9]+: E_SEAL'
# The owner is the only reader now. Removing its seal still changes the contract.
cat >> "$work/src/owner.vva" <<'VVA'
impl Word { pub fn value(word: &Word) -> i64 { word.value } }
pub fn read(word: &Word) -> i64 { Word::value(word) }
VVA
cat > "$work/src/app.vva" <<'VVA'
pub fn main(mut out: Stdout) {
    let word = crate::owner::make();
    let answer = crate::owner::read(&word);
    out.write(format!("{answer}\n").as_bytes());
}
VVA
build "$work/store" 42
cp "$work/src/owner.vva" "$work/sealed"
sed -i '1s/^pub sealed struct /pub struct /' "$work/src/owner.vva"
build "$work/store" 42
checked app
# Each of these edits preserves the client's source and printable result.
cp "$work/sealed" "$work/src/owner.vva"
build "$work/store" 42
sed -i '1s/^/#[derive(Clone, Copy)] /' "$work/src/owner.vva"
build "$work/store" 42
checked app
sed -i 's/fn value(word: \&Word) -> i64 { word.value }/fn value(word: \&Word) -> u64 { word.value as u64 }/; s/fn read(word: \&Word) -> i64/fn read(word: \&Word) -> u64/' "$work/src/owner.vva"
build "$work/store" 42
checked app
# Adding a destructor changes cleanup even though the value size and API stay fixed.
cat > "$work/src/owner.vva" <<'VVA'
pub sealed struct Ticket { out: Stdout }
impl Ticket { pub fn issue(out: Stdout) -> Ticket { Ticket { out } } }
pub fn issue(out: Stdout) -> Ticket { Ticket::issue(out) }
VVA
cat > "$work/src/app.vva" <<'VVA'
pub fn main(out: Stdout) {
    let ticket = crate::owner::issue(out);
    drop(ticket);
}
VVA
build "$work/store" ''
printf '%s\n' 'impl Drop for Ticket { fn drop(&mut self) { self.out.write(b"42"); } }' >> "$work/src/owner.vva"
build "$work/store" 42
checked app
# Insert a middle unit. Its public alias is the original owner's sealed nominal.
cat > "$work/src/units.vva" <<'VVA'
const UNITS: &[&str] = &["owner=owner.vva", "facade=facade.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["facade=owner", "app=facade"];
const ENTRY: &str = "app::main";
VVA
cat > "$work/src/owner.vva" <<'VVA'
pub sealed struct Word { pub value: i64 }
impl Word { pub fn make() -> Word { Word { value: 42i64 } } }
pub fn make() -> Word { Word::make() }
impl Word { pub fn value(word: &Word) -> i64 { word.value } }
pub fn read(word: &Word) -> i64 { Word::value(word) }
VVA
cat > "$work/src/facade.vva" <<'VVA'
pub use crate::owner::Word as Value;
pub fn get() -> Value { crate::owner::make() }
pub fn read(word: &Value) -> i64 { crate::owner::read(word) }
VVA
cat > "$work/src/app.vva" <<'VVA'
fn pass(value: crate::facade::Value) -> crate::facade::Value { value }
pub fn main(mut out: Stdout) {
    let word = pass(crate::facade::get());
    let answer = crate::facade::read(&word);
    out.write(format!("{answer}\n").as_bytes());
}
VVA
build "$work/store" 42
sed -i -e 's/{ pub value: i64 }/{ pub spare: i64, pub value: i64 }/' \
       -e 's/{ value: 42i64 }/{ spare: 7i64, value: 42i64 }/' "$work/src/owner.vva"
build "$work/store" 42
cp "$work/image" "$work/three-unit"
mkdir "$work/fresh"
build "$work/fresh" 42
cmp "$work/image" "$work/three-unit"
sed -i 's/crate::facade::read(\&word)/word.value/' "$work/src/app.vva"
refuse 'app.vva:[0-9]+:[0-9]+: E_SEAL'
# Keep current input/body receipts but make the interface available only in
# the retired namespace. Restoring such a receipt must miss on every unit.
sed -i 's/let answer = word.value/let answer = crate::facade::read(\&word)/' "$work/src/app.vva"
shopt -s nullglob
current=("$work/fresh"/velvalia-unit-interface-7-*)
(( ${#current[@]} >= 3 ))
for entry in "${current[@]}"; do
    name=${entry##*/velvalia-unit-interface-7-}
    mv "$entry" "$work/fresh/velvalia-unit-interface-2-$name"
done
build "$work/fresh" 42
for unit in owner facade app; do checked "$unit"; done
cmp "$work/image" "$work/three-unit"
# Qualification may provide the prior compiler. Use its real authenticated
# v2 entries, input records and objects for the exact same paths and store key.
if [[ -n $previous ]]; then
    mkdir "$work/v2"
    "$previous" build-units "${common[@]}" --store "$work/v2" --grant out -o "$work/legacy-image" > "$work/log" 2>&1
    retired=("$work/v2"/velvalia-unit-interface-2-*)
    (( ${#retired[@]} >= 3 ))
    [[ $("$work/legacy-image") == 42 ]]
    build "$work/v2" 42
    for unit in owner facade app; do checked "$unit"; done
    cmp "$work/image" "$work/three-unit"
fi
# A must-consume declaration is always sealed. Its single non-Copy payload
# stays owned by the producer; a consumer can forward the entire token.
cat > "$work/src/units.vva" <<'VVA'
const UNITS: &[&str] = &["owner=owner.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=owner"];
const ENTRY: &str = "app::main";
VVA
cat > "$work/src/owner.vva" <<'VVA'
pub linear struct Pending { payload: Vec<i64> }
impl Pending {
    pub fn new() -> Pending { Pending { payload: vec![42i64] } }
    pub fn settle(token: Pending) -> i64 { let words = token.payload; words[0] }
}
pub fn new() -> Pending { Pending::new() }
pub fn settle(token: Pending) -> i64 { Pending::settle(token) }
VVA
cat > "$work/src/app.vva" <<'VVA'
fn pass(value: crate::owner::Pending) -> crate::owner::Pending { value }
pub fn main(mut out: Stdout) {
    let answer = crate::owner::settle(pass(crate::owner::new()));
    out.write(format!("{answer}\n").as_bytes());
}
VVA
build "$work/store" 42
sed -i 's/payload/words/g' "$work/src/owner.vva"
build "$work/store" 42
grep -Fqx 'VELVALIA_UNITS checked=1 reused=1 emitted=1 total=2' "$work/log"
grep -Eq '^VELVALIA_UNIT_DETAIL name=app disposition=reused checked_bodies=0 ' "$work/log"
# The opaque type can acquire another, purely private nominal type. The
# dependent has no instruction, signature or destructor mentioning PrivateWord.
mkdir "$work/wrapper-store"
cat > "$work/src/app.vva" <<'VVA'
use crate::owner::{Word, make, read};
fn pass(word: Word) -> Word { word }
pub fn main(mut out: Stdout) {
    let word = pass(make());
    out.write(format!("{}\n", read(&word)).as_bytes());
}
VVA
cat > "$work/src/owner.vva" <<'VVA'
pub sealed struct Word { storage: i64 }
impl Word {
    pub fn make() -> Word { Word { storage: 42i64 } }
    pub fn read(word: &Word) -> i64 { word.storage }
}
pub fn make() -> Word { Word::make() }
pub fn read(word: &Word) -> i64 { Word::read(word) }
VVA
build "$work/wrapper-store" 42
app_object_key() {
    sed -n 's/^VELVALIA_UNIT_DETAIL name=app .* object_key=\([0-9a-f]\{64\}\) .*/\1/p' "$work/log"
}
previous_object=$(app_object_key)
[[ -n $previous_object ]]
check_private_edit() {
    local phase=$1 fresh="$work/$1-fresh" next_object
    build "$work/wrapper-store" 42
    grep -Fxq 'VELVALIA_UNITS checked=1 reused=1 emitted=2 total=2' "$work/log"
    grep -Eq '^VELVALIA_UNIT_DETAIL name=app disposition=reused checked_bodies=0 ' "$work/log"
    next_object=$(app_object_key)
    [[ -n $next_object && $next_object != "$previous_object" ]]
    cp "$work/image" "$work/$phase"
    mkdir "$fresh"
    build "$fresh" 42
    [[ $(app_object_key) == "$next_object" ]]
    cmp "$work/$phase" "$work/image"
    previous_object=$next_object
}
cat > "$work/src/owner.vva" <<'VVA'
pub sealed struct Word { storage: PrivateWord }
struct PrivateWord { x: i64 }
impl Word {
    pub fn make() -> Word { Word { storage: PrivateWord { x: 42i64 } } }
    pub fn read(word: &Word) -> i64 { word.storage.x }
}
pub fn make() -> Word { Word::make() }
pub fn read(word: &Word) -> i64 { Word::read(word) }
VVA
check_private_edit nested
sed -i -e 's/struct PrivateWord { x: i64 }/struct PrivateWord { spare: i64, x: i64 }/' \
       -e 's/PrivateWord { x: 42i64 }/PrivateWord { spare: 7i64, x: 42i64 }/' "$work/src/owner.vva"
check_private_edit widened
# A sealed enum gains a wider payload variant. The client forwards the whole
# value, while the new factory exercises the enlarged variant on both paths.
mkdir "$work/enum-store" "$work/enum-cold"
cat > "$work/src/app.vva" <<'VVA'
fn pass(value: crate::owner::Value) -> crate::owner::Value { value }
pub fn main(mut out: Stdout) {
    let value = pass(crate::owner::make());
    let answer = crate::owner::read(&value);
    out.write(format!("{answer}\n").as_bytes());
}
VVA
cat > "$work/src/owner.vva" <<'VVA'
pub sealed enum Value { Empty, Word(i64) }
impl Value {
    pub fn make() -> Value { Value::Word(42i64) }
    pub fn read(value: &Value) -> i64 {
        match value { Value::Empty => 0i64, Value::Word(word) => *word }
    }
}
pub fn make() -> Value { Value::make() }
pub fn read(value: &Value) -> i64 { Value::read(value) }
VVA
build "$work/enum-store" 42
before_enum=$(app_object_key)
before_enum_bytes=$(sed -n 's/^VELVALIA_UNIT_DETAIL name=app .* object_code_bytes=//p' "$work/log")
[[ -n $before_enum && -n $before_enum_bytes ]]
cat > "$work/src/owner.vva" <<'VVA'
pub sealed enum Value { Empty, Word(i64), Wide(i64, i64, i64) }
impl Value {
    pub fn make() -> Value { Value::Wide(7i64, 42i64, 9i64) }
    pub fn read(value: &Value) -> i64 {
        match value { Value::Empty => 0i64, Value::Word(word) => *word, Value::Wide(_, word, _) => *word }
    }
}
pub fn make() -> Value { Value::make() }
pub fn read(value: &Value) -> i64 { Value::read(value) }
VVA
build "$work/enum-store" 42
grep -Fxq 'VELVALIA_UNITS checked=1 reused=1 emitted=2 total=2' "$work/log"
grep -Eq '^VELVALIA_UNIT_DETAIL name=app disposition=reused checked_bodies=0 ' "$work/log"
after_enum=$(app_object_key)
after_enum_bytes=$(sed -n 's/^VELVALIA_UNIT_DETAIL name=app .* object_code_bytes=//p' "$work/log")
[[ -n $after_enum && $before_enum != "$after_enum" ]]
(( after_enum_bytes > before_enum_bytes ))
cp "$work/image" "$work/enum-warm"
build "$work/enum-cold" 42
[[ $(app_object_key) == "$after_enum" ]]
cmp "$work/image" "$work/enum-warm"
# ENTRY permits a private function to be exported from its defining unit.
# Switching it changes the selected contract with all source files untouched.
mkdir "$work/entry-store" "$work/entry-cold"
cat > "$work/src/units.vva" <<'VVA'
const UNITS: &[&str] = &["owner=owner.vva", "bystander=bystander.vva"];
const DEPENDS: &[&str] = &[];
const ENTRY: &str = "owner::first";
VVA
cat > "$work/src/owner.vva" <<'VVA'
pub sealed struct Word { word: i64 }
fn first(mut out: Stdout) { out.write(b"first"); }
fn second(mut out: Stdout) { out.write(b"second"); }
VVA
echo 'pub fn touch() -> i64 { 42i64 }' > "$work/src/bystander.vva"
build "$work/entry-store" first
cp "$work/image" "$work/first-entry"
sed -i 's/owner::first/owner::second/' "$work/src/units.vva"
build "$work/entry-store" second
checked owner
grep -Eq '^VELVALIA_UNIT_DETAIL name=bystander disposition=reused checked_bodies=0 ' "$work/log"
cp "$work/image" "$work/second-entry"
build "$work/entry-cold" second
cmp "$work/second-entry" "$work/image"
sed -i 's/owner::second/owner::first/' "$work/src/units.vva"
build "$work/entry-store" first
cmp "$work/first-entry" "$work/image"
echo 'ok opaque source contracts, public loans, destructor binding, reexports, must-consume payload, entry selection and retired unit interfaces'
