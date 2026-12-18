#!/usr/bin/env bash
# The canonical gate inventory. Each declaration is executed by the normal
# scheduler, or enumerated by the plan validator without executing its command.
# These three shared preflight steps protect every independently seeded runner.
gate_before_bootstrap() {
    shared_step driver-roots sh tools/check-roots.sh
    shared_step harness-closure sh tools/harness-closure.sh
    serial_step harness-closure-test sh tools/harness-closure-test.sh
    serial_step parallel-suites bash tools/parallel-suites-test.sh
    if [[ ${VELVALIA_BOOTSTRAP_HANDOFF+x} ]]; then
        shared_step bootstrap bash tools/bootstrap-handoff.sh verify "$VELVALIA_BOOTSTRAP_HANDOFF" "${VELVALIA_STORE_KEY:-}" "${VELVALIA_STORE:-}"
        unset VELVALIA_BOOTSTRAP_HANDOFF
    else
        shared_step bootstrap timeout --kill-after=10s "${check_timeout[600]}" sh tools/bootstrap.sh
    fi
}
gate_prepare() {
    serial_step independence sh tools/check-independence.sh
    serial_step tool-build timeout --kill-after=10s "${check_timeout[600]}" bash -c '
        set -e
        reuse=()
        if [[ -n "$VELVALIA_STORE_KEY" ]]; then reuse=(--store "$VELVALIA_STORE" --store-key "$VELVALIA_STORE_KEY"); fi
        target/velvalia build tools/toolchain-test.vva -o target/gate/toolchain-test "${reuse[@]}"
        target/velvalia build tools/world-test.vva -o target/gate/world-test "${reuse[@]}"
    '
    serial_step closed-build timeout --kill-after=10s "${check_timeout[600]}" bash tools/closed-semantics.sh "$check_binary" build
    serial_step generate generate
}
gate_parallel_suites() {
    # Start the macro suites before other workers queue. Each uses one worker and
    # has the existing watchdog. The native suite still runs the full aggregate.
    parallel_step 1 macro-origins-native macro_origin_step --native
    parallel_step 1 macro-origins-expression macro_origin_step --interpreter expression_origins
    parallel_step 1 macro-origins-statement macro_origin_step --interpreter statement_origins
    parallel_step 1 macro-origins-type-fragment-lexical macro_origin_type_fragment_lexical
    parallel_step 1 macro-pattern-edits timeout --kill-after=10s "${check_timeout[1800]}" bash tools/macro-pattern-edit-test.sh "$check_binary"
    parallel_step 1 macro-pattern-recovery timeout --kill-after=10s "${check_timeout[600]}" bash tools/macro-pattern-recovery-test.sh "$check_binary"
    parallel_step 2 macro-pattern-parity timeout --kill-after=10s "${check_timeout[600]}" env VELVALIA_MACRO_PATTERN_JOBS=2 bash tools/macro-pattern-parity.sh "$check_binary"
    parallel_step 1 closed-semantics timeout --kill-after=10s "${check_timeout[600]}" bash tools/closed-semantics.sh "$check_binary" run
    parallel_step 1 closed-proof-attacks timeout --kill-after=10s "${check_timeout[600]}" bash tools/gate-reuse-test.sh "$check_binary"
    parallel_step 1 toolchain toolchain
    parallel_step 1 world world_cases
    parallel_step 1 witness-shell timeout --kill-after=10s "${check_timeout[300]}" bash tools/witness-shell-test.sh "$check_binary"
    parallel_step 1 semantic-query timeout --kill-after=10s "${check_timeout[600]}" bash tools/semantic-query-test.sh "$check_binary"
    parallel_step 1 associated-query timeout --kill-after=10s "${check_timeout[600]}" bash tools/associated-query-test.sh "$check_binary"
    parallel_step 1 qualified-paths timeout --kill-after=10s "${check_timeout[600]}" bash tools/qualified-paths-test.sh "$check_binary"
    parallel_step 1 argument-impl-trait timeout --kill-after=10s "${check_timeout[600]}" bash tools/argument-impl-trait-test.sh "$check_binary"
    parallel_step 1 return-impl-trait timeout --kill-after=10s "${check_timeout[600]}" bash tools/return-impl-trait-test.sh "$check_binary"
    parallel_step 1 opaque-callable-return timeout --kill-after=10s "${check_timeout[600]}" bash tools/opaque-callable-return-test.sh "$check_binary"
    parallel_step 1 const-functions timeout --kill-after=10s "${check_timeout[600]}" bash tools/const-functions-test.sh "$check_binary"
    parallel_step 1 trait-constants timeout --kill-after=10s "${check_timeout[600]}" bash tools/trait-constants-test.sh "$check_binary"
    parallel_step 1 const-generics timeout --kill-after=10s "${check_timeout[600]}" bash tools/const-generics-test.sh "$check_binary"
    parallel_step 1 maybe-sized timeout --kill-after=10s "${check_timeout[600]}" bash tools/maybe-sized-test.sh "$check_binary"
    parallel_step 1 std-cow-bounds timeout --kill-after=10s "${check_timeout[300]}" bash tools/std-cow-bounds-test.sh "$check_binary"
    parallel_step 1 std-cow timeout --kill-after=10s "${check_timeout[300]}" bash tools/std-cow-test.sh "$check_binary"
    parallel_step 1 std-hashmap timeout --kill-after=10s "${check_timeout[600]}" bash tools/std-hashmap-test.sh "$check_binary"
    parallel_step "$check_suite_jobs" collection-ordering timeout --kill-after=10s "${check_timeout[600]}" bash tools/collection-ordering-test.sh "$check_binary"
    parallel_step 1 std-values timeout --kill-after=10s "${check_timeout[300]}" bash tools/std-values-test.sh "$check_binary"
    parallel_step 1 wide-scalars timeout --kill-after=10s "${check_timeout[600]}" bash tools/wide-scalars-test.sh "$check_binary"
    parallel_step 1 f32 timeout --kill-after=10s "${check_timeout[300]}" bash tools/f32-test.sh "$check_binary"
    parallel_step 1 ir-effects-roles timeout --kill-after=10s "${check_timeout[600]}" bash tools/ir-effects-referee-test.sh "$check_binary"
    parallel_step 1 ir-effects-loans timeout --kill-after=10s "${check_timeout[600]}" bash tools/ir-loan-model-test.sh "$check_binary"
    parallel_step 1 origin-rule timeout --kill-after=10s "${check_timeout[300]}" bash tools/origin-rule-test.sh "$check_binary"
    parallel_step 1 loan-index-scan timeout --kill-after=10s "${check_timeout[600]}" bash tools/loan-index-scan-test.sh
    parallel_step 1 derive-hash timeout --kill-after=10s "${check_timeout[300]}" bash tools/derive-hash-test.sh "$check_binary"
    parallel_step 1 self-item timeout --kill-after=10s "${check_timeout[300]}" bash tools/self-item-test.sh "$check_binary"
    parallel_step 1 derive-hash-origins timeout --kill-after=10s "${check_timeout[300]}" bash tools/derive-hash-origins-test.sh "$check_binary"
    parallel_step 1 outlives-where timeout --kill-after=10s "${check_timeout[600]}" bash tools/outlives-where-test.sh "$check_binary"
    parallel_step 1 debug-format timeout --kill-after=10s "${check_timeout[600]}" bash tools/debug-format-test.sh "$check_binary"
    parallel_step 1 format-args timeout --kill-after=10s "${check_timeout[600]}" bash tools/format-args-test.sh "$check_binary"
    parallel_step 1 borrowed-callable timeout --kill-after=10s "${check_timeout[600]}" bash tools/borrowed-callable-test.sh "$check_binary"
    parallel_step 1 authority-ceiling timeout --kill-after=10s "${check_timeout[600]}" bash tools/authority-ceiling-test.sh "$check_binary"
    parallel_step 1 transport-contracts timeout --kill-after=10s "${check_timeout[1200]}" bash tools/transport-test.sh "$check_binary"
    parallel_step 2 specification-contracts timeout --kill-after=10s "${check_timeout[1800]}" bash tools/spec-contracts-test.sh "$check_binary"
    parallel_step 1 proved-bounds timeout --kill-after=10s "${check_timeout[900]}" bash tools/proved-bounds-test.sh "$check_binary"
    parallel_step 1 proved-bounds-reuse timeout --kill-after=10s "${check_timeout[600]}" bash tools/proved-bounds-reuse-test.sh "$check_binary"
    parallel_step 1 trait-authority timeout --kill-after=10s "${check_timeout[900]}" bash tools/trait-authority-test.sh "$check_binary"
    parallel_step 1 declarative-macros timeout --kill-after=10s "${check_timeout[600]}" bash tools/declarative-macro-test.sh "$check_binary"
    # Retain every native route; the optional witness runs the interpreter and Rust
    # matrices. The four macro-import configurations use a two-worker test pool.
    parallel_step 2 macro-providers timeout --kill-after=10s "${check_timeout[1200]}" env VELVALIA_MACRO_IMPORT_JOBS=2 bash tools/macro-provider-test.sh "$check_binary" --native
    parallel_step 1 macro-provider-dependencies timeout --kill-after=10s "${check_timeout[900]}" bash tools/macro-provider-dependency-test.sh "$check_binary"
    parallel_step 1 provider-paths timeout --kill-after=10s "${check_timeout[900]}" bash tools/provider-path-test.sh "$check_binary"
    parallel_step 1 macro-provider-generated timeout --kill-after=10s "${check_timeout[900]}" bash tools/macro-provider-generated-test.sh "$check_binary"
    parallel_step 1 macro-provider-generated-origins timeout --kill-after=10s "${check_timeout[600]}" bash tools/macro-provider-generated-origin-test.sh "$check_binary"
    parallel_step 1 module-path timeout --kill-after=10s "${check_timeout[600]}" bash tools/module-path-test.sh "$check_binary"
    parallel_step 1 file-line timeout --kill-after=10s "${check_timeout[600]}" bash tools/file-test.sh "$check_binary"
    parallel_step 1 unit-file timeout --kill-after=10s "${check_timeout[600]}" bash tools/unit-file-test.sh "$check_binary"
    parallel_step 1 debug-configuration timeout --kill-after=10s "${check_timeout[900]}" bash tools/debug-configuration-test.sh "$check_binary"
    parallel_step 1 attributes-cfg timeout --kill-after=10s "${check_timeout[1500]}" bash tools/attributes-cfg-test.sh "$check_binary"
    parallel_step 1 block-items timeout --kill-after=10s "${check_timeout[270]}" bash tools/block-items-test.sh "$check_binary"
    parallel_step 1 no-std timeout --kill-after=10s "${check_timeout[300]}" bash tools/no-std-test.sh "$check_binary"
    parallel_step 1 configuration-origins-native timeout --kill-after=10s "${check_timeout[600]}" bash tools/configuration-origin-test.sh "$check_binary" --native
    parallel_step 1 configuration-origins-interpreter timeout --kill-after=10s "${check_timeout[600]}" bash tools/configuration-origin-test.sh "$check_binary" --interpreter
    parallel_step 1 macro-statements timeout --kill-after=10s "${check_timeout[600]}" bash tools/macro-statement-test.sh "$check_binary"
    parallel_step 1 type-outlives timeout --kill-after=10s "${check_timeout[600]}" bash tools/type-outlives-test.sh "$check_binary"
    parallel_step 1 core-facade timeout --kill-after=10s "${check_timeout[600]}" bash tools/core-facade-test.sh "$check_binary"
    parallel_step 1 query-signature timeout --kill-after=10s "${check_timeout[600]}" bash tools/query-signature-test.sh "$check_binary"
    parallel_step 1 generated-source timeout --kill-after=10s "${check_timeout[600]}" bash tools/generated-source-test.sh "$check_binary"
    parallel_step 1 partial-check timeout --kill-after=10s "${check_timeout[1500]}" bash tools/partial-check-test.sh "$check_binary"
    parallel_step 1 fragment-integrity timeout --kill-after=10s "${check_timeout[600]}" bash tools/fragment-integrity-test.sh "$check_binary"
    parallel_step 1 match-footprint timeout --kill-after=10s "${check_timeout[600]}" bash tools/match-footprint-test.sh "$check_binary"
    parallel_step 1 literal-statics timeout --kill-after=10s "${check_timeout[600]}" bash tools/literal-statics-test.sh "$check_binary"
    parallel_step 1 unsafe-footprint timeout --kill-after=10s "${check_timeout[600]}" bash tools/unsafe-footprint-test.sh "$check_binary"
    parallel_step 1 trait-default timeout --kill-after=10s "${check_timeout[300]}" bash tools/trait-default-test.sh "$check_binary"
    parallel_step 1 trait-contract timeout --kill-after=10s "${check_timeout[600]}" bash tools/trait-contract-test.sh "$check_binary"
    parallel_step 1 partial-nominal timeout --kill-after=10s "${check_timeout[300]}" bash tools/partial-nominal-test.sh "$check_binary"
    parallel_step 1 nominal-derive timeout --kill-after=10s "${check_timeout[900]}" bash tools/nominal-derive-test.sh "$check_binary"
    parallel_step 1 container-closure timeout --kill-after=10s "${check_timeout[900]}" bash tools/container-closure-test.sh "$check_binary"
    parallel_step 1 query-store timeout --kill-after=10s "${check_timeout[600]}" bash tools/query-store-test.sh "$check_binary"
    parallel_step 1 semantic-index-page timeout --kill-after=10s "${check_timeout[600]}" bash tools/semantic-index-page-test.sh "$check_binary"
    parallel_step 1 query-publication timeout --kill-after=10s "${check_timeout[600]}" bash tools/query-publication-test.sh "$check_binary"
    parallel_step 1 directory-publication timeout --kill-after=10s "${check_timeout[600]}" bash tools/directory-rename-new-test.sh "$check_binary"
    parallel_step 1 directory-identity timeout --kill-after=10s "${check_timeout[600]}" bash tools/directory-identity-test.sh "$check_binary"
    parallel_step 1 structure-projection timeout --kill-after=10s "${check_timeout[600]}" bash tools/structure-projection-test.sh "$check_binary"
    parallel_step 1 structure-module timeout --kill-after=10s "${check_timeout[600]}" bash tools/structure-module-test.sh "$check_binary"
    parallel_step 1 structure-alternate-race timeout --kill-after=10s "${check_timeout[600]}" bash tools/structure-alternate-race-test.sh "$check_binary"
    parallel_step 1 structure-create timeout --kill-after=10s "${check_timeout[600]}" bash tools/structure-create-test.sh "$check_binary"
    parallel_step 1 structure-create-kills timeout --kill-after=10s "${check_timeout[600]}" bash tools/structure-create-kill-test.sh "$check_binary"
    parallel_step 1 structure-edit timeout --kill-after=10s "${check_timeout[600]}" bash tools/structure-test.sh "$check_binary"
    parallel_step 1 structure-require timeout --kill-after=10s "${check_timeout[600]}" bash tools/structure-require-test.sh "$check_binary"
    parallel_step 1 structure-help timeout --kill-after=10s "${check_timeout[600]}" bash tools/structure-help-test.sh "$check_binary"
    parallel_step 1 structure-call timeout --kill-after=10s "${check_timeout[600]}" bash tools/structure-call-test.sh "$check_binary"
    parallel_step 1 catalog-namespace timeout --kill-after=10s "${check_timeout[600]}" bash tools/catalog-namespace-test.sh "$check_binary"
    parallel_step 1 catalog-roots timeout --kill-after=10s "${check_timeout[600]}" bash tools/catalog-roots-test.sh "$check_binary"
    parallel_step 1 census-identity timeout --kill-after=10s "${check_timeout[300]}" bash tools/census-identity-test.sh "$check_binary"
    parallel_step 1 structure-embedded timeout --kill-after=10s "${check_timeout[600]}" bash tools/structure-embedded-test.sh "$check_binary"
    parallel_step 1 structure-refactor timeout --kill-after=10s "${check_timeout[600]}" bash tools/structure-refactor-test.sh "$check_binary"
    parallel_step 1 checked-meaning timeout --kill-after=10s "${check_timeout[600]}" bash tools/meaning-test.sh "$check_binary"
    parallel_step 1 associated-bindings timeout --kill-after=10s "${check_timeout[600]}" bash tools/associated-bindings-test.sh "$check_binary"
    parallel_step 1 positional-traits timeout --kill-after=10s "${check_timeout[600]}" bash tools/positional-traits-test.sh "$check_binary"
    parallel_step 1 type-families timeout --kill-after=10s "${check_timeout[600]}" bash tools/type-families-test.sh "$check_binary"
    parallel_step 1 trait-method-arguments timeout --kill-after=10s "${check_timeout[600]}" bash tools/trait-method-arguments-test.sh "$check_binary"
    parallel_step 1 trait-equality-inference timeout --kill-after=10s "${check_timeout[600]}" bash tools/trait-equality-inference-test.sh "$check_binary"
    parallel_step 1 type-defaults timeout --kill-after=10s "${check_timeout[600]}" bash tools/type-defaults-test.sh "$check_binary"
    parallel_step 1 type-defaults-origins timeout --kill-after=10s "${check_timeout[600]}" bash tools/type-defaults-origins-test.sh "$check_binary"
    parallel_step 1 numeric-traits timeout --kill-after=10s "${check_timeout[600]}" bash tools/numeric-traits-test.sh "$check_binary"
    parallel_step 1 operator-traits timeout --kill-after=10s "${check_timeout[600]}" bash tools/operator-traits-test.sh "$check_binary"
    parallel_step 1 type-identity timeout --kill-after=10s "${check_timeout[600]}" bash tools/type-identity-test.sh "$check_binary"
    parallel_step 1 history-replay timeout --kill-after=10s "${check_timeout[600]}" bash tools/replay-test.sh "$check_binary"
    parallel_step 1 profiler timeout --kill-after=10s "${check_timeout[600]}" sh tools/profile-test.sh "$check_binary"
    parallel_step 1 optimizer timeout --kill-after=10s "${check_timeout[600]}" bash tools/optimizer-test.sh "$check_binary"
    parallel_step 1 checked-units timeout --kill-after=10s "${check_timeout[600]}" env VELVALIA_BINARY="$check_binary" sh tools/check-units.sh
    parallel_step 1 unit-native timeout --kill-after=10s "${check_timeout[600]}" env VELVALIA_COMPILER="$check_binary" bash tools/unit-native.sh
    parallel_step 1 source-units timeout --kill-after=10s "${check_timeout[600]}" env VELVALIA_BINARY="$check_binary" bash tools/unit-source-test.sh
    # Hosted runners need more time for the authenticated scratch controls in the interpreter smoke.
    parallel_step 1 unit-manifest timeout --kill-after=10s "${check_timeout[1800]}" env VELVALIA_BINARY="$check_binary" bash tools/unit-plan-test.sh
    parallel_step 1 cache-budget timeout --kill-after=10s "${check_timeout[600]}" bash tools/budget-test.sh "$check_binary"
    parallel_step 1 unit-boundaries timeout --kill-after=10s "${check_timeout[600]}" env VELVALIA_BINARY="$check_binary" bash tools/unit-boundaries-test.sh
    parallel_step 1 resources timeout --kill-after=10s "${check_timeout[600]}" bash tools/resource-test.sh "$check_binary"
    parallel_step 1 diagnostic-cases diagnostic_cases
    parallel_step 1 cache-io timeout --kill-after=10s "${check_timeout[600]}" bash tools/cache-io-test.sh "$check_binary"
    parallel_step 1 cache-read timeout --kill-after=10s "${check_timeout[600]}" bash tools/cache-read-test.sh "$check_binary"
    parallel_step 2 store timeout --kill-after=10s "${check_timeout[600]}" bash tools/store-test.sh "$check_binary"
    parallel_step 2 warm-identity timeout --kill-after=10s "${check_timeout[600]}" bash tools/warm-identity-test.sh "$check_binary"
    parallel_step 2 program-directory timeout --kill-after=10s "${check_timeout[600]}" bash tools/program-directory-test.sh "$check_binary"
    parallel_step 2 http timeout --kill-after=10s "${check_timeout[600]}" sh tools/http-test.sh --compiler "$check_binary" --seconds 0 --out target/gate/http-profiles
    parallel_step 2 journal timeout --kill-after=10s "${check_timeout[600]}" sh tools/http-journal-cases.sh --compiler "$check_binary"
    parallel_step 1 history timeout --kill-after=10s "${check_timeout[600]}" sh tools/history-test.sh --compiler "$check_binary"
    parallel_step 1 history-revision timeout --kill-after=10s "${check_timeout[900]}" sh tools/history-revision-test.sh --compiler "$check_binary"
    # Both engines run four checked replays per successful sibling join.
    parallel_step 1 history-request timeout --kill-after=10s "${check_timeout[2700]}" sh tools/history-request-test.sh --compiler "$check_binary"
    parallel_step 2 stop timeout --kill-after=10s "${check_timeout[600]}" sh tools/http-stop.sh --compiler "$check_binary"
    parallel_step 2 stop-interpreter timeout --kill-after=10s "${check_timeout[600]}" sh tools/http-stop.sh --compiler "$check_binary" --engine interpreter
    parallel_step 2 site timeout --kill-after=10s "${check_timeout[600]}" sh tools/http-site-test.sh --compiler "$check_binary" --offline
    parallel_step 2 desk timeout --kill-after=10s "${check_timeout[600]}" bash tools/http-desk-test.sh --compiler "$check_binary"
    parallel_step 2 desk-events timeout --kill-after=10s "${check_timeout[600]}" bash tools/http-desk-events.sh --compiler "$check_binary"
    parallel_step 1 temporary-files timeout --kill-after=10s "${check_timeout[600]}" bash tools/temporary-files-test.sh "$check_binary"
    parallel_step 1 tcp-port timeout --kill-after=10s "${check_timeout[600]}" bash tools/tcp-port-test.sh "$check_binary"
    parallel_step 1 connect-deadline timeout --kill-after=10s "${check_timeout[600]}" bash tools/connect-deadline-test.sh "$check_binary"
    parallel_step 1 child-image timeout --kill-after=10s "${check_timeout[600]}" bash tools/child-image-test.sh "$check_binary"
    parallel_step 1 foreign-child timeout --kill-after=10s "${check_timeout[600]}" bash tools/foreign-child-test.sh --compiler "$check_binary"
    parallel_step 2 foreign-session timeout --kill-after=10s "${check_timeout[600]}" bash tools/programs-foreign-session-test.sh --compiler "$check_binary"
    parallel_step 4 process-workers timeout --kill-after=10s "${check_timeout[600]}" bash tools/programs-process-test.sh --compiler "$check_binary"
    parallel_step 1 unix-stream timeout --kill-after=10s "${check_timeout[600]}" bash tools/unix-stream-test.sh --compiler "$check_binary"
    parallel_step 1 object-graphs timeout --kill-after=10s "${check_timeout[600]}" bash tools/programs-graph-test.sh --compiler "$check_binary"
    parallel_step 1 document-units timeout --kill-after=10s "${check_timeout[600]}" bash tools/document-units-test.sh "$check_binary"
    parallel_step 1 schedule-units timeout --kill-after=10s "${check_timeout[600]}" bash tools/schedule-units-test.sh "$check_binary"
    parallel_step 1 llama timeout --kill-after=10s "${check_timeout[600]}" bash tools/llama-test.sh "$check_binary"
    parallel_step 1 gguf timeout --kill-after=10s "${check_timeout[900]}" bash tools/gguf-test.sh "$check_binary"
    parallel_step 1 unit-certificate timeout --kill-after=10s "${check_timeout[600]}" bash tools/unit-certificate-test.sh "$check_binary"
    parallel_step 1 certificate-refactor timeout --kill-after=10s "${check_timeout[600]}" bash tools/certificate-refactor-test.sh "$check_binary"
    parallel_step 1 real-programs timeout --kill-after=10s "${check_timeout[600]}" bash tools/real-programs-test.sh "$check_binary"
    parallel_step 1 package-source timeout --kill-after=10s "${check_timeout[600]}" bash tools/programs-package-test.sh "$check_binary"
    parallel_step 1 concrete-unit-policy timeout --kill-after=10s "${check_timeout[600]}" bash tools/programs-unit-policy-test.sh "$check_binary"
    parallel_step 2 runtime-admission timeout --kill-after=10s "${check_timeout[600]}" bash tools/programs-admission-test.sh "$check_binary"
    parallel_step 4 pool-publication timeout --kill-after=10s "${check_timeout[600]}" bash tools/programs-publication-test.sh --compiler "$check_binary"
    # Each request feeds the default and inline-64 routes from one source snapshot.
    parallel_step "$check_suite_jobs" conformance bash tools/gate-worker-profile.sh timeout --kill-after=10s "${check_timeout[1800]}" "$check_binary" test tests/conformance --stats --jobs "$check_suite_jobs" --also-default --inline-limit 64 "${check_reuse[@]}"
    parallel_step 1 lending-callables timeout --kill-after=10s "${check_timeout[600]}" bash tools/lending-callables-test.sh "$check_binary"
    parallel_step "$check_suite_jobs" generated bash tools/gate-worker-profile.sh timeout --kill-after=10s "${check_timeout[600]}" "$check_binary" test target/gate/generated --stats --jobs "$check_suite_jobs" --also-default --inline-limit 64 "${check_reuse[@]}"
    parallel_step "$check_suite_jobs" semantic-structure timeout --kill-after=10s "${check_timeout[600]}" bash tools/closed-semantics.sh "$check_binary" structure
    parallel_step 1 semantic-host semantics
    parallel_step "$check_suite_jobs" semantic-cases bash tools/gate-worker-profile.sh timeout --kill-after=10s "${check_timeout[600]}" "$check_binary" test tests/semantics --stats --jobs "$check_suite_jobs" "${check_reuse[@]}"
    parallel_step 1 references bash tools/gate-worker-profile.sh timeout --kill-after=10s "${check_timeout[600]}" "$check_binary" test tests/reference --stats "${check_reuse[@]}"
}
gate_after_parallel() {
    serial_step ir-mutation timeout --kill-after=10s "${check_timeout[600]}" "$check_binary" mutate 1701 128 --jobs "$check_jobs" "${check_reuse[@]}"
}
