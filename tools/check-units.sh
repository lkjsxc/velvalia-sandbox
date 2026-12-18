#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
compiler_unit_binary=${VELVALIA_BINARY:-target/velvalia}
mkdir -p target
"$compiler_unit_binary" build src/unit_check_main.vva --source-dir . --library-dir library --runtime-source library/runtime.vva -o target/unit-check --stats
target/unit-check
sh tools/opaque-opcode-test.sh "$compiler_unit_binary"
sh tools/unit-dependency-test.sh "$compiler_unit_binary"
sh tools/sealed-unit-ir-test.sh
bash tools/sealed-unit-source-test.sh "$compiler_unit_binary"
bash tools/sealed-unit-exports-test.sh "$compiler_unit_binary"
bash tools/package-rule-test.sh "$compiler_unit_binary"
bash tools/linear-sealed-test.sh "$compiler_unit_binary"
