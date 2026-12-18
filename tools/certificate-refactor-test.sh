#!/usr/bin/env bash
# Closed checked-root equivalence controls. Mutants are checked, never executed.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/certificate-refactor.XXXXXX")
trap 'status=$?; if ((status)); then echo "refactor fixture: $work" >&2; else rm -rf "$work"; fi' EXIT
pair() { mkdir -p "$work/$1/old" "$work/$1/new"; }
check() {
    local id=$1 expected=$2 status=0
    for side in old new; do
        "$compiler" check main.vva --source-dir "$work/$id/$side" --library-dir "$library" --no-store
    done
    "$compiler" certificate main.vva --against main.vva --source-dir "$work/$id/new" \
        --against-source-dir "$work/$id/old" --library-dir "$library" --against-library-dir "$library" \
        --no-store --refactor --format json --limit 0 >"$work/$id/report.json" 2>"$work/$id/policy.err" || status=$?
    if [[ $expected == refuse ]]; then
        [[ $status == 1 ]]
        grep -q '^E_CERTIFICATE_POLICY ' "$work/$id/policy.err"
        if grep -Fq '"equivalence":[' "$work/$id/report.json"; then echo "unexpected witness: $id" >&2; exit 1; fi
    else
        [[ $status == 0 ]]
        grep -Fq "\"shape\":\"$expected\"" "$work/$id/report.json"
    fi
    echo "$id: $expected"
}

pair independent
cat >"$work/independent/old/main.vva" <<'SOURCE'
fn calculate(a: i64, b: i64) -> i64 {
    let first = a * 2i64;
    let second = b;
    first + second
}
fn probe() -> i64 { calculate(20, 2) }
SOURCE
cat >"$work/independent/new/main.vva" <<'SOURCE'
fn calculate(a: i64, b: i64) -> i64 {
    let second = b;
    let first = a * 2i64;
    first + second
}
fn probe() -> i64 { calculate(20, 2) }
SOURCE

pair extract
cat >"$work/extract/old/main.vva" <<'SOURCE'
fn render(n: usize) -> String { format!("{n} days") }
fn probe() -> usize { render(42usize).len() }
SOURCE
cat >"$work/extract/new/main.vva" <<'SOURCE'
fn render(n: usize) -> String { helper(n) }
fn helper(n: usize) -> String { format!("{n} days") }
fn probe() -> usize { render(42usize).len() }
SOURCE

pair argument
cp "$work/extract/old/main.vva" "$work/argument/old/main.vva"
sed 's/helper(n) }/helper(n + 1usize) }/' "$work/extract/new/main.vva" >"$work/argument/new/main.vva"

pair extra-caller
cat >"$work/extra-caller/old/main.vva" <<'SOURCE'
fn render(n: usize) -> String { format!("{n} days") }
fn second(n: usize) -> String { format!("{n} days") }
fn probe() -> usize { render(42usize).len() + second(2usize).len() }
SOURCE
cat >"$work/extra-caller/new/main.vva" <<'SOURCE'
fn render(n: usize) -> String { helper(n) }
fn helper(n: usize) -> String { format!("{n} days") }
fn second(n: usize) -> String { helper(n) }
fn probe() -> usize { render(42usize).len() + second(2usize).len() }
SOURCE

pair overlap
cat >"$work/overlap/old/main.vva" <<'SOURCE'
fn probe() -> i64 {
    let mut value = 1i64;
    let first = value;
    value = 2i64;
    first + value
}
SOURCE
cat >"$work/overlap/new/main.vva" <<'SOURCE'
fn probe() -> i64 {
    let mut value = 1i64;
    value = 2i64;
    let first = value;
    first + value
}
SOURCE

pair two-traps
cat >"$work/two-traps/old/main.vva" <<'SOURCE'
fn divide(a: i64, b: i64) -> i64 {
    let first = 10i64 / a;
    let second = 20i64 / b;
    first + second
}
fn probe() -> i64 { divide(0, 0) }
SOURCE
cat >"$work/two-traps/new/main.vva" <<'SOURCE'
fn divide(a: i64, b: i64) -> i64 {
    let second = 20i64 / b;
    let first = 10i64 / a;
    first + second
}
fn probe() -> i64 { divide(0, 0) }
SOURCE

pair host
cat >"$work/host/old/main.vva" <<'SOURCE'
fn main(mut world: World) {
    let value = 42i64;
    let mut stream = world.stdout();
    stream.write(format!("{value}").as_bytes());
}
SOURCE
cat >"$work/host/new/main.vva" <<'SOURCE'
fn main(mut world: World) {
    let mut stream = world.stdout();
    let value = 42i64;
    stream.write(format!("{value}").as_bytes());
}
SOURCE

pair authority
cat >"$work/authority/old/main.vva" <<'SOURCE'
fn main(mut world: World) { world.stdout().write(b"ok"); }
SOURCE
cat >"$work/authority/new/main.vva" <<'SOURCE'
fn helper(world: &mut World) {
    world.stdout().write(b"ok");
    world.stderr().write(b"new");
}
fn main(mut world: World) { helper(&mut world); }
SOURCE

pair entry
cat >"$work/entry/old/main.vva" <<'SOURCE'
fn probe() -> i64 { 42i64 }
SOURCE
cat >"$work/entry/new/main.vva" <<'SOURCE'
fn helper() -> i64 { 42i64 }
fn probe() -> i64 { helper() }
SOURCE

check independent adjacent-independent-statements
check extract private-helper-extraction
for id in argument extra-caller overlap two-traps host authority entry; do check "$id" refuse; done

bash tools/change-note-test.sh "$compiler"
