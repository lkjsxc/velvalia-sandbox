#!/usr/bin/env bash
# A private factory can remain callable from owner bodies while its template
# placeholder stays unavailable as an authenticated client function.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
mkdir -p target
work=$(mktemp -d "$PWD/target/seal-exports.XXXXXX")
trap 'status=$?; if ((status)) && [[ -e "$work/log" ]]; then tail -35 "$work/log" >&2; fi; rm -rf "$work"' EXIT
umask 077
mkdir "$work/src" "$work/store"
head -c 32 /dev/urandom > "$work/key"
cat > "$work/src/units.vva" <<'VVA'
const UNITS: &[&str] = &["state=state.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=state"];
const ENTRY: &str = "app::main";
VVA
cat > "$work/src/state.vva" <<'VVA'
pub sealed struct Count { value: i64 }
#[authority()] fn private_factory(x: i64) -> Count { Count::create(x) }
impl Count {
    #[authority()] fn create(x: i64) -> Count { Count { value: x } }
    #[authority()] fn private_read(&self) -> i64 { self.value }
    #[authority()] pub fn read(&self) -> i64 { self.private_read() }
}
mod detail {
    use super::Count;
    pub struct Factory;
    impl Factory {
        #[authority()] pub fn private_associated(x: i64) -> Count { super::private_factory(x) }
    }
    pub struct Named;
    impl Named {
        #[authority()] pub fn selected_factory() -> Count { super::private_factory(42i64) }
    }
    #[authority()] pub fn private_path(x: i64) -> Count { super::private_factory(x) }
    #[authority()] pub fn selected() -> Count { private_path(42i64) }
}
pub use self::detail::selected as open;
pub type FactoryAlias = detail::Named;
pub fn owner_probe() -> i64 { open().read() }
VVA
cat > "$work/src/app.vva" <<'VVA'
pub fn main(mut out: Stdout) { let n = crate::state::open().read(); assert_eq!(n, crate::state::FactoryAlias::selected_factory().read()); out.write(format!("{n}\n").as_bytes()); }
VVA
opts=(units.vva --source-dir "$work/src" --library-dir library --store "$work/store" --store-key "$work/key" --stats)
"$compiler" build-units "${opts[@]}" --grant out -o "$work/positive" > "$work/log" 2>&1 || { cat "$work/log" >&2; exit 1; }
[[ $("$work/positive") == 42 ]]
grep -Eq '^VELVALIA_UNIT_AUTHORITY unit=state function=state::detail::selected ' "$work/log"
if grep -E '^VELVALIA_UNIT_AUTHORITY unit=state .*private_(factory|read|path|associated)' "$work/log"; then exit 1; fi
# An owner exporting sealed state diagnoses its public templates when its
# own interface is admitted, before any consumer can request an instance.
cp "$work/src/state.vva" "$work/state-positive"
cat > "$work/src/units.vva" <<'VVA'
const UNITS: &[&str] = &["state=state.vva"];
const DEPENDS: &[&str] = &[];
const ENTRY: &str = "state::owner_probe";
VVA
for denied in private_factory private_read private_path private_associated; do
    cp "$work/state-positive" "$work/src/state.vva"
    case "$denied" in
        private_factory) body='pub fn test<T>(_: T) -> Count { private_factory(42i64) }' ;;
        private_read) body='pub fn test<T>(_: T, value: &Count) -> i64 { value.private_read() }' ;;
        private_path) body='pub fn test<T>(_: T) -> Count { detail::private_path(42i64) }' ;;
        private_associated) body='pub fn test<T>(_: T) -> Count { detail::Factory::private_associated(42i64) }' ;;
    esac
    printf '%s\n' "$body" >> "$work/src/state.vva"
    if "$compiler" check-units "${opts[@]}" > "$work/log" 2>&1; then echo "$denied template admitted" >&2; exit 1; fi
    grep -Eq "state.vva:[0-9]+:[0-9]+: E_SEAL generic function .*test selects .*$denied.*private to its defining unit" "$work/log" || { cat "$work/log" >&2; exit 1; }
done
echo 'ok private unit helpers, visible exports and owner-side template diagnostics'
