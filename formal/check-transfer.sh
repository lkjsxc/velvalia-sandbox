#!/usr/bin/env bash
# Cross-check the generated Lean decoder against the production reader and the
# checker-private scalar fact transfer. Both come from tools/ir-effects.table;
# the oracle runs the compiled kernel code. Build only a small audit
# executable, not another compiler. Generated material stays in the witness
# directory.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 2 ]] || { echo "usage: $0 FIXTURE_DIR OLEAN_DIR" >&2; exit 2; }
fixtures=$(realpath "$1")
olean=$(realpath "$2")
lean=$(command -v "${LEAN:-lean}")
compiler=$(realpath "${VELVALIA_COMPILER:-target/velvalia}")
export LEAN_PATH="$olean"
out=$(mktemp -d "$fixtures/transfer.XXXXXX")
helper="$out/helper"
mkdir -p "$helper/spec_flow" "$out/source"
sh tools/ir-effects.sh --check
cp src/{ir,ir_text,diagnostic,facts}.vva "$helper"
cp -r src/facts "$helper/facts"
cp src/check/kernel/spec_flow/effects.vva "$helper/spec_flow/"
# Preserve the actual transfer and its dependency definitions verbatim.
# The subsequent CFG/call analysis is irrelevant to one-instruction kills.
awk '
    /^fn transfer\(/ { active=1 }
    { print }
    active && /^}$/ { found=1; exit }
    END { if (!found) exit 1 }
' src/check/kernel/spec_flow.vva > "$helper/spec_flow.vva"
cat formal/transfer-oracle.vva >> "$helper/spec_flow.vva"
cat > "$helper/main.vva" <<'VVA'
mod ir;
mod ir_text;
mod diagnostic;
mod facts;
mod spec_flow;
pub fn main(mut input: Stdin, mut output: Stdout) {
    let text = String::from_utf8(input.read_to_end().unwrap()).unwrap();
    let program = match ir_text::read(&text) {
        Ok(program) => program,
        Err(diagnostic) => panic!("{}", diagnostic.message),
    };
    output.write(spec_flow::audit(&program.functions[0usize]).as_bytes());
}
VVA
(cd "$helper" && "$compiler" build main.vva --no-store --grant input --grant output -o oracle)
cp formal/examples/points/transfer-move.vva "$out/source/"
(cd "$out/source" && "$compiler" ir transfer-move.vva --no-store -o "$out/move.vvair")
"$compiler" check "$out/move.vvair" --no-store

"$lean" -DwarningAsError=true -o "$olean/TransferTable.olean" formal/TransferTable.lean
"$lean" -DwarningAsError=true -o "$olean/BoundsFacts.olean" formal/BoundsFacts.lean
"$lean" -DwarningAsError=true -o "$olean/TransferAudit.olean" formal/TransferAudit.lean
proof="$out/TransferCases.lean"
cat > "$proof" <<'LEAN'
import TransferAudit
set_option maxRecDepth 32768
set_option maxHeartbeats 2400000
open Vva.Bounds Vva.Bounds.Audit
LEAN
for name in Base Descriptor Branch Move; do
    case "$name" in
        Base) ir="$fixtures/range-base.vvair";;
        Descriptor) ir="$fixtures/range-descriptor.vvair";;
        Branch) ir="$fixtures/range-branch.vvair";;
        Move) ir="$out/move.vvair";;
    esac
    "$compiler" check "$ir" --no-store
    "$lean" --run formal/QuoteIR.lean "$ir" "$out/$name.quoted.lean" Init
    "$helper/oracle" < "$ir" > "$out/$name.oracle.lean"
    {
        echo "namespace $name"
        sed -n '/^def rows/,$p' "$out/$name.quoted.lean"
        cat "$out/$name.oracle.lean"
        echo "end $name"
        echo "theorem ${name}Rows : auditRows $name.rows 0 $name.oracle = true := by decide"
        if [[ $name != Move ]]; then
            echo "theorem ${name}Loop : auditLoop $name.rows 0 $name.oracle = true := by decide"
        fi
    } >> "$proof"
done
cat >> "$proof" <<'LEAN'
theorem allShapes : coverage (Base.oracle ++ Descriptor.oracle ++ Branch.oracle ++ Move.oracle) = true := by decide
#print axioms BaseRows
#print axioms BaseLoop
#print axioms DescriptorRows
#print axioms DescriptorLoop
#print axioms BranchRows
#print axioms BranchLoop
#print axioms MoveRows
#print axioms allShapes
LEAN
"$lean" -DwarningAsError=true -o "$out/TransferCases.olean" "$proof" | tee "$out/positive.log"
"$lean" -DwarningAsError=true -o "$out/TransferRoles.olean" formal/TransferRoles.lean | tee -a "$out/positive.log"
awk '/depends on axioms:/ {
    names=substr($0,index($0,"axioms:")+7)
    gsub(/propext|Quot[.]sound|,| |\[|\]/, "", names)
    if (length(names)) exit 1
}' "$out/positive.log"

# A table entry that disagrees with the compiled kernel: mutate the table,
# regenerate only the Lean decoder into the mutant directory and recompile it
# independently, so an elaboration error or an unrelated import failure
# cannot pass a negative control. The oracle stays the committed kernel; the
# mutant must falsify the named row agreement. The unchanged generated files
# must refuse the mutated table as stale.
mutation() {
    local name=$1 expression=$2 namespace=$3 dir="$out/$1"
    mkdir -p "$dir/formal"
    sed "$expression" tools/ir-effects.table > "$dir/table"
    if cmp -s "$dir/table" tools/ir-effects.table; then
        echo "mutation $name did not change the table" >&2; return 1
    fi
    if sh tools/ir-effects.sh --check --table "$dir/table" 2> "$dir/stale.log"; then
        echo "mutation $name escaped the generated-file check" >&2; return 1
    fi
    grep -Fq "differs from tools/ir-effects.table" "$dir/stale.log"
    sh tools/ir-effects.sh --only lean --table "$dir/table" --out "$dir"
    (
        export LEAN_PATH="$dir:$olean"
        "$lean" -DwarningAsError=true -o "$dir/TransferTable.olean" "$dir/formal/TransferTable.lean" > "$dir/compile.log" 2>&1
        "$lean" -DwarningAsError=true -o "$dir/BoundsFacts.olean" formal/BoundsFacts.lean >> "$dir/compile.log" 2>&1
        "$lean" -DwarningAsError=true -o "$dir/TransferAudit.olean" formal/TransferAudit.lean >> "$dir/compile.log" 2>&1
        if "$lean" -DwarningAsError=true "$proof" > "$dir/rejected.log" 2>&1; then
            echo "mutation $name escaped the cross-check" >&2; exit 1
        fi
        # Lean's diagnostic identifies the false proposition, not just a
        # generic nonzero exit. The fixture's namespace occurs in its names.
        grep -Fq "auditRows $namespace.rows 0 $namespace.oracle = true" "$dir/rejected.log"
        grep -Fq "tactic 'decide' proved that the proposition" "$dir/rejected.log"
    )
    echo "transfer control $name: stale output refused and rejected by row agreement"
}
mutation assign-swap '/^lean assign /s/move place src/move src place/' Base
mutation binary-drop '/^op binary /s/right:use/right:observe/' Base
mutation borrow-base '/^op borrow /s/place:place-loan/place:place-observe/' Descriptor
mutation range-base '/^op view-range /s/place:place-loan/place:place-observe/' Descriptor

# A hand edit to either generated file is refused against the unchanged table.
hand_edit() {
    local name=$1 file=$2 expression=$3 dir="$out/$1"
    mkdir -p "$dir/$(dirname "$file")"
    sed "$expression" "$file" > "$dir/$file"
    if cmp -s "$dir/$file" "$file"; then
        echo "hand edit $name did not change $file" >&2; return 1
    fi
    if sh tools/ir-effects.sh --check --only "$4" --out "$dir" 2> "$dir/stale.log"; then
        echo "hand edit $name escaped the generated-file check" >&2; return 1
    fi
    grep -Fq "$file differs from tools/ir-effects.table" "$dir/stale.log"
    echo "transfer control $name: hand edit refused"
}
hand_edit kernel-edit src/check/kernel/spec_flow/effects.vva '/Op::Borrow /,/}/{/place.local/d}' kernel
hand_edit lean-edit formal/TransferTable.lean '/"borrow"/{n;s/, ← token place\]/]/}' lean
printf 'ok transfer row/loop agreement, all shapes, four table mutations and two hand edits (%s)\n' "$out"
