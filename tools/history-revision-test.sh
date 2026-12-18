#!/bin/sh
# Revisions and the candidate gate (examples/history/revision.vva) on the native
# and interpreter routes, then replies, log bytes and object names compared.
set -eu
cd "$(dirname "$0")/.."
compiler=target/velvalia
while [ "$#" -gt 0 ]; do
    case "$1" in
        --compiler) [ "$#" -ge 2 ] || { echo "missing value for $1" >&2; exit 2; }; compiler=$2; shift 2 ;;
        *) echo "usage: sh tools/history-revision-test.sh [--compiler PATH]" >&2; exit 2 ;;
    esac
done
gate_compiler=$(realpath "$compiler")
mkdir -p target
work=$(realpath "$(mktemp -d target/history-revision-test.XXXXXX)")
trap 'rm -rf "$work"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
fixture=tools/fixtures/history-revision
source=examples/history/revision.vva
# A host below Landlock ABI 9 must refuse the confined compiler. Never infer
# lack of host support from the program under test or run a fallback compiler.
cc -Wall -Wextra -Werror "$fixture/landlock.c" -o "$work/landlock"
launch_errno=$("$work/landlock")
stdio="--grant input --grant output --grant errors --grant status"
state="--grant root=env:VELVALIA_HISTORY_STATE"
gate="--grant scratch=env:VELVALIA_HISTORY_SCRATCH --grant view=env:VELVALIA_HISTORY_SCRATCH --grant sink --grant entropy"
grants() {
    case "$1" in
        main) printf '%s %s' "$stdio" "$state" ;;
        put) printf '%s %s --grant tree=env:VELVALIA_HISTORY_TREE --grant requests=env:VELVALIA_HISTORY_REQUESTS' "$stdio" "$state" ;;
        get) printf '%s %s --grant target=env:VELVALIA_HISTORY_TARGET' "$stdio" "$state" ;;
        submit) printf '%s %s %s --grant compiler=%s' "$stdio" "$state" "$gate" "$gate_compiler" ;;
        refuse) printf '%s %s %s --grant compiler=%s' "$stdio" "$state" "$gate" "$work/refuse" ;;
        verify) printf '%s %s' "--grant output --grant errors --grant status" "$state" ;;
    esac
}
entry() { case "$1" in refuse) printf submit ;; *) printf '%s' "$1" ;; esac; }
file() { case "$1" in main) printf examples/history/main.vva ;; *) printf '%s' "$source" ;; esac; }
# The module cases (record encoding, store round trips) on both routes.
"$compiler" test examples/history --jobs 1
# A compiler grant that always fails: a velvalia program that exits 1.
printf 'pub fn main(mut status: ExitStatus) { status.set_status(1u8); }\n' >"$work/refuse.vva"
"$compiler" build "$work/refuse.vva" --library-dir library --grant status -o "$work/refuse"
for name in main put get submit refuse verify; do
    # shellcheck disable=SC2046
    "$compiler" build "$(file "$name")" --library-dir library --entry "$(entry "$name")" $(grants "$name") -o "$work/$name"
done
fail() { printf 'history-revision: %s: %s\n' "$engine" "$*" >&2; exit 1; }
# Run one process with one request line. Sets reply and code; stderr is kept.
call() {
    name=$1 request=$2
    code=0
    if [ "$engine" = native ]; then
        printf '%s\n' "$request" | "$work/$name" >"$work/out" 2>"$work/err" || code=$?
    else
        # shellcheck disable=SC2046
        printf '%s\n' "$request" | "$compiler" run "$(file "$name")" --engine interpreter --library-dir library \
            --entry "$(entry "$name")" $(grants "$name") >"$work/out" 2>"$work/err" || code=$?
    fi
    reply=$(cat "$work/out")
    printf '%s %s -> %s [%s]\n' "$name" "$request" "$reply" "$code" >>"$base/transcript"
}
expect() {
    call "$1" "$2"
    [ "$code" -eq 0 ] && [ "$reply" = "$3" ] || fail "$1 $2: expected '$3', got '$reply' (exit $code) $(cat "$work/err")"
}
# put TREE REQUESTS PARENT: sets id.
put() {
    export VELVALIA_HISTORY_TREE=$1 VELVALIA_HISTORY_REQUESTS=$2
    call put "$3"
    id=${reply#revision }
    [ "$code" -eq 0 ] && [ "$reply" = "revision $id" ] && [ "${#id}" -eq 64 ] || fail "put $1: '$reply' $(cat "$work/err")"
}
# Outcome 5: inode, size and bytes of log and head before and after a reply.
snapshot() {
    for name in log head; do
        stat -c '%i %s' "$VELVALIA_HISTORY_STATE/$name" >"$work/stat.$name"
        cp "$VELVALIA_HISTORY_STATE/$name" "$work/bytes.$name"
    done
}
unchanged() {
    for name in log head; do
        [ "$(stat -c '%i %s' "$VELVALIA_HISTORY_STATE/$name")" = "$(cat "$work/stat.$name")" ] || fail "$1 changed the $name inode or size"
        cmp -s "$VELVALIA_HISTORY_STATE/$name" "$work/bytes.$name" || fail "$1 changed the $name bytes"
    done
}
objects() { ls -A --full-time "$VELVALIA_HISTORY_STATE/objects"; }
blob() { sha256sum "$1" | cut -c1-64; }
# Trees that differ from the fixture by one comment.
for name in x y z; do
    mkdir "$work/$name"
    cp -R "$fixture/ok/." "$work/$name/"
    printf '// variant %s\n' "$name" >>"$work/$name/main.vva"
done
mkdir "$work/none"
scenario() {
    base=$work/$engine
    mkdir "$base" "$base/state" "$base/scratch"
    : >"$base/transcript"
    export VELVALIA_HISTORY_STATE=$base/state VELVALIA_HISTORY_SCRATCH=$base/scratch
    put "$fixture/r0" "$work/none" none
    r0=$id
    call main "init demo $r0"
    t0=${reply#written 0 }
    [ "$code" -eq 0 ] && [ "$reply" = "written 0 $t0" ] || fail "init: '$reply'"

    # One revision, one ID; a repeat writes nothing. Its request changes the ID.
    put "$fixture/r1" "$work/none" "$r0"
    r1=$id
    objects >"$work/objects.before"
    put "$fixture/r1" "$work/none" "$r0"
    [ "$id" = "$r1" ] || fail 'a repeated put gave another ID'
    objects | cmp -s "$work/objects.before" - || fail 'a repeated put wrote'
    put "$fixture/r1" "$fixture/request" "$r0"
    r1q=$id
    [ "$r1q" != "$r1" ] || fail 'the request did not change the ID'
    put "$fixture/bad" "$work/none" "$r1"
    bad=$id
    put "$fixture/ok" "$work/none" "$r1"
    ok=$id
    put "$work/x" "$work/none" "$ok"
    rx=$id
    put "$work/y" "$work/none" "$ok"
    ry=$id
    put "$work/z" "$work/none" "$rx"
    rz=$id

    if [ "$launch_errno" = 0 ]; then
        admit
        tip=$t3 last=3 check_at=1 check_ref=$r1 check_tree=r1
    else
        snapshot
        expect submit "A $t0 $r1 alpha" gate-unavailable
        printf 'gate unavailable: compiler launch failed: errno %s\n' "$launch_errno" |
            cmp - "$work/err" || fail 'wrong launch refusal'
        unchanged gate-unavailable
        [ -z "$(ls -A "$base/scratch")" ] || fail 'a refused checkout was left'
        expect submit "D $t0 $ok delta" not-a-child
        unchanged replies
        tip=$t0 last=0 check_at=0 check_ref=$r0 check_tree=r0
        printf 'ok history-revision %s: confined launch refused, no revision admitted\n' "$engine"
    fi
    check_objects
}
admit() {
    # The gate admits R1 and Rok and refuses Rbad.
    call submit "A $t0 $r1 alpha"
    t1=${reply#written 1 }
    [ "$code" -eq 0 ] && [ "$reply" = "written 1 $t1" ] || fail "A: '$reply' $(cat "$work/err")"
    snapshot
    expect submit "B $t1 $bad beta" gate-failed
    unchanged gate-failed
    grep -q '^FAIL ' "$work/err" || fail 'the gate output did not reach stderr'
    call submit "C $t1 $ok gamma"
    t2=${reply#written 2 }
    [ "$code" -eq 0 ] && [ "$reply" = "written 2 $t2" ] || fail "C: '$reply' $(cat "$work/err")"
    snapshot
    # A known action answers before the gate, so a failing compiler is never run.
    expect refuse "A $t0 $r1 alpha" "recorded 1 $t1"
    expect submit "D $t2 $r1q delta" not-a-child
    expect submit "E $t1 $rx epsilon" "stale 2 $t2 $ok"
    unchanged replies
    [ -z "$(ls -A "$base/scratch")" ] || fail 'a gate checkout was left'

    # Rx and Ry at the same time, in a copy of the state: one writes, one is stale.
    cp -a "$base/state" "$base/race"
    (
        export VELVALIA_HISTORY_STATE=$base/race
        for side in x y; do
            if [ "$side" = x ]; then request="X $t2 $rx xi"; else request="Y $t2 $ry upsilon"; fi
            if [ "$engine" = native ]; then
                printf '%s\n' "$request" | "$work/submit" >"$work/race.$side" 2>"$work/race-err.$side" &
            else
                # shellcheck disable=SC2046
                printf '%s\n' "$request" | "$compiler" run "$source" --engine interpreter --library-dir library \
                    --entry submit $(grants submit) >"$work/race.$side" 2>"$work/race-err.$side" &
            fi
        done
        wait
    )
    written=$(cat "$work/race.x" "$work/race.y" | grep -c '^written 3 ' || true)
    stale=$(cat "$work/race.x" "$work/race.y" | grep -c '^stale 3 ' || true)
    [ "$written" -eq 1 ] && [ "$stale" -eq 1 ] || fail "race: '$(cat "$work/race.x")' and '$(cat "$work/race.y")'"
    printf 'race X and Y -> written 3 and stale 3\n' >>"$base/transcript"
    # The same write without the race, so both engines reach the same log.
    call submit "X $t2 $rx xi"
    t3=${reply#written 3 }
    [ "$code" -eq 0 ] && [ "$reply" = "written 3 $t3" ] || fail "X: '$reply' $(cat "$work/err")"
    snapshot
}
check_objects() {
    # A missing blob of an unsubmitted revision.
    rm "$base/state/objects/$(blob "$work/z/main.vva")"
    expect submit "Z $tip $rz zeta" incomplete
    unchanged incomplete
    # Flip a byte in a logged revision, including the initial one on refusal.
    damaged=$base/state/objects/$(blob "$fixture/$check_tree/main.vva")
    cp "$damaged" "$work/saved"
    chmod u+w "$damaged"
    printf 'X' | dd of="$damaged" bs=1 seek=3 conv=notrunc status=none
    expect verify '' "incomplete $check_at"
    export VELVALIA_HISTORY_TARGET=$base/refused
    mkdir "$VELVALIA_HISTORY_TARGET"
    expect get "$check_ref" incomplete
    [ -z "$(ls -A "$VELVALIA_HISTORY_TARGET")" ] || fail 'get wrote before checking every object'
    cp "$work/saved" "$damaged"
    expect verify '' "verified $last"
    unchanged verify

    # get writes a revision into an empty directory only.
    export VELVALIA_HISTORY_TARGET=$base/checkout
    mkdir "$VELVALIA_HISTORY_TARGET"
    expect get "$ok" 'files 3'
    diff -r "$fixture/ok" "$VELVALIA_HISTORY_TARGET" || fail 'get of Rok differs from its tree'
    expect get "$ok" occupied
    unchanged get
    [ -z "$(ls -A "$base/scratch")" ] || fail 'a gate checkout was left'
}
for engine in native interpreter; do
    scenario
    printf 'ok history-revision %s: %s requests\n' "$engine" "$(wc -l <"$work/$engine/transcript")"
done
engine=both
cmp "$work/native/transcript" "$work/interpreter/transcript" || fail 'replies differ between engines'
cmp "$work/native/state/log" "$work/interpreter/state/log" || fail 'log bytes differ between engines'
ls "$work/native/state/objects" >"$work/native.names"
ls "$work/interpreter/state/objects" >"$work/interpreter.names"
cmp "$work/native.names" "$work/interpreter.names" || fail 'object names differ between engines'
printf 'ok history-revision: identical replies, log and %s object names on native and interpreter\n' "$(wc -l <"$work/native.names")"
