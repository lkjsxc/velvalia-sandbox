#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
compiler=${VELVALIA_COMPILER:-target/velvalia}
case "$("$lean" --version)" in "Lean (version 4.19.0,"*) ;; *) echo 'expected Lean 4.19.0' >&2; exit 1;; esac
mkdir -p target
tmp=$(mktemp -d "$PWD/target/formal-checked-arith.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"

check_lean() {
    "$lean" -DwarningAsError=true "$@" > "$tmp/lean.log" || { cat "$tmp/lean.log"; return 1; }
    cat "$tmp/lean.log"
    awk '/depends on axioms:/ {
        sub(/^.*depends on axioms: /,"")
        gsub(/\[|\]|,/, " ")
        for (i=1; i<=NF; ++i) if ($i != "propext" && $i != "Quot.sound") exit 1
    }' "$tmp/lean.log"
}
for module in Scalar Native Input Calls Bundle CallInput CallRules SealedOwners SealedEven \
        SealedInvariants InvariantEven InvariantEvenInput; do
    check_lean -o "$tmp/$module.olean" "formal/$module.lean"
done

emit_and_run() {
    "$compiler" ir "$tmp/input.vva" --no-store -o "$tmp/program.vvair"
    "$compiler" check "$tmp/program.vvair" --no-store
    for engine in native interpreter; do
        if "$compiler" run "$tmp/program.vvair" --engine "$engine" --no-store >"$tmp/out" 2>"$tmp/err"; then status=0; else status=$?; fi
        case "$expected" in
            overflow|zero)
                case "$expected" in
                    overflow) diagnostic='R0001 integer overflow';;
                    zero) diagnostic='R0002 division by zero';;
                esac
                printf '%s:%s: %s\n' "$tmp/input.vva" "$site" "$diagnostic" > "$tmp/expected"
                test "$status" = 1 && test ! -s "$tmp/out" && cmp "$tmp/expected" "$tmp/err" || {
                    cat "$tmp/out" "$tmp/err"; exit 1;
                };;
            *)
                test "$status" = 0 && test ! -s "$tmp/err" || { cat "$tmp/err"; exit 1; }
                printf '%s\n' "$expected" > "$tmp/expected"
                cmp "$tmp/expected" "$tmp/out";;
        esac
    done
}

scalar_case() {
    label=$1; call=$2; expression=$3; expected=$4; outcome=$5; site=$6
    cat > "$tmp/input.vva" <<'VVA'
pub fn twice(x: i64) -> i64 { x + x }
pub fn discard_row(x: i64) -> i64 { let _checked = x + x; 7i64 }
pub fn discard_call(x: i64) -> i64 { let _checked = twice(x); 7i64 }
pub fn sub(x: i64, y: i64) -> i64 { x - y }
pub fn mul(x: i64, y: i64) -> i64 { x * y }
pub fn div(x: i64, y: i64) -> i64 { x / y }
pub fn rem(x: i64, y: i64) -> i64 { x % y }
pub fn neg(x: i64) -> i64 { -x }
pub fn discard_div(x: i64, y: i64) -> i64 { let _checked = x / y; 7i64 }
pub fn first(x: i64, y: i64) -> i64 {
    let _a = x + x;
    let _b = x / y;
    7i64
}
pub fn reverse(x: i64, y: i64) -> i64 {
    let _b = x / y;
    let _a = x + x;
    7i64
}
VVA
    printf 'pub fn probe() -> i64 { %s }\n' "$call" >> "$tmp/input.vva"
    emit_and_run
    proof="$tmp/Actual.lean"
    "$lean" --run formal/QuoteIR.lean "$tmp/program.vvair" "$proof" CallRules
    cat >> "$proof" <<'LEAN'
open Vva Vva.Calls
def fs : List Function := (parseProgram rows).get (by decide)
-- The sites are asserted independently, not recovered from the candidate expression.
def twiceSite : RowSite := ⟨0, 2, "@1:31"⟩
def discardSite : RowSite := ⟨1, 2, "@2:52"⟩
def subSite : RowSite := ⟨3, 2, "@4:37"⟩
def mulSite : RowSite := ⟨4, 2, "@5:37"⟩
def divSite : RowSite := ⟨5, 2, "@6:37"⟩
def remSite : RowSite := ⟨6, 2, "@7:37"⟩
def negSite : RowSite := ⟨7, 1, "@8:29"⟩
def discardDivSite : RowSite := ⟨8, 2, "@9:60"⟩
def firstAdd : RowSite := ⟨9, 2, "@11:14"⟩
def firstDiv : RowSite := ⟨9, 6, "@12:14"⟩
def reverseDiv : RowSite := ⟨10, 2, "@16:14"⟩
def reverseAdd : RowSite := ⟨10, 6, "@17:14"⟩
def doubleAt (s : RowSite) (x : CheckedExpr) := CheckedExpr.checked s .add x x
def firstExpr (x y : CheckedExpr) : CheckedExpr :=
  .seq (doubleAt firstAdd x) (.seq (.checked firstDiv .div x y) (.lit 7))
def reverseExpr (x y : CheckedExpr) : CheckedExpr :=
  .seq (.checked reverseDiv .div x y) (.seq (doubleAt reverseAdd x) (.lit 7))
LEAN
    # Kernel checks for the universal expression shape and label/order mutations.
    if [ "$label" = add-high ]; then
        cat >> "$proof" <<'LEAN'
def doubled : CheckedExpr := doubleAt twiceSite (.arg 0)
example : certifiesChecked rows 0 [.arg 0] doubled = true := by decide
example : certifiesChecked rows 1 [.arg 0] (.seq (doubleAt discardSite (.arg 0)) (.lit 7)) = true := by decide
example : certifiesChecked rows 2 [.arg 0] (.seq doubled (.lit 7)) = true := by decide
example : certifiesChecked rows 3 [.arg 0, .arg 1] (.checked subSite .sub (.arg 0) (.arg 1)) = true := by decide
example : certifiesChecked rows 4 [.arg 0, .arg 1] (.checked mulSite .mul (.arg 0) (.arg 1)) = true := by decide
example : certifiesChecked rows 5 [.arg 0, .arg 1] (.checked divSite .div (.arg 0) (.arg 1)) = true := by decide
example : certifiesChecked rows 6 [.arg 0, .arg 1] (.checked remSite .rem (.arg 0) (.arg 1)) = true := by decide
example : certifiesChecked rows 7 [.arg 0] (.checked negSite .sub (.lit 0) (.arg 0)) = true := by decide
example : certifiesChecked rows 8 [.arg 0, .arg 1] (.seq (.checked discardDivSite .div (.arg 0) (.arg 1)) (.lit 7)) = true := by decide
example : certifiesChecked rows 9 [.arg 0, .arg 1] (firstExpr (.arg 0) (.arg 1)) = true := by decide
example : certifiesChecked rows 10 [.arg 0, .arg 1] (reverseExpr (.arg 0) (.arg 1)) = true := by decide
-- Neither a wrapped boundary value nor a dropped trap can be certified as total.
example : certifiesChecked rows 0 [.lit 0x4000000000000000] (.lit 0x8000000000000000) = false := by decide
example : certifies rows 0 [.lit 0x4000000000000000] (.lit 0x8000000000000000) = false := by decide
example : certifiesChecked rows 1 [.arg 0] (.lit 7) = false := by decide
example : certifiesChecked rows 2 [.arg 0] (.lit 7) = false := by decide
example : certifiesChecked rows 8 [.arg 0, .arg 1] (.lit 7) = false := by decide
-- A source token alone is not the identity of a row, nor is the ordinal alone.
example : certifiesChecked rows 0 [.arg 0] (doubleAt ⟨0,3,"@1:31"⟩ (.arg 0)) = false := by decide
example : certifiesChecked rows 0 [.arg 0] (doubleAt ⟨0,2,"@1:32"⟩ (.arg 0)) = false := by decide
example : certifiesChecked rows 0 [.arg 0] (doubleAt ⟨1,2,"@1:31"⟩ (.arg 0)) = false := by decide
example : TrapKind.overflow.code = 1 ∧ TrapKind.zeroDivisor.code = 2 := by decide
LEAN
    fi
    case "$label" in
        first-both)
            cat >> "$proof" <<'LEAN'
def wrong : CheckedExpr := .seq (.checked firstDiv .div (.lit 0x4000000000000000) (.lit 0))
  (.seq (doubleAt firstAdd (.lit 0x4000000000000000)) (.lit 7))
example : wrong.eval (fun _ => .ok 0) = .error ⟨firstDiv, .zeroDivisor⟩ := by decide
example : certifiesChecked rows 11 [] wrong = false := by decide
LEAN
            ;;
        reverse-both)
            cat >> "$proof" <<'LEAN'
def wrong : CheckedExpr := .seq (doubleAt reverseAdd (.lit 0x4000000000000000))
  (.seq (.checked reverseDiv .div (.lit 0x4000000000000000) (.lit 0)) (.lit 7))
example : wrong.eval (fun _ => .ok 0) = .error ⟨reverseAdd, .overflow⟩ := by decide
example : certifiesChecked rows 11 [] wrong = false := by decide
LEAN
            ;;
    esac
    printf 'def wanted : CheckedExpr := %s\n' "$expression" >> "$proof"
    printf 'theorem observed : runStrict fs fs.length 11 [] = some (%s) := by\n' "$outcome" >> "$proof"
    cat >> "$proof" <<'LEAN'
  obtain ⟨parsed, hp, result⟩ := certified_located_result rows 11 [] wanted (by decide)
  have same : parsed = fs := Option.some.inj (hp.symm.trans (by rfl))
  subst parsed
  have h := result (fun _ => 0)
  change runStrict fs fs.length 11 [] = some (wanted.eval (fun _ => .ok 0)) at h
  rw [h]
  decide
#print axioms observed
LEAN
    check_lean "$proof"
    echo "$label: located certificate and native/interpreter $expected"
}

scalar_case add-high 'twice(4611686018427387903i64)'     'doubleAt twiceSite (.lit 0x3fffffffffffffff)' 9223372036854775806 '.ok 0x7ffffffffffffffe' 1
scalar_case add-high-overflow 'twice(4611686018427387904i64)'     'doubleAt twiceSite (.lit 0x4000000000000000)' overflow '.error ⟨twiceSite, .overflow⟩' 1
scalar_case add-low 'twice(-4611686018427387904i64)'     'doubleAt twiceSite (.lit 0xc000000000000000)' -9223372036854775808 '.ok 0x8000000000000000' 1
scalar_case add-low-overflow 'twice(-4611686018427387905i64)'     'doubleAt twiceSite (.lit 0xbfffffffffffffff)' overflow '.error ⟨twiceSite, .overflow⟩' 1
scalar_case discard-row 'discard_row(4611686018427387904i64)'     '.seq (doubleAt discardSite (.lit 0x4000000000000000)) (.lit 7)' overflow '.error ⟨discardSite, .overflow⟩' 2
scalar_case discard-call 'discard_call(4611686018427387904i64)'     '.seq (doubleAt twiceSite (.lit 0x4000000000000000)) (.lit 7)' overflow '.error ⟨twiceSite, .overflow⟩' 1
scalar_case sub 'sub(5i64, 2i64)' '.checked subSite .sub (.lit 5) (.lit 2)' 3 '.ok 3' 4
scalar_case sub-overflow 'sub(-9223372036854775808i64, 1i64)'     '.checked subSite .sub (.lit 0x8000000000000000) (.lit 1)' overflow '.error ⟨subSite, .overflow⟩' 4
scalar_case mul 'mul(-3i64, 4i64)' '.checked mulSite .mul (.lit 0xfffffffffffffffd) (.lit 4)' -12 '.ok 0xfffffffffffffff4' 5
scalar_case mul-overflow 'mul(9223372036854775807i64, 2i64)'     '.checked mulSite .mul (.lit 0x7fffffffffffffff) (.lit 2)' overflow '.error ⟨mulSite, .overflow⟩' 5

scalar_case div-zero 'div(7i64, 0i64)' '.checked divSite .div (.lit 7) (.lit 0)' zero '.error ⟨divSite, .zeroDivisor⟩' 6
scalar_case rem-zero 'rem(7i64, 0i64)' '.checked remSite .rem (.lit 7) (.lit 0)' zero '.error ⟨remSite, .zeroDivisor⟩' 7
scalar_case div-min 'div(-9223372036854775808i64, -1i64)'     '.checked divSite .div (.lit 0x8000000000000000) (.lit 0xffffffffffffffff)' overflow '.error ⟨divSite, .overflow⟩' 6
scalar_case rem-min 'rem(-9223372036854775808i64, -1i64)'     '.checked remSite .rem (.lit 0x8000000000000000) (.lit 0xffffffffffffffff)' overflow '.error ⟨remSite, .overflow⟩' 7
scalar_case div-near 'div(-9223372036854775807i64, -1i64)'     '.checked divSite .div (.lit 0x8000000000000001) (.lit 0xffffffffffffffff)' 9223372036854775807 '.ok 0x7fffffffffffffff' 6
scalar_case rem-near 'rem(-9223372036854775807i64, -1i64)'     '.checked remSite .rem (.lit 0x8000000000000001) (.lit 0xffffffffffffffff)' 0 '.ok 0' 7
scalar_case div-negative 'div(-7i64, 3i64)' '.checked divSite .div (.lit 0xfffffffffffffff9) (.lit 3)' -2 '.ok 0xfffffffffffffffe' 6
scalar_case rem-negative 'rem(-7i64, 3i64)' '.checked remSite .rem (.lit 0xfffffffffffffff9) (.lit 3)' -1 '.ok 0xffffffffffffffff' 7
scalar_case div-negative-divisor 'div(7i64, -3i64)' '.checked divSite .div (.lit 7) (.lit 0xfffffffffffffffd)' -2 '.ok 0xfffffffffffffffe' 6
scalar_case rem-negative-divisor 'rem(7i64, -3i64)' '.checked remSite .rem (.lit 7) (.lit 0xfffffffffffffffd)' 1 '.ok 1' 7
scalar_case neg-min 'neg(-9223372036854775808i64)' '.checked negSite .sub (.lit 0) (.lit 0x8000000000000000)' overflow '.error ⟨negSite, .overflow⟩' 8
scalar_case neg-normal 'neg(5i64)' '.checked negSite .sub (.lit 0) (.lit 5)' -5 '.ok 0xfffffffffffffffb' 8
scalar_case discard-div 'discard_div(7i64, 0i64)' '.seq (.checked discardDivSite .div (.lit 7) (.lit 0)) (.lit 7)' zero '.error ⟨discardDivSite, .zeroDivisor⟩' 9
scalar_case discard-div-normal 'discard_div(7i64, 3i64)' '.seq (.checked discardDivSite .div (.lit 7) (.lit 3)) (.lit 7)' 7 '.ok 7' 9

# Both rows can fail. The swapped source order changes which operation is
# observed first; passing-prefix twins expose each otherwise masked failure.
scalar_case first-both 'first(4611686018427387904i64, 0i64)'     'firstExpr (.lit 0x4000000000000000) (.lit 0)' overflow '.error ⟨firstAdd, .overflow⟩' 11
scalar_case reverse-both 'reverse(4611686018427387904i64, 0i64)'     'reverseExpr (.lit 0x4000000000000000) (.lit 0)' zero '.error ⟨reverseDiv, .zeroDivisor⟩' 16
scalar_case first-later 'first(1i64, 0i64)'     'firstExpr (.lit 1) (.lit 0)' zero '.error ⟨firstDiv, .zeroDivisor⟩' 12
scalar_case reverse-later 'reverse(4611686018427387904i64, 1i64)'     'reverseExpr (.lit 0x4000000000000000) (.lit 1)' overflow '.error ⟨reverseAdd, .overflow⟩' 17
scalar_case first-normal 'first(8i64, 2i64)' 'firstExpr (.lit 8) (.lit 2)' 7 '.ok 7' 11
scalar_case reverse-normal 'reverse(8i64, 2i64)' 'reverseExpr (.lit 8) (.lit 2)' 7 '.ok 7' 16

# Re-quote the complete Even provider and client at the signed doubling boundaries.
src=formal/examples/sealed/even-invariant.vva
for owner in old good; do
    case $owner in
        old) sed -e 's/half: i64, spare: i64/value: i64/' -e 's/{ half, spare: /{ value: /' \
            -e 's/s.half + s.half/s.value/' -e 's/s.spare/s.value/' "$src" > "$tmp/provider.vva";;
        good) cp "$src" "$tmp/provider.vva";;
    esac
    for boundary in high high-overflow low low-overflow; do
        case $boundary in
            high) input=4611686018427387903; expected=9223372036854775806; outcome='some 0x7ffffffffffffffe';;
            high-overflow) input=4611686018427387904; expected=overflow; outcome=none;;
            low) input=-4611686018427387904; expected=-9223372036854775808; outcome='some 0x8000000000000000';;
            low-overflow) input=-4611686018427387905; expected=overflow; outcome=none;;
        esac
        sed "s/make(21i64)/make(${input}i64)/" "$tmp/provider.vva" > "$tmp/input.vva"
        site=$(awk '/^    Even \{/{print NR}' "$tmp/input.vva")
        emit_and_run
        proof="$tmp/Actual.lean"
        "$lean" --run formal/QuoteIR.lean "$tmp/program.vvair" "$proof" InvariantEvenInput
        cat >> "$proof" <<'LEAN'
open Vva Vva.Sealed Vva.Sealed.Invariant.EvenIR
def file : File := (parse rows).get (by decide)
LEAN
        printf 'theorem body : file.owner = %s := by decide\n' "$owner" >> "$proof"
        printf 'theorem admitted : Invariant.Linked edge edge file.owner.provider Even.contract file.client := by\n  rw [body]; exact install %s %sValid (by decide)\n' "$owner" "$owner" >> "$proof"
        printf 'theorem observed : run file.owner.provider.body false [] [] file.client = ([], %s) := by decide\n' "$outcome" >> "$proof"
        printf '#print axioms admitted\n#print axioms observed\n' >> "$proof"
        check_lean "$proof"
        echo "Even $owner-$boundary: decoded provider and client checked, native/interpreter $expected"
    done
done
