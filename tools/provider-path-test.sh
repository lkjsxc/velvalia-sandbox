#!/usr/bin/env bash
# Ordinary selected-provider paths: bounded native controls, full matrix in witness/.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
compiler=$(realpath "${1:-target/velvalia}")
witness=${2:-}
parent=${VELVALIA_PROVIDER_PATH_OUTPUT:-$root/target}
mkdir -p "$parent"
work=$(mktemp -d "$parent/provider-paths.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for file in "$work"/*.error; do [[ ! -s $file ]] || tail -n 12 "$file" >&2; done
    fi
    if [[ -n ${VELVALIA_PROVIDER_PATH_OUTPUT:-} ]]; then printf 'provider_path_results=%s\n' "$work"
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'provider-paths: %s\n' "$*" >&2; exit 1; }
cat > "$work/leaf.vva" <<'VVA'
pub fn value() -> i32 { 42 }
pub fn twin() -> i32 { 40 }
#[macro_export] macro_rules! twin { () => { 2i32 }; }
pub struct Number { pub value: i32 }
#[macro_export] macro_rules! Number { () => { 2i32 }; }
pub enum Choice { Item(i32), Empty }
pub mod api {
    pub fn value() -> i32 { super::value() }
    pub const TWO: i32 = 2;
}
mod hidden { pub fn answer() -> i32 { 42 } }
pub use hidden::answer as exported_answer;
pub(crate) fn restricted() -> i32 { 9 }
pub mod mem {
    pub fn size_of<T>() -> usize { 42 }
    pub fn replace(value: i32) -> i32 { value + 2 }
}
VVA
sed 's/pub fn value() -> i32 { 42 }/pub fn value() -> i32 { 7 }/' "$work/leaf.vva" > "$work/other.vva"
cat > "$work/facade.vva" <<'VVA'
pub use dep::*;
pub mod exposed { pub use dep::api::*; }
pub fn via_crate() -> i32 { crate::value() }
pub fn via_dependency() -> i32 { dep::value() }
VVA
specimen() {
    local name=$1 expected=$2 class=${3:-value} profile=${4:-normal} rust_expected=${5:-42}
    cat > "$work/$name.vva"
    printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$expected" "$class" "$profile" "$rust_expected" >> "$work/cases.tsv"
}
specimen direct 42 <<'VVA'
fn probe() -> i32 { atoms::value() }
VVA
specimen imported 42 <<'VVA'
use atoms::value; fn probe() -> i32 { value() }
VVA
specimen absolute 42 <<'VVA'
fn probe() -> i32 { ::atoms::value() }
VVA
specimen root_glob 42 <<'VVA'
use front::*; fn probe() -> i32 { value() }
VVA
specimen absolute_glob 42 <<'VVA'
use ::atoms::*; fn probe() -> i32 { value() }
VVA
specimen glob_chain 42 <<'VVA'
mod first { pub use front::*; }
mod second { pub use crate::first::*; }
fn probe() -> i32 { second::value() }
VVA
specimen submodule_alias 42 <<'VVA'
use front::{api as renamed}; fn probe() -> i32 { renamed::value() }
VVA
specimen provider_submodule_export 42 <<'VVA'
fn probe() -> i32 { front::exposed::value() }
VVA
specimen provider_crate 42 <<'VVA'
fn probe() -> i32 { front::via_crate() }
VVA
specimen provider_dependency 42 <<'VVA'
fn probe() -> i32 { front::via_dependency() }
VVA
specimen declared_crate 42 <<'VVA'
extern crate leaf as atoms;
use crate::atoms::value; fn probe() -> i32 { value() }
VVA
specimen declared_self 42 <<'VVA'
extern crate leaf as atoms;
use self::atoms::value; fn probe() -> i32 { value() }
VVA
specimen declared_super 42 <<'VVA'
extern crate leaf as atoms;
mod child { pub fn answer() -> i32 { super::atoms::value() } }
fn probe() -> i32 { child::answer() }
VVA
specimen declared_glob 42 <<'VVA'
extern crate leaf as atoms;
use crate::atoms::*; fn probe() -> i32 { value() }
VVA
specimen nested_external 42 <<'VVA'
mod child { pub fn answer() -> i32 { atoms::value() } }
fn probe() -> i32 { child::answer() }
VVA
specimen public_twins 42 <<'VVA'
use atoms::twin; fn probe() -> i32 { twin() + twin!() }
VVA
specimen type_twins 42 <<'VVA'
use atoms::Number; fn probe() -> i32 { let n = Number { value: 40 }; n.value + Number!() }
VVA
specimen enum_variants 42 <<'VVA'
use atoms::Choice::*;
fn probe() -> i32 { match Item(42) { Item(n) => n, Empty => 0 } }
VVA
specimen private_reexport 42 <<'VVA'
fn probe() -> i32 { front::exported_answer() }
VVA
specimen strong_module_shadow 49 <<'VVA'
mod atoms { pub fn value() -> i32 { 7 } }
fn probe() -> i32 { atoms::value() + ::atoms::value() }
VVA
specimen strong_type_shadow 7 <<'VVA'
struct atoms;
impl atoms { fn value() -> i32 { 7 } }
fn probe() -> i32 { atoms::value() }
VVA
specimen generic_shadow 42 <<'VVA'
fn same<atoms>(value: atoms) -> atoms { value }
fn probe() -> i32 { same(42) }
VVA
specimen block_shadow 7 <<'VVA'
mod local { pub fn value() -> i32 { 7 } }
fn probe() -> i32 { use crate::local as atoms; atoms::value() }
VVA
specimen value_namespace 42 <<'VVA'
fn atoms() -> i32 { 42 }
fn probe() -> i32 { atoms() }
VVA
specimen rooted_weak_shadow 7 <<'VVA'
mod local { pub mod atoms { pub fn value() -> i32 { 7 } } }
use local::*;
fn probe() -> i32 { crate::atoms::value() }
VVA
specimen explicit_over_glob 42 <<'VVA'
mod local { pub fn value() -> i32 { 7 } }
use local::*; use atoms::value;
fn probe() -> i32 { value() }
VVA
specimen alternate_edge 7 value alternate <<'VVA'
fn probe() -> i32 { front::via_dependency() }
VVA
specimen selected_core '1:44: E_MACRO_PROVIDER ordinary macro provider alias collides with an intrinsic or prelude name' boundary core <<'VVA'
fn probe() -> usize { core::mem::size_of::<u8>() }
VVA
specimen missing_member '1:21: E_NAME unresolved name atoms::missing' refuse <<'VVA'
fn probe() -> i32 { atoms::missing() }
VVA
specimen missing_import '1:1: E_IMPORT unresolved or cyclic import atoms::missing' refuse <<'VVA'
use atoms::missing; fn probe() -> i32 { 42 }
VVA
specimen unselected_root '1:21: E_NAME unresolved name absent::value' refuse <<'VVA'
fn probe() -> i32 { absent::value() }
VVA
specimen undeclared_rooted '1:21: E_NAME unresolved name crate::atoms::value' refuse <<'VVA'
fn probe() -> i32 { crate::atoms::value() }
VVA
specimen undeclared_rooted_glob '1:1: E_IMPORT unresolved or cyclic import crate::atoms' refuse <<'VVA'
use crate::atoms::*; fn probe() -> i32 { 42 }
VVA
specimen private_module '1:21: E_PRIVACY $macro_provider0::hidden is private' refuse <<'VVA'
fn probe() -> i32 { atoms::hidden::answer() }
VVA
specimen private_item '1:21: E_PRIVACY $macro_provider0::restricted is private' refuse <<'VVA'
fn probe() -> i32 { atoms::restricted() }
VVA
specimen malformed_qualifier '1:21: E_NAME unresolved name atoms::super::value' refuse <<'VVA'
fn probe() -> i32 { atoms::super::value() }
VVA
specimen weak_alias '3:21: E_MACRO_PROVIDER relative external alias with a glob or generated binding is not implemented; use an explicit crate or absolute path' boundary normal 7 <<'VVA'
mod local { pub mod atoms { pub fn value() -> i32 { 7 } } }
use local::*;
fn probe() -> i32 { atoms::value() }
VVA
specimen root_alias '1:1: E_MACRO_PROVIDER importing a selected provider root as an ordinary module is not implemented' boundary <<'VVA'
use atoms as renamed; fn probe() -> i32 { renamed::value() }
VVA
specimen missing_edge '1:5: E_IMPORT unresolved or cyclic import dep' refuse missing <<'VVA'
fn probe() -> i32 { 42 }
VVA
specimen duplicate_twin '2:1: E_NAME macro import also duplicates an ordinary binding' refuse <<'VVA'
fn twin() -> i32 { 40 }
use atoms::twin; fn probe() -> i32 { twin() + twin!() }
VVA

specimen hoisted_explicit 7 <<'VVA'
mod local { pub mod atoms { pub fn value() -> i32 { 7 } } }
use atoms::value;
use local::atoms;
fn probe() -> i32 { value() }
VVA
specimen hoisted_explicit_reversed 7 <<'VVA'
mod local { pub mod atoms { pub fn value() -> i32 { 7 } } }
use local::atoms;
use atoms::value;
fn probe() -> i32 { value() }
VVA
specimen hoisted_glob 7 <<'VVA'
mod local { pub mod atoms { pub fn value() -> i32 { 7 } } }
use atoms::*;
use local::atoms;
fn probe() -> i32 { value() }
VVA
specimen hoisted_glob_reversed 7 <<'VVA'
mod local { pub mod atoms { pub fn value() -> i32 { 7 } } }
use local::atoms;
use atoms::*;
fn probe() -> i32 { value() }
VVA
specimen stale_external_glob '4:21: E_NAME unresolved name value' refuse <<'VVA'
mod local { pub mod atoms { pub fn local() -> i32 { 7 } } }
use atoms::*;
use local::atoms;
fn probe() -> i32 { value() }
VVA
specimen stale_external_glob_reversed '4:21: E_NAME unresolved name value' refuse <<'VVA'
mod local { pub mod atoms { pub fn local() -> i32 { 7 } } }
use local::atoms;
use atoms::*;
fn probe() -> i32 { value() }
VVA

specimen block_hoisted_explicit 7 <<'VVA'
mod local { pub mod atoms { pub fn value() -> i32 { 7 } } }
fn probe() -> i32 { use atoms::value; use crate::local::atoms; value() }
VVA
specimen block_hoisted_glob 7 <<'VVA'
mod local { pub mod atoms { pub fn value() -> i32 { 7 } } }
fn probe() -> i32 { use atoms::*; use crate::local::atoms; value() }
VVA
specimen block_stale_glob '5:5: E_NAME unresolved name value' refuse <<'VVA'
mod local { pub mod atoms { pub fn local() -> i32 { 7 } } }
fn probe() -> i32 {
    use atoms::*;
    use crate::local::atoms;
    value()
}
VVA
specimen absolute_hoisted 42 <<'VVA'
mod local { pub mod atoms { pub fn value() -> i32 { 7 } } }
use ::atoms::value; use local::atoms;
fn probe() -> i32 { value() }
VVA
specimen value_alias 42 <<'VVA'
use atoms::value as atoms;
fn probe() -> i32 { atoms() + atoms::value() - 42 }
VVA
specimen macro_value_alias 42 <<'VVA'
use atoms::twin as atoms;
fn probe() -> i32 { atoms::value() + atoms!() - 2 }
VVA
specimen submodule_group_self 42 <<'VVA'
use atoms::{api::{self as renamed}}; fn probe() -> i32 { renamed::value() }
VVA
specimen root_group_alias '1:1: E_MACRO_PROVIDER importing a selected provider root as an ordinary module is not implemented' boundary <<'VVA'
use atoms::{self as renamed}; fn probe() -> i32 { renamed::value() }
VVA
specimen self_alias_boundary '1:1: E_MACRO_PROVIDER external alias depends on an unresolved ordinary import' boundary <<'VVA'
use atoms::api as atoms; fn probe() -> i32 { atoms::value() }
VVA

engines=(native)
[[ -z $witness ]] || engines+=(interpreter)
routes=0; values=0; refusals=0; boundaries=0
for mode in off on; do
    while IFS=$'\t' read -r name expected class profile rust_expected; do
        alias=atoms; edge=leaf
        [[ $profile != core ]] || alias=core
        [[ $profile != alternate ]] || edge=other
        providers=(--macro-provider "leaf:$alias=leaf.vva" --macro-provider facade:front=facade.vva --macro-provider other:other=other.vva)
        [[ $profile == missing ]] || providers+=(--macro-provider-dependency "facade:dep=$edge")
        args=(--source-dir "$work" --library-dir "$root/library" --entry probe --no-store --debug-assertions "$mode" "${providers[@]}")
        if [[ $class == value ]]; then
            "$compiler" ir "$name.vva" "${args[@]}" -o "$work/$name.vvair" > "$work/compiler.output" 2> "$work/compiler.error" || fail "$name $mode IR"
            "$compiler" check "$work/$name.vvair" --no-store > "$work/compiler.output" 2> "$work/compiler.error" || fail "$name $mode IR check"
            for engine in "${engines[@]}"; do
                for form in source ir; do
                    status=0
                    if [[ $form == source ]]; then
                        "$compiler" run "$name.vva" "${args[@]}" --engine "$engine" > "$work/compiler.output" 2> "$work/compiler.error" || status=$?
                    else
                        "$compiler" run "$work/$name.vvair" --no-store --engine "$engine" > "$work/compiler.output" 2> "$work/compiler.error" || status=$?
                    fi
                    [[ $status == 0 && $(<"$work/compiler.output") == "$expected" && ! -s $work/compiler.error ]] || fail "$name $mode/$engine/$form value"
                    routes=$((routes + 1))
                done
            done
        else
            for engine in "${engines[@]}"; do
                status=0
                "$compiler" run "$name.vva" "${args[@]}" --engine "$engine" > "$work/compiler.output" 2> "$work/compiler.error" || status=$?
                [[ $status == 1 && ! -s $work/compiler.output ]] || fail "$name $mode/$engine refusal status"
                grep -Fq ":$expected" "$work/compiler.error" || fail "$name $mode/$engine exact refusal"
                cp "$work/compiler.error" "$work/$name-$mode-$engine.refusal"
                routes=$((routes + 1))
            done
            status=0
            "$compiler" ir "$name.vva" "${args[@]}" -o "$work/refused.vvair" > "$work/compiler.output" 2> "$work/compiler.error" || status=$?
            [[ $status == 1 && ! -e $work/refused.vvair && ! -s $work/compiler.output ]] || fail "$name refused IR publication"
            grep -Fq ":$expected" "$work/compiler.error" || fail "$name refused IR reason"
        fi
        if [[ -n $witness ]]; then
            for level in 0 3; do
                rustdir="$work/rust-$mode-$level"
                mkdir -p "$rustdir"
                for provider in leaf other; do
                    [[ ! -f $rustdir/lib$provider.rlib ]] || continue
                    "$witness" --edition=2021 -Awarnings --crate-name "$provider" --crate-type rlib -C "debug-assertions=$mode" -C "opt-level=$level" "$work/$provider.vva" -o "$rustdir/lib$provider.rlib" > "$work/rust.output" 2> "$work/rust.error" || fail "Rust $provider"
                done
                externs=()
                [[ $profile == missing ]] || externs=(--extern "dep=$rustdir/lib$edge.rlib")
                status=0
                if [[ $profile == missing || ! -f $rustdir/libfacade-$edge.rlib ]]; then
                    "$witness" --edition=2021 -Awarnings --crate-name facade --crate-type rlib -C "debug-assertions=$mode" -C "opt-level=$level" "$work/facade.vva" "${externs[@]}" -L "dependency=$rustdir" -o "$rustdir/libfacade-$edge.rlib" > "$work/rust.output" 2> "$work/rust.error" || status=$?
                fi
                if [[ $profile == missing ]]; then
                    [[ $status != 0 ]] || fail 'Rust missing dependency accepted'
                    refusals=$((refusals + 1)); continue
                fi
                [[ $status == 0 ]] || fail 'Rust facade'
                cat "$work/$name.vva" > "$work/consumer.rs"
                printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/consumer.rs"
                status=0
                "$witness" --edition=2021 -Awarnings -C "debug-assertions=$mode" -C "opt-level=$level" "$work/consumer.rs" --extern "$alias=$rustdir/libleaf.rlib" --extern "leaf=$rustdir/libleaf.rlib" --extern "front=$rustdir/libfacade-$edge.rlib" --extern "other=$rustdir/libother.rlib" -L "dependency=$rustdir" -o "$work/rust-case" > "$work/rust.output" 2> "$work/rust.error" || status=$?
                if [[ $class == value || $class == boundary ]]; then
                    [[ $status == 0 ]] || fail "Rust $name value"
                    "$work/rust-case" > "$work/rust.output" 2> "$work/rust.error" || fail "Rust $name execution"
                    if [[ $class == value ]]; then
                        [[ $(<"$work/rust.output") == "$expected" ]] || fail "Rust $name value mismatch"
                        values=$((values + 1))
                    else
                        [[ $(<"$work/rust.output") == "$rust_expected" ]] || fail "Rust $name boundary value"
                        boundaries=$((boundaries + 1))
                    fi
                else
                    [[ $status != 0 ]] || fail "Rust $name unexpectedly accepted"
                    refusals=$((refusals + 1))
                fi
            done
        fi
    done < "$work/cases.tsv"
done
# The diagnostic-only replay must not infer an external selection from mounted
# scope names. A refused local alias remains poison even with a selected provider.
mkdir "$work/partial"
cat > "$work/partial/leaf.vva" <<'VVA'
pub fn value() -> i32 { 42 }
VVA
cat > "$work/partial/poison.vva" <<'VVA'
use missing::Type as atoms;
fn independent() -> i32 { 7 }
fn dependent() -> i32 { atoms::value() }
fn refusal() { unsafe {} }
VVA
cat > "$work/partial/replay.vva" <<'VVA'
use atoms::value;
fn independent() -> i32 { 7 }
fn dependent() -> i32 { value() }
fn refusal() { unsafe {} }
VVA
"$compiler" build tests/fixtures/provider_paths_verify.vva --library-dir "$root/library" --no-store -o "$work/verify" > "$work/verifier.output" 2> "$work/verifier.error" || fail 'partial verifier build'
for mode in off on; do
    for name in poison replay; do
        args=(--source-dir "$work/partial" --library-dir "$root/library" --macro-provider leaf:atoms=leaf.vva --no-store --debug-assertions "$mode")
        status=0
        "$compiler" check "$name.vva" "${args[@]}" --stats > "$work/compiler.output" 2> "$work/$name-$mode.catalog" || status=$?
        [[ $status == 1 && ! -s $work/compiler.output ]] || fail 'partial check status'
        "$work/verify" "$work/partial" "$name" < "$work/$name-$mode.catalog" > "$work/verifier.output" 2> "$work/verifier.error" || fail "$name $mode partial catalog"
        for command in ir build; do
            status=0
            "$compiler" "$command" "$name.vva" "${args[@]}" --entry independent -o "$work/refused-product" > "$work/compiler.output" 2> "$work/compiler.error" || status=$?
            [[ $status == 1 && ! -s $work/compiler.output && ! -e $work/refused-product ]] || fail "$name $command publication"
            ! grep -q '^VELVALIA_ITEMS ' "$work/compiler.error" || fail 'partial facts entered publication'
        done
        for engine in "${engines[@]}"; do
            status=0
            "$compiler" run "$name.vva" "${args[@]}" --entry independent --engine "$engine" > "$work/compiler.output" 2> "$work/compiler.error" || status=$?
            [[ $status == 1 && ! -s $work/compiler.output ]] || fail "$name $engine execution"
            ! grep -q '^VELVALIA_ITEMS ' "$work/compiler.error" || fail 'partial facts entered execution'
        done
    done
done
sed '0,/"status":"blocked"/s/"status":"blocked"/"status":"checked"/' "$work/poison-off.catalog" > "$work/promoted.catalog"
if "$work/verify" "$work/partial" poison < "$work/promoted.catalog" > "$work/mutant.output" 2> "$work/mutant.error"; then fail 'promoted row accepted by verifier'; fi
if "$work/verify" "$work/partial" replay < "$work/poison-off.catalog" > "$work/mutant.output" 2> "$work/mutant.error"; then fail 'swapped catalog accepted by verifier'; fi
printf 'ok provider partial replay: four exact catalogs, refused execution/publication, two verifier mutants\n'

printf 'ok provider paths: %s cases / %s source-IR engine routes; Rust %s values, %s refusals, %s explicit boundary values\n' "$(wc -l < "$work/cases.tsv")" "$routes" "$values" "$refusals" "$boundaries"
