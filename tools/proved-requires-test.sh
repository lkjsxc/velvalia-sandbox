#!/usr/bin/env bash
# Differential direct-call proof and runtime guard controls.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { echo "usage: $0 COMPILER" >&2; exit 2; }
compiler=$(realpath "$1")
library=$PWD/library
fixture=$PWD/tests/fixtures/proved_requires.vva
mkdir -p target
work=$(mktemp -d "$PWD/target/proved-requires.XXXXXX")
cleanup() {
    local status=$?
    if ((status)); then
        for log in "$work"/{query,build.err,native.err,interpreter.err,native.out,interpreter.out,core.err,core.out,reuse-prime.err,reuse-cold.err,reuse-warm.err,unit-cold.err,unit-warm.err,unit-weakened.err}; do
            [[ ! -s $log ]] || tail -n 30 "$log" >&2
        done
    fi
    if [[ ${VELVALIA_SPEC_KEEP:-0} == 1 ]]; then echo "retained_fixture=$work" >&2; else rm -rf "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { echo "proved-requires: $*" >&2; exit 1; }
umask 077
mkdir "$work/source" "$work/store"
head -c 32 /dev/urandom > "$work/key"
options=(--source-dir "$work/source" --library-dir "$library" --store "$work/store" --store-key "$work/key")
query() {
    "$compiler" query main.vva "${options[@]}" --kind contracts --id "$1" > "$work/query" 2> "$work/build.err" || fail "query $1"
}
replace_main() { sed -i "/^fn main()/d" "$work/source/main.vva"; printf "fn main() -> i64 { %s }\n" "$1" >> "$work/source/main.vva"; }
routes=0
guard_cases=0
absent_cases=0
for variant in positive upper upper-redirect upper-false below mutable address computed unproved forged-provider forged-requires weak dyn-good dyn-bad guard-true guard-false guard-reversed-true guard-reversed-false guard-stronger guard-merge guard-copy guard-loop guard-mutable guard-loan guard-capture guard-one-merge guard-prior-iteration guard-implicit-backedge guard-post-loop guard-inverted guard-other guard-signed guard-narrow guard-wrapped guard-declared guard-strict guard-bounds guard-projected ; do
    cp "$fixture" "$work/source/main.vva"
    trap_code=R0009
    query_id=main
    guard_count=0
    guard_minimum=4
    case "$variant" in
        positive) trap_code=none ;;
        upper) replace_main 'ceiling_pair(false)'; query_id=ceiling_pair; trap_code=none ;;
        upper-redirect) replace_main 'ceiling_pair(true)'; query_id=ceiling_pair; trap_code=R0010 ;;
        upper-false) replace_main 'ceiling(101usize)' ;;
        below) replace_main 'accept(1usize)' ;;
        mutable) replace_main 'let mut value = 3usize; value = 1usize; accept(value)' ;;
        address) replace_main 'let value = 1usize; let borrowed = &value; accept(*borrowed)' ;;
        computed) replace_main 'let value = 1usize; accept(value + 0usize)' ;;
        unproved)
            sed -i 's/ensures(result >= 3usize)/ensures(result >= 1usize)/; s/usize { 3usize }/usize { input }/' "$work/source/main.vva"
            replace_main 'accept(Provider.provide(1usize))' ;;
        forged-provider)
            sed -i 's/usize { 3usize }/usize { 1usize }/' "$work/source/main.vva"
            replace_main 'accept(Provider.provide(1usize))'; trap_code=R0010 ;;
        forged-requires)
            sed -i 's/requires(input >= 2usize)/requires(input >= 4usize)/' "$work/source/main.vva"
            replace_main 'accept(2usize)' ;;
        weak)
            sed -i 's/ensures(result >= 3usize)/ensures(result >= 1usize)/' "$work/source/main.vva"
            replace_main 'accept(Provider.provide(1usize))'; trap_code=none ;;
        dyn-good) replace_main 'let item = Provider; let erased: &dyn Dynamic = &item; erased.accept(2usize)'; trap_code=none ;;
        dyn-bad) replace_main 'let item = Provider; let erased: &dyn Dynamic = &item; erased.accept(1usize)' ;;
        guard-true) replace_main "guard_true(4usize)"; query_id=guard_true; guard_count=1; trap_code=none ;;
        guard-false) replace_main "guard_false(4usize)"; query_id=guard_false; guard_count=1; trap_code=none ;;
        guard-reversed-true) replace_main 'guard_reversed_true(4usize)'; query_id=guard_reversed_true; guard_count=1; trap_code=none ;;
        guard-reversed-false) replace_main 'guard_reversed_false(4usize)'; query_id=guard_reversed_false; guard_count=1; trap_code=none ;;
        guard-stronger) replace_main 'guard_stronger(8usize)'; query_id=guard_stronger; guard_count=1; guard_minimum=8; trap_code=none ;;
        guard-merge) replace_main 'guard_merge(8usize, false)'; query_id=guard_merge; guard_count=1; trap_code=none ;;
        guard-copy) replace_main 'guard_copy(4usize)'; query_id=guard_copy; guard_count=1; trap_code=none ;;
        guard-loop) replace_main 'guard_loop(4usize)'; query_id=guard_loop; guard_count=1; trap_code=none ;;
        guard-mutable) replace_main 'guard_mutable(4usize)'; query_id=guard_mutable ;;
        guard-loan) replace_main 'guard_loan(4usize)'; query_id=guard_loan ;;
        guard-capture) replace_main 'guard_capture(4usize)'; query_id=guard_capture ;;
        guard-one-merge) replace_main 'guard_one_merge(1usize, false)'; query_id=guard_one_merge ;;
        guard-prior-iteration) replace_main 'guard_prior_iteration(4usize)'; query_id=guard_prior_iteration; trap_code=none ;;
        guard-implicit-backedge) replace_main 'guard_implicit_backedge(4usize)'; query_id=guard_implicit_backedge; trap_code=none ;;
        guard-post-loop) replace_main 'guard_post_loop(4usize)'; query_id=guard_post_loop; trap_code=none ;;
        guard-inverted) replace_main 'guard_inverted(1usize)'; query_id=guard_inverted ;;
        guard-other) replace_main 'guard_other(4usize, 1usize)'; query_id=guard_other ;;
        guard-signed) replace_main 'guard_signed(4i64)'; query_id=guard_signed; trap_code=none ;;
        guard-narrow) replace_main 'guard_narrow(256usize)'; query_id=guard_narrow ;;
        guard-wrapped) replace_main 'guard_wrapped(4usize)'; query_id=guard_wrapped ;;
        guard-declared) replace_main 'guard_declared(4usize)'; query_id=guard_declared; trap_code=none ;;
        guard-strict) replace_main 'guard_strict(4usize)'; query_id=guard_strict; trap_code=none ;;
        guard-bounds) replace_main 'guard_bounds(4usize)'; query_id=guard_bounds; guard_count=1; trap_code=R0003 ;;
        guard-projected) replace_main 'let values = [4usize]; guard_projected(&values)'; query_id=guard_projected; trap_code=none ;;
    esac
    case "$variant" in
        below|upper-false|mutable|address|computed|unproved|forged-requires|weak)
            if "$compiler" check main.vva "${options[@]}" > "$work/build.out" 2> "$work/build.err"; then
                fail "$variant unconditional call accepted"
            fi
            grep -Eq ':[0-9]+:[0-9]+: E_CONTRACT cannot prove precondition' "$work/build.err" || fail "$variant refusal"
            # Exercise both paths of a conditional consumer. The enabled path
            # still runs the original call and its checked proof-absence query.
            sed -i 's/^fn main() -> i64 {/fn attempt(enabled: bool) -> i64 { if !enabled { return 42i64; }/' "$work/source/main.vva"
            echo 'fn main() -> i64 { attempt(false) + attempt(true) - 42i64 }' >> "$work/source/main.vva"
            query_id=attempt ;;
    esac
    "$compiler" build main.vva "${options[@]}" --index -o "$work/image" > "$work/build.out" 2> "$work/build.err" || fail "$variant index build"
    query "$query_id"
    if [[ $variant == positive ]]; then
        [[ $(grep -c 'scope=checked-call-site' "$work/query") == 2 ]] || fail 'expected two call-site proofs'
        grep -Eq 'kind=requires clause=0000000000000000 scope=checked-call-site site=[0-9a-f]{16} callee="ir:.*accept.*" parameter=0 bound=2 minimum=2 producer-site=[0-9a-f]{16} rule=constant-argument-lower-bound enforcement=runtime' "$work/query" || fail 'literal proof'
        grep -Eq 'kind=requires clause=0000000000000000 scope=checked-call-site site=[0-9a-f]{16} callee="ir:.*accept.*" parameter=0 bound=2 minimum=3 producer-site=[0-9a-f]{16} rule=proved-result-lower-bound evidence-callee="ir:.*provide.*" evidence-clause=0000000000000000 enforcement=runtime' "$work/query" || fail 'composition proof'
        instance=$(sed -n 's/^"\([^"]*\)".*scope=checked-call-site.*/\1/p' "$work/query" | sort -u)
        [[ -n $instance && $(printf '%s\n' "$instance" | wc -l) == 1 ]] || fail 'caller identity'
        query "$instance"
        [[ $(grep -c 'scope=checked-call-site' "$work/query") == 2 ]] || fail 'instance proof coverage'
        query accept
        grep -Fq 'kind=requires clause=0000000000000000' "$work/query" || fail 'callee precondition absent'
        if grep -Eq 'scope=checked-call-site|truth=statically-proven' "$work/query"; then fail 'callee-wide discharge'; fi
    elif [[ $variant == upper* && $query_id == ceiling_pair ]]; then
        [[ $(grep -c 'scope=checked-call-site' "$work/query") == 2 ]] || fail "$variant expected two proofs"
        grep -Eq 'scope=checked-call-site site=0000000000000001 callee="ir:.*ceiling.*" parameter=0 bound=100 maximum=50 producer-site=0000000000000000 rule=proved-result-upper-bound evidence-callee="ir:.*with_ceiling.*" evidence-clause=0000000000000000 enforcement=runtime' "$work/query" || fail "$variant selected result proof"
        grep -Eq 'bound=100 maximum=100 producer-site=[0-9a-f]{16} rule=constant-argument-upper-bound enforcement=runtime' "$work/query" || fail "$variant literal upper proof"
        if grep -Fq 'false_ceiling' "$work/query"; then fail "$variant false producer got proof"; fi
    elif ((guard_count)); then
        guard_cases=$((guard_cases + 1))
        [[ $(grep -c "scope=checked-call-site" "$work/query") == "$guard_count" ]] || fail "$variant guard proof count"
        grep -Eq "kind=requires clause=0000000000000000 scope=checked-call-site site=[0-9a-f]{16} callee=\"ir:.*accept_four.*\" parameter=0 bound=4 minimum=$guard_minimum rule=guard-refined-lower-bound enforcement=runtime" "$work/query" || fail "$variant guard proof"
    else
        absent_cases=$((absent_cases + 1))
        if grep -Fq 'scope=checked-call-site' "$work/query"; then fail "spurious proof $variant"; fi
    fi
    for engine in native interpreter; do
        status=0
        "$compiler" run main.vva "${options[@]}" --engine "$engine" > "$work/$engine.out" 2> "$work/$engine.err" || status=$?
        if [[ $trap_code == none ]]; then
            [[ $status == 0 && $(< "$work/$engine.out") == 42 && ! -s "$work/$engine.err" ]] || fail "$variant/$engine output"
        else
            [[ $status == 1 && ! -s "$work/$engine.out" ]] || fail "$variant/$engine trap status/output"
            grep -Fq "$trap_code " "$work/$engine.err" || fail "$variant/$engine trap code"
        fi
        routes=$((routes + 1))
    done
    cmp "$work/native.out" "$work/interpreter.out" || fail "$variant engine output disagreement"
    cmp "$work/native.err" "$work/interpreter.err" || fail "$variant engine diagnostic disagreement"
done
for variant in lawful redirected-constructor redirected-getter unsealed; do
    cp tests/fixtures/proved_requires_sealed.vva "$work/source/main.vva"
    trap_line=
    case "$variant" in
        redirected-constructor)
            sed -i 's/let selected = Percent::lawful()/let selected = Percent::faulty()/' "$work/source/main.vva"
            trap_line=7 ;;
        redirected-getter)
            sed -i 's/draw(selected.get())/draw(selected.faulty_get())/' "$work/source/main.vva"
            trap_line=10 ;;
        unsealed) sed -i 's/^sealed struct /struct /' "$work/source/main.vva" ;;
    esac
    for engine in native interpreter; do
        status=0
        "$compiler" run main.vva "${options[@]}" --engine "$engine" > "$work/$engine.out" 2> "$work/$engine.err" || status=$?
        if [[ -z $trap_line ]]; then
            [[ $status == 0 && $(< "$work/$engine.out") == 100 && ! -s "$work/$engine.err" ]] || fail "sealed $variant/$engine output"
        else
            [[ $status == 1 && ! -s "$work/$engine.out" ]] || fail "sealed $variant/$engine trap status/output"
            grep -Fq "main.vva:$trap_line: R0010 postcondition failed" "$work/$engine.err" || fail "sealed $variant/$engine located trap"
        fi
    done
    cmp "$work/native.out" "$work/interpreter.out" || fail "sealed $variant engine output disagreement"
    cmp "$work/native.err" "$work/interpreter.err" || fail "sealed $variant engine diagnostic disagreement"
done
echo 'ok sealed getter guards: selected constructor, redirected constructor and getter, unsealed control, both engines'
mkdir "$work/core"
sh tools/harness-closure.sh tests/fixtures/proved_requires_core.vva "$work/core"
for engine in native interpreter; do
    "$compiler" run main.vva --source-dir "$work/core" --library-dir "$library" --grant out --engine "$engine" --no-store > "$work/core.out" 2> "$work/core.err" || fail "raw checker $engine"
    grep -Fxq 'upper bounds: 6 positive and 15 proof-absence routes passed' "$work/core.out" || fail "raw upper bounds $engine output"
    grep -Fxq 'sealed field guards: 18 runtime controls passed' "$work/core.out" || fail "raw sealed field guards $engine output"
    grep -Fxq "proved requires core: 24 positive, 66 unsupported, 6 rejected checker routes; text and 3 binary proof forgeries refused" "$work/core.out" || fail "raw checker $engine output"
    [[ ! -s "$work/core.err" ]] || fail "raw checker $engine stderr"
done
cat "$work/core.out"
echo "ok proved requires: $routes engine routes, two direct proofs, $guard_cases guard cases, $absent_cases proof-absence cases, no callee-wide/dyn proof, runtime guards retained"
# Use separate authenticated stores so the first warm indexed build must
# project fresh proof facts from reused checked admission, not a cached image.
mkdir "$work/reuse-cold" "$work/reuse-warm"
cp "$fixture" "$work/source/main.vva"
sed -i '/^fn main()/d' "$work/source/main.vva"
cat >> "$work/source/main.vva" <<'SOURCE'
pub fn main(mut out: Stdout) {
    let answer = guard_false(4usize);
    let _ = out.write(format!("{answer}\n").as_bytes());
}
SOURCE
reuse_options=(--source-dir "$work/source" --library-dir "$library" --store-key "$work/key")
"$compiler" check main.vva "${reuse_options[@]}" --store "$work/reuse-warm" --stats > "$work/reuse-prime.out" 2> "$work/reuse-prime.err" || fail 'prime checked admission'
for phase in cold warm; do
    reuse_store=("${reuse_options[@]}" --store "$work/reuse-$phase")
    "$compiler" build main.vva "${reuse_store[@]}" --grant out --index --stats -o "$work/reuse-image-$phase" > "$work/reuse-$phase.out" 2> "$work/reuse-$phase.err" || fail "$phase fresh indexed build"
    "$compiler" query main.vva "${reuse_store[@]}" --kind contracts --id guard_false > "$work/reuse-$phase.query" 2> "$work/build.err" || fail "$phase guard query"
    grep 'scope=checked-call-site' "$work/reuse-$phase.query" > "$work/reuse-$phase.proofs" || fail "$phase guard proof missing"
    [[ $(wc -l < "$work/reuse-$phase.proofs") == 1 ]] || fail "$phase guard proof count"
    grep -Eq 'bound=4 minimum=4 rule=guard-refined-lower-bound enforcement=runtime' "$work/reuse-$phase.proofs" || fail "$phase guard proof rule"
    grep -Eq '"build_reused":0([,}])' "$work/reuse-$phase.out" "$work/reuse-$phase.err" || fail "$phase unexpectedly reused image"
    grep -Eq '"checked_reused":0([,}])' "$work/reuse-$phase.out" "$work/reuse-$phase.err" || fail 'untrusted admission was reused'
    grep -Eq '"checked_rechecked":[1-9][0-9]*([,}])' "$work/reuse-$phase.out" "$work/reuse-$phase.err" || fail 'body recheck was not counted'
    "$work/reuse-image-$phase" > "$work/reuse-$phase.value" 2> "$work/build.err" || fail "$phase image execution"
    [[ $(< "$work/reuse-$phase.value") == 42 && ! -s "$work/build.err" ]] || fail "$phase image value"
done
cmp -s "$work/reuse-cold.proofs" "$work/reuse-warm.proofs" || fail 'warm guard proofs differ'
cmp -s "$work/reuse-image-cold" "$work/reuse-image-warm" || fail 'warm whole-program image differs'

# Checked-unit reuse is a separate boundary. No serialized or imported proof
# summary is asserted here; check image identity and the ordinary runtime guard.
mkdir "$work/unit-source" "$work/unit-store" "$work/unit-whole-store"
cat > "$work/unit-source/units.vva" <<'SOURCE'
const UNITS: &[&str] = &["provider=provider.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=provider"];
const ENTRY: &str = "app::main";
SOURCE
cat > "$work/unit-source/provider.vva" <<'SOURCE'
#[authority()]
#[requires(input >= 4usize)]
pub fn accept_four(input: usize) -> i64 { 42i64 }
#[authority()]
#[ensures(result >= 4usize)]
pub fn provide() -> usize { 4usize }
SOURCE
cat > "$work/unit-source/app.vva" <<'SOURCE'
fn guarded(input: usize) -> i64 {
    if input < 4usize { return 42i64; }
    crate::provider::accept_four(input)
}
pub fn main(mut out: Stdout) {
    let answer = guarded(crate::provider::provide());
    let _ = out.write(format!("{answer}\n").as_bytes());
}
SOURCE
cat > "$work/unit-source/whole.vva" <<'SOURCE'
mod provider;
mod app;
pub fn main(out: Stdout) { app::main(out); }
SOURCE
unit_common=(--source-dir "$work/unit-source" --library-dir "$library" --store-key "$work/key" --grant out)
for phase in cold warm; do
    "$compiler" build-units units.vva "${unit_common[@]}" --store "$work/unit-store" --stats -o "$work/unit-$phase" > "$work/unit-$phase.out" 2> "$work/unit-$phase.err" || fail "$phase unit build"
    "$work/unit-$phase" > "$work/unit-$phase.value" 2> "$work/build.err" || fail "$phase unit image execution"
    [[ $(< "$work/unit-$phase.value") == 42 && ! -s "$work/build.err" ]] || fail "$phase unit image value"
done
grep -Fq 'checked=2 reused=0' "$work/unit-cold.out" || fail 'cold unit admission'
grep -Fq 'checked=0 reused=2 emitted=0' "$work/unit-warm.out" || fail 'warm unit reuse'
cmp -s "$work/unit-cold" "$work/unit-warm" || fail 'warm unit image differs'
for engine in native interpreter; do
    "$compiler" run whole.vva "${unit_common[@]}" --store "$work/unit-whole-store" --engine "$engine" > "$work/$engine.out" 2> "$work/$engine.err" || fail "unit whole $engine"
    cmp -s "$work/unit-cold.value" "$work/$engine.out" && [[ ! -s "$work/$engine.err" ]] || fail "unit whole $engine output"
done
# Weaken the provider's contract without editing the guarded caller. No stale
# authenticated import is acceptable, even if this particular runtime is safe.
sed -i 's/ensures(result >= 4usize)/ensures(result >= 2usize)/' "$work/unit-source/provider.vva"
"$compiler" build-units units.vva "${unit_common[@]}" --store "$work/unit-store" --stats -o "$work/unit-weakened" > "$work/unit-weakened.out" 2> "$work/unit-weakened.err" || fail 'weakened unit interface build'
grep -Fq 'checked=2 reused=0' "$work/unit-weakened.out" || fail 'weakened interface reused stale consumer'
"$work/unit-weakened" > "$work/unit-weakened.value" 2> "$work/build.err" || fail 'weakened unit image execution'
cmp -s "$work/unit-cold.value" "$work/unit-weakened.value" && [[ ! -s "$work/build.err" ]] || fail 'weakened unit image value'
echo 'ok proved requires reuse: fresh cold/warm indexed proofs and image identical; authenticated units 2 checked -> 2 reused; weakened interface rechecked both; both whole engines agree'
