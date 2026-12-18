#!/usr/bin/env bash
# A stranger can discover the schema and use the printed request without source setup.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${1:-target/velvalia}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler";; esac
fixture=$(mktemp -d target/compiler-structure-help.XXXXXX)
trap 'rm -rf "$fixture"' EXIT HUP INT TERM
for topic in query edit compare; do
    "$compiler" "$topic" --help > "$fixture/$topic-help"
    "$compiler" "$topic" missing.vva --source-dir "$fixture/absent" \
        --store "$fixture/absent-store" --store-key "$fixture/absent-key" -h > "$fixture/late-help"
    cmp "$fixture/$topic-help" "$fixture/late-help"
    grep -q "^velvalia $topic SOURCE" "$fixture/$topic-help"
done
grep -Fxq 'put the complete JSON in request and omit --request from argv.' "$fixture/edit-help"
grep -Fq 'contracts-unchanged preserves the checked requires and ensures graphs' "$fixture/edit-help"
grep -Fq -- '--plan-only' "$fixture/edit-help"
"$compiler" --help > "$fixture/global-help"
for file in global-help query-help edit-help; do
    grep -Fq 'query --kind neighborhood --id math::increment' "$fixture/$file"
done
grep -q 'query --help' "$fixture/global-help"
grep -q 'edit --help' "$fixture/global-help"
grep -q 'compare --help' "$fixture/global-help"
# Only the commands that load program.vva list a program directory.
grep -Fxq 'velvalia check|ir|build|run|test|authority PROGRAM_DIRECTORY [options]' "$fixture/global-help"
if grep -Fq 'program.vvair|directory>' "$fixture/global-help"; then exit 1; fi
# Use the first complete JSON request printed by the binary, without a test copy.
awk '/^{/ {copy=1} copy {print} copy && /^}/ {exit}' "$fixture/edit-help" > "$fixture/request"
test -s "$fixture/request"
cp "$fixture/request" "$fixture/request.printed"
mkdir "$fixture/source" "$fixture/store"
head -c 32 /dev/urandom > "$fixture/key"
chmod 600 "$fixture/key"
cat > "$fixture/source/main.vva" <<'SOURCE'
mod math { pub fn increment(value: i64) -> i64 { value + 1 } }
pub fn probe() -> i64 { math::increment(4) }
SOURCE
common=(main.vva --source-dir "$fixture/source" --no-library --store "$fixture/store" --store-key "$fixture/key")
"$compiler" build "${common[@]}" --index -o "$fixture/image" > "$fixture/build"
"$compiler" query "${common[@]}" --kind outline --id math --depth 2 > "$fixture/outline"
grep -q '"value@math::increment"' "$fixture/outline"
cp "$fixture/source/main.vva" "$fixture/before"
"$compiler" edit "${common[@]}" --request "$fixture/request" --dry-run > "$fixture/preview"
cmp "$fixture/before" "$fixture/source/main.vva"
grep -Fxq 'Dry run checked the candidate. Source is unchanged.' "$fixture/preview"
grep -Fxq 'To apply the edit, repeat the same command without --dry-run or --plan-only.' "$fixture/preview"
"$compiler" edit "${common[@]}" --request "$fixture/request" > "$fixture/edit"
grep -q 'mode=apply$' "$fixture/edit"
if grep -Fq 'Dry run checked' "$fixture/edit"; then
    printf '%s\n' 'apply printed dry-run guidance' >&2
    exit 1
fi
for engine in native interpreter; do
    test "$("$compiler" run main.vva --source-dir "$fixture/source" --no-library --no-store --engine "$engine")" = 6
done
# Schema and identity refusals point to the help that answers them.
printf '%s\n' '{"version":2,"operations":[]}' > "$fixture/request"
if "$compiler" edit "${common[@]}" --request "$fixture/request" > "$fixture/out" 2> "$fixture/error"; then exit 1; fi
grep -q 'E_EDIT_VERSION' "$fixture/error"
grep -q 'velvalia edit --help' "$fixture/error"
printf '%s\n' '{' > "$fixture/request"
if "$compiler" edit "${common[@]}" --request "$fixture/request" > "$fixture/out" 2> "$fixture/error"; then exit 1; fi
grep -q 'E_EDIT_REQUEST' "$fixture/error"
grep -q 'velvalia edit --help' "$fixture/error"
# The real stranger's guessed operation name must lead to the supported schema.
printf '%s\n' '{"version":1,"operations":[{"op":"replace","id":"math::increment"}]}' > "$fixture/request"
if "$compiler" edit "${common[@]}" --request "$fixture/request" > "$fixture/out" 2> "$fixture/error"; then exit 1; fi
grep -q 'E_EDIT_OPERATION' "$fixture/error"
grep -q 'velvalia edit --help' "$fixture/error"
if "$compiler" query "${common[@]}" --kind missing > "$fixture/out" 2> "$fixture/error"; then exit 1; fi
grep -q 'E_QUERY_KIND' "$fixture/error"
grep -q 'velvalia query --help' "$fixture/error"
# A transaction names its SOURCE file; a directory gets that route, not a suffix error.
for topic in edit compare certificate; do
    if [[ $topic == edit ]]; then selector=(--request "$fixture/request"); else selector=(--against main.vva --against-source-dir "$fixture/source"); fi
    if "$compiler" "$topic" "$fixture/source" --no-library --no-store "${selector[@]}" > "$fixture/out" 2> "$fixture/error"; then exit 1; fi
    grep -Fq "E_USAGE $topic takes a .vva or .vvair SOURCE; for a program directory pass its SOURCE file with --source-dir DIRECTORY" "$fixture/error"
done
# Inputs on both sides are admitted as regular files beneath their root before any
# read: a suffix-shaped directory, a final symlink, a FIFO and a link out of the
# root are refused (a FIFO must not block), while a regular SOURCE still compares.
mkdir "$fixture/source/dir.vva" "$fixture/outside"
cp "$fixture/source/main.vva" "$fixture/outside/main.vva"
ln -s main.vva "$fixture/source/link.vva"
ln -s ../outside "$fixture/source/out"
mkfifo "$fixture/source/pipe.vva"
hostile=(dir.vva link.vva pipe.vva out/main.vva)
side=(--no-library --no-store)
timeout 120 "$compiler" compare main.vva --source-dir "$fixture/source" --against main.vva --against-source-dir "$fixture/source" "${side[@]}" > "$fixture/out"
for input in "${hostile[@]}"; do
    for topic in compare certificate; do
        for order in primary against; do
            if [[ $order == primary ]]; then pair=("$input" --against main.vva); else pair=(main.vva --against "$input"); fi
            status=0
            timeout 120 "$compiler" "$topic" "${pair[@]}" --source-dir "$fixture/source" --against-source-dir "$fixture/source" "${side[@]}" > "$fixture/out" 2> "$fixture/error" || status=$?
            [[ $status != 0 && $status != 124 ]] || { printf '%s\n' "$topic $order $input: status $status" >&2; exit 1; }
            grep -Fq 'open regular input' "$fixture/error" || { cat "$fixture/error" >&2; exit 1; }
        done
    done
    cp "$fixture/source/main.vva" "$fixture/before"
    status=0
    timeout 120 "$compiler" edit "$input" --source-dir "$fixture/source" "${side[@]}" --store-key "$fixture/key" --request "$fixture/request.printed" > "$fixture/out" 2> "$fixture/error" || status=$?
    [[ $status != 0 && $status != 124 ]] || { printf '%s\n' "edit $input: status $status" >&2; exit 1; }
    grep -Fq 'open regular input' "$fixture/error" || { cat "$fixture/error" >&2; exit 1; }
    cmp "$fixture/before" "$fixture/source/main.vva"
    cmp "$fixture/before" "$fixture/outside/main.vva"
done
rm "$fixture/source/pipe.vva" "$fixture/source/link.vva" "$fixture/source/out"
rmdir "$fixture/source/dir.vva"
if "$compiler" edit renamed.rs --source-dir "$fixture/source" --no-library --no-store --request "$fixture/request" > "$fixture/out" 2> "$fixture/error"; then exit 1; fi
grep -q 'renamed.rs: E_SOURCE_EXTENSION' "$fixture/error"
if "$compiler" query "${common[@]}" --kind text --id missing > "$fixture/out" 2> "$fixture/error"; then exit 1; fi
grep -q 'E_QUERY_ID' "$fixture/error"
grep -Fq 'then --kind neighborhood --id math::increment' "$fixture/error"
test ! -s "$fixture/out"
printf 'ok structural help: printed JSON edits a program; native/interpreter agree; refusals point to help\n'
