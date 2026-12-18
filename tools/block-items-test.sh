#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -ge 1 && $# -le 2 ]] || { printf 'usage: %s COMPILER [RUSTC]\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
rustc=${2:-}
cases=tests/conformance/block_items
mkdir -p target
work=$(mktemp -d "$PWD/target/block-items-test.XXXXXX")
trap 'rm -rf -- "$work"' EXIT

for mode in off on; do
    for limit in 0 64; do
        "$compiler" test "$cases" --library-dir library --no-store --jobs 1 \
            --debug-assertions "$mode" --inline-limit "$limit"
    done
    while IFS='|' read -r name location diagnostic; do
        input="$cases/$name.vva"
        if "$compiler" check "$input" --no-store --debug-assertions "$mode" > "$work/output" 2> "$work/error"; then
            printf 'FAIL %s/%s admitted a refused source\n' "$name" "$mode" >&2
            exit 1
        fi
        if ! grep -Fqx -- "$input:$location: $diagnostic" "$work/error"; then
            cat "$work/error" >&2
            printf 'FAIL %s/%s expected %s at %s\n' "$name" "$mode" "$diagnostic" "$location" >&2
            exit 1
        fi
    done <<'CASES'
capture_type|5:21|E_TYPE a block item cannot use enclosing generic parameter T
capture_lifetime|4:21|E_TYPE a block item cannot use enclosing generic parameter 'a
capture_loop_shadow|6:29|E_NAME a block item cannot capture local answer
capture_shadowed_value|6:25|E_NAME a block item cannot capture local answer
capture_value|4:25|E_NAME a block item cannot capture local value
const_no_capture|4:24|E_NAME a block item cannot capture local input
duplicate_names|5:5|E_NAME duplicate declaration: local
impl_overlap|7:5|E_TRAIT overlapping trait implementations; previous implementation at tests/conformance/block_items/impl_overlap.vva:5:1
no_scope_leak|4:25|E_NAME unresolved name local
absent_impl|9:25|E_UNSUPPORTED method read on Value has 0 applicable implementations; help: use an implemented method or write an explicit loop
disabled_malformed_item|5:20|E_PARSE expected `:`, found `i64`
lint_bad_reason|4:30|E_PARSE lint reason requires a string literal
lint_reason_order|4:22|E_PARSE lint reason must be last
lint_unknown_attribute|4:5|E_UNSUPPORTED qualified attribute arbitrary_tool::skip is not supported; help: only the inert rustfmt::skip tool attribute is admitted
CASES
done
printf 'ok block item and lint attribute diagnostic locations\n'

mkdir "$work/unit" "$work/store"
head -c 32 /dev/urandom > "$work/key"
cat > "$work/unit/units.vva" <<'VVA'
const UNITS: &[&str] = &["base=base.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=base"];
const ENTRY: &str = "app::main";
VVA
cat > "$work/unit/base.vva" <<'VVA'
pub struct Answer {}
pub fn register() {
    struct Offset(i64);
    fn offset() -> Offset { Offset(2) }
    impl Answer {
        pub fn read(self) -> i64 { 40 + offset().0 }
    }
}
VVA
cat > "$work/unit/app.vva" <<'VVA'
use crate::base::Answer;
pub fn main(mut out: Stdout) {
    fn pass(value: i64) -> i64 { value }
    if pass(Answer {}.read()) == 42 { out.write(b"42\n"); }
}
VVA
printf '42\n' > "$work/expected"
for pass in cold warm; do
    "$compiler" build-units units.vva --source-dir "$work/unit" --library-dir "$PWD/library" \
        --store "$work/store" --store-key "$work/key" --grant out -o "$work/image-$pass"
    "$work/image-$pass" > "$work/actual"
    cmp "$work/expected" "$work/actual"
done
cmp "$work/image-cold" "$work/image-warm"
printf 'ok block implementation and lexical dependencies across source units\n'

if [[ -n $rustc ]]; then
    rustc=$(command -v "$rustc")
    for debug in no yes; do
        for opt in 0 3; do
            values=0 refusals=0 boundaries=0
            for source in "$cases"/*.vva; do
                name=${source##*/}
                { cat "$source"; printf '\nfn main() { println!("{}", probe()); }\n'; } > "$work/probe.rs"
                if "$rustc" --edition=2021 -A warnings --error-format=short \
                    -C "opt-level=$opt" -C "debug-assertions=$debug" -C overflow-checks=yes \
                    "$work/probe.rs" -o "$work/probe" > "$work/output" 2> "$work/error"; then
                    [[ $name != lint_operand.vva ]] && grep -Fqx '// expect: value 42' "$source"
                    [[ $("$work/probe") == 42 ]]
                    values=$((values + 1))
                elif [[ $name == lint_operand.vva ]]; then
                    grep -Fq 'error[E0658]: attributes on expressions are experimental' "$work/error"
                    boundaries=$((boundaries + 1))
                else
                    grep -Fq '// expect: reject ' "$source"
                    reason=$(sed -n 's/.*"rustCode":"\(E[0-9][0-9]*\)".*/error[\1]/p' "$source")
                    case "$name" in
                        lint_unknown_attribute.vva) reason='arbitrary_tool' ;;
                        disabled_malformed_item.vva) reason='expected one of' ;;
                    esac
                    if [[ -z $reason ]] || ! grep -Fq -- "$reason" "$work/error"; then
                        cat "$work/error" >&2
                        printf 'FAIL Rust %s expected %s\n' "$name" "$reason" >&2
                        exit 1
                    fi
                    refusals=$((refusals + 1))
                fi
            done
            printf 'ok block items Rust opt%s debug=%s (%s values, %s refusals, %s expression boundary)\n' \
                "$opt" "$debug" "$values" "$refusals" "$boundaries"
        done
    done
fi
