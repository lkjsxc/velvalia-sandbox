#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
fixtures="$PWD/tests/fixtures/package-rule/source"
mkdir -p target
work=${VELVALIA_PACKAGE_WORK:-$(mktemp -d "$PWD/target/package-rule-test.XXXXXX")}
mkdir -p "$work/src" "$work/logs" "$work/store" target/package-rule
work=$(realpath "$work")
umask 077
head -c 32 /dev/urandom > "$work/key"
trap 'status=$?; if ((status)); then echo "package rule evidence: $work" >&2; fi' EXIT
cp "$fixtures/owner.vva" "$fixtures/app.vva" "$fixtures/whole.vva" "$fixtures/units.vva" "$work/src/"
common=(units.vva --source-dir "$work/src" --library-dir library --store-key "$work/key" --stats)
grants=(--grant out)
field() {
    awk -v name="name=$2" -v key="$3=" '
      $1 == "VELVALIA_UNIT_DETAIL" && $2 == name {
        for (i=3; i<=NF; ++i) if (index($i,key)==1) { print substr($i,length(key)+1); found++ }
      }
      END { if (found!=1) exit 1 }
    ' "$work/logs/$1.log"
}
build() {
    local phase=$1 expected=$2 store=${3:-$work/store}
    mkdir -p "$store"
    "$compiler" build-units "${common[@]}" "${grants[@]}" --store "$store" -o "$work/image" > "$work/logs/$phase.log" 2>&1 ||
        { cat "$work/logs/$phase.log" >&2; return 1; }
    "$work/image" > "$work/logs/$phase-native.log" 2>&1
    [[ $(cat "$work/logs/$phase-native.log") == "$expected" ]]
    "$compiler" run whole.vva --source-dir "$work/src" --library-dir library --engine interpreter > "$work/logs/$phase-interpreter.log" 2>&1
    [[ $(cat "$work/logs/$phase-interpreter.log") == "$expected" ]]
    printf '%s ' "$phase"; grep '^VELVALIA_UNITS ' "$work/logs/$phase.log"
}
counts() { grep -Fqx "VELVALIA_UNITS checked=$2 reused=$3 emitted=$4 total=2" "$work/logs/$1.log"; }
cold_equal() {
    local phase=$1 expected=$2
    cp "$work/image" "$work/warm-image"
    build "$phase-cold" "$expected" "$work/$phase-cold-store"
    cmp "$work/warm-image" "$work/image"
    for key in object_key object object_code_bytes; do
        [[ $(field "$phase" app "$key") == "$(field "$phase-cold" app "$key")" ]]
    done
}
refuse() {
    local phase=$1 pattern=$2 store=${3:-$work/store}
    mkdir -p "$store"
    cp "$work/image" "$work/prior-image"
    if "$compiler" build-units "${common[@]}" "${grants[@]}" --store "$store" -o "$work/image" > "$work/logs/$phase.log" 2>&1; then
        echo "expected refusal: $phase" >&2; exit 1
    fi
    grep -Eq "$pattern" "$work/logs/$phase.log" || { cat "$work/logs/$phase.log" >&2; exit 1; }
    cmp "$work/prior-image" "$work/image"
}
"$compiler" runtime-ir > target/package-rule/runtime.vvair
"$compiler" build src/package_rule_main.vva --library-dir library --runtime-source library/runtime.vva -o "$work/kernel-controls" > "$work/logs/kernel-build.log" 2>&1
"$work/kernel-controls" > "$work/logs/kernel-run.log" 2>&1
cat "$work/logs/kernel-run.log"
build sealed-initial 42
counts sealed-initial 2 0 2
build sealed-unchanged 42
counts sealed-unchanged 0 2 0
# A changed concrete instruction is independently bound to the new template.
sed -i 's/{ Vault { value: value } }/{ let _unused = 7i64; Vault { value: value } }/' "$work/src/owner.vva"
build template-private-edit 42
counts template-private-edit 1 1 1
[[ $(field template-private-edit app checked_bodies) == 0 ]]
[[ $(field sealed-initial app admission) == "$(field template-private-edit app admission)" ]]
[[ $(field sealed-initial owner object_key) == "$(field template-private-edit owner object_key)" ]]
[[ $(field sealed-initial app object_key) != "$(field template-private-edit app object_key)" ]]
cold_equal template-private-edit 42
# Keep source columns and argument/local spelling fixed, so only private labels differ.
sed -i 's/{ value: T }/{ stuff: T }/; s/Vault { value: value }/Vault { stuff: value }/; s/{ value.value }/{ value.stuff }/' "$work/src/owner.vva"
build field-rename 42
counts field-rename 1 1 0
[[ $(field template-private-edit app object_key) == "$(field field-rename app object_key)" ]]
cold_equal field-rename 42

cp "$fixtures/copy.vva" "$work/src/app.vva"
build client-copy 42 "$work/copy-store"
sed -i '/#\[derive(Clone, Copy)\]/d' "$work/src/app.vva"
refuse client-noncopy 'E_MOVE'

# The actual client destructor runs once, in the client's unit, after take.
cp "$fixtures/drop.vva" "$work/src/app.vva"
cat > "$work/src/whole.vva" <<'VVA'
mod owner; mod app;
fn main(world: World) { app::main(world); }
VVA
grants=()
build client-drop $'drop\n42' "$work/drop-store"
cold_equal client-drop $'drop\n42'

# A new cleanup(T) obligation may not reuse a previously pure client.
cp "$fixtures/owner.vva" "$work/src/owner.vva"
cp "$fixtures/cleanup-pure.vva" "$work/src/app.vva"
build cleanup-before $'drop\n42'
sed -i 's/{ Vault { value: value } }/{ drop(value); panic!("private cleanup"); }/' "$work/src/owner.vva"
refuse cleanup-effect-warm 'E_AUTHORITY.*stdout_write'
refuse cleanup-effect-cold 'E_AUTHORITY.*stdout_write' "$work/cleanup-effect-cold-store"

# Abstract T cannot be duplicated even when today's caller supplies Copy i64.
cp "$fixtures/owner.vva" "$work/src/owner.vva"
sed -i 's/{ Vault { value: value } }/{ let first = Vault { value: value }; Vault { value: value } }/' "$work/src/owner.vva"
refuse template-noncopy-twice 'E_MOVE'
cp "$fixtures/owner.vva" "$fixtures/app.vva" "$fixtures/whole.vva" "$fixtures/units.vva" "$work/src/"
grants=(--grant out)

cat > "$work/src/worker.vva" <<'VVA'
pub fn answer() -> i64 { crate::owner::take(crate::owner::make(42i64)) }
VVA
cat > "$work/src/app.vva" <<'VVA'
pub fn answer() -> i64 { crate::worker::answer() }
pub fn main(mut out: Stdout) { let value = answer(); out.write(format!("{value}\n").as_bytes()); }
VVA
cat > "$work/src/units.vva" <<'VVA'
const UNITS: &[&str] = &["owner=owner.vva", "worker=worker.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["worker=owner", "app=worker"];
const ENTRY: &str = "app::main";
VVA
cat > "$work/src/whole.vva" <<'VVA'
mod owner; mod worker; mod app;
fn main() -> i64 { app::answer() }
VVA
build third-instantiator 42 "$work/third-store"

cat > "$work/src/facade.vva" <<'VVA'
pub use crate::owner::{Vault, make, take};
VVA
cat > "$work/src/units.vva" <<'VVA'
const UNITS: &[&str] = &["owner=owner.vva", "facade=facade.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["facade=owner", "app=facade"];
const ENTRY: &str = "app::main";
VVA
sed 's/crate::owner::/crate::facade::/g' "$fixtures/app.vva" > "$work/src/app.vva"
cat > "$work/src/whole.vva" <<'VVA'
mod owner; mod facade; mod app;
fn main() -> i64 { app::answer() }
VVA
build facade 42 "$work/facade-store"
cold_equal facade 42
cp "$fixtures/units.vva" "$fixtures/whole.vva" "$work/src/"
cat >> "$work/src/owner.vva" <<'VVA'
pub sealed struct Other<T> { value: T }
impl<T> Other<T> {
    pub fn make(value: T) -> Self { Other { value: value } }
    pub fn take(value: Self) -> T { value.value }
}
pub fn other_make<T>(value: T) -> Other<T> { Other::make(value) }
pub fn other_take<T>(value: Other<T>) -> T { Other::take(value) }
VVA
cat > "$work/src/app.vva" <<'VVA'
pub fn answer() -> i64 {
    let first = crate::owner::make(20i64);
    let second = crate::owner::other_make(22i64);
    crate::owner::take(first) + crate::owner::other_take(second)
}
pub fn main(mut out: Stdout) { let value = answer(); out.write(format!("{value}\n").as_bytes()); }
VVA
build two-families 42 "$work/two-store"
sed -i 's/crate::owner::other_take(second)/crate::owner::take(second)/' "$work/src/app.vva"
refuse mismatched-family 'E_TYPE'
borrowed="$PWD/tests/fixtures/package-rule/borrowing"
cp "$borrowed/"*.vva "$work/src/"
build borrowing-initial 42 "$work/borrowing-store"
counts borrowing-initial 2 0 2
build borrowing-unchanged 42 "$work/borrowing-store"
counts borrowing-unchanged 0 2 0
sed -i '/let mut reader = make_reader(\&bytes\[\.\.\]);/a\    drop(bytes);' "$work/src/app.vva"
# An owned backing value is needed to exercise the wrapper's carried loan.
sed -i 's/let bytes = \[11u8/let bytes = vec![11u8/' "$work/src/app.vva"
refuse reader-wrapper-escape 'app.vva:[0-9]+:[0-9]+: E_BORROW' "$work/borrowing-store"
cp "$borrowed/app.vva" "$work/src/"

# Add a by-value machine word after the borrowed field. Existing return
# origins keep the same leaf address while linked code uses the new layout.
sed -i 's/^    at: usize,$/    at: usize, reserved: usize,/; s/Self { data, at: 0 }/Self { data, at: 0, reserved: 0 }/' "$work/src/owner.vva"
build reader-layout 42 "$work/borrowing-store"
counts reader-layout 1 1 2
[[ $(field reader-layout app checked_bodies) == 0 ]]
[[ $(field reader-layout app admission) == "$(field borrowing-initial app admission)" ]]
cold_equal reader-layout 42

# The package family similarly changes layout and its constructor rows.
sed -i 's/{ items: Vec<T> }/{ items: Vec<T>, reserved: usize }/; s/Self { items }/Self { items, reserved: 0 }/' "$work/src/owner.vva"
build stack-layout 42 "$work/borrowing-store"
counts stack-layout 1 1 1
[[ $(field stack-layout app checked_bodies) == 0 ]]
[[ $(field stack-layout app admission) == "$(field reader-layout app admission)" ]]
cold_equal stack-layout 42

# A returned element keeps the stack borrowed through its final use.
sed -i '/let item = stack.peek().unwrap();/a\    drop(stack);' "$work/src/app.vva"
refuse stack-borrow-escape 'E_BORROW.*stack conflicts with shared borrow held by item' "$work/borrowing-store"
refuse stack-borrow-escape-cold 'E_BORROW.*stack conflicts with shared borrow held by item' "$work/escape-cold-store"
# A concrete factory returns the same application the client specializes. Its
# interface must restore from the store, including Vec and Option field rows.
cp "$borrowed/owner.vva" "$borrowed/app.vva" "$work/src/"
sed -i 's/self.items.last()/top(\&self.items)/' "$work/src/owner.vva"
cat >> "$work/src/owner.vva" <<'VVA'
fn top<T>(items: &Vec<T>) -> Option<&T> {
    if items.len() == 0 { None } else { Some(&items[items.len() - 1]) }
}
pub fn initial() -> Stack<i64> { Stack::new(vec![1i64, 11i64]) }

pub sealed struct Slot<T> { entry: Option<T> }
impl<T> Slot<T> {
    pub fn new(value: T) -> Self { Self { entry: Some(value) } }
    pub fn entry(&self) -> &Option<T> { &self.entry }
}
pub fn slot() -> Slot<i64> { Slot::new(13i64) }
VVA
sed -i 's/Stack::new(vec!\[1i64, 11i64\])/crate::owner::initial()/; /let item = stack.peek().unwrap();/a\    assert_eq!(*crate::owner::slot().entry(), Some(13i64));' "$work/src/app.vva"
build owner-factories 42 "$work/factory-store"
counts owner-factories 2 0 2
build owner-factories-restored 42 "$work/factory-store"
counts owner-factories-restored 0 2 0
cat >> "$work/src/owner.vva" <<'VVA'
impl<T> Slot<T> {
    pub fn take(&mut self) -> Option<T> { self.entry.take() }
}
VVA
take_line=$(awk '/pub fn take/ { print NR }' "$work/src/owner.vva")
refuse option-take-location "owner\.vva:${take_line}:[0-9]+: E_PACKAGE unsupported package callee, loan or intrinsic in .*Slot.*take" "$work/factory-store"

ordering="$PWD/tests/fixtures/package-rule/ordering"
cp "$ordering/"*.vva "$work/src/"
# Keep the specialized shape and source columns fixed for the reuse comparison.
sed -i 's/{ Self { value: max_of(a, b) } }/{ let _unused = 0i64; Self { value: max_of(a, b) } }/' "$work/src/owner.vva"
grants=()
ordered_store="$work/ordering-store"
build ordering-initial 42 "$ordered_store"
counts ordering-initial 2 0 2
build ordering-unchanged 42 "$ordered_store"
counts ordering-unchanged 0 2 0
sed -i 's/_unused = 0i64/_unused = 7i64/' "$work/src/owner.vva"
build ordering-private-edit 42 "$ordered_store"
counts ordering-private-edit 1 1 1
[[ $(field ordering-private-edit app checked_bodies) == 0 ]]
[[ $(field ordering-initial app admission) == "$(field ordering-private-edit app admission)" ]]
[[ $(field ordering-initial app object_key) != "$(field ordering-private-edit app object_key)" ]]
cold_equal ordering-private-edit 42

sed -i 's/fn max_of<T: Ord>/fn max_of<T>/' "$work/src/owner.vva"
refuse ordering-missing-bound 'owner\.vva:6:[0-9]+: E_TRAIT cannot call cmp: .*does not implement Ord' "$ordered_store"
refuse ordering-missing-bound-cold 'owner\.vva:6:[0-9]+: E_TRAIT cannot call cmp: .*does not implement Ord' "$work/ordering-missing-bound-store"
cp "$ordering/owner.vva" "$work/src/"
sed -i 's/(B, A) { (b, a) }/(B, A) { (a, b) }/' "$work/src/owner.vva"
pair_line=$(awk '/^fn pair/ { print NR }' "$work/src/owner.vva")
refuse ordering-swapped-slots "owner\\.vva:${pair_line}:[0-9]+: E_TYPE" "$ordered_store"
refuse ordering-swapped-slots-cold "owner\\.vva:${pair_line}:[0-9]+: E_TYPE" "$work/ordering-swapped-slots-store"
cp "$ordering/owner.vva" "$work/src/"
cat > "$work/src/app.vva" <<'VVA'
use crate::owner::Winner;
struct Unordered { value: u8 }
pub fn main(world: World) {
    let winner = Winner::choose(Unordered { value: 1u8 }, Unordered { value: 2u8 });
    drop(winner);
}
VVA
refuse ordering-non-ord 'owner\.vva:9:[0-9]+: E_TRAIT app::Unordered does not implement Ord' "$ordered_store"
refuse ordering-non-ord-cold 'owner\.vva:9:[0-9]+: E_TRAIT app::Unordered does not implement Ord' "$work/ordering-non-ord-store"
cat > "$work/src/app.vva" <<'VVA'
use crate::owner::Winner;
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Key { First, Second, Third, Fourth }
pub fn main(world: World) { drop(Winner::choose(Key::First, Key::Fourth)); }
VVA
refuse ordering-outside-domain 'owner\.vva:6:[0-9]+: E_PACKAGE package Ord actual has no finite proof domain' "$ordered_store"
refuse ordering-outside-domain-cold 'owner\.vva:6:[0-9]+: E_PACKAGE package Ord actual has no finite proof domain' "$work/ordering-outside-domain-store"
printf 'ok package rule; evidence %s\n' "$work"
