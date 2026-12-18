#!/usr/bin/env bash
# The local certificate alone cannot distinguish an untouched caller from an
# unrelated function. Check the observed answer as well as the partition.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
mkdir -p target
work=$(mktemp -d "$PWD/target/change-note.XXXXXX")
trap 'status=$?; if ((status)); then echo "change note fixture: $work" >&2; else rm -rf "$work"; fi' EXIT
note() {
    "$compiler" certificate "$work/new.vva" --against "$work/old.vva" --no-store "$@"
}
check_note() {
    note --format note-json --limit 10000 > "$work/note.json"
    jq -e '
        [.impact.affected, .impact.unknown, .impact.unaffected] as $classes |
        all($classes[]; .omitted==0 and .count==(.instances|length)) and
        ([$classes[].instances[]] | length) == .counts.candidate_instances and
        ([$classes[].instances[]] | unique | length) == .counts.candidate_instances and
        .counts.omitted==0' "$work/note.json" >/dev/null
}
cat >"$work/old.vva" <<'SOURCE'
fn accepts(byte: u8) -> bool { byte != 47u8 }
fn header() -> bool { accepts(47u8) }
pub fn probe() -> bool { header() }
fn unrelated() -> bool { true }
SOURCE
sed 's/47u8 }/48u8 }/' "$work/old.vva" > "$work/new.vva"
for engine in native interpreter; do
    [[ $("$compiler" run "$work/old.vva" --engine "$engine" --no-store) == false ]]
    [[ $("$compiler" run "$work/new.vva" --engine "$engine" --no-store) == true ]]
done
check_note
# Removing the pending.push(*caller) loop from impact::propagate must fail here.
jq -e '([.changes[] | select(.kind=="instance") | .identity] == ["ir:accepts"]) and
    (.impact.affected.instances|sort)==["ir:accepts","ir:header","ir:probe"] and
    .impact.unaffected.instances==["ir:unrelated"] and .impact.unknown.count==0' "$work/note.json" >/dev/null ||
    { echo 'missing reverse reachability from accepts to header and probe' >&2; exit 1; }
note --format note --limit 2 > "$work/short"
grep -q 'candidate=4 affected=3 unaffected=1 unknown=0 .*omitted-affected=2' "$work/short"
[[ $(wc -l < "$work/short") == 7 ]]
note --format note-json --limit 0 | jq -e '.impact.affected.omitted==3 and .impact.unaffected.omitted==1
    and .changes==[] and .impact.affected.instances==[]' >/dev/null

# The target arrives through a parameter. Both this invoker and its forwarding
# caller must be unknown when there is no direct dependency on the change.
cat >"$work/old.vva" <<'SOURCE'
fn consume(callback: &fn(i64) -> i64) -> i64 { callback(41i64) }
fn forward(callback: &fn(i64) -> i64) -> i64 { consume(callback) }
pub fn main() -> i64 {
    let action = |value| value + 1i64;
    forward(&action)
}
SOURCE
sed 's/+ 1i64/+ 2i64/' "$work/old.vva" > "$work/new.vva"
check_note
jq -e '(.impact.unknown.instances | contains(["ir:consume","ir:forward"])) and
    (.impact.affected.instances | index("ir:main") != null)' "$work/note.json" >/dev/null

cp tests/conformance/dyn_trait/zero_sized_payloads.vva "$work/old.vva"
sed 's/{ 19 }/{ 20 }/' "$work/old.vva" > "$work/new.vva"
check_note
jq -e '(.impact.affected.instances | contains(["ir:read","ir:probe"])) and
    all(.changes[]; .identity!="ir:read")' "$work/note.json" >/dev/null

# A field rename changes nominal representation without a new layout or body.
cat >"$work/old.vva" <<'SOURCE'
struct Item { value: i64 }
struct Holder { item: Item }
fn read(holder: &Holder) -> i64 { holder.item.value }
pub fn probe() -> i64 { let h = Holder { item: Item { value: 7 } }; h.item.value }
SOURCE
sed 's/value/amount/g' "$work/old.vva" > "$work/new.vva"
check_note
jq -e '.counts.by_kind["type-identity"]>0 and .counts.modified==0 and
    (.impact.affected.instances | contains(["ir:read","ir:probe"]))' "$work/note.json" >/dev/null

cat >"$work/old.vva" <<'SOURCE'
struct Guard { value: i64 }
impl Drop for Guard { fn drop(&mut self) { self.value = 0i64; } }
fn release() { let _guard = Guard { value: 42 }; }
pub fn main() { release(); }
SOURCE
sed 's/= 0i64/= 1i64/' "$work/old.vva" > "$work/new.vva"
check_note
jq -e '(.impact.affected.instances | contains(["ir:release","ir:main"])) and
    all(.changes[]; .identity!="ir:release")' "$work/note.json" >/dev/null

cat >"$work/old.vva" <<'SOURCE'
#[requires(n <= 8usize)]
fn size(n: usize) -> usize { n }
pub fn main() {}
SOURCE
sed -e 's/8usize/7usize/' -e 's/main() {}/main(mut out: Stdout) { out.write(b"ok"); }/' "$work/old.vva" > "$work/new.vva"
check_note
jq -e 'any(.changes[]; .kind=="requires" and .identity=="ir:size" and .before!=.after) and
    any(.changes[]; .kind=="authority" and .identity=="ir:main" and
    (.after|contains("stdout_write")) and (.after|contains("grants=0:Stdout")))' "$work/note.json" >/dev/null
# Changing the nominal local can select different cleanup even when both
# complete types and both destructor definitions are present on either side.
cat >"$work/old.vva" <<'SOURCE'
struct Left { value: i64 }
struct Right { value: i64 }
impl Drop for Left { fn drop(&mut self) { self.value = 1i64; } }
impl Drop for Right { fn drop(&mut self) { self.value = 2i64; } }
fn keep() { let _x = Left { value: 0 }; let _y = Right { value: 0 }; }
fn switch() { let _choice = Left { value: 0 }; }
pub fn main() { switch(); }
SOURCE
sed 's/_choice = Left/_choice = Right/' "$work/old.vva" > "$work/new.vva"
check_note
jq -e '.counts.modified==0 and .counts.by_kind.destructor==0 and
    (.impact.affected.instances|sort)==["ir:main","ir:switch"] and
    (.impact.unaffected.instances|index("ir:keep")!=null)' "$work/note.json" >/dev/null
echo 'ok change note expected=7 completed=7 results=7 complete'
