#!/usr/bin/env bash
# Bind publication and contracts-query evidence to the quota specimen.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { echo "usage: $0 COMPILER" >&2; exit 2; }
compiler=$(realpath "$1")
spec=$PWD/tests/beyond-census/14-client-pinned-law
mkdir -p target
work=$(mktemp -d "$PWD/target/signed-result-range.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
fail() { printf 'signed result range: %s\n' "$*" >&2; cat "$work/log" >&2; exit 1; }

umask 077
mkdir "$work/store" "$work/query-store"
cp -R "$spec/units" "$work/source"
head -c 32 /dev/urandom > "$work/key"
options=(--source-dir "$work/source" --library-dir "$PWD/library" --store-key "$work/key")

build() {
    "$compiler" build-units units.vva "${options[@]}" --store "$work/store" --stats \
        --require-unit-law "$work/source/quota.law" --grant out -o "$work/image" "$@" > "$work/log" 2>&1
}
refuse() {
    local detail=$1
    shift
    if build "$@"; then fail "published: $detail"; fi
    grep -Fq "$detail" "$work/log" || fail "missing refusal: $detail"
    if grep -q '^VELVALIA_UNIT_SIGNED_RANGE ' "$work/log"; then fail 'receipt issued on refusal'; fi
    cmp "$work/previous" "$work/image" || fail 'refusal replaced executable'
}
warm() {
    [[ $(grep -c '^VELVALIA_UNIT_DETAIL name=.* disposition=reused checked_bodies=0 ' "$work/log") == 2 ]] \
        || fail 'expected both units from warm replay'
}
for phase in cold warm; do
    build || fail "$phase lawful build"
    [[ $("$work/image") == cells=2 ]] || fail "$phase image value"
    grep '^VELVALIA_UNIT_SIGNED_RANGE ' "$work/log" > "$work/$phase.receipt"
    [[ $(wc -l < "$work/$phase.receipt") == 3 ]] || fail 'expected three call receipts'
    if [[ $phase == warm ]]; then
        warm
        cmp "$work/previous" "$work/image" || fail 'warm image differs'
        cmp "$work/cold.receipt" "$work/warm.receipt" || fail 'warm evidence differs'
    fi
    cp "$work/image" "$work/previous"
done
client_body=$(sed -n 's/^VELVALIA_UNIT_DETAIL name=app .* body=\([^ ]*\) .*/\1/p' "$work/log")
provider_identity=$(sed -n 's/^VELVALIA_UNIT_DETAIL name=quota .* interface=\([^ ]*\) body=\([^ ]*\) .*/interface=\1 provider_body=\2/p' "$work/log")
[[ ${#client_body} == 64 && -n $provider_identity ]] || fail 'missing admitted body identities'

printf '%s\n' 'pub mod quota; pub mod app;' 'fn main(out: Stdout) { app::main(out); }' > "$work/source/whole.vva"
"$compiler" ir whole.vva "${options[@]}" --no-store > "$work/whole.vvair"
# Whole-source and unit IR use different function number spaces. Check the
# independent source positions and instruction ordinals and bind unit operands
# to the receipt's authenticated body and interface.
awk '
    /^fn "app::main"/ { active = 1; pc = 0; next }
    /^endfn/ { active = 0 }
    active && /^@[^ ]+ call / && ($1 == "@7:13" || $1 == "@8:13" || $1 == "@9:13") {
        printf "site=app.vva:%s pc=%s\n", substr($1, 2), pc
    }
    active && /^@/ { pc++ }
' "$work/whole.vvair" > "$work/sites"
[[ $(wc -l < "$work/sites") == 3 ]] || fail 'missing independent call PCs'
while IFS= read -r site; do
    grep -F "$site " "$work/warm.receipt" |
        grep -Eq " operand=[0-9]+ client_body=$client_body callee=quota::clamp callee_slot=[0-9]+ $provider_identity returns=24 minimum=0 maximum=100 required_minimum=0 required_maximum=100$" \
        || fail "wrong receipt at $site"
done < "$work/sites"

query_options=("${options[@]}" --store "$work/query-store")
"$compiler" build whole.vva "${query_options[@]}" --grant out --index -o "$work/whole" > "$work/log" 2>&1 \
    || fail 'index build'
"$compiler" query whole.vva "${query_options[@]}" --kind contracts --id quota::clamp > "$work/log" 2>&1 \
    || fail 'contracts query'
[[ $(grep -c 'fact=contract-proof' "$work/log") == 2 ]] || fail 'expected two proved endpoints'
grep -Fq 'bound=0 minimum=0 return-site=0000000000000018 enforcement=runtime' "$work/log" || fail 'lower proof'
grep -Fq 'bound=100 maximum=100 return-site=0000000000000018 enforcement=runtime' "$work/log" || fail 'upper proof'

law=$work/source/quota.law
sed 's/range 0 100/range 1 100/' "$spec/units/quota.law" > "$law"
refuse 'E_UNIT_LAW quota::clamp minimum 0 is below required 1'
warm
sed 's/range 0 100/range 0 99/' "$spec/units/quota.law" > "$law"
refuse 'E_UNIT_LAW quota::clamp maximum 100 exceeds required 99'
warm
sed 's/range 0 100/range -1 100/' "$spec/units/quota.law" > "$law"
build || fail 'signed negative request'
warm
cmp "$work/previous" "$work/image" || fail 'requirement changed the linked bytes'
cp "$spec/units/quota.law" "$law"

for twin in breaks-law drops-law; do
    provider=$spec/wrong-$twin.quota.vva
    cp "$provider" "$work/source/quota.vva"
    detail=$(sed -n 's|^// reason: ||p' "$provider")
    refuse "E_UNIT_LAW $detail"
    refuse "E_UNIT_LAW $detail"
    warm
done
cp "$spec/units/quota.vva" "$work/source/quota.vva"
sed -f "$spec/wrong-redirected-call.sed" "$spec/units/app.vva" > "$work/source/app.vva"
# Put the redirected site last so replay must check past the lawful calls.
awk '$0 == "at app.vva:7:13" { site = $0; next } { print } END { print site }' \
    "$spec/units/quota.law" > "$law"
detail=$(sed -n 's|^# reason: ||p' "$spec/wrong-redirected-call.sed")
refuse "$detail"
refuse "$detail"
warm
refuse 'E_USAGE signed-result-range uses built-in replay' --unit-law-tool /bin/true

printf 'ok signed result range: 3 pinned calls, 2 queried endpoints, 8 publication refusals, cold and warm reuse\n'
