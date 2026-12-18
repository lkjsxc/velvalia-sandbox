#!/usr/bin/env bash
# Storage faults for the guarded history reference (examples/history).
#
#   sudo -n bash tools/history-fault-test.sh [--compiler PATH | --binary PATH] [--user NAME] [--case NAME]... [--keep]
#   bash tools/history-fault-test.sh --dry-run [--compiler PATH | --binary PATH] [--case NAME]...
#
# The binary is built as the repository owner (or --user), or taken prebuilt with
# --binary (a host without a compiler, such as a disposable VM). As root, each case gets a
# fresh ext4 on a dm device over a loop file in one mktemp directory under /tmp.
# gdb stops the writer at an exact syscall, the device table is swapped while it is
# stopped, and the writer is then killed (power cut: dm-flakey drop_writes) or
# resumed (failing sync: dm-error). After a cut the filesystem is unmounted with
# writes still dropped and remounted on the linear table, and the stated promises
# are checked: the log is a byte prefix of the reference log (no torn record),
# acknowledged and synced records survive, unsynced ones vanish or are adopted whole,
# `show` agrees with the files and a retry settles the request exactly once.
# Expected outcomes per case: examples/README.md, "Storage faults".
#
# --dry-run needs no root: a cut is a SIGKILL at the same syscall and a failing sync
# is an EIO that gdb injects, on a plain directory. It checks the case logic and the
# stop points, not the device behaviour. Every loop and dm device, mount and module
# this script creates is removed on every exit; nothing outside its directory is
# written. One PASS or FAIL line is printed per case, then one RESULT line.
set -eu -o pipefail
export LC_ALL=C
unset DEBUGINFOD_URLS
self=$(readlink -f "$0")
repo=$(cd "$(dirname "$self")/.." && pwd)
compiler=$repo/target/velvalia
prebuilt=
user=
dry=false
keep=false
only=" "
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run) dry=true; shift ;;
        --keep) keep=true; shift ;;
        --compiler|--binary|--user|--case)
            [ "$#" -ge 2 ] || { echo "missing value for $1" >&2; exit 2; }
            case "$1" in --compiler) compiler=$2 ;; --binary) prebuilt=$2 ;; --user) user=$2 ;; --case) only="$only$2 " ;; esac
            shift 2 ;;
        *) sed -n '4,5p' "$self" >&2; exit 2 ;;
    esac
done
if ! $dry && [ "$(id -u)" -ne 0 ]; then echo "history-fault-test: run as root, or pass --dry-run" >&2; exit 2; fi
if [ -n "$prebuilt" ]; then
    prebuilt=$(readlink -f "$prebuilt")
    [ -x "$prebuilt" ] || { echo "history-fault-test: no binary at $prebuilt" >&2; exit 2; }
else
    [ -n "$user" ] || user=$(stat -c %U "$repo")
    uid=$(id -u "$user"); gid=$(id -g "$user")
    compiler=$(readlink -f "$compiler")
    [ -x "$compiler" ] || { echo "history-fault-test: no compiler at $compiler" >&2; exit 2; }
fi
for tool in gdb python3 sha256sum cmp; do
    command -v "$tool" >/dev/null || { echo "history-fault-test: missing $tool" >&2; exit 2; }
done
if ! $dry; then
    export PATH=$PATH:/usr/sbin:/sbin
    for tool in dmsetup losetup blockdev mkfs.ext4 e2fsck modprobe rmmod mountpoint; do
        command -v "$tool" >/dev/null || { echo "history-fault-test: missing $tool" >&2; exit 2; }
    done
fi

W=$(mktemp -d /tmp/velvalia-history-faults.XXXXXX)
chmod 711 "$W"
loop= dmname= dev= loaded=
cleanup() {
    status=$?
    set +e
    if [ -s "$W/pids" ]; then
        while read -r pid; do kill -9 "$pid" 2>/dev/null; done <"$W/pids"
    fi
    if ! $dry; then
        if mountpoint -q "$W/mnt"; then umount "$W/mnt" 2>/dev/null || umount -l "$W/mnt"; fi
        if [ -n "$dmname" ] && dmsetup info "$dmname" >/dev/null 2>&1; then
            dmsetup resume --noudevsync "$dmname" 2>/dev/null
            dmsetup remove --noudevsync --retry "$dmname" >/dev/null 2>&1 || dmsetup remove --noudevsync --force "$dmname"
        fi
        [ -z "$loop" ] || losetup -d "$loop"
        for module in $loaded; do rmmod "$module" 2>/dev/null || echo "cleanup: module $module left loaded (in use)"; done
        left=
        if [ -n "$dmname" ] && dmsetup info "$dmname" >/dev/null 2>&1; then left="$left dm:$dmname"; fi
        if [ -n "$loop" ] && losetup "$loop" 2>/dev/null | grep -Fq "$W/"; then left="$left loop:$loop"; fi
        if mountpoint -q "$W/mnt" 2>/dev/null; then left="$left mount:$W/mnt"; fi
        if [ -n "$left" ]; then echo "cleanup: FAIL left$left"; status=1; else echo "cleanup: ok (no mount, dm or loop device left)"; fi
    fi
    if $keep; then echo "cleanup: kept $W"; else rm -rf "$W"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

as_user() {
    if [ "$(id -u)" -eq 0 ]; then
        setpriv --reuid="$uid" --regid="$gid" --init-groups -- env HOME="$W/home" XDG_CACHE_HOME="$W/home/.cache" "$@"
    else
        env HOME="$W/home" XDG_CACHE_HOME="$W/home/.cache" "$@"
    fi
}
mkdir -p "$W/build" "$W/home"
echo "history-fault-test: $(date -u +%Y-%m-%dT%H:%M:%SZ) kernel $(uname -r) mode $($dry && echo dry-run || echo root)"
if [ -n "$prebuilt" ]; then
    echo "prebuilt binary $prebuilt"
    cp "$prebuilt" "$W/build/history"
else
    [ "$(id -u)" -ne 0 ] || chown "$uid:$gid" "$W/build" "$W/home"
    echo "repo $(git -c safe.directory='*' -C "$repo" rev-parse HEAD 2>/dev/null || echo unknown) compiler $(sha256sum "$compiler" | cut -c1-16) user $user"
    (cd "$W/build" && as_user "$compiler" build "$repo/examples/history/main.vva" --library-dir "$repo/library" \
        --entry main --grant input --grant output --grant errors --grant status \
        --grant root=env:VELVALIA_HISTORY_STATE -o "$W/build/history") >"$W/build.log" 2>&1 \
        || { cat "$W/build.log"; echo "history-fault-test: build failed" >&2; exit 1; }
fi
bin=$W/build/history
echo "binary $(sha256sum "$bin" | cut -c1-16)"

# One process, one request; sets reply and code.
call() {
    code=0
    printf '%s\n' "$2" | VELVALIA_HISTORY_STATE=$1 "$bin" >"$W/out" 2>"$W/err" || code=$?
    reply=$(cat "$W/out")
}
ref() { printf "$1%.0s" $(seq 64); }
r=("" "$(ref 0)" "$(ref 1)" "$(ref 3)")

# Reference states on a plain directory: level L has L records.
mkdir "$W/ref"
call "$W/ref" "init demo ${r[1]}"; t0=${reply#written 0 }
cp "$W/ref/log" "$W/ref/log.1"; cp "$W/ref/head" "$W/ref/head.1"
call "$W/ref" "advance A $t0 ${r[2]} alpha"; t1=${reply#written 1 }
cp "$W/ref/log" "$W/ref/log.2"; cp "$W/ref/head" "$W/ref/head.2"
creq="advance C $t1 ${r[3]} gamma event with spaces"
call "$W/ref" "$creq"; t2=${reply#written 2 }
cp "$W/ref/log" "$W/ref/log.3"; cp "$W/ref/head" "$W/ref/head.3"
[ "${#t0}" -eq 64 ] && [ "${#t1}" -eq 64 ] && [ "${#t2}" -eq 64 ] || { echo "history-fault-test: reference run failed: $reply" >&2; exit 1; }
: >"$W/ref/log.0"
tip=("" "$t0" "$t1" "$t2")
echo "reference tips t0=${t0:0:12} t1=${t1:0:12} t2=${t2:0:12}"
shown() { if [ "$1" -eq 0 ]; then echo no-history; else echo "demo $(($1 - 1)) ${tip[$1]} ${r[$1]}"; fi; }

# gdb: stop at the Nth entry or return of a syscall, report the fd target, run the
# hook while the writer is stopped, then kill it, resume it, or (dry-run) skip the
# call and return -EIO.
cat >"$W/stop.py" <<'EOF'
import gdb, os, subprocess
env = os.environ
calls = [int(n) for n in env["VVA_SYSCALLS"].split()]
nth, phase, after = int(env["VVA_NTH"]), env["VVA_PHASE"], env["VVA_AFTER"]
w = env["VVA_DIR"]
def done(code, text):
    print("stop: " + text, flush=True)
    if gdb.selected_inferior().pid:
        gdb.execute("kill")
    gdb.execute("quit %d" % code)
gdb.execute("set pagination off")
gdb.execute("set confirm off")
gdb.execute("catch syscall " + " ".join(str(n) for n in calls))
skip = 2 * (nth - 1) + (1 if phase == "return" else 0)
if skip:
    gdb.execute("ignore 1 %d" % skip)
gdb.execute("run < %s/req > %s/out 2> %s/err" % (w, w, w), to_string=True)
inferior = gdb.selected_inferior()
if not inferior.pid:
    done(3, "not reached (the writer exited first)")
with open(w + "/pids", "a") as pids:
    pids.write("%d\n" % inferior.pid)
orig = int(gdb.parse_and_eval("$orig_rax"))
rax = int(gdb.parse_and_eval("$rax"))
entry = rax == -38
if orig not in calls or entry != (phase == "entry"):
    done(4, "wrong stop: syscall %d rax %d" % (orig, rax))
target = "-"
if orig == 74:
    fd = int(gdb.parse_and_eval("$rdi"))
    target = os.path.basename(os.readlink("/proc/%d/fd/%d" % (inferior.pid, fd)))
print("stop: syscall %d #%d %s target %s" % (orig, nth, phase, target), flush=True)
with open(w + "/target", "w") as out:
    out.write(target + "\n")
if subprocess.call(env["VVA_HOOK"], shell=True) != 0:
    done(5, "hook failed: " + env["VVA_HOOK"])
if after == "kill":
    gdb.execute("kill")
    gdb.execute("quit 0")
if after == "inject":
    # x86-64 skips syscall -1 and leaves rax as the tracer set it.
    gdb.execute("set $orig_rax = -1")
    gdb.execute("set $rax = -5")
gdb.execute("delete")
gdb.execute("continue", to_string=True)
print("stop: writer exited with %s" % gdb.parse_and_eval("$_exitcode"), flush=True)
gdb.execute("quit 0")
EOF

if ! $dry; then
    for module in dm_mod dm_flakey; do
        [ -d "/sys/module/$module" ] || { modprobe "$module"; loaded="$module $loaded"; }
    done
    truncate -s 64M "$W/disk.img"
    loop=$(losetup --find --show "$W/disk.img")
    sectors=$(blockdev --getsz "$loop")
    dmname=vva-history-faults-$$
    echo "0 $sectors linear $loop 0" >"$W/table.linear"
    echo "0 $sectors flakey $loop 0 0 180 1 drop_writes" >"$W/table.drop"
    echo "0 $sectors error" >"$W/table.error"
    dmsetup create --noudevsync "$dmname" "$W/table.linear"
    devname=$(dmsetup info -c --noheadings -o blkdevname "$dmname" | tr -d ' ')
    dev=/dev/$devname
    for _ in 1 2 3 4 5 6 7 8 9 10; do [ -b "$dev" ] && break; sleep 0.5; done
    [ -b "$dev" ] || { echo "history-fault-test: $dev did not appear" >&2; exit 1; }
    mkdir "$W/mnt"
    echo "device $loop -> $dmname ($devname), $sectors sectors; targets: $(dmsetup targets | awk '{printf "%s %s; ", $1, $2}')"
fi
swap() {
    if $dry; then return 0; fi
    dmsetup suspend --nolockfs --noudevsync "$dmname" && dmsetup load "$dmname" "$W/table.$1" \
        && dmsetup resume --noudevsync "$dmname"
}
hook() { $dry && echo true || echo "dmsetup suspend --nolockfs --noudevsync $dmname && dmsetup load $dmname $W/table.$1 && dmsetup resume --noudevsync $dmname"; }
# A fresh filesystem on the linear table (dry-run: a fresh directory).
fresh() {
    state=$W/mnt/st
    if $dry; then rm -rf "$W/mnt"; mkdir -p "$state"; return 0; fi
    if mountpoint -q "$W/mnt"; then umount "$W/mnt" || return 1; fi
    swap linear || return 1
    mkfs.ext4 -q -F -b 4096 -E nodiscard,lazy_itable_init=0,lazy_journal_init=0 "$dev" || return 1
    # The caller owns the granted directory, so its creation is made durable here.
    mount -t ext4 "$dev" "$W/mnt" && mkdir "$state" && sync -f "$state"
}
# Power cut: unmount with writes dropped, then mount on the linear table.
power_cut() {
    if $dry; then return 0; fi
    if [ "$(cat "$W/table.now" 2>/dev/null)" != drop ]; then swap drop || return 1; fi
    umount "$W/mnt" || return 1
    blockdev --flushbufs "$dev"
    swap linear || return 1
    mount -t ext4 "$dev" "$W/mnt"
}
note() { printf '  %s\n' "$*" >>"$W/case.log"; }
bad() { note "$*"; return 1; }
same() { cmp -s "$1" "$2"; }
# The raw state after remount, before any opening repairs it. The bytes of every
# synced or acknowledged record must be intact. Bytes past them were never
# acknowledged; a crash or a failed sync may leave anything there, and the opening
# must settle them (checked by settle).
raw_check() { # NEED MAX
    local log=$state/log head=$state/head size need_size k ok
    if [ -e "$log" ]; then
        size=$(stat -c %s "$log")
        need_size=$(stat -c %s "$W/ref/log.$1")
        note "raw log $size bytes (need >= $need_size, reference $(stat -c %s "$W/ref/log.$2"))"
        [ "$size" -ge "$need_size" ] || bad "raw log lost synced or acknowledged records" || return 1
        cmp -s -n "$need_size" "$log" "$W/ref/log.$2" || bad "synced or acknowledged bytes changed: $(cmp -n "$need_size" "$log" "$W/ref/log.$2" 2>&1 | head -1); tail $(tail -c 64 "$log" | od -An -tx1 | tr -d ' \n' | cut -c1-48)" || return 1
        if [ "$size" -gt "$(stat -c %s "$W/ref/log.$2")" ] || ! cmp -s -n "$size" "$log" "$W/ref/log.$2"; then
            note "raw unconfirmed tail is not reference bytes: $(cmp -n "$size" "$log" "$W/ref/log.$2" 2>&1 | head -1 | sed 's/.*differ: //'); tail $(tail -c 64 "$log" | od -An -tx1 | tr -d ' \n' | cut -c1-48)"
        fi
    else
        note "raw log absent"
        [ "$1" -eq 0 ] || bad "raw log is missing" || return 1
    fi
    if [ -e "$head" ]; then
        ok=false
        for k in 1 2 3; do if same "$head" "$W/ref/head.$k"; then ok=true; note "raw head = reference head at level $k"; fi; done
        $ok || bad "raw head matches no reference head" || return 1
    else
        note "raw head absent"
    fi
    [ ! -e "$state/.head-next" ] || note "raw .head-next present ($(stat -c %s "$state/.head-next") bytes)"
}
# Open (show), compare files, retry, show again.
settle() { # KIND NEED MAX
    local kind=$1 need=$2 max=$3 level= k want
    call "$state" show
    note "show -> $reply [$code]"
    for k in $(seq "$need" "$max"); do [ "$code" -eq 0 ] && [ "$reply" = "$(shown "$k")" ] && level=$k; done
    [ -n "$level" ] || bad "show is not one of levels $need..$max: $(cat "$W/err")" || return 1
    if [ "$level" -eq 0 ]; then
        { [ ! -e "$state/log" ] || [ ! -s "$state/log" ]; } && [ ! -e "$state/head" ] || bad "level 0 left a log or head" || return 1
    else
        same "$state/log" "$W/ref/log.$level" || bad "log after opening differs from reference level $level" || return 1
        same "$state/head" "$W/ref/head.$level" || bad "head after opening differs from reference level $level" || return 1
    fi
    [ ! -e "$state/.head-next" ] || bad "opening left .head-next" || return 1
    if [ "$kind" = init ]; then
        if [ "$level" -eq 1 ]; then want=exists; else want="written 0 $t0"; fi
        call "$state" "init demo ${r[1]}"
    else
        if [ "$level" -eq 3 ]; then want="recorded 2 $t2"; else want="written 2 $t2"; fi
        call "$state" "$creq"
    fi
    note "retry -> $reply [$code]"
    [ "$code" -eq 0 ] && [ "$reply" = "$want" ] || bad "retry expected '$want': $(cat "$W/err")" || return 1
    call "$state" show
    [ "$code" -eq 0 ] && [ "$reply" = "$(shown "$max")" ] || bad "final show -> $reply" || return 1
    same "$state/log" "$W/ref/log.$max" && same "$state/head" "$W/ref/head.$max" || bad "final files differ from reference" || return 1
    echo "$level" >"$W/level"
}
ack_of() { if [ "$1" = init ]; then echo "written 0 $t0"; else echo "written 2 $t2"; fi; }

# name kind syscalls nth phase fault need target follow
# After a failing sync, "retry" runs the request again on the same mount before the
# cut; "wait" leaves the filesystem idle past ext4's 5 s periodic commit instead.
cases='
init-dir         init    74     1 entry  drop  0 st         -
init-record      init    74     2 entry  drop  0 log        -
init-synced      init    74     2 return drop  1 log        -
init-ack         init    60_231 1 entry  drop  1 -          -
init-record-eio  init    74     2 entry  error 0 log        retry
c-record         advance 74     1 entry  drop  2 log        -
c-synced         advance 74     1 return drop  3 log        -
c-staged         advance 74     2 entry  drop  3 .head-next -
c-head-synced    advance 74     2 return drop  3 .head-next -
c-renamed        advance 74     3 entry  drop  3 st         -
c-dir-synced     advance 74     3 return drop  3 st         -
c-ack            advance 60_231 1 entry  drop  3 -          -
c-record-eio     advance 74     1 entry  error 2 log        retry
c-record-eio-idle advance 74    1 entry  error 2 log        wait
c-head-eio       advance 74     2 entry  error 3 .head-next retry
c-dir-eio        advance 74     3 entry  error 3 st         retry
'
run_case() { # NAME KIND SYSCALLS NTH PHASE FAULT NEED TARGET THEN
    local name=$1 kind=$2 calls=${3//_/ } nth=$4 phase=$5 fault=$6 need=$7 target=$8 follow=$9 max after dmesg_at=0 request
    if [ "$kind" = init ]; then max=1; request="init demo ${r[1]}"; else max=3; request=$creq; fi
    fresh || bad "fresh filesystem failed" || return 1
    if [ "$kind" = advance ]; then
        call "$state" "init demo ${r[1]}"; [ "$reply" = "written 0 $t0" ] || bad "setup init -> $reply" || return 1
        call "$state" "advance A $t0 ${r[2]} alpha"; [ "$reply" = "written 1 $t1" ] || bad "setup A -> $reply" || return 1
    fi
    printf '%s\n' "$request" >"$W/req"
    : >"$W/out"; : >"$W/err"; rm -f "$W/target"
    if [ "$fault" = drop ]; then after=kill; elif $dry; then after=inject; else after=resume; fi
    $dry || dmesg_at=$(dmesg | wc -l)
    VELVALIA_HISTORY_STATE=$state VVA_DIR=$W VVA_SYSCALLS=$calls VVA_NTH=$nth VVA_PHASE=$phase VVA_AFTER=$after \
        VVA_HOOK="$(hook "$fault")" SHELL=/bin/sh HOME=$W/home XDG_CACHE_HOME=$W/home/.cache timeout -k 5 120 \
        gdb -q -nx -batch -iex 'set debuginfod enabled off' -x "$W/stop.py" --args "$bin" >"$W/gdb.log" 2>&1 \
        || { sed 's/^/  gdb: /' "$W/gdb.log" >>"$W/case.log"; bad "gdb stop failed"; return 1; }
    grep '^stop:' "$W/gdb.log" | sed 's/^/  /' >>"$W/case.log"
    [ "$(cat "$W/target" 2>/dev/null)" = "$target" ] || bad "stopped on target '$(cat "$W/target" 2>/dev/null)', expected '$target'" || return 1
    [ "$fault" = drop ] && echo drop >"$W/table.now" || echo "$fault" >"$W/table.now"
    reply=$(cat "$W/out")
    if [ "$fault" = drop ]; then
        if [ "$calls" = "60 231" ]; then
            [ "$reply" = "$(ack_of "$kind")" ] || bad "writer reply before the cut: '$reply'" || return 1
            note "acknowledged before the cut: $reply"
        else
            [ -z "$reply" ] || bad "a reply escaped before the cut: '$reply'" || return 1
        fi
    else
        grep -q '^uncertain ' "$W/err" && [ -z "$reply" ] || bad "failed sync: reply '$reply', stderr '$(cat "$W/err")'" || return 1
        grep -q 'exited with 1$' "$W/gdb.log" || bad "failed sync did not exit 1" || return 1
        note "failed sync: $(cat "$W/err")"
        if ! $dry; then
            dmesg | tail -n +"$((dmesg_at + 1))" | grep -F "$devname" | head -8 | sed 's/^/  kernel: /' >>"$W/case.log"
        fi
        swap linear || bad "restore linear table failed" || return 1
        echo linear >"$W/table.now"
        if [ "$follow" = wait ]; then
            $dry || sleep 7
            note "no retry; the filesystem stayed idle 7 s past the periodic commit before the cut"
        else
        # The device is healthy again; the next writer runs on the same mount.
        call "$state" "$request"
        note "retry on the same mount -> ${reply:-(no reply)} [$code] $(head -c 200 "$W/err")"
        if [ "$code" -eq 0 ] && [ -n "$reply" ]; then
            case "$reply" in
                "written 2 $t2"|"recorded 2 $t2"|"written 0 $t0"|exists) need=$max; note "acknowledged on the same mount; the cut below must keep it" ;;
                *) bad "unexpected reply on the same mount" || return 1 ;;
            esac
        fi
        fi
    fi
    power_cut || bad "power cut and remount failed" || return 1
    raw_check "$need" "$max" || return 1
    settle "$kind" "$need" "$max" || return 1
    note "recovered at level $(cat "$W/level") (need $need, max $max)"
    if ! $dry; then
        umount "$W/mnt" || bad "final unmount failed" || return 1
        if e2fsck -fn "$dev" >"$W/fsck" 2>&1; then note "e2fsck -fn: clean"; else note "e2fsck -fn: exit $? (informational): $(tail -3 "$W/fsck" | tr '\n' ' ')"; fi
    fi
}

pass=0 fail=0
while read -r name kind calls nth phase fault need target follow; do
    [ -n "$name" ] || continue
    case "$only" in " ") ;; *" $name "*) ;; *) continue ;; esac
    : >"$W/case.log"
    rm -f "$W/table.now"
    if run_case "$name" "$kind" "$calls" "$nth" "$phase" "$fault" "$need" "$target" "$follow"; then
        echo "PASS $name ($kind, $fault at syscall ${calls//_/\/} #$nth $phase, need level $need)"
        pass=$((pass + 1))
    else
        echo "FAIL $name ($kind, $fault at syscall ${calls//_/\/} #$nth $phase, need level $need)"
        fail=$((fail + 1))
    fi
    cat "$W/case.log"
done <<EOF
$cases
EOF
if ! $dry && mountpoint -q "$W/mnt"; then umount "$W/mnt"; fi
echo "RESULT $([ "$fail" -eq 0 ] && echo PASS || echo FAIL) $pass passed, $fail failed ($($dry && echo dry-run || echo root))"
[ "$fail" -eq 0 ]
