#!/bin/sh
# Compile the production compaction guard against added opcode and operand forms.
set -eu
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
mkdir -p target
work=$(mktemp -d "$PWD/target/opaque-opcode.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
{
    echo 'mod ir;'
    awk '/^fn check_instruction_type_indices\(/ { copying=1 }
         copying { print }
         copying && /^}/ { exit }' src/check/kernel/units/projection.vva
    echo 'pub fn main() { check_instruction_type_indices(&ir::Op::Unit { dst: 0usize }); }'
} > "$work/main.vva"
cp src/ir.vva "$work/ir.vva"
check() {
    "$compiler" check main.vva --source-dir "$work" --library-dir "$PWD/library"
}
check > "$work/current" 2>&1 || { cat "$work/current" >&2; exit 1; }
awk '/^pub enum Op / { print; print "    TypeOperand { ty: usize },"; next }
     { print }' src/ir.vva > "$work/ir.vva"
if check > "$work/variant" 2>&1; then
    echo 'opaque compaction accepted a new opcode without an operand review' >&2
    exit 1
fi
grep -F 'match is not exhaustive' "$work/variant" > /dev/null
awk '/^pub enum Op / { inside=1 }
     inside && /^    Text \{/ { print; print "        ty: usize,"; next }
     { print }
     inside && /^}/ { inside=0 }' src/ir.vva > "$work/ir.vva"
if check > "$work/operand" 2>&1; then
    echo 'opaque compaction accepted a new opcode operand without a review' >&2
    exit 1
fi
grep -F 'pattern is missing fields' "$work/operand" > /dev/null
echo 'opaque compaction refuses unhandled opcode and operand additions'
