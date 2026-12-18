#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 ]]; then
    echo "usage: $0 VELVALIA_COMPILER" >&2
    exit 2
fi
compiler=$(realpath "$1")
row=$(dirname "$(dirname "$(realpath "$0")")")
root=$(realpath "$row/../../..")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cp "$root/library/http_protocol.vva" "$work/provider"
# Leave the linked frame witness's probe and addresses unchanged.
sed '
     /    let long_name = /{
         p
         s/long_name/longer_name/
         s/LongBad\/Name/LongerBad\/Name/
     }
     s/{long_name},{precedence}/{long_name},{longer_name},{precedence}/' "$row/linked-probe.vva" > "$work/main.vva"

cd "$work"
for case in production second-field long-name prefix-only; do
    init=564
    case "$case" in
        production) expected=93,400,400,400,505 ;;
        second-field) expected=93,200,400,400,505; init=574 ;;
        long-name) expected=93,400,200,200,505 ;;
        prefix-only) expected=93,400,400,200,505 ;;
    esac
    if [[ $case == production ]]; then
        cp provider http_protocol.vva
    else
        sed -E -f "$row/$case.sed" provider > http_protocol.vva
    fi
    ir="$case.vvair"
    "$compiler" ir main.vva --no-store -o "$ir"
    "$compiler" check "$ir" --no-store
    printf '%s\n' "$expected" > expected
    for engine in native interpreter; do
        "$compiler" run "$ir" --entry probe --grant out --engine "$engine" --no-opt --no-store > actual
        cmp expected actual
        printf '%s %s %s\n' "$case" "$engine" "$expected"
    done
    if [[ $case == production ]]; then
        VELVALIA_COMPILER="$compiler" bash "$root/formal/check-http-name-control.sh" "$ir" 24 "$init" > production.log ||
            { tail -30 production.log >&2; exit 1; }
        input=$(awk '/\/input.vvair$/ {print $2; exit}' production.log)
        cmp "$ir" "$input"
        export LEAN_PATH="${input%/*}"
    else
        if "${LEAN:-lean}" -DwarningAsError=true --run "$root/formal/AuditHttpNameControl.lean" \
            "$ir" 24 "$init" > "$case.log" 2>&1; then
            echo "unexpected audit success for $case" >&2
            exit 1
        fi
        grep -F 'name-loop control edges changed' "$case.log"
    fi
done
