#!/usr/bin/env bash
# Nominal source selection supplies facts, never whole-source authority.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -le 2 ]] || { printf 'usage: %s [compiler [rustc]]\n' "$0" >&2; exit 2; }
compiler=$(realpath "${1:-target/velvalia}")
witness=${2:-}
[[ -z $witness ]] || witness=$(command -v "$witness")
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/partial-nominal.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for log in error verifier-error rust-error; do
            [[ ! -s $work/$log ]] || tail -n 20 "$work/$log" >&2
        done
    fi
    rm -f -- "$work/edit-key"
    if [[ ${VELVALIA_PARTIAL_NOMINAL_KEEP:-0} == 1 ]]; then printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'partial-nominal: %s\n' "$*" >&2; exit 1; }
mkdir "$work/cases" "$work/valid" "$work/edit"
cp tests/fixtures/partial_nominal/*.vva "$work/cases/"
"$compiler" build tests/fixtures/partial_nominal_verify.vva --library-dir "$library" --no-store \
    -o "$work/verify" > "$work/output" 2> "$work/verifier-error" || fail 'independent verifier build'
head -c 32 /dev/urandom > "$work/edit-key"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"probe","source":"{ 0i64 }"}]}' > "$work/edit-request"
cases=(alias_nested alias_overlap associated_constant callable_field chain_ambiguity clone_competitor const_generic default_generic drop_complete drop_refused enum field_drop_refused generic import_shadow local_shadow multiple_impls overlapping_impl poisoned_deref poisoned_field refused_member refused_producer restore_scope struct trait_overlap unknown_field unrelated_blanket where_bounds wrong_body wrong_field)
valid=(alias_nested drop_complete enum generic multiple_impls restore_scope struct unrelated_blanket where_bounds)
for name in "${valid[@]}"; do
    # Only the deliberately unrelated refusal is removed; all nominal source is exact.
    [[ $(grep -c '^fn refusal() { println!("unrelated"); }$' "$work/cases/$name.vva") == 1 ]] || fail "$name refusal marker"
    sed '/^fn refusal() { println!("unrelated"); }$/d' "$work/cases/$name.vva" > "$work/valid/$name.vva"
done
inventories=0 refusals=0 edits=0 values=0 oracle_mutants=0 rust_values=0 rust_refusals=0
refuse_routes() {
    local source=$1 primary=$2 mode=$3 status engine command
    for engine in native interpreter; do
        status=0
        "$compiler" run "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" \
            --no-store --engine "$engine" > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$(basename "$source")/$mode/$engine executed refused source"
        grep -Fqx -- "$primary" "$work/error" || fail 'execution lost the exact original diagnostic'
        ! grep -q '^VELVALIA_ITEMS ' "$work/error" || fail 'partial facts escaped through execution'
        refusals=$((refusals + 1))
    done
    for command in build ir; do
        printf 'unchanged destination\n' > "$work/destination"
        cp "$work/destination" "$work/destination-before"
        status=0
        "$compiler" "$command" "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" \
            --no-store -o "$work/destination" > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$(basename "$source")/$mode/$command published refused source"
        grep -Fqx -- "$primary" "$work/error" || fail 'publication lost the exact original diagnostic'
        cmp "$work/destination-before" "$work/destination" || fail 'refusal changed publication destination'
        refusals=$((refusals + 1))
    done
}
refuse_edit() {
    local source=$1 primary=$2 mode=$3 operation status cause
    cause=${primary#"$source:"}
    cp "$source" "$work/edit/main.vva"
    cp "$source" "$work/edit-before"
    for operation in dry-run apply; do
        flags=()
        [[ $operation != dry-run ]] || flags=(--dry-run)
        status=0
        "$compiler" edit main.vva --source-dir "$work/edit" --library-dir "$library" --debug-assertions "$mode" \
            --no-store --store-key "$work/edit-key" --request "$work/edit-request" "${flags[@]}" \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$mode/$operation edited refused source"
        grep -Fqx -- "main.vva:$cause" "$work/error" || fail 'checked edit lost the exact original diagnostic'
        cmp "$work/edit-before" "$work/edit/main.vva" || fail 'refused edit changed source'
        [[ ! -e $work/edit/.velvalia-edit.pending ]] || fail 'refused edit left pending publication'
        edits=$((edits + 1))
    done
}
for mode in off on; do
    for name in "${cases[@]}"; do
        source="$work/cases/$name.vva"
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode source refusal"
        cat "tests/fixtures/partial_nominal/$name.expect" "$work/error" |
            "$work/verify" "$source" "$name" > "$work/catalog" 2> "$work/verifier-error" \
            || fail "$name/$mode identity, extent, status, cause or dependency inventory"
        cp "$work/error" "$work/$name-$mode.check"
        primary=$(head -n 1 "$work/error")
        inventories=$((inventories + 1))
        refuse_routes "$source" "$primary" "$mode"
        if [[ $name == struct || $name == generic ]]; then refuse_edit "$source" "$primary" "$mode"; fi
        cmp "tests/fixtures/partial_nominal/$name.vva" "$source" || fail 'specimen changed'
        if [[ $mode == on ]]; then cmp "$work/$name-off.check" "$work/$name-on.check" || fail "$name debug-mode catalog drift"; fi
    done
    for name in "${valid[@]}"; do
        source="$work/valid/$name.vva"
        "$compiler" ir "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" --no-store \
            -o "$work/valid.vvair" > "$work/output" 2> "$work/error" || fail "$name/$mode ordinary nominal IR"
        for engine in native interpreter; do
            for input in "$source" "$work/valid.vvair"; do
                input_flags=()
                [[ $input != *.vva ]] || input_flags=(--library-dir "$library" --debug-assertions "$mode")
                actual=$("$compiler" run "$input" --entry probe "${input_flags[@]}" --no-store --engine "$engine" 2> "$work/error") \
                    || fail "$name/$mode/$engine ordinary nominal value"
                [[ $actual == 42 ]] || fail "$name ordinary nominal value changed: $actual"
                values=$((values + 1))
            done
        done
    done
done
# Each mutant changes an independently checked report property.
for mutation in totals status identity span cause reason dependency; do
    case $mutation in
        totals) expression='s/"checked":5/"checked":6/g';;
        status) expression='s/"status":"checked"/"status":"blocked"/g';;
        identity) expression='s/@3:5/@3:6/g';;
        span) expression='s/"start":[0-9][0-9]*/"start":0/g';;
        cause) expression='s/requires ambient output/requires changed output/g';;
        reason) expression='s/ordinary checked independent function closure/changed closure/g';;
        dependency) expression='s/"dependencies":\["[^"]*"/"dependencies":["absent-dependency"/g';;
    esac
    sed "$expression" "$work/struct-on.check" > "$work/mutant"
    ! cmp -s "$work/struct-on.check" "$work/mutant" || fail "$mutation mutant did not change input"
    status=0
    cat tests/fixtures/partial_nominal/struct.expect "$work/mutant" |
        "$work/verify" "$work/cases/struct.vva" struct > "$work/output" 2> "$work/verifier-error" || status=$?
    [[ $status != 0 ]] || fail "$mutation oracle mutant survived"
    oracle_mutants=$((oracle_mutants + 1))
done
[[ $inventories == 58 && $refusals == 232 && $edits == 8 && $values == 72 && $oracle_mutants == 7 ]] \
    || fail 'focused gate totals changed'
if [[ -n $witness ]]; then
    for mode in off on; do
        for opt in 0 3; do
            for name in "${valid[@]}"; do
                cp "$work/valid/$name.vva" "$work/rust.rs"
                printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.rs"
                "$witness" --edition=2021 --crate-name partial_nominal -Awarnings -C "debug-assertions=$mode" \
                    -C "opt-level=$opt" "$work/rust.rs" -o "$work/rust-bin" > "$work/output" 2> "$work/rust-error" \
                    || fail "Rust $name/$mode/opt$opt"
                actual=$("$work/rust-bin")
                [[ $actual == 42 ]] || fail "Rust $name value differs"
                rust_values=$((rust_values + 1))
            done
            for pair in wrong_field:E0609 wrong_body:E0308 overlapping_impl:E0592 trait_overlap:E0119; do
                name=${pair%:*}; code=${pair#*:}
                sed '/^fn refusal() { println!("unrelated"); }$/d' "$work/cases/$name.vva" > "$work/rust.rs"
                printf '\nfn main() {}\n' >> "$work/rust.rs"
                rm -f "$work/rust-bin"
                status=0
                "$witness" --edition=2021 --crate-name partial_nominal -Awarnings -C "debug-assertions=$mode" \
                    -C "opt-level=$opt" "$work/rust.rs" -o "$work/rust-bin" > "$work/output" 2> "$work/rust-error" || status=$?
                [[ $status != 0 && ! -e $work/rust-bin ]] || fail "Rust accepted $name/$mode/opt$opt"
                grep -Fq "error[$code]" "$work/rust-error" || fail "Rust $name failed for another reason"
                rust_refusals=$((rust_refusals + 1))
            done
        done
    done
fi
printf 'ok partial nominal: %s inventories, %s refusal routes, %s refused edits, %s source/IR values, %s oracle mutants, %s Rust values, %s Rust refusals\n' \
    "$inventories" "$refusals" "$edits" "$values" "$oracle_mutants" "$rust_values" "$rust_refusals"
