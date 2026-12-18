#!/usr/bin/env bash
# Document composition through two independently checked and linked units.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
library=$PWD/library
umask 077
mkdir -p target
work=$(mktemp -d "$PWD/target/document-units.XXXXXX")
cleanup() {
    status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        printf 'document-units failure; diagnostics:\n' >&2
        for log in "$work"/*.err; do [[ ! -s $log ]] || { echo "$log" >&2; tail -n 50 "$log" >&2; }; done
    fi
    if [[ ${VELVALIA_DOCUMENT_UNITS_KEEP:-0} == 1 ]]; then
        printf 'retained_fixture=%s\n' "$work" >&2
    else
        rm -rf -- "$work"
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'document-units: %s\n' "$*" >&2; exit 1; }
mkdir "$work/source" "$work/store" "$work/import"
cp examples/document_units/{app,components,whole,units}.vva "$work/source/"
cp examples/document_units/expected.txt "$work/expected"
cp tests/fixtures/document_unit_graph.vva "$work/source/graph.vva"
head -c 32 /dev/urandom > "$work/key"
common=(--source-dir "$work/source" --library-dir "$library" --store "$work/store" --store-key "$work/key")
grep -Fq 'Box<dyn Component>' "$work/source/components.vva" || fail 'missing owned dynamic component'
if grep -Eq '\b(Stdout|Stderr|World)\b' "$work/source/components.vva"; then fail 'component unit includes a host capability'; fi
build() {
    local phase=$1
    "$compiler" build-units units.vva "${common[@]}" --grant output -o "$work/$phase" --stats \
        > "$work/$phase.stats" 2> "$work/$phase.err" || fail "$phase independently checked image"
}
check_stats() {
    local phase=$1 pattern=$2
    grep -Fq "$pattern" "$work/$phase.stats" || { cat "$work/$phase.stats" >&2; fail "$phase: expected $pattern"; }
}
image_value() {
    local phase=$1 expected=$2
    "$work/$phase" > "$work/$phase.output" 2> "$work/$phase.run.err" || fail "$phase native execution"
    [[ ! -s "$work/$phase.run.err" ]] || fail "$phase native stderr"
    cmp "$expected" "$work/$phase.output" || fail "$phase output mismatch"
}
interpreter_value() {
    local phase=$1 expected=$2
    "$compiler" run whole.vva "${common[@]}" --grant output --engine interpreter \
        > "$work/$phase.interpreted" 2> "$work/$phase.interpreter.err" || fail "$phase whole-program interpreter"
    [[ ! -s "$work/$phase.interpreter.err" ]] || fail "$phase interpreter stderr"
    cmp "$expected" "$work/$phase.interpreted" || fail "$phase interpreter mismatch"
}
refused() {
    local phase=$1 reason=$2
    if "$compiler" build-units units.vva "${common[@]}" --grant output -o "$work/body" \
        > "$work/$phase.stdout" 2> "$work/$phase.err"; then fail "$phase: modified contract admitted"; fi
    [[ ! -s "$work/$phase.stdout" ]] || fail "$phase: refusal printed success output"
    grep -Fq "$reason" "$work/$phase.err" || fail "$phase: missing $reason"
    cmp "$work/previous-image" "$work/body" || fail "$phase overwrote published image"
}

build cold
check_stats cold 'checked=2 reused=0 emitted=2'
image_value cold "$work/expected"
interpreter_value cold "$work/expected"
build warm
check_stats warm 'checked=0 reused=2 emitted=0'
cmp "$work/cold" "$work/warm" || fail 'warm image differs despite identical source'
image_value warm "$work/expected"
for engine in native interpreter; do
    "$compiler" test "$work/source/graph.vva" --library-dir "$library" --no-store \
        --jobs 1 --engine "$engine" > "$work/graph-$engine.out" 2> "$work/graph-$engine.err" \
        || fail "component graph API test/$engine"
    grep -Fxq "ok 1 tests" "$work/graph-$engine.out" || fail "component graph API test count/$engine"
done

# An in-ceiling concrete method changes actual rendered bytes, but does not
# broaden the imported signature, inherited predicate or authority graph.
sed -i 's/page.line(depth, "# ", self.title.as_str());/page.line(depth, "## ", self.title.as_str());/' "$work/source/components.vva"
sed 's/^\([[:space:]]*\)# /\1## /' "$work/expected" > "$work/revised-expected"
build body
check_stats body 'checked=1 reused=1 emitted=1'
image_value body "$work/revised-expected"
interpreter_value body "$work/revised-expected"
cmp "$work/body.output" "$work/body.interpreted" || fail 'changed unit/interpreter bytes differ'
cp "$work/body" "$work/previous-image"
cp "$work/source/components.vva" "$work/valid-components"

# An explicit concrete guard may restate an inherited predicate exactly, not
# strengthen or weaken it. No refused build may replace the valid image.
sed -i '/^impl Component for Heading {$/a\    #[requires(depth <= 9usize)]' "$work/source/components.vva"
refused mismatch 'implementation preconditions must exactly match the trait declaration'
cp "$work/valid-components" "$work/source/components.vva"

# Changing a trait promise changes the unit interface even if no method body
# gained effects. The app's empty authority envelope must refuse the import.
sed -i '0,/^    #\[authority()\]$/s//    #[authority(stdout_write)]/' "$work/source/components.vva"
refused authority 'E_AUTHORITY'
cp "$work/valid-components" "$work/source/components.vva"

# An honest predicate revision is admitted only after the dependent rechecks.
# This is distinct from the separately re-signed forged-import refusal below.
sed -i 's/\[requires(depth <= 8usize)\]/[requires(depth <= 9usize)]/' "$work/source/components.vva"
build predicate
check_stats predicate 'checked=2 reused=0 emitted=2'
image_value predicate "$work/revised-expected"
interpreter_value predicate "$work/revised-expected"

# An unconditional zero refuses before publication. A conditional zero reaches
# the inherited exit guard on the actual dynamic witness.
cp "$work/source/components.vva" "$work/predicate-components"
sed -i 's/^        1usize$/        0usize/' "$work/source/components.vva"
refused zero-return 'components.vva:31:5: E_CONTRACT cannot prove inherited postcondition'
grep -Fq "result >= 1usize (declared at $work/source/components.vva:17:5)" "$work/zero-return.err" || fail 'missing inherited lower bound'
sed -i 's/^        0usize$/        if depth == 0usize { 0usize } else { 1usize }/' "$work/source/components.vva"
build false-ensures
if "$work/false-ensures" > "$work/postcondition.output" 2> "$work/postcondition.err"; then
    fail 'false inherited postcondition executed normally'
fi
grep -Fq 'R0010 postcondition failed' "$work/postcondition.output" || fail 'missing inherited postcondition trap'
cp "$work/predicate-components" "$work/source/components.vva"

# An inherited precondition also traps before reaching a dynamic method body.
sed -i "s/\[requires(depth <= 9usize)\]/[requires(depth > 99usize)]/" "$work/source/components.vva"
build false-requires
if "$work/false-requires" > "$work/precondition.output" 2> "$work/precondition.err"; then
    fail "false inherited precondition executed normally"
fi
grep -Fq "R0009 precondition failed" "$work/precondition.output" || fail "missing inherited precondition trap"
cp "$work/predicate-components" "$work/source/components.vva"

# The interface-restoration case uses the real checked-unit checker, reseals
# the altered declarations with a valid private key and rejects stale imports.
sh tools/harness-closure.sh tests/fixtures/document_unit_import_integrity.vva "$work/import"
"$compiler" build main.vva --source-dir "$work/import" --library-dir "$library" \
    --no-store --grant output -o "$work/import-checker" > "$work/import-build.stdout" \
    2> "$work/import-build.err" || fail 'independent import-contract harness build'
"$work/import-checker" > "$work/import-checker.out" 2> "$work/import-checker.err" \
    || fail 'independent import-contract harness runtime'
grep -Fxq 'ok document-unit-imports: 7 authenticated predicate/authority changes refused for stale app imports' \
    "$work/import-checker.out" || fail 'authenticated import results'

printf '%s\n' 'ok document units: native/whole interpreter byte parity, two cold/warm units, in-ceiling method edit with app reuse, contract/authority refusals, re-signed import graph and runtime predicate'
