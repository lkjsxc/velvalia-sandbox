#!/usr/bin/env bash
# Dynamic dispatch: source/IR engines, exact boundaries and optional Rust 2021.
set -euo pipefail
[[ $# == 1 || $# == 2 ]] || { printf 'usage: %s COMPILER [RUSTC]\n' "$0" >&2; exit 2; }
cd "$(dirname "$0")/.."
compiler=$(realpath -- "$1")
witness=${2:-}
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/dyn-trait.XXXXXX")
started=$(date +%s%N)
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then [[ ! -s $work/error ]] || tail -n 35 "$work/error" >&2; fi
    if [[ ${VELVALIA_DYN_KEEP:-0} == 1 ]]; then printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { printf 'dyn-trait: %s\n' "$*" >&2; exit 1; }
sources=(tests/conformance/dyn_trait/*.vva)
[[ ${#sources[@]} == 45 ]] || fail 'expected 45 source cases'
exports=0 values=0 refusals=0 exact=0 rust=0
for mode in off on; do
    "$compiler" test tests/conformance/dyn_trait --library-dir "$library" --debug-assertions "$mode" --jobs 1 --no-store
    for source in "${sources[@]}"; do
        expectation=$(sed -n 's|^// expect: ||p' "$source")
        if [[ $expectation == 'reject '* ]]; then
            status=0
            "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store \
                > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$source/$mode refusal status"
            expected=$(sed -n 's|^// exact: ||p' "$source")
            if [[ -n $expected ]]; then
                expected=${expected//\$SOURCE/$source}
                IFS= read -r primary < "$work/error"
                [[ $primary == "$expected" ]] || fail "$source/$mode exact diagnostic: $primary"
                exact=$((exact + 1))
            fi
            reason=$(sed -n 's|^// reason: ||p' "$source")
            [[ -z $reason ]] || grep -Fq -- "$reason" "$work/error" || fail "$source/$mode refusal reason"
            refusals=$((refusals + 1))
        else
            [[ $expectation == 'value 42' ]] || fail "$source unexpected value expectation"
            ir=$work/$(basename "$source" .vva).$mode.vvair
            "$compiler" ir "$source" --library-dir "$library" --debug-assertions "$mode" --no-store -o "$ir" \
                > "$work/output" 2> "$work/error" || fail "$source/$mode IR export"
            [[ -s $ir && ! -s $work/output && ! -s $work/error ]] || fail "$source/$mode IR export streams"
            grep -q '^witness ' "$ir" || fail "$source/$mode emitted no checked witness record"
            grep -q ' dyn-call ' "$ir" || fail "$source/$mode emitted no dynamic call"
            exports=$((exports + 1))
            for engine in native interpreter; do
                "$compiler" run "$ir" --engine "$engine" --no-store > "$work/output" 2> "$work/error" || fail "$source/$mode/$engine IR execution"
                [[ $(< "$work/output") == 42 && ! -s $work/error ]] || fail "$source/$mode/$engine IR value"
                values=$((values + 1))
            done
        fi
    done
done
"$compiler" test tests/fixtures/dyn_trait/ir --jobs 1 --no-store
ir_cases=(tests/fixtures/dyn_trait/ir/*.vvair)
[[ ${#ir_cases[@]} == 23 ]] || fail 'expected 23 direct IR cases'
for input in tests/fixtures/dyn_trait/ir/reject-*.vvair; do
    reason=$(sed -n 's|^# reason: ||p' "$input")
    [[ -n $reason ]] || continue
    status=0
    "$compiler" check "$input" --no-store > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "$input direct IR refusal status"
    grep -Fq -- "$reason" "$work/error" || fail "$input direct IR refusal reason"
done
owned_ir=tests/fixtures/dyn_trait/ir/owned-box.vvair
owned_refusals=0
for mutation in destructor layout use-after-move bypass-drop partial-payload; do
    case "$mutation" in
        destructor) edit=('s/^witness owned 7 8 0$/witness owned 7 8 1/'); reason='E_DYN dynamic witness drop entry differs from payload destructor' ;;
        layout) edit=('s/dyn-bind 6 0 4/dyn-bind 6 0 5/' 's/@39:1 drop 5/@39:1 drop 4/'); reason='E_DYN dynamic box binding differs from witness payload or interface' ;;
        use-after-move) edit=('s/@38:1 drop 7/@38:1 drop 6/'); reason='E_MOVE cannot drop erased_owner' ;;
        bypass-drop) edit=('s/@38:1 drop 7/@38:1 drop 7 deref\n@38:2 drop 7/'); reason='E_DYN dynamic payload can only be dropped through its owning box' ;;
        partial-payload) edit=('s/@36:1 dyn-bind/@36:1 drop 4 deref\n@36:2 dyn-bind/'); reason='E_MOVE concrete_owner contains concrete_owner.* which may have been moved' ;;
    esac
    sed_options=()
    for change in "${edit[@]}"; do sed_options+=(-e "$change"); done
    invalid=$work/reject-owned-$mutation.vvair
    sed "${sed_options[@]}" "$owned_ir" > "$invalid"
    cmp -s "$owned_ir" "$invalid" && fail "$mutation did not change the owned IR"
    status=0
    "$compiler" check "$invalid" --no-store > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "$mutation owned IR refusal status"
    grep -Fq -- "$reason" "$work/error" || fail "$mutation owned IR refusal reason"
    owned_refusals=$((owned_refusals + 1))
done
bounded_cleanup=$work/reject-owned-cleanup-ceiling.vvair
sed 's/^authority @0\/43:1$/& stdout_write/' "$owned_ir" > "$bounded_cleanup"
cmp -s "$owned_ir" "$bounded_cleanup" && fail 'cleanup ceiling did not change the owned IR'
status=0
"$compiler" check "$bounded_cleanup" --no-store > "$work/output" 2> "$work/error" || status=$?
[[ $status == 1 && ! -s $work/output ]] || fail 'owned cleanup ceiling checker status'
grep -Fq 'E_CAPABILITY dynamic witness destructor exceeds its drop authority' "$work/error" || fail 'owned cleanup ceiling checker reason'
status=0
"$compiler" run "$bounded_cleanup" --unchecked-ir --engine interpreter --no-store \
    > "$work/output" 2> "$work/error" || status=$?
[[ $status == 1 && ! -s $work/output ]] || fail 'owned cleanup ceiling unchecked interpreter status'
grep -Fq 'M_INVALID_IR callable target has capability effects beyond its interface authority' "$work/error" || fail 'owned cleanup ceiling unchecked interpreter reason'
drop_entries=(explicit_drop vector_first_drop vector_second_drop overwrite_drop early_return_drop scope_drop)
drop_messages=('removed vector payload' 'first remaining vector payload' 'second remaining vector payload' 'overwritten payload' 'early return payload' 'scope payload')
drop_routes=0
for mode in off on; do
    for index in "${!drop_entries[@]}"; do
        for engine in native interpreter; do
            status=0
            "$compiler" run "$work/owned_collection.$mode.vvair" --entry "${drop_entries[index]}" --engine "$engine" --no-store \
                > "$work/output" 2> "$work/drop-$engine" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "${drop_entries[index]}/$mode/$engine drop trap status"
            grep -Eq "R[0-9]+ ${drop_messages[index]}$" "$work/drop-$engine" \
                || fail "${drop_entries[index]}/$mode/$engine first destructor"
            drop_routes=$((drop_routes + 1))
        done
        cmp "$work/drop-native" "$work/drop-interpreter" || fail "${drop_entries[index]}/$mode drop routes differ"
    done
done
unchecked=0
for name in witness-index slot-index receiver-mode unused-witness return-contract return-origin-missing unsized-payload; do
    case "$name" in
        witness-index) reason='unknown dynamic binding witness' ;;
        slot-index) reason='unknown authority dynamic slot' ;;
        receiver-mode) reason='dynamic witness method signature differs' ;;
        unused-witness) reason='dynamic witness method is absent' ;;
        return-contract) reason='dynamic witness returned origins exceed its interface' ;;
        return-origin-missing) reason='dynamic returned views lack an origin contract' ;;
        unsized-payload) reason='dynamic signature has an unsized value' ;;
    esac
    status=0
    "$compiler" run "tests/fixtures/dyn_trait/ir/reject-$name.vvair" --unchecked-ir --engine interpreter --no-store \
        > "$work/output" 2> "$work/error" || status=$?
    [[ $status == 1 && ! -s $work/output ]] || fail "$name unchecked interpreter refusal"
    grep -Fq "M_INVALID_IR $reason" "$work/error" || fail "$name unchecked interpreter reason"
    unchecked=$((unchecked + 1))
done
if [[ -n $witness ]]; then
    witness=$(command -v -- "$witness")
    witness=$(realpath -s -- "$witness")
    cp tests/conformance/dyn_trait/owned_collection.vva "$work/drop_order.rs"
    cat >> "$work/drop_order.rs" <<'RUST'
fn main() {
    std::panic::set_hook(Box::new(|info| {
        eprintln!("{}", info.payload().downcast_ref::<&str>().unwrap_or(&"unexpected panic"));
        std::process::exit(77);
    }));
    let result = match std::env::args().nth(1).unwrap().as_str() {
        "explicit_drop" => explicit_drop(),
        "vector_first_drop" => vector_first_drop(),
        "vector_second_drop" => vector_second_drop(),
        "overwrite_drop" => overwrite_drop(),
        "early_return_drop" => early_return_drop(),
        "scope_drop" => scope_drop(),
        _ => probe(),
    };
    println!("{result}");
}
RUST
    for level in 0 3; do
        {
            printf '#!/usr/bin/env bash\nset -euo pipefail\narguments=()\n'
            printf 'for argument in "$@"; do\n case "$argument" in\n --edition=*) argument=--edition=2021 ;;\n opt-level=*) argument=opt-level=%s ;;\n esac\n arguments+=("$argument")\ndone\n' "$level"
            printf 'exec %q "${arguments[@]}" -C opt-level=%s\n' "$witness" "$level"
        } > "$work/rustc-$level"
        chmod 700 "$work/rustc-$level"
        "$work/rustc-$level" --edition=2021 "$work/drop_order.rs" -o "$work/drop_order"
        [[ $("$work/drop_order" probe) == 42 ]] || fail "Rust opt$level owned value"
        for index in "${!drop_entries[@]}"; do
            status=0
            "$work/drop_order" "${drop_entries[index]}" > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 77 && ! -s $work/output && $(< "$work/error") == "${drop_messages[index]}" ]] \
                || fail "${drop_entries[index]}/Rust opt$level first destructor"
        done
        for source in tests/conformance/dyn_trait/reject_*.vva; do
            grep -q '^// expect: reject E0038$' "$source" || continue
            expected=$(sed -n 's|^// exact: \$SOURCE:||p' "$source")
            location=${expected%%: E0038 *}
            status=0
            "$work/rustc-$level" --crate-name dyn_object_safety --crate-type=lib --emit=metadata --edition=2021 \
                --error-format=short -A warnings "$source" -o "$work/object-safety.rmeta" \
                > "$work/output" 2> "$work/error" || status=$?
            [[ $status == 1 && ! -s $work/output ]] || fail "$source Rust object-safety refusal"
            grep -Fq "$source:$location: error[E0038]" "$work/error" || fail "$source Rust object-safety location"
        done
        for mode in off on; do
            "$compiler" test tests/conformance/dyn_trait --library-dir "$library" --debug-assertions "$mode" \
                --witness "$work/rustc-$level" --jobs 1 --no-store
            rust=$((rust + 1))
        done
    done
fi
[[ $exports == 50 && $values == 100 && $refusals == 40 && $exact == 26 && $unchecked == 7 && $owned_refusals == 5 && $drop_routes == 24 ]] || fail 'source/IR/refusal inventory differs'
elapsed=$(awk -v ns="$(($(date +%s%N)-started))" 'BEGIN {printf "%.3f", ns/1000000000}')
printf 'ok dyn-trait: %d IR exports, %d native/interpreter IR values, %d refusals (%d exact), 23 direct IR cases, %d owned IR refusals, 7 unchecked interpreter controls, 2 cleanup ceiling refusals, %d drop-order observations, %d optional Rust suites (%s s)\n' \
    "$exports" "$values" "$refusals" "$exact" "$owned_refusals" "$drop_routes" "$rust" "$elapsed"
