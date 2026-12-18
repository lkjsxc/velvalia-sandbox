#!/bin/sh
# Verify the velvalia.com origin: generated content is current, the search unit
# tests pass on both engines, and a freshly built server answers every sealed
# route correctly on an ephemeral loopback port. Never touches a live service.
set -eu
cd "$(dirname "$0")/.."
compiler=target/velvalia
while [ "$#" -gt 0 ]; do
    case "$1" in
        --compiler) [ "$#" -ge 2 ] || { echo "usage: sh tools/velvalia-com-test.sh [--compiler PATH]" >&2; exit 2; }; compiler=$2; shift 2 ;;
        *) echo "usage: sh tools/velvalia-com-test.sh [--compiler PATH]" >&2; exit 2 ;;
    esac
done
work=$(mktemp -d target/velvalia-com-test.XXXXXX)
server_pid=
cleanup() {
    status=$?
    trap - EXIT HUP INT TERM
    if [ -n "$server_pid" ] && kill -0 "$server_pid" 2>/dev/null; then
        kill -KILL "$server_pid" 2>/dev/null || true
        wait "$server_pid" 2>/dev/null || true
    fi
    [ "$status" -eq 0 ] || { [ -f "$work/server.out" ] && cat "$work/server.out" >&2; }
    rm -rf "$work"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
fail() { printf 'velvalia.com: %s\n' "$*" >&2; exit 1; }

python3 tools/velvalia-com.py --compiler "$compiler" --check
"$compiler" test examples/velvalia_com
"$compiler" build examples/velvalia_com -o "$work/server"
printf 'ok build: %s bytes\n' "$(wc -c < "$work/server")"
"$compiler" authority examples/velvalia_com > "$work/authority"
# The reviewed entry may hold only these capabilities: no Directory, World,
# process, outbound connection or entropy parameter.
grep -q '^declared authority:' "$work/authority" || fail "authority report has no declared section"
sed -n '/^declared authority:/,/^reachable/p' "$work/authority" | grep '^  ' | sed 's/ (.*//' | sort > "$work/declared"
printf '  clock: Clock\n  listener: Listener\n  output: Stdout\n  ready: Readiness\n  stop: Stop\n' | sort > "$work/expected-declared"
cmp -s "$work/declared" "$work/expected-declared" || { cat "$work/declared" >&2; fail "entry authority differs from output, listener, clock, ready, stop"; }
printf 'ok authority: output, listener, clock, ready and stop only\n'

"$work/server" > "$work/server.out" 2>&1 &
server_pid=$!
attempt=0
until grep -q '^stop-target ' "$work/server.out"; do
    kill -0 "$server_pid" 2>/dev/null || fail "server exited during startup"
    attempt=$((attempt + 1)); [ "$attempt" -lt 3000 ] || fail "startup watchdog expired"
    sleep 0.01
done
port=$(awk '$1 == "port" {print $2}' "$work/server.out")
test "$(awk '$1 == "stop-target" {print $2}' "$work/server.out")" = "$server_pid" || fail "stop target is not the server"
base="http://127.0.0.1:$port"

routes=$(sed -n 's/^        "\(\/[^"]*\)" => Some.*/\1/p' examples/velvalia_com/pages.vva)
count=0
bytes=0
: > "$work/bodies"
for route in $routes /search "/search?q=checked+IR" "/search?q=arena%20brand" /missing; do
    case "$route" in
        /missing) want=404 ;;
        *) want=200 ;;
    esac
    curl -sS -o "$work/body" -D "$work/headers" "$base$route"
    status=$(awk 'NR == 1 {print $2}' "$work/headers")
    [ "$status" = "$want" ] || fail "GET $route returned $status, wanted $want"
    length=$(tr -d '\r' < "$work/headers" | awk -F': ' 'tolower($1) == "content-length" {print $2}')
    [ "$length" = "$(wc -c < "$work/body")" ] || fail "GET $route Content-Length mismatch"
    for header in content-type cache-control content-security-policy x-content-type-options referrer-policy permissions-policy; do
        grep -qi "^$header: " "$work/headers" || fail "GET $route lacks $header"
    done
    grep -qi '^x-content-type-options: nosniff' "$work/headers" || fail "GET $route lacks nosniff"
    curl -sS -I -o /dev/null -D "$work/head" "$base$route"
    head_status=$(awk 'NR == 1 {print $2}' "$work/head")
    head_length=$(tr -d '\r' < "$work/head" | awk -F': ' 'tolower($1) == "content-length" {print $2}')
    [ "$head_status" = "$want" ] && [ "$head_length" = "$length" ] || fail "HEAD $route differs from GET"
    cat "$work/body" >> "$work/bodies"
    count=$((count + 1))
    bytes=$((bytes + length))
done
printf 'ok routes: %s GET/HEAD pairs, %s body bytes, required headers on every response\n' "$count" "$bytes"

curl -sS "$base/search?q=checked+IR" | grep -q '<li class="hit"><a href="/docs/' || fail "search returned no documentation hit"
curl -sS "$base/search?q=%3Cscript%3E" | grep -q 'value="&lt;script&gt;"' || fail "search query is not escaped"
long=$(printf 'a%.0s' $(seq 1 129))
[ "$(curl -sS -o /dev/null -w '%{http_code}' "$base/search?q=$long")" = 400 ] || fail "overlong search is not refused"
for missing in /docs/ /%64ocs /docs/../docs /index.html /assets/site.css; do
    [ "$(curl -sS -o /dev/null -w '%{http_code}' --path-as-is "$base$missing")" = 404 ] || fail "$missing is not 404"
done
[ "$(curl -sS -o /dev/null -w '%{http_code}' -X POST "$base/")" = 405 ] || fail "POST is not refused with 405"
printf 'ok behavior: search hits, escaping, 400 for overlong queries, 404 spellings, 405 for POST\n'

if grep -qiE 'lkjscript|\.lkj\b|built in rust' "$work/bodies"; then fail "a served body names a retired project"; fi
if grep -qE '/home/[a-z_][a-z0-9_-]*/' "$work/bodies"; then fail "a served body names a host-local home path"; fi
printf 'ok names: no retired project name and no /home/ path in %s served bytes\n' "$(wc -c < "$work/bodies")"

rss=$(awk '$1 == "VmHWM:" {print $2}' "/proc/$server_pid/status")
kill -TERM "$server_pid"
attempt=0
while kill -0 "$server_pid" 2>/dev/null; do
    attempt=$((attempt + 1)); [ "$attempt" -lt 3000 ] || fail "shutdown watchdog expired"
    sleep 0.01
done
wait "$server_pid" || fail "server exited unsuccessfully"
server_pid=
grep -q '^stopped$' "$work/server.out" || fail "server did not report a graceful stop"
printf 'ok shutdown: graceful stop on SIGTERM; peak RSS %s KiB\n' "$rss"
