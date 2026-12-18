#!/usr/bin/env bash
# Real checker partition: exact unit reuse, live relink, admission and effect closure.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
library=$PWD/library
umask 077
mkdir -p target
work=$(mktemp -d "$PWD/target/compiler-check-units.XXXXXX")
cleanup() {
    status=$?
    if ((status)); then
        for f in "$work"/*.log; do
            [[ ! -f $f ]] || { echo "=== $f" >&2; grep -E '^E_|E_[A-Z]+ |^VELVALIA_UNITS|^VELVALIA_UNIT_DETAIL|^wall=' "$f" | tail -30 >&2 || :; }
        done
    fi
    if ((status)) || [[ ${VELVALIA_COMPILER_CHECK_KEEP:-0} == 1 ]]; then
        echo "retained_fixture=$work"
    else rm -rf "$work"; fi
    exit "$status"
}
trap cleanup EXIT
fail() { echo "compiler-check-units: $*" >&2; exit 1; }
sh tools/stage-compiler-check-units.sh "$work/source"
mkdir "$work/store" "$work/whole-store"
head -c 32 /dev/urandom > "$work/key"
common=(--source-dir "$work/source" --library-dir "$library" --store-key "$work/key")
kernel=$work/source/compiler_check/check/kernel.vva
foundation=$work/source/compiler_ir/mod.vva
probe=$work/source/compiler_check_probe.vva
cp "$kernel" "$work/kernel.original"
cp "$foundation" "$work/foundation.original"
cp "$probe" "$work/probe.original"
measure() {
    local phase=$1; shift
    cat /proc/loadavg > "$work/$phase.load.before"
    local status=0
    /usr/bin/time -f 'wall=%e cpu_user=%U cpu_sys=%S rss_kb=%M' "$@" > "$work/$phase.log" 2>&1 || status=$?
    cat /proc/loadavg > "$work/$phase.load.after"
    return "$status"
}
build() {
    local phase=$1
    measure "$phase" "$compiler" build-units units.vva "${common[@]}" --store "$work/store" --grant out --stats -o "$work/$phase.image"
    "$work/$phase.image" > "$work/$phase.output"
    sha256sum "$work/$phase.image" > "$work/$phase.sha256"
    wc -c < "$work/$phase.image" > "$work/$phase.bytes"
}
whole() {
    local phase=$1
    measure "$phase" "$compiler" build whole.vva "${common[@]}" --store "$work/whole-store" --grant out --stats -o "$work/$phase.image"
    "$work/$phase.image" > "$work/$phase.output"
    sha256sum "$work/$phase.image" > "$work/$phase.sha256"
    wc -c < "$work/$phase.image" > "$work/$phase.bytes"
}
counts() { grep -Fq "VELVALIA_UNITS checked=$2 reused=$3 emitted=$4 total=3" "$work/$1.log" || fail "$1 unit counts"; }
# D/F: fresh and repeated source, then a same-width private diagnostic change.
build cold; counts cold 3 0 3
whole whole-cold
cmp "$work/cold.output" "$work/whole-cold.output"
"$compiler" run whole.vva "${common[@]}" --no-store --grant out --engine interpreter > "$work/interpreter.output"
cmp "$work/cold.output" "$work/interpreter.output"
build noop; counts noop 0 3 0
whole whole-noop
cmp "$work/cold.image" "$work/noop.image"
cmp "$work/noop.output" "$work/whole-noop.output"
# The positive probe intentionally checks Return from an undeclared local.
grep -Fq 'local index is not declared' "$work/cold.output" || fail 'unexpected original diagnostic'
sed -i 's/local index is not declared/local index is not defined /' "$kernel"
build body; counts body 1 2 1
whole whole-body
grep -Fq 'local index is not defined' "$work/body.output" || fail 'changed checker body was not linked'
cmp "$work/body.output" "$work/whole-body.output"
cmp -s "$work/cold.image" "$work/body.image" && fail 'changed checker image unchanged'
# A genuine exported authority-ceiling edit; the caller has no file_close
# permission, and must be independently refused rather than relink stale code.
sed -i '/^#\[authority()\]$/{N;/\npub fn proved_result_bounds(/s/authority()/authority(file_close)/;P;D;}' "$kernel"
grep -B1 '^pub fn proved_result_bounds(' "$kernel" | grep -Fq '#[authority(file_close)]' || fail 'ceiling mutation did not apply'
# Refusal preserves an already published image.
cp "$work/body.image" "$work/previous.image"
if measure interface "$compiler" build-units units.vva "${common[@]}" --store "$work/store" --grant out --stats -o "$work/body.image"; then
    fail 'interface mutation did not invalidate the consumer'
fi
grep -Eq 'E_AUTHORITY function compiler_check_probe::main.*file_close' "$work/interface.log" || fail 'interface refusal not an authority diagnostic'
cmp "$work/previous.image" "$work/body.image"
if measure whole-interface "$compiler" build whole.vva "${common[@]}" --store "$work/whole-store" --grant out --stats -o "$work/whole-body.image"; then
    fail 'monolithic interface mutation accepted'
fi
cp "$work/kernel.original" "$kernel"
# F: receipts are diagnostic observations, not proof authority.
detail() { grep -F "VELVALIA_UNIT_DETAIL name=$2 " "$work/$1.log"; }
field() { detail "$1" "$2" | tr ' ' '\n' | sed -n "s/^$3=//p"; }
for phase in cold noop body; do
    grep -F 'VELVALIA_UNIT_AUTHORITY unit=compiler_check function=compiler_check::check::kernel::check_all declared="" host=""' "$work/$phase.log"
    grep -F 'VELVALIA_UNIT_AUTHORITY unit=compiler_check function=compiler_check::check::kernel::proved_result_bounds declared="" host=""' "$work/$phase.log"
done
for unit in compiler_ir compiler_check compiler_check_probe; do
    test "$(field cold "$unit" checked_bodies)" -gt 0
    test "$(field noop "$unit" checked_bodies)" = 0
    for key in input interface body object object_key; do
        test "$(field cold "$unit" "$key")" = "$(field noop "$unit" "$key")"
    done
done
for unit in compiler_ir compiler_check_probe; do
    test "$(field body "$unit" checked_bodies)" = 0
    for key in interface body object object_key; do
        test "$(field cold "$unit" "$key")" = "$(field body "$unit" "$key")"
    done
done
test "$(field body compiler_check checked_bodies)" -gt 0
test "$(field cold compiler_check interface)" = "$(field body compiler_check interface)"
test "$(field cold compiler_check body)" != "$(field body compiler_check body)"
test "$(field cold compiler_check object)" != "$(field body compiler_check object)"
# C: directly and transitively reachable host operations. The positive
# control has the same typed capability and the same body, but a wide ceiling.
cat >> "$foundation" <<'SOURCE'
#[authority(stdout_write)]
pub fn effect(out: &mut Stdout) { out.write(b"effect\n"); }
pub struct OwnedOutput { pub out: Stdout }
impl Drop for OwnedOutput {
    fn drop(&mut self) { self.out.write(b"cleanup\n"); }
}
SOURCE
reject_effect() {
    local phase=$1
    if measure "$phase" "$compiler" check-units units.vva "${common[@]}" --store "$work/store" --stats; then fail "$phase accepted"; fi
    grep -E 'E_AUTHORITY.*stdout_write' "$work/$phase.log" || fail "$phase did not refuse host authority"
}
cat >> "$kernel" <<'SOURCE'
#[authority()]
pub fn effect_probe(out: &mut Stdout) { out.write(b"direct\n"); }
SOURCE
reject_effect direct
cp "$work/kernel.original" "$kernel"
cat >> "$kernel" <<'SOURCE'
#[authority()]
pub fn effect_probe(out: &mut Stdout) { crate::compiler_ir::effect(out); }
SOURCE
reject_effect transitive
cp "$work/kernel.original" "$kernel"
cat >> "$kernel" <<'SOURCE'
#[authority()]
pub fn effect_probe(value: crate::compiler_ir::OwnedOutput) { drop(value); }
SOURCE
reject_effect cleanup
cp "$work/kernel.original" "$kernel"
cat >> "$kernel" <<'SOURCE'
#[authority(stdout_write)]
pub fn effect_probe(out: &mut Stdout) { crate::compiler_ir::effect(out); }
#[authority(stdout_write)]
pub fn cleanup_probe(value: crate::compiler_ir::OwnedOutput) { drop(value); }
SOURCE
# Expose the injected positive-control APIs only in this staged mutant.
printf '\npub use self::kernel::{effect_probe, cleanup_probe};\n' >> "$work/source/compiler_check/check.vva"
sed -i '/pub fn main(mut out: Stdout) {/a\    check::effect_probe(\&mut out);' "$probe"
# Run typed positive host-bearing control; the destructor is independently checked.
build host-control
grep -Fxq effect "$work/host-control.output" || fail 'positive host-bearing control did not execute'
# Restore the actual production facade and probe before imported-privacy attacks.
sh tools/stage-compiler-check-units.sh "$work/source"
for attack in field restore; do
    cp "$work/probe.original" "$probe"
    if [[ $attack == field ]]; then
        printf '\nfn forge(value: check::CheckedProgram) -> ir::Program { value.program }\n' >> "$probe"
    else
        cat >> "$probe" <<'SOURCE'
fn forge(domain: &crate::compiler_ir::reuse::ProofDomain, payload: crate::compiler_ir::reuse::VerifiedPayload) -> Option<check::units::Interface> {
    check::units::Interface::restore_driver(domain, "p", "i", &[], payload)
}
SOURCE
    fi
    if measure "privacy-$attack" "$compiler" build-units units.vva "${common[@]}" --store "$work/store" --grant out --stats -o "$work/attack.image"; then fail "unit privacy $attack accepted"; fi
    grep -Fq E_PRIVACY "$work/privacy-$attack.log" || fail "unit privacy $attack wrong diagnostic"
done
echo 'ok real compiler checker units (reuse, live relink, authority, privacy)'
for phase in cold noop body interface whole-cold whole-noop whole-body whole-interface; do
    printf '%s ' "$phase"
    grep '^wall=' "$work/$phase.log"
done
