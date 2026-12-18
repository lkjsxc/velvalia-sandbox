#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
compiler=${VELVALIA_COMPILER:-target/velvalia}
case "$("$lean" --version)" in "Lean (version 4.19.0,"*) ;; *) echo 'expected Lean 4.19.0' >&2; exit 1;; esac
mkdir -p target
tmp=$(mktemp -d "$PWD/target/sealed-invariants.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"

# Fail on an unexpected axiom, including sorryAx or a native decision oracle.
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

src=formal/examples/sealed/even-invariant.vva
for scenario in old-read good-read broken-read broken-unread old-overflow good-overflow deferred-overflow; do
    case $scenario in
        old-*) sed -e 's/half: i64, spare: i64/value: i64/' -e 's/{ half, spare: /{ value: /' \
            -e 's/s.half + s.half/s.value/' -e 's/s.spare/s.value/' "$src" > "$tmp/provider.vva"; owner=old;;
        good-*) cp "$src" "$tmp/provider.vva"; owner=good;;
        broken-*) sed 's/{ half, spare: /{ half: 9223372036854775807i64, spare: /' "$src" > "$tmp/provider.vva"; owner=broken;;
        deferred-*) sed 's/spare: half + half/spare: 0i64/' "$src" > "$tmp/provider.vva"; owner=deferred;;
    esac
    case $scenario in
        *-overflow) sed -e 's/let s = Even::make(21i64)/let _s = Even::make(9223372036854775807i64)/' \
            -e 's/^    Even::read(\&s)$/    1i64/' "$tmp/provider.vva" > "$tmp/input.vva";;
        *-unread) sed -e 's/let s = Even::make/let _s = Even::make/' -e 's/^    Even::read(\&s)$/    1i64/' \
            "$tmp/provider.vva" > "$tmp/input.vva";;
        *) cp "$tmp/provider.vva" "$tmp/input.vva";;
    esac
    case $scenario in
        broken-read) expected=overflow; site=$(awk '/^pub fn read/{print NR; exit}' "$tmp/input.vva");;
        old-overflow|good-overflow) expected=overflow; site=$(awk '/^    Even \{/{print NR}' "$tmp/input.vva");;
        deferred-overflow|broken-unread) expected=1;;
        *) expected=42;;
    esac
    "$compiler" ir "$tmp/input.vva" --no-store -o "$tmp/program.vvair"
    "$compiler" check "$tmp/program.vvair" --no-store
    for engine in native interpreter; do
        if "$compiler" run "$tmp/program.vvair" --engine "$engine" --no-store >"$tmp/out" 2>"$tmp/err"; then status=0; else status=$?; fi
        if [ "$expected" = overflow ]; then
            test "$status" = 1 && test ! -s "$tmp/out" && grep -Fq "input.vva:$site: R0001 integer overflow" "$tmp/err" || {
                cat "$tmp/out" "$tmp/err"; exit 1;
            }
        else
            test "$status" = 0 || { cat "$tmp/err"; exit 1; }
            printf '%s\n' "$expected" > "$tmp/expected"
            cmp "$tmp/expected" "$tmp/out"
        fi
    done
    proof="$tmp/Actual.lean"
    "$lean" --run formal/QuoteIR.lean "$tmp/program.vvair" "$proof" InvariantEvenInput
    cat >> "$proof" <<'LEAN'
open Vva Vva.Sealed Vva.Sealed.Invariant.EvenIR
namespace Actual
def file : File := (parse rows).get (by decide)
theorem decoded : parse rows = some file := rfl
LEAN
    echo "theorem body : file.owner = $owner := by decide" >> "$proof"
    case $owner in
        old|good)
            cat >> "$proof" <<LEAN
theorem admitted : Invariant.Linked edge edge file.owner.provider Even.contract file.client := by
  rw [body]; exact install $owner ${owner}Valid (by decide)
#print axioms admitted
LEAN
            ;;
        broken|deferred)
            cat >> "$proof" <<LEAN
theorem refused : ¬ Invariant.Linked edge edge file.owner.provider Even.contract file.client := by
  rw [body]
  intro link
LEAN
            case $owner in
                broken) echo '  exact brokenRefused link.evidence' >> "$proof";;
                deferred) echo '  exact deferredRefused _ _ link.evidence' >> "$proof";;
            esac
            echo '#print axioms refused' >> "$proof";;
    esac
    if [ "$scenario" = good-read ]; then
        cat >> "$proof" <<'LEAN'
theorem dropped : ¬ Invariant.Linked edge edge
    {file.owner.provider with valid := fun _ => True} Even.contract file.client := by
  rw [body]
  exact fun link => unrestrictedRefused _ link.evidence
#print axioms dropped
LEAN
    fi
    case $expected in overflow) value=none;; *) value="some $expected";; esac
    echo "theorem observed : run file.owner.provider.body false [] [] file.client = ([], $value) := by decide" >> "$proof"
    echo '#print axioms observed' >> "$proof"
    echo 'end Actual' >> "$proof"
    check_lean "$proof"
    echo "$scenario: decoded provider and client checked, native/interpreter $expected"
done
