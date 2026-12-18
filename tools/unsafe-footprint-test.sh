#!/usr/bin/env bash
# Unsafe source remains refused; only proved declaration-coherence poison narrows.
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
work=$(mktemp -d "$PWD/target/unsafe-footprint.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for log in error verifier-error internal-error rust-error; do
            [[ ! -s $work/$log ]] || tail -n 25 "$work/$log" >&2
        done
    fi
    rm -f -- "$work/edit-key"
    if [[ ${VELVALIA_UNSAFE_KEEP:-0} == 1 ]]; then printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'unsafe-footprint: %s\n' "$*" >&2; exit 1; }
mkdir "$work/cases" "$work/edit"
cp tests/fixtures/unsafe_footprint/*.vva "$work/cases/"
verifier_compiler=${baseline:-$compiler}
"$verifier_compiler" build tests/fixtures/unsafe_footprint_verify.vva --library-dir "$library" --no-store -o "$work/verify" > "$work/output" 2> "$work/verifier-error" || fail 'independent verifier build'
head -c 32 /dev/urandom > "$work/edit-key"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"probe","source":"{ 0i64 }"}]}' > "$work/edit-request"
cases=(simple mut_binding raw_name method borrow nested_block match_value dereference strings standalone
    opaque_macro implementation attribute typed_binding tuple_binding unsafe_move nested_unsafe generic_macro malformed)
valid=(valid_call valid_shadow)
inventories=0 refusals=0 values=0 oracle_mutants=0
rust_values=0 rust_boundaries=0 rust_refusals=0
refuse_routes() {
    local source=$1 cause=$2 mode=$3 edit_path=${4:-main.vva} status engine command apply
    for engine in native interpreter; do
        status=0
        "$compiler" run "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" \
            --no-store --engine "$engine" > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$(basename "$source")/$mode/$engine executed refused source"
        grep -Fqx -- "$source:$cause" "$work/error" || fail 'execution lost original exact cause'
        ! grep -q '^VELVALIA_ITEMS ' "$work/error" || fail 'partial reporting authorized execution'
        refusals=$((refusals + 1))
    done
    for command in build ir; do
        printf 'unchanged destination\n' > "$work/destination"
        cp "$work/destination" "$work/destination-before"
        status=0
        "$compiler" "$command" "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" \
            --no-store -o "$work/destination" > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$(basename "$source")/$mode/$command published refused source"
        grep -Fqx -- "$source:$cause" "$work/error" || fail 'publication lost original exact cause'
        cmp "$work/destination-before" "$work/destination" || fail 'refusal replaced publication target'
        refusals=$((refusals + 1))
    done
    cp "$source" "$work/edit/main.vva"
    cp "$source" "$work/edit-before"
    for apply in dry-run apply; do
        flags=()
        [[ $apply != dry-run ]] || flags=(--dry-run)
        status=0
        "$compiler" edit main.vva --source-dir "$work/edit" --library-dir "$library" --debug-assertions "$mode" \
            --no-store --store-key "$work/edit-key" --request "$work/edit-request" "${flags[@]}" \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$(basename "$source")/$mode/$apply edited refused source"
        grep -Fqx -- "$edit_path:$cause" "$work/error" || fail 'edit lost original exact cause'
        cmp "$work/edit-before" "$work/edit/main.vva" || fail 'refused edit changed source'
        [[ ! -e $work/edit/.velvalia-edit.pending ]] || fail 'refused edit left pending publication'
        refusals=$((refusals + 1))
    done
}
for mode in off on; do
    for name in "${cases[@]}"; do
        source="$work/cases/$name.vva"
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode source refusal"
        "$work/verify" "$source" "$name" after "$(<"$source")" < "$work/error" > "$work/catalog" 2> "$work/verifier-error" || fail "$name/$mode exact catalog/owner/cause/namespace/coherence"
        cp "$work/error" "$work/$name-$mode.check"
        primary=$(head -n 1 "$work/error")
        cause=${primary#"$source:"}
        inventories=$((inventories + 1))
        if [[ -n $baseline ]]; then
            status=0
            "$baseline" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode baseline refusal"
            "$work/verify" "$source" "$name" before "$(<"$source")" < "$work/error" > "$work/catalog-before" 2> "$work/verifier-error" || fail "$name/$mode baseline exact inventory"
            cmp "$work/catalog-before" "$work/catalog" || fail 'ordinary diagnostics or authored identities/owners changed'
        fi
        refuse_routes "$source" "$cause" "$mode"
        cmp "tests/fixtures/unsafe_footprint/$name.vva" "$source" || fail 'specimen changed'
    done
    for name in "${valid[@]}"; do
        source="$work/cases/$name.vva"
        "$compiler" ir "$source" --library-dir "$library" --debug-assertions "$mode" --no-store -o "$work/valid.vvair" > "$work/output" 2> "$work/error" || fail "$name/$mode existing safe IR"
        if [[ -n $baseline ]]; then
            "$baseline" ir "$source" --library-dir "$library" --debug-assertions "$mode" --no-store -o "$work/baseline.vvair" > "$work/output" 2> "$work/error" || fail "$name baseline IR"
            cmp "$work/baseline.vvair" "$work/valid.vvair" || fail 'existing safe IR changed'
        fi
        for engine in native interpreter; do
            for input in "$source" "$work/valid.vvair"; do
                input_flags=()
                [[ $input != *.vva ]] || input_flags=(--library-dir "$library" --debug-assertions "$mode")
                actual=$("$compiler" run "$input" --entry probe "${input_flags[@]}" --no-store --engine "$engine" 2> "$work/error") || fail "$name/$mode/$engine value route"
                [[ $actual == 42 ]] || fail "$name existing value changed"
                values=$((values + 1))
            done
        done
    done
done
for mutation in namespace coherence names owner cause; do
    case $mutation in
        namespace) expression='s/"namespace":true/"namespace":false/g';;
        coherence) expression='s/"coherence":false/"coherence":true/g';;
        names) expression='s/"names":\[\]/"names":["hidden"]/g';;
        owner) expression='s/"owner":{"kind":"block","scope":0,"block":1}/"owner":{"kind":"block","scope":0,"block":0}/g';;
        cause) expression='s/unsupported construct: unsafe/unsupported construct: changed/g';;
    esac
    sed "$expression" "$work/simple-on.check" > "$work/mutant"
    ! cmp -s "$work/simple-on.check" "$work/mutant" || fail "$mutation mutant did not change input"
    if "$work/verify" "$work/cases/simple.vva" simple after "$(<"$work/cases/simple.vva")" < "$work/mutant" > "$work/output" 2> "$work/verifier-error"; then fail "$mutation oracle mutant accepted"; fi
    [[ ! -s $work/output ]] || fail 'failed oracle published verification'
    oracle_mutants=$((oracle_mutants + 1))
done
sed 's/"coherence":true/"coherence":false/g' "$work/opaque_macro-on.check" > "$work/mutant"
if "$work/verify" "$work/cases/opaque_macro.vva" opaque_macro after "$(<"$work/cases/opaque_macro.vva")" < "$work/mutant" > "$work/output" 2> "$work/verifier-error"; then fail 'opaque producer coherence mutant accepted'; fi
oracle_mutants=$((oracle_mutants + 1))
: > "$work/verifier-error"
[[ $inventories == 38 && $refusals == 228 && $values == 16 && $oracle_mutants == 6 ]] || fail 'fixture inventory changed'
mkdir "$work/tree"
cp -a src library "$work/tree/"
cat tests/fixtures/unsafe_footprint_predicate.vva >> "$work/tree/src/syntax.vva"
sed '/^pub fn main(world: World)/,$d' src/main.vva > "$work/tree/src/unsafe_footprint_main.vva"
cat tests/fixtures/unsafe_footprint_internal.vva >> "$work/tree/src/unsafe_footprint_main.vva"
engines=(native)
# Compiler-in-interpreter and the independent Rust matrix stay outside check.sh.
[[ -z $witness ]] || engines+=(interpreter)
for engine in "${engines[@]}"; do
    "$compiler" run src/unsafe_footprint_main.vva --source-dir "$work/tree" --library-dir "$work/tree/library" --no-store --engine "$engine" > "$work/internal-output" 2> "$work/internal-error" || fail "internal token/state/coherence controls $engine"
    [[ $(<"$work/internal-output") == 304 ]] || fail "internal control count $engine: $(<"$work/internal-output")"
    printf 'ok unsafe footprint internal: 304 token, rollback and causal-coherence controls (%s)\n' "$engine"
done
printf 'ok unsafe footprints: %s exact inventories, %s safe source/IR values, %s retained execution/publication/edit refusals and %s oracle mutants\n' "$inventories" "$values" "$refusals" "$oracle_mutants"
[[ -z $baseline ]] || printf 'ok unsafe footprint baseline: exact primary diagnostics, authored IDs/owners/spans/names and safe IR retained\n'
if [[ -n $witness ]]; then
    for mode in off on; do
        for opt in 0 3; do
            for name in "${cases[@]}" "${valid[@]}"; do
                source="$work/cases/$name.vva"
                cp "$source" "$work/rust.rs"
                printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.rs"
                status=0
                "$witness" --edition=2021 --crate-name unsafe_footprint -Awarnings -C "debug-assertions=$mode" -C "opt-level=$opt" "$work/rust.rs" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error" || status=$?
                case $name in
                    opaque_macro|unsafe_move|generic_macro|malformed)
                        [[ $status != 0 && -s $work/rust-error ]] || fail "$name Rust refusal changed"
                        rust_refusals=$((rust_refusals + 1));;
                    *)
                        [[ $status == 0 ]] || fail "$name Rust context changed"
                        [[ $("$work/rust") == 42 ]] || fail "$name Rust safe value changed"
                        case $name in
                            valid_*) rust_values=$((rust_values + 1));;
                            *) rust_boundaries=$((rust_boundaries + 1));;
                        esac;;
                esac
            done
        done
    done
    [[ $rust_values == 8 && $rust_boundaries == 60 && $rust_refusals == 16 ]] || fail 'Rust fixture inventory changed'
    printf 'ok unsafe footprint Rust: %s safe values, %s explicit unsafe/context boundaries and %s invalid contexts; opt0/opt3 and both configurations\n' "$rust_values" "$rust_boundaries" "$rust_refusals"
fi
