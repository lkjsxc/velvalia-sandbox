#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -ge 1 && $# -le 2 ]] || { printf 'usage: %s COMPILER [RUSTC]\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
rustc=${2:-}
cases=tests/conformance/trait_regions
mkdir -p target
work=$(mktemp -d "$PWD/target/trait-regions.XXXXXX")
trap 'rm -rf -- "$work"' EXIT

for mode in off on; do
    for limit in 0 64; do
        "$compiler" test "$cases" --library-dir library --no-store --jobs 1 \
            --debug-assertions "$mode" --inline-limit "$limit"
    done
    while IFS='|' read -r file location diagnostic; do
        if "$compiler" check "$cases/$file.vva" --library-dir library --no-store \
            --debug-assertions "$mode" > "$work/output" 2> "$work/error"; then
            printf 'FAIL %s/%s admitted a refused source\n' "$file" "$mode" >&2
            exit 1
        fi
        if ! grep -Fqx -- "$cases/$file.vva:$location: $diagnostic" "$work/error"; then
            cat "$work/error" >&2
            printf 'FAIL %s/%s expected %s at %s\n' "$file" "$mode" "$diagnostic" "$location" >&2
            exit 1
        fi
    done <<'CASES'
fixed_is_not_fresh|7:25|E_TRAIT Reader does not implement Read
shared_binder|4:12|E_UNSUPPORTED higher-ranked trait lifetime must occur once on a direct positional reference
receiver_tied_to_argument|4:36|E_UNSUPPORTED regional trait arguments require an independently quantified receiver region
argument_in_result|4:34|E_UNSUPPORTED regional trait arguments cannot determine method result regions
wrong_impl_method_region|8:20|E_TRAIT implementation method input region differs from its trait argument
higher_ranked_outlives|3:39|E_UNSUPPORTED higher-ranked outlives predicates
named_different|7:5|E_BORROW declared view region 'actual does not outlive 'required (declaration at 6:71)
CASES
    if "$compiler" check "$cases/fixed_assumption_is_not_fresh.vva" --library-dir library --no-store \
        --debug-assertions "$mode" > "$work/output" 2> "$work/error"; then
        printf 'FAIL fixed_assumption_is_not_fresh/%s generalized a fixed witness\n' "$mode" >&2
        exit 1
    fi
    grep -Eq '^tests/conformance/trait_regions/fixed_assumption_is_not_fresh\.vva:5:52: E_TRAIT \$rigid:T:[0-9]+ does not implement Read$' "$work/error"
    if "$compiler" check "$cases/fixed_call_with_local.vva" --library-dir library --no-store \
        --debug-assertions "$mode" > "$work/output" 2> "$work/error"; then
        printf 'FAIL fixed_call_with_local/%s admitted a nonstatic local\n' "$mode" >&2
        exit 1
    fi
    grep -Eq '^tests/conformance/trait_regions/fixed_call_with_local\.vva:8:16: E_BORROW .*static' "$work/error"
done
printf 'ok regional trait witness locations\n'

if [[ -n $rustc ]]; then
    rustc=$(command -v "$rustc")
    for debug in no yes; do
        for opt in 0 3; do
            values=0 refusals=0 boundaries=0
            for source in "$cases"/*.vva; do
                name=${source##*/}
                name=${name%.vva}
                { cat "$source"; printf '\nfn main() { println!("{}", probe()); }\n'; } > "$work/probe.rs"
                if "$rustc" --edition=2021 -A warnings --error-format=short \
                    -C "opt-level=$opt" -C "debug-assertions=$debug" -C overflow-checks=yes \
                    "$work/probe.rs" -o "$work/probe" > "$work/output" 2> "$work/error"; then
                    if grep -Fq '"rustAccept":true' "$source"; then
                        boundaries=$((boundaries + 1))
                    elif grep -Fqx '// expect: value 42' "$source"; then
                        [[ $("$work/probe") == 42 ]] || { printf 'FAIL Rust value %s\n' "$name" >&2; exit 1; }
                        values=$((values + 1))
                    else
                        printf 'FAIL Rust accepted %s\n' "$name" >&2
                        exit 1
                    fi
                else
                    case "$name" in
                        fixed_is_not_fresh) reason='implementation of `Read` is not general enough' ;;
                        fixed_assumption_is_not_fresh) reason='error[E0277]' ;;
                        fixed_call_with_local) reason='error[E0597]' ;;
                        named_different) reason='lifetime may not live long enough' ;;
                        wrong_impl_method_region) reason='error[E0308]' ;;
                        higher_ranked_outlives) reason='expected type, found lifetime' ;;
                        *) cat "$work/error" >&2; exit 1 ;;
                    esac
                    grep -Fq -- "$reason" "$work/error" || { cat "$work/error" >&2; exit 1; }
                    refusals=$((refusals + 1))
                fi
            done
            printf 'ok Rust 2021 regional traits debug=%s opt=%s (%s values, %s refusals, %s boundaries)\n' \
                "$debug" "$opt" "$values" "$refusals" "$boundaries"
        done
    done
fi
