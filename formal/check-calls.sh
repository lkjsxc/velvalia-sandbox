#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
compiler=${VELVALIA_COMPILER:-target/velvalia}
case "$("$lean" --version)" in "Lean (version 4.19.0,"*) ;; *) echo 'expected Lean 4.19.0' >&2; exit 1;; esac
mkdir -p target
tmp=$(mktemp -d "$PWD/target/formal-calls.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"
for module in Scalar Native Input Calls Bundle CallInput CallRules; do
    "$lean" -DwarningAsError=true -o "$tmp/$module.olean" "formal/$module.lean"
done

"$compiler" ir formal/examples/calls.vva -o "$tmp/good.vvair"
# Swap same-type actuals, preserving arity, callee ID and all cleanup.
awk '$0=="@3:35 call 4 1 2 3" {$0="@3:35 call 4 1 3 2"; n++}
     {print} END {if(n!=1)exit 1}' "$tmp/good.vvair" > "$tmp/swapped.vvair"
# Transfer the first parameter out of combine; explicitly drop the old result.
awk '$0=="@2:1 drop 0" {$0="@2:1 drop 5"; d++}
     $0=="@2:1 return 5" {$0="@2:1 return 0"; r++}
     {print} END {if(d!=1 || r!=1)exit 1}' "$tmp/good.vvair" > "$tmp/wrong.vvair"

for variant in good swapped wrong; do
    file="$tmp/$variant.vvair"
    "$compiler" check "$file"
    case "$variant" in good) value=7;; swapped) value=55;; wrong) value=50;; esac
    printf '%s\n' "$value" > "$tmp/expected"
    "$compiler" run "$file" --engine interpreter > "$tmp/interpreter"
    "$compiler" run "$file" > "$tmp/native"
    cmp "$tmp/expected" "$tmp/interpreter"
    cmp "$tmp/expected" "$tmp/native"
    "$lean" --run formal/QuoteIR.lean "$file" "$tmp/Actual.lean" CallRules
    cat >> "$tmp/Actual.lean" <<'LEAN'
open Vva Vva.Calls
def args : List Expr := [.arg 0, .arg 1]
def wanted : Expr := .bin .xor (.bin .and (.arg 0) (.lit 15)) (.arg 1)
LEAN
    case "$variant" in
    good)
        echo 'example : certifies rows 3 [] (.bin .xor (.bin .and (.lit 50) (.lit 15)) (.lit 5)) = true := by decide' >> "$tmp/Actual.lean"
        cat >> "$tmp/Actual.lean" <<'LEAN'
theorem entryForAllWords : ∃ fs, parseProgram rows = some fs ∧ ∀ x y w : Word,
    Returns fs 2 [x, y] w ↔ w = ((x &&& 15) ^^^ y) := by
  obtain ⟨fs, hp, h⟩ := certified_return rows 2 args wanted (by decide)
  exact ⟨fs, hp, fun x y w => by
    simpa [args, wanted, Expr.eval, Bin.eval] using h (fun i => if i = 0 then x else y) w⟩
#print axioms entryForAllWords
LEAN
        ;;
    swapped) echo 'example : certifies rows 2 args (.bin .xor (.bin .and (.arg 1) (.lit 15)) (.arg 0)) = true := by decide' >> "$tmp/Actual.lean";;
    wrong) echo 'example : certifies rows 2 args (.arg 0) = true := by decide' >> "$tmp/Actual.lean";;
    esac
    "$lean" -DwarningAsError=true "$tmp/Actual.lean"
    if [ "$variant" != good ]; then
        echo 'example : certifies rows 2 args wanted = true := by decide' >> "$tmp/Actual.lean"
        if "$lean" -DwarningAsError=true "$tmp/Actual.lean" > "$tmp/refusal" 2>&1; then
            echo "unexpected original contract proof for $variant" >&2; exit 1
        fi
        grep -F "tactic 'decide' proved that the proposition" "$tmp/refusal" >/dev/null
        grep -F 'certifies rows 2 args wanted = true' "$tmp/refusal" >/dev/null
    fi
    echo "ok $variant: kernel contract, production interpreter and native = $value"
done

# A single changed return operand consumes an already dropped local.
sed 's/^@2:1 return 5$/@2:1 return 0/' "$tmp/good.vvair" > "$tmp/dead.vvair"
if "$compiler" check "$tmp/dead.vvair" > "$tmp/refusal" 2>&1; then exit 1; fi
grep -F 'E_MOVE' "$tmp/refusal"
"$lean" --run formal/QuoteIR.lean "$tmp/dead.vvair" "$tmp/Dead.lean" CallRules
cat >> "$tmp/Dead.lean" <<'LEAN'
open Vva Vva.Calls
example : (parseProgram rows).isSome = true := by decide
example : ((parseProgram rows).bind fun fs => run Expr.lit Expr.bin fs fs.length 2 [.arg 0, .arg 1]) = none := by decide
LEAN
"$lean" -DwarningAsError=true "$tmp/Dead.lean"
# Both rows parse; only the call graph check rejects the self edge.
sed 's/^@3:35 call 4 1 2 3$/@3:35 call 4 2 2 3/' "$tmp/good.vvair" > "$tmp/cycle.vvair"
"$compiler" check "$tmp/cycle.vvair"
"$lean" --run formal/QuoteIR.lean "$tmp/cycle.vvair" "$tmp/Cycle.lean" CallRules
cat >> "$tmp/Cycle.lean" <<'LEAN'
open Vva.Calls
example : (parseFunctions rows).isSome = true := by decide
example : ((parseFunctions rows).map closedGraph) = some false := by decide
example : (parseProgram rows).isNone = true := by decide
LEAN
"$lean" -DwarningAsError=true "$tmp/Cycle.lean"

# Ordered consumption detects the second use even though both formals are i64.
sed 's/^@3:35 call 4 1 2 3$/@3:35 call 4 1 2 2/' "$tmp/good.vvair" > "$tmp/duplicate.vvair"
if "$compiler" check "$tmp/duplicate.vvair" > "$tmp/refusal" 2>&1; then exit 1; fi
grep -F 'E_MOVE' "$tmp/refusal"
"$lean" --run formal/QuoteIR.lean "$tmp/duplicate.vvair" "$tmp/Duplicate.lean" CallRules
cat >> "$tmp/Duplicate.lean" <<'LEAN'
open Vva Vva.Calls
example : (parseProgram rows).isSome = true := by decide
example : ((parseProgram rows).bind fun fs => run Expr.lit Expr.bin fs fs.length 2 [.arg 0, .arg 1]) = none := by decide
LEAN
"$lean" -DwarningAsError=true "$tmp/Duplicate.lean"
echo 'ok self edge declined by graph check and duplicate argument declined during consumption'
