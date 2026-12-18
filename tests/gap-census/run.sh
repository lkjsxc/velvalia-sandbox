#!/usr/bin/env bash
# Stable, one row per specimen. Raw commands and complete logs retained separately.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=tests/gap-census
compiler=${VELVALIA_CENSUS_COMPILER:-target/velvalia}
jobs=${VELVALIA_GATE_JOBS:-4}
limit=${VELVALIA_CENSUS_TIMEOUT:-120}
out=${VELVALIA_CENSUS_OUT:-target/gap-census}
mode=${1:-corpus}
[[ $jobs =~ ^[1-4]$ ]] || { echo "jobs must be 1..4" >&2; exit 2; }
[[ $mode == corpus || $mode == minimal || $mode == check ]] || exit 2
mkdir -p "$out/$mode"
out=$(realpath "$out/$mode")
[[ -x $compiler ]] || { echo "compiler not built" >&2; exit 2; }
printf '%s\n' "$(sha256sum "$compiler")" >"$out/compiler.sha256"
phase() {
    local log=$1 oracle=$2 status code
    shift 2
    printf '%q ' "$@" >"$log.cmd"
    printf '\n' >>"$log.cmd"
    status=0
    timeout --kill-after=5s "${limit}s" "$@" >"$log.stdout" 2>"$log.stderr" || status=$?
    printf '%s\n' "$status" >"$log.status"
    if (( status == 124 || status == 137 )); then printf 'timeout-or-kill:%s' "$status"
    elif (( status >= 128 )); then printf 'signal:%s' "$((status-128))"
    elif (( status != 0 )); then
        if [[ $oracle == trap:* ]] && grep -qF "${oracle#trap:}" "$log.stderr"; then printf "expected:%s" "${oracle#trap:}"; return; fi
        code=$(grep -Eom1 '(E_[A-Z0-9_]+|E[0-9]{4}|R[0-9]{4}|M_[A-Z0-9_]+)' "$log.stderr" | head -1 || :)
        printf 'exit:%s:%s' "$status" "${code:-unknown}"
    elif [[ $oracle != - ]] && ! cmp -s "$log.stdout" <(printf '%s\n' "$oracle"); then
        printf 'wrong:%s' "$(sha256sum "$log.stdout" | cut -c1-12)"
    elif [[ -s "$log.stderr" ]]; then printf 'ok-stderr'
    else printf 'ok'
    fi
}
measure() {
    local name=$1 variant=$2 expected=$3 source=$4
    local dest="$out/$name/$variant"
    local c b n i
    mkdir -p "$dest"
    c=$(phase "$dest/check" - "$compiler" check "$source")
    if [[ $mode == check ]]; then
        printf '%s' "$c"
        return
    fi
    rm -f "$dest/image"
    b=$(phase "$dest/build" - "$compiler" build "$source" -o "$dest/image")
    n=$(phase "$dest/native" "$expected" "$compiler" run "$source")
    i=$(phase "$dest/interpreter" "$expected" "$compiler" run "$source" --engine interpreter)
    printf '%s/%s/%s/%s' "$c" "$b" "$n" "$i"
}
one() {
    local name=$1 expected=$2 gap=$3 note=$4
    local a b lines1 lines2 source
    if [[ $mode == minimal ]]; then
        a=$(measure "$name" minimal "$expected" "$root/minimal/$name.vva")
        printf '%s\t%s\t%s\n' "$name" "$a" "$gap" >"$out/$name.row"
        return
    fi
    source="$root/current/$name.vva"
    a=$(measure "$name" current "$expected" "$source")
    lines1=$(wc -l <"$source")
    if [[ -f "$root/desired/$name.vva" ]]; then
        source="$root/desired/$name.vva"
        b=$(measure "$name" desired "$expected" "$source")
        lines2=$(wc -l <"$source")
    else
        b=same
        lines2=$lines1
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$a" "$b" "$lines1" "$lines2" "$gap" >"$out/$name.row"
}
manifest="$root/corpus.tsv"
[[ $mode != minimal ]] || manifest="$root/minimal.tsv"
# Each job writes private logs and a row; the manifest fixes presentation order.
while IFS=$'\t' read -r name expected gap note; do
    rm -f "$out/$name.row"
    one "$name" "$expected" "$gap" "$note" &
    while (( $(jobs -pr | wc -l) >= jobs )); do wait -n; done
done <"$manifest"
wait
if [[ $mode == minimal ]]; then printf 'program\tcheck/build/native/interpreter\tgap\n'
else printf 'program\tcurrent\tdesired\tcurrent_LOC\tdesired_LOC\tgap\n'; fi
while IFS=$'\t' read -r name _; do cat "$out/$name.row"; done <"$manifest"
