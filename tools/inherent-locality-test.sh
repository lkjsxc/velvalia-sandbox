#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 || $# == 2 ]] || { printf 'usage: %s COMPILER [RUSTC]\n' "$0" >&2; exit 2; }
compiler=$(realpath -- "$1")
rustc=${2:-}
[[ -z $rustc ]] || rustc=$(command -v "$rustc")
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/inherent-locality.XXXXXX")
cleanup() {
    local status=$?
    if ((status)) && [[ -s $work/error ]]; then cat "$work/error" >&2; fi
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { printf 'inherent locality: %s\n' "$*" >&2; exit 1; }

cat > "$work/local.vva" <<'VVA'
mod types {
    pub struct Item<T>(pub T);
    pub enum Choice { Value(i64) }
}
mod members {
    use crate::types::{Choice, Item};
    type Alias = Choice;
    type Forward<T = Fallback> = T;
    type Fallback = Forward<Alias>;
    impl<T> Item<T> {
        pub fn new(value: T) -> Self { Self(value) }
    }
    impl Forward {
        pub fn value(self) -> i64 { match self { Self::Value(value) => value } }
    }
}
fn probe() -> i64 {
    struct Local(i64);
    impl Local { fn value(self) -> i64 { self.0 } }
    Local(types::Item::new(types::Choice::Value(42)).0.value()).value()
}
VVA
cat > "$work/dep.vva" <<'VVA'
pub mod types { pub struct Foreign(pub i64); }
mod members {
    impl crate::types::Foreign { pub fn value(&self) -> i64 { self.0 } }
}
#[macro_export]
macro_rules! add_member { ($target:ty) => { impl $target { fn added() -> i64 { 42 } } }; }
VVA
cat > "$work/selected.vva" <<'VVA'
extern crate locality_dep;
use locality_dep::types::Foreign;
struct Local;
locality_dep::add_member!(Local);
trait Read { fn read(&self) -> i64; }
impl Read for Foreign { fn read(&self) -> i64 { self.value() } }
fn probe() -> i64 { Foreign(Local::added()).read() }
VVA
cat > "$work/foreign.vva" <<'VVA'
extern crate locality_dep;
type Alias = locality_dep::types::Foreign;
impl Alias { fn added(&self) -> i64 { 42 } }
fn probe() -> i64 { 0 }
VVA
cat > "$work/foreign_macro.vva" <<'VVA'
extern crate locality_dep;
locality_dep::add_member!(locality_dep::types::Foreign);
fn probe() -> i64 { 0 }
VVA
cat > "$work/vec.vva" <<'VVA'
type Buffer<T> = std::vec::Vec<T>;
type Forward<T> = T;
impl Forward<Buffer<u8>> {}
fn probe() -> i64 { 0 }
VVA
cat > "$work/primitive.vva" <<'VVA'
type Scalar = u32;
impl Scalar { fn added(self) -> u32 { self } }
fn probe() -> i64 { 0 }
VVA
cat > "$work/reference.vva" <<'VVA'
struct Local;
impl &Local {}
fn probe() -> i64 { 0 }
VVA
cat > "$work/constant.vva" <<'VVA'
impl String { const ADDED: i64 = 42; }
fn probe() -> i64 { 0 }
VVA
cat > "$work/generic.vva" <<'VVA'
impl<T> T {}
fn probe() -> i64 { 0 }
VVA
cp tests/fixtures/container_closure_controls/default_before.vva "$work/default_before.vva"
cp tests/fixtures/container_closure_controls/default_after.vva "$work/default_after.vva"

values=(local:42 selected:42 default_before:0)
refusals=(foreign:3:1:E0116 foreign_macro:2:1:E0116 vec:3:1:E0116
    primitive:2:1:E0390 reference:2:1:E0390 generic:1:1:E0118
    default_after:2:1:E0116 constant:1:1:E0116)
foreign="inherent implementations require the type's defining crate"
primitive="inherent implementations on primitive types belong to their intrinsic owner"
nonnominal="inherent implementation target must be a nominal type"
velvalia_values=0 velvalia_refusals=0 rust_values=0 rust_refusals=0
for mode in off on; do
    for limit in 0 64; do
        common=(--source-dir "$work" --library-dir "$library" --no-store --debug-assertions "$mode"
            --inline-limit "$limit" --macro-provider locality_dep:locality_dep=dep.vva)
        for engine in native interpreter; do
            for entry in "${values[@]}"; do
                IFS=: read -r name expected <<< "$entry"
                actual=$("$compiler" run "$name.vva" "${common[@]}" --engine "$engine" 2>"$work/error") \
                    || fail "$name/$mode/inline$limit/$engine refused"
                [[ $actual == "$expected" && ! -s $work/error ]] || fail "$name/$mode/inline$limit/$engine value"
                velvalia_values=$((velvalia_values + 1))
            done
            for entry in "${refusals[@]}"; do
                IFS=: read -r name line column code <<< "$entry"
                case $code in
                    E0116) message=$foreign ;;
                    E0390) message=$primitive ;;
                    E0118) message=$nonnominal ;;
                esac
                status=0
                "$compiler" run "$name.vva" "${common[@]}" --engine "$engine" >"$work/output" 2>"$work/error" || status=$?
                [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode/inline$limit/$engine executed"
                grep -Fxq "$work/$name.vva:$line:$column: E_TRAIT $message" "$work/error" \
                    || fail "$name/$mode/inline$limit/$engine did not refuse at the impl header"
                velvalia_refusals=$((velvalia_refusals + 1))
            done
        done
    done
    [[ -n $rustc ]] || continue
    for opt in 0 3; do
        flags=(--edition=2021 -Awarnings -C "debug-assertions=$mode" -C "opt-level=$opt")
        "$rustc" "${flags[@]}" --crate-name locality_dep --crate-type rlib "$work/dep.vva" -o "$work/liblocality_dep.rlib"
        flags+=(--crate-name locality --extern "locality_dep=$work/liblocality_dep.rlib")
        for entry in "${values[@]}"; do
            IFS=: read -r name expected <<< "$entry"
            cat "$work/$name.vva" > "$work/main.rs"
            printf 'fn main() { println!("{}", probe()); }\n' >> "$work/main.rs"
            "$rustc" "${flags[@]}" "$work/main.rs" -o "$work/rust" 2>"$work/error" || fail "Rust $name/$mode/opt$opt refused"
            [[ $("$work/rust") == "$expected" ]] || fail "Rust $name/$mode/opt$opt value"
            rust_values=$((rust_values + 1))
        done
        for entry in "${refusals[@]}"; do
            IFS=: read -r name line column code <<< "$entry"
            status=0
            "$rustc" "${flags[@]}" --error-format short --crate-type lib "$work/$name.vva" \
                -o "$work/refused.rlib" 2>"$work/error" || status=$?
            [[ $status == 1 ]] && grep -Fq "error[$code]" "$work/error" || fail "Rust $name/$mode/opt$opt verdict"
            rust_refusals=$((rust_refusals + 1))
        done
    done
done
printf 'ok inherent locality (%d velvalia values, %d header refusals, %d Rust values, %d Rust verdicts)\n' \
    "$velvalia_values" "$velvalia_refusals" "$rust_values" "$rust_refusals"
