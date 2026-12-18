#!/usr/bin/env bash
# Whole qualified refusals retain authored identity/ownership without admission.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -le 3 ]] || { printf 'usage: %s [compiler [rustc [baseline-compiler]]]\n' "$0" >&2; exit 2; }
compiler=$(realpath "${1:-target/velvalia}")
witness=${2:-}
baseline=${3:-}
[[ -z $witness ]] || witness=$(command -v "$witness")
[[ -z $baseline ]] || baseline=$(realpath "$baseline")
mkdir -p target
work=$(mktemp -d "$PWD/target/qualified-recovery.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for log in error verifier-error rust-error internal-error; do
            [[ ! -s $work/$log ]] || tail -n 30 "$work/$log" >&2
        done
    fi
    if [[ ${VELVALIA_QUALIFIED_KEEP:-0} == 1 ]]; then printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'qualified-recovery: %s\n' "$*" >&2; exit 1; }
library=$PWD/library
mkdir "$work/cases" "$work/edit"
cp tests/fixtures/qualified_recovery/*.vva "$work/cases/"
verifier_compiler=${baseline:-$compiler}
"$verifier_compiler" build tests/fixtures/qualified_recovery_verify.vva --library-dir "$library" --no-store \
    -o "$work/verify" > "$work/verifier-output" 2> "$work/verifier-error" || fail 'independent verifier build'
cases=(module implementation trait_member qualified_owners statics attributes attribute_open attribute_close qualifiers nested malformed broken_signature visibility)
head -c 32 /dev/urandom > "$work/edit-key"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"probe","source":"{ 0i64 }"}]}' > "$work/edit-request"
inventories=0
refusals=0
values=0
rust_values=0
rust_refusals=0
rust_boundaries=0
for mode in off on; do
    "$compiler" ir "$work/cases/valid.vva" --library-dir "$library" --debug-assertions "$mode" \
        --no-store -o "$work/valid-$mode.vvair" > "$work/output" 2> "$work/error" || fail 'accepted qualifier twin IR'
    if [[ -n $baseline ]]; then
        "$baseline" ir "$work/cases/valid.vva" --library-dir "$library" --debug-assertions "$mode" \
            --no-store -o "$work/valid-before.vvair" > "$work/output" 2> "$work/error" || fail 'baseline accepted twin'
        cmp "$work/valid-before.vvair" "$work/valid-$mode.vvair" || fail 'accepted twin changed IR'
    fi
    for engine in native interpreter; do
        for input in "$work/cases/valid.vva" "$work/valid-$mode.vvair"; do
            input_flags=()
            if [[ $input == *.vva ]]; then input_flags=(--library-dir "$library" --debug-assertions "$mode"); fi
            result=$("$compiler" run "$input" --entry probe "${input_flags[@]}" \
                --no-store --engine "$engine" 2> "$work/error") || fail 'accepted qualifier twin'
            [[ $result == 42 ]] || fail 'accepted qualifier twin value'
            values=$((values + 1))
        done
    done
    for name in "${cases[@]}"; do
        source="$work/cases/$name.vva"
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode whole-source refusal"
        "$work/verify" "$source" "$name" after < "$work/error" > "$work/catalog" 2> "$work/verifier-error" \
            || fail "$name/$mode exact identity, extent, owner, first cause or footprint"
        cp "$work/error" "$work/$name-$mode.check"
        inventories=$((inventories + 1))
        if [[ -n $baseline ]]; then
            status=0
            "$baseline" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
                > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail 'baseline source refusal'
            "$work/verify" "$source" "$name" before < "$work/error" > "$work/catalog-before" 2> "$work/verifier-error" \
                || fail 'baseline exact catalog identities'
            if [[ $name == statics ]]; then
                cmp <(head -n 3 "$work/catalog-before") <(head -n 3 "$work/catalog") || fail 'static fixture changed function identities'
            else
                cmp "$work/catalog-before" "$work/catalog" || fail 'authored identity/span/order or primary cause changed'
            fi
        fi
        for engine in native interpreter; do
            status=0
            "$compiler" run "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" \
                --no-store --engine "$engine" > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode/$engine executed refused source"
            ! grep -q '^VELVALIA_ITEMS ' "$work/error" || fail 'item diagnostics authorized execution'
            refusals=$((refusals + 1))
        done
        for command in build ir; do
            printf 'unchanged destination\n' > "$work/destination"
            cp "$work/destination" "$work/destination-before"
            status=0
            "$compiler" "$command" "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" \
                --no-store -o "$work/destination" > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode/$command published refused source"
            cmp "$work/destination-before" "$work/destination" || fail 'refusal replaced publication target'
            refusals=$((refusals + 1))
        done
        cp "$source" "$work/edit/main.vva"
        for edit_mode in dry-run apply; do
            flags=()
            [[ $edit_mode != dry-run ]] || flags=(--dry-run)
            status=0
            "$compiler" edit main.vva --source-dir "$work/edit" --library-dir "$library" --debug-assertions "$mode" \
                --no-store --store-key "$work/edit-key" --request "$work/edit-request" "${flags[@]}" \
                > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode/$edit_mode edited refused source"
            cmp "$source" "$work/edit/main.vva" || fail 'refused edit changed source'
            [[ ! -e $work/edit/.velvalia-edit.pending ]] || fail 'refused edit left a pending transaction'
            refusals=$((refusals + 1))
        done
        if [[ -n $witness ]]; then
            cp "$source" "$work/rust.vva"
            printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
            for level in 0 3; do
                status=0
                "$witness" --edition=2021 --crate-name qualified_recovery -C "debug-assertions=$mode" -C "opt-level=$level" \
                    "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error" || status=$?
                case "$name" in
                    qualified_owners|broken_signature)
                        [[ $status == 0 && $("$work/rust") == 42 ]] || fail 'Rust-valid implementation boundary'
                        rust_boundaries=$((rust_boundaries + 1));;
                    *)
                        [[ $status != 0 ]] || fail "Rust accepted unsafe or malformed context $name"
                        rust_refusals=$((rust_refusals + 1));;
                esac
            done
        fi
        cmp "tests/fixtures/qualified_recovery/$name.vva" "$source" || fail 'specimen bytes changed'
    done
    if [[ -n $witness ]]; then
        cp "$work/cases/valid.vva" "$work/rust.vva"
        printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
        for level in 0 3; do
            "$witness" --edition=2021 --crate-name qualified_valid -C "debug-assertions=$mode" -C "opt-level=$level" \
                "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error" || fail 'Rust valid twin'
            [[ $("$work/rust") == 42 ]] || fail 'Rust valid twin value'
            rust_values=$((rust_values + 1))
        done
    fi
done
mkdir "$work/tree"
cp -a src library "$work/tree/"
sed '/^pub fn main(world: World)/,$d' src/main.vva > "$work/tree/src/qualified_recovery_internal_main.vva"
cat tests/fixtures/qualified_recovery_internal.vva >> "$work/tree/src/qualified_recovery_internal_main.vva"
for engine in native interpreter; do
    "$compiler" run src/qualified_recovery_internal_main.vva --source-dir "$work/tree" --library-dir "$work/tree/library" \
        --no-store --engine "$engine" > "$work/internal-output" 2> "$work/internal-error" || fail "internal overlap/owner replay $engine"
    [[ $(<"$work/internal-output") == 10 ]] || fail 'internal overlap control count'
    printf 'ok qualified recovery internal: 10 overlap, split-mutant and authored-owner controls (%s)\n' "$engine"
done
printf 'ok qualified recovery: %s exact inventories, %s source/IR values and %s execution/publication/edit refusals; both configurations\n' "$inventories" "$values" "$refusals"
if [[ -n $baseline ]]; then printf 'ok qualified recovery baseline: exact catalog IDs/spans/order, original primary causes and accepted IR retained\n'; fi
if [[ -n $witness ]]; then printf 'ok qualified recovery Rust: %s values, %s shared refusals and %s explicit Rust-valid boundaries\n' "$rust_values" "$rust_refusals" "$rust_boundaries"; fi
