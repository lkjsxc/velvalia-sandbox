#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 || $# == 2 ]] || { printf 'usage: %s COMPILER [RUSTC]\n' "$0" >&2; exit 2; }
compiler=$(realpath -- "$1")
cases=tests/conformance/impl_member_macros
mkdir -p target
work=$(mktemp -d "$PWD/target/impl-member-macros.XXXXXX")
trap 'rm -rf -- "$work"' EXIT

for mode in off on; do
    for limit in 0 64; do
        "$compiler" test "$cases" --jobs 1 --library-dir library --no-store \
            --debug-assertions "$mode" --inline-limit "$limit"
    done
    while IFS='|' read -r name expected; do
        input="$cases/$name.vva"
        if "$compiler" check "$input" --library-dir library --no-store --debug-assertions "$mode" \
            > "$work/output" 2> "$work/error"; then
            printf 'unexpected admission for %s/%s\n' "$name" "$mode" >&2
            exit 1
        fi
        if ! grep -Fqx -- "$input:$expected" "$work/error"; then
            cat "$work/error" >&2
            exit 1
        fi
        if [[ $name == invalid_output ]]; then
            catalog=$(sed -n 's/^VELVALIA_ITEMS //p' "$work/error")
            [[ $catalog == *'"name":"before"'* && $catalog == *'"name":"after"'* ]]
            [[ $catalog != *'"name":"prefix"'* && $catalog != *'"name":"suffix"'* ]]
        fi
    done <<'CASES'
braced_semicolon|5:15: E_UNSUPPORTED unsupported construct: impl item
duplicate_constant|7:5: E_NAME duplicate trait implementation constant
duplicate_method|8:5: E_NAME duplicate inherent implementation member
duplicate_split_impl|7:14: E_NAME duplicate inherent implementation member
duplicate_type|7:5: E_TRAIT duplicate associated type
invalid_output|12:5: E_UNSUPPORTED unsupported construct: impl item
missing_semicolon|6:1: E_PARSE parenthesized or bracketed macro items require a semicolon
receiver_hygiene|6:14: E_MACRO_HYGIENE self belongs to a different macro syntax context
CASES
done
printf 'ok impl member macro refusal locations and invocation rollback\n'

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
                    braced_semicolon.vva) expected='5:15: error: non-item in item list' ;;
                    duplicate_constant.vva) expected='3:31: error[E0201]: duplicate definitions with name `VALUE`' ;;
                    duplicate_method.vva) expected='3:13: error[E0592]: duplicate definitions with name `value`' ;;
                    duplicate_split_impl.vva) expected='6:14: error[E0592]: duplicate definitions with name `value`' ;;
                    duplicate_type.vva) expected='3:31: error[E0201]: duplicate definitions with name `Item`' ;;
                    invalid_output.vva) expected='5:9: error: macro expansion ignores keyword `let`' ;;
                    missing_semicolon.vva) expected='5:12: error: macros that expand to items must be delimited with braces or followed by a semicolon' ;;
                    receiver_hygiene.vva) expected='3:58: error[E0424]: expected value, found module `self`' ;;
                    *) cat "$work/error" >&2; exit 1 ;;
                esac
                grep -Fq -- "$work/probe.rs:$expected" "$work/error" || { cat "$work/error" >&2; exit 1; }
                refusals=$((refusals + 1))
            done
            printf 'ok impl member macros Rust opt%s debug=%s (%s values, %s located refusals)\n' \
                "$opt" "$debug" "$values" "$refusals"
        done
    done
fi
