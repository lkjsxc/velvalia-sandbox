#!/usr/bin/env bash
set -euo pipefail
if [[ $# -ne 2 ]]; then
    echo "usage: $0 COMPILER SOURCE_DIRECTORY_WITH_MAIN_AND_PROVIDER" >&2
    exit 2
fi
compiler=$(realpath "$1")
src=$(realpath "$2")
qual=$(dirname "$(realpath "$0")")
audit=$(realpath "$qual/../../../../formal/http-status-caller.py")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cp "$src/main.vva" "$src/http_protocol.vva" "$work/"
cd "$work"
python3 - <<'PY'
from pathlib import Path
p = Path("main.vva")
text = p.read_text()
before = r'GET / HTTP/1.1\r\nBad";'
after = (r'GET / HTTP/1.1\r\nAuthorization:' + "A"*65 +
         r'\r\nConnection: keep-alive, CLOSE\r\nX-Desk:d\r\nLast-Event-ID:l\r\nBad";')
if text.count(before) != 1:
    raise ValueError("expected probe request prefix")
p.write_text(text.replace(before, after))
PY
"$compiler" ir main.vva --no-store -o mixed.vvair
"$compiler" check mixed.vvair --no-store
"$compiler" build mixed.vvair --entry probe --grant out --no-opt --no-store -o mixed
python3 "$audit" mixed.vvair mixed
printf '93,400,400,505\n' > expected
./mixed > native.out
"$compiler" run mixed.vvair --entry probe --grant out --engine interpreter --no-opt --no-store > interpreter.out
cmp native.out expected
cmp interpreter.out expected
# A Python exception in this GDB command produces a nonzero batch exit.
export VELVALIA_FIELD_OBSERVER="$qual/observe-fields.py"
gdb -q -nx -batch -ex 'python import os, runpy; runpy.run_path(os.environ["VELVALIA_FIELD_OBSERVER"])' ./mixed
sha256sum mixed.vvair mixed
cat native.out
