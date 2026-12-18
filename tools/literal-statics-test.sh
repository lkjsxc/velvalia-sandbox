#!/usr/bin/env bash
# Preserve the authored table corpus across the introduction of image storage.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -le 3 ]] || { printf 'usage: %s [compiler [rustc [baseline-compiler]]]\n' "$0" >&2; exit 2; }
compiler=$(realpath "${1:-target/velvalia}")
rustc=${2:-}
baseline=${3:-}
[[ -z $rustc ]] || rustc=$(command -v "$rustc")
[[ -z $baseline ]] || baseline=$(realpath "$baseline")
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/literal-statics.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT
    if ((status)) && [[ -s $work/error ]]; then tail -n 10 "$work/error" >&2; fi
    rm -rf -- "$work"
    exit "$status"
}
trap cleanup EXIT
fail() { printf 'literal-statics: %s\n' "$*" >&2; exit 1; }
mkdir "$work/edit"
head -c 32 /dev/urandom > "$work/edit-key"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"probe","source":"{ 0i64 }"}]}' > "$work/edit-request"

admitted=(block documentation empty explicit_lifetime five_tables generated known_attribute nonliteral_block
    ordinary_comments raw_name repeat scalar simple strings trailing visibility)
velvalia_only=(doc_name doc_value unknown_attribute)
refused=(implementation interior_mutable malformed malformed_tail mutable nonliteral_call
    nonliteral_path nonstring opaque_macro opaque_type trait_member unsafe_initializer unsafe_qualifier)
constants=(valid_const valid_array)
fixtures=tests/fixtures/literal_statics
if [[ -n $baseline ]]; then
    "$baseline" build tests/fixtures/literal_statics_verify.vva --library-dir "$library" --no-store \
        -o "$work/verify" > "$work/output" 2> "$work/error" || fail 'historical footprint verifier build'
fi

values=0
refusals=0
historical=0
rust_values=0
# The focused image suite checks both debug settings. Run the historical syntax
# corpus in both settings when comparing producers or running the Rust witness.
modes=(on)
if [[ -n $baseline || -n $rustc ]]; then modes=(off on); fi
for mode in "${modes[@]}"; do
    flags=(--library-dir "$library" --debug-assertions "$mode" --no-store)
    for name in "${admitted[@]}" "${velvalia_only[@]}" "${constants[@]}"; do
        source=$fixtures/$name.vva
        entry=dependent
        expected=42
        case $name in
            block) entry=denied; expected=1 ;;
            five_tables) expected=62 ;;
            valid_*) entry=probe ;;
        esac
        "$compiler" ir "$source" "${flags[@]}" -o "$work/value.vvair" 2> "$work/error" || fail "$mode/$name IR"
        if [[ -n $baseline && $name == valid_* ]]; then
            "$baseline" ir "$source" "${flags[@]}" -o "$work/baseline.vvair" 2> "$work/error" || fail "$mode/$name baseline IR"
            cmp "$work/baseline.vvair" "$work/value.vvair" || fail "$mode/$name changed ordinary constant IR"
        fi
        for engine in native interpreter; do
            for input in "$source" "$work/value.vvair"; do
                input_flags=(--no-store)
                [[ $input != *.vva ]] || input_flags=("${flags[@]}")
                value=$("$compiler" run "$input" --entry "$entry" "${input_flags[@]}" --engine "$engine" \
                    2> "$work/error") || fail "$mode/$name/$engine value route"
                [[ $value == "$expected" ]] || fail "$mode/$name/$engine expected $expected, got $value"
                values=$((values + 1))
            done
        done
        [[ -n $rustc ]] || continue
        case $name in doc_name|doc_value|unknown_attribute) continue ;; esac
        cp "$source" "$work/rust.rs"
        printf '\nfn main() { println!("{}", %s()); }\n' "$entry" >> "$work/rust.rs"
        for opt in 0 3; do
            "$rustc" --edition=2021 -Awarnings -C "debug-assertions=$mode" -C "opt-level=$opt" \
                "$work/rust.rs" -o "$work/rust" 2> "$work/error" || fail "Rust $mode/opt$opt/$name"
            [[ $("$work/rust") == "$expected" ]] || fail "Rust $mode/opt$opt/$name expected $expected"
            rust_values=$((rust_values + 1))
        done
    done
    for name in "${refused[@]}" const_storage_boundary; do
        source=$fixtures/$name.vva
        status=0
        "$compiler" check "$source" "${flags[@]}" > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$mode/$name refusal"
        if [[ $name == const_storage_boundary ]]; then
            grep -Fq '1:25: E_BORROW views cannot be stored in Box, Vec, or owned arrays' "$work/error" \
                || fail 'borrowed string-array const storage boundary'
        fi
        primary=$(head -n 1 "$work/error")
        for engine in native interpreter; do
            status=0
            "$compiler" run "$source" --entry probe "${flags[@]}" --engine "$engine" \
                > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$mode/$name/$engine executed refused source"
            grep -Fqx -- "$primary" "$work/error" || fail "$mode/$name/$engine changed its primary refusal"
            refusals=$((refusals + 1))
        done
        for command in build ir; do
            printf 'unchanged destination\n' > "$work/destination"
            cp "$work/destination" "$work/before"
            status=0
            "$compiler" "$command" "$source" --entry probe "${flags[@]}" -o "$work/destination" \
                > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$mode/$name/$command published refused source"
            grep -Fqx -- "$primary" "$work/error" || fail "$mode/$name/$command changed its primary refusal"
            cmp "$work/before" "$work/destination" || fail "$mode/$name/$command replaced its destination"
            refusals=$((refusals + 1))
        done
        cp "$source" "$work/edit/main.vva"
        for edit_mode in dry-run apply; do
            edit_flags=()
            [[ $edit_mode == apply ]] || edit_flags=(--dry-run)
            status=0
            "$compiler" edit main.vva --source-dir "$work/edit" "${flags[@]}" --store-key "$work/edit-key" \
                --request "$work/edit-request" "${edit_flags[@]}" > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$mode/$name/$edit_mode edited refused source"
            grep -Fq -- ":${primary#"$source:"}" "$work/error" || fail "$mode/$name/$edit_mode changed its primary refusal"
            cmp "$source" "$work/edit/main.vva" || fail "$mode/$name/$edit_mode changed source"
            [[ ! -e $work/edit/.velvalia-edit.pending ]] || fail "$mode/$name/$edit_mode left a pending edit"
            refusals=$((refusals + 1))
        done
    done
    if [[ -n $baseline ]]; then
        for name in "${admitted[@]}" "${velvalia_only[@]}" "${refused[@]}"; do
            source=$fixtures/$name.vva
            status=0
            "$baseline" check "$source" "${flags[@]}" > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$mode/$name historical refusal"
            "$work/verify" "$source" "$name" before "$(<"$source")" < "$work/error" > "$work/catalog" \
                || fail "$mode/$name historical inventory"
            historical=$((historical + 1))
        done
    fi
done

mkdir "$work/tree"
cp -a src library "$work/tree/"
cat tests/fixtures/literal_static_predicate.vva >> "$work/tree/src/syntax.vva"
sed '/^pub fn main(world: World)/,$d' src/main.vva > "$work/tree/src/literal_static_main.vva"
printf '\npub fn main() -> usize { syntax::literal_static_predicate_tests() }\n' >> "$work/tree/src/literal_static_main.vva"
engines=(native)
[[ -z $rustc ]] || engines+=(interpreter)
for engine in "${engines[@]}"; do
    count=$("$compiler" run src/literal_static_main.vva --source-dir "$work/tree" \
        --library-dir "$work/tree/library" --no-store --engine "$engine" 2> "$work/error") \
        || fail "internal predicate/state $engine"
    [[ $count == 304 ]] || fail "internal predicate count $engine"
done
printf 'ok literal statics: %s source/IR values, %s retained execution/publication/edit refusals and 304 predicate/state controls\n' \
    "$values" "$refusals"
[[ -z $baseline ]] || printf 'ok historic literal statics: %s exact refusal inventories\n' "$historical"
[[ -z $rustc ]] || printf 'ok literal static Rust 2021 opt0/opt3: %s matching values\n' "$rust_values"
