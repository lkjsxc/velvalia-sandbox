#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
compiler=${VELVALIA_COMPILER:-target/velvalia}
sh formal/check-safety.sh
mkdir -p target
tmp=$(mktemp -d "$PWD/target/formal-pairs.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"

for module in Scalar Native Input; do
    "$lean" -DwarningAsError=true -o "$tmp/$module.olean" "formal/$module.lean"
done
"$lean" -DwarningAsError=true formal/NativeControls.lean

project() { "$lean" -DwarningAsError=true --run formal/Project.lean "$@"; }
expect_false_proof() {
    if "$lean" -DwarningAsError=true "$1" >"$tmp/diagnostic" 2>&1; then
        echo "unexpected proof: $2" >&2; exit 1
    fi
    grep -F "tactic 'decide' proved that the proposition" "$tmp/diagnostic" >/dev/null
    grep -F "$2" "$tmp/diagnostic" >/dev/null
}
expect_refusal() {
    if "$compiler" check "$1" >"$tmp/refusal" 2>&1; then
        echo "unexpected production acceptance: $1" >&2; exit 1
    fi
    grep -F "$2" "$tmp/refusal"
    project entry "$1" "$tmp/Unsafe.lean"
    cat >> "$tmp/Unsafe.lean" <<'EOF'
example : (parseEntry entryText).isSome = true := by decide
example : acceptedText entryText = false := by decide
EOF
    "$lean" -DwarningAsError=true "$tmp/Unsafe.lean"
}

for name in literal mixed reuse wide; do
    case "$name" in
        literal) expected=42 ;;
        mixed) expected=47 ;;
        reuse) expected=210 ;;
        wide) expected=1152921504606846976 ;;
    esac
    base="$tmp/$name"
    "$compiler" ir "formal/examples/$name.vva" -o "$base.vvair"
    "$compiler" check "$base.vvair"
    "$compiler" build "$base.vvair" -o "$base.elf"
    "$compiler" run "$base.vvair" >"$base.native"
    "$compiler" run "$base.vvair" --engine interpreter >"$base.interpreter"
    printf '%s\n' "$expected" > "$base.expected"
    cmp "$base.expected" "$base.native"
    cmp "$base.native" "$base.interpreter"
    project pair "$base.vvair" "$base.elf" "$tmp/Witness.lean"
    printf '%s\n' "example : ((parseEntry entryText).bind fun ⟨_, p⟩ => denote p) = some ($expected : Word) := by decide" >> "$tmp/Witness.lean"
    "$lean" -DwarningAsError=true "$tmp/Witness.lean"
    echo "ok $name: IR, ELF, native and interpreter = $expected"
done

# These are complete compiler-produced bundles with only the probe changed.
awk '/^fn / {p=($0=="fn \"probe\" 0 3")}
     p && / return 0$/ {
       print "@1:1 read 1 move 0"; print "@1:1 return 1"; n++; next
     }
     {print}
     p && /^local / {print "local \"moved\" 3 let"}
     END {if(n!=1)exit 1}' "$tmp/literal.vvair" > "$tmp/move.vvair"
"$compiler" check "$tmp/move.vvair"
"$compiler" run "$tmp/move.vvair" > "$tmp/move.native"
"$compiler" run "$tmp/move.vvair" --engine interpreter > "$tmp/move.interpreter"
cmp "$tmp/literal.expected" "$tmp/move.native"
cmp "$tmp/move.native" "$tmp/move.interpreter"
project entry "$tmp/move.vvair" "$tmp/Move.lean"
echo 'example : acceptedText entryText = true := by decide' >> "$tmp/Move.lean"
"$lean" -DwarningAsError=true "$tmp/Move.lean"

awk '/^fn / {p=($0=="fn \"probe\" 0 3")}
     p && / return 1$/ {sub(/1$/,0); n++}
     {print} END {if(n!=1)exit 1}' "$tmp/move.vvair" > "$tmp/moved.vvair"
expect_refusal "$tmp/moved.vvair" 'is uninitialized or moved on a reachable path'
grep -F 'E_MOVE' "$tmp/refusal" >/dev/null

awk '/^fn / {p=($0=="fn \"probe\" 0 3")}
     p && / drop 3$/ {n++; next}
     {print} END {if(n!=1)exit 1}' "$tmp/mixed.vvair" > "$tmp/leftover.vvair"
expect_refusal "$tmp/leftover.vvair" 'E_IR return leaves a value without an explicit drop'

project mutate "$tmp/mixed.elf" "$tmp/wrong.elf"
project pair "$tmp/mixed.vvair" "$tmp/wrong.elf" "$tmp/Wrong.lean"
# Establish an in-fragment value-changing translation, then require the
# false positive claim to fail for its intended reason.
sed '/^theorem acceptedPair/,$d' "$tmp/Wrong.lean" > "$tmp/Different.lean"
cat >> "$tmp/Different.lean" <<'EOF'
example : ((parseEntry entryText).bind fun ⟨_, p⟩ => denote p) = some 47 := by decide
example : (X86.decode regionBytes).bind X86.predict = some 1 := by decide
example : validatesText entryText regionBytes = false := by decide
EOF
"$lean" -DwarningAsError=true "$tmp/Different.lean"
expect_false_proof "$tmp/Wrong.lean" 'validatesText entryText regionBytes = true'
echo 'ok wrong lowering: decoded XOR-to-AND mutant returns 1, IR returns 47; equality proof rejected'

project pair "$tmp/mixed.vvair" "$tmp/literal.elf" "$tmp/Swapped.lean"
expect_false_proof "$tmp/Swapped.lean" 'validatesText entryText regionBytes = true'

# Shift the low byte of ELF e_entry by one in this compiler's aligned image.
# The identical arithmetic body is still present; its dispatch binding must fail.
cp "$tmp/mixed.elf" "$tmp/shifted.elf"
printf '\001' | dd of="$tmp/shifted.elf" bs=1 seek=24 count=1 conv=notrunc status=none
if project pair "$tmp/mixed.vvair" "$tmp/shifted.elf" "$tmp/Shifted.lean" > "$tmp/location" 2>&1; then
    echo "unexpected acceptance of shifted ELF entry" >&2; exit 1
fi
grep -F 'unrecognized entry dispatch' "$tmp/location" >/dev/null
echo 'ok swapped IR/ELF pair and shifted ELF entry refused'

sh formal/check-calls.sh
sh formal/check-lending.sh

# The checked package rule carries its own decoded controls and axiom audit.
bash formal/check-package-rule.sh
