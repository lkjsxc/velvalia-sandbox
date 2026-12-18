#!/usr/bin/env bash
# Exact recovery facts; the slow interpreter/compiler matrix is witness-only.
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
work=$(mktemp -d "$PWD/target/match-footprint.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for log in error verifier-error internal-error rust-error; do
            [[ ! -s $work/$log ]] || tail -n 25 "$work/$log" >&2
        done
    fi
    if [[ ${VELVALIA_MATCH_KEEP:-0} == 1 ]]; then printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'match-footprint: %s\n' "$*" >&2; exit 1; }
mkdir "$work/cases" "$work/edit"
cp tests/fixtures/match_footprint/*.vva "$work/cases/"
verifier_compiler=${baseline:-$compiler}
"$verifier_compiler" build tests/fixtures/match_footprint_verify.vva --library-dir "$library" --no-store \
    -o "$work/verify" > "$work/verifier-output" 2> "$work/verifier-error" || fail 'independent verifier build'
head -c 32 /dev/urandom > "$work/edit-key"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"probe","source":"{ 0i64 }"}]}' > "$work/edit-request"
inventories=0 refusals=0 values=0 rust_values=0 rust_refusals=0 rust_boundaries=0
for mode in off on; do
    for source in "$work/cases/"*.vva; do
        name=$(basename "$source" .vva)
        [[ $name != valid ]] || continue
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode whole-source refusal"
        "$work/verify" "$source" "$name" after "$(<"$source")" < "$work/error" > "$work/catalog" 2> "$work/verifier-error" \
            || fail "$name/$mode exact owner, extent, footprint or original cause"
        cp "$work/error" "$work/$name-$mode.check"
        primary=$(head -n 1 "$work/error")
        cause=${primary#"$source:"}
        inventories=$((inventories + 1))
        if [[ -n $baseline ]]; then
            status=0
            "$baseline" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
                > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail 'baseline source refusal'
            "$work/verify" "$source" "$name" before "$(<"$source")" < "$work/error" > "$work/catalog-before" 2> "$work/verifier-error" \
                || fail "$name baseline exact inventory"
            cmp "$work/catalog-before" "$work/catalog" || fail 'authored identities, owners or primary causes changed'
        fi
        for engine in native interpreter; do
            status=0
            "$compiler" run "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" \
                --no-store --engine "$engine" > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode/$engine executed refused source"
            grep -Fqx -- "$source:$cause" "$work/error" || fail "execution lost original cause"
            refusals=$((refusals + 1))
        done
        for command in build ir; do
            printf 'unchanged destination\n' > "$work/destination"
            cp "$work/destination" "$work/destination-before"
            status=0
            "$compiler" "$command" "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" \
                --no-store -o "$work/destination" > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode/$command published refused source"
            grep -Fqx -- "$source:$cause" "$work/error" || fail "publication lost original cause"
            cmp "$work/destination-before" "$work/destination" || fail 'refused publication changed destination'
            refusals=$((refusals + 1))
        done
        cp "$source" "$work/edit/main.vva"
        cp "$source" "$work/edit-before"
        for apply in dry-run apply; do
            flags=()
            [[ $apply != dry-run ]] || flags=(--dry-run)
            status=0
            "$compiler" edit main.vva --source-dir "$work/edit" --library-dir "$library" \
                --debug-assertions "$mode" --no-store --store-key "$work/edit-key" --request "$work/edit-request" \
                "${flags[@]}" > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode/$apply edited refused source"
            grep -Fqx -- "main.vva:$cause" "$work/error" || fail "edit lost original cause"
            cmp "$work/edit-before" "$work/edit/main.vva" || fail 'refused edit changed source'
            [[ ! -e $work/edit/.velvalia-edit.pending ]] || fail 'refused edit left pending publication'
            refusals=$((refusals + 1))
        done
    done
    "$compiler" ir "$work/cases/valid.vva" --library-dir "$library" --debug-assertions "$mode" --no-store \
        -o "$work/valid-$mode.vvair" > "$work/output" 2> "$work/error" || fail 'admitted twin IR'
    if [[ -n $baseline ]]; then
        "$baseline" ir "$work/cases/valid.vva" --library-dir "$library" --debug-assertions "$mode" --no-store \
            -o "$work/baseline.vvair" > "$work/output" 2> "$work/error" || fail 'baseline twin IR'
        cmp "$work/baseline.vvair" "$work/valid-$mode.vvair" || fail 'accepted IR changed'
    fi
    for engine in native interpreter; do
        for input in "$work/cases/valid.vva" "$work/valid-$mode.vvair"; do
            input_flags=()
            [[ $input != *.vva ]] || input_flags=(--library-dir "$library" --debug-assertions "$mode")
            value=$("$compiler" run "$input" --entry probe "${input_flags[@]}" \
                --no-store --engine "$engine" 2> "$work/error") || fail 'admitted twin route'
            [[ $value == 42 ]] || fail 'admitted twin value'
            values=$((values + 1))
        done
    done
    if [[ -n $witness ]]; then
        for opt in 0 3; do
            for source in "$work/cases/"*.vva; do
                name=$(basename "$source" .vva)
                cat "$source" > "$work/rust.rs"
                printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.rs"
                status=0
                "$witness" --edition 2021 -Awarnings -C "opt-level=$opt" -C "debug-assertions=$mode" \
                    "$work/rust.rs" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error" || status=$?
                case $name in
                    opaque_expression|opaque_statement|qualified_macro|qualified_intrinsic|unresolved_path|unresolved_local|opaque_guard|opaque_argument|opaque_pattern_use|branch_binding|malformed|nested_parse_error|attribute|opaque_type)
                        [[ $status != 0 && -s $work/rust-error ]] || fail "$name Rust refusal changed"
                        rust_refusals=$((rust_refusals + 1));;
                    *)
                        [[ $status == 0 ]] || fail "$name Rust accepted context changed"
                        [[ $("$work/rust") == 42 ]] || fail "$name Rust context value"
                        if [[ $name == valid ]]; then rust_values=$((rust_values + 1))
                        else rust_boundaries=$((rust_boundaries + 1)); fi;;
                esac
            done
        done
    fi
done
[[ $inventories == 58 && $refusals == 348 && $values == 8 ]] || fail "fixture inventory changed"
mkdir "$work/tree"
cp -a src library "$work/tree/"
sed -i 's/parser.complete_match_footprints();/parser.footprint_checked_completion();/' "$work/tree/src/syntax.vva"
cat tests/fixtures/match_footprint_rollback.vva >> "$work/tree/src/syntax.vva"
sed '/^pub fn main(world: World)/,$d' src/main.vva > "$work/tree/src/match_footprint_main.vva"
cat tests/fixtures/match_footprint_internal.vva >> "$work/tree/src/match_footprint_main.vva"
engines=(native)
# Compiler-in-interpreter replay is deliberately outside the serialized gate.
[[ -z $witness ]] || engines+=(interpreter)
for engine in "${engines[@]}"; do
    "$compiler" run src/match_footprint_main.vva --source-dir "$work/tree" --library-dir "$work/tree/library" \
        --no-store --engine "$engine" > "$work/internal-output" 2> "$work/internal-error" || fail "internal rollback and lexical contexts $engine"
    [[ $(<"$work/internal-output") == 22 ]] || fail 'internal control count'
    printf 'ok match footprint internal: 22 rollback, lexical context and declaration controls (%s)\n' "$engine"
done
printf 'ok match footprint: %s exact inventories, %s source/IR values and %s execution/publication/edit refusals; both configurations\n' "$inventories" "$values" "$refusals"
[[ -z $baseline ]] || printf 'ok match footprint baseline: exact authored identities, owners, causes and accepted IR retained\n'
[[ -z $witness ]] || printf 'ok match footprint Rust: %s values, %s invalid contexts and %s explicit capability/declaration boundaries\n' "$rust_values" "$rust_refusals" "$rust_boundaries"
