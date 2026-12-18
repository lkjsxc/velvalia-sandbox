#!/usr/bin/env bash
# Shared row relation, both predecessor matrices and the third source.
# No optimization permission is exported; the detached stack stays pristine.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
out=$root/target/ir-step
export LEAN=${LEAN:-lean}
export VELVALIA_GATE_JOBS=4
test "$(git -C target/stack rev-parse HEAD)" = be4fe391788a97a34fdd28a30cd2a9dd65ee89e2
test -z "$(git -C target/stack status --short)"
case "$("$LEAN" --version)" in "Lean (version 4.19.0,"*) ;; *) exit 1;; esac
mkdir -p "$out"
rm -f "$out/verified"
printf 'phase\tseconds\tpeak_rss_kib\n' > "$out/replay.tsv"
measure() {
    local phase=$1; shift
    /usr/bin/time -a -o "$out/replay.tsv" -f "$phase\t%e\t%M" "$@" 2>&1 | tee "$out/$phase.log"
}
measure point-prepare bash formal/point-binding/prepare.sh "$out/point-replay"
measure point-engines bash formal/ir-step/point-engines.sh "$out/point-replay"
measure vector bash formal/vector-binding/replay.sh
measure row-audit bash formal/ir-step/audit.sh
# Separate historical numeric observation replay; the shared row decoder
# deliberately does not admit these library bodies.
if [[ ${VELVALIA_STEP_REPLAY_REAL:-1} == 1 ]]; then
    measure point-real bash formal/point-binding/replay-real.sh "$out/point-replay"
fi
test -z "$(git -C target/stack status --short)"
test -f "$out/point-replay/verified"
test -f "$out/vector-replay/verified"
printf 'verified\n' > "$out/verified"
cat "$out/replay.tsv"
