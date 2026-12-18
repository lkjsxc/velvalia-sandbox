#!/bin/sh
# Guarded history reference (examples/history): the five storage outcomes on the
# native and interpreter routes, then both transcripts and every log compared.
set -eu
cd "$(dirname "$0")/.."
compiler=target/velvalia
while [ "$#" -gt 0 ]; do
    case "$1" in
        --compiler) [ "$#" -ge 2 ] || { echo "missing value for $1" >&2; exit 2; }; compiler=$2; shift 2 ;;
        *) echo "usage: sh tools/history-test.sh [--compiler PATH]" >&2; exit 2 ;;
    esac
done
mkdir -p target
work=$(mktemp -d target/history-test.XXXXXX)
trap 'rm -rf "$work"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
source=examples/history/main.vva
grants="--grant input --grant output --grant errors --grant status --grant root=env:VELVALIA_HISTORY_STATE"
# The manifest build route and the record/head encoding cases, on both routes.
"$compiler" test examples/history --jobs 1
for entry in main cut; do
    # shellcheck disable=SC2086
    "$compiler" build "$source" --library-dir library --entry "$entry" $grants -o "$work/$entry"
done
fail() { printf 'history: %s: %s\n' "$engine" "$*" >&2; exit 1; }
ref() {
    text=
    while [ "${#text}" -lt 64 ]; do text=$text$1; done
    printf '%s' "$text"
}
r0=$(ref 0); r1=$(ref 1); r2=$(ref 2); r3=$(ref 3)
# Run one process with one request line. Sets reply and code; stderr is kept.
call() {
    entry=$1 state=$2 request=$3
    code=0
    if [ "$engine" = native ]; then
        printf '%s\n' "$request" | VELVALIA_HISTORY_STATE=$state "$work/$entry" >"$work/out" 2>"$work/err" || code=$?
    else
        # shellcheck disable=SC2086
        printf '%s\n' "$request" | VELVALIA_HISTORY_STATE=$state "$compiler" run "$source" --engine interpreter \
            --library-dir library --entry "$entry" $grants >"$work/out" 2>"$work/err" || code=$?
    fi
    reply=$(cat "$work/out")
    printf '%s %s -> %s [%s]\n' "$entry" "$request" "$reply" "$code" >>"$base/transcript"
}
expect() {
    call main "$1" "$2"
    [ "$code" -eq 0 ] && [ "$reply" = "$3" ] || fail "$2: expected '$3', got '$reply' (exit $code) $(cat "$work/err")"
}
# A crashed or failed writer: no reply line and a nonzero exit.
silent() {
    call "$1" "$2" "$3"
    [ "$code" -ne 0 ] && [ ! -s "$work/out" ] || fail "$3: expected no reply, got '$reply' (exit $code)"
}
# Outcome 5: inode, size and bytes of log and head before and after a reply.
snapshot() {
    for file in log head; do
        stat -c '%i %s' "$1/$file" >"$work/stat.$file"
        cp "$1/$file" "$work/bytes.$file"
    done
}
unchanged() {
    for file in log head; do
        [ "$(stat -c '%i %s' "$1/$file")" = "$(cat "$work/stat.$file")" ] || fail "$2 changed the $file inode or size"
        cmp -s "$1/$file" "$work/bytes.$file" || fail "$2 changed the $file bytes"
    done
    [ ! -e "$1/.head-next" ] || fail "$2 left a staged head"
}
refuse() {
    snapshot "$1"
    for request in show "advance D $t2 $r1 delta" "init demo $r0"; do
        expect "$1" "$request" damaged
        grep -Fqx "damaged: $2" "$work/err" || fail "$1: expected reason '$2', got '$(cat "$work/err")'"
    done
    unchanged "$1" damaged
}
scenario() {
    base=$work/$engine
    mkdir "$base"
    : >"$base/transcript"
    s=$base/main
    mkdir "$s"
    expect "$s" 'advance A 0000000000000000000000000000000000000000000000000000000000000000 '"$r1"' alpha' no-history
    expect "$s" show no-history
    [ ! -e "$s/log" ] && [ ! -e "$s/head" ] || fail 'a read created the log or head'
    expect "$s" 'show extra' invalid
    call main "$s" "init demo $r0"
    t0=${reply#written 0 }
    [ "$code" -eq 0 ] && [ "$reply" = "written 0 $t0" ] && [ "${#t0}" -eq 64 ] || fail "init: '$reply'"
    root=$(stat -c %s "$s/log")
    snapshot "$s"
    expect "$s" "init again $r1" exists
    unchanged "$s" exists
    expect "$s" show "demo 0 $t0 $r0"

    # A and B both name tip 0. A writes; B is stale and writes nothing.
    call main "$s" "advance A $t0 $r1 alpha"
    t1=${reply#written 1 }
    [ "$code" -eq 0 ] && [ "$reply" = "written 1 $t1" ] && [ "${#t1}" -eq 64 ] || fail "A: '$reply'"
    snapshot "$s"
    expect "$s" "advance B $t0 $r2 beta" "stale 1 $t1 $r1"
    unchanged "$s" stale
    expect "$s" show "demo 1 $t1 $r1"
    unchanged "$s" show

    # C cut at three steps. Each retry settles C exactly once.
    cp -a "$s" "$base/uncut"
    c="advance C $t1 $r3 gamma event with spaces"
    call main "$base/uncut" "$c"
    t2=${reply#written 2 }
    [ "$code" -eq 0 ] && [ "$reply" = "written 2 $t2" ] && [ "${#t2}" -eq 64 ] || fail "C: '$reply'"
    full=$(stat -c %s "$base/uncut/log")
    before=$(stat -c %s "$s/log")
    cp -a "$s" "$base/cut-record"
    silent cut "$base/cut-record" "record $c"
    size=$(stat -c %s "$base/cut-record/log")
    [ "$size" -gt "$before" ] && [ "$size" -lt "$full" ] || fail "mid-record cut left $size bytes"
    expect "$base/cut-record" "$c" "written 2 $t2"
    cp -a "$s" "$base/cut-sync"
    silent cut "$base/cut-sync" "sync $c"
    grep -q '^uncertain ' "$work/err" || fail 'failed head publication did not print uncertain'
    [ "$(stat -c %s "$base/cut-sync/log")" -eq "$full" ] || fail 'record was not synced before head publication'
    cmp -s "$s/head" "$base/cut-sync/head" || fail 'head moved before publication'
    expect "$base/cut-sync" "$c" "recorded 2 $t2"
    cp -a "$s" "$base/cut-head"
    silent cut "$base/cut-head" "head $c"
    snapshot "$base/cut-head"
    expect "$base/cut-head" "$c" "recorded 2 $t2"
    unchanged "$base/cut-head" recorded
    for cut in record sync head; do
        cmp -s "$base/uncut/log" "$base/cut-$cut/log" || fail "cut $cut log differs from one uncut write"
        cmp -s "$base/uncut/head" "$base/cut-$cut/head" || fail "cut $cut head differs from one uncut write"
        [ ! -e "$base/cut-$cut/.head-next" ] || fail "cut $cut left a staged head"
    done
    # Past head nothing was acknowledged. A crash or failed sync can leave zeros or
    # stale bytes there; opening truncates them instead of answering damaged.
    mkdir "$base/tail-zeros" "$base/tail-flip"
    cp "$s/log" "$s/head" "$base/tail-zeros/"
    head -c $((full - before)) /dev/zero >>"$base/tail-zeros/log"
    cp "$base/uncut/log" "$s/head" "$base/tail-flip/"
    printf 'X' | dd of="$base/tail-flip/log" bs=1 seek=$((before + 97)) conv=notrunc status=none
    for tail in zeros flip; do
        expect "$base/tail-$tail" show "demo 1 $t1 $r1"
        cmp -s "$s/log" "$base/tail-$tail/log" || fail "tail $tail was not truncated to head"
        expect "$base/tail-$tail" "$c" "written 2 $t2"
        cmp -s "$base/uncut/log" "$base/tail-$tail/log" || fail "tail $tail retry differs from one uncut write"
    done

    # After the tip moves, known actions answer from their own records.
    s=$base/uncut
    snapshot "$s"
    expect "$s" "advance A $t0 $r1 alpha" "recorded 1 $t1"
    expect "$s" "advance A $t0 $r2 alpha" action-conflict
    expect "$s" "advance A $t0 $r1 alphb" action-conflict
    expect "$s" "advance B $t0 $r2 beta" "stale 2 $t2 $r3"
    expect "$s" "$c" "recorded 2 $t2"
    expect "$s" show "demo 2 $t2 $r3"
    unchanged "$s" replies
    # The tip is the SHA-256 of the last record, which the record also carries.
    last=$((full - before))
    [ "$(tail -c "$last" "$s/log" | head -c $((last - 32)) | sha256sum | cut -c1-64)" = "$t2" ] || fail 'tip is not the last record digest'
    [ "$(tail -c 32 "$s/log" | od -An -v -tx1 | tr -d ' \n')" = "$t2" ] || fail 'record trailer is not its tip'

    # Damage refuses every request and writes nothing.
    mkdir "$base/flip"
    cp "$s/log" "$s/head" "$base/flip/"
    # One byte inside record 1 (its 98th), which stays a complete record.
    printf 'X' | dd of="$base/flip/log" bs=1 seek=$((root + 97)) conv=notrunc status=none
    for length in $((full - 1)) "$before"; do
        mkdir "$base/short-$length"
        cp "$s/log" "$s/head" "$base/short-$length/"
        truncate -s "$length" "$base/short-$length/log"
    done
    refuse "$base/flip" 'record checksum mismatch'
    refuse "$base/short-$((full - 1))" 'head points beyond the log'
    refuse "$base/short-$before" 'head points beyond the log'
}
for engine in native interpreter; do
    scenario
    printf 'ok history %s: %s requests\n' "$engine" "$(wc -l <"$work/$engine/transcript")"
done
engine=both
cmp "$work/native/transcript" "$work/interpreter/transcript" || fail 'replies differ between engines'
logs=0
for log in "$work"/native/*/log; do
    case_dir=$(basename "$(dirname "$log")")
    cmp "$log" "$work/interpreter/$case_dir/log" || fail "$case_dir log bytes differ between engines"
    logs=$((logs + 1))
done
printf 'ok history: identical replies and %s logs on native and interpreter\n' "$logs"
