#!/bin/sh
# Deterministic staging; the sole authored definitions are the production files.
# The unit loader mounts each root at crate::UNIT. Change only crate-root
# qualification of the known source modules, leaving bodies and visibility
# untouched. The same staged bytes serve both unit and monolithic comparisons.
set -eu
cd "$(dirname "$0")/.."
[ "$#" -eq 1 ] || { echo "usage: $0 STAGE_DIRECTORY" >&2; exit 2; }
stage=$(realpath -m "$1")
mkdir -p "$stage/compiler_ir" "$stage/compiler_check/check/kernel"
cp examples/compiler_check_units/*.vva "$stage/"
mv "$stage/compiler_ir.vva" "$stage/compiler_ir/mod.vva"
mv "$stage/compiler_check.vva" "$stage/compiler_check/mod.vva"
qualify() {
    sed -E '
        s/crate::(ir|diagnostic|facts|ir_binary|sha256|json|entry_grants|child_image|reuse)(::|;)/crate::compiler_ir::\1\2/g
        s/crate::\{(ir|ir_binary|reuse|sha256|diagnostic|facts|json|entry_grants|child_image),/crate::compiler_ir::{\1,/g
        s/crate::check::/crate::compiler_check::check::/g
    ' "$1" > "$2"
}
for module in ir diagnostic facts ir_binary json entry_grants child_image reuse; do
    qualify "src/$module.vva" "$stage/compiler_ir/$module.vva"
done
mkdir -p "$stage/compiler_ir/facts/scalar"
qualify src/facts/scalar.vva "$stage/compiler_ir/facts/scalar.vva"
qualify src/facts/scalar/affine.vva "$stage/compiler_ir/facts/scalar/affine.vva"
qualify src/check.vva "$stage/compiler_check/check.vva"
qualify src/check/kernel.vva "$stage/compiler_check/check/kernel.vva"
find src/check/kernel -type f -name '*.vva' | LC_ALL=C sort | while IFS= read -r source; do
    relative=${source#src/check/}
    destination=$stage/compiler_check/check/$relative
    mkdir -p "$(dirname "$destination")"
    qualify "$source" "$destination"
done
