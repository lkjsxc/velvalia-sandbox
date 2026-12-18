#!/usr/bin/env bash
# Compare exact output from the same authored source, including formatting.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 2 ]] || { printf 'usage: %s COMPILER RUSTC\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
rustc=$(command -v -- "$2")
mkdir -p target
work=$(mktemp -d "$PWD/target/f32-witness.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
cp -- "$compiler" "$work/compiler"
compiler=$work/compiler
cp tests/fixtures/f32/witness.vva "$work/matrix.vva"
cp tests/fixtures/f32/witness.vva "$work/matrix.rs"
cat >> "$work/matrix.vva" <<'SOURCE'
fn main(mut out: Stdout) {
    for (raw, other, double, wide) in inputs() {
        out.write(sample(raw, other, double, wide).as_bytes());
    }
    out.write(duration_summary().as_bytes());
}
SOURCE
cat >> "$work/matrix.rs" <<'SOURCE'
fn main() {
    for (raw, other, double, wide) in inputs() {
        print!("{}", sample(raw, other, double, wide));
    }
    print!("{}", duration_summary());
}
SOURCE
# Every Rust and IR artifact is made before any velvalia run starts, so a setup
# failure never leaves a run behind. The eight runs then share the witness
# worker budget: at most VELVALIA_WITNESS_JOBS of them run at once.
workers=${VELVALIA_WITNESS_JOBS:-1}
[[ $workers =~ ^[1-4]$ ]] || { printf 'VELVALIA_WITNESS_JOBS must be between one and four\n' >&2; exit 2; }
for mode in off on; do
    if [[ $mode == on ]]; then assertion=yes; else assertion=no; fi
    for optimization in 0 3; do
        "$rustc" --edition=2021 -C "debug-assertions=$assertion" -C "opt-level=$optimization" \
            "$work/matrix.rs" -o "$work/rust"
        "$work/rust" > "$work/rust-$mode-$optimization.out"
    done
    cmp "$work/rust-$mode-0.out" "$work/rust-$mode-3.out"
    "$compiler" ir "$work/matrix.vva" --library-dir library --no-store \
        --debug-assertions "$mode" -o "$work/matrix-$mode.vvair"
done
declare -A running=()
# Any exit, including a failed run or a signal, stops every run still going.
stop_runs() {
    local pid
    for pid in "${!running[@]}"; do kill "$pid" 2>/dev/null || true; done
    for pid in "${!running[@]}"; do wait "$pid" 2>/dev/null || true; done
}
trap 'stop_runs; rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
failed=0
reap() {
    local pid= status=0
    wait -n -p pid "${!running[@]}" || status=$?
    # wait -n -p unsets pid when Bash has already reaped and reported every finished
    # run; plain wait still returns a reported run's status.
    if [[ -z ${pid:-} ]]; then
        for pid in "${!running[@]}"; do break; done
        status=0
        wait "$pid" || status=$?
    fi
    local run=${running[$pid]}
    unset 'running[$pid]'
    if ((status)); then
        printf 'f32 witness %s failed\n' "$run" >&2; cat "$work/$run.err" >&2; failed=1
    fi
}
runs=()
for mode in off on; do
    for engine in native interpreter; do
        for input in "$work/matrix.vva" "$work/matrix-$mode.vvair"; do
            flags=()
            [[ $input == *.vvair ]] || flags=(--debug-assertions "$mode")
            run=$mode-$engine-${input##*.}
            while ((${#running[@]} >= workers)); do reap; done
            ((failed == 0)) || exit 1
            # exec keeps the recorded PID equal to the compiler process itself.
            ( exec "$compiler" run "$input" --library-dir library --no-store --engine "$engine" \
                --grant out "${flags[@]}" > "$work/$run.out" 2> "$work/$run.err" ) &
            running[$!]=$run
            runs+=("$mode:$run")
        done
    done
done
while ((${#running[@]})); do reap; ((failed == 0)) || exit 1; done
for entry in "${runs[@]}"; do
    IFS=: read -r mode run <<< "$entry"
    if ! cmp "$work/rust-$mode-0.out" "$work/$run.out"; then
        diff -u "$work/rust-$mode-0.out" "$work/$run.out" | head -n 35 || true
        failed=1
    fi
done
((failed == 0))
printf 'ok f32 Rust witness (%s exact output lines per configuration)\n' "$(wc -l < "$work/rust-off-0.out")"
