#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${1:-target/velvalia}
root=$(pwd)
suite_started_ns=$(date +%s%N)
suite_load_before=$(cat /proc/loadavg)
adoption_reuse=()
if [[ -n "${VELVALIA_STORE:-}" && -n "${VELVALIA_STORE_KEY:-}" ]]; then
    adoption_reuse=(--store "$VELVALIA_STORE" --store-key "$VELVALIA_STORE_KEY")
fi
if [[ "$compiler" != /* ]]; then compiler="$root/$compiler"; fi
work=$(mktemp -d "$root/target/program-directory.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)) && [[ -f "$work/errors" ]]; then cat "$work/errors" >&2; fi
    rm -rf "$work"
    exit "$status"
}
trap cleanup EXIT HUP INT TERM
umask 077
program="$work/program"
mkdir -p "$program/data" "$program/other" "$work/store"
printf '42\n' > "$program/data/number"
printf '7\n' > "$program/other/number"
head -c 32 /dev/urandom > "$work/key"
cat > "$program/program.vva" <<'SOURCE'
const SOURCE: &str = "main.vva";
const ENTRY: &str = "main";
const GRANTS: &[&str] = &["out", "root=data"];
const CASES: &[&str] = &["cases.vva"];
SOURCE
cp "$program/program.vva" "$work/manifest"
cat > "$program/main.vva" <<'SOURCE'
mod helper;
pub fn main(mut out: Stdout, mut root: Directory) {
    assert_eq!(helper::answer(), 42);
    let mut file = root.open("number").unwrap();
    let bytes = file.read_to_end().unwrap();
    out.write(&bytes);
}
SOURCE
printf 'pub fn answer() -> i64 { 42 }\n' > "$program/helper.vva"
cat > "$program/cases.vva" <<'SOURCE'
// expect: value 42
pub fn probe() -> i64 { 42 }
SOURCE
fail() { printf 'program directory: %s\n' "$*" >&2; exit 1; }
reject() {
    local label=$1 expected=$2
    shift 2
    if "$compiler" "$@" >"$work/errors" 2>&1; then fail "$label was accepted"; fi
    grep -Fq "$expected" "$work/errors" || fail "$label did not name $expected"
}
cp "$program/main.vva" "$program/renamed.rs"
reject source-suffix E_SOURCE_EXTENSION check "$program/renamed.rs"
# A same-named ambient program must not mask a scoped file's suffix.
mkdir "$work/renamed.rs"
cp "$work/manifest" "$work/renamed.rs/program.vva"
(cd "$work" && reject scoped-source-suffix 'renamed.rs: E_SOURCE_EXTENSION' \
    check renamed.rs --source-dir "$program" --manifest-bytes 0)
rm "$program/renamed.rs"
mv "$program/helper.vva" "$program/helper.rs"
reject module-suffix E_MODULE_MISSING check "$program/main.vva"
reject directory-module-suffix E_MODULE_MISSING check "$program"
mv "$program/helper.rs" "$program/helper.vva"
"$compiler" check "$program" > "$work/check"
test ! -s "$work/check" || fail 'directory check printed output'
"$compiler" ir "$program" -o "$work/directory.vvair"
"$compiler" check "$work/directory.vvair"
"$compiler" ir main.vva --source-dir "$program" -o "$work/source.vvair"
cmp "$work/source.vvair" "$work/directory.vvair"
"$compiler" build "$program" -o "$work/image"
(cd /; "$work/image") > "$work/output"
cmp "$program/data/number" "$work/output"
"$compiler" authority "$program" > "$work/authority"
grep -Fq "$program/program.vva" "$work/authority" || fail 'authority omitted manifest'
grep -Fq 'root=data' "$work/authority" || fail 'authority omitted configured value'
"$compiler" test "$program" --jobs 1 > "$work/tests"
grep -Fq '2 route checks' "$work/tests" || fail 'directory cases missed an executor'
sed 's/"cases.vva"/"."/' "$work/manifest" > "$program/program.vva"
"$compiler" test "$program" --jobs 1 > "$work/tests"
grep -Fq '2 route checks' "$work/tests" || fail 'directory case collection did not run'
cp "$work/manifest" "$program/program.vva"
"$compiler" build "$program"
cmp "$work/image" "$program/program.elf"

# Manifest context is part of the request key: raw relative direct-CLI grants
# have a different meaning even with the same source root, entry and spellings.
reuse=(--store "$work/store" --store-key "$work/key")
"$compiler" build "$program" "${reuse[@]}" -o "$work/cached"
"$compiler" build main.vva --source-dir "$program" --entry main --grant out --grant root=data \
    "${reuse[@]}" -o "$work/direct"
"$compiler" build main.vva --source-dir "$program" --entry main --grant out --grant root=data \
    --no-store -o "$work/reference"
cmp "$work/direct" "$work/reference"
sed 's/root=data/root=other/' "$work/manifest" > "$program/program.vva"
"$compiler" build "$program" "${reuse[@]}" -o "$work/cached"
(cd /; "$work/cached") > "$work/output"
cmp "$program/other/number" "$work/output"
cp "$work/manifest" "$program/program.vva"

# An existing env: directory grant selects its value at invocation; it is not
# a manifest-relative path. The same built image must observe either directory.
sed 's/root=data/root=env:VELVALIA_PROGRAM_DIRECTORY_ROOT/' "$work/manifest" > "$program/program.vva"
"$compiler" build "$program" "${reuse[@]}" -o "$work/environment"
"$compiler" authority "$program" > "$work/authority"
grep -Fq 'root=env:VELVALIA_PROGRAM_DIRECTORY_ROOT' "$work/authority" || fail 'authority lost the environment grant'
for selection in data other; do
    (cd /; env VELVALIA_PROGRAM_DIRECTORY_ROOT="$program/$selection" "$work/environment") > "$work/output"
    cmp "$program/$selection/number" "$work/output"
done
for engine in native interpreter; do
    env VELVALIA_PROGRAM_DIRECTORY_ROOT="$program/other" "$compiler" run "$program" --engine "$engine" --no-store > "$work/output"
    cmp "$program/other/number" "$work/output"
done
sed 's/root=data/root=env:/' "$work/manifest" > "$program/program.vva"
reject empty-environment 'directory environment grant needs one nonempty variable name' build "$program"
cp "$work/manifest" "$program/program.vva"

for command in check ir build test authority; do
    sed 's/"out", "root=data"/"out"/' "$work/manifest" > "$program/program.vva"
    reject "missing-$command" 'missing --grant root' "$command" "$program"
    grep -Fq "$program/program.vva" "$work/errors" || fail 'missing grant omitted manifest'
    grep -Fq 'main.vva::main(out, root)' "$work/errors" || fail 'missing grant omitted entry signature'
    sed 's/"out", "root=data"/"out", "root=data", "clock"/' "$work/manifest" > "$program/program.vva"
    reject "extra-$command" 'unknown grant clock' "$command" "$program"
    grep -Fq "$program/program.vva" "$work/errors" || fail 'unused grant omitted manifest'
    grep -Fq 'main.vva::main(out, root)' "$work/errors" || fail 'unused grant omitted entry signature'
done
cp "$work/manifest" "$program/program.vva"
sed 's/ENTRY: \&str = "main"/ENTRY: \&str = "absent"/' "$work/manifest" > "$program/program.vva"
reject unknown-entry 'E_ENTRY unknown function absent' check "$program"
cp "$work/manifest" "$program/program.vva"
reject check-override-grant 'E_USAGE --grant requires' check "$program" --grant out
reject ir-override-entry E_PROGRAM ir "$program" --entry main
reject check-override-root E_PROGRAM check "$program" --source-dir "$program"
reject override-grant E_PROGRAM build "$program" --grant out
reject override-entry E_PROGRAM authority "$program" --entry main
reject override-root E_PROGRAM test "$program" --source-dir "$program"
sed 's/expect: value 42/expect: value 41/' "$program/cases.vva" > "$work/bad-case"
cp "$work/bad-case" "$program/cases.vva"
reject case-failure E_TEST test "$program" --jobs 1

sed 's/SOURCE: \&str = "main.vva"/SOURCE: \&str = "..\/main.vva"/' "$work/manifest" > "$program/program.vva"
reject build-source-escape E_PROGRAM build "$program"
reject source-escape E_PROGRAM check "$program"
sed 's/\&\["cases.vva"\]/\&["..\/cases.vva"]/' "$work/manifest" > "$program/program.vva"
reject case-escape E_PROGRAM test "$program"
sed '/const CASES/d' "$work/manifest" > "$program/program.vva"
reject missing-cases 'missing CASES' authority "$program"
cp "$work/manifest" "$program/program.vva"
printf 'const ENTRY: &str = "main";\n' >> "$program/program.vva"
reject duplicate-entry 'duplicate ENTRY' build "$program"
sed 's/SOURCE: \&str = "main.vva"/SOURCE: \&str = choose()/' "$work/manifest" > "$program/program.vva"
reject literal-only 'SOURCE must be a string literal' build "$program"
sed 's/GRANTS: \&\[\&str\]/GRANTS: bool/' "$work/manifest" > "$program/program.vva"
reject manifest-type 'GRANTS must have type &[&str]' build "$program"

# The same case name beneath two reviewed roots must keep distinct cache identity.
for answer in 41 42; do
    rooted="$work/root-$answer"
    mkdir -p "$rooted/cases/pieces"
    cat >"$rooted/program.vva" <<'SOURCE'
const SOURCE: &str = "main.vva";
const ENTRY: &str = "main";
const GRANTS: &[&str] = &[];
const CASES: &[&str] = &["./cases//probe.vva"];
SOURCE
    printf 'pub fn main() {}\n' >"$rooted/main.vva"
    printf '// expect: value %s\nmod pieces;\npub fn probe() -> usize { pieces::answer() }\n' "$answer" >"$rooted/cases/probe.vva"
    printf 'mod selected;\npub fn answer() -> usize { selected::answer() }\n' >"$rooted/cases/pieces/mod.vva"
    printf 'pub fn answer() -> usize { include_bytes!("../../body").len() }\n' >"$rooted/cases/pieces/selected.vva"
    printf '%0*d' "$answer" 0 >"$rooted/body"
    "$compiler" test "$rooted" "${reuse[@]}" --jobs 1 >"$work/tests"
    grep -Fq '2 route checks' "$work/tests"
done

# Exact inputs fit, while a smaller budget fails before cache or artifact publication.
limited="$work/limited"
mkdir "$limited" "$work/limit-store"
printf 'pub fn main() -> usize { include_bytes!("body").len() }\n' >"$limited/main.vva"
printf 'four' >"$limited/body"
source_bytes=$(wc -c <"$limited/main.vva")
total_bytes=$((source_bytes + 4))
manifest_bytes=$(wc -c <"$work/manifest")
for mode in cold memo; do
    if [[ $mode == cold ]]; then limits=(--no-store)
    else limits=(--store "$work/limit-store" --store-key "$work/key"); fi
    compiler_input=(--source-dir "$limited" "${limits[@]}")
    rm -f "$work/limited-image"
    reject "source-budget-$mode" 'E_IO --input-bytes byte budget exceeded' \
        build main.vva "${compiler_input[@]}" --input-bytes "$((total_bytes - 1))" -o "$work/limited-image" --stats
    grep -Eq 'main.vva:[0-9]+:[0-9]+:' "$work/errors"
    [[ ! -e "$work/limited-image" ]]
    if [[ $mode == memo ]]; then grep -Fq '"store_writes":0' "$work/errors"; fi
    "$compiler" build main.vva "${compiler_input[@]}" --input-bytes "$total_bytes" -o "$work/limited-image"
    if [[ $mode == memo ]]; then
        "$compiler" build main.vva "${compiler_input[@]}" --input-bytes "$total_bytes" -o "$work/limited-image" \
            --stats 2>"$work/stats"
        grep -Fq '"build_reused":1' "$work/stats"
    fi
    ir_bytes=$(wc -c <"$work/directory.vvair")
    "$compiler" check "$work/directory.vvair" "${limits[@]}" --input-bytes "$ir_bytes"
    reject "ir-budget-$mode" "$work/directory.vvair:1:1: E_IO --input-bytes byte budget exceeded" \
        check "$work/directory.vvair" "${limits[@]}" --input-bytes "$((ir_bytes - 1))"
    cp "$work/manifest" "$program/program.vva"
    "$compiler" check "$program" "${limits[@]}" --manifest-bytes "$manifest_bytes"
    reject "manifest-budget-$mode" "$program/program.vva:1:1: E_IO --manifest-bytes byte budget exceeded" \
        check "$program" "${limits[@]}" --manifest-bytes "$((manifest_bytes - 1))"
done

# The final manifest refusal was expected; do not print it for a later failure.
: > "$work/errors"

# Each reviewed directory builds its real entry and runs a focused contract.
# Full module suites remain in the consumer campaigns; they are not repeated here.
printf 'Program directory fixture %s ms; load %s -> %s\n' \
    "$((($(date +%s%N) - suite_started_ns) / 1000000))" "$suite_load_before" "$(cat /proc/loadavg)"
for adopted in examples/site examples/journal examples/desk; do
    if [[ ! -f "$adopted/program.vva" ]]; then
        printf 'pending program-directory %s: supply SOURCE, ENTRY, GRANTS and CASES in program.vva\n' "$adopted"
        continue
    fi
    adopted_started_ns=$(date +%s%N)
    adopted_load_before=$(cat /proc/loadavg)
    "$compiler" build "$adopted" "${adoption_reuse[@]}" -o "$work/adopted"
    "$compiler" authority "$adopted" "${adoption_reuse[@]}" > "$work/adopted-authority"
    adopted_built_ns=$(date +%s%N)
    adopted_load_built=$(cat /proc/loadavg)
    "$compiler" test "$adopted" --jobs 1 --stats "${adoption_reuse[@]}"
    printf 'Program directory %s build+authority %s ms; cases %s ms; load %s -> %s -> %s\n' \
        "$adopted" "$(((adopted_built_ns - adopted_started_ns) / 1000000))" \
        "$((($(date +%s%N) - adopted_built_ns) / 1000000))" \
        "$adopted_load_before" "$adopted_load_built" "$(cat /proc/loadavg)"
done
bash tools/programs-unit-cases.sh "$compiler" src/programs_directory_cases.vva
printf 'ok program directories (checking, IR export, module discovery, cases, authority, exact grants, invocation environment, literal source, isolated cache identity)\n'
