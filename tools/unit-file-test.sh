#!/usr/bin/env bash
# Unit source presentation is selected before ordinary and imported generic lowering.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
mkdir -p target
work=$(mktemp -d "$PWD/target/unit-file-path.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'unit-file-path: %s\n' "$*" >&2; exit 1; }
mkdir -p "$work/source/definitions" "$work/store"
head -c 32 /dev/urandom > "$work/key"
cat > "$work/source/units.vva" <<'VVA'
const UNITS: &[&str] = &["base=definitions/base.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=base"];
const ENTRY: &str = "app::main";
VVA
cat > "$work/source/definitions/base.vva" <<'VVA'
pub mod nested;
const LOCATION: &str = file!();
pub fn own() -> &'static str { LOCATION }
pub fn generic<T: Copy>(value: T) -> &'static str { let _copy = value; file!() }
VVA
cat > "$work/source/definitions/nested.vva" <<'VVA'
pub fn generic<T: Copy>(value: T) -> &'static str { let _copy = value; file!() }
VVA
cat > "$work/source/app.vva" <<'VVA'
pub fn main(mut out: Stdout) {
    out.write(file!().as_bytes()); out.write(b"\n");
    out.write(crate::base::own().as_bytes()); out.write(b"\n");
    out.write(crate::base::generic(3i64).as_bytes()); out.write(b"\n");
    out.write(crate::base::nested::generic(5i64).as_bytes()); out.write(b"\n");
}
VVA
printf '%s\n' "$work/source/app.vva" "$work/source/definitions/base.vva" \
    "$work/source/definitions/base.vva" "$work/source/definitions/nested.vva" > "$work/expected"
for pass in cold warm; do
    "$compiler" build-units units.vva --source-dir "$work/source" --library-dir "$PWD/library" \
        --store "$work/store" --store-key "$work/key" --grant out -o "$work/image" \
        > "$work/build-$pass.out" 2> "$work/build-$pass.err" || { cat "$work/build-$pass.err" >&2; fail "unit build $pass"; }
    "$work/image" > "$work/actual"
    if ! cmp -s "$work/expected" "$work/actual"; then
        printf 'unit-file-path %s expected:\n' "$pass" >&2
        cat "$work/expected" >&2
        printf 'unit-file-path %s actual:\n' "$pass" >&2
        cat "$work/actual" >&2
        fail "file! escaped its selected physical source mapping"
    fi
done
# A provider with only exported types and generic functions has no concrete
# function source in its link header. Relocating its source still changes
# file!() in the consumer's instantiated body, even across a facade reexport.
mkdir "$work/source/mapped" "$work/source/mapped/store" "$work/source/mapped/fresh"
cat > "$work/source/mapped/units.vva" <<'VVA'
const UNITS: &[&str] = &["owner=first.vva", "facade=facade.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["facade=owner", "app=facade"];
const ENTRY: &str = "app::main";
VVA
cat > "$work/source/mapped/first.vva" <<'VVA'
pub sealed struct Word { value: i64 }
pub fn selected<T>(_: T) -> &'static str { file!() }
VVA
cp "$work/source/mapped/first.vva" "$work/source/mapped/second.vva"
echo 'pub use crate::owner::selected;' > "$work/source/mapped/facade.vva"
echo 'pub fn main(mut out: Stdout) { out.write(crate::facade::selected(1i64).as_bytes()); }' > "$work/source/mapped/app.vva"
mapped_build() {
    local phase=$1 store=$2 path=$3 manifest=${4:-units.vva}
    "$compiler" build-units "$manifest" --source-dir "$work/source/mapped" --library-dir "$PWD/library" \
        --store "$work/source/mapped/$store" --store-key "$work/key" --grant out -o "$work/$phase" \
        > "$work/$phase.out" 2> "$work/$phase.err" || { cat "$work/$phase.err" >&2; fail "$phase"; }
    [[ $("$work/$phase") == "$work/source/mapped/$path" ]] || fail "$phase used the wrong provider file"
}
mapped_build original store first.vva
sed -i 's/owner=first.vva/owner=second.vva/' "$work/source/mapped/units.vva"
mapped_build moved store second.vva
mapped_build moved-cold fresh second.vva
cmp "$work/moved" "$work/moved-cold" || fail 'relocated template differs from cold image'
# The synthetic root in the native source table displays the manifest path.
cp "$work/source/mapped/units.vva" "$work/source/mapped/renamed.vva"
mkdir "$work/source/mapped/manifest-cold"
mapped_build renamed store second.vva renamed.vva
mapped_build renamed-cold manifest-cold second.vva renamed.vva
cmp "$work/renamed" "$work/renamed-cold" || fail 'native source table retained the old manifest path'
# Unit manifests deliberately remain unconditional literal data in both settings.
{ printf '#[cfg(debug_assertions)]\n'; cat "$work/source/units.vva"; } > "$work/source/conditional.vva"
for setting in on off; do
    if "$compiler" check-units conditional.vva --source-dir "$work/source" --debug-assertions "$setting" \
        --store "$work/store" --store-key "$work/key" > "$work/manifest.out" 2> "$work/manifest.err"; then
        fail "conditional unit manifest accepted with $setting"
    fi
    grep -q "E_UNIT_SOURCE.*unconditional literal" "$work/manifest.err" || { cat "$work/manifest.err" >&2; fail "manifest schema refusal"; }
done
printf 'ok unit file!: caller, constant/nongeneric definition, imported generic root and external-module paths; cold/warm builds; unconditional manifest refusal\n'
