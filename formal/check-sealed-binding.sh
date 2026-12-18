#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
compiler=${VELVALIA_COMPILER:-target/velvalia}
case "$("$lean" --version)" in "Lean (version 4.19.0,"*) ;; *) echo 'expected Lean 4.19.0' >&2; exit 1;; esac
mkdir -p target
tmp=$(mktemp -d "$PWD/target/sealed-binding.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"

compile() {
    name=$1
    path=$2
    if ! "$lean" -DwarningAsError=true -o "$tmp/$name.olean" "$path" > "$tmp/$name.log"; then
        cat "$tmp/$name.log"
        return 1
    fi
    cat "$tmp/$name.log"
    awk '/depends on axioms:/ {
        sub(/^.*depends on axioms: /,"")
        gsub(/\[|\]|,/, " ")
        for (i=1; i<=NF; ++i) if ($i != "propext" && $i != "Quot.sound") exit 1
    }' "$tmp/$name.log"
}

for module in Scalar Native Input Calls Bundle CallInput CallRules SealedOwners SealedInvariants \
        SealedMutation MutationCounter CounterInput CounterSlots CounterBinding; do
    compile "$module" "formal/$module.lean"
done

src=formal/examples/sealed/mutable-counter.vva
sed 's/Counter::make(255i64)/Counter::make(256i64)/' "$src" > "$tmp/full.vva"
sed 's/let next = Self::make(s.cache + 1i64);/let n = s.cache + 1i64;\
    let next = Counter { low: n as u8, carry: s.carry, cache: n };/' "$src" > "$tmp/lost.vva"
sed 's/if s.cache == 256i64 { panic!("counter full"); }/if s.cache == 256i64 {\
        s.low = 1u8;\
        panic!("counter full");\
    }/' "$tmp/full.vva" > "$tmp/partial.vva"

sed '/^pub fn increment(/,/^}/c\pub fn increment(s: &mut Counter) { }' "$src" > "$tmp/noop.vva"
sed 's/s.low = 1u8;/s.low = s.low;/' "$tmp/partial.vva" > "$tmp/touch.vva"

for scenario in Good Full Lost Partial Noop Touch; do
    case $scenario in
        Good) file=$src; result=1; line=0;;
        Full) file=$tmp/full.vva; result=0; line=10;;
        Lost) file=$tmp/lost.vva; result=-255; line=0;;
        Partial) file=$tmp/partial.vva; result=0; line=12;;
        Noop) file=$tmp/noop.vva; result=0; line=0;;
        Touch) file=$tmp/touch.vva; result=0; line=12;;
    esac
    ir="$tmp/$scenario.vvair"
    "$compiler" ir "$file" --no-store -o "$ir"
    "$compiler" check "$ir" --no-store
    "$compiler" build "$ir" --profile --profile-ir "$tmp/selected.vvair" --no-store -o "$tmp/profile"
    cmp "$ir" "$tmp/selected.vvair"
    test "$(sed -n '2p' "$ir")" = "source \"$file\""
    mod="Counter$scenario"
    "$lean" --run formal/QuoteIR.lean "$ir" "$tmp/$mod.lean" CounterBinding "$scenario"
    "$lean" --run formal/ReifyCounter.lean "$ir" "$scenario" >> "$tmp/$mod.lean"
    compile "$mod" "$tmp/$mod.lean"
    for engine in native interpreter; do
        status=0
        "$compiler" run "$ir" --engine "$engine" --no-store >"$tmp/out" 2>"$tmp/err" || status=$?
        if test "$line" = 0; then
            printf '%s\n' "$result" > "$tmp/expect-out"
            : > "$tmp/expect-err"
            test "$status" = 0
        else
            : > "$tmp/expect-out"
            printf '%s:%s: R0016 counter full\n' "$file" "$line" > "$tmp/expect-err"
            test "$status" = 1
        fi
        cmp "$tmp/expect-out" "$tmp/out"
        cmp "$tmp/expect-err" "$tmp/err"
        printf '%s %s (exit %s) ' "$scenario" "$engine" "$status"
        cat "$tmp/out" "$tmp/err"
    done
done

compile CounterRange formal/CounterRange.lean
# Independent kernel proofs over contiguous ranges of low-byte values. Their
# conjunction is reassembled by CounterControls. Limit concurrent Lean jobs.
jobs=${VELVALIA_GATE_JOBS:-4}
case $jobs in 1|2|3|4) ;; *) jobs=4;; esac
pids=''
active=0
wait_batch() {
    batch_status=0
    for pid in $pids; do wait "$pid" || batch_status=1; done
    pids=''
    active=0
    test "$batch_status" = 0
}
for q in 0 1 2 3; do
    module="CounterQuarter$q"
    cat > "$tmp/$module.lean" <<EOF
import CounterGood
open Vva.CounterIR
set_option maxRecDepth 32768
set_option maxHeartbeats 0
theorem q$q : Cover (point Good.program ⟨⟨incrementSlot,22,"@12:5"⟩,⟨incrementSlot,6,"@10:28"⟩⟩) $((64*q)) 6 := by
  repeat' apply And.intro
  all_goals (change _ = true; decide +kernel)
#print axioms q$q
EOF
    compile "$module" "$tmp/$module.lean" &
    pids="$pids $!"
    active=$((active+1))
    if test "$active" -eq "$jobs"; then wait_batch; fi
done
wait_batch
compile CounterControls formal/CounterControls.lean
compile CounterExitControls formal/CounterExitControls.lean
echo 'sealed counter: complete physical domain, located refusal controls and both engines checked'
