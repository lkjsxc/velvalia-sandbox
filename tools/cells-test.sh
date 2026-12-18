#!/usr/bin/env bash
# Checked interior mutation: Cell, RefCell and their guards on both engines,
# forged direct IR against the independent checker and the unchecked
# interpreter, authenticated source units, and an optional rustc comparison.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -ge 1 && $# -le 2 ]] || { printf 'usage: %s COMPILER [RUSTC]\n' "$0" >&2; exit 2; }
compiler=$(realpath "$1")
rustc=${2:-}
cases=tests/conformance/cells
mkdir -p target
work=$(mktemp -d "$PWD/target/cells-test.XXXXXX")
trap 'rm -rf -- "$work"' EXIT

# The installed binary must carry the same library as an explicit source root.
for engine in native interpreter; do
    [[ $("$compiler" run "$cases/cell_shared_alias.vva" --engine "$engine" --no-store) == 42 ]]
done

for mode in off on; do
    for limit in 0 64; do
        "$compiler" test "$cases" --library-dir library --no-store --jobs 1 \
            --debug-assertions "$mode" --inline-limit "$limit"
    done
done

# Each forged program differs from a passing twin by one edit. The checker must
# name the violated rule; the interpreter, which shares no checker logic, must
# refuse the same operation when it executes that raw IR.
forged=0
while IFS='|' read -r name diagnostic refusal; do
    input="$cases/forged_$name.vvair"
    if "$compiler" check "$input" --no-store > "$work/output" 2> "$work/error"; then
        printf 'FAIL %s: the checker admitted forged IR\n' "$name" >&2
        exit 1
    fi
    if ! grep -Fq -- "$diagnostic" "$work/error"; then
        cat "$work/error" >&2
        printf 'FAIL %s: expected %s\n' "$name" "$diagnostic" >&2
        exit 1
    fi
    status=0
    "$compiler" run "$input" --unchecked-ir --engine interpreter --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    if [[ $refusal == admitted-types ]]; then
        # The forgery is an unused type declaration: nothing executes it.
        [[ $status == 0 && $(cat "$work/output") == 42 ]]
    else
        if [[ $status != 1 || -s $work/output ]] || ! grep -Fq -- "$refusal" "$work/error"; then
            cat "$work/error" >&2
            printf 'FAIL %s: unchecked interpreter expected %s\n' "$name" "$refusal" >&2
            exit 1
        fi
    fi
    forged=$((forged + 1))
done <<'CASES'
guard_constructed|E_TYPE constructor has wrong type|M_INVALID_IR aggregate constructor has wrong type
guard_copy|E_MOVE non-Copy value must move|M_INVALID_IR non-Copy value copied
guard_leaf_projection|E_TYPE invalid place projection|M_INVALID_IR field projection requires a struct
double_release|E_MOVE cannot drop guard: its owner is uninitialized or moved|M_DOUBLE_DROP drop of uninitialized, moved, or already dropped storage
release_live_view|E_BORROW guard conflicts with shared borrow held by view|M_CONFLICTING_ACCESS guard released while a view of its payload is live
cell_moved_while_borrowed|E_BORROW cell conflicts with shared borrow held by guard|M_CONFLICTING_ACCESS access to location
guard_leak|E_IR return leaves a value without an explicit drop|M_MISSING_DROP return leaves a live local without explicit cleanup
cell_projection|E_TYPE invalid place projection|M_INVALID_IR dereference requires a reference or Box
shared_guard_write|E_BORROW mutable borrow through an immutable place|M_CONFLICTING_ACCESS mutable borrow through an immutable place
immutable_guard_write|E_BORROW mutable borrow through an immutable place|M_CONFLICTING_ACCESS mutable borrow through an immutable place
exclusive_from_shared|E_TYPE invalid intrinsic or signature|M_INVALID_IR acquisition signature differs
cell_get_affine|E_TYPE invalid intrinsic or signature|M_INVALID_IR non-Copy value copied
guard_over_reference|E_TYPE guard requires a shared reference to a refcell|admitted-types
guard_boxed|E_BORROW views cannot be stored in Box, Vec, or owned arrays|admitted-types
view_in_cell|E_BORROW views cannot be stored in a cell|admitted-types
copy_cell_struct|E_TYPE Copy type contains an affine field|admitted-types
guard_origin|E_BORROW returned view differs from its declared source|M_CONFLICTING_ACCESS access to location
callable_guard|E_TYPE borrowed callable requires sized parameters and an owned result|M_INVALID_IR callable result must be owned and sized
CASES
[[ $forged == $(find "$cases" -name 'forged_*.vvair' | wc -l) ]]
for twin in ir_transitions ir_guard_view ir_view_release ir_guard_contract ir_callable_cell ir_callable_refcell; do
    [[ $("$compiler" run "$cases/$twin.vvair" --unchecked-ir --engine interpreter --no-store) == 42 ]]
done
printf 'ok cells forged IR: %s checker refusals with independent interpreter verdicts\n' "$forged"

# Cells and guards cross authenticated unit boundaries with their layouts.
mkdir "$work/src" "$work/store"
head -c 32 /dev/urandom > "$work/key"
cat > "$work/src/units.vva" <<'SOURCE'
const UNITS: &[&str] = &["base=base.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=base"];
const ENTRY: &str = "app::main";
SOURCE
cat > "$work/src/base.vva" <<'SOURCE'
use std::cell::{Cell, Ref, RefCell, RefMut};
pub struct Meter { pub before: u8, pub ticks: Cell<u32>, pub log: RefCell<Vec<u8>>, pub after: u8 }
pub fn meter() -> Meter { Meter { before: 1, ticks: Cell::new(0), log: RefCell::new(Vec::new()), after: 2 } }
pub fn record(meter: &Meter, value: u8) {
    meter.ticks.set(meter.ticks.get() + 1);
    meter.log.borrow_mut().push(value);
}
pub fn view(meter: &Meter) -> Ref<'_, Vec<u8>> { meter.log.borrow() }
pub fn edit(meter: &Meter) -> RefMut<'_, Vec<u8>> { meter.log.borrow_mut() }
pub fn finish(guard: RefMut<'_, Vec<u8>>, value: u8) -> usize {
    let mut guard = guard;
    guard.push(value);
    guard.len()
}
SOURCE
cat > "$work/src/app.vva" <<'SOURCE'
use crate::base::{edit, finish, meter, record, view};
pub fn main(mut out: Stdout) -> u32 {
    let meter = meter();
    record(&meter, 7);
    record(&meter, 8);
    let first = view(&meter)[0];
    let blocked = { let held = view(&meter); meter.log.try_borrow_mut().is_err() && held.len() == 2 };
    let length = finish(edit(&meter), 9);
    out.write(format!("{} {} {} {} {} {}\n", first, blocked, length, meter.ticks.get(), meter.before, meter.after).as_bytes());
    meter.ticks.into_inner() + length as u32
}
SOURCE
printf '7 true 3 2 1 2\n' > "$work/expected"
for phase in cold warm; do
    "$compiler" build-units units.vva --source-dir "$work/src" --library-dir library \
        --store "$work/store" --store-key "$work/key" --grant out -o "$work/$phase" > "$work/$phase.stats"
    "$work/$phase" > "$work/$phase.out"
    cmp "$work/expected" "$work/$phase.out"
done
cmp "$work/cold" "$work/warm"
grep -Fq 'checked=2 reused=0' "$work/cold.stats"
grep -Fq 'checked=0 reused=2' "$work/warm.stats"
printf 'ok cells across authenticated source units\n'

if [[ -n $rustc ]]; then
    rustc=$(command -v "$rustc")
    # World entries need only the two operations these cases use.
    cat > "$work/host.rs" <<'HOST'
pub struct World;
pub struct Stdout;
impl World { pub fn stdout(&mut self) -> Stdout { Stdout } }
impl Stdout {
    pub fn write(&mut self, bytes: &[u8]) {
        use std::io::Write;
        let mut out = std::io::stdout();
        out.write_all(bytes).unwrap();
        out.flush().unwrap();
    }
}
HOST
    for debug in no yes; do
        mode=$([[ $debug == yes ]] && printf on || printf off)
        for opt in 0 3; do
            values=0 outputs=0 traps=0 refusals=0 accepted=0
            for source in "$cases"/*.vva; do
                name=${source##*/}
                if grep -Fq 'world: World' "$source"; then
                    { cat "$work/host.rs" "$source"; printf '\nfn main() { main_entry(); }\n'; } \
                        | sed 's/^pub fn main(mut world: World)/fn main_entry() { entry(World) }\nfn entry(mut world: World)/' > "$work/probe.rs"
                else
                    { cat "$source"; printf '\nfn main() { println!("{}", probe()); }\n'; } > "$work/probe.rs"
                fi
                compiled=0
                "$rustc" --edition=2021 -A warnings --error-format=short \
                    -C "opt-level=$opt" -C "debug-assertions=$debug" -C overflow-checks=yes \
                    "$work/probe.rs" -o "$work/probe" > "$work/output" 2> "$work/error" || compiled=$?
                expectation=$(sed -n 's|^// expect: ||p' "$source" | head -n 1)
                case "$expectation" in
                    value\ *)
                        [[ $compiled == 0 && "value $("$work/probe")" == "$expectation" ]] || {
                            printf 'FAIL Rust %s: expected %s\n' "$name" "$expectation" >&2; exit 1; }
                        values=$((values + 1))
                        ;;
                    output\ *)
                        [[ $compiled == 0 ]] || { cat "$work/error" >&2; exit 1; }
                        "$work/probe" > "$work/rust.out"
                        actual=$(od -An -v -tx1 "$work/rust.out" | tr -d ' \n')
                        [[ "output $actual" == "$expectation" ]] || {
                            printf 'FAIL Rust %s: expected %s, got output %s\n' "$name" "$expectation" "$actual" >&2; exit 1; }
                        outputs=$((outputs + 1))
                        ;;
                    trap\ *)
                        # Same verdict class and the same conflict: Rust panics
                        # where velvalia traps, after the same output.
                        [[ $compiled == 0 ]] || { cat "$work/error" >&2; exit 1; }
                        status=0
                        "$work/probe" > "$work/rust.out" 2> "$work/rust.err" || status=$?
                        [[ $status == 101 ]]
                        rust=$(grep -o 'already [a-z ]*borrowed' "$work/rust.err" | head -n 1)
                        status=0
                        "$compiler" run "$source" --library-dir library --no-store \
                            --debug-assertions "$mode" > "$work/vva.out" 2> "$work/vva.err" || status=$?
                        vva=$(grep -o 'already [a-z ]*borrowed' "$work/vva.err" | head -n 1)
                        [[ $status != 0 && -n $rust && $rust == "$vva" ]] || {
                            printf 'FAIL Rust %s: panic %s, trap %s\n' "$name" "$rust" "$vva" >&2; exit 1; }
                        cmp "$work/rust.out" "$work/vva.out"
                        traps=$((traps + 1))
                        ;;
                    reject\ *)
                        if grep -Fq '"rustAccept":false' "$source"; then
                            [[ $compiled != 0 ]]
                            reason=$(sed -n 's/.*"rustCode":"\(E[0-9][0-9]*\)".*/error[\1]/p' "$source")
                            [[ -z $reason ]] || grep -Fq -- "$reason" "$work/error"
                            refusals=$((refusals + 1))
                        else
                            # Stricter than Rust by design: views never enter
                            # cells or heap storage, and unchecked cells stay refused.
                            [[ $compiled == 0 ]]
                            accepted=$((accepted + 1))
                        fi
                        ;;
                    *) printf 'FAIL %s has no expectation\n' "$name" >&2; exit 1 ;;
                esac
            done
            printf 'ok cells Rust opt%s debug=%s (%s values, %s outputs, %s traps, %s shared refusals, %s stricter refusals)\n' \
                "$opt" "$debug" "$values" "$outputs" "$traps" "$refusals" "$accepted"
        done
    done
fi
