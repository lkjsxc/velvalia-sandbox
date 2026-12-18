#!/usr/bin/env bash
# Private differential harness. The shared gate does not depend on a second checkout.
set -euo pipefail
if (( $# < 2 || $# > 3 )); then echo "usage: $0 COMPILER BASELINE [NEW-CAPTURE-DIRECTORY]" >&2; exit 2; fi
candidate=$(realpath "$1")
baseline=$(realpath "$2")
umask 077
if (( $# == 3 )); then
    capture=$(realpath -m "$3")
    mkdir "$capture"
fi
cd "$(dirname "$0")/.."
base=e597fad99463f97bd5ae608f779e407e62e41b36
fixture=tests/native-preparation
mkdir -p target
work=$(mktemp -d "$PWD/target/native-preparation.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 1' HUP INT TERM
sha256sum "$baseline" "$candidate"
schedule=$work/schedule
mkdir "$schedule"
sh tools/harness-closure.sh "$fixture/schedule.vva" "$schedule" main.vva preparation=native/preparation
cat >> "$schedule/preparation.vva" <<'VVA'

impl Demand {
    pub(super) fn observed_wave(&self) -> usize { self.wave }
    pub(super) fn observed_functions(&self) -> Vec<u8> { self.functions.clone() }
    pub(super) fn observed_pending(&self) -> usize { self.pending.len() }
}
VVA
"$baseline" build "$schedule/main.vva" --no-store -o "$schedule/before"
"$candidate" build "$schedule/main.vva" --no-store -o "$schedule/after"
cmp "$schedule/before" "$schedule/after"
"$schedule/after"

# Each mutant builds successfully and fails the same independent trace assertion.
cp "$schedule/preparation.vva" "$schedule/original"
line=$(grep -n -m1 'assert_eq!(trace, vec!' "$schedule/main.vva" | cut -d: -f1)
mutant() {
    local status=0
    sed "$2" "$schedule/original" > "$schedule/preparation.vva"
    "$baseline" build "$schedule/main.vva" --no-store -o "$schedule/mutant"
    "$schedule/mutant" > "$work/out" 2> "$work/err" || status=$?
    [[ $status == 1 && ! -s $work/out ]]
    grep -Fxq "$schedule/main.vva:$line: R0005 assertion failed" "$work/err"
    printf 'ok trace rejected %s\n' "$1"
}
mutant backward-call 's/if slot < self.cursor {/if slot < self.cursor \&\& self.cursor > self.functions.len() {/'
mutant drop-to-call 's/if slot < self.cursor {/if slot < self.cursor \&\& (self.cursor <= self.functions.len() || slot >= self.functions.len()) {/'
mutant backward-drop 's/if slot < self.cursor {/if slot < self.cursor \&\& slot < self.functions.len() {/'
mutant duplicate 's/self.schedule(index);/self.schedule(index); if index == 7 { self.schedule(index); }/'
mutant globally-sorted '/demand.require_function(entry);/a\
            for i in [1usize, 2, 3, 7, 9] { demand.require_function(i); }\
            for i in [2usize, 8, 10] { demand.require_drop(i); }'

bash "$fixture/cli.sh" "$work" "$baseline" "$candidate"
# Use one producer for both private observers. The pinned parent differs only
# in native sources. Instrumentation never enters a production executable.
mkdir "$work/observer-B"
sh tools/harness-closure.sh "$fixture/routes.vva" "$work/observer-B"
cat "$fixture/units.vva" >> "$work/observer-B/unit_native_cases.vva"
cp -R library "$work/observer-B/"
cp -R "$work/observer-B" "$work/observer-A"
rm -rf -- "$work/observer-A/native"
git archive "$base" src/native.vva src/native | tar -x -C "$work/observer-A" --strip-components=1
# Keep the source identity in retained graph captures independent of mktemp.
cp "$fixture/graph.vva" "$work/main.vva"
(cd "$work" && "$baseline" ir main.vva --no-store > graph.vvair)
"$baseline" runtime-ir > "$work/runtime.vvair"
for side in A B; do
    root=$work/observer-$side
    python3 -I "$fixture/observe.py" "$root"
    "$baseline" build "$root/main.vva" --library-dir "$root/library" --no-store -o "$work/probe-$side"
    mkdir "$work/$side"
    cp "$work"/{runtime,graph,scalar,stack,three-way}.vvair "$work/$side/"
    (cd "$work/$side" && "../probe-$side") > "$work/$side.counts"
    for name in scalar stack three-way; do cmp "$work/$side/$name.bytes" "$work/$name.efi"; done
    for stage in cold warm; do cmp "$work/$side/three-way-$stage.bytes" "$work/three-way.elf"; done
done
diff -rq "$work/A" "$work/B"
python3 -I "$fixture/check.py" "$work"
if (( $# == 3 )); then
    mv "$work"/{A,B,A.counts,B.counts,probe-A,probe-B,visits.tsv} "$capture/"
fi
echo 'ok native traces, fragment records, object and linked bytes, runtime and vector/stream parity'
