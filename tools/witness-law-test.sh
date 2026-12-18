#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
fixtures=formal/examples/import-law/witness
counter=formal/examples/import-law/transition
mkdir -p target
tmp=$(mktemp -d "$PWD/target/witness-law.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
evidence=${2:-"$tmp/evidence"}
mkdir "$evidence"
key=$(XDG_STATE_HOME="$tmp/state" sh tools/store-key.sh)

build() {
    log="$evidence/$1.log"
    mkdir -p "$2"
    "$compiler" build-units units.vva --source-dir "$src" --store "$2" \
        --store-key "$key" --grant output -o "$image" --stats >"$log" 2>&1
}

fail() {
    printf '%s\n' "$1" >&2
    [ -z "${log:-}" ] || cat "$log" >&2
    exit 1
}

accept() {
    build "$1" "$2" || fail "expected lawful publication ($1)"
    grep -Eq '"unit_transition_replay_ms":[0-9]' "$log" || fail "missing replay interval ($1)"
    grep -Fq '"unit_transition_valid_states":512' "$log" || fail "missing 512 receiver states ($1)"
}

refuse() {
    if build "$1" "$2"; then fail "unexpected publication ($1)"; fi
    grep -Fq "$3" "$log" || fail "wrong refusal ($1)"
    if [ "$#" -eq 4 ]; then
        cmp "$4" "$image" || fail "changed previous image ($1)"
        sha256sum "$image" >"$evidence/$1.sha256"
    else
        [ ! -e "$image" ] || fail "refusal published an image ($1)"
    fi
}

counts() {
    grep -Eq '"units_checked":'"$1"'[,}]' "$log" &&
        grep -Eq '"units_reused":'"$2"'[,}]' "$log" &&
        grep -Eq '"units_emitted":'"$3"'[,}]' "$log" || fail "wrong unit reuse counts"
}

identity() {
    value=$(sed -n "s/^VELVALIA_UNIT_DETAIL name=witness .* $1=\([0-9a-f]*\) .*/\1/p" "$log")
    [ "${#value}" -eq 64 ] || fail "missing witness $1 identity"
    printf '%s\n' "$value"
}

source_line() {
    awk -v needle="$2" 'index($0, needle) { print NR; exit }' "$1"
}

src="$tmp/probe-src"
image="$tmp/counter-image"
mkdir "$src"
cp "$counter/counter.vva" "$fixtures/scalar.vva" "$src/"
sed -e 's/\["counter=counter.vva", /["counter=counter.vva", "scalar=scalar.vva", /' \
    -e 's/\["client=counter"\]/["client=counter", "client=scalar"]/' \
    "$counter/units.vva" >"$src/units.vva"
sed -e 's/{ seed as i64 }/{ identity(seed) }/' \
    -e '/    let mut first =/i\    assert_eq!(initial(42u8), 42i64);' \
    "$counter/client.vva" >"$tmp/scalar-client.vva"

counter_probe() {
    accept "$1-cold" "$tmp/$1-store"
    counts 3 0 3
    cp "$image" "$tmp/counter-previous"
    accept "$1-warm" "$tmp/$1-store"
    counts 0 3 0
    cmp "$image" "$tmp/counter-previous"
    [ "$("$image")" = 1 ] || fail "wrong counter output ($1)"
}

cat "$fixtures/scalar.vva" "$tmp/scalar-client.vva" >"$src/client.vva"
counter_probe local-scalar
printf 'use crate::scalar::identity;\n' >"$src/client.vva"
cat "$tmp/scalar-client.vva" >>"$src/client.vva"
counter_probe imported-scalar
sed '/^pub fn initial/d' "$tmp/scalar-client.vva" >"$src/client.vva"
cat "$fixtures/local-enum.vva" >>"$src/client.vva"
counter_probe local-enum

src="$tmp/order-src"
mkdir "$src"
cp "$counter/counter.vva" "$fixtures/client.vva" "$fixtures/units.vva" "$src/"
printf '%s\n' 'pub mod client; pub mod counter; pub mod witness;' \
    'fn main(output: Stdout) { client::main(output); }' >"$src/main.vva"
printf '%s\n' 'pairs 9 failed 0 triples 27 failed 0' >"$evidence/lawful.expected"
printf '%s\n' 'triple 0 1 2' 'triple 1 2 0' 'triple 2 0 1' \
    'pairs 9 failed 0 triples 27 failed 3' >"$evidence/cyclic.expected"

oracle() {
    for engine in native interpreter; do
        "$compiler" run main.vva --source-dir "$src" --engine "$engine" --no-store --grant output \
            >"$evidence/$1-$engine.out"
        cmp "$evidence/$1.expected" "$evidence/$1-$engine.out"
    done
}

# The swap is reachable only after the manifest law accepts twice and the
# published image agrees with the executable oracle on both builds.
qualify_and_swap() {
    [ ! -e "$2" ] && [ ! -e "$image" ] || fail "warm swap requires a new store and output"
    accept "$1-cold" "$2"
    counts 3 0 3
    lawful_interface=$(identity interface) || exit 1
    lawful_projection=$(identity projection) || exit 1
    lawful_body=$(identity body) || exit 1
    "$image" >"$evidence/$1-linked-cold.out" || fail "cold lawful image failed"
    cmp "$evidence/lawful.expected" "$evidence/$1-linked-cold.out" || fail "wrong cold lawful output"
    cp "$image" "$tmp/cold-lawful" || exit 1
    accept "$1-warm" "$2"
    counts 0 3 0
    "$image" >"$evidence/$1-linked-warm.out" || fail "warm lawful image failed"
    cmp "$evidence/lawful.expected" "$evidence/$1-linked-warm.out" || fail "wrong warm lawful output"
    cmp "$tmp/cold-lawful" "$image" || fail "warm lawful image changed"
    cp "$image" "$tmp/last-lawful" || exit 1
    sha256sum "$image" >"$evidence/$1-linked.sha256" || exit 1
    # Keep the line count, and therefore the projected client input, exact.
    sed 's/difference == 2i64/difference == -2i64/' "$fixtures/witness.vva" >"$src/witness.vva" || exit 1
    cp "$src/witness.vva" "$3" || exit 1
}

pair_line=$(source_line "$src/client.vva" 'panic!("order pair")')
triple_line=$(source_line "$src/client.vva" 'panic!("order triple")')
pair_trap="client.vva:$pair_line: E_UNIT_LAW model initializer seed 0: R0017 order pair"
triple_trap="client.vva:$triple_line: E_UNIT_LAW model initializer seed 5: R0018 order triple"

image="$tmp/prerequisite-image"
sed 's/index(left) == index(right)/index(left) != index(right)/' "$fixtures/witness.vva" >"$src/witness.vva"
cp "$src/witness.vva" "$tmp/prerequisite-input"
if (qualify_and_swap prerequisite "$tmp/prerequisite-store" "$tmp/prerequisite-swap") \
    >"$evidence/prerequisite.out" 2>&1; then
    fail 'the reversed equality passed the lawful build prerequisite'
fi
grep -Fq "$pair_trap" "$evidence/prerequisite-cold.log" || fail 'wrong prerequisite refusal'
[ ! -e "$image" ] && [ ! -e "$tmp/prerequisite-swap" ] && [ ! -e "$tmp/last-lawful" ] ||
    fail 'a failed prerequisite reached publication or swap'
cmp "$tmp/prerequisite-input" "$src/witness.vva"

image="$tmp/order-image"
cp "$fixtures/witness.vva" "$src/witness.vva"
oracle lawful
qualify_and_swap lawful "$tmp/order-store" "$tmp/cyclic-witness"
oracle cyclic
refuse cyclic-warm-swap "$tmp/order-store" "$triple_trap" "$tmp/last-lawful"
counts 1 2 1
grep -Fq 'VELVALIA_UNIT_DETAIL name=witness disposition=checked ' "$log" || fail 'wrong rechecked unit'
[ "$(identity interface)" = "$lawful_interface" ]
[ "$(identity projection)" = "$lawful_projection" ]
[ "$(identity body)" != "$lawful_body" ]
refuse cyclic-warm-repeat "$tmp/order-store" "$triple_trap" "$tmp/last-lawful"
counts 0 3 0
image="$tmp/cyclic-cold-image"
refuse cyclic-cold "$tmp/cyclic-store" "$triple_trap"
counts 3 0 3

# Give the model a lawful comparator with the same signature as the entry's
# cyclic comparator. Its direct import slot is absent from the entry graph.
sed -e 's/{Key, compare, equal}/{Key, compare, equal, decoy}/' \
    -e '/^pub fn main/,$! s/compare(/decoy(/g' "$fixtures/client.vva" >"$src/client.vva"
sed -n '/^pub fn compare/,$p' "$fixtures/witness.vva" | sed 's/fn compare(/fn decoy(/' >>"$src/witness.vva"
decoy_line=$(source_line "$src/client.vva" 'let sign = decoy')
triple_decoy_line=$(source_line "$src/client.vva" 'decoy(&left, &middle)')
if build entry-mismatch "$tmp/decoy-store"; then fail 'accepted the model-only comparator'; fi
grep -Eq "client.vva:($decoy_line|$triple_decoy_line): E_UNIT_LAW finite model import witness::decoy is not a selected entry import" "$log" ||
    fail 'wrong model-only comparator refusal'
[ ! -e "$image" ]

# Add a payload to a variant that the model never constructs. Both source
# matches stay exhaustive, so the ordinary checker reaches law admission.
for unit in client witness; do
    sed -e 's/enum Key { A, B, C }/enum Key { A, B, C, D(u8) }/' \
        -e 's/Key::C => 2u8 }/Key::C => 2u8, Key::D(_) => 3u8 }/' \
        "$fixtures/$unit.vva" >"$src/$unit.vva"
done
if build payload "$tmp/payload-store"; then fail 'accepted an enum with a dormant payload'; fi
grep -Eq 'client.vva:[0-9]+: E_UNIT_LAW unsupported finite type witness::Key in client::(pair|triple)_holds' "$log" ||
    fail 'wrong payload refusal'
[ ! -e "$image" ]

cp "$fixtures/client.vva" "$src/client.vva"
sed -e 's/^    match \*key {/    let digit = match *key {/' \
    -e '/^    let digit/s/}$/};/' \
    -e '/^    let digit/a\    if digit > 2u8 { loop {} }\n    digit' "$fixtures/witness.vva" >"$src/witness.vva"
dormant_line=$(source_line "$src/witness.vva" 'loop {}')
refuse dormant "$tmp/dormant-store" "witness.vva:$dormant_line: E_UNIT_LAW unsupported finite instruction in witness::index"

# A domain change also has to update the client's own exhaustive key map.
sed -e 's/enum Key { A, B, C }/enum Key { A, B, C, D }/' \
    -e 's/Key::C => 2u8 }/Key::C => 2u8, Key::D => 3u8 }/' \
    "$fixtures/witness.vva" >"$src/witness.vva"
match_line=$(source_line "$src/client.vva" 'let digit = match')
if build domain-change "$tmp/domain-store"; then fail 'accepted an incomplete key map'; fi
grep -Eq "client.vva:$match_line:[0-9]+: E_TYPE match is not exhaustive; missing enum variants: witness::Key::D" "$log" ||
    fail 'wrong incomplete key map refusal'
[ ! -e "$image" ]

# Shift unit-local type and function numbering with a helper whose result is zero.
cp "$fixtures/witness.vva" "$src/witness.vva"
"$compiler" ir main.vva --source-dir "$src" --no-store -o "$evidence/lawful.vvair"
cat >"$src/witness.vva" <<'SOURCE'
enum Padding { Left, Right }
fn offset(before: bool) -> i64 {
    let value = if before { Padding::Left } else { Padding::Right };
    match value { Padding::Left => 0i64, Padding::Right => 0i64 }
}
SOURCE
sed 's/- index(left) as i64;/- index(left) as i64 + offset(index(left) < 3u8);/' \
    "$fixtures/witness.vva" >>"$src/witness.vva"
"$compiler" ir main.vva --source-dir "$src" --no-store -o "$evidence/renumbered.vvair"
ordinal() {
    awk -v row="$1" -v symbol="$2" '$1 == row { if ($2 == symbol) { print count + 0; exit } count++ }' "$3"
}
for kind in type fn; do
    case $kind in
        type) symbol='"witness::Key"' ;;
        fn) symbol='"witness::compare"' ;;
    esac
    before=$(ordinal "$kind" "$symbol" "$evidence/lawful.vvair")
    after=$(ordinal "$kind" "$symbol" "$evidence/renumbered.vvair")
    [ -n "$before" ] && [ -n "$after" ] && [ "$before" != "$after" ] || fail "unchanged $kind ordinal"
done
image="$tmp/renumbered-image"
accept renumbered "$tmp/renumbered-store"
counts 3 0 3
"$image" >"$evidence/renumbered.out"
cmp "$evidence/lawful.expected" "$evidence/renumbered.out"
printf 'ok finite witness law: 4 cold/warm lawful pairs, 512 states per replay, 9 ordered pairs, 27 ordered triples, 8 refusals, 1 renumbered twin\n'
