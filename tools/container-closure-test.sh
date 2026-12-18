#!/usr/bin/env bash
# Complete container closures supply item facts, never whole-source authority.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -le 2 ]] || { printf 'usage: %s [compiler [rustc]]\n' "$0" >&2; exit 2; }
compiler=$(realpath "${1:-target/velvalia}")
witness=${2:-}
[[ -z $witness ]] || witness=$(command -v "$witness")
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/container-closure.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for log in error verifier-error rust-error; do
            [[ ! -s $work/$log ]] || tail -n 20 "$work/$log" >&2
        done
    fi
    rm -f -- "$work/edit-key"
    if [[ ${VELVALIA_CONTAINER_CLOSURE_KEEP:-0} == 1 ]]; then printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'container-closure: %s\n' "$*" >&2; exit 1; }
mkdir "$work/cases" "$work/valid" "$work/edit"
cp tests/fixtures/container_closure/*.vva "$work/cases/"
"$compiler" build tests/fixtures/partial_nominal_derive_verify.vva --library-dir "$library" --no-store \
    -o "$work/verify" > "$work/output" 2> "$work/verifier-error" || fail 'independent verifier build'
head -c 32 /dev/urandom > "$work/edit-key"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"probe","source":"{ 0i64 }"}]}' > "$work/edit-request"
cases=(alias borrowed_element boxed competing_from enum_fields helper_competitor opaque_constructor opaque_drop opaque_local opaque_return_local opaque_scalar_method opaque_temporary poisoned_element refused_impl refused_matching refused_producer shadow_std shadow_trait source_vec source_vec_unknown string struct_fields unknown_element)
valid=(string struct_fields enum_fields alias boxed source_vec)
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
        cat "tests/fixtures/container_closure/$name.expect" "$work/error" |
            "$work/verify" "$source" "$name" "$library" > "$work/catalog" 2> "$work/verifier-error" \
            || fail "$name/$mode identity, extent, status, cause or dependency inventory"
        cp "$work/error" "$work/$name-$mode.check"
        primary=$(head -n 1 "$work/error")
        inventories=$((inventories + 1))
        refuse_routes "$source" "$primary" "$mode"
        if [[ $name == string || $name == struct_fields ]]; then refuse_edit "$source" "$primary" "$mode"; fi
        cmp "tests/fixtures/container_closure/$name.vva" "$source" || fail 'specimen changed'
        if [[ $mode == on ]]; then cmp "$work/$name-off.check" "$work/$name-on.check" || fail "$name debug-mode catalog drift"; fi
    done
    for name in "${valid[@]}"; do
        source="$work/valid/$name.vva"
        "$compiler" ir "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" --no-store \
            -o "$work/valid.vvair" > "$work/output" 2> "$work/error" || fail "$name/$mode ordinary container IR"
        for engine in native interpreter; do
            for input in "$source" "$work/valid.vvair"; do
                input_flags=()
                [[ $input != *.vva ]] || input_flags=(--library-dir "$library" --debug-assertions "$mode")
                actual=$("$compiler" run "$input" --entry probe "${input_flags[@]}" --no-store --engine "$engine" 2> "$work/error") \
                    || fail "$name/$mode/$engine ordinary container value"
                [[ $actual == 42 ]] || fail "$name ordinary container value changed: $actual"
                values=$((values + 1))
            done
        done
    done
done
# Each mutant changes an independently checked report property.
for mutation in totals status identity span cause reason dependency; do
    case $mutation in
        totals) expression='s/"checked":2/"checked":3/g';;
        status) expression='s/"status":"checked"/"status":"blocked"/g';;
        identity) expression='s/@1:1/@1:2/g';;
        span) expression='s/"start":[0-9][0-9]*/"start":0/g';;
        cause) expression='s/requires ambient output/requires changed output/g';;
        reason) expression='s/ordinary checked independent function closure/changed closure/g';;
        dependency) expression='s/"dependencies":\["[^"]*"/"dependencies":["absent-dependency"/g';;
    esac
    sed "$expression" "$work/string-on.check" > "$work/mutant"
    ! cmp -s "$work/string-on.check" "$work/mutant" || fail "$mutation mutant did not change input"
    status=0
    cat tests/fixtures/container_closure/string.expect "$work/mutant" |
        "$work/verify" "${work}/cases/string.vva" string "$library" > "$work/output" 2> "$work/verifier-error" || status=$?
    [[ $status != 0 ]] || fail "$mutation oracle mutant survived"
    oracle_mutants=$((oracle_mutants + 1))
done
[[ $inventories == 46 && $refusals == 184 && $edits == 8 && $values == 48 && $oracle_mutants == 7 ]] \
    || fail 'focused gate totals changed'
# Loaded library bytes remain ordinary source, including fields and helper bodies.
library_inventories=0 library_refusals=0
for mutation in field body; do
    cp -R "$library" "$work/library-$mutation"
    if [[ $mutation == field ]]; then
        sed '0,/bytes: Vec<u8>/s/bytes: Vec<u8>/bytes: Vec<Missing>/' "$library/string.vva" > "$work/library-$mutation/string.vva"
    else
        sed 's/        String::from_str(value)/        let wrong: i64 = false; String::from_str(value)/' "$library/string.vva" > "$work/library-$mutation/string.vva"
    fi
    ! cmp -s "$library/string.vva" "$work/library-$mutation/string.vva" || fail "$mutation library mutant did not change source"
    for mode in off on; do
        status=0
        "$compiler" check "$work/cases/string.vva" --library-dir "$work/library-$mutation" --debug-assertions "$mode" --no-store \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$mutation library supplied checked source"
        cat tests/fixtures/container_closure/library_refused.expect "$work/error" | \
            "$work/verify" "$work/cases/string.vva" "$mutation-library" "$work/library-$mutation" \
            > "$work/catalog" 2> "$work/verifier-error" || fail "$mutation library escaped ordinary validation"
        library_inventories=$((library_inventories + 1))
        for engine in native interpreter; do
            status=0
            "$compiler" run "$work/valid/string.vva" --entry probe --library-dir "$work/library-$mutation" \
                --debug-assertions "$mode" --no-store --engine "$engine" > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$mutation library executed through $engine/$mode"
            library_refusals=$((library_refusals + 1))
        done
    done
done
[[ $library_inventories == 4 && $library_refusals == 8 ]] || fail 'library validation totals changed'
# The foreign String extension refuses. Scalar receiver ranking and cleanup
# still have before/after values that bound the open-provider proof.
provider_controls=0
for mode in off on; do
    for engine in native interpreter; do
        for pair in default_before:0 default_after:refuse scalar_before:9 scalar_after:99 drop_before:9 drop_after:trap; do
            name=${pair%:*}; expected=${pair#*:}; status=0
            "$compiler" run "tests/fixtures/container_closure_controls/$name.vva" --entry probe --library-dir "$library" \
                --debug-assertions "$mode" --no-store --engine "$engine" > "$work/output" 2> "$work/error" || status=$?
            if [[ $expected == refuse ]]; then
                [[ $status == 1 && ! -s $work/output ]] || fail 'foreign inherent implementation executed'
                grep -Fq "default_after.vva:2:1: E_TRAIT inherent implementations require the type's defining crate" "$work/error" \
                    || fail 'foreign inherent implementation refused for another reason'
            elif [[ $expected == trap ]]; then
                [[ $status != 0 && ! -s $work/output ]] || fail 'omitted destructor control did not trap'
                grep -q 'R0002.*division by zero' "$work/error" || fail 'destructor control failed for another reason'
            else
                [[ $status == 0 && $(cat "$work/output") == "$expected" ]] || fail "$name/$mode/$engine provider control"
            fi
            provider_controls=$((provider_controls + 1))
        done
    done
done
[[ $provider_controls == 24 ]] || fail 'provider control totals changed'
# A valid new library body can still introduce a provider-dependent scalar method.
cp -R "$library" "$work/library-scalar"
awk '{ if ($0 == "        String::from_str(value)") print "        let n = 8i64; let r = &n; let _ = r.wrapping_add(1i64); String::from_str(value)"; else print }' \
    "$library/string.vva" > "$work/library-scalar/string.vva"
! cmp -s "$library/string.vva" "$work/library-scalar/string.vva" || fail 'scalar library mutation absent'
audit_controls=0
for mode in off on; do
    status=0
    "$compiler" check "$work/cases/opaque_constructor.vva" --library-dir "$work/library-scalar" \
        --debug-assertions "$mode" --no-store > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail 'open scalar member supplied checked source'
    cat tests/fixtures/container_closure/library_open_scalar.expect "$work/error" | \
        "$work/verify" "$work/cases/opaque_constructor.vva" scalar-library "$work/library-scalar" \
        > "$work/catalog" 2> "$work/verifier-error" || fail 'scalar member escaped fixed-provider validation'
    audit_controls=$((audit_controls + 1))
    for engine in native interpreter; do
        actual=$("$compiler" run "$work/valid/string.vva" --entry probe --library-dir "$work/library-scalar" \
            --debug-assertions "$mode" --no-store --engine "$engine" 2> "$work/error") \
            || fail 'scalar audit mutant is not ordinary valid source'
        [[ $actual == 42 ]] || fail 'scalar audit mutant changed the control value'
        audit_controls=$((audit_controls + 1))
    done
done
[[ $audit_controls == 6 ]] || fail 'audit control totals changed'
# A nominal reached only inside loaded library bodies still retains known source providers.
cp -R "$library" "$work/library-hidden-helper"
awk '
$0 == "pub fn append_bytes(target: &mut Vec<u8>, source: &[u8]) {" {
    print "pub struct ByteAppender {}";
    print "";
    print "impl ByteAppender {";
    print "    pub fn append(target: &mut Vec<u8>, source: &[u8]) {";
    helper = 1; starts++; next;
}
helper && $0 == "}" {
    print "    }";
    print "}";
    print "";
    print "pub fn append_bytes(target: &mut Vec<u8>, source: &[u8]) {";
    print "    ByteAppender::append(target, source);";
    print "}";
    helper = 0; ends++; next;
}
helper { print "    " $0; next; }
{ print; }
END { if (starts != 1 || ends != 1 || helper) exit 1; }
' "$library/bytes.vva" > "$work/library-hidden-helper/bytes.vva" || fail 'hidden helper library mutation extent'
! cmp -s "$library/bytes.vva" "$work/library-hidden-helper/bytes.vva" || fail 'hidden helper library mutation absent'
cp tests/fixtures/container_closure_controls/hidden_helper.vva "$work/cases/hidden_helper.vva"
hidden_helper_inventories=0 hidden_helper_values=0
for mode in off on; do
    status=0
    "$compiler" check "$work/cases/hidden_helper.vva" --library-dir "$work/library-hidden-helper" \
        --debug-assertions "$mode" --no-store > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail 'known hidden helper supplied checked source'
    cat tests/fixtures/container_closure_controls/hidden_helper.expect "$work/error" | \
        "$work/verify" "$work/cases/hidden_helper.vva" hidden-helper "$work/library-hidden-helper" \
        > "$work/catalog" 2> "$work/verifier-error" || fail 'known hidden helper escaped its source provider boundary'
    cp "$work/error" "$work/hidden-helper-$mode.check"
    hidden_helper_inventories=$((hidden_helper_inventories + 1))
    for engine in native interpreter; do
        actual=$("$compiler" run "$work/valid/string.vva" --entry probe --library-dir "$work/library-hidden-helper" \
            --debug-assertions "$mode" --no-store --engine "$engine" 2> "$work/error") \
            || fail 'hidden helper mutation is not ordinary valid source'
        [[ $actual == 42 ]] || fail 'hidden helper mutation changed the control value'
        hidden_helper_values=$((hidden_helper_values + 1))
    done
done
cmp "$work/hidden-helper-off.check" "$work/hidden-helper-on.check" || fail 'hidden helper debug-mode catalog drift'
[[ $hidden_helper_inventories == 2 && $hidden_helper_values == 4 ]] || fail 'hidden helper control totals changed'
printf 'ok hidden library helper: %s inventories, %s ordinary values\n' "$hidden_helper_inventories" "$hidden_helper_values"

# A source-owned container retains a refused destructor in another module.
# Keep this separate from the existing loaded String destructor controls.
source_drop_checks=0 source_drop_values=0 source_drop_traps=0 source_drop_inventories=0 source_drop_refusals=0
for name in source_drop_before source_drop_after source_drop_hidden; do
    cp "tests/fixtures/container_closure_controls/$name.vva" "$work/cases/$name.vva"
done
for mode in off on; do
    for name in source_drop_before source_drop_after; do
        source="$work/cases/$name.vva"
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
            > "$work/output" 2> "$work/error" || fail "$name/$mode ordinary whole-source checking"
        [[ ! -s $work/output && ! -s $work/error ]] || fail "$name/$mode whole-source checking was not silent"
        source_drop_checks=$((source_drop_checks + 1))
        for engine in native interpreter; do
            status=0
            "$compiler" run "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" \
                --no-store --engine "$engine" > "$work/output" 2> "$work/error" || status=$?
            if [[ $name == source_drop_before ]]; then
                [[ $status == 0 && $(cat "$work/output") == 42 && ! -s $work/error ]] \
                    || fail "$name/$mode/$engine source-container control"
                source_drop_values=$((source_drop_values + 1))
            else
                [[ $status != 0 && ! -s $work/output ]] || fail "$name/$mode/$engine destructor did not trap"
                grep -q 'R0002.*division by zero' "$work/error" || fail 'source destructor failed for another reason'
                source_drop_traps=$((source_drop_traps + 1))
            fi
        done
    done
    source="$work/cases/source_drop_hidden.vva"
    status=0
    "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "$mode hidden source destructor did not refuse"
    cat tests/fixtures/container_closure_controls/source_drop_hidden.expect "$work/error" |
        "$work/verify" "$source" source-drop "$library" > "$work/catalog" 2> "$work/verifier-error" \
        || fail "$mode hidden source destructor identity, extent, status, cause or dependency inventory"
    grep -Fq '"module":"provider","start":172,"end":264,"namespace":true,"coherence":false,"names":[]' "$work/error" \
        || fail "$mode hidden source destructor tombstone changed"
    grep -Fq '"owner":{"kind":"block","scope":3,"block":0}' "$work/error" \
        || fail "$mode hidden source destructor lexical owner changed"
    primary="$source:8:13: E_UNSUPPORTED unsupported construct: unsafe"
    [[ $(head -n 1 "$work/error") == "$primary" ]] || fail "$mode hidden source destructor cause changed"
    cp "$work/error" "$work/source-drop-$mode.check"
    source_drop_inventories=$((source_drop_inventories + 1))
    for engine in native interpreter; do
        status=0
        "$compiler" run "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" \
            --no-store --engine "$engine" > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$mode/$engine executed the refused source destructor"
        grep -Fqx -- "$primary" "$work/error" || fail "$mode/$engine lost the exact destructor refusal"
        ! grep -q '^VELVALIA_ITEMS ' "$work/error" || fail "$mode/$engine partial destructor facts escaped through execution"
        source_drop_refusals=$((source_drop_refusals + 1))
    done
done
cmp "$work/source-drop-off.check" "$work/source-drop-on.check" || fail 'source destructor debug-mode catalog drift'
[[ $source_drop_checks == 4 && $source_drop_values == 4 && $source_drop_traps == 4 \
    && $source_drop_inventories == 2 && $source_drop_refusals == 4 ]] || fail 'source destructor control totals changed'
printf 'ok hidden source destructor: %s whole checks, %s values, %s traps, %s inventories, %s execution refusals\n' \
    "$source_drop_checks" "$source_drop_values" "$source_drop_traps" "$source_drop_inventories" "$source_drop_refusals"

# A complete unrelated implementation of a generic library nominal is disjoint.
unrelated_option_inventories=0 unrelated_option_values=0
for name in unrelated_option_whole unrelated_option_partial; do
    cp "tests/fixtures/container_closure_controls/$name.vva" "$work/cases/$name.vva"
done
for mode in off on; do
    source="$work/cases/unrelated_option_partial.vva"
    status=0
    "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "$mode unrelated generic nominal source refusal"
    cat tests/fixtures/container_closure_controls/unrelated_option_partial.expect "$work/error" |
        "$work/verify" "$source" unrelated-option "$library" > "$work/catalog" 2> "$work/verifier-error" \
        || fail "$mode unrelated generic nominal blocked the independent String closure"
    cp "$work/error" "$work/unrelated-option-$mode.check"
    unrelated_option_inventories=$((unrelated_option_inventories + 1))
    for engine in native interpreter; do
        "$compiler" run "$work/cases/unrelated_option_whole.vva" --entry probe --library-dir "$library" \
            --debug-assertions "$mode" --no-store --engine "$engine" > "$work/output" 2> "$work/error" \
            || fail "$mode/$engine unrelated generic nominal is not ordinary valid source"
        [[ $(cat "$work/output") == 42 && ! -s $work/error ]] || fail "$mode/$engine unrelated generic nominal control value"
        unrelated_option_values=$((unrelated_option_values + 1))
    done
done
cmp "$work/unrelated-option-off.check" "$work/unrelated-option-on.check" || fail 'unrelated generic nominal debug-mode catalog drift'
[[ $unrelated_option_inventories == 2 && $unrelated_option_values == 4 ]] || fail 'unrelated generic nominal totals changed'
printf 'ok unrelated generic nominal: %s inventories, %s ordinary values\n' "$unrelated_option_inventories" "$unrelated_option_values"

# An omitted generic library provider itself requires the fixed-dispatch audit.
# This source has only a known println refusal, with no unknown producer.
cp tests/fixtures/container_closure_controls/unrelated_option_audit.vva "$work/cases/unrelated_option_audit.vva"
unrelated_option_audits=0
[[ -d $work/library-scalar ]] || fail 'generic-provider audit requires the ordinary-valid scalar library control'
for mode in off on; do
    source="$work/cases/unrelated_option_audit.vva"
    status=0
    "$compiler" check "$source" --library-dir "$work/library-scalar" --debug-assertions "$mode" --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "$mode generic-provider audit source refusal"
    cat tests/fixtures/container_closure_controls/unrelated_option_audit.expect "$work/error" |
        "$work/verify" "$source" unrelated-option-audit "$work/library-scalar" > "$work/catalog" 2> "$work/verifier-error" \
        || fail "$mode omitted generic library provider escaped fixed-dispatch audit"
    grep -Fq '"namespace":false,"coherence":false,"names":[]' "$work/error" \
        || fail "$mode generic-provider audit acquired an unrelated coherence poison"
    ! grep -Fq '"coherence":true' "$work/error" || fail "$mode generic-provider audit acquired an unknown producer"
    cp "$work/error" "$work/unrelated-option-audit-$mode.check"
    unrelated_option_audits=$((unrelated_option_audits + 1))
done
cmp "$work/unrelated-option-audit-off.check" "$work/unrelated-option-audit-on.check" || fail 'generic-provider audit debug-mode catalog drift'
[[ $unrelated_option_audits == 2 ]] || fail 'generic-provider audit totals changed'
printf 'ok omitted generic library provider audit: %s inventories\n' "$unrelated_option_audits"

# Required by-value receiver, hidden trait scope and untyped scalar-overload controls.
# Complete slice/String non-changing matrices remain available in the optional witness.
byvalue_values=0 byvalue_inventories=0
for mode in off on; do
    for engine in native interpreter; do
        for pair in vec_before:1 vec_same:1 vec_glob:1 scalar_before:9 scalar_same:99 scalar_glob:99 vec_overload_u16:1 literal_trait_before:8 literal_inherent_after:16; do
            name=${pair%:*}; expected=${pair#*:}
            actual=$("$compiler" run "tests/fixtures/container_closure_controls/byvalue_$name.vva" --entry probe \
                --library-dir "$library" --debug-assertions "$mode" --no-store --engine "$engine" 2> "$work/error") \
                || fail "$name/$mode/$engine by-value ordinary control"
            [[ $actual == "$expected" && ! -s $work/error ]] || fail "$name/$mode/$engine by-value result changed"
            byvalue_values=$((byvalue_values + 1))
        done
    done
    for name in hidden_vec_same hidden_vec_glob hidden_slice_same hidden_slice_glob hidden_string_same hidden_string_glob hidden_scalar_same hidden_scalar_glob hidden_overload_same hidden_overload_glob hidden_overload_foreign; do
        source="$work/cases/byvalue_$name.vva"
        cp "tests/fixtures/container_closure_controls/byvalue_$name.vva" "$source"
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode hidden provider supplied whole source"
        cat "tests/fixtures/container_closure_controls/byvalue_$name.expect" "$work/error" | \
            "$work/verify" "$source" "byvalue-$name" "$library" > "$work/catalog" 2> "$work/verifier-error" \
            || fail "$name/$mode hidden provider escaped its independent inventory"
        cp "$work/error" "$work/byvalue-$name-$mode.check"
        if [[ $mode == on ]]; then cmp "$work/byvalue-$name-off.check" "$work/byvalue-$name-on.check" || fail "$name debug-mode catalog drift"; fi
        byvalue_inventories=$((byvalue_inventories + 1))
    done
done
[[ $byvalue_values == 36 && $byvalue_inventories == 22 ]] || fail 'by-value control totals changed'
printf 'ok by-value providers: %s ordinary values, %s hidden inventories\n' "$byvalue_values" "$byvalue_inventories"
byvalue_witness_values=0
if [[ -n $witness ]]; then
    for mode in off on; do
        for engine in native interpreter; do
            for name in slice_before slice_same slice_glob string_before string_same string_glob; do
                actual=$("$compiler" run "tests/fixtures/container_closure_controls/byvalue_$name.vva" --entry probe \
                    --library-dir "$library" --debug-assertions "$mode" --no-store --engine "$engine" 2> "$work/error") \
                    || fail "$name/$mode/$engine optional by-value ordinary control"
                [[ $actual == 3 && ! -s $work/error ]] || fail "$name/$mode/$engine optional by-value result changed"
                byvalue_witness_values=$((byvalue_witness_values + 1))
            done
        done
    done
    [[ $byvalue_witness_values == 24 ]] || fail 'optional by-value control totals changed'
    printf 'ok optional by-value providers: %s ordinary values\n' "$byvalue_witness_values"
fi

# Alias substitution admits local extensions and refuses a foreign String extension.
alias_provider_values=0 alias_provider_refusals=0 alias_provider_inventories=0
cp tests/fixtures/container_closure_controls/alias_provider_hidden.vva "$work/cases/alias_provider_hidden.vva"
for mode in off on; do
    for engine in native interpreter; do
        actual=$("$compiler" run tests/fixtures/container_closure_controls/alias_provider_accepted.vva --entry probe \
            --library-dir "$library" --debug-assertions "$mode" --no-store --engine "$engine" 2> "$work/error") \
            || fail 'ordinary alias-target implementation refused'
        [[ $actual == 7 && ! -s $work/error ]] || fail 'ordinary alias-target member selected incorrectly'
        alias_provider_values=$((alias_provider_values + 1))
    done
    source=tests/fixtures/container_closure_controls/alias_provider_overlap.vva
    printf "%s:2:1: E_TRAIT inherent implementations require the type's defining crate\n%s:1:1: E_BLOCKED remaining semantic analysis: declaration resolution failed; dependent definition and IR analysis was not attempted\n" \
        "$source" "$source" > "$work/alias-provider-overlap.expected"
    for engine in check native interpreter; do
        command=check; flags=()
        [[ $engine == check ]] || { command=run; flags=(--engine "$engine"); }
        status=0
        "$compiler" "$command" "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" --no-store "${flags[@]}" \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail 'ordinary alias-target competitor was erased'
        cmp "$work/alias-provider-overlap.expected" "$work/error" || fail 'foreign alias impl did not refuse at its header'
        alias_provider_refusals=$((alias_provider_refusals + 1))
    done
    source="$work/cases/alias_provider_hidden.vva"
    status=0
    "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail 'hidden alias provider supplied checked whole source'
    cat tests/fixtures/container_closure_controls/alias_provider_hidden.expect "$work/error" | \
        "$work/verify" "$source" alias-provider "$library" > "$work/catalog" 2> "$work/verifier-error" \
        || fail 'known applied alias provider escaped its source boundary'
    cp "$work/error" "$work/alias-provider-$mode.check"
    alias_provider_inventories=$((alias_provider_inventories + 1))
done
cmp "$work/alias-provider-off.check" "$work/alias-provider-on.check" || fail 'alias provider debug-mode catalog drift'
[[ $alias_provider_values == 4 && $alias_provider_refusals == 6 && $alias_provider_inventories == 2 ]] || fail 'alias provider control totals changed'
printf 'ok alias providers: %s ordinary values, %s header refusals, %s blocked inventories\n' "$alias_provider_values" "$alias_provider_refusals" "$alias_provider_inventories"

# A generic nominal declaration keeps its inherent members. A type parameter
# alone cannot own an inherent implementation.
generic_provider_values=0 generic_provider_refusals=0 generic_provider_inventories=0
cp tests/fixtures/container_closure_controls/generic_provider_hidden.vva "$work/cases/generic_provider_hidden.vva"
for mode in off on; do
    for engine in native interpreter; do
        actual=$("$compiler" run tests/fixtures/container_closure_controls/generic_provider_accepted.vva --entry probe \
            --library-dir "$library" --debug-assertions "$mode" --no-store --engine "$engine" 2> "$work/error") \
            || fail 'ordinary generic-target implementation refused'
        [[ $actual == 7 && ! -s $work/error ]] || fail 'ordinary generic-target member selected incorrectly'
        generic_provider_values=$((generic_provider_values + 1))
    done
    source=tests/fixtures/container_closure_controls/generic_provider_overlap.vva
    printf '%s:1:1: E_TRAIT inherent implementation target must be a nominal type\n%s:1:1: E_BLOCKED remaining semantic analysis: declaration resolution failed; dependent definition and IR analysis was not attempted\n' \
        "$source" "$source" > "$work/generic-provider-overlap.expected"
    for engine in check native interpreter; do
        command=check; flags=()
        [[ $engine == check ]] || { command=run; flags=(--engine "$engine"); }
        status=0
        "$compiler" "$command" "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" --no-store "${flags[@]}" \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail 'ordinary generic-target competitor was erased'
        cmp "$work/generic-provider-overlap.expected" "$work/error" || fail 'nonnominal impl did not refuse at its header'
        generic_provider_refusals=$((generic_provider_refusals + 1))
    done
    source="$work/cases/generic_provider_hidden.vva"
    status=0
    "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail 'hidden generic provider supplied checked whole source'
    cat tests/fixtures/container_closure_controls/generic_provider_hidden.expect "$work/error" | \
        "$work/verify" "$source" generic-provider "$library" > "$work/catalog" 2> "$work/verifier-error" \
        || fail 'known applied generic provider escaped its source boundary'
    cp "$work/error" "$work/generic-provider-$mode.check"
    generic_provider_inventories=$((generic_provider_inventories + 1))
done
cmp "$work/generic-provider-off.check" "$work/generic-provider-on.check" || fail 'generic provider debug-mode catalog drift'
[[ $generic_provider_values == 4 && $generic_provider_refusals == 6 && $generic_provider_inventories == 2 ]] || fail 'generic provider control totals changed'
printf 'ok generic providers: %s ordinary values, %s header refusals, %s blocked inventories\n' "$generic_provider_values" "$generic_provider_refusals" "$generic_provider_inventories"

# A named generic receiver in a poisoned owner module is not a blanket T receiver.
cp tests/fixtures/container_closure_controls/named_generic_poisoned.vva "$work/cases/named_generic_poisoned.vva"
named_generic_inventories=0
for mode in off on; do
    source="$work/cases/named_generic_poisoned.vva"
    status=0
    "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "$mode named generic source refusal"
    cat tests/fixtures/container_closure_controls/named_generic_poisoned.expect "$work/error" | \
        "$work/verify" "$source" named-generic "$library" > "$work/catalog" 2> "$work/verifier-error" \
        || fail "$mode named generic receiver masqueraded as an unresolved blanket provider"
    grep -Fq '"kind":"dependent import"' "$work/error" || fail "$mode named owner lost glob poison"
    grep -Fq '"module":"owners"' "$work/error" || fail "$mode named owner poison lost its module"
    grep -Fq '"namespace":true,"coherence":false,"names":[]' "$work/error" || fail "$mode named owner glob poison flags changed"
    cp "$work/error" "$work/named-generic-$mode.check"
    named_generic_inventories=$((named_generic_inventories + 1))
done
cmp "$work/named-generic-off.check" "$work/named-generic-on.check" || fail 'named generic debug-mode catalog drift'
[[ $named_generic_inventories == 2 ]] || fail 'named generic control totals changed'
printf 'ok named generic owner: %s independent String inventories\n' "$named_generic_inventories"

for mode in off on; do
    for name in text_receiver text_receiver_competing text_receiver_drop; do
        source="$work/cases/$name.vva"
        cp "tests/fixtures/container_closure_controls/$name.vva" "$source"
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode text receiver supplied whole source"
        cat "tests/fixtures/container_closure_controls/$name.expect" "$work/error" | \
            "$work/verify" "$source" "$name" "$library" > "$work/catalog" 2> "$work/verifier-error" \
            || fail "$name/$mode text receiver inventory"
        cp "$work/error" "$work/$name-$mode.check"
        if [[ $mode == on ]]; then cmp "$work/$name-off.check" "$work/$name-on.check" || fail "$name text receiver catalog drift"; fi
    done
done
printf 'ok text receiver: six inventories of fixed conversion, competing constructor and owned cleanup\n'

if [[ -n $witness ]]; then
    for mode in off on; do
        for opt in 0 3; do
            for name in "${valid[@]}"; do
                cp "$work/valid/$name.vva" "$work/rust.rs"
                printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.rs"
                "$witness" --edition=2021 --crate-name container_closure -Awarnings -C "debug-assertions=$mode" \
                    -C "opt-level=$opt" "$work/rust.rs" -o "$work/rust-bin" > "$work/output" 2> "$work/rust-error" \
                    || fail "Rust $name/$mode/opt$opt"
                actual=$("$work/rust-bin")
                [[ $actual == 42 ]] || fail "Rust $name value differs"
                rust_values=$((rust_values + 1))
            done
            for name in unknown_element source_vec_unknown shadow_std; do
                sed '/^fn refusal() { println!("unrelated"); }$/d' "$work/cases/$name.vva" > "$work/rust.rs"
                printf '\nfn main() {}\n' >> "$work/rust.rs"
                rm -f "$work/rust-bin"
                status=0
                "$witness" --edition=2021 --crate-name container_closure -Awarnings -C "debug-assertions=$mode" \
                    -C "opt-level=$opt" "$work/rust.rs" -o "$work/rust-bin" > "$work/output" 2> "$work/rust-error" || status=$?
                [[ $status != 0 && ! -e $work/rust-bin ]] || fail "Rust accepted $name/$mode/opt$opt"
                # Rust versions classify missing generic type names as E0412 or E0425.
                grep -Eq '^error\[E0(412|425)\]: cannot find type .Missing. in this scope$' "$work/rust-error" \
                    || fail "Rust $name failed for another reason"
                rust_refusals=$((rust_refusals + 1))
            done
        done
    done
fi
printf 'ok container closure: %s inventories, %s refusal routes, %s refused edits, %s source/IR values, %s oracle mutants, %s Rust values, %s Rust refusals, %s library inventories, %s library runtime refusals, %s provider values/traps, %s audit controls\n' \
    "$inventories" "$refusals" "$edits" "$values" "$oracle_mutants" "$rust_values" "$rust_refusals" "$library_inventories" "$library_refusals" "$provider_controls" "$audit_controls"
