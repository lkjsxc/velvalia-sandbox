#!/usr/bin/env bash
# Run the handoff launcher with short synthetic suites and no compiler.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
mkdir "$scratch/tools" "$scratch/bin"
for script in tools/*.sh; do : > "$scratch/$script"; done
cp tools/handoff-check.sh "$scratch/tools/"
cd "$scratch"
cat > producer <<'EOF'
#!/usr/bin/env bash
if [[ $1 == build ]]; then cp "$0" "${!#}"; fi
EOF
cat > tools/trait-authority-test.sh <<'EOF'
case $scenario in
    failure) exit 42 ;;
    timeout) exec sleep 5 ;;
esac
EOF

# Record both watchdogs in each suite's log. Shorten only the sleeping
# command's deadline and let the system timeout deliver its real status.
real_timeout=$(command -v timeout)
export real_timeout
cat > bin/timeout <<'EOF'
#!/usr/bin/env bash
set -eu
echo "$1 $2" >&2
if [[ $scenario == timeout && $4 == tools/trait-authority-test.sh ]]; then
    set -- "$1" 0.1s "${@:3}"
fi
exec "$real_timeout" "$@"
EOF
chmod +x producer bin/timeout
export PATH="$PWD/bin:$PATH" VELVALIA_GATE_JOBS=2
unset VELVALIA_GATE_WATCHDOG_SCALE
run_rows() {
    local expected=$2 status=0
    export scenario=$1
    rm -rf -- "$scratch/target"
    bash tools/handoff-check.sh ./producer > output 2>&1 || status=$?
    if ((status != expected)); then cat output >&2; exit 1; fi
}
budgets() {
    local label=$1
    shift
    diff -u <(printf -- '--kill-after=10s %ss\n' "$@") target/handoff-check.*/"$label.log"
}
row_failure() {
    grep -Eq "^FAIL handoff trait-authority .*status=$1;" output
    awk -v status="$1" '$1 == "trait-authority" && $3 == status && $4 == 1 { found=1 }
        END { exit !found }' target/handoff-check.*/timings.tsv
}
run_rows default 0
budgets attributes-cfg 1200
budgets specification-contracts 3600
budgets trait-authority 1200 600
VELVALIA_GATE_WATCHDOG_SCALE= run_rows empty 0
budgets trait-authority 1200 600
export VELVALIA_GATE_WATCHDOG_SCALE=4
run_rows scaled 0
budgets trait-authority 4800 2400
budgets attributes-cfg 4800
budgets specification-contracts 14400
for label in block-items generated-macro-definitions dyn-traits; do budgets "$label" 4800 1080; done
for label in trait-contract partial-nominal; do budgets "$label" 4800 1200; done
for label in cells nominal-derive authority-ceiling; do budgets "$label" 4800 2400; done
budgets container-closure 4800 3600
VELVALIA_GATE_WATCHDOG_SCALE=99 run_rows failure 1
budgets specification-contracts 356400
row_failure 42
run_rows timeout 1
row_failure 124
for scale in 0 01 -1 100 2x; do
    VELVALIA_GATE_WATCHDOG_SCALE=$scale run_rows invalid 1
    grep -Fxq 'VELVALIA_GATE_WATCHDOG_SCALE must be an integer from 1 to 99' output
    [[ ! -e target ]]
done
echo 'ok handoff watchdogs, row failures and timeout status'
