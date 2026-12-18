#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
compiler=${VELVALIA_COMPILER:-target/velvalia}
lean=$(command -v "${LEAN:-lean}")
env_tool=$(command -v env)
fixtures=$PWD/formal/examples/import-law
mkdir -p target
tmp=$(mktemp -d "$PWD/target/formal-import-law.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH=$tmp
for module in Scalar Native Input Bundle Calls CallInput CallRules ImportLaw; do
    "$lean" -DwarningAsError=true -o "$tmp/$module.olean" "formal/$module.lean"
done
key=$(XDG_STATE_HOME="$tmp/state" sh tools/store-key.sh)

manifest() {
    printf '%s\n' \
        "const UNITS: &[&str] = &[\"$1=$1.vva\", \"client=client.vva\"];" \
        "const DEPENDS: &[&str] = &[\"client=$1\"];" \
        'const ENTRY: &str = "client::main";' > "$case_dir/src/units.vva"
}

build() {
    "$compiler" build-units units.vva --source-dir "$case_dir/src" \
        --store "$case_dir/store" --store-key "$key" --grant output \
        --require-unit-law "$case_dir/required" --unit-law-tool "$env_tool" \
        --unit-law-arg "LEAN_PATH=$LEAN_PATH" --unit-law-arg "$lean" --unit-law-arg --stdin \
        --unit-law-arg -DwarningAsError=true -o "$case_dir/image" --stats
}

refuse() {
    if build > "$case_dir/$1" 2>&1; then
        echo "unexpected publication for $1" >&2
        exit 1
    fi
    grep -F "$2" "$case_dir/$1"
    cmp "$case_dir/image" "$case_dir/previous"
}

fixture() {
    case_name=$1
    provider=$2
    case_dir=$tmp/$case_name
    mkdir -p "$case_dir/src" "$case_dir/store"
    manifest "$provider"
    cp "$fixtures/$case_name/client.vva" "$case_dir/src/client.vva"
    cp "$fixtures/$case_name/required" "$case_dir/required"
    printf '%s\n' "$5" > "$case_dir/expected"
    for variant in original "$3"; do
        cp "$fixtures/$case_name/$variant.vva" "$case_dir/src/$provider.vva"
        build > "$case_dir/$variant.checked" 2>&1 || { cat "$case_dir/$variant.checked"; exit 1; }
        "$case_dir/image" > "$case_dir/stdout"
        cmp "$case_dir/stdout" "$case_dir/expected"
        cp "$case_dir/image" "$case_dir/previous"
        build > "$case_dir/$variant.reused" 2>&1 || { cat "$case_dir/$variant.reused"; exit 1; }
        grep -F 'VELVALIA_UNITS checked=0 reused=2 emitted=0 total=2' "$case_dir/$variant.reused"
        cmp "$case_dir/image" "$case_dir/previous"
        printf 'ok %s %s: checked and reused units publish identical images\n' "$case_name" "$variant"
    done
    cp "$fixtures/$case_name/$4.vva" "$case_dir/src/$provider.vva"
    refuse "$4.checked" 'E_UNIT_LAW scalar return proposition refused'
    refuse "$4.reused" 'E_UNIT_LAW scalar return proposition refused'
    grep -F "VELVALIA_UNIT_DETAIL name=$provider disposition=reused" "$case_dir/$4.reused" >/dev/null
}

fixture pick sel rewrite wrong 'smoke 21 first 20'
fixture audit device good split '50 50 0'

# The provider has no dependencies. Reconstruct its store key from the selected
# input identity to move a genuine good record into the wrong provider's slot.
provider_record() {
    input=$(sed -n 's/^VELVALIA_UNIT_DETAIL name=sel .* input=\([a-f0-9]*\) .*$/\1/p' "$case_dir/$1.checked")
    [ "${#input}" = 64 ]
    digest=$(
        {
            printf 'velvalia-unit-input-1\000'
            for value in linux-x86_64-velvalia-layout-1 sel "$input"; do
                printf '%b' "\\$(printf '%03o' "${#value}")\000\000\000\000\000\000\000"
                printf '%s' "$value"
            done
            printf '\000\000\000\000\000\000\000\000'
        } | sha256sum | cut -d ' ' -f 1
    )
    find "$case_dir/store" -maxdepth 1 -name "velvalia-unit-law-body-1-*-$digest"
}

case_dir=$tmp/pick
good_record=$(provider_record rewrite)
wrong_record=$(provider_record wrong)
test -f "$good_record"
test -f "$wrong_record"
test "$good_record" != "$wrong_record"
cp "$wrong_record" "$case_dir/wrong-record.previous"
cp "$good_record" "$wrong_record"
refuse good-body-substitution 'E_UNIT_LAW scalar return proposition refused'
# The exact-input admission can survive replacement of the separate law body.
# Require the original law record to be restored before replay refuses publication.
cmp "$wrong_record" "$case_dir/wrong-record.previous"

sed 's/proposition first-argument/proposition one-of-arguments/' "$fixtures/pick/required" > "$case_dir/required"
refuse weaker-proposition 'E_UNIT_LAW unknown scalar return proposition'
cp "$fixtures/pick/required" "$case_dir/required"

cp "$fixtures/pick/original.vva" "$case_dir/src/other.vva"
sed 's/crate::sel::/crate::other::/' "$fixtures/pick/client.vva" > "$case_dir/src/client.vva"
manifest other
refuse same-named-other-owner 'E_UNIT_LAW missing selected function sel::pick'
printf 'ok exact scalar import laws: four publications and five publication refusals\n'
