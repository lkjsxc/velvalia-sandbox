#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 2 ]]; then
    echo "usage: $0 VELVALIA_COMPILER PRIOR_117_MODULE_DIRECTORY" >&2
    exit 2
fi
compiler=$(realpath "$1")
prior=$(realpath "$2")
qual=$(dirname "$(realpath "$0")")
root=$(realpath "$qual/../../../..")
formal=$root/formal
lean=$(realpath -s "$(command -v "${LEAN:-lean}")")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
export LEAN_PATH=$work

# Verify the inherited sources before adapting them for this replay.
cp "$prior/modules.txt" .
printf '%s  modules.txt\n' 2222c5ac080cdba22513f70b48a9505dd802ec787c8375fe8e7f158454cba054 |
    sha256sum --check --status
while read -r name digest; do
    cp "$prior/$name" .
    printf '%s  %s\n' "$digest" "$name" >> sources.sha256
done < modules.txt
sha256sum --check --status sources.sha256
patch --batch --fuzz=0 --no-backup-if-mismatch ParserCleanup.lean "$qual/parser-cleanup-site.patch"
while read -r name digest; do
    sed -i 's/\<Lkj\>/Vva/g' "$name"
done < modules.txt

cp "$qual/../linked-probe.vva" main.vva
cp "$root/library/http_protocol.vva" http_protocol.vva
"$compiler" ir main.vva --no-store -o probe.vvair
"$compiler" check probe.vvair --no-store
"$compiler" build probe.vvair --entry probe --grant out --no-opt --no-store -o probe
printf '%s\n' '93,400,400,505' > expected
./probe > native
"$compiler" run probe.vvair --entry probe --grant out --engine interpreter --no-opt --no-store > interpreter
cmp expected native
cmp expected interpreter
sha256sum main.vva http_protocol.vva probe.vvair probe
python3 "$formal/http-status-caller.py" probe.vvair probe
python3 "$formal/http-header-frame.py" probe --lean "$lean" --emit-sites HeaderFrameSites.lean
extra=(HeaderCallReturn.lean StatusCaller.lean FieldExecution.lean
    HeaderMemory.lean HeaderExit.lean HeaderFields.lean HeaderEntry.lean)
cp "$formal/HttpHeaderFrame.lean" .
for name in "${extra[@]}"; do cp "$qual/$name" .; done
awk '{print $1}' modules.txt | xargs sha256sum > sources.sha256
sha256sum HttpHeaderFrame.lean HeaderFrameSites.lean "${extra[@]}" >> sources.sha256
while read -r digest name; do
    "$lean" -s 32768 -j1 -DwarningAsError=true -o "${name%.lean}.olean" "$name"
    printf 'checked %s\n' "$name"
done < sources.sha256
wc -l < sources.sha256
sha256sum sources.sha256
