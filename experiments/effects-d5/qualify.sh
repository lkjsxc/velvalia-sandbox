#!/bin/bash
# Complete scoped qualification for the committed D5 experiment.
set -euo pipefail
cd "$(dirname "$0")/../.."
export VELVALIA_GATE_JOBS=4
output=${1:-target/effects-d5/qualified}
# Keep target/velvalia idle while bootstrap replaces its seed-bridge ELF.
sh tools/bootstrap.sh
bash tools/effects-d5-test.sh target/velvalia "$output"
for fixture in \
    tests/conformance/output/drop_order.vva \
    tests/conformance/output/drop_if_order.vva \
    tests/conformance/output/option_or_eager_drop.vva \
    tests/conformance/pass/closure_environments.vva \
    tests/conformance/pass/closure_capture_drop_order_expanded.vva \
    tests/conformance/pass/borrowed_closure.vva \
    tests/conformance/pass/generic_view_arguments.vva \
    tests/reference/holder_scope.vva \
    tests/reference/holder_liveness.vva; do
    target/velvalia test "$fixture" --jobs 3
done
sh tools/check-independence.sh
printf 'ok effects-d5 complete scoped qualification\n'
