#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
witness=${2:-}
mkdir -p target
work=$(mktemp -d "$PWD/target/no-std.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'no-std: %s\n' "$*" >&2; cat "$work/error" >&2; exit 1; }
cases=()
declare -A expected rust_code
specimen() {
    cases+=("$1")
    expected[$1]=$2
    rust_code[$1]=${3:-}
    cat > "$work/$1.vva"
}

specimen core 42 <<'VVA'
#![no_std]
use core::default::Default;
use ::core::option::Option as Shared;
#[derive(Default, Debug, Hash)]
struct Number { value: i32 }
mod child {
    pub fn value() -> Result<i32, i32> { Ok(Some(42i32).unwrap()) }
}
pub fn probe() -> i32 {
    let value: Shared<i32> = Some(child::value().unwrap());
    value.unwrap() + Number::default().value
}
VVA
specimen cfg_selected 42 <<'VVA'
#![cfg_attr(not(feature = "std"), cfg_attr(all(), no_std))]
pub fn probe() -> i32 { ::core::mem::size_of::<i32>() as i32 + 38i32 }
VVA
specimen core_alias 42 <<'VVA'
#![no_std]
extern crate core as thin;
use thin::time::Duration;
enum Option { Other }
pub fn probe() -> i32 {
    let _local = Option::Other;
    let size = thin::mem::size_of::<i32>();
    let seconds = Duration::from_secs(38u64).as_secs() as i32;
    Some(seconds + size as i32).unwrap()
}
VVA
specimen core_utf8_alias 42 <<'VVA'
#![no_std]
extern crate core as thin;
use thin::str::from_utf8 as decode;
use ::core::str::from_utf8 as decode_absolute;
pub fn probe() -> i32 {
    let bytes = [65u8, 0xc3u8, 0xa9u8];
    let bad = [0xc0u8, 0x80u8];
    if decode(&bytes[..]).unwrap() == "Aé" && decode_absolute(&bad[..]).is_err() {
        42i32
    } else {
        0i32
    }
}
VVA
specimen cfg_inactive 42 <<'VVA'
#![cfg_attr(feature = "std", no_std)]
pub fn probe() -> i32 { Vec::<i32>::new().len() as i32 + String::from("x").len() as i32 + 41i32 }
VVA
specimen cfg_by_mode 42 <<'VVA'
#![cfg_attr(debug_assertions, no_std)]
#[cfg(debug_assertions)]
extern crate alloc;
#[cfg(debug_assertions)]
use alloc::string::String;
pub fn probe() -> i32 { String::from("x").len() as i32 + 41i32 }
VVA
specimen alloc_aliases 42 <<'VVA'
#![no_std]
extern crate alloc as heap;
use heap::boxed::Box as Owned;
use heap::vec as sequence;
use sequence::Vec as Values;
mod child {
    pub fn value() -> i32 {
        let direct: ::heap::vec::Vec<i32> = heap::vec::Vec::new();
        direct.len() as i32 + 41i32
    }
}
pub fn probe() -> i32 {
    let mut values: Values<i32> = Values::new();
    values.push(child::value());
    let owned: Owned<i32> = Owned::new(values.len() as i32);
    *owned + values[0usize]
}
VVA
specimen alloc_declarations 42 <<'VVA'
#![no_std]
mod owner {
    pub extern crate alloc as heap;
    pub fn value() -> usize { self::heap::string::String::from("a").len() }
}
use owner::heap::string::*;
pub fn probe() -> i32 {
    extern crate alloc as local;
    let value: local::string::String = String::from("a");
    value.len() as i32 + owner::value() as i32 + 40i32
}
VVA
specimen alloc_collections 42 <<'VVA'
#![no_std]
extern crate alloc;
use alloc::borrow::ToOwned;
use alloc::collections::BTreeMap;
pub fn probe() -> i32 {
    let mut values: BTreeMap<i32, i32> = BTreeMap::new();
    values.insert(1i32, 42i32);
    let label = "entry".to_owned();
    *values.get(&1i32).unwrap() + label.len() as i32 - 5i32
}
VVA
specimen glob_alloc 42 <<'VVA'
#![no_std]
extern crate alloc;
use alloc::boxed::*;
use alloc::vec::*;
pub fn probe() -> i32 {
    let v: Vec<i32> = Vec::new();
    let n: Box<i32> = Box::new(v.len() as i32 + 42i32);
    *n
}
VVA
specimen no_std_std_alias 42 <<'VVA'
#![no_std]
extern crate std as host;
use host::io::ErrorKind;
pub fn probe() -> i32 {
    let kind = ::host::io::ErrorKind::NotFound;
    if kind == ErrorKind::NotFound { 42i32 } else { 0i32 }
}
VVA
specimen lexical_shadow 42 <<'VVA'
#![no_std]
extern crate alloc;
mod local { pub fn value() -> i32 { 41i32 } }
mod child {
    use crate::local as alloc;
    pub fn value() -> i32 {
        alloc::value() + ::alloc::string::String::from("a").len() as i32
    }
}
mod std { pub fn value() -> i32 { 0i32 } }
pub fn probe() -> i32 { child::value() + std::value() }
VVA
specimen hoisted_shadow 42 <<'VVA'
#![no_std]
extern crate alloc;
mod replacement { pub mod string { pub fn value() -> i32 { 42i32 } } }
mod child {
    use alloc::string::*;
    use crate::replacement as alloc;
    pub fn answer() -> i32 { value() }
}
pub fn probe() -> i32 { child::answer() }
VVA
specimen missing_std '3:5: E_NAME std is unavailable in this no_std crate' E0433 <<'VVA'
#![no_std]
pub fn probe() -> i32 {
    std::io::ErrorKind::NotFound;
    42i32
}
VVA
specimen absolute_std '3:5: E_NAME std is unavailable in this no_std crate' E0433 <<'VVA'
#![no_std]
pub fn probe() -> i32 {
    ::std::mem::drop(42i32);
    42i32
}
VVA
specimen explicit_ambient '4:5: E_CAPABILITY' boundary <<'VVA'
#![no_std]
extern crate std as host;
pub fn probe() -> i32 {
    host::env::args();
    42i32
}
VVA
specimen no_vec '3:13: E_NAME unresolved name Vec' E0433 <<'VVA'
#![no_std]
pub fn probe() -> i32 {
    let v = Vec::new();
    v.len() as i32
}
VVA
specimen no_box '3:13: E_NAME unresolved name Box' E0433 <<'VVA'
#![no_std]
pub fn probe() -> i32 {
    let v = Box::new(42i32);
    *v
}
VVA
specimen no_string '3:13: E_NAME unresolved name String' E0433 <<'VVA'
#![no_std]
pub fn probe() -> i32 {
    let v = String::from("a");
    v.len() as i32
}
VVA
specimen no_macro '3:13: E_NAME vec! is unavailable in the core prelude' 'cannot find macro' <<'VVA'
#![no_std]
pub fn probe() -> i32 {
    let v = vec![42i32];
    v[0usize]
}
VVA
specimen no_alloc '3:13: E_NAME unresolved name alloc' E0433 <<'VVA'
#![no_std]
pub fn probe() -> i32 {
    let v = alloc::vec::Vec::new();
    v.len() as i32
}
VVA
specimen renamed_alloc '4:13: E_NAME unresolved name alloc' E0433 <<'VVA'
#![no_std]
extern crate alloc as heap;
pub fn probe() -> i32 {
    let v = alloc::vec::Vec::new();
    v.len() as i32
}
VVA
specimen nested_alloc '4:13: E_NAME unresolved name' E0433 <<'VVA'
#![no_std]
mod child { extern crate alloc; }
pub fn probe() -> i32 {
    let v = ::alloc::vec::Vec::new();
    v.len() as i32
}
VVA
specimen alloc_is_not_std '3:1: E_IMPORT' E0432 <<'VVA'
#![no_std]
extern crate alloc;
use alloc::collections::HashMap;
pub fn probe() -> i32 { 42i32 }
VVA
specimen alloc_private_reexport '4:5: E_PRIVACY' E0365 <<'VVA'
#![no_std]
extern crate alloc;
use alloc::vec::Vec as Private;
pub use self::Private as Values;
pub fn probe() -> i32 { 42i32 }
VVA
specimen no_owned '2:25: E_TRAIT method trait is not in scope' E0599 <<'VVA'
#![no_std]
pub fn probe() -> i32 { "a".to_owned().len() as i32 }
VVA
specimen core_borrow_alias '3:1: E_IMPORT' E0432 <<'VVA'
#![no_std]
use core::borrow as borrowed;
use borrowed::ToOwned;
pub fn probe() -> i32 { 42i32 }
VVA
specimen core_borrow_glob '4:5: E_TRAIT method trait is not in scope' E0599 <<'VVA'
#![no_std]
use core::borrow::*;
pub fn probe() -> i32 {
    "a".to_owned().len() as i32
}
VVA
specimen renamed_std '4:5: E_NAME std is unavailable in this no_std crate' E0433 <<'VVA'
#![no_std]
extern crate std as hosted;
pub fn probe() -> i32 {
    std::mem::drop(42i32);
    42i32
}
VVA
specimen malformed '1:1: E_PARSE no_std requires a bare attribute' 'malformed' <<'VVA'
#![no_std(dummy)]
pub fn probe() -> i32 { 42i32 }
VVA
specimen outer '1:1: E_UNSUPPORTED no_std requires an authored inner crate attribute' boundary <<'VVA'
#[no_std]
pub fn probe() -> i32 { 42i32 }
VVA
specimen late '2:1: E_UNSUPPORTED no_std requires an authored inner crate attribute' 'inner attribute' <<'VVA'
pub fn probe() -> i32 { 42i32 }
#![no_std]
VVA

routes=0
rust_routes=0
printf 'extern crate specimen;\nfn main() { println!("{}", specimen::probe()); }\n' > "$work/driver.rs"
for mode in off on; do
    for case in "${cases[@]}"; do
        source="$work/$case.vva"
        value=${expected[$case]}
        for engine in native interpreter; do
            status=0
            "$compiler" run "$source" --entry probe --engine "$engine" --debug-assertions "$mode" --no-store \
                > "$work/output" 2> "$work/error" || status=$?
            if [[ $value == 42 ]]; then
                [[ $status == 0 && $(cat "$work/output") == "$value" && ! -s $work/error ]] ||
                    fail "$case/$mode/$engine expected $value, exit $status"
            else
                [[ $status == 1 && ! -s $work/output ]] && grep -Fq "$value" "$work/error" ||
                    fail "$case/$mode/$engine expected $value, exit $status"
            fi
            routes=$((routes + 1))
        done
        if [[ -z $witness || ${rust_code[$case]} == boundary ]]; then continue; fi
        cp "$source" "$work/specimen.rs"
        status=0
        "$witness" --edition=2021 -A warnings -C "debug-assertions=$mode" \
            --crate-type lib --crate-name specimen "$work/specimen.rs" -o "$work/libspecimen.rlib" \
            > "$work/output" 2> "$work/error" || status=$?
        if [[ $value == 42 ]]; then
            [[ $status == 0 ]] || fail "Rust $case/$mode, exit $status"
            "$witness" --edition=2021 "$work/driver.rs" --extern "specimen=$work/libspecimen.rlib" -o "$work/driver"
            [[ $("$work/driver") == "$value" ]] || fail "Rust $case/$mode expected $value"
        else
            [[ $status == 1 ]] && grep -Fq "${rust_code[$case]}" "$work/error" ||
                fail "Rust $case/$mode expected ${rust_code[$case]}, exit $status"
        fi
        rust_routes=$((rust_routes + 1))
    done
done
cat > "$work/authority.vva" <<'VVA'
#![no_std]
pub fn probe(mut out: Stdout) { out.write(b"granted\n"); }
VVA
for engine in native interpreter; do
    status=0
    "$compiler" run "$work/authority.vva" --entry probe --engine "$engine" --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] && grep -Fq 'missing --grant out' "$work/error" ||
        fail "authority/$engine accepted a missing grant"
    "$compiler" run "$work/authority.vva" --entry probe --engine "$engine" --no-store --grant out \
        > "$work/output" 2> "$work/error" || fail "authority/$engine explicit grant"
    [[ $(cat "$work/output") == granted && ! -s $work/error ]] || fail "authority/$engine output"
    routes=$((routes + 2))
done
printf 'ok no-std: %s engine routes, %s Rust library routes\n' "$routes" "$rust_routes"
