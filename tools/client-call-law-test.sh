#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
compiler=${1:-target/velvalia}
fixtures=formal/examples/import-law/call
mkdir -p target
tmp=$(mktemp -d "$PWD/target/client-call-law.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 130' HUP INT TERM
mkdir -p "$tmp/src" "$tmp/store" "$tmp/cold-swap" "$tmp/cold-decoy"
key=$(XDG_STATE_HOME="$tmp/state" sh tools/store-key.sh)
provider="$tmp/src/http_protocol.vva"
client="$tmp/src/client.vva"
manifest="$tmp/src/units.vva"
source=library/http_protocol.vva
caller=http_protocol::parse_with_methods
site=$(sed -n "s/.* at $caller \(http_protocol\.vva:[0-9][0-9]*:[0-9][0-9]*\) http_protocol::token\";$/\1/p" "$fixtures/units.vva")
line_and_column=${site#*:}
header_line=${line_and_column%:*}
: "${header_line:?missing header token call site}"
method_site=http_protocol.vva:414:13
log="$tmp/build.log"
cp "$source" "$provider"
cp "$fixtures/client.vva" "$client"
cp "$fixtures/units.vva" "$manifest"
printf '%s\n' 'pub mod http_protocol; mod client; fn main(output: Stdout) { client::main(output); }' >"$tmp/src/probe.vva"

units() {
    command=$1 store=$2
    shift 2
    "$compiler" "$command" units.vva --source-dir "$tmp/src" --store "$tmp/$store" --store-key "$key" --stats "$@"
}
build() { units build-units "$1" --grant output -o "$2"; }
detail_field() {
    sed -n "s/^VELVALIA_UNIT_DETAIL name=$1 .* $2=\([[:xdigit:]]*\) .*/\1/p" "$log"
}
receipt() {
    client_body=$(detail_field client body)
    provider_body=$(detail_field http_protocol body)
    test "${#client_body}" -eq 64
    test "${#provider_body}" -eq 64
    grep -Ex "VELVALIA_UNIT_CALL_LAW entry=client::main import_slot=[0-9]+ caller=$caller caller_slot=[0-9]+ site=$1 instruction=[0-9]+ callee=http_protocol::token callee_slot=[0-9]+ model=client::allowed_header_byte model_slot=[0-9]+ domain=u8 inputs=256 client_body=$client_body provider_body=$provider_body" "$log"
    grep -F '"unit_call_law_inputs":256' "$log" >/dev/null
    sed -n 's/.*"unit_transition_replay_ms":\([^,}]*\).*/call replay \1 ms/p' "$log"
}
accept() {
    build store "$tmp/image" >"$log" 2>&1 || { cat "$log"; exit 1; }
    grep -Fx "VELVALIA_UNITS $1 total=2" "$log" || { cat "$log"; exit 1; }
    receipt "$site"
    digest=$(sha256sum <"$tmp/image")
    printf 'linked image sha256 %s\n' "${digest%% *}"
}
refuse() {
    store=$1 image=$2 reason=$3
    if build "$store" "$image" >"$log" 2>&1; then
        echo "unexpected publication ($reason)" >&2
        cat "$log"
        exit 1
    fi
    grep -Fx "$tmp/src/$reason" "$log" || { cat "$log"; exit 1; }
    if grep -q '^VELVALIA_UNIT_CALL_LAW ' "$log"; then cat "$log"; exit 1; fi
    if [ "$image" = "$tmp/image" ]; then cmp "$image" "$tmp/previous"; else test ! -e "$image"; fi
}
behavior() {
    printf '%s\n' "$2" >"$tmp/expected"
    "$1" >"$tmp/actual"
    cmp "$tmp/expected" "$tmp/actual"
    "$compiler" run probe.vva --source-dir "$tmp/src" --engine interpreter --grant output --no-store >"$tmp/actual"
    cmp "$tmp/expected" "$tmp/actual"
    printf 'HTTP status (backtick header, slash header, backtick method), both engines: %s\n' "$2"
}

accept 'checked=2 reused=0 emitted=2'
original_interface=$(detail_field http_protocol interface)
original_body=$provider_body
original_client=$client_body
cp "$tmp/image" "$tmp/previous"
accept 'checked=0 reused=2 emitted=0'
cmp "$tmp/image" "$tmp/previous"
behavior "$tmp/image" '200 400 200'

# Reorder two disjoint ranges in the production predicate without moving its callers.
sed "/^fn token(/,/^}/ {
    s/^    (byte >= b'a' \&\& byte <= b'z')/    (byte >= b'A' \&\& byte <= b'Z')/
    s/|| (byte >= b'A' \&\& byte <= b'Z')/|| (byte >= b'a' \&\& byte <= b'z')/
}" "$source" >"$provider"
accept 'checked=1 reused=1 emitted=1'
test "$(detail_field http_protocol interface)" = "$original_interface"
test "$provider_body" != "$original_body"
test "$client_body" = "$original_client"
cp "$tmp/image" "$tmp/previous"

# 96 is the only input that changes. Preserve the number of source lines.
sed "s/|| byte == 96u8/|| byte == b'!'/" "$source" >"$provider"
reason="$site: E_UNIT_LAW call law at input 96 expected true, observed false"
refuse cold-swap "$tmp/cold-image" "$reason"
refuse store "$tmp/image" "$reason"
grep -F 'name=client disposition=reused' "$log" >/dev/null
refuse store "$tmp/image" "$reason"
grep -F 'name=http_protocol disposition=reused' "$log" >/dev/null
grep -F 'name=client disposition=reused' "$log" >/dev/null

# Only the header edge now calls a faulty wrapper. The original predicate is
# still used by the live method edge and by the wrapper itself.
sed "${header_line}s/!token(/!decoy_token(/" "$source" >"$provider"
printf '\nfn decoy_token(byte: u8) -> bool { token(byte) && byte != 96u8 }\n' >>"$provider"
reason="$site: E_UNIT_LAW call target differs: expected local http_protocol::token, observed http_protocol::decoy_token"
refuse cold-decoy "$tmp/cold-image" "$reason"
refuse store "$tmp/image" "$reason"
sed "s/$site/$method_site/" "$fixtures/units.vva" >"$manifest"
units check-units store >"$log" 2>&1 || { cat "$log"; exit 1; }
receipt "$method_site"
sed '/TRANSITION_LAW/d' "$fixtures/units.vva" >"$manifest"
build store "$tmp/unconstrained" >"$log" 2>&1 || { cat "$log"; exit 1; }
behavior "$tmp/unconstrained" '400 400 200'
cp "$fixtures/units.vva" "$manifest"

# The selected edge and both predicates still agree. The caller now accepts a slash.
sed "${header_line}s%if !token(\([^)]*\))%if !token(\1) \&\& \1 != b'/'%" "$source" >"$provider"
accept 'checked=2 reused=0 emitted=1'
behavior "$tmp/image" '200 200 200'
cp "$tmp/image" "$tmp/previous"

sed "s/$site/client.vva:$line_and_column/" "$fixtures/units.vva" >"$manifest"
refuse store "$tmp/image" "client.vva:$line_and_column: E_UNIT_LAW no direct call in $caller at selected site"
printf '\nfn wide_model(byte: u16) -> bool { byte == 96u16 }\n' >>"$client"
sed 's/client::allowed_header_byte/client::wide_model/' "$fixtures/units.vva" >"$manifest"
refuse store "$tmp/image" "$site: E_UNIT_LAW client model must be a local definition with signature u8 -> bool"
cp "$fixtures/units.vva" "$manifest"
sed '/^fn allowed_header_byte/a\    if byte == 96u8 { panic!("model backtick"); }' "$fixtures/client.vva" >"$client"
refuse store "$tmp/image" 'client.vva:4: E_UNIT_LAW client model input 96: R0016 model backtick'
cp "$fixtures/client.vva" "$client"
units check-units store >"$log" 2>&1 || { cat "$log"; exit 1; }
receipt "$site"
units check-units store >"$log" 2>&1 || { cat "$log"; exit 1; }
grep -Fx 'VELVALIA_UNITS checked=0 reused=2 emitted=0 total=2' "$log"
receipt "$site"
printf 'ok finite client call law, shared provider interface %s\n' "$original_interface"
