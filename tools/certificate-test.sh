#!/usr/bin/env bash
# Certificate controls over independently checked document source and unit interfaces.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
library=$PWD/library
mkdir -p target
umask 077
work=$(mktemp -d "$PWD/target/certificate-test.XXXXXX")
trap 'status=$?; if ((status)); then echo "certificate fixture: $work" >&2; else rm -rf "$work"; fi' EXIT
for variant in parent identical rename public widen guard; do
    mkdir "$work/$variant"
    cp examples/document_units/{app,components,whole,units}.vva "$work/$variant/"
done
# Rename a private function and its uses; no change in public unit interfaces.
sed -i 's/\brevise\b/revise_document/g' "$work/rename/app.vva"
sed -i '1i // Location-only movement.' "$work/rename/components.vva"
# Preserve the selected entry while changing its public concrete linkage.
sed -i 's/pub fn main(/pub fn renamed_main(/' "$work/public/app.vva"
sed -i 's/app::main/app::renamed_main/g' "$work/public/whole.vva" "$work/public/units.vva"
sed -i 's/authority(stdout_write)/authority(stderr_write, stdout_write)/' "$work/widen/app.vva" "$work/widen/whole.vva"
sed -i '/#\[requires(depth <= 8usize)\]/d' "$work/guard/components.vva"
mkdir "$work/store"
head -c 32 /dev/urandom > "$work/key"
for variant in identical rename public widen guard; do
    "$compiler" certificate whole.vva --against whole.vva --source-dir "$work/$variant" \
        --against-source-dir "$work/parent" --library-dir "$library" --against-library-dir "$library" \
        --units units.vva --against-units units.vva --store "$work/store" --store-key "$work/key" \
        --limit 100000 --format json >"$work/$variant.json"
    jq -e '.version == 1 and .all_other_instances_identical and .counts.omitted == 0
        and (.counts.parent_instances == (.counts.identical + .counts.modified + .counts.removed))
        and (.counts.candidate_instances == (.counts.identical + .counts.modified + .counts.added))' "$work/$variant.json" >/dev/null
done
for variant in identical rename; do
    jq -e '.counts.identical == 97 and (.counts.by_kind | all(.[]; . == 0))' "$work/$variant.json" >/dev/null
done
jq -e '.counts.identical == 97 and (.changes|length)==1 and .changes[0].kind=="unit-interface"
    and .changes[0].identity=="app" and .changes[0].bindings_removed==["app::main"]
    and .changes[0].bindings_added==["app::renamed_main"]' "$work/public.json" >/dev/null
jq -e 'any(.changes[]; .kind=="ceiling" and .identity=="ir:app::main" and .before=="declared:stdout_write" and .after=="declared:stderr_write,stdout_write")
    and ([.changes[] | select(.kind=="unit-interface") | .identity] == ["app"])
    and .counts.identical == 95 and .counts.by_kind == {"instance":2,"authority":1,"ceiling":2,"requires":0,"ensures":0,"signature":0,"unit-interface":1,"layout":0,"type-identity":0,"destructor":0}' "$work/widen.json" >/dev/null
jq -e 'any(.changes[]; .kind=="requires" and (.identity|contains("Component")) and (.before|startswith("clauses=1 ")) and (.after|startswith("clauses=0 ")))
    and ([.changes[] | select(.kind=="unit-interface") | .identity] == ["components"])
    and .counts.identical == 67
    and .counts.by_kind == {"instance":30,"authority":0,"ceiling":0,"requires":7,"ensures":0,"signature":23,"unit-interface":1,"layout":0,"type-identity":24,"destructor":0}
    and all(.changes[] | select(.kind=="requires"); (.before|startswith("clauses=1 ")) and (.after|startswith("clauses=0 ")))' "$work/guard.json" >/dev/null
# Reuse the authenticated interfaces on the second pass; the human form
# has the same leading partition and contains no opaque hashes.
"$compiler" certificate whole.vva --against whole.vva --source-dir "$work/widen" \
    --against-source-dir "$work/parent" --library-dir "$library" --against-library-dir "$library" \
    --units units.vva --against-units units.vva --store "$work/store" --store-key "$work/key" \
    --limit 100000 >"$work/widen-human.txt"
grep -q '^2 changed functions; 1 authority changes; 2 authority ceiling changes; ' <(head -n 1 "$work/widen-human.txt")
grep -q '^All other 95 checked instances are identical' <(sed -n '2p' "$work/widen-human.txt")
grep -q "^certificate v1 level=checked-ir " <(tail -n 1 "$work/widen-human.txt")
if grep -Eq '[0-9a-f]{64}' "$work/widen-human.txt"; then echo "human report leaked opaque digest" >&2; exit 1; fi
cat "$work/widen-human.txt"
"$compiler" certificate whole.vva --against whole.vva --source-dir "$work/public" \
    --against-source-dir "$work/parent" --library-dir "$library" --against-library-dir "$library" \
    --units units.vva --against-units units.vva --store "$work/store" --store-key "$work/key" \
    --limit 100000 >"$work/public-human.txt"
cat "$work/public-human.txt"
grep -F 'bindings-removed=["app::main"] bindings-added=["app::renamed_main"]' "$work/public-human.txt"

if grep -q 'before="present" after="present"' "$work/widen-human.txt"; then
    echo "human report retained redundant presence" >&2; exit 1
fi
# Retained but uninstantiated templates: these independently admitted units
# are deliberately paired with an unchanged whole-program input. A whole IR
# comparison cannot mask a missing unit review role.
for variant in role-parent role-identical role-rename role-public role-swap role-body; do
    mkdir "$work/$variant"
    cat > "$work/$variant/units.vva" <<'MANIFEST'
const UNITS: &[&str] = &["app=app.vva"];
const DEPENDS: &[&str] = &[];
const ENTRY: &str = "app::entry";
MANIFEST
    cat > "$work/$variant/whole.vva" <<'WHOLE'
pub fn main() {}
WHOLE
    cat > "$work/$variant/app.vva" <<'APP'
fn first() -> i64 { 11i64 }
fn second() -> i64 { 22i64 }
pub fn retained<T>(value: T) -> i64 {
    drop(value);
    first() * 100i64 + second()
}
pub fn named() -> i64 { 3i64 }
pub fn entry() {}
APP
done
# Rename and physically move a retained private helper before the other.
sed -i 's/\bsecond\b/helper_renamed/g' "$work/role-rename/app.vva"
sed -i '1{h;d};2{p;g;}' "$work/role-rename/app.vva"
sed -i 's/\bnamed\b/named_new/g' "$work/role-public/app.vva"
sed -i 's/first() [*] 100i64 + second()/second() * 100i64 + first()/' "$work/role-swap/app.vva"
sed -i 's/11i64/13i64/' "$work/role-body/app.vva"
for variant in role-identical role-rename role-public role-swap role-body; do
    "$compiler" certificate whole.vva --against whole.vva --source-dir "$work/$variant" \
        --against-source-dir "$work/role-parent" --library-dir "$library" --against-library-dir "$library" \
        --units units.vva --against-units units.vva --store "$work/store" --store-key "$work/key" \
        --limit 100000 --format json >"$work/$variant.json"
done
for variant in role-identical role-rename; do
    jq -e '(.counts.by_kind | all(.[]; . == 0)) and (.changes|length)==0' "$work/$variant.json" >/dev/null
done
jq -e '(.changes|length)==1 and .changes[0].kind=="unit-interface" and .changes[0].identity=="app"
    and .changes[0].bindings_removed==["app::named"] and .changes[0].bindings_added==["app::named_new"]' "$work/role-public.json" >/dev/null
for variant in role-swap role-body; do
    jq -e '(.changes|length)==1 and .changes[0].kind=="unit-interface" and .changes[0].identity=="app"' "$work/$variant.json" >/dev/null
done
"$compiler" certificate whole.vva --against whole.vva --source-dir "$work/role-public" \
    --against-source-dir "$work/role-parent" --library-dir "$library" --against-library-dir "$library" \
    --units units.vva --against-units units.vva --store "$work/store" --store-key "$work/key" \
    --limit 100000 >"$work/role-public-human.txt"
grep -F 'bindings-removed=["app::named"] bindings-added=["app::named_new"]' "$work/role-public-human.txt"

# Corrupt only review evidence, never the interface or input records. Ordinary
# unit admission must still reuse its exact proof; review must re-admit and
# recover exactly the same role-sensitive result.
shopt -s nullglob
proofs=("$work/store"/unit-review-roles-1-*)
test "${#proofs[@]}" -gt 0
for proof in "${proofs[@]}"; do printf 'invalid review proof' >"$proof"; done
"$compiler" check-units units.vva --source-dir "$work/role-parent" --library-dir "$library" \
    --store "$work/store" --store-key "$work/key" >"$work/exact-reuse.txt"
grep -F 'VELVALIA_UNITS checked=0 reused=1 emitted=0 total=1' "$work/exact-reuse.txt"
"$compiler" certificate whole.vva --against whole.vva --source-dir "$work/role-swap" \
    --against-source-dir "$work/role-parent" --library-dir "$library" --against-library-dir "$library" \
    --units units.vva --against-units units.vva --store "$work/store" --store-key "$work/key" \
    --limit 100000 --format json >"$work/role-recovered.json"
cmp "$work/role-swap.json" "$work/role-recovered.json"

# Raw IR inputs are rechecked, not trusted just because a dump exists.
for variant in parent widen; do
    "$compiler" ir whole.vva --source-dir "$work/$variant" --library-dir "$library" --no-store -o "$work/$variant.vvair"
    [[ $(grep -c "^fn " "$work/$variant.vvair") == 97 ]]
done
"$compiler" certificate "$work/widen.vvair" --against "$work/parent.vvair" --limit 0 --format json > "$work/bounded.json"
jq -e '.counts.by_kind.instance > 0 and .counts.omitted > 0 and (.changes|length)==0 and .all_other_instances_identical and .unit_interfaces=="not-selected"' "$work/bounded.json" >/dev/null
"$compiler" certificate "$work/widen.vvair" --against "$work/parent.vvair" > "$work/sample.txt"
cat "$work/sample.txt"
# An unused type with a repeated canonical label is independently admitted
# by the IR checker, but cannot be unambiguously paired in a certificate.
awk '!seen && /^fn / {print "type \"components::DocumentNode\" struct copy"; seen=1} {print}' "$work/parent.vvair" >"$work/duplicate.vvair"
"$compiler" check "$work/duplicate.vvair" >/dev/null
if "$compiler" certificate "$work/duplicate.vvair" --against "$work/parent.vvair" --format json >"$work/duplicate.out" 2>"$work/duplicate.err"; then
    echo "duplicate canonical type label admitted by certificate" >&2; exit 1
fi
test ! -s "$work/duplicate.out"
grep -q 'E_CERTIFICATE_IDENTITY duplicate canonical type label' "$work/duplicate.err"
# A malformed input cannot yield a successful-looking certificate.
printf 'velvalia-ir 1\ninvalid\n' >"$work/invalid.vvair"
if "$compiler" certificate "$work/invalid.vvair" --against "$work/parent.vvair" >"$work/invalid.out" 2>"$work/invalid.err"; then
    echo "invalid checked input admitted" >&2; exit 1
fi
test ! -s "$work/invalid.out"
printf 'ok certificate: rename, widened ceiling, removed guard, unit interfaces, raw IR, bounded output, rejection\n'

# Baseline-relative policy checks are independent of display truncation.
policy() {
    local variant=$1 status=0
    shift
    "$compiler" certificate main.vva --against main.vva --source-dir "$work/$variant" \
        --against-source-dir "$work/policy-parent" --library-dir "$library" \
        --against-library-dir "$library" --no-store "$@" \
        >"$work/$variant.policy.out" 2>"$work/$variant.policy.err" || status=$?
    return "$status"
}
mkdir "$work/policy-parent"
cat > "$work/policy-parent/main.vva" <<'SOURCE'
#[requires(n >= 0)]
#[ensures(result >= 0)]
fn guarded(n: i64) -> i64 { n }
fn write(world: &mut World) {
    world.stdout().write(b"ok");
}
fn main(mut world: World) {
    write(&mut world);
    assert_eq!(guarded(2), 2);
}
SOURCE
for variant in policy-widen policy-narrow policy-guard policy-ensures policy-add policy-rename policy-meaning policy-new policy-stronger; do
    mkdir "$work/$variant"
    cp "$work/policy-parent/main.vva" "$work/$variant/main.vva"
done
sed -i '/world.stdout().write/a\    world.stderr().write(b"new");' "$work/policy-widen/main.vva"
sed -i '/world.stdout().write/d' "$work/policy-narrow/main.vva"
sed -i 's/n >= 0/n >= -1/' "$work/policy-guard/main.vva"
sed -i '/#\[ensures/d' "$work/policy-ensures/main.vva"
sed -i '/#\[requires/a\#[requires(n <= 10)]' "$work/policy-add/main.vva"
sed -i 's/\bguarded\b/renamed/g' "$work/policy-rename/main.vva"
sed -i 's/guarded(2), 2/guarded(3), 3/' "$work/policy-meaning/main.vva"
sed -i '/fn main/i\fn newly_effectful(world: \&mut World) { world.stderr().write(b"new"); }' "$work/policy-new/main.vva"
sed -i 's/n >= 0/n >= 1/' "$work/policy-stronger/main.vva"
policy policy-widen
policy policy-meaning --policy
policy policy-add --policy
policy policy-narrow --policy
policy policy-rename --refactor
for variant in policy-widen policy-guard policy-ensures policy-stronger policy-new; do
    status=0
    policy "$variant" --policy --limit 0 --format json || status=$?
    [[ $status == 1 ]]
    jq -e '.counts.omitted > 0 and (.changes|length)==0' "$work/$variant.policy.out" >/dev/null
    grep -q '^E_CERTIFICATE_POLICY ' "$work/$variant.policy.err"
done
grep -q 'changed=authority new reachable host effects="stderr_write,world_stderr"' "$work/policy-widen.policy.err"
grep -q 'changed=requires baseline clause removed or changed' "$work/policy-guard.policy.err"
grep -q 'changed=ensures baseline clause removed or changed' "$work/policy-ensures.policy.err"
grep -q '"ir:newly_effectful" changed=authority' "$work/policy-new.policy.err"
status=0
policy policy-meaning --refactor --limit 0 || status=$?
[[ $status == 1 ]]
grep -q 'changed=instance checked meaning changed under --refactor' "$work/policy-meaning.policy.err"
printf 'ok certificate policy: effect gains, losses, new function, guard changes/additions, rename, refactor, hidden rows\n'

# Stable review correspondence is separate from exact admission identity.
# An unrelated nominal declaration shifts concrete type IDs, and an unrelated
# function shifts source function ordinals. Neither renames a retained generic
# instance or the closure it constructs.
for variant in stable-parent stable-candidate; do mkdir "$work/$variant"; done
cat > "$work/stable-parent/main.vva" <<'SOURCE'
#[derive(Clone, Copy)]
struct Payload { value: i64 }
fn identity<T>(value: T) -> T { value }
fn main() {
    let value = identity(Payload { value: 1 }).value;
    let apply = |number: i64| number + value;
    assert_eq!(apply(2), 3);
}
SOURCE
{ printf 'struct Unrelated { value: i64 }\nfn unrelated() {}\n'; cat "$work/stable-parent/main.vva"; } > "$work/stable-candidate/main.vva"
for variant in stable-parent stable-candidate; do
    "$compiler" ir main.vva --source-dir "$work/$variant" --library-dir "$library" --no-store -o "$work/$variant.vvair"
done
# Assert that this control really shifts at least one lowered generic label.
! cmp -s <(grep '^fn "identity<' "$work/stable-parent.vvair") <(grep '^fn "identity<' "$work/stable-candidate.vvair")
"$compiler" certificate "$work/stable-candidate.vvair" --against "$work/stable-parent.vvair" --limit 100000 --format json >"$work/stable.json"
jq -e '.correspondence=="checked-canonical-instance" and .exact_parent!=.exact_candidate
    and .counts.omitted==0 and .counts.modified==0 and .counts.removed==0 and .counts.added==1
    and [.changes[]|select(.kind=="instance")|.identity]==["ir:unrelated"]' "$work/stable.json" >/dev/null
# Two distinct resolved trait owners with the same receiver and member
# spelling must never be disambiguated by source arena order.
for variant in owner-parent owner-candidate; do mkdir "$work/$variant"; done
cat > "$work/owner-parent/main.vva" <<'SOURCE'
struct Payload { value: i64 }
trait First { fn read(&self) -> i64; }
trait Second { fn read(&self) -> i64; }
impl First for Payload { fn read(&self) -> i64 { self.value } }
impl Second for Payload { fn read(&self) -> i64 { self.value + 1 } }
fn main() {
    let value = Payload { value: 4 };
    assert_eq!(<Payload as First>::read(&value), 4);
    assert_eq!(<Payload as Second>::read(&value), 5);
}
SOURCE
{ printf 'struct Unrelated {}\nfn unrelated() {}\n'; cat "$work/owner-parent/main.vva"; } > "$work/owner-candidate/main.vva"
"$compiler" certificate main.vva --against main.vva --source-dir "$work/owner-candidate" \
    --against-source-dir "$work/owner-parent" --library-dir "$library" --against-library-dir "$library" \
    --no-store --limit 100000 --format json >"$work/owner-stable.json"
jq -e '.counts.modified==0 and .counts.removed==0 and .counts.added==1
    and [.changes[]|select(.kind=="instance")|.identity]==["ir:unrelated"]' "$work/owner-stable.json" >/dev/null
sed -i 's/self.value + 1/self.value + 2/; s/), 5/), 6/' "$work/owner-candidate/main.vva"
"$compiler" certificate main.vva --against main.vva --source-dir "$work/owner-candidate" \
    --against-source-dir "$work/owner-parent" --library-dir "$library" --against-library-dir "$library" \
    --no-store --limit 100000 --format json >"$work/owner-changed.json"
jq -e '[.changes[]|select(.kind=="instance")|.identity] as $ids
    | ($ids|any(startswith("ir:<Payload as Second>::read"))) and ($ids|all(startswith("ir:<Payload as First>::read")|not))' "$work/owner-changed.json" >/dev/null
# Exact checked inputs may contain arbitrary labels; a canonical collision
# must be refused rather than silently overwriting a reviewed instance.
cat > "$work/stable-collision.vvair" <<'IR'
velvalia-ir 1
type "()" unit
type "bool" bool
type "i32" int 32 signed
type "i64" int 64 signed
type "usize" int 64 unsigned
type "u8" int 8 unsigned
type "f64" f64
type "u64" int 64 unsigned
type "isize" int 64 signed
type "u16" int 16 unsigned
type "u32" int 32 unsigned
type "i8" int 8 signed
type "i16" int 16 signed
type "char" char
type "u128" int 128 unsigned
type "i128" int 128 signed
type "f32" f32
fn "main" 0 0
local "$" 0 let
@1:1 unit 0
@1:1 return 0
endfn
fn "g<A=t0;B=t0;>" 0 0
local "$" 0 let
@1:1 unit 0
@1:1 return 0
endfn
fn "g<B=t0;A=t0;>" 0 0
local "$" 0 let
@1:1 unit 0
@1:1 return 0
endfn
IR
"$compiler" check "$work/stable-collision.vvair" >/dev/null
if "$compiler" certificate "$work/stable-collision.vvair" --against "$work/stable-collision.vvair" >"$work/stable-collision.out" 2>"$work/stable-collision.err"; then
    echo "ambiguous canonical instance admitted by certificate" >&2; exit 1
fi
test ! -s "$work/stable-collision.out"
grep -q 'E_CERTIFICATE_IDENTITY ambiguous canonical function label' "$work/stable-collision.err"
printf 'ok certificate: stable concrete instances, exact admission identities, ambiguous correspondence refusal\n'

# Independent checked-IR refactor equivalence controls.
bash tools/certificate-refactor-test.sh "$compiler"
