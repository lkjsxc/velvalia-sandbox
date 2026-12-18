#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=target/velvalia
confinement=0
while (($#)); do
    case "$1" in
        --compiler) compiler=$2; shift 2 ;;
        --confinement) confinement=1; shift ;;
        *) printf 'usage: %s [--compiler PATH] [--confinement]\n' "$0" >&2; exit 2 ;;
    esac
done
work=$(mktemp -d "$PWD/target/programs-read-roots.XXXXXX")
child=
stage=setup engine=none
cleanup() {
    local code=$?
    trap - EXIT HUP INT TERM
    if [[ -n "$child" ]]; then
        # Each recorded child is our non-foreground timeout process-group leader.
        kill -KILL -- "-$child" 2>/dev/null || kill -KILL "$child" 2>/dev/null || true
        wait "$child" 2>/dev/null || true
    fi
    if ((code)); then
        # Diagnostic only: name the stage and engine that failed (no paths, environment or file contents).
        printf 'read-roots-test: failed stage=%s engine=%s exit=%s\n' "${stage:-setup}" "${engine:-none}" "$code" >&2
        for log in "$work/build.err" "$work/output" "$work/error"; do [[ ! -f "$log" ]] || cat "$log" >&2; done
    fi
    rm -rf -- "$work"
    exit "$code"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
started=$(date +%s%N)
before=$(cat /proc/loadavg)
export RO_ROOT="$work/root"
read_grants=(--grant root=env:RO_ROOT --grant input --grant output)
write_grants=(--grant root=env:RO_ROOT --grant output)
stage=read-root-build engine=none
"$compiler" build tests/fixtures/authority/read_root.vva --library-dir library --no-store "${read_grants[@]}" -o "$work/read" 2>"$work/build.err"
stage=file-seek-build
"$compiler" build tests/fixtures/authority/file_seek.vva --library-dir library --no-store "${write_grants[@]}" -o "$work/seek" 2>>"$work/build.err"
stage=authority
"$compiler" authority tests/fixtures/authority/read_root.vva --library-dir library >"$work/authority"
grep -q 'root: ReadDirectory' "$work/authority"
if grep -Eq '(^| )file_(write|set_private|executable|truncate|lock)' "$work/authority"; then
    printf 'read-root authority contains mutation\n' >&2; exit 1
fi
for engine in standalone native interpreter; do
    stage=read-root-engines
    mkdir -p "$work/root/sub"
    printf 'outside\n' >"$work/outside.txt"
    printf 'before\n' >"$work/root/snapshot"
    touch -d '@1' "$work/root/snapshot"
    printf 'after\n' >"$work/root/next"
    touch -d '@2' "$work/root/next"
    printf 'inside\n' >"$work/root/sub/nested"
    printf 'old\n' >"$work/root/old-time"
    touch -d '@-1' "$work/root/old-time"
    ln -s ../outside.txt "$work/root/escape"
    ln -s sub/nested "$work/root/inside-link"
    ln -s sub "$work/root/sub-link"
    mkfifo "$work/root/pipe" "$work/control"
    exec 9<>"$work/control"
    if [[ "$engine" = standalone ]]; then
        timeout --kill-after=1s 20s "$work/read" <"$work/control" 9>&- >"$work/output" 2>"$work/error" &
    else
        timeout --kill-after=1s 20s "$compiler" run tests/fixtures/authority/read_root.vva --library-dir library --no-store "${read_grants[@]}" --engine "$engine" <"$work/control" 9>&- >"$work/output" 2>"$work/error" &
    fi
    child=$!
    ready=no
    for ((attempt=0;attempt<1000;attempt++)); do
        if grep -q '^opened$' "$work/output"; then ready=yes; break; fi
        kill -0 "$child" 2>/dev/null || break
        sleep 0.01
    done
    [[ "$ready" = yes ]]
    mv "$work/root" "$work/retained"
    mv "$work/retained/next" "$work/retained/snapshot"
    printf 'x' >&9
    wait "$child"
    child=
    exec 9>&-
    mv "$work/retained" "$work/root"
    printf 'opened\nok read roots\n' >"$work/expected"
    cmp "$work/expected" "$work/output"
    test ! -s "$work/error"
    rm -f "$work/control"
    stage=file-seek-engines
    printf 'protected\n' >"$work/root/protected"
    ln -s protected "$work/root/link"
    if [[ "$engine" = standalone ]]; then
        "$work/seek" >"$work/output"
    else
        "$compiler" run tests/fixtures/authority/file_seek.vva --library-dir library --no-store "${write_grants[@]}" --engine "$engine" >"$work/output"
    fi
    printf 'ok file seek\n' >"$work/expected"
    cmp "$work/expected" "$work/output"
    printf 'protected\n' >"$work/expected"
    cmp "$work/expected" "$work/root/protected"
    rm -rf -- "$work/root"
done
# A root grant refuses synthetic symlinks at both final and intermediate components.
stage=in-root-link-refusal engine=none
mkdir -p "$work/root/sub"
ln -s root "$work/link"
printf 'pub fn main(_root: ReadDirectory, _errors: Stderr) {}\n' >"$work/acquire.vva"
for path in "$work/link" "$work/link/sub"; do
    for grant in "$path" env:RO_ROOT; do
        for engine in native interpreter; do
            status=0
            RO_ROOT="$path" timeout --kill-after=1s 20s "$compiler" run "$work/acquire.vva" \
                --no-store --grant "_root=$grant" --grant _errors --engine "$engine" \
                >"$work/output" 2>"$work/error" || status=$?
            [[ "$status" == 1 && ! -s "$work/output" ]]
            grep -Fq 'openat: ENOTDIR (20)' "$work/error"
        done
    done
done
# A program directory resolves a relative read-root grant from its own directory.
stage=relative-read-root engine=none
mkdir -p "$work/relative/data"
printf 'relative\n' >"$work/relative/data/body"
cat >"$work/relative/main.vva" <<'SOURCE'
pub fn main(mut root: ReadDirectory) {
    assert!(root.open("body").unwrap().read_to_end().unwrap().as_slice() == b"relative\n");
}
SOURCE
cat >"$work/relative/program.vva" <<'MANIFEST'
pub const SOURCE: &str = "main.vva";
pub const ENTRY: &str = "main";
pub const GRANTS: &[&str] = &["root=data"];
pub const CASES: &[&str] = &[];
MANIFEST
"$compiler" build "$work/relative" --library-dir library --no-store -o "$work/relative-run" 2>"$work/build.err"
"$work/relative-run"
stage=enosys-fallback engine=none
if ((confinement)); then
cc -std=c11 -O2 -Wall -Wextra -Werror tools/openat2-unavailable.c -o "$work/no-openat2"
export RO_OUTSIDE="$work/outside/value"
fallback_grants=(--grant root=env:RO_ROOT --grant read_root=env:RO_ROOT --grant input --grant output --grant absolute_path=RO_OUTSIDE)
"$compiler" build tests/fixtures/authority/read_root_fallback.vva --library-dir library --no-store "${fallback_grants[@]}" -o "$work/fallback" 2>"$work/build.err"
for engine in standalone native interpreter; do
    mkdir -p "$work/root/sub" "$work/root/anchor" "$work/outside"
    printf 'protected\n' >"$work/root/protected"
    printf 'inside\n' >"$work/root/anchor/value"
    printf 'outside\n' >"$work/outside/value"
    printf 'outside\n' >"$work/outside.txt"
    ln -s protected "$work/root/inside-link"
    ln -s ../outside.txt "$work/root/escape"
    ln -s sub "$work/root/link-sub"
    mkfifo "$work/root/pipe" "$work/control"
    exec 9<>"$work/control"
    if [[ "$engine" = standalone ]]; then
        timeout --kill-after=1s 20s "$work/no-openat2" "$work/fallback" <"$work/control" 9>&- >"$work/output" 2>"$work/error" &
    else
        timeout --kill-after=1s 20s "$work/no-openat2" "$compiler" run tests/fixtures/authority/read_root_fallback.vva --library-dir library --no-store "${fallback_grants[@]}" --engine "$engine" <"$work/control" 9>&- >"$work/output" 2>"$work/error" &
    fi
    child=$!
    ready=no
    for ((attempt=0;attempt<1000;attempt++)); do
        if grep -q '^anchored$' "$work/output"; then ready=yes; break; fi
        kill -0 "$child" 2>/dev/null || break
        sleep 0.01
    done
    [[ "$ready" = yes ]]
    mv "$work/root/anchor" "$work/root/renamed"
    ln -s ../outside "$work/root/anchor"
    printf 'x' >&9
    wait "$child"
    child=
    exec 9>&-
    printf 'anchored\nok fallback\n' >"$work/expected"
    cmp "$work/expected" "$work/output"
    test ! -s "$work/error"
    printf 'protected\n' >"$work/expected"
    cmp "$work/expected" "$work/root/protected"
    printf 'outside\n' >"$work/expected"
    cmp "$work/expected" "$work/outside/value"
    test "$(stat -c %a "$work/root/sub/private")" = 600
    rm -rf -- "$work/root"
    rm -f "$work/control"
done
fi
# Lexical forms: openat2 admits in-root `..`, doubled and trailing separators;
# the fallback refuses them (EXDEV for `..`, EINVAL for empty components).
stage=lexical-routes engine=none
mkdir -p "$work/lexical/sub"
printf 'value\n' >"$work/lexical/value"
printf 'value\n' >"$work/lexical/sub/value"
"$compiler" build tests/fixtures/authority/lexical_routes.vva --library-dir library --no-store --grant "root=$work/lexical" --grant output -o "$work/lexical-run" 2>"$work/build.err"
for engine in standalone native interpreter; do
    if [[ "$engine" = standalone ]]; then
        command=("$work/lexical-run")
    else
        command=("$compiler" run tests/fixtures/authority/lexical_routes.vva --library-dir library --no-store --engine "$engine" --grant "root=$work/lexical" --grant output)
    fi
    timeout --kill-after=1s 20s "${command[@]}" >"$work/output" 2>"$work/error"
    printf '0|0|0|0|0\n' | cmp - "$work/output"
    if ((confinement)); then
        timeout --kill-after=1s 20s "$work/no-openat2" "${command[@]}" >"$work/output" 2>"$work/error"
        printf '18|22|0|22|0\n' | cmp - "$work/output"
    fi
done
# World.open_executable follows host links like World.directory; a root never does.
stage=open-executable engine=none
mkdir -p "$work/tools"
cp "$(readlink -f /bin/sh)" "$work/tools/real"
ln -s real "$work/tools/link"
ln -s tools "$work/linked-tools"
"$compiler" build tests/fixtures/authority/open_executable.vva --library-dir library --no-store -o "$work/open-executable" 2>"$work/build.err"
"$compiler" authority tests/fixtures/authority/open_executable.vva --library-dir library >"$work/authority"
grep -q 'world_open_executable' "$work/authority"
launchers=("")
if ((confinement)); then launchers+=("$work/no-openat2"); fi
for launcher in "${launchers[@]}"; do
    for engine in standalone native interpreter; do
        if [[ "$engine" = standalone ]]; then
            command=("$work/open-executable" "$work/tools" "$work/linked-tools/link")
        else
            command=("$compiler" run tests/fixtures/authority/open_executable.vva --library-dir library --no-store --engine "$engine" -- "$work/tools" "$work/linked-tools/link")
        fi
        if [[ -n "$launcher" ]]; then command=("$launcher" "${command[@]}"); fi
        timeout --kill-after=1s 20s "${command[@]}" >"$work/output" 2>"$work/error"
        printf 'ran|ran|' | cmp - "$work/output"
        test ! -s "$work/error"
    done
done
printf '#[authority(file_close)]\npub fn main(mut world: World) { drop(world.open_executable("/bin/sh")); }\n' >"$work/ceiling.vva"
if "$compiler" check "$work/ceiling.vva" --library-dir library --no-store >"$work/output" 2>"$work/error"; then
    printf 'accepted a ceiling omitting world_open_executable\n' >&2; exit 1
fi
grep -q 'E_AUTHORITY.*world_open_executable' "$work/error"
sed -i 's/authority(/authority(world_open_executable, /' "$work/ceiling.vva"
"$compiler" check "$work/ceiling.vva" --library-dir library --no-store >"$work/output" 2>"$work/error"
printf 'pub fn main(mut world: World) { let mut root = world.directory("/").unwrap(); drop(root.open_executable("bin/sh")); }\n' >"$work/receiver.vva"
if "$compiler" check "$work/receiver.vva" --library-dir library --no-store >"$work/output" 2>"$work/error"; then
    printf 'a Directory opened a program by host resolution\n' >&2; exit 1
fi
# Checked IR refuses a world_open_executable call with the wrong receiver,
# path, result slot or arity, independent of the source front end.
stage=open-executable-checked-ir engine=none
"$compiler" ir tests/fixtures/authority/open_executable.vva --library-dir library --no-store -o "$work/open-executable.vvair" 2>"$work/build.err"
"$compiler" check "$work/open-executable.vvair" --no-library --no-store >"$work/output" 2>"$work/error"
call='intrinsic \([0-9]*\) "world_open_executable" \([0-9]*\) \([0-9]*\)$'
test "$(grep -c "$call" "$work/open-executable.vvair")" = 1
for mutant in 'intrinsic \1 "world_open_executable" \3 \3' 'intrinsic \1 "world_open_executable" \2 \2' \
    'intrinsic \2 "world_open_executable" \2 \3' 'intrinsic \1 "world_open_executable" \2'; do
    sed "s/$call/$mutant/" "$work/open-executable.vvair" >"$work/mutant.vvair"
    if cmp -s "$work/open-executable.vvair" "$work/mutant.vvair"; then printf 'IR mutant did not apply: %s\n' "$mutant" >&2; exit 1; fi
    if "$compiler" check "$work/mutant.vvair" --no-library --no-store >"$work/output" 2>"$work/error"; then
        printf 'checked IR accepted world_open_executable mutant: %s\n' "$mutant" >&2; exit 1
    fi
    grep -q 'E_TYPE invalid intrinsic or signature' "$work/error"
done
# Typed mutants with otherwise valid structure: a shared World receiver and a
# Directory receiver are refused at the intrinsic; the exact copy is the control.
mutants=tools/open-executable-ir-mutants.pl
perl "$mutants" "$work/open-executable.vvair" "$work/mutant.vvair" copy
"$compiler" check "$work/mutant.vvair" --no-library --no-store >"$work/output" 2>"$work/error"
for kind in shared directory; do
    perl "$mutants" "$work/open-executable.vvair" "$work/mutant.vvair" "$kind"
    if "$compiler" check "$work/mutant.vvair" --no-library --no-store >"$work/output" 2>"$work/error"; then
        printf 'checked IR accepted a %s world_open_executable receiver\n' "$kind" >&2; exit 1
    fi
    grep -q 'E_TYPE invalid intrinsic or signature' "$work/error"
done
# Effect admission in checked IR: a declared ceiling without the effect refuses.
stage=checked-ir-ceiling engine=none
"$compiler" ir "$work/ceiling.vva" --library-dir library --no-store -o "$work/ceiling.vvair" 2>"$work/build.err"
"$compiler" check "$work/ceiling.vvair" --no-library --no-store >"$work/output" 2>"$work/error"
perl "$mutants" "$work/ceiling.vvair" "$work/mutant.vvair" effect
if "$compiler" check "$work/mutant.vvair" --no-library --no-store >"$work/output" 2>"$work/error"; then
    printf 'checked IR admitted world_open_executable outside its declared authority\n' >&2; exit 1
fi
grep -q 'E_AUTHORITY.*world_open_executable' "$work/error"
elapsed=$(($(date +%s%N)-started))
printf 'ok read-root regular files, containment, in-root link refusal, inode replacement, mtime, O_APPEND seek/no-follow, World.open_executable host links and checked-IR signature'
if ((confinement)); then printf ', ENOSYS anchored fallback and lexical refusals'; fi
printf '; seconds='
awk -v ns="$elapsed" 'BEGIN {printf "%.3f", ns/1000000000}'
printf '; load %s -> %s\n' "$before" "$(cat /proc/loadavg)"
