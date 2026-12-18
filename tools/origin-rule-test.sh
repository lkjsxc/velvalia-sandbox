#!/usr/bin/env bash
# The origin cases of the ancestry corpus, with the checker's exact verdict.
# The conformance run checks their diagnostic code and runs the accepted ones
# on both engines; this checks the whole first diagnostic through `check`.
set -euo pipefail
[[ $# == 1 ]] || { echo "usage: $0 COMPILER" >&2; exit 2; }
compiler=$(realpath "$1")
cd "$(dirname "$0")/.."
cases=tests/conformance/loan_ancestry
mkdir -p target
work=$(mktemp -d "$PWD/target/origin-rule.XXXXXX")
trap 'rm -rf "$work"' EXIT
fail() { printf 'origin-rule: %s\n' "$*" >&2; head -n 4 "$work/err" >&2 || :; exit 1; }
blocked='1:1: E_BLOCKED remaining semantic analysis: each invalid IR body stops at its diagnostic; no artifact is produced'

total=0 refused=0 trapped=0
for source in "$cases"/origin_*.vva "$cases"/origin_*.vvair; do
    name=${source##*/}
    # A case states its expectations in trailing comments, so its line
    # numbers are those of the program alone.
    kind=$(sed -n -E 's@^(//|#) expect: ([a-z]+).*@\2@p' "$source")
    diagnostic=$(sed -n -E 's@^(//|#) diagnostic: @@p' "$source")
    interpreter=$(sed -n -E 's@^# interpreter: @@p' "$source")
    status=0
    "$compiler" check "$source" --library-dir library --no-store > "$work/out" 2> "$work/err" || status=$?
    [[ ! -s $work/out ]] || fail "$name wrote to standard output"
    case $kind in
        reject)
            [[ -n $diagnostic ]] || fail "$name refuses without an exact diagnostic"
            printf '%s:%s\n' "$source" "$diagnostic" > "$work/want"
            # A refused source body also blocks the rest of its program.
            [[ $source == *.vvair ]] || printf '%s:%s\n' "$source" "$blocked" >> "$work/want"
            [[ $status == 1 ]] && cmp -s "$work/want" "$work/err" || fail "$name: expected $diagnostic"
            refused=$((refused + 1)) ;;
        value|check)
            [[ -z $diagnostic ]] || fail "$name is accepted and names a diagnostic"
            [[ $status == 0 && ! -s $work/err ]] || fail "$name: expected acceptance" ;;
        *) fail "$name has no expectation" ;;
    esac
    if [[ -n $interpreter ]]; then
        # The interpreter's own loans on the same IR, without the checker.
        status=0
        "$compiler" run "$source" --unchecked-ir --engine interpreter --entry probe --no-store \
            > "$work/out" 2> "$work/err" || status=$?
        printf '%s:%s\n' "$source" "${interpreter%% *}: M_CONFLICTING_ACCESS ${interpreter#* }" > "$work/want"
        [[ $status == 1 && ! -s $work/out ]] && cmp -s "$work/want" "$work/err" ||
            fail "$name: the interpreter did not refuse at $interpreter"
        trapped=$((trapped + 1))
    fi
    total=$((total + 1))
done
[[ $total == 90 && $refused == 48 && $trapped == 17 ]] ||
    fail "expected 90 cases, 48 refusals and 17 interpreter refusals; found $total, $refused and $trapped"
echo "ok origin-rule: $total cases exact ($refused refused, $((total - refused)) accepted); the interpreter refuses $trapped on unchecked IR"
