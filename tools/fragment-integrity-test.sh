#!/usr/bin/env bash
# Failed fragments roll back completely; authored qualified owners stay complete.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -le 3 ]] || { printf 'usage: %s [compiler [rustc [baseline-compiler]]]\n' "$0" >&2; exit 2; }
compiler=$(realpath "${1:-target/velvalia}")
witness=${2:-}
baseline=${3:-}
[[ -z $witness ]] || witness=$(command -v "$witness")
[[ -z $baseline ]] || baseline=$(realpath "$baseline")
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/fragment-integrity.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for log in error verifier-error internal-error rust-error; do
            [[ ! -s $work/$log ]] || tail -n 30 "$work/$log" >&2
        done
    fi
    rm -f -- "$work/key"
    if [[ ${VELVALIA_FRAGMENT_KEEP:-0} == 1 ]]; then printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'fragment-integrity: %s\n' "$*" >&2; exit 1; }
mkdir "$work/cases" "$work/edit"
cp tests/fixtures/fragment_integrity/*.vva "$work/cases/"
verifier_compiler=${baseline:-$compiler}
"$verifier_compiler" build tests/fixtures/fragment_integrity_verify.vva --library-dir "$library" --no-store \
    -o "$work/verify" > "$work/verifier-output" 2> "$work/verifier-error" || fail 'independent verifier build'
head -c 32 /dev/urandom > "$work/key"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"probe","source":"{ 0i64 }"}]}' > "$work/request"
cases=(item_fn item_attr item_static item_impl item_trait statement expression tt ident block_capture expr_capture malformed
    const_unit const_attribute const_static const_malformed unsafe_call unsafe_trait_impl unsafe_impl_safe_trait mutable_static)
valid=(valid_const valid_item valid_statement valid_block valid_fallback)
inventories=0 refusals=0 values=0 rust_values=0 rust_refusals=0 rust_boundaries=0
for mode in off on; do
    for name in "${valid[@]}"; do
        source="$work/cases/$name.vva"
        "$compiler" ir "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
            -o "$work/valid.vvair" > "$work/output" 2> "$work/error" || fail "$name/$mode accepted twin IR"
        if [[ -n $baseline ]]; then
            "$baseline" ir "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
                -o "$work/valid-before.vvair" > "$work/output" 2> "$work/error" || fail "$name baseline admission"
            cmp "$work/valid-before.vvair" "$work/valid.vvair" || fail "$name accepted IR changed"
        fi
        for input in "$source" "$work/valid.vvair"; do
            input_flags=()
            [[ $input != *.vva ]] || input_flags=(--library-dir "$library" --debug-assertions "$mode")
            for engine in native interpreter; do
                result=$("$compiler" run "$input" --entry probe "${input_flags[@]}" --no-store --engine "$engine" \
                    2> "$work/error") || fail "$name/$mode/$engine accepted twin"
                [[ $result == 42 ]] || fail "$name accepted twin value"
                values=$((values + 1))
            done
        done
    done
    for name in "${cases[@]}"; do
        source="$work/cases/$name.vva"
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode whole-source refusal"
        "$work/verify" "$source" "$name" after "$(<"$source")" < "$work/error" \
            > "$work/catalog" 2> "$work/verifier-error" || fail "$name/$mode exact owner/cause/catalog"
        cp "$work/error" "$work/$name-$mode.check"
        inventories=$((inventories + 1))
        if [[ -n $baseline ]]; then
            status=0
            "$baseline" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
                > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name baseline refusal"
            "$work/verify" "$source" "$name" before "$(<"$source")" < "$work/error" \
                > "$work/catalog-before" 2> "$work/verifier-error" || fail "$name baseline exact inventory"
            if [[ $name == const_static ]]; then
                cmp <(head -n 2 "$work/catalog-before") <(head -n 2 "$work/catalog") ||
                    fail "$name changed catalog identities"
            elif [[ $name == const_attribute || $name == item_static || $name == mutable_static ]]; then
                # The verifier checks both primary diagnostics. The admitted
                # lint exposes the underlying unsafe refusal on the same item.
                cmp <(head -n -1 "$work/catalog-before") <(head -n -1 "$work/catalog") ||
                    fail "$name changed catalog identities"
            else
                cmp "$work/catalog-before" "$work/catalog" || fail "$name changed identities or ordinary primary diagnostics"
            fi
        fi
        for engine in native interpreter; do
            status=0
            "$compiler" run "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" \
                --no-store --engine "$engine" > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name/$engine executed refused source"
            ! grep -q '^VELVALIA_ITEMS ' "$work/error" || fail 'diagnostic facts authorized execution'
            refusals=$((refusals + 1))
        done
        for command in ir build; do
            printf 'unchanged destination\n' > "$work/destination"
            cp "$work/destination" "$work/destination-before"
            status=0
            "$compiler" "$command" "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" \
                --no-store -o "$work/destination" > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name/$command published refused source"
            cmp "$work/destination" "$work/destination-before" || fail 'refusal changed destination'
            refusals=$((refusals + 1))
        done
        cp "$source" "$work/edit/main.vva"
        for edit_mode in dry-run apply; do
            flags=()
            [[ $edit_mode != dry-run ]] || flags=(--dry-run)
            status=0
            "$compiler" edit main.vva --source-dir "$work/edit" --library-dir "$library" --debug-assertions "$mode" \
                --no-store --store-key "$work/key" --request "$work/request" "${flags[@]}" \
                > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name/$edit_mode edited refused source"
            cmp "$source" "$work/edit/main.vva" || fail 'refused edit changed source'
            [[ ! -e $work/edit/.velvalia-edit.pending ]] || fail 'refused edit left a transaction'
            refusals=$((refusals + 1))
        done
        cmp "tests/fixtures/fragment_integrity/$name.vva" "$source" || fail 'specimen changed'
    done
    if [[ -n $witness ]]; then
        for name in "${cases[@]}" "${valid[@]}"; do
            cp "$work/cases/$name.vva" "$work/rust.vva"
            printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
            for level in 0 3; do
                status=0
                "$witness" --edition=2021 --crate-name fragment_integrity -C "debug-assertions=$mode" -C "opt-level=$level" \
                    "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error" || status=$?
                expected=
                case "$name" in
                    unsafe_call|mutable_static) expected=E0133 ;;
                    unsafe_trait_impl) expected=E0200 ;;
                    unsafe_impl_safe_trait) expected=E0199 ;;
                    item_impl) expected=E0197 ;;
                    malformed|const_malformed) expected=syntax ;;
                esac
                if [[ -n $expected ]]; then
                    [[ $status != 0 ]] || fail "Rust accepted qualified refusal $name"
                    [[ $expected == syntax ]] || grep -Fq "$expected" "$work/rust-error" || fail "$name Rust cause"
                    rust_refusals=$((rust_refusals + 1))
                else
                    [[ $status == 0 && $("$work/rust") == 42 ]] || fail "$name Rust valid declaration boundary"
                    if [[ $name == valid_* ]]; then rust_values=$((rust_values + 1))
                    else rust_boundaries=$((rust_boundaries + 1)); fi
                fi
            done
        done
    fi
done
mkdir "$work/tree"
cp -a src library "$work/tree/"
sed '/^pub fn main(world: World)/,$d' src/main.vva > "$work/tree/src/fragment_integrity_main.vva"
cat tests/fixtures/fragment_integrity_internal.vva >> "$work/tree/src/fragment_integrity_main.vva"
run_engines=(native)
# The full compiler-in-interpreter replay takes about twenty minutes. Keep the
# same 120 controls mandatory in witness/check.sh, alongside its Rust matrix.
[[ -z $witness ]] || run_engines+=(interpreter)
for engine in "${run_engines[@]}"; do
    internal_started_ns=$(date +%s%N)
    "$compiler" run src/fragment_integrity_main.vva --source-dir "$work/tree" --library-dir "$work/tree/library" \
        --no-store --engine "$engine" > "$work/internal-output" 2> "$work/internal-error" || fail "internal rollback/owner controls $engine"
    [[ $(<"$work/internal-output") == 120 ]] || fail 'internal control count'
    printf 'ok fragment integrity internal: 120 exact rollback, owner, cause, capture and expression controls (%s; %s ms)\n' \
        "$engine" "$((($(date +%s%N) - internal_started_ns) / 1000000))"
done
printf 'ok fragment integrity: %s exact inventories, %s source/IR values and %s execution/publication/edit refusals; both configurations\n' "$inventories" "$values" "$refusals"
if [[ -n $baseline ]]; then printf 'ok fragment integrity baseline: catalog identities and accepted IR retained; exact primary diagnostics include the underlying refusal exposed by an inert lint\n'; fi
if [[ -n $witness ]]; then
    printf 'ok fragment integrity Rust: %s values, %s shared qualified/syntax refusals and %s explicit Rust-valid boundaries\n' "$rust_values" "$rust_refusals" "$rust_boundaries"
fi
