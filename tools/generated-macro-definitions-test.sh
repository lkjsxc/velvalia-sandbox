#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -ge 1 && $# -le 2 ]] || { printf 'usage: %s COMPILER [RUSTC]\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
cases=tests/conformance/generated_macro_definitions
mkdir -p target
work=$(mktemp -d "$PWD/target/generated-macro-definitions.XXXXXX")
trap 'rm -rf -- "$work"' EXIT

mkdir "$work/provider-case"
cat > "$work/provider-case/provider.vva" <<'VVA'
pub fn answer() -> i64 { 20 }
#[macro_export]
macro_rules! install {
    ($d:tt, $keyword:ident) => {
        macro_rules! read {
            () => { $d crate::answer() + $d $keyword::answer() };
        }
    };
}
VVA
cat > "$work/provider-case/main.vva" <<'VVA'
provider::install!($, crate);
fn answer() -> i64 { 22 }
fn probe() -> i64 { read!() }
VVA

for mode in off on; do
    for limit in 0 64; do
        "$compiler" test "$cases" --jobs 1 --library-dir library --no-store \
            --debug-assertions "$mode" --inline-limit "$limit"
        for engine in native interpreter; do
            [[ $("$compiler" run main.vva --source-dir "$work/provider-case" --no-store \
                --macro-provider provider:provider=provider.vva --engine "$engine" \
                --debug-assertions "$mode" --inline-limit "$limit") == 42 ]]
        done
    done
    while IFS='|' read -r name location diagnostic; do
        input="$cases/$name.vva"
        if "$compiler" check "$input" --library-dir library --no-store --debug-assertions "$mode" \
            > "$work/output" 2> "$work/error"; then
            printf 'FAIL %s/%s accepted refused source\n' "$name" "$mode" >&2
            exit 1
        fi
        if ! grep -Fqx -- "$input:$location: $diagnostic" "$work/error"; then
            cat "$work/error" >&2
            exit 1
        fi
    done <<'CASES'
before_generator|4:21|E_UNSUPPORTED_MACRO unsupported macro: read!; no visible declarative definition
earlier_module|9:1|E_UNSUPPORTED_MACRO unsupported macro: answer!; no visible declarative definition
local_hygiene|5:37|E_NAME unresolved name value
outer_ambiguity|6:21|E_NAME ambiguous generated and outer textual macro read
refused_matcher|9:1|E_MACRO_RULE expected $name:fragment in matcher
refused_matcher|10:21|E_UNSUPPORTED_MACRO unsupported macro: valid!; no visible declarative definition
sibling_ambiguity|6:21|E_NAME ambiguous generated and outer textual macro read
CASES
done
printf 'ok generated macro locations, failed-definition rollback and cross-crate hygiene\n'

if [[ $# == 2 ]]; then
    rustc=$(command -v "$2")
    for debug in no yes; do
        for opt in 0 3; do
            values=0 refusals=0
            for input in "$cases"/*.vva; do
                name=${input##*/}
                { cat "$input"; printf '\nfn main() { println!("{}", probe()); }\n'; } > "$work/probe.rs"
                if "$rustc" --edition=2021 -A warnings --error-format=short \
                    -C "opt-level=$opt" -C "debug-assertions=$debug" \
                    "$work/probe.rs" -o "$work/probe" > "$work/output" 2> "$work/error"; then
                    grep -Fqx '// expect: value 42' "$input"
                    [[ $("$work/probe") == 42 ]]
                    values=$((values + 1))
                    continue
                fi
                case "$name" in
                    before_generator.vva) location=4:21; message='cannot find macro `read`' ;;
                    earlier_module.vva) location=5:44; message='cannot find macro `answer`' ;;
                    local_hygiene.vva) location=4:10; message='error[E0425]: cannot find value `value`' ;;
                    outer_ambiguity.vva|sibling_ambiguity.vva)
                        location=6:21; message='error[E0659]: `read` is ambiguous' ;;
                    refused_matcher.vva) location=6:35; message='missing fragment specifier' ;;
                    *) cat "$work/error" >&2; exit 1 ;;
                esac
                if ! grep -F -- "$work/probe.rs:$location: error" "$work/error" | grep -Fq -- "$message"; then
                    cat "$work/error" >&2
                    exit 1
                fi
                refusals=$((refusals + 1))
            done
            rust_flags=(--edition=2021 -C "opt-level=$opt" -C "debug-assertions=$debug")
            "$rustc" "${rust_flags[@]}" --crate-name provider --crate-type rlib \
                "$work/provider-case/provider.vva" -o "$work/libprovider.rlib"
            { cat "$work/provider-case/main.vva"; printf '\nfn main() { println!("{}", probe()); }\n'; } > "$work/probe.rs"
            "$rustc" "${rust_flags[@]}" --extern "provider=$work/libprovider.rlib" "$work/probe.rs" -o "$work/probe"
            [[ $("$work/probe") == 42 ]]
            values=$((values + 1))
            printf 'ok generated macros Rust opt%s debug=%s (%s values, %s located refusals)\n' \
                "$opt" "$debug" "$values" "$refusals"
        done
    done
fi
