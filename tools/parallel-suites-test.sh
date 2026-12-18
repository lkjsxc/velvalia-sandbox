#!/usr/bin/env bash
# Worker accounting and cleanup of the suites that run work side by side
# (tools/f32-witness.sh, tools/spec-contracts-test.sh). Stub compilers, rustc and
# lane scripts record every worker they start, so this needs no real compiler.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
work=$(mktemp -d)
trap 'for pid in $(cat "$work"/*/pids/* 2>/dev/null); do kill "$pid" 2>/dev/null || true; done; rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'FAIL parallel-suites: %s\n' "$*" >&2; exit 1; }

# A stub worker records its PID, tracks the peak number of workers alive at
# once, and runs for $3 seconds before exiting with status $4.
cat > "$work/worker" <<'STUB'
#!/usr/bin/env bash
set -eu
dir=$1 name=$2 seconds=$3 status=$4
echo $$ > "$dir/pids/$name.$$"
until mkdir "$dir/lock" 2>/dev/null; do sleep 0.01; done
live=0
for file in "$dir"/pids/*; do kill -0 "$(< "$file")" 2>/dev/null && live=$((live + 1)); done
peak=$(cat "$dir/peak" 2>/dev/null || echo 0)
((live <= peak)) || echo "$live" > "$dir/peak"
rmdir "$dir/lock"
# A passing worker becomes the sleep itself, so a kill of the recorded PID ends it.
((status)) || exec sleep "$seconds"
sleep "$seconds"
exit "$status"
STUB
chmod +x "$work/worker"
# Every PID a scenario recorded must be gone once the suite has exited.
none_alive() {
    local file
    for file in "$1"/pids/*; do
        [[ -e $file ]] || continue
        ! kill -0 "$(< "$file")" 2>/dev/null || fail "$2: worker ${file##*/} outlived the suite"
    done
}

f32_project() {
    local dir=$work/$1
    mkdir -p "$dir/project/tools" "$dir/project/tests/fixtures/f32" "$dir/project/library" "$dir/pids"
    cp tools/f32-witness.sh "$dir/project/tools/"
    : > "$dir/project/tests/fixtures/f32/witness.vva"
    # rustc: $2 == fail fails setup in the debug-assertions=yes mode; the built program prints one line.
    cat > "$dir/rustc" <<STUB
#!/usr/bin/env bash
set -eu
[[ \$* != *debug-assertions=yes* || $2 == pass ]] || exit 42
while [[ \$1 != -o ]]; do shift; done
printf '#!/bin/sh\nprintf "match\\\\n"\n' > "\$2"
chmod +x "\$2"
STUB
    # Compiler: IR export succeeds; a run is a recorded worker printing the Rust line,
    # except a run whose arguments match the glob $3, which fails; runs last $4 seconds.
    cat > "$dir/compiler" <<STUB
#!/usr/bin/env bash
set -eu
if [[ \$1 == ir ]]; then while [[ \$1 != -o ]]; do shift; done; : > "\$2"; exit; fi
# Unquoted on the right of != so the glob matches; it may contain spaces.
failing='$3'
[[ \$* != \$failing ]] || exec "$work/worker" "$dir" fail 0.2 1
printf 'match\n'
exec "$work/worker" "$dir" run $4 0
STUB
    chmod +x "$dir/rustc" "$dir/compiler"
}

# 1. A second-mode rustc failure leaves no run behind: setup ends before any run.
f32_project rustc fail never 30
status=0
(cd "$work/rustc/project" && VELVALIA_WITNESS_JOBS=4 bash tools/f32-witness.sh "$work/rustc/compiler" "$work/rustc/rustc") \
    > "$work/rustc.log" 2>&1 || status=$?
((status != 0)) || fail 'second-mode rustc failure passed'
none_alive "$work/rustc" 'second-mode rustc failure'
[[ ! -e $work/rustc/peak ]] || fail 'a run started before Rust setup finished'

# 2. A failed run stops the other runs at once instead of waiting for them.
f32_project failing pass '*matrix.vva --library-dir*native*' 30
start=$SECONDS
status=0
(cd "$work/failing/project" && VELVALIA_WITNESS_JOBS=4 bash tools/f32-witness.sh "$work/failing/compiler" "$work/failing/rustc") \
    > "$work/failing.log" 2>&1 || status=$?
((status != 0)) || fail 'failed run passed'
((SECONDS - start < 20)) || fail 'failed run waited for its siblings'
grep -Fq 'f32 witness off-native-vva failed' "$work/failing.log" || fail 'failed run was not named'
# The designated run failed and at least one sibling was actually running beside it.
compgen -G "$work/failing/pids/fail.*" > /dev/null || fail 'the designated failing run never started'
compgen -G "$work/failing/pids/run.*" > /dev/null || fail 'no sibling run started beside the failing run'
none_alive "$work/failing" 'failed run'

# 2b. Runs that finished and were already reported before reap ran: wait -n -p then
# leaves pid unset, and reap must still recover every status (the real reap function).
sed -n '/^reap() {$/,/^}$/p' tools/f32-witness.sh > "$work/reap.sh"
[[ -s $work/reap.sh ]] || fail 'reap function not found in tools/f32-witness.sh'
reaped() {
    bash -c 'set -euo pipefail; declare -A running=(); failed=0; work=$1; source "$work/reap.sh"
        for status in 0 0 "$2" 0; do : > "$work/run-$status.err"; (exit "$status") & running[$!]=run-$status; done
        sleep 0.2; jobs > /dev/null
        while ((${#running[@]})); do reap; done
        echo "reaped failed=$failed"' reaped "$work" "$1" 2> /dev/null
}
[[ $(reaped 0) == 'reaped failed=0' ]] || fail 'reported successful runs were not all reaped'
[[ $(reaped 3) == 'reaped failed=1' ]] || fail 'a reported failed run was not recovered'

# 3. A signal stops every run.
f32_project signal pass never 30
(cd "$work/signal/project" && VELVALIA_WITNESS_JOBS=4 exec bash tools/f32-witness.sh "$work/signal/compiler" "$work/signal/rustc") \
    > "$work/signal.log" 2>&1 &
suite=$!
for ((tries = 0; tries < 200; tries++)); do
    [[ $(cat "$work/signal/peak" 2>/dev/null || echo 0) -lt 4 ]] || break
    sleep 0.05
done
kill -TERM "$suite"
status=0
wait "$suite" || status=$?
((status == 143)) || fail "signalled witness exited $status"
none_alive "$work/signal" 'signalled witness'

# 4. The eight runs respect the declared budget and all pass when they match.
for budget in 1 2 4; do
    f32_project budget-$budget pass never 0.3
    (cd "$work/budget-$budget/project" && VELVALIA_WITNESS_JOBS=$budget bash tools/f32-witness.sh \
        "$work/budget-$budget/compiler" "$work/budget-$budget/rustc") > "$work/budget-$budget.log" 2>&1 ||
        { cat "$work/budget-$budget.log" >&2; fail "budget $budget run failed"; }
    [[ $(ls "$work/budget-$budget/pids" | wc -l) == 8 ]] || fail "budget $budget did not run eight programs"
    [[ $(< "$work/budget-$budget/peak") == "$budget" ]] ||
        fail "budget $budget ran $(< "$work/budget-$budget/peak") programs at once"
done
f32_project refused pass never 0
status=0
(cd "$work/refused/project" && VELVALIA_WITNESS_JOBS=5 bash tools/f32-witness.sh "$work/refused/compiler" "$work/refused/rustc") \
    > "$work/refused.log" 2>&1 || status=$?
[[ $status == 2 && ! -e $work/refused/peak ]] || fail 'an out-of-range budget was accepted'

# 5. Specification contracts: one lane beside the fixture loops, two workers in
# all, and an early fixture failure stops that lane and starts no other lane.
spec=$work/spec
mkdir -p "$spec/project/tools" "$spec/project/tests/fixtures" "$spec/project/library" "$spec/pids"
cp tools/spec-contracts-test.sh "$spec/project/tools/"
for lane in proved-requires-test spec-contracts-units-test proved-bound-test signed-result-range-test harness-closure; do
    printf '#!/usr/bin/env bash\nexec "%s" "%s" %s 30 0\n' "$work/worker" "$spec" "$lane" > "$spec/project/tools/$lane.sh"
done
# The fixture compiler is the suite's own worker: it waits for the lane, then fails.
cat > "$spec/compiler" <<STUB
#!/usr/bin/env bash
for ((tries = 0; tries < 200; tries++)); do
    ls "$spec/pids" | grep -q '^proved-requires-test' && break
    sleep 0.05
done
exec "$work/worker" "$spec" fixture 0.5 1
STUB
chmod +x "$spec/compiler"
status=0
(cd "$spec/project" && bash tools/spec-contracts-test.sh "$spec/compiler") > "$work/spec.log" 2>&1 || status=$?
((status == 1)) || fail "failing fixture exited $status"
grep -Fq 'spec-contracts: values/native/on/0' "$work/spec.log" || fail 'fixture failure was not named'
[[ $(ls "$spec/pids") == $'fixture.'*$'\n''proved-requires-test.'* ]] ||
    fail "unexpected spec workers: $(ls "$spec/pids" | tr '\n' ' ')"
[[ $(< "$spec/peak") == 2 ]] || fail "spec ran $(< "$spec/peak") workers at once"
none_alive "$spec" 'failing specification fixture'

printf 'ok parallel suites: f32 setup failure, failed run and signal leave no worker; budgets 1/2/4 hold, 5 refused; spec-contracts uses two workers and stops its lane\n'
