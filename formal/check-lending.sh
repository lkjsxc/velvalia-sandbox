#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
compiler=${VELVALIA_COMPILER:-target/velvalia}
case "$("$lean" --version)" in "Lean (version 4.19.0,"*) ;; *) echo 'expected Lean 4.19.0' >&2; exit 1;; esac
mkdir -p target
tmp=$(mktemp -d "$PWD/target/formal-lending.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"
for module in Scalar Native Input Calls Bundle Lending LendingInput LoanScope Exclusive LendingCases; do
    "$lean" -DwarningAsError=true -o "$tmp/$module.olean" "formal/$module.lean"
done

quote_ir() {
    "$lean" --run formal/QuoteIR.lean "$1" "$tmp/Actual.lean" LendingCases
    echo 'open Vva Vva.Lending Vva.Lending.Cases' >> "$tmp/Actual.lean"
}
kernel() { "$lean" -DwarningAsError=true "$tmp/Actual.lean"; }
file_proof() {
    # Caller PC, ordered argument slots, return destination, mode, suffix.
    cat >> "$tmp/Actual.lean" <<LEAN
example : summary rows 2 $1 = some (1, $2, $3, $4, ⟨.$5, 1⟩, ⟨1, $6⟩) := by decide
def site$1 := file_lending rows 2 $1 1 $2 $3 $4 ⟨.$5, 1⟩ ⟨1, $6⟩ (by decide)
example : observe rows 2 $1 env input 9 12 =
    some { input with path := input.path ++ $6, expires := 12 } := by decide
LEAN
}
expect_refused() {
    if "$compiler" check "$1" > "$tmp/diagnostic" 2>&1; then
        echo "unexpected production acceptance: $1" >&2; exit 1
    fi
    grep -F "$2" "$tmp/diagnostic"
}

for name in c1 02-hrtb-return 27-hrtb-slice lending-slice; do
    source="tests/conformance/pass/lending_callables/$name.vva"
    if [ "$name" = lending-slice ]; then source=formal/examples/lending-slice.vva; fi
    ir="$tmp/$name.vvair"
    "$compiler" ir "$source" -o "$ir"
    "$compiler" check "$ir"
    "$compiler" run "$ir" --engine interpreter > "$tmp/interpreter"
    "$compiler" run "$ir" > "$tmp/native"
    printf '42\n' > "$tmp/expected"
    cmp "$tmp/expected" "$tmp/interpreter"
    cmp "$tmp/expected" "$tmp/native"
    quote_ir "$ir"
    case "$name" in
    c1|02-hrtb-return) file_proof 6 5 6 7 exact '[]'; file_proof 10 9 10 11 exact '[]';;
    27-hrtb-slice) file_proof 2 2 3 4 bound '[0]'; file_proof 10 6 10 11 bound '[0]';;
    lending-slice)
        file_proof 10 6 8 9 bound '[0]'
        cat >> "$tmp/Actual.lean" <<'LEAN'
example : Scope.events rows 2 10 = some (3, [.use, .release, .otherDrop, .retire]) := by decide
example : Scope.withinScope rows 2 10 = true := by decide
example : Scope.window rows 2 10 = some ⟨3, 12, 14⟩ := by decide
example : Scope.scopedLoan rows 2 10 (fun i => if i = 3 then input.storage else env.storage) (actuals env input) =
    some { input with path := input.path ++ [0], expires := 12 } := by decide
example : Scope.scopedLoan rows 2 10 (fun _ => { input.storage with generation := 5 }) (actuals env input) = none := by decide
example : observe rows 2 10 env input 9 14 = none := by decide
example : observe rows 2 10 env { input with permission := .exclusive } 9 12 = none := by decide
LEAN
        ;;
    esac
    kernel
    echo "ok $name: input origin and path across checked call sites; both engines = 42"
done

base="$tmp/lending-slice.vvair"
sed 's/^return-leaf 0 bound 1$/return-leaf 0 bound 0/' "$base" > "$tmp/wrong-input.vvair"
sed 's/^return-leaf 0 bound 1$/return-leaf 0 static/' "$base" > "$tmp/wrong-static.vvair"
sed 's/^return-leaf 0 bound 1$/return-leaf 0 exact 1/' "$base" > "$tmp/too-exact.vvair"
for pair in wrong-input wrong-static too-exact; do
    case "$pair" in too-exact) reason='E_BORROW invalid returned-view source contract';;
        *) reason='E_BORROW returned view differs from its declared source';; esac
    expect_refused "$tmp/$pair.vvair" "$reason"
    quote_ir "$tmp/$pair.vvair"
    case "$pair" in
    wrong-static)
        echo 'example : (selectSite rows 2 10).isNone = true := by decide' >> "$tmp/Actual.lean";;
    *)
        cat >> "$tmp/Actual.lean" <<'LEAN'
example : ((selectSite rows 2 10).bind fun s => infer s.body) = some ⟨1, [0]⟩ := by decide
example : (summary rows 2 10).isNone = true := by decide
example : observe rows 2 10 input input 9 12 = none := by decide
LEAN
        ;;
    esac
    kernel
done

# Retire the row while storage is still reachable from the returned descriptor.
awk '$0=="@2:5 drop 3" {removed++; next}
     $0=="@2:63 read 10 copy 9 deref" {print "@2:5 drop 3"; moved++}
     {print} END {if(removed!=1 || moved!=1)exit 1}' "$base" > "$tmp/early.vvair"
expect_refused "$tmp/early.vvair" 'E_BORROW row conflicts with shared borrow'
quote_ir "$tmp/early.vvair"
cat >> "$tmp/Actual.lean" <<'LEAN'
example : Scope.events rows 2 10 = some (3, [.retire, .use, .release, .otherDrop]) := by decide
example : Scope.withinScope rows 2 10 = false := by decide
example : (Scope.window rows 2 10).isNone = true := by decide
LEAN
kernel
echo 'example : Scope.withinScope rows 2 10 = true := by decide' >> "$tmp/Actual.lean"
if kernel > "$tmp/diagnostic" 2>&1; then echo 'unexpected proof of early retirement' >&2; exit 1; fi
grep -F "tactic 'decide' proved that the proposition" "$tmp/diagnostic" >/dev/null
grep -F 'Scope.withinScope rows 2 10 = true' "$tmp/diagnostic" >/dev/null
expect_refused tests/conformance/fail/lending_callables/escape.vva 'E_BORROW local conflicts with shared borrow'
echo 'ok wrong input, static, too-exact and early retirement controls'
# Positive production boundaries outside the shared theorem.
# Immutable image storage is permitted under the production shared bound rule.
sed 's/borrow 5 shared 3 deref index 4/image-ref 5 "formal-static" "6300000000000000"/' "$base" > "$tmp/static-value.vvair"
"$compiler" check "$tmp/static-value.vvair"
for engine in interpreter native; do
    "$compiler" run "$tmp/static-value.vvair" --engine "$engine" > "$tmp/value"
    printf '99\n' > "$tmp/expected"
    cmp "$tmp/value" "$tmp/expected"
done
quote_ir "$tmp/static-value.vvair"
echo 'example : (selectSite rows 2 10).isNone = true := by decide' >> "$tmp/Actual.lean"
kernel

# Inference tracks the normal path even when the concrete index will trap.
sed 's/^@1:55 int 4 0$/@1:55 int 4 2/' "$base" > "$tmp/index2.vvair"
"$compiler" check "$tmp/index2.vvair"
for engine in interpreter native; do
    if "$compiler" run "$tmp/index2.vvair" --engine "$engine" > "$tmp/trap" 2>&1; then exit 1; fi
    grep -F 'R0003 index out of bounds' "$tmp/trap"
done
quote_ir "$tmp/index2.vvair"
echo 'example : summary rows 2 10 = some (1, 6, 8, 9, ⟨.bound, 1⟩, ⟨1, [2]⟩) := by decide' >> "$tmp/Actual.lean"
kernel

# Exact transfer of an existing exclusive argument in the FnMut adapter.
exclusive="$tmp/exclusive.vvair"
"$compiler" ir tests/conformance/pass/lending_callables/26-hrtb-exclusive.vva -o "$exclusive"
"$compiler" check "$exclusive"
for engine in interpreter native; do
    "$compiler" run "$exclusive" --engine "$engine" > "$tmp/value"
    printf '42\n' > "$tmp/expected"; cmp "$tmp/value" "$tmp/expected"
done
quote_ir "$exclusive"
cat >> "$tmp/Actual.lean" <<'LEAN'
example : (do let s ← selectSiteAs .exclusive rows 3 1
              return (s.callee, s.first.val, s.second.val, s.dst.val, moveOnly s.body, ← infer s.body)) =
            some (1, 2, 1, 3, true, ⟨1, []⟩) := by decide
example : exclusiveObservation rows token [] = some { token with expires := 12 } := by decide
example : exclusiveObservation rows token [env] = some { token with expires := 12 } := by decide
-- An alias can occupy a different local, or it can be held outside the caller.
example : exclusiveObservation rows token [] (some input) = none := by decide
example : exclusiveObservation rows token [{ input with path := [3] }] = none := by decide
example : exclusiveObservation rows token [{ input with path := [3, 1, 0] }] = none := by decide
example : exclusiveObservation rows token [{ input with path := [3, 2] }] =
            some { token with expires := 12 } := by decide
LEAN
kernel
sed 's/^@8:19 borrow 10 mut 4$/@8:19 borrow 10 mut 2/' "$exclusive" > "$tmp/overlap.vvair"
expect_refused "$tmp/overlap.vvair" 'E_BORROW a conflicts with exclusive borrow held by left'
# The callee really moves the exclusive argument. Changing this to copy must refuse.
sed 's/^@12:30 read 2 move 1$/@12:30 read 2 copy 1/' "$exclusive" > "$tmp/copy-mut.vvair"
expect_refused "$tmp/copy-mut.vvair" 'E_MOVE non-Copy value must move'
quote_ir "$tmp/copy-mut.vvair"
echo 'example : (selectSiteAs .exclusive rows 3 1).isNone = true := by decide' >> "$tmp/Actual.lean"
kernel
echo 'ok production static fallback, bounds trap and exclusive move/overlap controls'
