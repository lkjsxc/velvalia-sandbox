#!/usr/bin/env bash
# Partial source diagnostics never authorize a source program or erase its refusals.
set -euo pipefail
cd "$(dirname "$0")/.."
# Handoff schedules the independent import and qualified suites separately;
# ordinary gate callers keep the complete combined suite.
include_parts=1
if [[ ${1:-} == --core-only ]]; then include_parts=0; shift; fi
[[ $# -le 3 ]] || { printf 'usage: %s [--core-only] [compiler [rustc [baseline-compiler]]]\n' "$0" >&2; exit 2; }
compiler=$(realpath "${1:-target/velvalia}")
witness=${2:-}
baseline=${3:-}
if [[ -n $witness ]]; then witness=$(command -v "$witness"); fi
if [[ -n $baseline ]]; then baseline=$(realpath "$baseline"); fi
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/partial-check.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for name in error verifier-error rust-error; do
            if [[ -s $work/$name ]]; then tail -n 40 "$work/$name" >&2; fi
        done
    fi
    if [[ ${VELVALIA_PARTIAL_KEEP:-0} == 1 ]]; then printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'partial-check: %s\n' "$*" >&2; exit 1; }
mkdir "$work/cases"
cp tests/fixtures/partial_check/*.vva "$work/cases/"
verifier_compiler=${baseline:-$compiler}
"$verifier_compiler" build tests/fixtures/partial_check_verify.vva --library-dir "$library" --no-store -o "$work/verify" > "$work/verifier-output" 2> "$work/verifier-error" || fail 'verifier build'
cases=(independent unsafe_binding local_import global_static mutable_static qualified_header global_macro glob_import trait_impl type_failure qualified_import normalized_self import_chain library_inputs grow_context grow_module receiver retained_impl qualified_chain scoped_coherence glob_anchor scalar_size macro_footprint)
sed '/^fn invalid</d; /^fn refusal()/d' "$work/cases/grow_context.vva" > "$work/grow-valid.vva"
cat >> "$work/grow-valid.vva" <<'EOF'
impl Marker for i64 {}
fn probe() -> i64 {
    let counter = Counter;
    let (left, right) = counter.generic(21i64);
    let (x, y) = concrete();
    if left + right == 42 && x == 42 && y == 42 && library()
        && identity(42i64) == 42 && counter.measured() == 42 { expanded() } else { 0 }
}
EOF
mkdir "$work/library-mutant"
printf 'pub mod char;\n' > "$work/library-mutant/lib.vva"
printf 'pub fn __velvalia_is_ascii_digit(_value: char) -> bool { 1i64 }\n' > "$work/library-mutant/char.vva"
sed 's/1i64 };/false };/' "$work/cases/grow_context.vva" > "$work/macro-mutant.vva"
cp "$work/cases/grow_context.vva" "$work/method-mutant.vva"
printf 'impl Counter { fn measured(&self) -> i64 { 0 } }\n' >> "$work/method-mutant.vva"
sed '/^use crate::absent::Ghost;$/d; /^fn refusal()/d' "$work/cases/receiver.vva" > "$work/receiver-valid.vva"
for variant in duplicate blanket qualifier alias; do
    cp "$work/cases/receiver.vva" "$work/receiver-$variant.vva"
done
cat >> "$work/receiver-duplicate.vva" <<'EOF'

impl HasBits<u16> for Ready {
    fn has_bits(&self, bits: u16) -> bool { bits != 0 }
}
EOF
cat >> "$work/receiver-blanket.vva" <<'EOF'

impl<T> HasBits<u16> for T {
    fn has_bits(&self, bits: u16) -> bool { bits != 0 }
}
EOF
printf '\nimpl HasBits::Missing for Ready {}\n' >> "$work/receiver-qualifier.vva"
cat >> "$work/receiver-alias.vva" <<'EOF'

use crate::absent::Ghost as Receiver;
impl HasBits<u16> for Receiver {
    fn has_bits(&self, bits: u16) -> bool { bits != 0 }
}
EOF
sed 's/self.end = self.capacity;/println!("unsupported destructor");/' \
    "$work/cases/receiver.vva" > "$work/receiver-destructor.vva"
sed '/fn denied(/d; /fn unresolved(/d' "$work/cases/retained_impl.vva" > "$work/retained-impl-valid.vva"
sed 's/fn unresolved(\&self)/fn reading(\&self)/' "$work/cases/retained_impl.vva" > "$work/retained-impl-duplicate.vva"
sed 's/fn unresolved(\&self)/fn unresolved(\&self, _value: *const i64)/' \
    "$work/cases/retained_impl.vva" > "$work/retained-impl-header.vva"
sed 's/    fn denied(.*//' "$work/cases/retained_impl.vva" > "$work/retained-impl-semantic.vva"
sed -e 's/, absent::Missing//' -e '/^mod unrelated {$/,/^}$/d' \
    -e '/^fn poisoned()/d; /^fn malformed()/d; /^fn refusal()/d' \
    "$work/cases/qualified_chain.vva" > "$work/qualified-chain-valid.vva"
sed '5,7d' "$work/cases/scoped_coherence.vva" > "$work/scoped-coherence-valid.vva"
sed -n '2,3p' "$work/cases/scalar_size.vva" > "$work/scalar-size-valid.vva"
sed 's/impl Bits<u16> for Ready/impl Bits<u8> for Ready/' \
    "$work/cases/scoped_coherence.vva" > "$work/scoped-coherence-same.vva"
sed 's/\*mut Absent) -> bool { false }/*mut Absent) -> bool { opaque!() }/' \
    "$work/cases/scoped_coherence.vva" > "$work/scoped-coherence-opaque.vva"
sed 's/impl Bits<u16> for Ready/impl Drop for Ready/; s/fn test(\&self, _value: \*mut Absent) -> bool { false }/fn drop(\&mut self, _value: *mut Absent) {}/' \
    "$work/cases/scoped_coherence.vva" > "$work/scoped-coherence-drop.vva"
footprint="$work/cases/macro_footprint.vva"
sed "s/ where T: for<'a> Compare<(\&'a \[u8\],)>//; s/{ 42 }/{ receiver::Ready(42u8).exact() as i64 }/" \
    "$footprint" > "$work/macro_footprint-valid.vva"
sed 's/functions first, second/functions probe, second/' "$footprint" > "$work/macro_footprint_collision.vva"
sed 's/> {})+/> { hidden!(); })+/' "$footprint" > "$work/macro_footprint_nested.vva"
sed 's/> {})+/> { impl receiver::Ready { fn exact(\&self) -> u8 { 0 } } })+/' \
    "$footprint" > "$work/macro_footprint_implementation.vva"
sed '14s/}/} missing!();/' "$footprint" > "$work/macro_footprint_intervening.vva"
sed 's/pub fn \$name/pub(in ::receiver) fn $name/' "$footprint" > "$work/macro_footprint_malformed.vva"
declarations="$work/cases/declared_coherence.vva"
cp "$declarations" "$work/declaration-distinct.vva"
sed 's/impl Other/impl Wanted/' "$declarations" > "$work/declaration-competing.vva"
sed '6s/measured/sibling/' "$work/declaration-competing.vva" > "$work/declaration-sibling.vva"
sed '/^    impl Other/i\    use crate::Wanted as Other;' "$declarations" > "$work/declaration-alias.vva"
sed 's/^    impl Other.*/    missing!();/' "$declarations" > "$work/declaration-opaque.vva"
sed '6s/{ 0 }/{ 0 + }/' "$declarations" > "$work/declaration-invalid.vva"
sed 's/\*const Marker/*const i64/' "$declarations" > "$work/declaration-pointer.vva"
sed '/^fn denied/,/^}/d' "$declarations" > "$work/declaration-valid.vva"
sed '5s/(_value: \*const Marker)/()/; 6s/^    \(.*\)$/    println!("{}", { \1 0 });/' \
    "$work/declaration-competing.vva" > "$work/declaration-ambient.vva"
sed '6s/measured/sibling/' "$work/declaration-ambient.vva" > "$work/declaration-ambient-sibling.vva"
cat > "$work/declaration-trait-distinct.vva" <<'EOF'
struct Wanted;
trait Marker {}
trait Measured { fn measured(&self) -> i64; }
trait Other { fn measured(&self) -> i64; }
impl Measured for Wanted { fn measured(&self) -> i64 { 42 } }
fn denied(_value: *const Marker) {
    impl Other for Wanted { fn measured(&self) -> i64 { 0 } }
}
fn probe() -> i64 { 42 }
EOF
sed '7s/impl Other/impl Measured/' "$work/declaration-trait-distinct.vva" > "$work/declaration-trait-competing.vva"
mkdir "$work/receiver-edit"
cp "$work/cases/receiver.vva" "$work/receiver-edit/main.vva"
head -c 32 /dev/urandom > "$work/receiver-edit-key"
printf '%s\n' '{"version":1,"operations":[{"op":"replace-body","id":"probe","source":"{ 0i64 }"}]}' \
    > "$work/receiver-edit-request"
checks=0
refusals=0
for mode in on off; do
    expected=42
    if [[ $mode == off ]]; then expected=17; fi
    "$compiler" check "$work/cases/valid.vva" --library-dir "$library" --debug-assertions "$mode" --no-store > "$work/output" 2> "$work/error"
    [[ ! -s $work/output && ! -s $work/error ]] || fail "valid $mode check changed its silent contract"
    "$compiler" ir "$work/cases/valid.vva" --library-dir "$library" --debug-assertions "$mode" --no-store -o "$work/valid-$mode.vvair" > "$work/output" 2> "$work/error"
    for engine in native interpreter; do
        actual=$("$compiler" run "$work/cases/valid.vva" --library-dir "$library" --debug-assertions "$mode" --engine "$engine" --no-store 2> "$work/error")
        [[ $actual == "$expected" ]] || fail "valid $mode/$engine value"
        actual=$("$compiler" run "$work/valid-$mode.vvair" --entry probe --engine "$engine" --no-store 2> "$work/error")
        [[ $actual == "$expected" ]] || fail "valid serialized $mode/$engine value"
        checks=$((checks + 2))
        actual=$("$compiler" run "$work/grow-valid.vva" --library-dir "$library" --debug-assertions "$mode" --engine "$engine" --no-store 2> "$work/error")
        [[ $actual == 42 ]] || fail "grown closure $mode/$engine value"
        actual=$("$compiler" run "$work/receiver-valid.vva" --library-dir "$library" --debug-assertions "$mode" --engine "$engine" --no-store 2> "$work/error")
        [[ $actual == 42 ]] || fail "receiver closure $mode/$engine value"
        actual=$("$compiler" run "$work/retained-impl-valid.vva" --library-dir "$library" --debug-assertions "$mode" --engine "$engine" --no-store 2> "$work/error")
        [[ $actual == 42 ]] || fail "retained implementation $mode/$engine value"
        checks=$((checks + 3))
        for valid in qualified-chain scoped-coherence scalar-size macro_footprint; do
            actual=$("$compiler" run "$work/$valid-valid.vva" --library-dir "$library" --debug-assertions "$mode" --engine "$engine" --no-store 2> "$work/error")
            [[ $actual == 42 ]] || fail "$valid $mode/$engine value"
            checks=$((checks + 1))
        done
    done
    for variant in library macro method; do
        source="$work/cases/grow_context.vva"
        selected_library=$library
        if [[ $variant == library ]]; then selected_library="$work/library-mutant"
        else source="$work/$variant-mutant.vva"; fi
        status=0
        "$compiler" check "$source" --library-dir "$selected_library" --debug-assertions "$mode" --no-store > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$variant mutant $mode kept no source refusal"
        "$work/verify" "$source" "grow_${variant}_mutant" < "$work/error" || fail "$variant mutant $mode item check"
    done
    for variant in duplicate blanket qualifier alias destructor; do
        source="$work/receiver-$variant.vva"
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "receiver $variant $mode kept no source refusal"
        "$work/verify" "$source" "receiver_$variant" < "$work/error" 2> "$work/verifier-error" ||
            fail "receiver $variant $mode item check"
    done
    for variant in duplicate header semantic; do
        source="$work/retained-impl-$variant.vva"
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "retained implementation $variant $mode kept no source refusal"
        "$work/verify" "$source" "retained_impl_$variant" < "$work/error" 2> "$work/verifier-error" ||
            fail "retained implementation $variant $mode item check"
    done
    for variant in same opaque drop; do
        source="$work/scoped-coherence-$variant.vva"
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "scoped coherence $variant $mode kept no source refusal"
        "$work/verify" "$source" "scoped_coherence_$variant" < "$work/error" 2> "$work/verifier-error" ||
            fail "scoped coherence $variant $mode item check"
    done
    for variant in distinct sibling competing alias opaque invalid pointer ambient ambient-sibling; do
        source="$work/declaration-$variant.vva"
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "declaration $variant/$mode lost the source refusal"
        item_status=blocked
        case "$variant" in distinct|sibling|pointer|ambient-sibling) item_status=checked;; esac
        grep -Fq "\"name\":\"measured\",\"status\":\"$item_status\"" "$work/error" ||
            fail "declaration $variant/$mode competing member"
        grep -Fq "\"name\":\"probe\",\"status\":\"$item_status\"" "$work/error" ||
            fail "declaration $variant/$mode method selection"
    done
    for variant in trait-distinct trait-competing; do
        status=0
        "$compiler" check "$work/declaration-$variant.vva" --library-dir "$library" --debug-assertions "$mode" --no-store \
            > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "declaration $variant/$mode lost the source refusal"
        item_status=blocked
        if [[ $variant == trait-distinct ]]; then item_status=checked; fi
        grep -Fq "\"name\":\"measured\",\"status\":\"$item_status\"" "$work/error" ||
            fail "declaration $variant/$mode competing trait"
    done
    for engine in native interpreter; do
        actual=$("$compiler" run "$work/declaration-valid.vva" --library-dir "$library" --debug-assertions "$mode" \
            --engine "$engine" --no-store 2> "$work/error")
        [[ $actual == 42 ]] || fail "declaration valid $mode/$engine value"
        checks=$((checks + 1))
        status=0
        "$compiler" run "$work/declaration-distinct.vva" --library-dir "$library" --debug-assertions "$mode" \
            --engine "$engine" --no-store > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "declaration distinct $mode/$engine admitted a refused root"
        grep -Fq 'E_UNSUPPORTED unsupported construct: *' "$work/error" || fail 'declaration lost the refusal cause'
        refusals=$((refusals + 1))
    done
    for variant in collision nested implementation intervening malformed; do
        name="macro_footprint_$variant"
        source="$work/$name.vva"
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$name $mode kept no source refusal"
        "$work/verify" "$source" "$name" < "$work/error" 2> "$work/verifier-error" ||
            fail "$name $mode item check"
    done
    if [[ -n $baseline ]]; then
        "$baseline" ir "$work/cases/valid.vva" --library-dir "$library" --debug-assertions "$mode" --no-store -o "$work/baseline-$mode.vvair" > "$work/output" 2> "$work/error"
        cmp "$work/baseline-$mode.vvair" "$work/valid-$mode.vvair" || fail "valid $mode IR changed"
        for engine in native interpreter; do
            actual=$("$baseline" run "$work/cases/valid.vva" --library-dir "$library" --debug-assertions "$mode" --engine "$engine" --no-store 2> "$work/error")
            [[ $actual == "$expected" ]] || fail "baseline valid $mode/$engine value"
        done
    fi
    for name in "${cases[@]}"; do
        source="$work/cases/$name.vva"
        status=0
        "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store --stats > "$work/output" 2> "$work/error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode must keep the source refusal"
        "$work/verify" "$source" "$name" < "$work/error" > "$work/verified" 2> "$work/verifier-error" || fail "$name/$mode item inventory or upstream-cause mismatch"
        cat "$work/verified"
        if [[ -n $baseline ]]; then
            status=0
            baseline_command=check
            baseline_args=()
            if [[ $name == grow_module ]]; then
                # Compare loader errors before the old partial catalog reports
                # a duplicate from its different cfg recovery boundary.
                baseline_command=build
                baseline_args=(-o "$work/baseline-refused")
            fi
            "$baseline" "$baseline_command" "$source" --library-dir "$library" --debug-assertions "$mode" --no-store "${baseline_args[@]}" > "$work/baseline-output" 2> "$work/baseline-error" || status=$?
            [[ $status == 1 && ! -s $work/baseline-output ]] || fail "baseline $name/$mode refusal"
            while IFS= read -r line; do
                [[ $line == *': E_'* && $line != *': E_BLOCKED '* ]] || continue
                # The two static fixtures have narrower, located refusals.
                if [[ $line == "$source:1:1: E_UNSUPPORTED unsupported construct: static" ]]; then
                    case $name in
                        global_static) line="$source:1:18: E_UNSUPPORTED static type requires storage outside immutable image data" ;;
                        mutable_static) line="$source:1:1: E_UNSUPPORTED mutable statics require an explicit context" ;;
                    esac
                fi
                grep -Fxq -- "$line" "$work/error" || fail "$name/$mode lost an original diagnostic"
            done < "$work/baseline-error"
        fi
        for engine in native interpreter; do
            status=0
            "$compiler" run "$source" --entry probe --library-dir "$library" --debug-assertions "$mode" --engine "$engine" --no-store > "$work/output" 2> "$work/refused-error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$name/$mode/$engine executed an invalid root"
            if grep -q '^VELVALIA_ITEMS ' "$work/refused-error"; then fail 'item reporting leaked into execution admission'; fi
            refusals=$((refusals + 1))
        done
    done
    # Even when probe itself checks independently, the invalid source cannot publish an image or IR.
    for name in independent receiver qualified_chain scalar_size macro_footprint; do
        for command in build ir; do
            printf 'unreplaced destination\n' > "$work/destination"
            cp "$work/destination" "$work/destination-before"
            status=0
            "$compiler" "$command" "$work/cases/$name.vva" --entry probe --library-dir "$library" --debug-assertions "$mode" --no-store -o "$work/destination" > "$work/output" 2> "$work/refused-error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$command published an invalid source root"
            cmp "$work/destination-before" "$work/destination" || fail "$command changed the destination after refusal"
            if grep -q '^VELVALIA_ITEMS ' "$work/refused-error"; then fail 'item reporting leaked into artifact admission'; fi
            refusals=$((refusals + 1))
        done
    done
    for edit_mode in dry-run apply; do
        edit_flags=()
        if [[ $edit_mode == dry-run ]]; then edit_flags=(--dry-run); fi
        status=0
        "$compiler" edit main.vva --source-dir "$work/receiver-edit" --library-dir "$library" \
            --debug-assertions "$mode" --no-store --store-key "$work/receiver-edit-key" \
            --request "$work/receiver-edit-request" "${edit_flags[@]}" \
            > "$work/output" 2> "$work/refused-error" || status=$?
        [[ $status == 1 && ! -s $work/output ]] || fail "receiver edit $edit_mode $mode admitted a refused root"
        grep -q 'E_CAPABILITY' "$work/refused-error" || fail 'receiver edit lost the original refusal'
        cmp "$work/cases/receiver.vva" "$work/receiver-edit/main.vva"
        [[ ! -e $work/receiver-edit/.velvalia-edit.pending ]] || fail 'receiver edit left a pending transaction'
        refusals=$((refusals + 1))
    done
done
printf 'ok partial-check: both configurations, authored item IDs/counts/dependencies/causes, %s source/IR value routes and %s retained execution, publication and checked-edit refusals\n' "$checks" "$refusals"
if [[ -n $baseline ]]; then
    printf 'ok partial-check baseline: valid IR byte identity, both-engine values, and exact paired primary refusals\n'
fi
if [[ -n $witness ]]; then
    rust_values=0
    rust_verdicts=0
    for mode in on off; do
        expected=42
        if [[ $mode == off ]]; then expected=17; fi
        for level in 0 3; do
            cp "$work/cases/valid.vva" "$work/rust.vva"
            printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
            "$witness" --edition=2021 --crate-name partial_valid -C "debug-assertions=$mode" -C "opt-level=$level" "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error" || fail "Rust valid $mode/$level"
            [[ $("$work/rust") == "$expected" ]] || fail "Rust valid $mode/$level value"
            rust_values=$((rust_values + 1))
            for name in "${cases[@]}"; do
                cp "$work/cases/$name.vva" "$work/rust.vva"
                printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
                status=0
                "$witness" --edition=2021 --crate-name partial_case -C "debug-assertions=$mode" -C "opt-level=$level" "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error" || status=$?
                case "$name" in
                    independent|unsafe_binding|library_inputs|macro_footprint)
                        [[ $status == 0 && $("$work/rust") == 42 ]] || fail "Rust capability-boundary twin $name/$mode/$level"
                        ;;
                    local_import|global_static|mutable_static|qualified_header|global_macro|glob_import|trait_impl|type_failure|qualified_import|normalized_self|import_chain|grow_context|grow_module|receiver|retained_impl|qualified_chain|scoped_coherence|glob_anchor|scalar_size)
                        [[ $status != 0 ]] || fail "Rust accepted malformed context $name/$mode/$level"
                        ;;
                    *) fail "missing Rust oracle for $name" ;;
                esac
                rust_verdicts=$((rust_verdicts + 1))
            done
            sed "s/std::char::__velvalia_is_ascii_digit('9')/'9'.is_ascii_digit()/" "$work/grow-valid.vva" > "$work/rust.vva"
            printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
            "$witness" --edition=2021 --crate-name partial_grow -C "debug-assertions=$mode" -C "opt-level=$level" "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error" || fail "Rust grown closure $mode/$level"
            [[ $("$work/rust") == 42 ]] || fail "Rust grown closure $mode/$level value"
            rust_values=$((rust_values + 1))
            cp "$work/receiver-valid.vva" "$work/rust.vva"
            printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
            "$witness" --edition=2021 --crate-name partial_receiver -C "debug-assertions=$mode" -C "opt-level=$level" "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error" || fail "Rust receiver closure $mode/$level"
            [[ $("$work/rust") == 42 ]] || fail "Rust receiver closure $mode/$level value"
            rust_values=$((rust_values + 1))
            cp "$work/retained-impl-valid.vva" "$work/rust.vva"
            printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
            "$witness" --edition=2021 --crate-name partial_retained_impl -C "debug-assertions=$mode" -C "opt-level=$level" "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error" || fail "Rust retained implementation $mode/$level"
            [[ $("$work/rust") == 42 ]] || fail "Rust retained implementation $mode/$level value"
            rust_values=$((rust_values + 1))
            for valid in qualified-chain scoped-coherence scalar-size macro_footprint; do
                cp "$work/$valid-valid.vva" "$work/rust.vva"
                printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
                "$witness" --edition=2021 --crate-name partial_lookup -C "debug-assertions=$mode" -C "opt-level=$level" "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error" || fail "Rust $valid $mode/$level"
                [[ $("$work/rust") == 42 ]] || fail "Rust $valid $mode/$level value"
                rust_values=$((rust_values + 1))
            done
            for variant in collision nested implementation intervening malformed; do
                cp "$work/macro_footprint_$variant.vva" "$work/rust.vva"
                printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
                if "$witness" --edition=2021 --crate-name partial_footprint -C "debug-assertions=$mode" -C "opt-level=$level" "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error"; then
                    fail "Rust accepted macro footprint $variant/$mode/$level"
                fi
                rust_verdicts=$((rust_verdicts + 1))
            done
            for variant in duplicate blanket qualifier; do
                sed '/^use crate::absent::Ghost;$/d; /^fn refusal()/d' "$work/receiver-$variant.vva" > "$work/rust.vva"
                printf '\nfn main() { println!("{}", probe()); }\n' >> "$work/rust.vva"
                if "$witness" --edition=2021 --crate-name partial_receiver -C "debug-assertions=$mode" -C "opt-level=$level" "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error"; then
                    fail "Rust accepted receiver $variant $mode/$level"
                fi
                rust_verdicts=$((rust_verdicts + 1))
            done
            cp "$work/cases/unsafe_binding.vva" "$work/rust.vva"
            printf '\nfn main() { println!("{}", unsafe_local()); }\n' >> "$work/rust.vva"
            "$witness" --edition=2021 --crate-name partial_shadow -C "debug-assertions=$mode" -C "opt-level=$level" "$work/rust.vva" -o "$work/rust" > "$work/rust-output" 2> "$work/rust-error"
            [[ $("$work/rust") == 9 ]] || fail "Rust unsafe binding lost shadowing in $mode/$level"
            rust_values=$((rust_values + 1))
        done
    done
    printf 'ok partial-check Rust: %s values and %s context/boundary verdicts; opt0/opt3 and both configurations\n' "$rust_values" "$rust_verdicts"
fi

if ((include_parts)); then
    bash tools/partial-import-test.sh "$compiler" "$witness" "$baseline"
    # Qualified declarations retain complete refusals and authored owner extents.
    bash tools/qualified-recovery-test.sh "$compiler" "$witness" "$baseline"
fi
