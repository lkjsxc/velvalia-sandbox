#!/usr/bin/env bash
# Complete contract facts never authorize execution, publication or checked edits.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -le 2 ]] || { printf 'usage: %s [compiler [rustc]]\n' "$0" >&2; exit 2; }
compiler=$(realpath "${1:-target/velvalia}")
witness=${2:-}
[[ -z $witness ]] || witness=$(command -v "$witness")
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/trait-contract.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for log in error verifier-error rust-error; do
            [[ ! -s $work/$log ]] || tail -n 25 "$work/$log" >&2
        done
    fi
    rm -f -- "$work/edit-key"
    if [[ ${VELVALIA_TRAIT_CONTRACT_KEEP:-0} == 1 ]]; then printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'trait-contract: %s\n' "$*" >&2; exit 1; }
mkdir "$work/cases" "$work/edit"
cp tests/fixtures/trait_contract/*.vva "$work/cases/"
cp tests/fixtures/trait_default/wrong_body.vva "$work/cases/wrong_body.vva"
"$compiler" build tests/fixtures/trait_contract_verify.vva --library-dir "$library" --no-store \
    -o "$work/verify" > "$work/output" 2> "$work/verifier-error" || fail 'independent verifier build'
head -c 32 /dev/urandom > "$work/edit-key"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"probe","source":"{ 0i64 }"}]}' > "$work/edit-request"
cases=(applied blanket blanket_qualified blanket_inherited blanket_poisoned blanket_refused blanket_super blanket_target_poisoned blanket_unknown bound_blanket concrete_competitor method_attributes ambiguity associated builtin_collision constant constant_cycle constant_local_item constant_poisoned contract cycle default_refused hasher helper_refused implementation implementation_duplicate implementation_missing implementation_poisoned implementation_refused import_shadow method_generic nested_owner pattern_shadow qualified restore_scope shadow signature_poisoned super super_poisoned super_refused)
valid=(valid blanket_valid)
inventories=0 refusals=0 edits=0 values=0 applied_controls=0 oracle_mutants=0 rust_values=0 rust_refusals=0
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
applied_item_blocked() {
    local source=$1 library_dir=$2 mode=$3 reason=$4 name=${5:-probe} status=0 catalog cause
    "$compiler" check "$source" --library-dir "$library_dir" --debug-assertions "$mode" --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "$source/$mode source refusal"
    catalog=$(sed -n 's/^VELVALIA_ITEMS //p' "$work/error")
    cause="{\"path\":\"$source\",\"line\":7,\"column\":16,\"code\":\"E_CAPABILITY\",\"message\":\"\`println!\` requires ambient output; help: obtain world.stdout() and call its write(bytes) method\"}"
    [[ $catalog == *"\"name\":\"$name\",\"status\":\"blocked\",\"cause\":$cause,\"reason\":\"$reason\",\"dependencies\":[]}"* ]] \
        || fail "$source/$mode applied item lost its exact boundary"
    applied_controls=$((applied_controls + 1))
}
applied_base="$work/cases/applied.vva"
for provider in alias blanket drop deref caller; do cp "$applied_base" "$work/applied-$provider.vva"; done
cat >> "$work/applied-alias.vva" <<'VVA'
type Alias<T> = T;
impl<T> Alias<T> { fn defaulted(&self, _: u8) -> i64 { 0 } }
VVA
cat >> "$work/applied-blanket.vva" <<'VVA'
impl<T> T { fn defaulted(&self, _: u8) -> i64 { 0 } }
VVA
cat >> "$work/applied-drop.vva" <<'VVA'
impl<T> Drop for T { fn drop(&mut self) {} }
VVA
cat >> "$work/applied-deref.vva" <<'VVA'
impl<T> std::ops::Deref for T {
    type Target = i64;
    fn deref(&self) -> &i64 { panic!("unused competing deref") }
}
VVA
cat >> "$work/applied-caller.vva" <<'VVA'
struct Candidate { value: i64 }
impl Candidate { fn defaulted(&self, _: u8) -> i64 { 0 } }
impl Contract<u8> for Candidate {
    fn required(&self, given: u8) -> i64 { self.value + given as i64 }
}
fn caller(value: &Candidate) -> i64 { probe::<Candidate>(value) }
VVA
sed 's/T: Contract<u8>/T: Contract<u8> + Extra<u8>/' "$applied_base" > "$work/applied-scope.vva"
printf '%s\n' 'trait Extra<U> { fn defaulted(&self, value: U) -> i64; }' >> "$work/applied-scope.vva"
sed 's/self.required(value) + helper()/true/' "$applied_base" > "$work/applied-body.vva"
cp -R "$library" "$work/applied-library"
printf '\n%s\n' 'fn invalid_applied_contract_library_body() -> i64 { true }' >> "$work/applied-library/lib.vva"
applied_type_error='complete context required: nominal replay validation refused: E_TYPE function result type differs: type mismatch: expected i64, found bool; help: make the expression and its declared context use the same type'
for mode in off on; do
    for name in "${cases[@]}"; do
        source="$work/cases/$name.vva"
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode source refusal"
        cat "tests/fixtures/trait_contract/$name.expect" "$work/error" |
            "$work/verify" "$source" "$name" > "$work/catalog" 2> "$work/verifier-error" \
            || fail "$name/$mode exact inventory, spans, causes and dependencies"
        cp "$work/error" "$work/$name-$mode.check"
        primary=$(head -n 1 "$work/error")
        cause=${primary#"$source:"}
        inventories=$((inventories + 1))
        refuse_routes "$source" "$cause" "$mode"
        if [[ $name == contract || $name == implementation ]]; then refuse_edit "$source" "$cause" "$mode"; fi
        cmp "tests/fixtures/trait_contract/$name.vva" "$source" || fail 'specimen changed'
        if [[ $mode == on ]]; then cmp "$work/$name-off.check" "$work/$name-on.check" || fail "$name debug-mode catalog drift"; fi
    done
    for provider in alias blanket drop deref; do
        applied_item_blocked "$work/applied-$provider.vva" "$library" "$mode" \
            'receiver selection or destruction needs a competing implementation'
    done
    applied_item_blocked "$work/applied-scope.vva" "$library" "$mode" \
        'complete context required: nominal replay validation refused: E_TRAIT method is ambiguous between builtin and declared trait contracts'
    applied_item_blocked "$work/applied-body.vva" "$library" "$mode" "$applied_type_error"
    applied_item_blocked "$applied_base" "$work/applied-library" "$mode" "$applied_type_error"
    applied_item_blocked "$work/applied-caller.vva" "$library" "$mode" \
        'complete context required: applied callee needs its concrete implementation closure' caller
    # No recovery is involved here: ordinary typing must reject a wrong default.
    source="$work/cases/wrong_body.vva"
    cause='5:5: E_TYPE function result type differs: type mismatch: expected bool, found i64; help: make the expression and its declared context use the same type'
    status=0
    "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail 'ordinary wrong default accepted'
    grep -Fqx -- "$source:$cause" "$work/error" || fail 'ordinary wrong default lost exact type error'
    ! grep -q '^VELVALIA_ITEMS ' "$work/error" || fail 'ordinary type error became a recovery catalog'
    refuse_routes "$source" "$cause" "$mode"
    for value_name in "${valid[@]}"; do
        source="$work/cases/$value_name.vva"
        "$compiler" ir "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
            -o "$work/valid.vvair" > "$work/output" 2> "$work/error" || fail "$mode ordinary trait IR"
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
for mutation in totals status identity span cause reason dependency; do
    case $mutation in
        totals) expression='s/"checked":3/"checked":4/g';;
        status) expression='s/"status":"checked"/"status":"blocked"/g';;
        identity) expression='s/@3:5/@3:6/g';;
        span) expression='s/"start":52/"start":53/g';;
        cause) expression='s/requires ambient output/requires changed output/g';;
        reason) expression='s/ordinary checked independent function closure/changed closure/g';;
        dependency) expression='s/@5:1/@6:1/g';;
    esac
    sed "$expression" "$work/contract-on.check" > "$work/mutant"
    ! cmp -s "$work/contract-on.check" "$work/mutant" || fail "$mutation mutant did not change input"
    status=0
    cat tests/fixtures/trait_contract/contract.expect "$work/mutant" |
        "$work/verify" "$work/cases/contract.vva" contract > "$work/output" 2> "$work/verifier-error" || status=$?
    [[ $status != 0 ]] || fail "$mutation oracle mutant survived"
    oracle_mutants=$((oracle_mutants + 1))
done
[[ $inventories == 80 && $refusals == 328 && $edits == 8 && $values == 16 && $applied_controls == 16 && $oracle_mutants == 7 ]] \
    || fail 'focused gate totals changed'
if [[ -n $witness ]]; then
    for mode in off on; do
        for opt in 0 3; do
            for value_name in "${valid[@]}"; do
                cp "$work/cases/$value_name.vva" "$work/rust.rs"
                printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.rs"
                "$witness" --edition=2021 --crate-name trait_contract -Awarnings -C "debug-assertions=$mode" \
                    -C "opt-level=$opt" "$work/rust.rs" -o "$work/rust-bin" > "$work/output" 2> "$work/rust-error" \
                    || fail "Rust valid/$mode/opt$opt"
                actual=$("$work/rust-bin")
                [[ $actual == 42 ]] || fail 'Rust trait contract value differs'
                rust_values=$((rust_values + 1))
            done
            cp "$work/cases/wrong_body.vva" "$work/rust.rs"
            printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.rs"
            rm -f "$work/rust-bin"
            status=0
            "$witness" --edition=2021 --crate-name trait_contract -Awarnings -C "debug-assertions=$mode" \
                -C "opt-level=$opt" "$work/rust.rs" -o "$work/rust-bin" > "$work/output" 2> "$work/rust-error" || status=$?
            [[ $status != 0 && ! -e $work/rust-bin ]] || fail "Rust accepted wrong default/$mode/opt$opt"
            grep -Fq 'error[E0308]' "$work/rust-error" || fail 'Rust wrong default failed for another reason'
            rust_refusals=$((rust_refusals + 1))
        done
    done
fi
printf 'ok trait contract: %s exact inventories, %s refusal routes, %s refused edits, %s source/IR values, %s applied controls, %s oracle mutants, %s Rust values, %s Rust type refusals\n' \
    "$inventories" "$refusals" "$edits" "$values" "$applied_controls" "$oracle_mutants" "$rust_values" "$rust_refusals"
