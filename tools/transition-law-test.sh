#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
compiler=${1:-target/velvalia}
fixtures=formal/examples/import-law/transition
mkdir -p target
tmp=$(mktemp -d "$PWD/target/transition-law.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/src" "$tmp/store"
key=$(XDG_STATE_HOME="$tmp/state" sh tools/store-key.sh)
cp "$fixtures/client.vva" "$fixtures/units.vva" "$tmp/src/"
build() {
    "$compiler" build-units units.vva --source-dir "$tmp/src" --store "$tmp/store" \
        --store-key "$key" --grant output -o "$tmp/image" --stats
}
accept() {
    build >"$tmp/log" 2>&1 || { cat "$tmp/log"; exit 1; }
    grep -F '"unit_transition_valid_states":512' "$tmp/log" >/dev/null
    grep -F 'VELVALIA_UNITS ' "$tmp/log"
    sed -n 's/.*"unit_transition_replay_ms":\([^,}]*\).*/transition replay \1 ms/p' "$tmp/log"
    "$tmp/image" >"$tmp/actual"
    cmp "$tmp/expected" "$tmp/actual"
}
refuse() {
    if build >"$tmp/log" 2>&1; then echo "unexpected publication ($1)" >&2; exit 1; fi
    grep -F "E_UNIT_LAW $1" "$tmp/log" || { cat "$tmp/log"; exit 1; }
    cmp "$tmp/image" "$tmp/previous"
}
provider="$tmp/src/counter.vva"
printf '1\n' >"$tmp/expected"
printf '%s\n' 'pub mod counter; pub mod client; fn main(output: Stdout) { client::main(output); }' >"$tmp/src/probe.vva"
for layout in counter remaining; do
    cp "$fixtures/$layout.vva" "$provider"
    accept
    identity=$(sed -n 's/^VELVALIA_UNIT_DETAIL name=counter .* interface=\([0-9a-f]*\) .*/\1/p' "$tmp/log")
    test "${#identity}" -eq 64
    if [ "$layout" = counter ]; then
        interface=$identity
    else
        test "$identity" = "$interface"
        grep -F 'name=client disposition=reused' "$tmp/log" >/dev/null
    fi
    cp "$tmp/image" "$tmp/previous"
    accept
    grep -F 'checked=0 reused=2 emitted=0' "$tmp/log"
    cmp "$tmp/image" "$tmp/previous"
    "$compiler" run probe.vva --source-dir "$tmp/src" --engine interpreter --grant output >"$tmp/actual"
    cmp "$tmp/expected" "$tmp/actual"
done

# The wrong provider is executable when the client removes its requirement.
sed 's/s.full = true/s.full = false/' "$fixtures/counter.vva" >"$provider"
sed '/TRANSITION_LAW/d' "$fixtures/units.vva" >"$tmp/src/units.vva"
"$compiler" build-units units.vva --source-dir "$tmp/src" --store "$tmp/store" \
    --store-key "$key" --grant output -o "$tmp/unconstrained"
"$tmp/unconstrained" >"$tmp/actual"
printf '%s\n' -255 >"$tmp/wrong"
cmp "$tmp/actual" "$tmp/wrong"
"$compiler" run probe.vva --source-dir "$tmp/src" --engine interpreter --grant output >"$tmp/actual"
cmp "$tmp/actual" "$tmp/wrong"
cp "$fixtures/units.vva" "$tmp/src/units.vva"
mv "$tmp/store" "$tmp/old-store"
mkdir "$tmp/store"
refuse 'transition at model state 255 expected 256, observed 0'
grep -F 'name=counter disposition=checked' "$tmp/log"
refuse 'transition at model state 255 expected 256, observed 0'
grep -F 'name=counter disposition=reused' "$tmp/log"

# Exercise all full encodings. This fault is invisible to constructor traces.
sed 's/if s.full { panic!/if s.full \&\& s.digit == 42u8 { return; } if s.full { panic!/' "$fixtures/counter.vva" >"$provider"
refuse 'transition exit refused at model state 256'

# A named trap still owes its abstract postcondition. The reader is checked
# independently of the provider's representation function.
sed 's/if s.full { panic!/if s.full { s.full = false; panic!/' "$fixtures/counter.vva" >"$provider"
refuse 'transition at model state 256 expected 256, observed 0'
sed 's/pub fn read(s: \&Counter) -> i64 { represent(s) }/pub fn read(s: \&Counter) -> i64 { if s.full { 0i64 } else { represent(s) } }/' \
    "$fixtures/counter.vva" >"$provider"
refuse 'reader differs from relation at model state 256'

# A client can write a public field and reach a state the constructor never produces.
sed -e 's/full: bool }/full: bool, pub bad: bool }/' \
    -e 's/full: false }/full: false, bad: false }/' \
    -e '/fn represent(/s/if s.full/if s.bad { 257i64 } else if s.full/' "$fixtures/counter.vva" >"$provider"
refuse 'receiver abstraction leaves its declared domain'
# The law must cover the provider's callable surface, even when the client
# uses only the selected operations and the representation is private.
sed 's/pub bad: bool/bad: bool/' "$provider" >"$tmp/private.vva"
mv "$tmp/private.vva" "$provider"
printf '%s\n' 'pub fn corrupt(s: &mut Counter) { s.bad = true; }' >>"$provider"
refuse 'extra provider export counter::corrupt'

# The strict policy also observes storing the result of a helper call.
for assignment in '0u8' 's.digit' 'zero()'; do
    sed "s/if s.full { panic!/if s.full { s.digit = $assignment; panic!/" "$fixtures/counter.vva" >"$provider"
    if [ "$assignment" = 'zero()' ]; then printf '%s\n' 'fn zero() -> u8 { 0u8 }' >>"$provider"; fi
    cp "$fixtures/units.vva" "$tmp/src/units.vva"
    accept
    cp "$tmp/image" "$tmp/previous"
    sed 's/represent full"/represent full no-write-on-failure"/' "$fixtures/units.vva" >"$tmp/src/units.vva"
    refuse 'receiver write on failure at model state 256'
done
# If the helper itself traps, the store never executes.
sed 's/if s.full { panic!("full"); }/if s.full { s.digit = stop(); }/' "$fixtures/counter.vva" >"$provider"
printf '%s\n' 'fn stop() -> u8 { panic!("full"); }' >>"$provider"
accept
cp "$fixtures/counter.vva" "$provider"
accept
cp "$tmp/image" "$tmp/previous"
sed 's/digit: seed/digit: 0u8/' "$fixtures/counter.vva" >"$provider"
refuse 'constructor relation refused at input 1'
cp "$fixtures/counter.vva" "$provider"
sed 's/count + 1i64/count/' "$fixtures/client.vva" >"$tmp/src/client.vva"
refuse 'transition at model state 0 expected 0, observed 1'
# An imported model cannot let the provider choose both sides of the claim.
sed 's/client::next/counter::next/' "$fixtures/units.vva" >"$tmp/src/units.vva"
refuse 'transition roles must bind client model and one distinct provider'
cp "$fixtures/units.vva" "$tmp/src/units.vva"
for expression in 'first.digit' 'crate::counter::Counter { digit: 4u8, full: false }' 'crate::counter::represent(&first)'; do
    awk -v expr="$expression" '/let before =/ {print "    let _ = " expr ";"} {print}' \
        "$fixtures/client.vva" >"$tmp/src/client.vva"
    if build >"$tmp/log" 2>&1; then echo "unexpected client access to $expression" >&2; exit 1; fi
    grep -F E_PRIVACY "$tmp/log"
    cmp "$tmp/image" "$tmp/previous"
done
cp "$fixtures/client.vva" "$tmp/src/client.vva"
"$compiler" check-units units.vva --source-dir "$tmp/src" --store "$tmp/store" --store-key "$key"
printf 'ok authored mutable import law, shared provider interface %s\n' "$interface"
