#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
fixture=$(realpath examples/llama/fixture/gguf)
umask 077
mkdir -p target
work=$(mktemp -d "$PWD/target/gguf.XXXXXX")
cleanup() {
    local status=$?
    if ((status)) || [[ ${VELVALIA_GGUF_KEEP:-0} == 1 ]]; then
        printf 'gguf fixture: %s\n' "$work" >&2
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
fail() { printf 'gguf: %s\n' "$*" >&2; exit 1; }
(cd "$fixture" && sha256sum --quiet --strict -c GGUF_SHA256SUMS) || fail 'fixture digests'
grants=(--grant arguments --grant "models=$fixture" --grant clock --grant output --grant errors)
"$compiler" build examples/llama/whole.vva -o "$work/legacy" "${grants[@]}" > "$work/legacy.build.out" 2> "$work/legacy.build.err" || fail 'legacy build'
"$compiler" build examples/llama/gguf_main.vva -o "$work/gguf" "${grants[@]}" > "$work/gguf.build.out" 2> "$work/gguf.build.err" || fail 'GGUF build'
"$compiler" test examples/llama/gguf_main.vva --engine native --jobs 1 --no-store > "$work/formats.native.out" 2> "$work/formats.native.err" || fail 'native format tests'
"$compiler" test examples/llama/gguf_main.vva --engine interpreter --jobs 1 --no-store > "$work/formats.interpreter.out" 2> "$work/formats.interpreter.err" || fail 'interpreter format tests'
run_case() {
    local name=$1 steps=$2 prompt=$3
    (cd "$fixture" && "$work/legacy" tiny-q4.bin tiny-q4-tokenizer.bin "$steps" "$prompt") > "$work/$name.legacy.out" 2> "$work/$name.legacy.err" || fail "$name legacy execution"
    (cd "$fixture" && "$work/gguf" tiny-q4.gguf "$steps" "$prompt") > "$work/$name.gguf.out" 2> "$work/$name.gguf.err" || fail "$name GGUF execution"
    cmp "$fixture/expected-$name.txt" "$work/$name.legacy.out" || fail "$name legacy expectation"
    cmp "$fixture/expected-$name.txt" "$work/$name.gguf.out" || fail "$name GGUF expectation"
    cmp "$work/$name.legacy.out" "$work/$name.gguf.out" || fail "$name route parity"
    grep -Eq '^load_ms [0-9]+$' "$work/$name.gguf.err" || fail "$name timing report"
}
run_case empty-2 2 ''
run_case empty-8 8 ''
run_case once-16 16 'Once'
run_case story-16 16 'Once upon a time'
run_case utf8-16 16 'héllo ☃ Once!'
"$compiler" run examples/llama/gguf_main.vva --engine interpreter "${grants[@]}" -- tiny-q4.gguf 2 '' > "$work/interpreter.out" 2> "$work/interpreter.err" || fail 'interpreter execution'
cmp "$fixture/expected-empty-2.txt" "$work/interpreter.out" || fail 'interpreter expectation'
head -c 100 "$fixture/tiny-q4.gguf" > "$work/truncated.gguf"
invalid_grants=(--grant arguments --grant "models=$work" --grant clock --grant output --grant errors)
"$compiler" build examples/llama/gguf_main.vva -o "$work/gguf-invalid" "${invalid_grants[@]}" > "$work/invalid.build.out" 2> "$work/invalid.build.err" || fail 'invalid-input build'
"$work/gguf-invalid" truncated.gguf 2 '' > "$work/truncated.out" 2> "$work/truncated.err" || fail 'truncated input execution status'
grep -F 'gguf:' "$work/truncated.err" > /dev/null || fail 'truncated input was not diagnosed'
printf '%s\n' 'ok gguf: Q4_0/Q6_K mixed tensors, SentencePiece prompts, native parity and interpreter execution; truncated input refused'
