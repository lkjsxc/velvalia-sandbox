#!/usr/bin/env bash
# Pin the optional Rust witness runner's temporary /bin shell bridge
# (src/test_runner.vva witness_shell) against host /bin layouts. Each layout
# is bind-mounted over /bin in a private user and mount namespace; the runner
# stops at the first input it reads after selecting a shell, so reaching that
# read means a shell was selected. Hosts without unprivileged namespaces skip.
# COMPILER must use the repository library (the gate's check binary): a stage
# built against the stored seed library still follows links in Directory.open.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/witness-shell.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

probe=$work/probe
mkdir "$probe"
if ! unshare --user --map-root-user --mount sh -c 'mount --bind "$1" /bin' sh "$probe" 2>/dev/null; then
    printf 'SKIP witness-shell: no unprivileged user and mount namespace\n'
    exit 0
fi

# An empty bridge directory makes the first post-selection read name its file.
mkdir -p "$work/cases" "$work/witness/bridge"
cat >"$work/cases/value.vva" <<'EOF'
// expect: value 1
// witness: {"root":true}
fn probe() -> i64 { 1i64 }
EOF

# layout NAME ENTRY...: ENTRY is name=file (regular), name=socket (a Unix
# socket, which open refuses with ENXIO, so probing it is an observable error)
# or name>target (link). A socket marks a name the bridge must not probe.
layout() {
    local root=$work/$1
    shift
    mkdir "$root"
    local entry
    for entry in "$@"; do
        case "$entry" in
            *'>'*) ln -s "${entry#*>}" "$root/${entry%%>*}" ;;
            *=file) : >"$root/${entry%%=*}" ;;
            *=socket) (cd "$root" && perl -MSocket -e 'socket(my $s, AF_UNIX, SOCK_STREAM, 0) or die "socket: $!\n"; bind($s, pack_sockaddr_un($ARGV[0])) or die "bind: $!\n"' "${entry%%=*}") ;;
        esac
    done
}

# run NAME: sets output (combined) and status for the runner with NAME
# bind-mounted over /bin. Every case ends in a compiler diagnostic, status 1.
run() {
    set +e
    output=$(cd "$work" && unshare --user --map-root-user --mount sh -c \
        'mount --bind "$1" /bin && exec "$2" test cases --witness /nonexistent/rustc --library-dir "$3" --no-store' \
        sh "$work/$1" "$compiler" "$library" 2>&1)
    status=$?
    set -e
}

sentinel='E_TEST witness/bridge/output.rs failed (errno 2)'

# expect NAME DIAGNOSTIC: status 1 and output exactly that one diagnostic line.
expect() {
    run "$1"
    if [[ "$status" -ne 1 || "$output" != "$2" ]]; then
        printf 'FAIL witness-shell %s: expected status 1 and %s, got status %s\n%s\n' "$1" "$2" "$status" "$output" >&2
        exit 1
    fi
}

# Positive cases hold exactly one regular shell; every name that must not be
# probed is a socket, so reaching the post-selection read proves which entry
# was opened and that the earlier names were not.
layout regular-sh sh=file dash=socket bash=socket
layout dash-link 'sh>dash' dash=file bash=socket
layout bash-only 'sh>bash' bash=file
layout dash-chain 'sh>dash' 'dash>bash' bash=file
layout absent-sh dash=socket bash=socket
layout no-shell 'sh>dash' 'dash>bash' 'bash>busybox'
layout dash-error 'sh>dash' dash=socket bash=file

expect regular-sh "$sentinel"
expect dash-link "$sentinel"
expect bash-only "$sentinel"
expect dash-chain "$sentinel"
# Alternatives are tried only when sh itself is a link.
expect absent-sh 'E_TEST /bin/sh failed (errno 2)'
expect no-shell 'E_TEST /bin/sh is a link and /bin has no regular dash or bash'
# Within the selection only ENOENT and ELOOP skip an alternative.
expect dash-error 'E_TEST /bin/dash failed (errno 6)'
printf 'ok witness-shell: 4 selected, 3 refused\n'
