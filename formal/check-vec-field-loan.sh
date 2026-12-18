#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
lean=$(command -v "${LEAN:-lean}")
compiler=$(realpath "${VELVALIA_COMPILER:-target/velvalia}")
mkdir -p target
out=$(mktemp -d "$PWD/target/formal-vec-field-loan.XXXXXX")
printf 'Vec field loan proof output %s\n' "$out"
export LEAN_PATH="$out/lean"
mkdir "$LEAN_PATH"

for model in Scalar Native Input Bundle SplitPartitions SpatialPaths StructuredControl VecFieldLoan VecFieldBinding ControlMap; do
    "$lean" -DwarningAsError=true -o "$LEAN_PATH/$model.olean" "formal/$model.lean"
done

fixture=tests/fixtures/linear-sealed/payload-push.vvair
cp "$fixture" "$out/Push.vvair"
"$compiler" check "$out/Push.vvair" --no-store
"$compiler" build "$out/Push.vvair" -o "$out/push.elf" --no-store
"$compiler" run "$out/Push.vvair" --engine native --no-store > "$out/native.out"
"$compiler" run "$out/Push.vvair" --engine interpreter --no-store > "$out/interpreter.out"
printf '42\n' > "$out/expected.out"
cmp "$out/expected.out" "$out/native.out"
cmp "$out/expected.out" "$out/interpreter.out"
sha256sum "$compiler" "$out/Push.vvair" "$out/push.elf" > "$out/sha256.txt"

# Reproduce the five raw controls in tools/linear-sealed-test.sh.
sed -e 's/^@21:9 .*/@21:9 intrinsic 7 "replace" 2 8/' \
    -e 's/^@23:5 .*/@23:5 drop 7\n@23:6 unit 3/' "$fixture" > "$out/Replace.vvair"
sed -e 's/^@21:9 .*/@21:9 intrinsic 3 "vec_push" 5 1/' \
    -e 's/^@22:5 .*/@22:5 intrinsic 7 "replace" 2 8/' \
    -e 's/^@23:5 .*/@23:5 drop 7/' "$fixture" > "$out/WrongReceiver.vvair"
sed 's/^@21:9 .*/@21:9 call 3 1 2 1/' "$fixture" > "$out/Forward.vvair"
sed '/^@21:9 /c\
@21:8 if 6\n@21:9 intrinsic 3 "vec_push" 2 1\n@21:10 else\n@21:11 drop 2\n@21:12 unit 3\n@21:13 end' \
    "$fixture" > "$out/Bypass.vvair"
sed -e '/^@20:9 /i @20:5 trap "dormant row"' \
    -e 's/^@21:9 .*/@21:9 call 3 1 2 1/' "$fixture" > "$out/Dormant.vvair"
cp formal/vec-field-loan/incoming-bypass.vvair "$out/Incoming.vvair"

quoted="$out/VecFieldIR.lean"
printf '%s\n' 'import VecFieldBinding' > "$quoted"
for label in Push Replace WrongReceiver Forward Bypass Dormant Incoming; do
    ir="$out/$label.vvair"
    case "$label" in
        Replace|WrongReceiver)
            site=21:9
            [[ $label != WrongReceiver ]] || site=22:5
            if "$compiler" check "$ir" --no-store > "$out/$label.log" 2>&1; then
                printf 'Vec field loan control escaped %s\n' "$label" >&2
                exit 1
            fi
            grep -F "$ir:$site: E_OBLIGATION a protected linear owner loan" "$out/$label.log"
            sed 's/^type "Batch" struct consume /type "Batch" struct sealed move /' \
                "$ir" > "$out/$label.ordinary.vvair"
            "$compiler" check "$out/$label.ordinary.vvair" --no-store
            ;;
        Forward|Bypass|Dormant|Incoming) "$compiler" check "$ir" --no-store ;;
    esac
    "$lean" --run formal/QuoteIR.lean "$ir" "$out/$label.lean" Init "$label"
    sed -n '/^namespace /,$p' "$out/$label.lean" >> "$quoted"
done

# Both entrances execute the same record call with a different bool. The
# ordinary branch leaves Batch empty and the other branch appends to it.
incoming="$out/Incoming.vvair"
sha256sum "$incoming" >> "$out/sha256.txt"
for entry in branch_ordinary branch_batch; do
    expect=0
    if [[ $entry == branch_batch ]]; then expect=1; fi
    printf '%s\n' "$expect" > "$out/$entry.expected"
    "$compiler" build "$incoming" --entry "$entry" --no-opt --no-store -o "$out/$entry.elf"
    "$compiler" run "$incoming" --entry "$entry" --engine native --no-opt --no-store > "$out/$entry.native"
    "$compiler" run "$incoming" --entry "$entry" --engine interpreter --no-store > "$out/$entry.interpreter"
    cmp "$out/$entry.expected" "$out/$entry.native"
    cmp "$out/$entry.expected" "$out/$entry.interpreter"
    sha256sum "$out/$entry.elf" >> "$out/sha256.txt"
done

loop=tests/conformance/ir/targeted_loop_transfer.vvair
cp "$loop" "$out/TargetedLoop.vvair"
"$compiler" build "$out/TargetedLoop.vvair" --no-opt --no-store -o "$out/targeted-loop.elf"
"$compiler" run "$out/TargetedLoop.vvair" --engine native --no-opt --no-store > "$out/targeted-loop.native"
"$compiler" run "$out/TargetedLoop.vvair" --engine interpreter --no-store > "$out/targeted-loop.interpreter"
printf '3\n' > "$out/targeted-loop.expected"
cmp "$out/targeted-loop.expected" "$out/targeted-loop.native"
cmp "$out/targeted-loop.expected" "$out/targeted-loop.interpreter"
sha256sum "$out/TargetedLoop.vvair" "$out/targeted-loop.elf" >> "$out/sha256.txt"
"$lean" --run formal/QuoteIR.lean "$out/TargetedLoop.vvair" "$out/TargetedLoop.lean" Init TargetedLoop
sed -n '/^namespace /,$p' "$out/TargetedLoop.lean" >> "$quoted"

sentinel=formal/vec-field-loan/control-sentinel.vvair
"$compiler" check "$sentinel" --no-store
"$lean" --run formal/QuoteIR.lean "$sentinel" "$out/Sentinel.lean" Init Sentinel
sed -n '/^namespace /,$p' "$out/Sentinel.lean" >> "$quoted"
bash formal/vec-field-loan/control-observe.sh "$compiler" "$out"
sha256sum "$sentinel" "$out/control-observer.elf" "$out/control-maps.txt" >> "$out/sha256.txt"

"$lean" -DwarningAsError=true -o "$LEAN_PATH/VecFieldIR.olean" "$quoted"
"$lean" -DwarningAsError=true -o "$LEAN_PATH/Bindings.olean" formal/vec-field-loan/Bindings.lean
"$lean" -DwarningAsError=true -o "$LEAN_PATH/ControlObservations.olean" "$out/ControlObservations.lean"
"$lean" -DwarningAsError=true -o "$LEAN_PATH/ControlBindings.olean" formal/vec-field-loan/ControlBindings.lean

{
    printf '%s\n' 'import ControlBindings'
    awk '/^namespace / {name=$2}
        /^theorem / {sub(/:$/, "", $2); print "#print axioms " name "." $2}' \
        formal/StructuredControl.lean formal/VecFieldLoan.lean formal/ControlMap.lean \
        formal/vec-field-loan/{Bindings,ControlBindings}.lean
} > "$out/Audit.lean"
"$lean" -DwarningAsError=true "$out/Audit.lean" | tee "$out/axioms.log"
[[ $(grep -c '^#print axioms ' "$out/Audit.lean") == $(wc -l < "$out/axioms.log") ]]
awk -f formal/check-axiom-log.awk "$out/axioms.log"
printf 'ok Vec field loan model and IR controls (%s)\n' "$out"
