#!/usr/bin/env bash
# A document-unit host edit within its declared ceiling, outside the full gate.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."
if (($# > 2)); then
    printf 'usage: %s [COMPILER [SOURCE_REVISION]]\n' "$0" >&2
    exit 2
fi
compiler=$(realpath -- "${1:-target/velvalia}")
revision=$(git rev-parse --verify "${2:-HEAD}^{commit}")
unset VELVALIA_STORE VELVALIA_STORE_KEY
umask 077
work=$(mktemp -d)
cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if ((status)); then
        for log in "$work"/*.err; do [[ ! -s $log ]] || tail -n 30 "$log" >&2; done
    fi
    if [[ ${VELVALIA_UNIT_CEILING_BENCH_KEEP:-0} == 1 ]]; then
        printf 'retained_fixture=%s\n' "$work" >&2
    else rm -rf -- "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
git archive "$revision" library examples/document_tree | tar -x -C "$work"
cp "$compiler" "$work/producer"
compiler=$work/producer
mkdir "$work/units" "$work/store"
head -c 32 /dev/urandom > "$work/key"
document=$work/examples/document_tree/main.vva
[[ $(grep -Fxc 'fn revise() -> String {' "$document") == 1 ]]
[[ $(grep -Fxc '#[authority()]' "$document") == 1 ]]
sed -e '/^#\[authority(stdout_write)\]$/,/^}$/d' \
    -e 's/^#\[authority()\]$/#[authority(stdout_write)]/' \
    -e 's/^fn revise() -> String {/pub fn revise(output: \&mut Stdout) -> String { let _ = output;/' \
    "$document" > "$work/units/revision.vva"
sed -n '/^#\[authority(stdout_write)\]$/,/^}$/p' "$document" |
    sed 's/let report = revise();/let report = crate::revision::revise(\&mut output);/' > "$work/units/app.vva"
cat > "$work/units/units.vva" <<'SOURCE'
const UNITS: &[&str] = &["revision=revision.vva", "app=app.vva"];
const DEPENDS: &[&str] = &["app=revision"];
const ENTRY: &str = "app::main";
SOURCE
cat > "$work/units/whole.vva" <<'SOURCE'
mod revision;
mod app;
pub fn main(output: Stdout) { app::main(output); }
SOURCE
common=(--source-dir "$work/units" --library-dir "$work/library" --store "$work/store" --store-key "$work/key")
printf '# source=%s compiler=%s utc=%s\n' "$revision" "$(sha256sum "$compiler" | cut -d' ' -f1)" "$(date -u +%FT%TZ)"
printf 'sample\twall_s\tpeak_kib\tchecked\treused\tload_before\tload_after\n'
measure() {
    local phase=$1 checked=$2 reused=$3 before after wall rss
    before=$(cut -d' ' -f1-3 /proc/loadavg)
    /usr/bin/time -f '%e\t%M' -o "$work/$phase.time" \
        "$compiler" check-units units.vva "${common[@]}" --stats > "$work/$phase.out" 2> "$work/$phase.err"
    after=$(cut -d' ' -f1-3 /proc/loadavg)
    grep -Fq "checked=$checked reused=$reused" "$work/$phase.out"
    IFS=$'\t' read -r wall rss < "$work/$phase.time"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$phase" "$wall" "$rss" "$checked" "$reused" "$before" "$after"
}
execute() {
    local phase=$1 engine
    for engine in native interpreter; do
        "$compiler" run whole.vva "${common[@]}" --grant output --engine "$engine" \
            > "$work/$phase-$engine.out" 2> "$work/$phase-$engine.err"
        cmp "$work/examples/document_tree/expected.txt" "$work/$phase-$engine.out"
    done
    "$compiler" build-units units.vva "${common[@]}" --grant output -o "$work/$phase-image" \
        > "$work/$phase-link.out" 2> "$work/$phase-link.err"
    "$work/$phase-image" > "$work/$phase-unit.out" 2> "$work/$phase-unit.err"
    cmp "$work/examples/document_tree/expected.txt" "$work/$phase-unit.out"
}
measure base-cold 2 0
measure base-warm 0 2
execute before
sed -i 's/let _ = output;/let _ = output.write(b"");/' "$work/units/revision.vva"
measure body-warm 1 1
execute after
printf 'ok document unit ceiling: in-ceiling host edit rechecks revision and reuses app; both engines and linked units match\n'
