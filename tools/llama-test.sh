#!/usr/bin/env bash
# The llama example: four checked units against outputs of upstream llama2.c.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
library=$PWD/library
umask 077
mkdir -p target
work=$(mktemp -d "$PWD/target/llama.XXXXXX")
cleanup() {
    local status=$?
    if ((status)) || [[ ${VELVALIA_LLAMA_KEEP:-0} == 1 ]]; then
        printf 'llama fixture: %s\n' "$work" >&2
        if ((status)); then
            for log in "$work"/*.err; do
                [[ ! -s $log ]] || { echo "$log" >&2; tail -n 40 "$log" >&2; }
            done
        fi
    else
        rm -rf -- "$work"
    fi
}
trap cleanup EXIT
fail() { printf 'llama: %s\n' "$*" >&2; exit 1; }
fixture=examples/llama/fixture
mkdir "$work/source" "$work/parent" "$work/store" "$work/models"
cp examples/llama/*.vva "$work/source/"
cp "$work/source/"*.vva "$work/parent/"
head -c 32 /dev/urandom > "$work/key"

# make.py wrote the model files; upstream llama2.c wrote expected-N.txt. The hosted
# gate image has no Python, so the digests pin all five inputs instead.
(cd "$fixture" && sha256sum --quiet --strict -c SHA256SUMS) || fail 'fixture digests'
cp "$fixture/tiny.bin" "$fixture/tiny-tokenizer.bin" "$work/models/"

# expected-N.txt is upstream llama2.c run.c at temperature 0 with -n 0 (seq_len steps).
prompts=('Once upon a time' $'h\xc3\xa9llo \xe2\x98\x83 Once!' '')
grants=(--grant arguments --grant "models=$work/models" --grant clock --grant output --grant errors)
common=(--source-dir "$work/source" --library-dir "$library")
store=(--store "$work/store" --store-key "$work/key")
generate() {
    local image=$1 case=$2
    "$image" tiny.bin tiny-tokenizer.bin 0 "${prompts[case - 1]}" > "$image.$case.output" 2> "$image.$case.timing" \
        || fail "$image case $case execution"
    grep -Eq '^load_ms [0-9]+$' "$image.$case.timing" || fail "$image case $case timing report"
    cmp "$fixture/expected-$case.txt" "$image.$case.output" || fail "$image case $case output"
}
build() {
    local phase=$1 counts=$2
    "$compiler" build-units units.vva "${common[@]}" "${store[@]}" "${grants[@]}" \
        -o "$work/$phase" --stats > "$work/$phase.stats" 2> "$work/$phase.err" \
        || fail "$phase unit build"
    grep -Fx "VELVALIA_UNITS $counts total=4" "$work/$phase.stats" || fail "$phase reuse counts"
    for case in 1 2 3; do generate "$work/$phase" "$case"; done
}

build cold 'checked=4 reused=0 emitted=4'
build warm 'checked=0 reused=4 emitted=0'
cmp "$work/cold" "$work/warm" || fail 'unchanged build bytes'
"$compiler" build whole.vva "${common[@]}" --no-store "${grants[@]}" -o "$work/whole" \
    > "$work/whole.out" 2> "$work/whole.err" || fail 'whole native build'
for case in 1 2 3; do generate "$work/whole" "$case"; done
for case in 1 2; do
    LLAMA_MODELS=$work/models "$compiler" run examples/llama --engine interpreter -- \
        tiny.bin tiny-tokenizer.bin 0 "${prompts[case - 1]}" \
        > "$work/interpreted.$case" 2> "$work/interpreted.$case.timing" || fail "interpreter case $case"
    cmp "$fixture/expected-$case.txt" "$work/interpreted.$case" || fail "interpreter case $case output"
done

# A pure-math body edit (fewer series terms) rechecks only math and keeps every output.
sed -i 's/    while n < 20.0 {/    while n < 12.0 {/' "$work/source/math.vva"
grep -Fq 'while n < 12.0 {' "$work/source/math.vva" || fail 'math edit missing'
build edited 'checked=1 reused=3 emitted=1'
"$compiler" certificate whole.vva --against whole.vva "${common[@]}" \
    --against-source-dir "$work/parent" --against-library-dir "$library" \
    --units units.vva --against-units units.vva "${store[@]}" \
    --format json --limit 100000 > "$work/certificate.json" 2> "$work/certificate.err" \
    || fail 'checked certificate'
jq -e '.all_other_instances_identical and .counts.omitted == 0
    and .counts.modified == 1 and .counts.added == 0 and .counts.removed == 0
    and (.changes | length) == 1
    and .changes[0].kind == "instance" and .changes[0].identity == "ir:math::sin_cos_kernel"' \
    "$work/certificate.json" > /dev/null || { cat "$work/certificate.json"; fail 'certificate scope'; }

# Reading the environment inside the transformer is refused by its empty ceiling.
cp "$work/edited" "$work/published"
sed -i 's/^pub fn forward(model: &mut Model, token: usize, position: usize) {$/pub fn forward(model: \&mut Model, token: usize, position: usize, probe: \&mut Environment) {\n    let leaked = probe.get();\n    drop(leaked);/' \
    "$work/source/transformer.vva"
grep -Fq 'let leaked = probe.get();' "$work/source/transformer.vva" || fail 'authority mutation missing'
if "$compiler" build-units units.vva "${common[@]}" "${store[@]}" "${grants[@]}" \
    -o "$work/edited" > "$work/widened.out" 2> "$work/widened.err"; then
    fail 'transformer admitted an environment read'
fi
grep -F 'E_AUTHORITY' "$work/widened.err" | grep -Fq 'transformer.vva' || fail 'wrong authority refusal'
cmp "$work/published" "$work/edited" || fail 'refusal overwrote published image'
printf '%s\n' 'ok llama: four checked units match llama2.c on three prompts across units, whole native and interpreter; math-only recheck; transformer environment read refused'
