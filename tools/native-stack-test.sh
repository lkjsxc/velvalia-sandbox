#!/usr/bin/env bash
# Exercise the real Linux image and unit linkers with ephemeral local grants.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${1:-target/velvalia}
umask 077
work=$(mktemp -d "$PWD/target/native-stack-test.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$work"/{private,root/sub,source,store,encoder}
for key in image store; do head -c 32 /dev/urandom > "$work/private/$key"; done
printf 'file payload' > "$work/root/payload"
fixture=tests/fixtures/native-stack
sh tools/harness-closure.sh "$fixture/encoder.vva" "$work/encoder"
"$compiler" build "$work/encoder/main.vva" --library-dir library --no-store -o "$work/assembler"
"$work/assembler"
cat "$fixture/files.vva" "$fixture/image.vva" > "$work/main.vva"
# build-units does not admit --image-key. Keep Image reachable to emission
# through a public function and run the unsealed path at the linked entry.
sed 's/pub fn main(/pub fn with_image(/' "$work/main.vva" > "$work/source/main.vva"
cat "$fixture/unit.vva" >> "$work/source/main.vva"
cp "$fixture/units.vva" "$work/source/"
key=$work/private/image
"$compiler" build-child "$fixture/child.vva" --library-dir library --no-store --image-key "$key" -o "$work/worker" > "$work/authority"
# No parent transfer or admission. Even a bootstrap error must stay silent.
status=0
"$work/worker" > "$work/out" 2> "$work/err" || status=$?
[[ $status == 126 && ! -s $work/out && ! -s $work/err ]]
grants=(--grant "root=$work/root" --grant _errors)
image=(--grant "image=$work/worker" --image-key "$key")
store=(--store "$work/store" --store-key "$work/private/store")
for mode in default off; do
    opt=()
    if [[ $mode == off ]]; then opt=(--no-opt); fi
    for engine in native interpreter; do
        "$compiler" run "$work/main.vva" --engine "$engine" --no-store "${image[@]}" "${grants[@]}" "${opt[@]}" | grep -qx 42
        "$compiler" run "$work/source/main.vva" --engine "$engine" --no-store "${grants[@]}" "${opt[@]}" | grep -qx 22
    done
    "$compiler" build "$work/main.vva" --no-store "${image[@]}" "${grants[@]}" "${opt[@]}" -o "$work/direct"
    "$work/direct"
    for phase in cold warm; do
        "$compiler" build "$work/main.vva" "${store[@]}" "${image[@]}" "${grants[@]}" "${opt[@]}" -o "$work/cached-$phase"
        cmp "$work/direct" "$work/cached-$phase"
    done
    perl tools/native-stack-elf.pl "$work/direct" > "$work/direct.sites"
done
# Unit builds always link original checked IR and require a store.
for phase in cold warm; do
    "$compiler" build-units units.vva --source-dir "$work/source" "${store[@]}" "${grants[@]}" -o "$work/$phase"
    "$work/$phase"
done
cmp "$work/cold" "$work/warm"
perl tools/native-stack-elf.pl "$work/warm" > "$work/warm.sites"
if [[ ${2:-} == --debug ]]; then
    "$compiler" build tests/fixtures/profile.vva --profile --no-store -o "$work/profile"
    for executable in direct warm worker profile; do
        timeout -k 5 120 gdb -nx -q -batch -ex 'source tools/native-stack-gdb.py' "$work/$executable" \
            > "$work/debug.log" 2>&1 || { cat "$work/debug.log"; exit 1; }
        grep -qx 'ok emitted native stack boundary checks' "$work/debug.log" || { cat "$work/debug.log"; exit 1; }
        grep -E 'gap=|R0008|^trim |^growth |^profile growth |^guard byte|^ok emitted' "$work/debug.log"
    done
    "$compiler" profile "$work"/profile.samples.* > "$work/report"
    grep -F '$platform::grow_stack' "$work/report"
fi
printf 'ok native stack frames in standalone and linked ELFs\n'
