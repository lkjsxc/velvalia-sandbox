#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${VELVALIA_COMPILER:-target/velvalia}
mkdir -p target
"$compiler" runtime-ir > target/unit-native-runtime.vvair
"$compiler" build src/unit_native_main.vva --library-dir library --no-store -o target/unit-native-contracts
target/unit-native-contracts
