#!/bin/bash
# Hand-authored histories and adversarial edits; no candidate output is an oracle.
set -euo pipefail
cd "$(dirname "$0")/../.."
root="$PWD/experiments/effects-d5"
mkdir -p target/effects-d5
scratch=$(mktemp -d target/effects-d5/oracle.XXXXXX)
trap 'rm -rf "$scratch"' EXIT
passed=0
valid() {
    local file=$1 profile=$2 expected=$3
    if ! awk -v profile="$profile" -v expected="$expected" -f "$root/oracle.awk" "$file" 2>"$scratch/error"; then
        cat "$scratch/error" >&2
        echo "FAIL oracle positive $file" >&2
        exit 1
    fi
    passed=$((passed + 1))
}
invalid() {
    local file=$1 profile=$2 expected=$3
    set +e
    awk -v profile="$profile" -v expected="$expected" -f "$root/oracle.awk" "$file" 2>"$scratch/error"
    status=$?
    set -e
    [[ $status == 1 ]] && grep -q '^E_D5_PROTOCOL ' "$scratch/error" ||
        { echo "FAIL oracle mutant $file (exit $status)" >&2; exit 1; }
    passed=$((passed + 1))
}
cat > "$scratch/joined" <<'EOF'
new 701 1 11
new 701 2 22
acquire 701 1 11
cut 701
acquire 701 2 22
terminal 701 joined
held 701 1 701 1 11
held 701 2 701 2 22
consume 701 1 11
drop 701 1 11
consume 701 2 22
drop 701 2 22
end 701
EOF
cat > "$scratch/cancelled" <<'EOF'
new 701 1 11
new 701 2 22
acquire 701 1 11
cut 701
rollback 701 1 11
drop 701 1 11
cancel-pending 701 2 22
drop 701 2 22
terminal 701 cancelled
held 701 1 0 0 0
held 701 2 0 0 0
end 701
EOF
cat > "$scratch/race" <<'EOF'
new 702 1 21
new 702 2 22
complete 702 2 22
drop 702 2 22
cancel 702 1 21
drop 702 1 21
race 702 timeout 0
EOF
cat > "$scratch/generator" <<'EOF'
new 703 1 31
yield 703 1
yield 703 2
yield 703 3
complete 703 1 31
drop 703 1 31
generator 703 6
EOF
cat > "$scratch/generator-cancel" <<'EOF'
new 703 1 31
yield 703 1
cancel 703 1 31
drop 703 1 31
generator 703 cancelled
EOF
cat > "$scratch/abort" <<'EOF'
new 704 1 41
drop 704 1 41
abort 704 timeout
EOF
cat > "$scratch/suspension" <<'EOF'
new 705 1 51
cancel 705 1 51
drop 705 1 51
suspended 705 cancelled
EOF
cat > "$scratch/cleanup" <<'EOF'
new 706 1 61
drop 706 1 61
cleanup 706
EOF
printf '42\n' > "$scratch/scalar"
printf 'callback\nresult 41 41\n' > "$scratch/callback"

# Mutation inventory includes every deletion, duplication and truncation.
while read -r file profile expected; do
    valid "$scratch/$file" "$profile" "$expected"
    lines=$(wc -l < "$scratch/$file")
    for ((line = 1; line <= lines; line++)); do
        awk -v at="$line" 'NR != at' "$scratch/$file" > "$scratch/deleted"
        invalid "$scratch/deleted" "$profile" "$expected"
        awk -v at="$line" '{ print; if (NR == at) print }' "$scratch/$file" > "$scratch/duplicated"
        invalid "$scratch/duplicated" "$profile" "$expected"
        head -n "$((line - 1))" "$scratch/$file" > "$scratch/truncated"
        invalid "$scratch/truncated" "$profile" "$expected"
    done
done <<'EOF'
joined delivery joined
cancelled delivery cancelled
race race timeout
generator generator 6
generator-cancel generator cancelled
abort abort timeout
suspension suspension cancelled
cleanup cleanup -
scalar scalar 42
callback callback -
EOF

# Legal permutations establish that the oracle checks a protocol, not exact text.
awk '{ a[NR] = $0 } END { print a[2]; print a[1]; for(i=3;i<=NR;i++) print a[i] }' "$scratch/joined" > "$scratch/reordered"
valid "$scratch/reordered" delivery joined
awk '{ a[NR] = $0 } END { for(i=1;i<7;i++) print a[i]; print a[8]; print a[7]; for(i=9;i<=NR;i++) print a[i] }' "$scratch/joined" > "$scratch/reordered"
valid "$scratch/reordered" delivery joined
awk '{ a[NR] = $0 } END { for(i=1;i<9;i++) print a[i]; print a[11]; print a[12]; print a[9]; print a[10]; print a[13] }' "$scratch/joined" > "$scratch/reordered"
valid "$scratch/reordered" delivery joined
awk '{ a[NR] = $0 } END { for(i=1;i<5;i++) print a[i]; print a[7]; print a[8]; print a[5]; print a[6]; for(i=9;i<=NR;i++) print a[i] }' "$scratch/cancelled" > "$scratch/reordered"
valid "$scratch/reordered" delivery cancelled

for edit in \
    'NR==3 { $2=702 } {print}' \
    'NR==5 { $2=702 } {print}' \
    'NR==6 { $2=702 } {print}' \
    'NR==10 { $2=702 } {print}' \
    'NR==10 { $4=701 } {print}' \
    'NR==5 { $4=22 } {print}' \
    'NR==5 { $1="drop" } {print}' \
    'NR==7 { $1="consume" } {print}' \
    'NR==8 { $3=1; $4=11 } {print}' \
    '{gsub(/701/,"0701"); print}' \
    '{gsub(/701/,"701.0"); print}' \
    '{gsub(/701/,"701x"); print}' \
    'NR==4 { print "acquire 701 2 22" } {print}' \
    'NR==6 { print "acquire 701 1 11" } {print}' \
    'NR==5 { print "terminal 701 cancelled" } {print}' \
    'NR==11 { print "consume 701 1 11" } {print}' \
    '{print} END { print "unknown" }'; do
    awk "$edit" "$scratch/cancelled" > "$scratch/mutant"
    invalid "$scratch/mutant" delivery cancelled
done
awk 'NR==8 {$4=701; $5=1; $6=11} {print}' "$scratch/joined" > "$scratch/mutant"
invalid "$scratch/mutant" delivery joined
awk 'NR==7 {print "consume 701 1 11"} {print}' "$scratch/joined" > "$scratch/mutant"
invalid "$scratch/mutant" delivery joined
awk 'NR==5 {$1="drop"} {print}' "$scratch/race" > "$scratch/mutant"
invalid "$scratch/mutant" race timeout
awk 'NR==7 {$4=1} {print}' "$scratch/race" > "$scratch/mutant"
invalid "$scratch/mutant" race timeout
awk 'NR==3 {$3=3} {print}' "$scratch/generator" > "$scratch/mutant"
invalid "$scratch/mutant" generator 6

# A generic oracle failure must not masquerade as a specific measured defect.
for kind in missing-rollback pending-loser; do
    if [[ "$kind" == missing-rollback ]]; then profile=delivery; expected=cancelled
    else profile=race; expected=timeout; fi
    trace="$root/expected/$kind.trace"
    set +e
    awk -v profile="$profile" -v expected="$expected" -f "$root/oracle.awk" "$trace" 2>"$scratch/pinned.error"
    status=$?
    set -e
    [[ $status == 1 ]] || { echo "counterexample did not fail its oracle" >&2; exit 1; }
    bash "$root/check-counterexample.sh" "$kind" "$trace" "$scratch/pinned.error"
    passed=$((passed + 1))
    printf 'unknown\n' > "$scratch/unrelated"
    set +e
    awk -v profile="$profile" -v expected="$expected" -f "$root/oracle.awk" "$scratch/unrelated" 2>"$scratch/unrelated.error"
    status=$?
    set -e
    [[ $status == 1 ]] || exit 1
    if bash "$root/check-counterexample.sh" "$kind" "$scratch/unrelated" "$scratch/unrelated.error" 2>/dev/null; then
        echo "unrelated oracle failure passed as $kind" >&2; exit 1
    fi
    passed=$((passed + 1))
    sed '$d' "$trace" > "$scratch/incomplete-bad-trace"
    if bash "$root/check-counterexample.sh" "$kind" "$scratch/incomplete-bad-trace" "$scratch/pinned.error" 2>/dev/null; then
        echo "incomplete bad trace passed as $kind" >&2; exit 1
    fi
    passed=$((passed + 1))
    if bash "$root/check-counterexample.sh" "$kind" "$trace" "$scratch/unrelated.error" 2>/dev/null; then
        echo "wrong reason passed as $kind" >&2; exit 1
    fi
    passed=$((passed + 1))
done

printf 'ok effects-d5 oracle %s independent positive/mutation checks\n' "$passed"
