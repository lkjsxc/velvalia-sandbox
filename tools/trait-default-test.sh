#!/usr/bin/env bash
# A checked trait default is a body fact, never a trait or whole-source contract.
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
work=$(mktemp -d "$PWD/target/trait-default.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for log in error verifier-error rust-error; do
            [[ ! -s $work/$log ]] || tail -n 25 "$work/$log" >&2
        done
    fi
    rm -f -- "$work/edit-key"
    if [[ ${VELVALIA_TRAIT_DEFAULT_KEEP:-0} == 1 ]]; then printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'trait-default: %s\n' "$*" >&2; exit 1; }
mkdir "$work/cases" "$work/edit"
cp tests/fixtures/trait_default/*.vva "$work/cases/"
verifier_compiler=${baseline:-$compiler}
"$verifier_compiler" build tests/fixtures/trait_default_verify.vva --library-dir "$library" --no-store \
    -o "$work/verify" > "$work/output" 2> "$work/verifier-error" || fail 'independent verifier build'
head -c 32 /dev/urandom > "$work/edit-key"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"probe","source":"{ 0i64 }"}]}' > "$work/edit-request"
cases=(eligible coherence generic super associated_bound associated_default gat duplicate_method duplicate_type
    opaque_member unsafe_member poisoned_owner scalar_shadow cfg_disabled generated_owner nested_owner direct_calls const_owner nested_retained_owner
    qualified_calls self_types inherited_caller)
valid=(valid token_sink_witness)
inventories=0 refusals=0 edits=0 values=0 oracle_mutants=0 rust_values=0 rust_refusals=0
refuse_routes() {
    local source=$1 cause=$2 mode=$3 status engine command
    for engine in native interpreter; do
        status=0
        "$compiler" run "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" \
            --no-store --engine "$engine" > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$(basename "$source")/$mode/$engine executed refused source"
        grep -Fqx -- "$source:$cause" "$work/error" || fail 'execution lost exact original cause'
        ! grep -q '^VELVALIA_ITEMS ' "$work/error" || fail 'partial catalog authorized execution'
        refusals=$((refusals + 1))
    done
    for command in build ir; do
        printf 'unchanged destination\n' > "$work/destination"
        cp "$work/destination" "$work/destination-before"
        status=0
        "$compiler" "$command" "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" \
            --no-store -o "$work/destination" > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$(basename "$source")/$mode/$command published refused source"
        grep -Fqx -- "$source:$cause" "$work/error" || fail 'publication lost exact original cause'
        cmp "$work/destination-before" "$work/destination" || fail 'refusal changed publication destination'
        refusals=$((refusals + 1))
    done
}
refuse_edit() {
    local source=$1 cause=$2 mode=$3 operation status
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
        grep -Fqx -- "main.vva:$cause" "$work/error" || fail 'checked edit lost exact original cause'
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
        "$work/verify" "$source" "$name" after "$(<"$source")" < "$work/error" \
            > "$work/catalog" 2> "$work/verifier-error" || fail "$name/$mode exact catalog/causes/tombstones"
        cp "$work/error" "$work/$name-$mode.check"
        primary=$(head -n 1 "$work/error")
        cause=${primary#"$source:"}
        inventories=$((inventories + 1))
        if [[ -n $baseline ]]; then
            status=0
            "$baseline" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
                > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode baseline refusal"
            "$work/verify" "$source" "$name" before "$(<"$source")" < "$work/error" \
                > "$work/catalog-before" 2> "$work/verifier-error" || fail "$name/$mode baseline exact catalog"
            # The verifier authenticates both inventories for changed causes.
            if [[ $name != nested_owner && $name != coherence ]]; then
                cmp "$work/catalog-before" "$work/catalog" || fail 'ordinary diagnostics, ordered identities or tombstones changed'
            fi
        fi
        refuse_routes "$source" "$cause" "$mode"
        if [[ $name == eligible || $name == coherence ]]; then refuse_edit "$source" "$cause" "$mode"; fi
        cmp "tests/fixtures/trait_default/$name.vva" "$source" || fail 'specimen changed'
        if [[ $mode == on ]]; then cmp "$work/$name-off.check" "$work/$name-on.check" || fail "$name debug-mode catalog drift"; fi
    done
    # No recovery is involved here: ordinary typing must reject a wrong default.
    source="$work/cases/wrong_body.vva"
    cause='5:5: E_TYPE function result type differs: type mismatch: expected bool, found i64; help: make the expression and its declared context use the same type'
    status=0
    "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail 'ordinary wrong default accepted'
    grep -Fqx -- "$source:$cause" "$work/error" || fail 'ordinary wrong default lost exact type error'
    ! grep -q '^VELVALIA_ITEMS ' "$work/error" || fail 'ordinary type error became a recovery catalog'
    if [[ -n $baseline ]]; then
        cp "$work/error" "$work/type-error"
        status=0
        "$baseline" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail 'baseline wrong default accepted'
        cmp "$work/type-error" "$work/error" || fail 'ordinary wrong-body diagnostic changed'
    fi
    refuse_routes "$source" "$cause" "$mode"
    for value_name in "${valid[@]}"; do
        source="$work/cases/$value_name.vva"
        "$compiler" ir "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
            -o "$work/valid.vvair" > "$work/output" 2> "$work/error" || fail "$mode ordinary trait IR"
        if [[ -n $baseline ]]; then
            "$baseline" ir "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
                -o "$work/baseline.vvair" > "$work/output" 2> "$work/error" || fail "$mode baseline trait IR"
            cmp "$work/baseline.vvair" "$work/valid.vvair" || fail 'ordinary trait IR changed'
        fi
        for engine in native interpreter; do
            for input in "$source" "$work/valid.vvair"; do
                input_flags=()
                [[ $input != *.vva ]] || input_flags=(--library-dir "$library" --debug-assertions "$mode")
                actual=$("$compiler" run "$input" --entry probe "${input_flags[@]}" --no-store --engine "$engine" 2> "$work/error") \
                    || fail "$mode/$engine ordinary trait value"
                [[ $actual == 42 ]] || fail 'ordinary trait value changed'
                values=$((values + 1))
            done
        done
    done
done
# Exercise the independent oracle's fields, not only its successful specimen.
for mutation in totals status identity span name dependency namespace coherence owner cause; do
    case $mutation in
        totals) expression='s/"checked":5/"checked":4/g';;
        status) expression='s/"status":"checked"/"status":"blocked"/g';;
        identity) expression='s/@5:5/@5:6/g';;
        span) expression='s/"start":128/"start":129/g';;
        name) expression='s/"name":"end"/"name":"changed"/g';;
        dependency) expression='s/"dependencies":\[\]/"dependencies":["hidden"]/g';;
        namespace) expression='s/"namespace":true/"namespace":false/g';;
        coherence) expression='s/"coherence":false/"coherence":true/g';;
        owner) expression='s/"block":10/"block":9/g';;
        cause) expression='s/unsupported construct: unsafe/unsupported construct: changed/g';;
    esac
    sed "$expression" "$work/eligible-on.check" > "$work/mutant"
    ! cmp -s "$work/eligible-on.check" "$work/mutant" || fail "$mutation mutant did not change input"
    status=0
    "$work/verify" "$work/cases/eligible.vva" eligible after "$(<"$work/cases/eligible.vva")" \
        < "$work/mutant" > "$work/output" 2> "$work/verifier-error" || status=$?
    [[ $status != 0 ]] || fail "$mutation oracle mutant survived"
    oracle_mutants=$((oracle_mutants + 1))
done
if [[ -n $witness ]]; then
    for mode in off on; do
        for opt in 0 3; do
            for value_name in "${valid[@]}"; do
                cp "$work/cases/$value_name.vva" "$work/rust.rs"
                printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.rs"
                "$witness" --edition=2021 --crate-name trait_default -Awarnings -C "debug-assertions=$mode" \
                    -C "opt-level=$opt" "$work/rust.rs" -o "$work/rust-bin" > "$work/output" 2> "$work/rust-error" \
                    || fail "Rust valid/$mode/opt$opt"
                actual=$("$work/rust-bin")
                [[ $actual == 42 ]] || fail 'Rust trait default value differs'
                rust_values=$((rust_values + 1))
            done
            cp "$work/cases/wrong_body.vva" "$work/rust.rs"
            printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.rs"
            rm -f "$work/rust-bin"
            status=0
            "$witness" --edition=2021 --crate-name trait_default -Awarnings -C "debug-assertions=$mode" \
                -C "opt-level=$opt" "$work/rust.rs" -o "$work/rust-bin" > "$work/output" 2> "$work/rust-error" || status=$?
            [[ $status != 0 && ! -e $work/rust-bin ]] || fail "Rust accepted wrong default/$mode/opt$opt"
            grep -Fq 'error[E0308]' "$work/rust-error" || fail 'Rust wrong default failed for another reason'
            rust_refusals=$((rust_refusals + 1))
        done
    done
fi
printf 'ok trait default: %s exact inventories, %s refusal routes, %s refused edits, %s source/IR values, %s oracle mutants, %s Rust values, %s Rust type refusals\n' \
    "$inventories" "$refusals" "$edits" "$values" "$oracle_mutants" "$rust_values" "$rust_refusals"
