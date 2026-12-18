#!/usr/bin/env bash
# Independent whole-program and unit-local checked-instance comparisons.
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=C
compiler=$(realpath "${1:-target/velvalia}")
library=$PWD/library
umask 077
mkdir -p target
work=$(mktemp -d "$PWD/target/unit-certificate.XXXXXX")
trap 'status=$?; if ((status)) || [[ ${VELVALIA_UNIT_CERTIFICATE_KEEP:-0} == 1 ]]; then echo "unit certificate fixture: $work" >&2; else rm -rf "$work"; fi' EXIT
mkdir "$work/store"
head -c 32 /dev/urandom > "$work/key"
store=(--store "$work/store" --store-key "$work/key")
for variant in s-parent s-body s-interface s-generic s-guard; do
    mkdir "$work/$variant"
    cp examples/schedule_units/*.vva "$work/$variant/"
done
for variant in d-parent d-widen d-guard; do
    mkdir "$work/$variant"
    cp examples/document_units/*.vva "$work/$variant/"
done
warm() {
    "$compiler" check-units units.vva --source-dir "$work/$1" --library-dir "$library" "${store[@]}"
}
# Warm the parent and candidate before a concrete body edit, at their own roots.
warm s-parent >"$work/s-parent.warm"
warm s-body >"$work/s-body.baseline"
sed -i 's/{} days/{} day(s)/' "$work/s-body/core.vva"
/usr/bin/time -f '%e' -o "$work/s-body.recheck.time" "$compiler" check-units units.vva --source-dir "$work/s-body" --library-dir "$library" "${store[@]}" >"$work/s-body.warm"
grep -F 'checked=1 reused=7' "$work/s-body.warm"
sed -i 's/pub fn days(value: usize)/pub fn days(value: usize, suffix: \&str)/; s/format!("{} days", value)/format!("{} {}", value, suffix)/' "$work/s-interface/core.vva"
sed -i -E 's/days\((project.horizon|summary.wait|entry.delay)\)/days(\1, "days")/g' "$work/s-interface/report.vva"
sed -i 's/items.push(item);/let value = item; items.push(value);/' "$work/s-generic/core.vva"
sed -i '/#\[ensures(result >= left)\]/d' "$work/s-guard/core.vva"
sed -i 's/#\[authority()\]/#[authority(stdout_write)]/' "$work/d-widen/app.vva"
sed -i '/#\[requires(depth <= 8usize)\]/d' "$work/d-guard/components.vva"
for variant in s-interface s-generic s-guard d-parent d-widen d-guard; do
    warm "$variant" >"$work/$variant.warm"
done
unit() {
    local variant=$1 parent=$2
    shift 2
    "$compiler" certificate units.vva --against units.vva --unit-builds --source-dir "$work/$variant" \
        --against-source-dir "$work/$parent" --library-dir "$library" --against-library-dir "$library" \
        "${store[@]}" "$@"
}
whole() {
    local variant=$1 parent=$2
    shift 2
    "$compiler" certificate whole.vva --against whole.vva --source-dir "$work/$variant" \
        --against-source-dir "$work/$parent" --library-dir "$library" --against-library-dir "$library" \
        --no-store "$@"
}
for variant in s-body s-interface s-generic s-guard d-widen d-guard; do
    parent=${variant:0:1}-parent
    start=$(date +%s%N)
    unit "$variant" "$parent" --format json --limit 100000 >"$work/$variant.unit.json"
    stop=$(date +%s%N)
    awk -v a="$start" -v b="$stop" 'BEGIN{printf "%.3f\n",(b-a)/1e9}' >"$work/$variant.unit.time"
    start=$(date +%s%N)
    whole "$variant" "$parent" --format json --limit 100000 >"$work/$variant.whole.json"
    stop=$(date +%s%N)
    awk -v a="$start" -v b="$stop" 'BEGIN{printf "%.3f\n",(b-a)/1e9}' >"$work/$variant.whole.time"
    for mode in unit whole; do
        jq -e '.all_other_instances_identical and .counts.omitted == 0
            and .counts.parent_instances == (.counts.identical + .counts.modified + .counts.removed)
            and .counts.candidate_instances == (.counts.identical + .counts.modified + .counts.added)' "$work/$variant.$mode.json" >/dev/null
        jq -r '.changes[]|select(.kind=="instance")|.identity' "$work/$variant.$mode.json" | sort -u >"$work/$variant.$mode.ids"
    done
    diff -u "$work/$variant.whole.ids" "$work/$variant.unit.ids"
    test -s "$work/$variant.whole.ids"
    printf '%s changed=%s unit_seconds=%s whole_seconds=%s\n' "$variant" "$(wc -l <"$work/$variant.whole.ids")" "$(cat "$work/$variant.unit.time")" "$(cat "$work/$variant.whole.time")"
done
jq -e '.counts.modified==1 and .counts.by_kind["unit-interface"]==0
    and ([.unit_claims[]|select(.unit!="core" and (.claim|startswith("identical-authenticated")))]|length)==7' "$work/s-body.unit.json" >/dev/null
jq -e '[.unit_claims[]|select(.dependency_changed==true)]|length==7' "$work/s-generic.unit.json" >/dev/null
jq -e '[.unit_claims[]|select(.dependency_changed==true)]|length==7' "$work/s-interface.unit.json" >/dev/null
unit s-body s-parent >"$work/s-body.human"
cat "$work/s-body.human"
# A unit manifest is admitted by its relative path and contents, not a source suffix.
for name in UNITS units.manifest; do
    for variant in s-parent s-body; do
        rm -rf "$work/m-$variant"
        cp -R "$work/$variant" "$work/m-$variant"
        mv "$work/m-$variant/units.vva" "$work/m-$variant/$name"
    done
    "$compiler" certificate "$name" --against "$name" --unit-builds --source-dir "$work/m-s-body" \
        --against-source-dir "$work/m-s-parent" --library-dir "$library" --against-library-dir "$library" \
        "${store[@]}" >"$work/manifest-name.human"
    diff -u "$work/s-body.human" "$work/manifest-name.human"
done
# The manifest is opened beneath the granted root on both sides and in the final
# rehash: a directory link or leaf link out of the root, a FIFO, a directory and
# lexical escapes are refused before any manifest byte is read (a FIFO must not
# block), and a source alias spelling cannot pass the duplicate-source check.
hostile=$work/hostile
rm -rf "$hostile" "$work/outside"
cp -R "$work/s-parent" "$hostile"
cp -R "$work/s-parent" "$work/outside"
mv "$work/outside/units.vva" "$work/outside/UNITS"
ln -s ../outside "$hostile/link"
ln -s ../outside/UNITS "$hostile/LEAF"
mkfifo "$hostile/PIPE"
mkdir "$hostile/DIR"
expect_manifest_refusal() {
    local manifest=$1 pattern=$2 order status
    for order in current against; do
        if [[ $order == current ]]; then pair=("$manifest" --against units.vva); else pair=(units.vva --against "$manifest"); fi
        status=0
        timeout 120 "$compiler" certificate "${pair[@]}" --unit-builds --source-dir "$hostile" --against-source-dir "$hostile" \
            --library-dir "$library" --against-library-dir "$library" "${store[@]}" >"$work/hostile.out" 2>"$work/hostile.err" || status=$?
        if [[ $status == 0 || $status == 124 ]]; then echo "manifest $manifest ($order) status $status" >&2; exit 1; fi
        grep -Fq "$pattern" "$work/hostile.err" || { cat "$work/hostile.err" >&2; exit 1; }
    done
    status=0
    timeout 120 "$compiler" check-units "$manifest" --source-dir "$hostile" --library-dir "$library" "${store[@]}" >"$work/hostile.out" 2>"$work/hostile.err" || status=$?
    if [[ $status == 0 || $status == 124 ]]; then echo "check-units $manifest status $status" >&2; exit 1; fi
    grep -Fq "$pattern" "$work/hostile.err" || { cat "$work/hostile.err" >&2; exit 1; }
}
"$compiler" check-units units.vva --source-dir "$hostile" --library-dir "$library" "${store[@]}" >"$work/hostile.control"
expect_manifest_refusal link/UNITS 'open manifest directory beneath source root'
expect_manifest_refusal LEAF 'open regular manifest'
expect_manifest_refusal PIPE 'open regular manifest'
expect_manifest_refusal DIR 'open regular manifest'
# A suffix-shaped SOURCE is scoped like any input (./units.vva names units.vva);
# a manifest name keeps its spelling, so a ., .. or empty component is refused.
for escape in ../outside/UNITS ./UNITS "$work/outside/UNITS" link//UNITS link/../UNITS; do
    expect_manifest_refusal "$escape" 'unit manifest must be a relative path beneath --source-dir'
done
alias=$work/alias
rm -rf "$alias"
cp -R "$work/s-parent" "$alias"
first=$(sed -n 's/.*"\([a-z_]*\)=\([a-z_]*\.vva\)".*/\1=\2/p' "$alias/units.vva" | head -n 1)
source_file=${first#*=}
sed -i "s|\"$first\"|\"$first\", \"alias_unit=./$source_file\"|" "$alias/units.vva"
grep -Fq "alias_unit=./$source_file" "$alias/units.vva"
if "$compiler" check-units units.vva --source-dir "$alias" --library-dir "$library" "${store[@]}" >"$work/alias.out" 2>"$work/alias.err"; then
    echo "alias source spelling accepted" >&2; exit 1
fi
grep -Fq 'sources are relative .vva paths without ., .. or empty components' "$work/alias.err" || { cat "$work/alias.err" >&2; exit 1; }
# Unit sources, their modules and library files are admitted as regular files
# beneath their roots on both certificate sides, including when a warmed receipt
# pins identical bytes: a same-content link or a FIFO (which must not block) is
# refused, while the warmed regular fixture still certifies.
regular_fixture() {
    local name=$1
    rm -rf "$work/$name" "$work/$name-library"
    cp -R "$work/s-parent" "$work/$name"
    cp -R "$library" "$work/$name-library"
    sed -i '1i mod extra;' "$work/$name/core.vva"
    printf '%s\n' 'pub fn probe() -> i64 { 1i64 }' >"$work/$name/extra.vva"
    "$compiler" check-units units.vva --source-dir "$work/$name" --library-dir "$work/$name-library" "${store[@]}" >"$work/$name.warm"
}
certify_pair() {
    local current=$1 against=$2
    timeout 120 "$compiler" certificate units.vva --against units.vva --unit-builds \
        --source-dir "$work/$current" --library-dir "$work/$current-library" \
        --against-source-dir "$work/$against" --against-library-dir "$work/$against-library" "${store[@]}"
}
regular_fixture u-control
certify_pair u-control u-control >"$work/u-control.cert"
grep -Fq 'certificate v1 level=checked-ir' "$work/u-control.cert"
for hostile in source-link source-fifo module-link module-fifo library-link library-fifo; do
    regular_fixture "u-$hostile"
    case $hostile in
        source-*) leaf=$work/u-$hostile/core.vva ;;
        module-*) leaf=$work/u-$hostile/extra.vva ;;
        library-*) leaf=$work/u-$hostile-library/lib.vva ;;
    esac
    mv "$leaf" "$leaf.real"
    case $hostile in
        *-link) ln -s "$(basename "$leaf").real" "$leaf" ;;
        *-fifo) mkfifo "$leaf" ;;
    esac
    for order in current against; do
        if [[ $order == current ]]; then pair=("u-$hostile" u-control); else pair=(u-control "u-$hostile"); fi
        status=0
        certify_pair "${pair[@]}" >"$work/u-hostile.out" 2>"$work/u-hostile.err" || status=$?
        if [[ $status == 0 || $status == 124 ]]; then echo "unit $hostile ($order) status $status" >&2; exit 1; fi
        grep -Fq 'open regular input' "$work/u-hostile.err" || { cat "$work/u-hostile.err" >&2; exit 1; }
    done
done
# Phase control: a watcher waits until the fresh unit load has read core.vva
# (its first close) and only then swaps that leaf for a FIFO, while the unit is
# still being elaborated and checked. The post-check comparison must refuse the
# FIFO through the regular route rather than block on it (status 124), and it
# must be that comparison, not the load or the final check, that refuses. A cold
# store keeps any receipt read from closing core.vva before the load does.
cat >"$work/swap.c" <<'C'
#include <stdio.h>
#include <sys/inotify.h>
#include <sys/stat.h>
#include <unistd.h>
int main(int argc, char **argv) {
    char event[4096];
    int fd = inotify_init1(IN_CLOEXEC);
    if (argc != 3 || fd < 0 || inotify_add_watch(fd, argv[1], IN_CLOSE_NOWRITE) < 0) return 2;
    FILE *ready = fopen(argv[2], "w");
    if (!ready || fclose(ready) != 0) return 2;
    if (read(fd, event, sizeof event) <= 0) return 2;
    if (unlink(argv[1]) != 0 || mkfifo(argv[1], 0600) != 0) return 2;
    return 0;
}
C
gcc -O1 -o "$work/swap" "$work/swap.c"
for order in current against; do
    phase=u-phase-$order
    regular_fixture "$phase"
    rm -rf "$work/phase-store"; mkdir "$work/phase-store"
    rm -f "$work/swap.ready"
    "$work/swap" "$work/$phase/core.vva" "$work/swap.ready" & swapper=$!
    for _ in $(seq 100); do [[ -e $work/swap.ready ]] && break; sleep 0.05; done
    [[ -e $work/swap.ready ]] || { echo 'phase watcher did not start' >&2; exit 1; }
    if [[ $order == current ]]; then pair=("$phase" u-control); else pair=(u-control "$phase"); fi
    status=0
    timeout 120 "$compiler" certificate units.vva --against units.vva --unit-builds \
        --source-dir "$work/${pair[0]}" --library-dir "$work/${pair[0]}-library" \
        --against-source-dir "$work/${pair[1]}" --against-library-dir "$work/${pair[1]}-library" \
        --store "$work/phase-store" --store-key "$work/key" >"$work/phase.out" 2>"$work/phase.err" || status=$?
    if kill -0 "$swapper" 2>/dev/null; then kill "$swapper"; wait "$swapper" || true; echo "phase watcher saw no close ($order)" >&2; exit 1; fi
    wait "$swapper" || { echo "phase watcher failed ($order)" >&2; exit 1; }
    [[ -p $work/$phase/core.vva ]] || { echo "phase swap did not happen ($order)" >&2; exit 1; }
    if [[ $status == 0 || $status == 124 ]]; then echo "phase $order status $status" >&2; cat "$work/phase.err" >&2; exit 1; fi
    grep -Fq 'unit sources changed during checking' "$work/phase.err" || { cat "$work/phase.err" >&2; exit 1; }
done
for variant in s-guard d-guard; do
    parent=${variant:0:1}-parent
    if unit "$variant" "$parent" --policy --limit 0 --format json >"$work/$variant.policy.json" 2>"$work/$variant.policy.err"; then
        echo "policy unexpectedly accepted $variant" >&2; exit 1
    fi
    grep -q 'E_CERTIFICATE_POLICY' "$work/$variant.policy.err"
    jq -e '.counts.omitted>0 and (.changes|length)==0' "$work/$variant.policy.json" >/dev/null
done
if unit s-body s-parent --refactor --limit 0 >"$work/refactor.out" 2>"$work/refactor.err"; then
    echo 'refactor unexpectedly accepted body edit' >&2; exit 1
fi
grep -q 'E_CERTIFICATE_POLICY' "$work/refactor.err"
# A wider declared ceiling without a gained reachable effect is permitted.
unit d-widen d-parent --policy --limit 0 >/dev/null
# Actual host-effect gains must refuse; added/removed instances appear once in
# human output, although all category counts and JSON rows remain present.
for variant in p-parent p-effect; do
    mkdir "$work/$variant"
    cat >"$work/$variant/units.vva" <<'MANIFEST'
const UNITS: &[&str] = &["app=app.vva"];
const DEPENDS: &[&str] = &[];
const ENTRY: &str = "app::main";
MANIFEST
done
cat >"$work/p-parent/app.vva" <<'SOURCE'
fn old_only() -> i64 { 1 }
pub fn main(mut world: World) {
    assert_eq!(old_only(), 1);
    world.stdout().write(b"ok");
}
SOURCE
cat >"$work/p-effect/app.vva" <<'SOURCE'
fn new_only() -> i64 { 2 }
pub fn main(mut world: World) {
    assert_eq!(new_only(), 2);
    world.stdout().write(b"ok");
    world.stderr().write(b"new");
}
SOURCE
unit p-effect p-parent --limit 100000 >"$work/p-effect.human"
test "$(grep -c '^added .*new_only' "$work/p-effect.human")" = 1
test "$(grep -c '^removed .*old_only' "$work/p-effect.human")" = 1
test "$(grep -c 'old_only\|new_only' "$work/p-effect.human")" = 2
grep -q '^1 changed functions; 1 added functions; 1 removed functions;' "$work/p-effect.human"
if unit p-effect p-parent --policy --limit 0 --format json >"$work/p-effect.policy.json" 2>"$work/p-effect.policy.err"; then
    echo 'policy unexpectedly accepted host effect gain' >&2; exit 1
fi
grep -q 'new reachable host effects=' "$work/p-effect.policy.err"
jq -e '.counts.omitted>0 and (.changes|length)==0' "$work/p-effect.policy.json" >/dev/null
echo 'PASS unit certificate changed-set, presence and policy controls'
