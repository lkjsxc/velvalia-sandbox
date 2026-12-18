#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p target
work=$(mktemp -d target/native-stack.XXXXXX)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
find src/native.vva src/native src/x86.vva src/x86 -name '*.vva' -type f | LC_ALL=C sort > "$work/files"
xargs perl tools/native-stack-pin.pl < "$work/files" > "$work/sites"
diff -u tools/native-stack.sites "$work/sites"
printf 'ok native stack effects and mutation controls\n'
