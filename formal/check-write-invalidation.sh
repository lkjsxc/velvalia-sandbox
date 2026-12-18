#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
lean=$(command -v "${LEAN:-lean}")
compiler=$(realpath "${VELVALIA_COMPILER:-target/velvalia}")
mkdir -p target
out=$(mktemp -d "$PWD/target/formal-write-invalidation.XXXXXX")
printf 'Write invalidation proof output %s\n' "$out"
export LEAN_PATH="$out/lean"
mkdir "$LEAN_PATH"

for model in Scalar Native Input Bundle SplitPartitions SpatialPaths StructuredControl VecFieldLoan VecFieldBinding WriteInvalidation; do
    "$lean" -DwarningAsError=true -o "$LEAN_PATH/$model.olean" "formal/$model.lean"
done

source=formal/write-invalidation/controls.vva
"$compiler" ir "$source" --no-store --no-opt -o "$out/Original.vvair"
test "$(grep -Fxc '@41:5 call 5 2 4' "$out/Original.vvair")" -eq 1
sed 's/^@41:5 call 5 2 4$/@41:5 call 5 3 4/' "$out/Original.vvair" > "$out/Redirected.vvair"
: > "$out/WriteIR.lean"
printf '91094\n' > "$out/expected"
for label in Original Redirected; do
    ir="$out/$label.vvair"
    "$compiler" check "$ir" --no-store
    "$compiler" build "$ir" --no-store --no-opt -o "$out/$label.elf"
    for engine in native interpreter; do
        "$compiler" run "$ir" --no-store --no-opt --engine "$engine" > "$out/$label.$engine"
        cmp "$out/expected" "$out/$label.$engine"
    done
    "$lean" --run formal/QuoteIR.lean "$ir" "$out/$label.lean" Init "$label"
    sed -n '/^namespace /,$p' "$out/$label.lean" >> "$out/WriteIR.lean"
done
sha256sum "$compiler" "$source" "$out/"*.vvair "$out/"*.elf > "$out/sha256.txt"

"$lean" -DwarningAsError=true -o "$LEAN_PATH/WriteIR.olean" "$out/WriteIR.lean"
"$lean" -DwarningAsError=true -o "$LEAN_PATH/WriteBindings.olean" formal/write-invalidation/Bindings.lean
{
    printf 'import WriteBindings\n'
    awk '/^namespace / {name=$2}
        /^theorem / {sub(/:$/, "", $2); print "#print axioms " name "." $2}' \
        formal/WriteInvalidation.lean formal/write-invalidation/Bindings.lean
} > "$out/Audit.lean"
"$lean" -DwarningAsError=true "$out/Audit.lean" | tee "$out/axioms.log"
[[ $(grep -c '^#print axioms ' "$out/Audit.lean") == $(wc -l < "$out/axioms.log") ]]
awk -f formal/check-axiom-log.awk "$out/axioms.log"
printf 'ok write invalidation model and IR controls (%s)\n' "$out"
