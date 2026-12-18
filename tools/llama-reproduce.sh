#!/usr/bin/env bash
# Reproduce the llama example's parity and speed claims against upstream llama2.c.
# Usage: tools/llama-reproduce.sh WORK_DIRECTORY [--interpreter]
# Needs git, curl, cc, sha256sum and a built target/velvalia. The work directory
# receives the downloads, builds and report.txt; nothing is written to the repository.
set -euo pipefail
cd "$(dirname "$0")/.."
(( $# >= 1 )) || { echo 'usage: tools/llama-reproduce.sh WORK_DIRECTORY [--interpreter]' >&2; exit 2; }
repo=$PWD
compiler=$repo/target/velvalia
mkdir -p "$1"
work=$(realpath "$1")
interpreter=${2:-}
fail() { printf 'llama-reproduce: %s\n' "$*" >&2; exit 1; }
report=$work/report.txt
: > "$report"
say() { printf '%s\n' "$*" | tee -a "$report"; }

upstream=350e04fe35433e6d2941dce5a1f53308f87058eb
models=$work/models
mkdir -p "$models"
[[ -d $work/llama2.c ]] || git clone -q https://github.com/karpathy/llama2.c.git "$work/llama2.c"
git -C "$work/llama2.c" checkout -q "$upstream"
fetch() {
    local url=$1 name=$2 digest=$3
    [[ -f $models/$name ]] || curl -fsSL -o "$models/$name" "$url"
    printf '%s  %s\n' "$digest" "$models/$name" | sha256sum --quiet -c - || fail "digest of $name"
    say "input $name $digest $url"
}
hf=https://huggingface.co/karpathy/tinyllamas/resolve/main
fetch "$hf/stories15M.bin" stories15M.bin cd590644d963867a2b6e5a1107f51fad663c41d79c149fbecbbb1f95fa81f49a
fetch "$hf/stories260K/stories260K.bin" stories260K.bin b0a507e7ad0f626624f17112325e66691f9076d622e1d3274d103d00299f2696
fetch "$hf/stories260K/tok512.bin" tok512.bin 037cb335abb25d1fa9e8ecae30ed2a3a8ace9302862ebcdc05d51a6bbb10c312
cp "$work/llama2.c/tokenizer.bin" "$models/tokenizer.bin"
printf '%s  %s\n' 50a52ef822ee9e83de5ce9d0be0a025a773d019437f58b5ff9dcafb063ece361 "$models/tokenizer.bin" \
    | sha256sum --quiet -c - || fail 'digest of tokenizer.bin'
say "input tokenizer.bin 50a52ef822ee9e83de5ce9d0be0a025a773d019437f58b5ff9dcafb063ece361 llama2.c@$upstream"

say "velvalia $(git rev-parse HEAD) compiler sha256 $(sha256sum "$compiler" | cut -d' ' -f1)"
say "machine $(lscpu | sed -n 's/^Model name: *//p'), $(nproc) CPUs, Linux $(uname -r)"
say "cc $(cc --version | head -1)"
say "load average before benchmark: $(cut -d" " -f1-3 /proc/loadavg)"
cc -O2 -o "$work/run-O2" "$work/llama2.c/run.c" -lm
cc -O3 -o "$work/run-O3" "$work/llama2.c/run.c" -lm
cc -O3 -march=native -o "$work/run-O3-native" "$work/llama2.c/run.c" -lm
LLAMA_MODELS=$models "$compiler" build examples/llama -o "$work/llama" > /dev/null

prompt='Once upon a time'
parity() {
    local model=$1 tokenizer=$2 steps=$3
    "$work/run-O3" "$models/$model" -z "$models/$tokenizer" -t 0 -n "$steps" -i "$prompt" \
        > "$work/$model.$steps.reference" 2> /dev/null
    LLAMA_MODELS=$models "$work/llama" "$model" "$tokenizer" "$steps" "$prompt" \
        > "$work/$model.$steps.velvalia" 2> /dev/null
    cmp "$work/$model.$steps.reference" "$work/$model.$steps.velvalia" || fail "$model output differs"
    say "parity native $model steps=$steps identical $(sha256sum < "$work/$model.$steps.velvalia" | cut -d' ' -f1)"
}
parity stories260K.bin tok512.bin 128
parity stories15M.bin tokenizer.bin 128
if [[ $interpreter == --interpreter ]]; then
    LLAMA_MODELS=$models "$compiler" run examples/llama --engine interpreter -- \
        stories260K.bin tok512.bin 128 "$prompt" > "$work/interpreter.out" 2> /dev/null
    cmp "$work/stories260K.bin.128.reference" "$work/interpreter.out" || fail 'interpreter output differs'
    say 'parity interpreter stories260K.bin steps=128 identical'
fi

# Five rounds; each round runs every binary once, so drift spreads across them.
# Decode rate counts the tokens after the first, timed from the first token, as llama2.c does.
steps=256
declare -A rates loads walls
for round in 1 2 3 4 5; do
    for binary in run-O2 run-O3 run-O3-native; do
        start=$(date +%s%N)
        rate=$("$work/$binary" "$models/stories15M.bin" -z "$models/tokenizer.bin" -t 0 -n $steps -i "$prompt" 2>&1 >/dev/null \
            | sed -n 's/^achieved tok\/s: //p')
        rates[$binary]+="$rate "
        walls[$binary]+="$(( ($(date +%s%N) - start) / 1000000 )) "
    done
    start=$(date +%s%N)
    timing=$(LLAMA_MODELS=$models "$work/llama" stories15M.bin tokenizer.bin $steps "$prompt" 2>&1 >/dev/null)
    walls[velvalia]+="$(( ($(date +%s%N) - start) / 1000000 )) "
    tokens=$(sed -n 's/^decode_tokens \([0-9]*\) .*/\1/p' <<< "$timing")
    micros=$(sed -n 's/.* decode_us \([0-9]*\)$/\1/p' <<< "$timing")
    rates[velvalia]+="$(awk -v t="$tokens" -v u="$micros" 'BEGIN { printf "%.3f", t / u * 1000000 }') "
    loads[velvalia]+="$(sed -n 's/^load_ms //p' <<< "$timing") "
done
median() { tr ' ' '\n' | sed '/^$/d' | sort -g | sed -n 3p; }
say "benchmark stories15M.bin steps=$steps median of 5 decode tok/s (all five in brackets)"
for binary in run-O2 run-O3 run-O3-native velvalia; do
    say "  $binary $(median <<< "${rates[$binary]}") [${rates[$binary]% }] wall_ms median $(median <<< "${walls[$binary]}")"
done
say "  velvalia load_ms median $(median <<< "${loads[velvalia]}") [${loads[velvalia]% }]"
say 'complete'
