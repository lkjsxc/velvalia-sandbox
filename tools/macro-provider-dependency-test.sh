#!/usr/bin/env bash
# Explicit owner aliases preserve definition identity and caller helper lookup.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
compiler=
witness=
if [[ ${1:-} == --rust-only ]]; then witness=$(command -v "$2")
else
    compiler=$(realpath "${1:-target/velvalia}")
    if [[ -n ${2:-} ]]; then witness=$(command -v "$2"); fi
fi
parent=${VELVALIA_MACRO_DEPENDENCY_OUTPUT:-$root/target}
mkdir -p "$parent"
work=$(mktemp -d "$parent/macro-dependencies.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for file in compiler.error rust.error; do [[ ! -s $work/$file ]] || tail -n 30 "$work/$file" >&2; done
    fi
    if [[ -n ${VELVALIA_MACRO_DEPENDENCY_OUTPUT:-} ]]; then printf 'macro_dependency_results=%s\n' "$work"
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'macro-dependencies: %s\n' "$*" >&2; exit 1; }
cat > "$work/leaf.vva" <<'VVA'
pub fn value() -> i32 { 42 }
pub struct SmallCharSet { pub bits: u64 }
pub mod interface { pub struct ExpandedName { pub namespace: i32, pub local: i32 } }
#[macro_export] macro_rules! number { () => { 42i32 }; }
#[macro_export] macro_rules! by_crate { () => { $crate::value() }; }
#[macro_export] macro_rules! caller_path { () => { ::dep::number!() }; }
#[macro_export] macro_rules! ns { ($name:tt) => { 40i32 }; }
#[macro_export] macro_rules! local_name { ($name:tt) => { 2i32 }; }
#[macro_export] macro_rules! expanded_name {
    ($space:tt $local:tt) => { $crate::interface::ExpandedName { namespace: ns!($space), local: local_name!($local) } };
}
#[macro_export] macro_rules! small_char_set {
    ($($e:expr)+) => { $crate::SmallCharSet { bits: $( (1u64 << ($e as usize)) )|+ } };
}
#[macro_export] macro_rules! twin { () => { 42i32 }; }
pub fn twin() -> i32 { 7 }
VVA
cat > "$work/other.vva" <<'VVA'
#[macro_export] macro_rules! number { () => { 7i32 }; }
VVA
cat > "$work/facade.vva" <<'VVA'
pub use dep::{number, by_crate, caller_path, ns, local_name, expanded_name, small_char_set};
pub mod interface { pub struct ExpandedName { pub wrong_shape: u8 } }
pub fn value() -> i32 { dep::number!() }
#[macro_export] macro_rules! authored { () => { $crate::value() }; }
VVA
cat > "$work/wrapper.vva" <<'VVA'
pub use layer::{number, by_crate, ns, local_name, expanded_name, small_char_set};
VVA
specimen() {
    local name=$1 expected=$2 class=$3 profile=${4:-normal}
    cat > "$work/$name.vva"
    printf '%s\t%s\t%s\t%s\n' "$name" "$expected" "$class" "$profile" >> "$work/cases.tsv"
}
provider() { cat > "$work/$1-provider.vva"; }
specimen qualified 42 value <<'VVA'
fn probe() -> i32 { front::number!() }
VVA
specimen named 42 value <<'VVA'
use front::number; fn probe() -> i32 { number!() }
VVA
specimen transitive 42 value <<'VVA'
use api::by_crate; fn probe() -> i32 { by_crate!() }
VVA
specimen small_chars 42 value <<'VVA'
use api::small_char_set; fn probe() -> i32 { small_char_set!(5 3 1).bits as i32 }
VVA
specimen expanded 42 value <<'VVA'
use api::{expanded_name, ns, local_name};
fn probe() -> i32 { let name = expanded_name!(html "tag"); name.namespace + name.local }
VVA
specimen helper_override 13 value <<'VVA'
use api::expanded_name;
macro_rules! ns { ($name:tt) => { 10i32 }; }
macro_rules! local_name { ($name:tt) => { 3i32 }; }
fn probe() -> i32 { let name = expanded_name!(html "tag"); name.namespace + name.local }
VVA
specimen missing_helper E_UNSUPPORTED_MACRO refuse <<'VVA'
use api::expanded_name;
fn probe() -> i32 { let name = expanded_name!(html "tag"); name.namespace + name.local }
VVA
specimen caller_external 7 value <<'VVA'
fn probe() -> i32 { front::caller_path!() }
VVA
specimen authored_dependency 42 value <<'VVA'
fn probe() -> i32 { front::authored!() }
VVA
specimen missing_edge E_UNSUPPORTED_MACRO refuse missing <<'VVA'
fn probe() -> i32 { front::number!() }
VVA
specimen unselected_target E_USAGE refuse unselected <<'VVA'
fn probe() -> i32 { front::number!() }
VVA
specimen consumer_wrong_crate E_MACRO_PROVIDER refuse <<'VVA'
#[macro_use] extern crate wrong as front;
fn probe() -> i32 { 42 }
VVA
specimen wrong_alias E_UNSUPPORTED_MACRO refuse wrong_alias <<'VVA'
fn probe() -> i32 { front::number!() }
VVA
specimen plain_extern 42 value <<'VVA'
extern crate facade as front;
use front::number; fn probe() -> i32 { number!() }
VVA
specimen rooted_extern 42 value <<'VVA'
extern crate facade as front;
use crate::front::number; fn probe() -> i32 { number!() }
VVA
specimen self_extern 42 value <<'VVA'
#[macro_use] extern crate facade as front;
use self::front::number; fn probe() -> i32 { number!() }
VVA
specimen reexport_macro_use E_PRIVACY refuse <<'VVA'
#[macro_use] extern crate facade as front;
pub use number as answer; fn probe() -> i32 { answer!() }
VVA
specimen private_macro_use_import 42 value <<'VVA'
#[macro_use] extern crate facade as front;
use number as answer; fn probe() -> i32 { answer!() }
VVA
specimen provider_extern 42 value provider <<'VVA'
fn probe() -> i32 { front::number!() }
VVA
provider provider_extern <<'VVA'
extern crate leaf as dep;
pub use dep::{number, by_crate, ns, local_name, expanded_name, small_char_set};
VVA
specimen provider_alias_extern 42 value provider <<'VVA'
fn probe() -> i32 { front::number!() }
VVA
provider provider_alias_extern <<'VVA'
extern crate dep;
pub use crate::dep::{number, by_crate, ns, local_name, expanded_name, small_char_set};
VVA
specimen provider_macro_use 42 value provider <<'VVA'
fn probe() -> i32 { front::number!() }
VVA
provider provider_macro_use <<'VVA'
#[macro_use] extern crate leaf as dep;
use number as local_number;
pub use dep::{number, by_crate, ns, local_name, expanded_name, small_char_set};
pub fn local() -> i32 { local_number!() }
VVA
specimen macro_use_reexport_chain 42 value <<'VVA'
#[macro_use] extern crate wrapper as api;
fn probe() -> i32 { number!() }
VVA
specimen missing_macro_use E_UNSUPPORTED_MACRO refuse provider <<'VVA'
fn probe() -> i32 { 42 }
VVA
provider missing_macro_use <<'VVA'
extern crate dep;
pub fn local() -> i32 { number!() }
VVA
specimen wrong_crate E_MACRO_PROVIDER refuse provider <<'VVA'
fn probe() -> i32 { 42 }
VVA
provider wrong_crate <<'VVA'
#[macro_use] extern crate wrong as dep;
VVA
specimen submodule_macro_use E_MACRO_PROVIDER refuse provider <<'VVA'
fn probe() -> i32 { 42 }
VVA
provider submodule_macro_use <<'VVA'
mod child { #[macro_use] extern crate dep; }
VVA
specimen duplicate_extern E_MACRO_PROVIDER refuse provider <<'VVA'
fn probe() -> i32 { 42 }
VVA
provider duplicate_extern <<'VVA'
extern crate dep;
extern crate dep;
VVA
specimen caller_alias_isolation E_UNSUPPORTED_MACRO refuse provider <<'VVA'
fn probe() -> i32 { 42 }
VVA
provider caller_alias_isolation <<'VVA'
pub fn local() -> i32 { ::atoms::number!() }
VVA
specimen outer_module 42 value <<'VVA'
mod front {}
mod child { pub fn value() -> i32 { front::number!() } }
fn probe() -> i32 { child::value() }
VVA
specimen inner_module E_UNSUPPORTED_MACRO refuse <<'VVA'
mod child { mod front {} pub fn value() -> i32 { front::number!() } }
fn probe() -> i32 { child::value() }
VVA
specimen outer_ordinary 42 value <<'VVA'
mod front {}
mod child { pub fn value() -> i32 { front::value() } }
fn probe() -> i32 { child::value() }
VVA
specimen rooted_twin 42 value <<'VVA'
extern crate leaf as atoms;
use crate::atoms::twin as drop;
fn probe() -> i32 { drop!() + drop() - 7 }
VVA
specimen self_twin 42 value <<'VVA'
#[macro_use] extern crate leaf as atoms;
use self::atoms::twin as drop;
fn probe() -> i32 { drop!() + drop() - 7 }
VVA
specimen local_twin 42 value provider <<'VVA'
fn probe() -> i32 { front::answer!() }
VVA
provider local_twin <<'VVA'
pub use dep::{number, by_crate, ns, local_name, expanded_name, small_char_set};
#[macro_export] macro_rules! twin { () => { 2i32 }; }
pub mod local {
    pub use crate::twin;
    pub fn twin() -> i32 { 40 }
}
use crate::local::twin as both;
pub fn value() -> i32 { both() + both!() }
#[macro_export] macro_rules! answer { () => { $crate::value() }; }
VVA
specimen probe_block_item_boundary E_PARSE boundary <<'VVA'
#[macro_use] extern crate leaf as atoms;
macro_rules! pick { ($b:block impossible) => { 0i32 }; ($($tokens:tt)*) => { 42i32 }; }
fn probe() -> i32 { pick!({ mod nested { extern crate leaf as atoms; } }) + number!() - 42 }
VVA
specimen core_isolation 1 value core <<'VVA'
fn probe() -> usize { core::one!() }
VVA
provider core_isolation <<'VVA'
pub use dep::{number, by_crate, ns, local_name, expanded_name, small_char_set};
pub fn value() -> usize { core::mem::size_of::<u8>() }
#[macro_export] macro_rules! one { () => { $crate::value() }; }
VVA
specimen qualified_cfg E_UNSUPPORTED_MACRO refuse core <<'VVA'
fn probe() -> bool { core::cfg!(debug_assertions) }
VVA
specimen qualified_assert E_UNSUPPORTED_MACRO refuse core <<'VVA'
fn probe() -> i32 { core::assert!(true); 42 }
VVA

specimen provider_local_alias 7 value provider <<'VVA'
fn probe() -> i32 { front::number!() }
VVA
provider provider_local_alias <<'VVA'
#[macro_export] macro_rules! local_number { () => { 7i32 }; }
pub mod dep { pub use crate::local_number as number; }
pub use dep::number;
pub use ::dep::{by_crate, ns, local_name, expanded_name, small_char_set};
VVA
specimen provider_absolute_alias 42 value provider <<'VVA'
fn probe() -> i32 { front::number!() }
VVA
provider provider_absolute_alias <<'VVA'
#[macro_export] macro_rules! local_number { () => { 7i32 }; }
pub mod dep { pub use crate::local_number as number; }
pub use ::dep::{number, by_crate, ns, local_name, expanded_name, small_char_set};
VVA
specimen provider_rooted_alias 7 value provider <<'VVA'
fn probe() -> i32 { front::number!() }
VVA
provider provider_rooted_alias <<'VVA'
#[macro_export] macro_rules! local_number { () => { 7i32 }; }
pub mod dep { pub use crate::local_number as number; }
pub use crate::dep::number;
pub use ::dep::{by_crate, ns, local_name, expanded_name, small_char_set};
VVA
specimen weak_glob_alias E_MACRO_PROVIDER refuse provider <<'VVA'
fn probe() -> i32 { front::number!() }
VVA
provider weak_glob_alias <<'VVA'
#[macro_export] macro_rules! local_number { () => { 7i32 }; }
mod container { pub mod dep { pub use crate::local_number as number; } }
use container::*;
pub use dep::number;
pub use ::dep::{by_crate, ns, local_name, expanded_name, small_char_set};
VVA
specimen weak_glob_rooted 7 value provider <<'VVA'
fn probe() -> i32 { front::number!() }
VVA
provider weak_glob_rooted <<'VVA'
#[macro_export] macro_rules! local_number { () => { 7i32 }; }
mod container { pub mod dep { pub use crate::local_number as number; } }
use container::*;
pub use crate::dep::number;
pub use ::dep::{by_crate, ns, local_name, expanded_name, small_char_set};
VVA
specimen generated_alias E_MACRO_PROVIDER refuse provider <<'VVA'
fn probe() -> i32 { front::number!() }
VVA
provider generated_alias <<'VVA'
#[macro_export] macro_rules! local_number { () => { 7i32 }; }
macro_rules! make { () => { mod dep { pub use crate::local_number as number; } }; }
make!();
pub use dep::number;
pub use ::dep::{by_crate, ns, local_name, expanded_name, small_char_set};
VVA
specimen generated_context E_MACRO_PROVIDER boundary7 provider <<'VVA'
fn probe() -> i32 { front::answer!() }
VVA
provider generated_context <<'VVA'
#[macro_export] macro_rules! local_number { () => { 7i32 }; }
macro_rules! make {
    () => { mod dep { pub use crate::local_number as number; } pub fn value() -> i32 { dep::number!() } };
}
make!();
pub use ::dep::{number, by_crate, ns, local_name, expanded_name, small_char_set};
#[macro_export] macro_rules! answer { () => { $crate::value() }; }
VVA
specimen generated_context_rooted 7 value provider <<'VVA'
fn probe() -> i32 { front::answer!() }
VVA
provider generated_context_rooted <<'VVA'
#[macro_export] macro_rules! local_number { () => { 7i32 }; }
macro_rules! make {
    () => { mod dep { pub use crate::local_number as number; } pub fn value() -> i32 { crate::dep::number!() } };
}
make!();
pub use ::dep::{number, by_crate, ns, local_name, expanded_name, small_char_set};
#[macro_export] macro_rules! answer { () => { $crate::value() }; }
VVA
specimen private_dependency_path E_PRIVACY refuse provider <<'VVA'
fn probe() -> i32 { front::private_dependency!() }
VVA
provider private_dependency_path <<'VVA'
extern crate leaf as dep;
pub use dep::{number, by_crate, ns, local_name, expanded_name, small_char_set};
#[macro_export] macro_rules! private_dependency { () => { $crate::dep::number!() }; }
VVA

routes=0; values=0; refusals=0; boundaries=0
for mode in off on; do
    for inline in 0 64; do
        level=0; [[ $inline == 0 ]] || level=3
        if [[ -n $witness ]]; then
            for provider_name in leaf other; do
                "$witness" --edition=2021 -Awarnings --crate-name "$provider_name" --crate-type rlib \
                    -C "debug-assertions=$mode" -C "opt-level=$level" "$work/$provider_name.vva" \
                    -o "$work/lib$provider_name.rlib" > "$work/rust.output" 2> "$work/rust.error" || fail "Rust $provider_name"
            done
        fi
        while IFS=$'\t' read -r name expected class profile; do
            facade=facade.vva
            [[ ! -f $work/$name-provider.vva ]] || facade=$name-provider.vva
            facade_alias=front
            [[ $profile != core ]] || facade_alias=core
            picked=(--macro-provider "leaf:atoms=leaf.vva" --macro-provider "facade:$facade_alias=$facade"
                --macro-provider "wrapper:api=wrapper.vva" --macro-provider "other:dep=other.vva"
                --macro-provider-dependency wrapper:layer=facade)
            rust_dependencies=()
            case $profile in
                missing) ;;
                unselected)
                    picked+=(--macro-provider-dependency facade:dep=unselected)
                    rust_dependencies+=(--extern "dep=$work/absent.rlib") ;;
                wrong_alias)
                    picked+=(--macro-provider-dependency facade:wrong=leaf)
                    rust_dependencies+=(--extern "wrong=$work/libleaf.rlib") ;;
                *)
                    picked+=(--macro-provider-dependency facade:dep=leaf)
                    rust_dependencies+=(--extern "dep=$work/libleaf.rlib")
                    # Explicit identity-spelled extern declarations use this Rust external key.
                    if grep -Eq 'extern crate leaf( |;)' "$work/$facade"; then
                        rust_dependencies+=(--extern "leaf=$work/libleaf.rlib")
                    fi ;;
            esac
            if [[ -n $compiler ]]; then
                for engine in native interpreter; do
                    status=0
                    "$compiler" run "$name.vva" --source-dir "$work" --library-dir "$root/library" \
                        "${picked[@]}" --entry probe --no-store --debug-assertions "$mode" \
                        --inline-limit "$inline" --engine "$engine" > "$work/compiler.output" 2> "$work/compiler.error" || status=$?
                    if [[ $class == value ]]; then
                        [[ $status == 0 && $(<"$work/compiler.output") == "$expected" ]] || fail "$name $mode/$inline/$engine value"
                    else
                        [[ $status == 1 ]] && grep -Fq "$expected" "$work/compiler.error" || fail "$name $mode/$inline/$engine refusal"
                    fi
                    routes=$((routes+1))
                done
            fi
            if [[ -n $witness ]]; then
                status=0
                "$witness" --edition=2021 -Awarnings --crate-name facade --crate-type rlib \
                    -C "debug-assertions=$mode" -C "opt-level=$level" "${rust_dependencies[@]}" \
                    "$work/$facade" -o "$work/libfacade.rlib" > "$work/rust.output" 2> "$work/rust.error" || status=$?
                if [[ $status == 0 ]]; then
                    "$witness" --edition=2021 -Awarnings --crate-name wrapper --crate-type rlib \
                        -C "debug-assertions=$mode" -C "opt-level=$level" -L "dependency=$work" \
                        --extern "layer=$work/libfacade.rlib" "$work/wrapper.vva" -o "$work/libwrapper.rlib" \
                        > "$work/rust.output" 2> "$work/rust.error" || status=$?
                fi
                if [[ $status == 0 ]]; then
                    cp "$work/$name.vva" "$work/consumer.rs"
                    printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/consumer.rs"
                    "$witness" --edition=2021 -Awarnings --crate-name consumer \
                        -C "debug-assertions=$mode" -C "opt-level=$level" -L "dependency=$work" \
                        --extern "atoms=$work/libleaf.rlib" --extern "leaf=$work/libleaf.rlib" \
                        --extern "$facade_alias=$work/libfacade.rlib" --extern "facade=$work/libfacade.rlib" \
                        --extern "api=$work/libwrapper.rlib" --extern "wrapper=$work/libwrapper.rlib" \
                        --extern "dep=$work/libother.rlib" "$work/consumer.rs" -o "$work/rust" \
                        > "$work/rust.output" 2> "$work/rust.error" || status=$?
                fi
                if [[ $class == refuse ]]; then
                    [[ $status == 1 ]] && grep -Eq '^error(\[|:)' "$work/rust.error" || fail "Rust $name refusal"
                    refusals=$((refusals+1))
                else
                    [[ $status == 0 ]] || fail "Rust $name compile"
                    wanted=$expected; [[ $class != boundary ]] || wanted=42
                    [[ $class != boundary7 ]] || wanted=7
                    [[ $("$work/rust") == "$wanted" ]] || fail "Rust $name value"
                    if [[ $class == boundary || $class == boundary7 ]]; then boundaries=$((boundaries+1)); else values=$((values+1)); fi
                fi
            fi
        done < "$work/cases.tsv"
    done
done
printf 'ok macro provider dependencies: %s cases / %s native-interpreter routes; Rust %s shared values, %s shared refusals, %s Rust-valid implementation boundaries\n' \
    "$(wc -l < "$work/cases.tsv")" "$routes" "$values" "$refusals" "$boundaries"

if [[ -n $compiler ]]; then
    # Invalid selection graphs refuse before missing source bytes are requested.
    for edge in 'missing:dep=leaf' 'facade:dep=missing' 'facade:std=leaf' 'facade:dep=std' 'facade:crate=leaf'; do
        if "$compiler" check absent.vva --source-dir "$work" \
            --macro-provider leaf:atoms=absent-leaf.vva --macro-provider facade:front=absent-facade.vva \
            --macro-provider-dependency "$edge" > "$work/compiler.output" 2> "$work/compiler.error"; then fail "invalid edge $edge"; fi
        grep -Fq E_USAGE "$work/compiler.error" || fail "invalid edge diagnostic $edge"
        if grep -Fq E_MODULE_MISSING "$work/compiler.error"; then fail "invalid edge read source $edge"; fi
    done
    if "$compiler" check absent.vva --source-dir "$work" \
        --macro-provider leaf:atoms=absent-leaf.vva --macro-provider facade:front=absent-facade.vva \
        --macro-provider-dependency facade:dep=leaf --macro-provider-dependency facade:dep=leaf \
        > "$work/compiler.output" 2> "$work/compiler.error"; then fail 'duplicate edge'; fi
    grep -Fq 'duplicate macro provider dependency alias' "$work/compiler.error" || fail 'duplicate edge diagnostic'
    printf 'ok macro provider dependency input validation: six invalid graphs refused before source reads\n'
fi

if [[ -n $compiler ]]; then
    for edges in self cycle; do
        picked=(--macro-provider-dependency facade:dep=leaf)
        if [[ $edges == self ]]; then picked=(--macro-provider-dependency facade:dep=facade)
        else picked+=(--macro-provider-dependency leaf:reverse=facade); fi
        if "$compiler" check absent.vva --source-dir "$work" \
            --macro-provider leaf:atoms=absent-leaf.vva --macro-provider facade:front=absent-facade.vva \
            "${picked[@]}" > "$work/compiler.output" 2> "$work/compiler.error"; then fail "$edges graph"; fi
        grep -Fq 'macro provider dependency graph must be acyclic' "$work/compiler.error" || fail "$edges diagnostic"
        if grep -Fq E_MODULE_MISSING "$work/compiler.error"; then fail "$edges graph read source"; fi
    done
    printf 'ok macro provider dependency graph: self edge and cycle refused before source reads\n'

    # Only the selected edge changes: all source bytes, roots, aliases and store stay fixed.
    mkdir "$work/cache"
    printf 'pub use dep::number;\n' > "$work/cache/facade.vva"
    printf 'fn probe() -> i32 { front::number!() }\n' > "$work/cache/main.vva"
    key=$(sh tools/store-key.sh)
    for engine in native interpreter; do
        for target in leaf leaf other other leaf; do
            expected=42; [[ $target != other ]] || expected=7
            "$compiler" run cache/main.vva --source-dir "$work" --library-dir "$root/library" \
                --macro-provider-dependency "facade:dep=$target" \
                --macro-provider leaf:atoms=leaf.vva --macro-provider other:other=other.vva \
                --macro-provider facade:front=cache/facade.vva --entry probe --engine "$engine" \
                --store "$work/store" --store-key "$key" > "$work/compiler.output" 2> "$work/compiler.error" \
                || fail "stored graph $engine/$target"
            [[ $(<"$work/compiler.output") == "$expected" ]] || fail "stored graph returned stale meaning $engine/$target"
        done
    done
    printf 'ok macro provider dependency reuse: 10 cold/warm/retargeted observations, both engines\n'
fi
