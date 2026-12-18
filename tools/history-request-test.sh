#!/bin/sh
# Author changes with edit, then submit through both history engines. Only
# the history program runs the dry run and candidate tests, under confinement.
set -eu
cd "$(dirname "$0")/.."
compiler=target/velvalia
case "$#:${1-}" in
    0:) ;;
    2:--compiler) compiler=$2 ;;
    *) echo "usage: sh tools/history-request-test.sh [--compiler PATH]" >&2; exit 2 ;;
esac
compiler=$(realpath "$compiler")
mkdir -p target
work=$(realpath "$(mktemp -d target/history-request-test.XXXXXX)")
trap 'rm -rf "$work"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
fixture=$PWD/tools/fixtures/history-request
requests=$fixture/requests
source=examples/history/revision.vva
cc -Wall -Wextra -Werror tools/fixtures/history-revision/landlock.c -o "$work/landlock"
launch_errno=$("$work/landlock")

# Publish into copies, with a fresh private key outside both trees. Only the
# source files and the request bytes belong to a revision.
head -c 32 /dev/urandom >"$work/key"
publish() {
    cp -R "$1" "$2"
    "$compiler" edit main.vva --source-dir "$2" --no-store --recover --store-key "$work/key" >"$work/recovery"
    "$compiler" edit main.vva --source-dir "$2" --no-store --request "$3" --store-key "$work/key" >"$work/publication"
    rm "$2/.velvalia-edit.lock" "$2/.velvalia-edit.generation"
}
publish "$fixture/base" "$work/rename" "$requests/rename/1.json"
publish "$work/rename" "$work/r2" "$requests/body/1.json"
cp -R "$work/rename" "$work/extra"
printf '// hand edit\n' >>"$work/extra/program.vva"
cp -R "$fixture/base" "$work/bump"
sed -i 's/norm/bump/g' "$work/bump/a.vva" "$work/bump/main.vva"
cp -R "$work/rename" "$work/hand"
printf '// hand edit\n' >>"$work/hand/main.vva"
mkdir "$work/none"

"$compiler" test "$source" --jobs 1
printf 'pub fn main(mut status: ExitStatus) { status.set_status(1u8); }\n' >"$work/fail.vva"
"$compiler" build "$work/fail.vva" --library-dir library --grant status -o "$work/fail"

# Build and run with precisely the same grants. The retry uses a different
# compiler, so an accidental second replay would fail.
entry() {
    executable=$1
    unit=$source
    name=$1
    set -- --grant output --grant errors --grant status --grant root=env:VELVALIA_HISTORY_STATE
    if [ "$name" != verify ]; then set -- "$@" --grant input; fi
    case "$name" in
        main) unit=examples/history/main.vva ;;
        put) set -- "$@" --grant tree=env:VELVALIA_HISTORY_TREE --grant requests=env:VELVALIA_HISTORY_REQUESTS ;;
        submit|join|join_guarded_v1|retry)
            tool=$compiler
            if [ "$name" = retry ]; then name=submit; tool=$work/fail; fi
            set -- "$@" --grant scratch=env:VELVALIA_HISTORY_SCRATCH --grant view=env:VELVALIA_HISTORY_SCRATCH \
                --grant sink --grant entropy --grant "compiler=$tool" ;;
    esac
    set -- "$unit" --library-dir library --entry "$name" "$@"
    case "$engine" in
        build) "$compiler" build "$@" -o "$work/$executable" ;;
        native) "$work/$executable" ;;
        interpreter) "$compiler" run "$@" --engine interpreter ;;
    esac
}
engine=build
for command in main put submit join join_guarded_v1 retry verify; do entry "$command"; done

fail() { printf 'history-request: %s: %s\n' "$engine" "$*" >&2; cat "$work/err" >&2; exit 1; }
call() {
    printf '%s\n' "$2" | entry "$1" >"$work/out" 2>"$work/err" || fail "$1 $2 exited $?"
    reply=$(cat "$work/out")
    printf '%s\n' "$reply" | cmp -s - "$work/out" || fail "$1: malformed reply"
    printf '%s %s -> %s\n' "$1" "$2" "$reply" >>"$base/transcript"
    [ -z "$(ls -A "$base/scratch")" ] || fail "$1 left a checkout"
}
put() {
    export VELVALIA_HISTORY_TREE=$1 VELVALIA_HISTORY_REQUESTS=$2
    call put "$3"
    id=${reply#revision }
    [ "$reply" = "revision $id" ] && [ "${#id}" -eq 64 ] || fail "put $1: '$reply'"
}
written() {
    tip=${reply#"written $1 "}
    [ "$reply" = "written $1 $tip" ] && [ "${#tip}" -eq 64 ] || fail "expected written $1, got '$reply'"
}
# A refusal or a read must leave the original files in place, byte for byte.
unchanged() {
    for file in log head; do
        stat -c '%i %s' "$base/state/$file" >"$work/stat.$file"
        cp "$base/state/$file" "$work/$file"
    done
    call "$1" "$2"
    [ "$reply" = "$3" ] || fail "$1 $2: expected '$3', got '$reply'"
    for file in log head; do
        stat -c '%i %s' "$base/state/$file" | cmp -s - "$work/stat.$file" || fail "$3 changed the $file inode or size"
        cmp -s "$base/state/$file" "$work/$file" || fail "$3 changed the $file bytes"
    done
}
scenario() {
    base=$work/$engine
    mkdir "$base" "$base/state" "$base/scratch"
    export VELVALIA_HISTORY_STATE=$base/state VELVALIA_HISTORY_SCRATCH=$base/scratch
    put "$fixture/base" "$work/none" none
    r0=$id
    call main "init demo $r0"
    written 0
    t0=$tip

    put "$work/extra" "$requests/rename" "$r0"
    if [ "$launch_errno" != 0 ]; then
        unchanged submit "extra $t0 $id comment" gate-unavailable
        printf 'gate unavailable: compiler launch failed: errno %s\n' "$launch_errno" |
            cmp - "$work/err" || fail 'wrong launch refusal'
        printf 'ok history-request %s: confined launch refused, no revision admitted\n' "$engine"
        return
    fi
    unchanged submit "extra $t0 $id comment" not-a-replay
    put "$work/bump" "$requests/rename" "$r0"
    unchanged submit "bump $t0 $id other-name" not-a-replay
    put "$work/rename" "$requests/absent" "$r0"
    unchanged submit "absent $t0 $id missing" request-refused
    grep -q 'E_EDIT_IDENTITY' "$work/err" || fail 'missing edit refusal'
    put "$work/rename" "$requests/two" "$r0"
    unchanged submit "two $t0 $id multiple" unsupported-requests
    [ ! -s "$work/err" ] || fail 'unexpected compiler output for two requests'

    put "$work/rename" "$requests/rename" "$r0"
    r1=$id
    call submit "A $t0 $r1 rename"
    written 1
    t1=$tip
    grep -q '^transaction source-before=.* mode=dry-run$' "$work/err" || fail 'missing dry run'
    put "$work/r2" "$requests/body" "$r1"
    unchanged submit "B $t1 $id body" gate-failed
    grep -q '^transaction source-before=.* mode=dry-run$' "$work/err" || fail 'body did not replay'
    grep -q '^FAIL ' "$work/err" || fail 'missing test failure'
    put "$work/hand" "$work/none" "$r1"
    call submit "C $t1 $id hand"
    written 2
    unchanged retry "A $t0 $r1 rename" "recorded 1 $t1"
    [ ! -s "$work/err" ] || fail 'unexpected output on retry'
    unchanged verify '' 'verified 2'
    printf 'ok history-request %s: two mismatches, absent and multiple refused, rename written 1, body gate-failed, hand written 2, recorded 1, verified 2\n' "$engine"
}
# Author the expected trees independently of edit. Reuse the old name in
# the same transaction as the rename. Only extra's body varies in the pair.
cp -R "$work/rename" "$work/left"
printf '\npub fn norm(value: i64) -> i64 { value + 10i64 }\n' >>"$work/left/a.vva"
for change in caller constant failing; do
    cp -R "$fixture/base" "$work/$change"
    cp -R "$work/left" "$work/left-$change"
    for tree in "$work/$change" "$work/left-$change"; do
        case "$change" in
            caller) printf '\npub fn extra() -> i64 { a::norm(5i64) }\n' >>"$tree/main.vva" ;;
            constant) printf '\npub fn extra() -> i64 { 5i64 + 1i64 }\n' >>"$tree/main.vva" ;;
            failing) sed -i 's/^fn adds_one().*/fn adds_one() { assert!(false); }/' "$tree/main.vva" ;;
        esac
    done
done
cp -R "$fixture/base" "$work/plus"
cp -R "$work/caller" "$work/plus-caller"
for tree in plus plus-caller; do
    printf '\npub fn plus(value: i64) -> i64 { value + 2i64 }\n' >>"$work/$tree/a.vva"
done
cp -R "$fixture/base" "$work/partial"
cp -R "$work/plus" "$work/plus-partial"
for tree in partial plus-partial; do
    printf '\npub fn extra<T>(value: T) -> T { value }\n' >>"$work/$tree/main.vva"
done
cp -R "$work/left-caller" "$work/caller-left"
sed -i '/^pub fn extra()/s/a::norm(/a::normalize(/' "$work/caller-left/main.vva"
cp -R "$work/caller-left" "$work/caller-renamed"
cp "$work/rename/a.vva" "$work/caller-renamed/a.vva"

# Check both full results even on hosts that cannot launch ForeignCommand.
# The old test passes in each. The new caller distinguishes them.
for engine in native interpreter; do
    for tree in caller left-caller caller-left left-constant caller-renamed; do
        expect=6
        if [ "$tree" = left-caller ]; then expect=15; fi
        "$compiler" test "$work/$tree" --engine "$engine" --jobs 1 >"$work/tests"
        "$compiler" run "$work/$tree/main.vva" --entry extra --engine "$engine" >"$work/value"
        printf '%s\n' "$expect" | cmp - "$work/value" || fail "$tree extra did not return $expect"
    done
done

# Check the two final main.vva hashes against independently authored bytes.
# The forward result is the proposed child. The reverse can differ.
orders() {
    [ "$(grep -c '^transaction source-before=.* mode=dry-run$' "$work/err")" = 4 ] || fail 'expected four dry runs'
    if grep -q ' level=source-claim reference-coverage=' "$work/err"; then fail 'unexpected preview targets during replay'; fi
    before=$(sha256sum "$work/left/main.vva" | cut -c1-64)
    after=$(sha256sum "$work/left-$1/main.vva" | cut -c1-64)
    grep -Fxq "\"parent/main.vva\" level=source-claim file before=$before after=$after" "$work/err" || fail 'missing forward result'
    before=$(sha256sum "$work/$1/main.vva" | cut -c1-64)
    after=$(sha256sum "$work/$2/main.vva" | cut -c1-64)
    if [ "$before" != "$after" ]; then
        grep -Fxq "\"parent/main.vva\" level=source-claim file before=$before after=$after" "$work/err" || fail 'missing reverse result'
    fi
}
start_history() {
    base=$work/$engine-$1
    mkdir "$base" "$base/state" "$base/scratch"
    export VELVALIA_HISTORY_STATE=$base/state VELVALIA_HISTORY_SCRATCH=$base/scratch
    put "$fixture/base" "$work/none" none
    root=$id
    call main "init demo $root"
    written 0
    initial=$tip
}
joins() {
    start_history join
    put "$work/left" "$requests/reuse" "$root"
    current=$id
    if [ "$launch_errno" = 0 ]; then
        call submit "A $initial $current reuse"
    else
        # Set up a sibling without claiming a tested admission on this host.
        call main "advance A $initial $current reuse"
    fi
    written 1
    start=$tip
    put "$work/caller" "$requests/caller" "$root"
    caller=$id
    put "$work/left-caller" "$requests/caller" "$current"
    divergent=$id
    unchanged submit "B $initial $caller extra" "stale 1 $start $current"
    unchanged submit "B $start $caller extra" not-a-child
    unchanged join "B $initial $divergent $caller extra" "stale 1 $start $current"
    unchanged join "B $start $divergent $current extra" not-siblings
    unchanged join "B $start $divergent bad extra" invalid
    if [ "$launch_errno" != 0 ]; then
        unchanged join "B $start $divergent $caller extra" gate-unavailable
        printf 'gate unavailable: compiler launch failed: errno %s\n' "$launch_errno" |
            cmp - "$work/err" || fail 'wrong join launch refusal'
        printf 'ok history-join %s: confined launch refused, no join admitted\n' "$engine"
        return
    fi

    unchanged join "B $start $divergent $caller extra" join-held
    orders caller caller-left
    if grep -q '^ok .* tests' "$work/err"; then fail 'tested a held join'; fi
    put "$work/constant" "$requests/constant" "$root"
    sibling=$id
    put "$work/left-constant" "$requests/constant" "$current"
    child=$id
    unchanged join "B $start $child $caller extra" not-a-replay
    [ ! -s "$work/err" ] || fail 'ran compiler for a substituted request'
    put "$work/constant" "$work/none" "$root"
    unchanged join "B $start $child $id extra" unsupported-requests
    put "$work/left-constant" "$work/none" "$current"
    unchanged join "B $start $id $sibling extra" unsupported-requests
    put "$work/left-constant" "$requests/constant" "$root"
    unchanged join "B $start $child $id extra" not-a-replay
    mv "$base/state/objects/$sibling" "$work/missing"
    unchanged join "B $start $child $sibling extra" incomplete
    mv "$work/missing" "$base/state/objects/$sibling"

    put "$work/failing" "$requests/failing" "$root"
    failing=$id
    put "$work/left-failing" "$requests/failing" "$current"
    unchanged join "B $start $id $failing failing" gate-failed
    orders failing left-failing
    grep -q '^FAIL ' "$work/err" || fail 'missing joined test failure'

    call join "B $start $child $sibling extra"
    written 2
    orders constant left-constant
    grep -q '^ok 1 test' "$work/err" || fail 'joined tests did not run'
    unchanged join "B $start $child $sibling extra" "recorded 2 $tip"
    [ ! -s "$work/err" ] || fail 'replayed a recorded join'
    unchanged join "B $start $child $caller extra" action-conflict
    unchanged submit "B $start $child $sibling extra" action-conflict
    unchanged main show "demo 2 $tip $child"
    unchanged verify '' 'verified 2'
    printf 'ok history-join %s: 15 vs 6 held, failed test refused, 6 vs 6 written 2, recorded 2, verified 2\n' "$engine"
}
# Same original and resulting files as the held 15 vs 6 case. Explicit
# replacements leave the new call untouched in both orders. This is a known
# wrong admission: the caller's author saw 6 and the admitted child gives 15.
explicit() {
    start_history explicit
    put "$work/left" "$requests/explicit" "$root"
    current=$id
    call submit "A $initial $current explicit"
    written 1
    put "$work/caller" "$requests/caller" "$root"
    caller=$id
    put "$work/left-caller" "$requests/caller" "$current"
    unchanged join_guarded_v1 "B $tip $id $caller extra" join-held
    grep -Fq '"reason":"TARGET_CHANGED"' "$work/err" || fail 'missing rebound target'
    grep -Fq '"owner":"value@extra"' "$work/err" || fail 'wrong owner'
    if grep -q '^ok .* test' "$work/err"; then fail 'tested a held join'; fi
    call join "B $tip $id $caller extra"
    written 2
    orders caller left-caller
    grep -q '^ok 1 test' "$work/err" || fail 'explicit child tests did not run'
    printf 'ok history-join %s: explicit replacements admit 15 in both orders despite original 6\n' "$engine"
}
guarded() {
    start_history guarded
    put "$work/plus" "$requests/plus" "$root"
    current=$id
    call submit "A $initial $current plus"
    written 1
    start=$tip
    put "$work/partial" "$requests/partial" "$root"
    partial=$id
    put "$work/plus-partial" "$requests/partial" "$current"
    unchanged join_guarded_v1 "B $start $id $partial partial" join-held
    grep -Fq '"reason":"EVIDENCE_UNAVAILABLE"' "$work/err" || fail 'accepted partial coverage'
    if grep -q '^ok .* test' "$work/err"; then fail 'tested a partial join'; fi
    put "$work/caller" "$requests/caller" "$root"
    sibling=$id
    put "$work/plus-caller" "$requests/caller" "$current"
    child=$id
    call join_guarded_v1 "B $start $child $sibling extra"
    written 2
    grep -q '^ok 1 test' "$work/err" || fail 'guarded child tests did not run'
    unchanged join_guarded_v1 "B $start $child $sibling extra" "recorded 2 $tip"
    [ ! -s "$work/err" ] || fail 'guarded retry replayed'
    unchanged join "B $start $child $sibling extra" action-conflict
    unchanged verify '' 'verified 2'
    printf 'ok history-guarded %s: disjoint writes, guarded retry and legacy conflict\n' "$engine"
}
# Without name reuse the caller can only be added before the rename. Propose
# that same tree each way. Only a failure in the reverse order is join-held.
one_order() {
    start_history "$1-first"
    put "$work/$1" "$requests/$1" "$root"
    current=$id
    call submit "A $initial $current $1"
    written 1
    put "$work/$2" "$requests/$2" "$root"
    sibling=$id
    put "$work/caller-renamed" "$requests/$2" "$current"
    unchanged join "B $tip $id $sibling $2" "$3"
    [ "$(grep -c '^transaction source-before=.* mode=dry-run$' "$work/err")" = "$4" ] || fail 'wrong refused order'
    grep -Fq 'E_NAME unresolved name a::norm' "$work/err" || fail 'missing unresolved name'
    printf 'ok history-join %s: %s after %s gets %s\n' "$engine" "$2" "$1" "$3"
}
suites='join'
if [ "$launch_errno" = 0 ]; then suites='join explicit guarded rename-first caller-first'; fi
for engine in native interpreter; do
    if [ "$launch_errno" = 0 ]; then
        explicit
        guarded
    fi
    joins
    if [ "$launch_errno" = 0 ]; then
        one_order rename caller request-refused 2
        one_order caller rename join-held 3
    fi
    for suite in $suites; do
        ls -A "$work/$engine-$suite/state/objects" >"$work/$engine-$suite/names"
    done
    scenario
    ls -A "$base/state/objects" >"$base/names"
done
engine=both
for file in transcript state/log state/head names; do
    for suite in $suites; do
        cmp "$work/native-$suite/$file" "$work/interpreter-$suite/$file" || fail "$suite $file differs between engines"
    done
    cmp "$work/native/$file" "$work/interpreter/$file" || fail "$file differs between engines"
done
printf 'ok history-request: identical replies, log and %s object names on native and interpreter\n' "$(wc -l <"$work/native/names")"
