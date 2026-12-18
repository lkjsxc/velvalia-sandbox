#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
compiler=${1:-target/velvalia}
fixtures=formal/examples/import-law/reader
offset="$fixtures/offset.vva"
mkdir -p target
tmp=$(mktemp -d "$PWD/target/reader-law.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/src"
key=$(XDG_STATE_HOME="$tmp/state" sh tools/store-key.sh)
cp "$fixtures/client.vva" "$fixtures/units.vva" "$fixtures/whole.vva" "$tmp/src/"
provider="$tmp/src/owner.vva"
printf '42\n' >"$tmp/expected"

build() {
    "$compiler" build-units units.vva --source-dir "$tmp/src" --store "$store" \
        --store-key "$key" --grant out -o "$tmp/image" --stats
}

accept() {
    if ! build >"$tmp/log" 2>&1 ||
        ! grep -Eq '"unit_transition_valid_states":'"$1"'[,}]' "$tmp/log" ||
        ! "$tmp/image" >"$tmp/actual" || ! cmp "$tmp/expected" "$tmp/actual"; then
        printf 'FAIL Reader case %s\n' "${2:-publication}" >&2
        cat "$tmp/log" >&2
        exit 1
    fi
}

sample() {
    accept "$4" "$1 $2"
    grep -F "$3" "$tmp/log" >/dev/null || { cat "$tmp/log"; exit 1; }
    sed -n "s/.*\"unit_transition_replay_ms\":\([^,}]*\).*/reader replay $1 $2 \\1 ms/p" "$tmp/log"
}

# If continue falls through to break, replay sees one octet in place of eight.
sed '/^pub fn fixed/,$d' "$offset" >"$provider"
cat >>"$provider" <<'EOF'
pub fn fixed<'a>(reader: &mut Reader<'a>) -> Option<usize> {
    let bytes = Reader::take(reader, 8, true)?;
    let mut value = 0usize;
    let mut i = 0usize;
    loop {
        if i < bytes.len() {
            value |= (bytes[i] as usize) << (8 * i);
            i += 1;
            continue;
        }
        break;
    }
    Some(value)
}
EOF
store="$tmp/fixed-continue"
mkdir "$store"
sample fixed-continue cold 'checked=2 reused=0 emitted=2' 8

# Each pair uses a fresh store, followed by the same authenticated unit bodies.
for layout in offset remaining; do
    cp "$fixtures/$layout.vva" "$provider"
    for pair in 1 2 3; do
        store="$tmp/$layout-$pair"
        mkdir "$store"
        sample "$layout" "cold-$pair" 'checked=2 reused=0 emitted=2' 8
        cp "$tmp/image" "$tmp/previous"
        sample "$layout" "warm-$pair" 'checked=0 reused=2 emitted=0' 8
        cmp "$tmp/image" "$tmp/previous"
    done
    "$compiler" run whole.vva --source-dir "$tmp/src" --engine interpreter >"$tmp/actual"
    cmp "$tmp/expected" "$tmp/actual"
done

# Switch provider with the same checked client and the same authenticated store.
store="$tmp/offset-1"
cp "$fixtures/offset.vva" "$provider"
accept 8
identity=$(sed -n 's/^VELVALIA_UNIT_DETAIL name=owner .* interface=\([0-9a-f]*\) .*/\1/p' "$tmp/log")
test "${#identity}" -eq 64
cp "$fixtures/remaining.vva" "$provider"
accept 8
grep -F "interface=$identity" "$tmp/log" | grep -F 'name=owner disposition=checked'
grep -F 'name=client disposition=reused' "$tmp/log"
cp "$tmp/image" "$tmp/previous"

refuse() {
    if build >"$tmp/log" 2>&1; then
        printf 'unexpected Reader publication (%s)\n' "${3:-$1}" >&2
        exit 1
    fi
    grep -F 'E_UNIT_LAW ' "$tmp/log" | grep -F "$1" >"$tmp/diagnostic" || { cat "$tmp/log"; exit 1; }
    if [ -n "${2:-}" ]; then
        grep -E "(^|/)$2: E_UNIT_LAW " "$tmp/diagnostic" || { cat "$tmp/log"; exit 1; }
    else
        cat "$tmp/diagnostic"
    fi
    cmp "$tmp/image" "$tmp/previous"
}

refuse_pair() {
    store="$tmp/refuse-$1"
    mkdir "$store"
    refuse "$2" "${3:-}" "$1 cold"
    grep -F 'name=owner disposition=checked' "$tmp/log"
    grep -F 'name=client disposition=checked' "$tmp/log"
    refuse "$2" "${3:-}" "$1 warm"
    grep -F 'name=owner disposition=reused' "$tmp/log"
    grep -F 'name=client disposition=reused' "$tmp/log"
}

sed 's/i < bytes.len()/i <= bytes.len()/' "$offset" >"$provider"
refuse_pair read-past-end 'reader replay in owner::fixed: unproved input byte index' 'owner\.vva:31:19'
sed 's/else if exact { return None; }/else if exact { reader.cursor = len; return None; }/' "$offset" >"$provider"
refuse_pair consume-on-failure 'reader cursor differs'
sed '/let bytes = Reader::take(reader, 8, true)?;/,$d' "$offset" >"$provider"
printf '    let _ = Reader::take(reader, 8, true);\n    None\n}\n' >>"$provider"
refuse_pair always-short 'reader success or failure differs'
sed 's/{ at + n }/{ if exact { at + n } else { at } }/' "$offset" >"$provider"
refuse_pair short-up-to 'reader cursor differs'
sed '/Some(\&reader.data\[at\.\.end\])/i\    if n <= 0usize { return Some(\&reader.data[0..0]); }' "$offset" >"$provider"
refuse_pair empty-origin 'reader returned different input endpoints'
sed 's/(8 \* i)/(8 * (7 - i))/' "$offset" >"$provider"
refuse_pair reversed-word 'reader returned a different input octet or bit position'
sed 's/cursor: len - len/cursor: len/' "$offset" >"$provider"
refuse_pair nonzero-start 'reader constructor did not establish position zero'
sed 's/cursor: len - len/cursor: 1usize/' "$offset" >"$provider"
refuse_pair invalid-cursor 'reader cursor left its representation domain'
sed 's/{ reader.cursor }/{ if reader.cursor < 1 { reader.cursor } else { reader.data.len() - reader.cursor } }/' "$offset" >"$provider"
refuse_pair mixed-encoding 'reader abstraction changes its encoding across branches'
cp "$offset" "$provider"
printf '\npub fn rewind(reader: &mut Reader) { let _ = Reader::take(reader, 0usize, true); }\n' >>"$provider"
refuse_pair extra-export 'extra provider export owner::rewind'
cp "$offset" "$provider"
sed 's/(true, left, len)/(true, left, p)/' "$fixtures/client.vva" >"$tmp/src/client.vva"
refuse_pair invalid-model 'client emitted an invalid successful reader interval'
cp "$fixtures/client.vva" "$tmp/src/client.vva"
# A different Reader's cursor is outside the selected receiver's frame.
sed 's/    Reader { data, cursor: len - len }/    let mut reader = Reader { data, cursor: len };\n    reader.cursor = len - len;\n    reader/' "$offset" >"$provider"
refuse_pair outside-frame 'write outside the receiver cursor' 'owner\.vva:6:5'

# Both exact projections still work when take's unused up-to mode is wrong.
# Use the for-loop provider to isolate role selection.
cp "$fixtures/client-bytes.vva" "$tmp/src/client.vva"
sed 's/else { len }/else { at }/' "$fixtures/remaining.vva" >"$provider"
store="$tmp/bytes-only"
mkdir "$store"
sample bytes-only cold 'checked=2 reused=0 emitted=2' 4
cp "$tmp/image" "$tmp/previous"
sample bytes-only warm 'checked=0 reused=2 emitted=0' 4
cmp "$tmp/image" "$tmp/previous"
"$compiler" run whole.vva --source-dir "$tmp/src" --engine interpreter >"$tmp/actual"
cmp "$tmp/expected" "$tmp/actual"
sed -i 's/Some(bytes\[0\])/Some(42u8)/' "$provider"
refuse_pair wrong-byte 'reader did not return the input octets' 'owner\.vva:21:5'

# Moving byte behind an authenticated adapter must preserve the obligation.
cp "$tmp/src/units.vva" "$tmp/original-units.vva"
sed -e 's/"client=client.vva"/"adapter=adapter.vva", "client=client.vva"/' \
    -e 's/"client=owner"/"adapter=owner", "client=owner", "client=adapter"/' \
    "$tmp/original-units.vva" >"$tmp/src/units.vva"
cat >"$tmp/src/adapter.vva" <<'EOF'
use crate::owner::{self, Reader};

pub fn byte<'a>(reader: &mut Reader<'a>) -> Option<u8> { owner::byte(reader) }
EOF
sed -i 's/{byte, fixed, make};/{fixed, make};\nuse crate::adapter::byte;/' "$tmp/src/client.vva"
store="$tmp/adapter"
mkdir "$store"
refuse 'reader did not return the input octets' 'owner\.vva:21:5'
sed -i 's/Some(42u8)/Some(bytes[0])/' "$provider"
store="$tmp/adapter-pass"
mkdir "$store"
sample adapter cold 'checked=3 reused=0 emitted=3' 4
mv "$tmp/original-units.vva" "$tmp/src/units.vva"

# The entry calls an erased closure, and only its Bind edge leads to byte.
# The concrete input is 42, so the wrong-byte provider agrees on this one run.
cp "$fixtures/client-bind.vva" "$tmp/src/client.vva"
cp "$fixtures/remaining.vva" "$provider"
store="$tmp/bind-byte"
mkdir "$store"
sample bind-byte cold 'checked=2 reused=0 emitted=2' 2
cp "$tmp/image" "$tmp/previous"
sed 's/Some(bytes\[0\])/Some(42u8)/' "$fixtures/remaining.vva" >"$provider"
refuse_pair bind-wrong-byte 'reader did not return the input octets' 'owner\.vva:21:5'

cp "$fixtures/client.vva" "$tmp/src/client.vva"
cp "$fixtures/remaining.vva" "$provider"
store="$tmp/remaining-1"
"$compiler" check-units units.vva --source-dir "$tmp/src" --store "$store" --store-key "$key"
printf 'ok authored Reader cursor law, shared provider interface %s\n' "$identity"
