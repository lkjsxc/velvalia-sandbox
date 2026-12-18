#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

# TSV on stderr. Start a fresh line even after an unterminated diagnostic.
# Isolate SIGPIPE too. Losing the log must not change a command's exit.
witness_mark() {
    local IFS=$'\t'
    (printf '\nwitness-time\t%s\n' "$*" >&2) || :
}

# Start records Unix ns even if the deadline cuts off the finish.
# End records elapsed ns and the child status. A failed clock costs only the span.
witness_step() {
    local label=$1 start end elapsed=unknown status=0 ns='^[0-9]{1,19}$'
    shift
    if ! start=$(date +%s%N) || [[ ! $start =~ $ns ]]; then
        start=unknown
    fi
    witness_mark start "$label" "$start"
    "$@" || status=$?
    if end=$(date +%s%N) && [[ $start != unknown && $end =~ $ns ]]; then
        elapsed=$((10#$end - 10#$start))
    fi
    witness_mark end "$label" "$elapsed" "$status"
    return "$status"
}

witness_step check-roots sh tools/check-roots.sh --witness
witness_step harness-closure sh tools/harness-closure.sh
witness_step harness-closure-test sh tools/harness-closure-test.sh
witness_step staging-test bash witness/staging-test.sh
if [[ ! -x target/velvalia ]]; then
    witness_mark fallback run
    witness_step bootstrap-fallback sh tools/bootstrap.sh
else
    witness_mark fallback skip
fi
export CARGO_TARGET_DIR="$PWD/target/witness"
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-1}"
if [[ ! "$CARGO_BUILD_JOBS" =~ ^[1-4]$ ]]; then
    echo 'CARGO_BUILD_JOBS must be between one and four' >&2
    exit 1
fi
# Worker budget for witness suites that run independent programs side by side
# (tools/f32-witness.sh). The witness job owns its runner, so CI sets the core count.
export VELVALIA_WITNESS_JOBS="${VELVALIA_WITNESS_JOBS:-1}"
if [[ ! "$VELVALIA_WITNESS_JOBS" =~ ^[1-4]$ ]]; then
    echo 'VELVALIA_WITNESS_JOBS must be between one and four' >&2
    exit 1
fi
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS="${CARGO_PROFILE_RELEASE_CODEGEN_UNITS:-1}"
witness_step cargo-build cargo build --manifest-path witness/Cargo.toml --release --quiet
mkdir -p target/witness
# Match the compiler producer policy in tools/bootstrap.sh.
witness_step producer-build "$CARGO_TARGET_DIR/release/velvalia" build src/main.vva --library-dir library --runtime-source library/runtime.vva --inline-limit 64 -o target/witness/compiler-output
witness_step producer-compare cmp target/velvalia target/witness/compiler-output
rm target/witness/compiler-output
if command -v rustup >/dev/null 2>&1; then
    witness_rustc=$(witness_step rustc-resolve rustup which rustc)
else
    witness_rustc=$(witness_step rustc-resolve command -v rustc)
fi
witness_step packages bash witness/packages.sh target/velvalia "$witness_rustc"
witness_step conformance target/velvalia test tests/conformance --witness "$witness_rustc"
RUSTC="$witness_rustc" witness_step core-facade-test bash tools/core-facade-test.sh target/velvalia --witness
witness_step directory-rename-new-test bash tools/directory-rename-new-test.sh target/velvalia --witness "$witness_rustc"
witness_step directory-identity-test bash tools/directory-identity-test.sh target/velvalia --witness "$witness_rustc"
witness_step connect-deadline-test bash tools/connect-deadline-test.sh target/velvalia --witness "$witness_rustc"
witness_step tcp-port-test bash tools/tcp-port-test.sh target/velvalia --witness "$witness_rustc"
witness_step declarative-macro-test bash tools/declarative-macro-test.sh target/velvalia --witness "$witness_rustc"
# Full provider and import interpreter replays (including 50 + 23 internal origins)
# and Rust matrices supplement the native-only gate.
witness_step macro-provider-test bash tools/macro-provider-test.sh target/velvalia "$witness_rustc"
witness_step macro-provider-dependency-test bash tools/macro-provider-dependency-test.sh target/velvalia "$witness_rustc"
# Complete ordinary-provider source/IR interpreter and Rust matrix stays outside the native gate.
witness_step provider-path-test bash tools/provider-path-test.sh target/velvalia "$witness_rustc"
witness_step macro-provider-generated-test bash tools/macro-provider-generated-test.sh target/velvalia "$witness_rustc"
witness_step macro-provider-generated-origin-test bash tools/macro-provider-generated-origin-test.sh target/velvalia
witness_step macro-pattern-parity bash tools/macro-pattern-parity.sh --rust-only "$witness_rustc"
witness_step qualified-recovery-test bash tools/qualified-recovery-test.sh target/velvalia "$witness_rustc"
# Passing rustc requires the complete 120-control internal interpreter replay,
# as well as native controls and the opt0/opt3, debug off/on Rust matrix.
witness_step fragment-integrity-test bash tools/fragment-integrity-test.sh target/velvalia "$witness_rustc"
witness_step match-footprint-test bash tools/match-footprint-test.sh target/velvalia "$witness_rustc"
witness_step literal-statics-test bash tools/literal-statics-test.sh target/velvalia "$witness_rustc"
witness_step unsafe-footprint-test bash tools/unsafe-footprint-test.sh target/velvalia "$witness_rustc"
witness_step trait-default-test bash tools/trait-default-test.sh target/velvalia "$witness_rustc"
witness_step trait-contract-test bash tools/trait-contract-test.sh target/velvalia "$witness_rustc"
witness_step trait-regions-test bash tools/trait-regions-test.sh target/velvalia "$witness_rustc"
witness_step partial-nominal-test bash tools/partial-nominal-test.sh target/velvalia "$witness_rustc"
witness_step nominal-derive-test bash tools/nominal-derive-test.sh target/velvalia "$witness_rustc"
witness_step container-closure-test bash tools/container-closure-test.sh target/velvalia "$witness_rustc"
# Ordinary Cow/collection Rust opt0/opt3 values and refusals in both configurations.
witness_step std-cow-test bash tools/std-cow-test.sh target/velvalia "$witness_rustc"
# HashMap source/IR values and exact refusals, with Rust opt0/opt3 in both modes.
witness_step std-hashmap-test bash tools/std-hashmap-test.sh target/velvalia "$witness_rustc"
# Inert time/address/error values, with independent Rust opt0/opt3 comparisons.
witness_step std-values-test bash tools/std-values-test.sh target/velvalia "$witness_rustc"
witness_step wide-scalars-test bash tools/wide-scalars-test.sh target/velvalia "$witness_rustc"
witness_step wide-scalars-witness bash tools/wide-scalars-witness.sh target/velvalia "$witness_rustc"
witness_step f32-witness bash tools/f32-witness.sh target/velvalia "$witness_rustc"
witness_step derive-hash-test bash tools/derive-hash-test.sh target/velvalia "$witness_rustc"
witness_step self-item-test bash tools/self-item-test.sh target/velvalia "$witness_rustc"
witness_step derive-hash-origins-test bash tools/derive-hash-origins-test.sh target/velvalia --interpreter
witness_step module-path-test bash tools/module-path-test.sh target/velvalia "$witness_rustc"
witness_step temporary-files-test bash tools/temporary-files-test.sh target/velvalia --witness "$witness_rustc"
witness_step type-defaults-origins-test bash tools/type-defaults-origins-test.sh target/velvalia --witness "$witness_rustc"
witness_step real-programs-rust bash tools/real-programs-rust.sh "$witness_rustc"
witness_step no-std-test bash tools/no-std-test.sh target/velvalia "$witness_rustc"
printf 'ok optional Rust witness and compiler byte identity\n'
