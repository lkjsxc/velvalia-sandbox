#!/usr/bin/env bash
# Run inside a fresh detached checkout of the measured parent for each side.
set -euo pipefail
side=${1:?before or after}
change=$(git rev-parse --verify "${2:?gate change commit}^{commit}")
proof=$(realpath "$(dirname "$0")")
out=$(realpath "${3:?external results directory}")/$side
test "$(git rev-parse HEAD)" = f24afcf5524335bc3f729a8fabab389da06777e9
test -z "$(git status --porcelain)"
test ! -e target
mkdir "$out"
case $side in
    before)
        # Keep the descriptor-limit fix, omit only the new flag's fixture.
        git diff "$change^" "$change" -- tools/store-test.sh | git apply
        sed -i '/^# One input, two independent choices of inlining\./,/^# Fixed private stdout\/stderr captures/{ /^# Fixed private stdout\/stderr captures/!d; }' tools/store-test.sh
        ;;
    after)
        git diff -U2 "$change^" "$change" -- README.md src/{driver,test_runner}.vva \
            tools/{store-test.sh,gate-plan.sh,gate-suites.sh,gate-shards.txt,gate-worker-profile.sh} | git apply
        ;;
    *) exit 2 ;;
esac
python3 "$proof/trace.py"
git rev-parse HEAD > "$out/head"
git diff HEAD > "$out/diff.patch"
sha256sum seed/velvalia.gz > "$out/seed"
grep '^Cpus_allowed_list' /proc/self/status > "$out/cpus"
export VELVALIA_GATE_JOBS=4 VELVALIA_GATE_WATCHDOG_SCALE=4
unset VELVALIA_BOOTSTRAP_HANDOFF VELVALIA_STORE VELVALIA_STORE_KEY
bash tools/check.sh --list-suites > "$out/plan"
/usr/bin/time -f 'elapsed=%e user=%U system=%S maxrss_kib=%M status=%x' -o "$out/time" \
    bash tools/check.sh > "$out/gate.log" 2>&1
sha256sum target/velvalia > "$out/compiler"
cp target/velvalia "$out/compiler.bin"
mkdir "$out/logs"
cp target/gate/*.log "$out/logs/"
python3 "$proof/collect.py" "$out"
