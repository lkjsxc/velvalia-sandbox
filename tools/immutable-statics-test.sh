#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 || $# == 2 ]]
compiler=$(realpath "$1")
rustc=${2:-}
mkdir -p target
work=$(mktemp -d "$PWD/target/immutable-statics.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
fail() { printf 'immutable statics: %s\n' "$*" >&2; cat "$work/error" >&2; exit 1; }
source=tests/conformance/pass/immutable_statics.vva
fixtures=tests/fixtures/immutable_statics
cases=(mutable cell ref_cell atomic thread_local runtime_initializer relocation overflow)
causes=(
    '1:1: E_UNSUPPORTED mutable statics require an explicit context'
    '1:15: E_UNSUPPORTED static type has interior mutability'
    '1:15: E_UNSUPPORTED static type has interior mutability'
    '1:15: E_UNSUPPORTED static type has interior mutability'
    '1:1: E_UNSUPPORTED_MACRO thread-local storage requires an explicit context'
    '2:21: E_UNSUPPORTED static initializer requires a closed const data expression'
    '2:16: E_UNSUPPORTED static reference type requires a checked relocation'
    '1:20: E_CONST invalid or overflowing static initializer operation'
)
source_values=0
rust_values=0
refusals=0
rust_refusals=0
rust_boundaries=0
for mode in off on; do
    "$compiler" ir "$source" --library-dir library --debug-assertions "$mode" --no-store \
        -o "$work/value.vvair" 2> "$work/error" || fail "$mode IR emission"
    for input in "$source" "$work/value.vvair"; do
        flags=()
        [[ $input != *.vva ]] || flags=(--library-dir library --debug-assertions "$mode")
        for engine in native interpreter; do
            for limit in 0 64; do
                value=$("$compiler" run "$input" --entry probe --engine "$engine" "${flags[@]}" \
                    --inline-limit "$limit" --no-store 2> "$work/error") || fail "$mode/$engine/$limit $input"
                [[ $value == 42 ]] || fail "$mode/$engine/$limit expected 42, got $value"
                source_values=$((source_values + 1))
            done
        done
    done
    for index in "${!cases[@]}"; do
        name=${cases[index]}
        fixture=$fixtures/$name.vva
        status=0
        "$compiler" check "$fixture" --library-dir library --debug-assertions "$mode" --no-store \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$mode/$name refusal verdict"
        grep -Fqx "$fixture:${causes[index]}" "$work/error" || fail "$mode/$name exact cause"
        refusals=$((refusals + 1))
    done
    [[ -n $rustc ]] || continue
    for opt in 0 3; do
        cp "$source" "$work/witness.rs"
        printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/witness.rs"
        "$rustc" --edition=2021 -Awarnings -C "opt-level=$opt" -C "debug-assertions=$mode" \
            "$work/witness.rs" -o "$work/witness" 2> "$work/error" || fail "Rust $mode/opt$opt value compile"
        [[ $("$work/witness") == 42 ]] || fail "Rust $mode/opt$opt value"
        rust_values=$((rust_values + 1))
        for name in "${cases[@]}"; do
            cp "$fixtures/$name.vva" "$work/witness.rs"
            status=0
            "$rustc" --edition=2021 --crate-type lib -Awarnings -C "opt-level=$opt" -C "debug-assertions=$mode" \
                "$work/witness.rs" -o "$work/witness.rlib" 2> "$work/error" || status=$?
            case $name in
                mutable|atomic|thread_local|relocation)
                    [[ $status == 0 ]] || fail "Rust $mode/opt$opt $name boundary"
                    rust_boundaries=$((rust_boundaries + 1))
                    ;;
                cell|ref_cell) code=E0277 ;;
                runtime_initializer) code=E0015 ;;
                overflow) code=E0080 ;;
            esac
            case $name in
                mutable|atomic|thread_local|relocation) ;;
                *)
                    [[ $status == 1 ]] && grep -Fq "error[$code]" "$work/error" || fail "Rust $mode/opt$opt $name verdict"
                    rust_refusals=$((rust_refusals + 1))
                    ;;
            esac
        done
    done
done

sed '/^fn /,$d' tests/reference/scalar.vvair > "$work/header"
cat "$work/header" - > "$work/valid.vvair" <<'IR'
type "shared i64" ref shared 3
fn "probe" 0 3
local "storage" 7 let
local "value" 3 let
@1:1 image-ref 0 "data" "2a00000000000000"
@2:1 read 1 copy 0 deref
@3:1 drop 0
@4:1 return 1
endfn
IR
for engine in native interpreter; do
    value=$("$compiler" run "$work/valid.vvair" --engine "$engine" --no-store 2> "$work/error") || fail "direct IR $engine"
    [[ $value == 42 ]] || fail "direct IR $engine expected 42"
done
sed 's/2a00000000000000/2a/' "$work/valid.vvair" > "$work/layout.vvair"
sed '/^@3:1 drop 0/i @3:1 assign 1 0 deref' "$work/valid.vvair" > "$work/write.vvair"
cat "$work/header" - > "$work/effect.vvair" <<'IR'
type "world" world
type "shared world" ref shared 7
fn "probe" 0 3
local "storage" 8 let
local "value" 3 let
@1:1 image-ref 0 "world" "00"
@2:1 int 1 42
@3:1 return 1
endfn
IR
for name in layout write effect; do
    status=0
    "$compiler" check "$work/$name.vvair" --no-store > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "forged IR $name admitted"
    case $name in
        layout) grep -Fq 'E_IMAGE_DATA image initializer does not match its declared type' "$work/error" ;;
        write) grep -Eq 'E_(BORROW|MUTABILITY).*immutable' "$work/error" ;;
        effect) grep -Fq 'E_IMAGE_DATA type requires storage outside immutable image data' "$work/error" ;;
    esac || fail "forged IR $name exact cause"
done
printf 'ok immutable statics: %s source/IR values, %s located refusals, 2 direct IR values, 3 forged IR refusals\n' \
    "$source_values" "$refusals"
[[ -z $rustc ]] || printf 'ok Rust 2021 opt0/opt3: %s matching values, %s matching refusals, %s velvalia boundaries\n' \
    "$rust_values" "$rust_refusals" "$rust_boundaries"
