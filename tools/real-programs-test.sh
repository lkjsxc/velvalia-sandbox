#!/usr/bin/env bash
# Required offline gate: original assertions, verified provenance and native corpus.
# The expensive full interpreted corpus is an explicit milestone rerun only.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=target/velvalia
full_interpreter=no
if (($#)) && [[ $1 != --* ]]; then compiler=$1; shift; fi
while (($#)); do
    case "$1" in
        --full-interpreter) full_interpreter=yes; shift ;;
        *) printf 'usage: %s [COMPILER] [--full-interpreter]\n' "$0" >&2; exit 2 ;;
    esac
done
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[[ -x "$compiler" ]] || { printf 'compiler is not executable: %s\n' "$compiler" >&2; exit 1; }
bash tools/real-programs/rerank-test.sh "$compiler"
source=examples/real_programs/levenshtein
entry="$source/main.vva"
golden=tests/fixtures/real_programs_levenshtein.output.gz
[[ -f "$golden" ]] || { printf 'missing checked corpus: %s\n' "$golden" >&2; exit 1; }
mkdir -p target
work=$(mktemp -d "$PWD/target/real-programs.XXXXXX")
cleanup() {
    local status=$?
    trap - EXIT
    if ((status)); then
        for log in "$work"/*.err "$work"/*-tests.out "$work/authority.out"; do
            [[ ! -f "$log" ]] || { printf '%s\n' "$log" >&2; cat "$log" >&2; }
        done
    fi
    rm -rf -- "$work"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
"$compiler" build tools/real-programs/levenshtein-provenance.vva --library-dir library --no-store \
    --grant source=env:VELVALIA_PROVENANCE_SOURCE --grant output --grant errors --grant status \
    -o "$work/provenance" > "$work/provenance-build.out" 2> "$work/provenance-build.err"
VELVALIA_PROVENANCE_SOURCE="$PWD/$source" "$work/provenance" > "$work/provenance.json" 2> "$work/provenance.err"
test ! -s "$work/provenance.err"
"$compiler" build tools/real-programs/levenshtein-checksums.vva --library-dir library --no-store \
    --grant report --grant output --grant errors --grant status -o "$work/checksums" \
    > "$work/checksums-build.out" 2> "$work/checksums-build.err"
"$work/checksums" < "$work/provenance.json" > "$work/restored.sha256" 2> "$work/checksums.err"
test ! -s "$work/checksums.err"
# Authenticate the pinned inputs, check the inverse and compare every report
# and checksum byte before the restorer consumes them.
bash tools/real-programs/check-levenshtein.sh "$source" "$work/provenance.json" "$work/restored.sha256" "$work/oracle"
IFS= read -r expected_import < "$work/oracle/import.json"
# A malformed second digest must refuse before emitting the first checksum line.
checksum_status=0
printf '{"files":{"src/lib.rs":{"sha256":"%064d"},"tests/lib.rs":{"sha256":"bad"}}}\n' 0 |
    "$work/checksums" > "$work/checksums-refused.out" 2> "$work/checksums-refused.err" || checksum_status=$?
test "$checksum_status" -eq 255
test ! -s "$work/checksums-refused.out"
printf 'levenshtein-checksums: invalid SHA-256 for tests/lib.rs\n' | cmp - "$work/checksums-refused.err"
mkdir "$work/changed"
cp "$source/upstream.json" "$source/LICENSE" "$work/changed/"
{ printf ' '; cat "$source/upstream.vva"; } > "$work/changed/upstream.vva"
provenance_status=0
VELVALIA_PROVENANCE_SOURCE="$work/changed" "$work/provenance" \
    > "$work/provenance-refused.out" 2> "$work/provenance-refused.reason" || provenance_status=$?
test "$provenance_status" -eq 255
test ! -s "$work/provenance-refused.out"
printf 'provenance refusal: upstream bytes differ: src/lib.rs\n' | cmp - "$work/provenance-refused.reason"
# Keep the checked import and its normalization receipt intact. The executed
# specimen restores the original range syntax, then authenticates both complete
# upstream sections before the compiler reads the temporary .vva projection.
restored="$work/restored"
mkdir "$restored"
"$compiler" build tools/real-programs/restore-levenshtein.vva --library-dir library --no-store \
    --grant arguments --grant source=env:VELVALIA_RESTORE_SOURCE --grant output=env:VELVALIA_RESTORE_OUTPUT \
    --grant errors --grant status -o "$work/restore" > "$work/restore-build.out" 2> "$work/restore-build.err"
VELVALIA_RESTORE_SOURCE="$PWD/$source" VELVALIA_RESTORE_OUTPUT="$restored" "$work/restore"
original="$work/original"
mkdir "$original"
mv "$restored/upstream.vva" "$original/upstream.vva"
cp "$source/main.vva" "$source/corpus.vva" "$original/"
# The importer itself is now velvalia: exercise both routes against the exact
# restored upstream tree and refuse a changed digest before writing a request.
import_source="$work/import-upstream"
mkdir -p "$import_source/src" "$import_source/tests"
VELVALIA_RESTORE_SOURCE="$PWD/$source" VELVALIA_RESTORE_OUTPUT="$restored" "$work/restore" --rust
mv "$restored/upstream.rs" "$import_source/src/lib.rs"
mv "$restored/upstream_tests.rs" "$import_source/tests/lib.rs"
# The compiler under test builds the restorer; foreign tools check every byte.
(cd "$import_source" && sha256sum --check --strict --quiet "$work/restored.sha256")
{ cat "$import_source/src/lib.rs"
  printf '\n// UPSTREAM INTEGRATION TESTS: exact bodies, package header removed.\n'
  tail -n +3 "$import_source/tests/lib.rs"; } | cmp - "$original/upstream.vva"
# A refusal must precede publication of either restored file.
mkdir "$work/refused"
restore_status=0
VELVALIA_RESTORE_SOURCE="$work/changed" VELVALIA_RESTORE_OUTPUT="$work/refused" \
    "$work/restore" --rust > "$work/refused.out" 2> "$work/refused.reason" || restore_status=$?
test "$restore_status" -eq 1
test ! -s "$work/refused.out"
test -z "$(ls -A "$work/refused")"
printf 'restore-levenshtein: original library bytes differ\n' | cmp - "$work/refused.reason"
cp "$source/LICENSE" "$import_source/license"
"$compiler" build tools/real-programs/levenshtein-import.vva --source-dir . --library-dir library --no-store -o "$work/importer" > "$work/import-build.out" 2> "$work/import-build.err"
"$work/importer" "$import_source" "$source/upstream.json" "$work/import-native.json" > "$work/import-native.out" 2> "$work/import-native.err"
"$compiler" run tools/real-programs/levenshtein-import.vva --source-dir . --library-dir library --no-store --engine interpreter -- "$import_source" "$source/upstream.json" "$work/import-interpreter.json" > "$work/import-interpreter.out" 2> "$work/import-interpreter.err"
cmp "$work/import-native.out" "$work/import-interpreter.out"
test ! -s "$work/import-native.err"
test ! -s "$work/import-interpreter.err"
for engine in native interpreter; do
    printf '%s\n' "$expected_import" | cmp - "$work/import-$engine.json"
done
printf '\nchanged digest\n' >> "$import_source/license"
if "$work/importer" "$import_source" "$source/upstream.json" "$work/import-refused.json" > "$work/import-refused.out" 2> "$work/import-refused.err"; then
    printf 'importer admitted changed upstream bytes\n' >&2
    exit 1
else
    test "$?" -eq 255
fi
test ! -e "$work/import-refused.json"
grep -Fq 'upstream digest mismatch: license' "$work/import-refused.err"
entry="${original#"$PWD/"}"/main.vva
gzip -dc "$golden" > "$work/expected.out"
awk -F: 'NF != 2 || $1 != NR-1 || $2 !~ /^[0-9]+$/ { exit 1 } END { if (NR != 7239) exit 1 }' "$work/expected.out"
printf 'ok 8 tests\n' > "$work/expected-tests.out"
for engine in native interpreter; do
    "$compiler" test "$entry" --source-dir . --library-dir library --no-store --jobs 1 --engine "$engine" > "$work/$engine-tests.out" 2> "$work/$engine-tests.err"
    cmp "$work/expected-tests.out" "$work/$engine-tests.out"
    test ! -s "$work/$engine-tests.err"
done
# This upstream test reaches the algorithm. Its checked closure must have no
# grants and no observable operations, including any hidden file or oracle read.
"$compiler" authority "$entry" --source-dir . --library-dir library --no-store --entry upstream::should_work > "$work/authority.out" 2> "$work/authority.err"
cat > "$work/expected-authority.out" <<'AUTHORITY'
entry upstream::should_work
declared authority:
  none
reachable operations (conservative checked-IR branches and owned cleanup):
  none
AUTHORITY
sed -n '1,5p' "$work/authority.out" > "$work/authority-prefix.out"
cmp "$work/expected-authority.out" "$work/authority-prefix.out"
grep -Fxq '  upstream::levenshtein' "$work/authority.out"
test ! -s "$work/authority.err"
"$compiler" build "$entry" --source-dir . --library-dir library --no-store --grant output -o "$work/specimen" > "$work/build.out" 2> "$work/build.err"
"$work/specimen" > "$work/native.out" 2> "$work/native.err"
cmp "$work/expected.out" "$work/native.out"
test ! -s "$work/native.err"
if [[ "$full_interpreter" == yes ]]; then
    "$compiler" run "$entry" --source-dir . --library-dir library --no-store --grant output --engine interpreter > "$work/interpreter.out" 2> "$work/interpreter.err"
    cmp "$work/expected.out" "$work/interpreter.out"
    test ! -s "$work/interpreter.err"
    printf 'ok real programs: full interpreted 7,239-row corpus\n'
fi
bash tools/real-programs/census-test.sh "$compiler"
bash tools/real-programs/probe-test.sh "$compiler"
bash tools/real-programs/project-test.sh "$compiler"
bash tools/real-programs/verify-levenshtein-test.sh "$compiler"
printf 'ok real programs: original library syntax, independently checked native provenance, 18 provenance and 4 manifest-shape controls, native restorer with foreign hash check and refusal, native/interpreter importer, 8 tests on each engine, pure algorithm authority and 7,239 native corpus rows\n'
