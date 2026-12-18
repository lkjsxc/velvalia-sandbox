#!/usr/bin/env bash
# Exercise unchecked wide IR directly in the independent interpreter. The model
# fixture imports no checker, frontend or native backend implementation.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -le 1 ]] || { printf 'usage: %s [compiler]\n' "$0" >&2; exit 2; }
compiler=$(realpath "${1:-target/velvalia}")
mkdir -p target
work=$(mktemp -d "$PWD/target/wide-interpreter.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)) && [[ -s $work/error ]]; then
        sed '/^VELVALIA_ITEMS /d' "$work/error" | head -n 20 >&2 || true
    fi
    if [[ ${VELVALIA_WIDE_MODEL_KEEP:-0} == 1 ]]; then
        printf 'retained_fixture=%s\n' "$work" >&2
    else
        rm -rf -- "$work"
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
# Freeze the selected executable and model source for this execution. No
# pre-generated observation or Rust/Node process participates in the verdict.
cp "$compiler" "$work/compiler"
sh tools/harness-closure.sh tests/fixtures/wide_scalars/model/main.vva "$work"
cp -R library "$work/library"
"$work/compiler" run "$work/main.vva" --library-dir "$work/library" \
    --engine native --no-store > "$work/output" 2> "$work/error"
printf '26\n' > "$work/expected"
cmp "$work/expected" "$work/output"
printf 'ok wide-scalars-interpreter (26 unchecked model controls)\n'
