#!/usr/bin/env bash
# Existing provenance controls plus the first checked package source family.
# Refusal rationales remain exercised; sealed Vault now has an admitted package.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
fixtures="$PWD/tests/fixtures/generic-owners"
work=${VELVALIA_GENERIC_OWNER_WORK:-$(mktemp -d "$PWD/target/generic-owners.XXXXXX")}
mkdir -p "$work/src" "$work/logs" "$work/store"
work=$(realpath "$work")
umask 077
head -c 32 /dev/urandom > "$work/key"
trap 'status=$?; if ((status)); then echo "generic owner probe evidence: $work" >&2; fi' EXIT
cp "$fixtures/source/units.vva" "$fixtures/source/whole.vva" "$work/src/"
common=(units.vva --source-dir "$work/src" --library-dir library --store-key "$work/key" --stats)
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
    "$compiler" build-units "${common[@]}" --store "$store" --grant out -o "$work/image" > "$work/logs/$phase.log" 2>&1 ||
        { cat "$work/logs/$phase.log" >&2; return 1; }
    [[ $("$work/image") == "$expected" ]]
    [[ $("$compiler" run whole.vva --source-dir "$work/src" --library-dir library --engine interpreter) == "$expected" ]]
    printf '%s ' "$phase"
    grep '^VELVALIA_UNITS ' "$work/logs/$phase.log"
}
cold_equal() {
    local phase=$1 expected=$2
    cp "$work/image" "$work/warm-image"
    build "$phase-cold" "$expected" "$work/$phase-cold-store"
    cmp "$work/warm-image" "$work/image"
    for key in object_key object object_code_bytes; do
        [[ $(field "$phase" app "$key") == "$(field "$phase-cold" app "$key")" ]]
    done
}
refuse_source() {
    local phase=$1 pattern=$2
    cp "$work/image" "$work/prior-image"
    if "$compiler" build-units "${common[@]}" --store "$work/store" --grant out -o "$work/image" > "$work/logs/$phase.log" 2>&1; then
        echo "expected source refusal: $phase" >&2; exit 1
    fi
    grep -Eq "$pattern" "$work/logs/$phase.log" || { cat "$work/logs/$phase.log" >&2; exit 1; }
    cmp "$work/prior-image" "$work/image"
    printf '%s ' "$phase"
    grep -m1 -E '(^|: )E_[A-Z]+' "$work/logs/$phase.log"
}

# Explicit authenticated call binding, also exercised independently as raw IR.
cp "$fixtures/source/adapter-owner.vva" "$work/src/owner.vva"
cp "$fixtures/source/adapter-app.vva" "$work/src/app.vva"
build adapter-initial 42
grep -Fqx 'VELVALIA_UNITS checked=2 reused=0 emitted=2 total=2' "$work/logs/adapter-initial.log"
build adapter-unchanged 42
grep -Fqx 'VELVALIA_UNITS checked=0 reused=2 emitted=0 total=2' "$work/logs/adapter-unchanged.log"

# A private nongeneric owner edit already has the desired independent admission.
sed -i 's/value: i64 }/half: i64 }/; s/Vault { value }/Vault { half: value \/ 2i64 }/; s/{ value.value }/{ value.half * 2i64 }/' "$work/src/owner.vva"
build owner-private-edit 42
grep -Fqx 'VELVALIA_UNITS checked=1 reused=1 emitted=1 total=2' "$work/logs/owner-private-edit.log"
[[ $(field owner-private-edit app checked_bodies) == 0 ]]
cold_equal owner-private-edit 42

# A real changed generic instruction belongs to the consumer's checked body.
# Preserve line count and API; semantic result remains 42.
sed -i 's/{ read(value) }/{ read(value) + 0i64 }/' "$work/src/owner.vva"
build template-private-edit 42
grep -Fqx 'VELVALIA_UNITS checked=2 reused=0 emitted=1 total=2' "$work/logs/template-private-edit.log"
[[ $(field template-private-edit app checked_bodies) -gt 0 ]]
[[ $(field owner-private-edit app admission) != "$(field template-private-edit app admission)" ]]
[[ $(field owner-private-edit owner object_key) == "$(field template-private-edit owner object_key)" ]]
cold_equal template-private-edit 42
sed -i 's/+ 0i64/+ 7i64/' "$work/src/owner.vva"
build template-behavior-edit 49
grep -Fqx 'VELVALIA_UNITS checked=2 reused=0 emitted=1 total=2' "$work/logs/template-behavior-edit.log"
[[ $(field template-private-edit owner object_key) == "$(field template-behavior-edit owner object_key)" ]]
cold_equal template-behavior-edit 49

# The private helper negative control stays at the owner declaration.
cp "$fixtures/source/adapter-owner.vva" "$work/src/owner.vva"
sed -i 's/^pub fn read(/fn read(/' "$work/src/owner.vva"
refuse_source private-helper 'owner.vva:[0-9]+:[0-9]+: E_SEAL generic function owner::adapt selects owner::read'

# A private helper behind a generic call chain must still refuse.
cat > "$work/src/owner.vva" <<'VVA'
pub sealed struct Vault { value: i64 }
impl Vault {
    pub fn make(value: i64) -> Self { Vault { value } }
    pub fn read(value: &Self) -> i64 { value.value }
}
pub fn make(value: i64) -> Vault { Vault::make(value) }
fn read(value: &Vault) -> i64 { Vault::read(value) }
pub fn bridge<T>(value: &Vault, _tag: T) -> i64 { read(value) }
pub fn adapt<T>(value: &Vault, tag: T) -> i64 { bridge(value, tag) }
VVA
refuse_source private-helper-chain 'E_SEAL.*private to its defining unit'

# A third unit instantiates the adapter and reexports the nominal owner.
cp "$fixtures/source/adapter-owner.vva" "$work/src/owner.vva"
cat > "$work/src/facade.vva" <<'VVA'
pub use crate::owner::{Vault, make, adapt};
pub fn read(value: &Vault) -> i64 { adapt(value, 9u8) }
VVA
cat > "$work/src/units.vva" <<'VVA'
const UNITS: &[&str] = &["owner=owner.vva", "facade=facade.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["facade=owner", "app=facade"];
const ENTRY: &str = "app::main";
VVA
cat > "$work/src/app.vva" <<'VVA'
pub fn answer() -> i64 { let value = crate::facade::make(42i64); crate::facade::read(&value) }
pub fn main(mut out: Stdout) { let value = answer(); out.write(format!("{value}\n").as_bytes()); }
VVA
cat > "$work/src/whole.vva" <<'VVA'
mod owner; mod facade; mod app;
fn main() -> i64 { app::answer() }
VVA
build third-unit 42 "$work/third-store"
sed -i 's/^pub fn read(/fn read(/' "$work/src/owner.vva"
refuse_source third-private-helper 'E_SEAL.*private to its defining unit'

# The checked package now admits the sealed family; retain its unsealed twin.
cp "$fixtures/source/units.vva" "$fixtures/source/whole.vva" "$work/src/"
cp "$fixtures/source/vault-owner.vva" "$work/src/owner.vva"
cp "$fixtures/source/vault-app.vva" "$work/src/app.vva"
build sealed-vault 42 "$work/sealed-vault-store"
sed -i '1s/^pub sealed struct /pub struct /' "$work/src/owner.vva"
build unsealed-vault 42 "$work/unsealed-store"

# A facade preserves the original family brand and checked operation templates.
cat > "$work/src/facade.vva" <<'VVA'
pub use crate::owner::{Vault, make, take};
VVA
cat > "$work/src/units.vva" <<'VVA'
const UNITS: &[&str] = &["owner=owner.vva", "facade=facade.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["facade=owner", "app=facade"];
const ENTRY: &str = "app::main";
VVA
sed 's/crate::owner::/crate::facade::/g' "$fixtures/source/vault-app.vva" > "$work/src/app.vva"
cat > "$work/src/whole.vva" <<'VVA'
mod owner; mod facade; mod app;
fn main() -> i64 { app::answer() }
VVA
build unsealed-generic-reexport 42 "$work/generic-reexport-store"
sed -i '1s/^pub struct /pub sealed struct /' "$work/src/owner.vva"
build sealed-generic-reexport 42 "$work/sealed-generic-reexport-store"
cp "$fixtures/source/units.vva" "$fixtures/source/whole.vva" "$work/src/"

# Actual Copy obligations cannot come from the owner's abstract placeholder.
cp "$fixtures/source/local-copy.vva" "$work/src/app.vva"
build copy-actual 42 "$work/copy-store"
sed -i '1d' "$work/src/app.vva"
refuse_source removed-copy 'E_MOVE'
if "$compiler" run whole.vva --source-dir "$work/src" --library-dir library --engine interpreter > "$work/logs/removed-copy-interpreter.log" 2>&1; then exit 1; fi
grep -q E_MOVE "$work/logs/removed-copy-interpreter.log"

# An owned, non-Copy actual type must execute its destructor after take.
# This successful source specialization is the strongest demand-unit challenge.
cp "$fixtures/source/local-drop.vva" "$work/src/app.vva"
mkdir -p "$work/drop-store"
"$compiler" build-units "${common[@]}" --store "$work/drop-store" --grant out -o "$work/drop-image" > "$work/logs/drop-build.log" 2>&1
if "$work/drop-image" > "$work/logs/drop-native.log" 2>&1; then exit 1; fi
if "$compiler" run whole.vva --source-dir "$work/src" --library-dir library --engine interpreter > "$work/logs/drop-interpreter.log" 2>&1; then exit 1; fi
grep -q 'R0018.*payload drop reached' "$work/logs/drop-native.log"
grep -q 'R0018.*payload drop reached' "$work/logs/drop-interpreter.log"
echo 'local-destructor both engines executed payload drop'

# Concrete owner-side demand staging needs the actual Item/drop interface.
# Both dependencies are genuine: the client calls make/take and owner force
# mentions the client's Item. The existing unit DAG rejects this arrangement.
cat >> "$work/src/owner.vva" <<'VVA'
pub fn force(value: crate::app::Item) -> Vault<crate::app::Item> { make(value) }
VVA
cat > "$work/src/units.vva" <<'VVA'
const UNITS: &[&str] = &["owner=owner.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=owner", "owner=app"];
const ENTRY: &str = "app::main";
VVA
refuse_source demand-cycle 'E_UNIT_SOURCE.*cycl'

# Decoded raw controls distinguish proper calls from owner-looking local names,
# missing function IDs, and a proposed rigid-to-concrete type substitution.
while read -r owner client expected value; do
    owner="$fixtures/$owner.vvair"
    input="$fixtures/$client.vvair"
    check_log="$work/logs/raw-$client-check.log"
    run_log="$work/logs/raw-$client-interpreter.log"
    if [[ $expected == pass ]]; then
        "$compiler" check "$input" --unit-provider "$owner" > "$check_log" 2>&1
        "$compiler" run "$input" --unit-provider "$owner" --engine interpreter > "$run_log" 2>&1
        [[ $(cat "$run_log") == "$value" ]]
    else
        if "$compiler" check "$input" --unit-provider "$owner" > "$check_log" 2>&1; then exit 1; fi
        if "$compiler" run "$input" --unit-provider "$owner" --engine interpreter --unchecked-ir > "$run_log" 2>&1; then exit 1; fi
        case "$expected" in
            seal)
                physical=$(awk -v site="$value" '$1 == site { print NR; exit }' "$input")
                [[ -n $physical ]]
                grep -Fq "$input:$physical:1: E_SEAL" "$check_log"
                grep -Fq "$input:$physical: M_SEAL" "$run_log"
                ;;
            target) grep -q E_IR "$check_log"; grep -q E_UNIT_LINK "$run_log" ;;
            import) grep -q 'E_UNIT imported type differs' "$check_log"; grep -q 'E_UNIT imported type differs' "$run_log" ;;
            *) exit 1 ;;
        esac
    fi
    echo "raw-$client $expected"
done < "$fixtures/cases.tsv"
# The pure unit API additionally tests a third-unit reexport and authenticated
# restoration, actual private export withholding, transitive self imports, and
# ordinary-typing twins with the four representation cases under one principal.
"$compiler" build src/generic_owners_main.vva --library-dir library --runtime-source library/runtime.vva -o "$work/kernel-controls" > "$work/logs/kernel-build.log" 2>&1
"$work/kernel-controls" > "$work/logs/kernel-native.log" 2>&1
cat "$work/logs/kernel-native.log"
echo "ok generic owner provenance and package source probes; evidence $work"
