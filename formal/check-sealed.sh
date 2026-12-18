#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
compiler=${VELVALIA_COMPILER:-target/velvalia}
case "$("$lean" --version)" in "Lean (version 4.19.0,"*) ;; *) echo 'expected Lean 4.19.0' >&2; exit 1;; esac
mkdir -p target
tmp=$(mktemp -d "$PWD/target/formal-sealed.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"

for module in Scalar Native Input Calls Bundle CallInput CallRules SealedOwners SealAccess SealedEven SealedSnapshot; do
    "$lean" -DwarningAsError=true -o "$tmp/$module.olean" "formal/$module.lean"
done

src=formal/examples/sealed/snapshot.vva
for version in old good split stale-model changed-open; do
    case $version in
        old) sed -e 's/q \^ 15i64/q/g' -e 's/word: 61i64/word: 50i64/' "$src" > "$tmp/input.vva";;
        stale-model) sed '/^fn decode(/s/q \^ 15i64/q/' "$src" > "$tmp/input.vva";;
        changed-open) sed 's/word: 61i64/word: 60i64/' "$src" > "$tmp/input.vva";;
        good) cp "$src" "$tmp/input.vva";;
        split) sed '/^fn right(/s/q \^ 15i64/q/' "$src" > "$tmp/input.vva";;
    esac
    "$compiler" ir "$tmp/input.vva" --no-store -o "$tmp/program.vvair"
    "$compiler" check "$tmp/program.vvair" --no-store
    "$compiler" run "$tmp/program.vvair" --engine interpreter --no-store > "$tmp/interpreted"
    "$compiler" run "$tmp/program.vvair" --no-store > "$tmp/native"
    case $version in split) expected=15;; *) expected=0;; esac
    printf '%s\n' "$expected" > "$tmp/expected"
    cmp "$tmp/expected" "$tmp/native"
    cmp "$tmp/expected" "$tmp/interpreted"
    "$lean" --run formal/QuoteIR.lean "$tmp/program.vvair" "$tmp/Actual.lean" SealedSnapshot
    cat >> "$tmp/Actual.lean" <<'LEAN'
open Vva Vva.Sealed Vva.Sealed.Snapshot
def witness : File := (parse rows).get (by decide)
example : parse rows = some witness := rfl
LEAN
    case $version in
      old|good)
        case $version in old) e=variableWord;; good) e=inverted;; esac
        printf 'theorem actualLink : Linked edge edge witness.package laws client :=\n  publish witness (by rfl) %s (by decide)\n' "$e" >> "$tmp/Actual.lean"
        cat >> "$tmp/Actual.lean" <<'LEAN'
example : run witness.package.body false [] [] client = ([50,50], some 0) := by decide
example : run witness.package.body true [] [] client = ([50,50], some 0) := by
  rw [linkLawPreservation actualLink]; decide
#print axioms actualLink
LEAN
        ;;
      stale-model)
        cat >> "$tmp/Actual.lean" <<'LEAN'
example : run witness.package.body false [] [] client = ([50,50], some 0) := by decide
theorem rejected : ¬ Linked edge edge witness.package laws client := by
  intro link
  have h := link.evidence.read Side.left ⟨0⟩
  exact (by decide : witness.package.body.read .left ⟨0⟩ ≠ some (witness.package.model ⟨0⟩)) h
#print axioms rejected
LEAN
        ;;
      changed-open)
        cat >> "$tmp/Actual.lean" <<'LEAN'
example : run witness.package.body false [] [] client = ([51,51], some 0) := by decide
theorem rejected : ¬ Linked edge edge witness.package laws client := by
  intro link
  exact (by decide : (witness.package.body.make 0).map witness.package.model ≠ (laws surface).make 0)
    (link.evidence.make 0)
#print axioms rejected
LEAN
        ;;
      split)
        cat >> "$tmp/Actual.lean" <<'LEAN'
example : replay witness inverted = false := by decide
example : run witness.package.body false [] [] client = ([50,61], some 15) := by decide
theorem rejected : ¬ Linked edge edge witness.package laws client := by
  intro link
  exact noCommonModel witness (by decide) ⟨_, link.evidence⟩
#print axioms rejected
LEAN
        ;;
    esac
    "$lean" -DwarningAsError=true "$tmp/Actual.lean"
    echo "$version: native/interpreter XOR $expected; sealed Snapshot witness checked"
done
