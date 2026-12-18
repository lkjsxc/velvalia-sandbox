#!/usr/bin/env bash
# Source operator calls retain unit admission, privacy and semantic dependencies.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
fixture=$PWD/tests/fixtures/operator_traits
mkdir -p target
work=$(mktemp -d "$PWD/target/operator-traits.XXXXXX")
trap 'if [[ ${VELVALIA_OPERATOR_TRAITS_KEEP:-0} == 1 ]]; then printf "retained_fixture=%s\n" "$work" >&2; else rm -rf -- "$work"; fi' EXIT
mkdir "$work/source" "$work/store"
umask 077
head -c 32 /dev/urandom > "$work/key"
cp "$fixture"/{units,whole,app,provider}.vva "$work/source/"
common=(--source-dir "$work/source" --store "$work/store" --store-key "$work/key")
"$compiler" build-units units.vva "${common[@]}" --grant output --stats -o "$work/image" > "$work/units.log" 2>&1
[[ $("$work/image") == 42 ]]
[[ $("$compiler" run whole.vva "${common[@]}" --grant output --engine interpreter) == 42 ]]
cp "$work/image" "$work/accepted"
# A private implementation module does not hide a public standard trait impl.
# A private same-spelled trait is a distinct contract and cannot authorize +.
cp "$fixture/provider-private.vva" "$work/source/provider.vva"
if "$compiler" build-units units.vva "${common[@]}" --grant output -o "$work/image" > "$work/private.log" 2>&1; then
    echo 'private same-spelled trait authorized a standard operator' >&2; exit 1
fi
grep -q 'E_TYPE' "$work/private.log"
cmp "$work/accepted" "$work/image"
cp "$fixture/app-private-method.vva" "$work/source/app.vva"
if "$compiler" check whole.vva "${common[@]}" > "$work/private-method.log" 2>&1; then
    echo 'private provider trait became accessible' >&2; exit 1
fi
grep -q 'E_PRIVACY' "$work/private-method.log"
# Authored and macro-generated unary punctuation names the selected contract.
cp "$fixture/query.vva" "$work/source/query.vva"
"$compiler" build query.vva "${common[@]}" --index -o "$work/query-image" > "$work/index"
snapshot=$(awk '$1=="VELVALIA_SNAPSHOT" { print $2 }' "$work/index")
[[ ${#snapshot} == 64 ]]
for engine in native interpreter; do
    [[ $("$compiler" run query.vva "${common[@]}" --engine "$engine") == 42 ]]
done
query() { "$compiler" query query.vva "${common[@]}" --snapshot "$snapshot" --kind "$1" --id "$2" --limit 128 --bytes 65536; }
query references combine > "$work/add-references"
query references negate > "$work/neg-references"
grep -F '"std::ops::Add::add"' "$work/add-references" | grep -Fq 'kind=operator-contract'
grep -F '"std::ops::Neg::neg"' "$work/neg-references" | grep -Fq 'kind=operator-contract'
for pair in add:+ neg:-; do
    kind=${pair%:*}; token=${pair#*:}
    perl -e '
        use strict; use warnings;
        open my $file, "<", $ARGV[0] or die $!;
        my $source = do { local $/; <$file> };
        open my $refs, "<", $ARGV[1] or die $!;
        my $seen = 0;
        while (<$refs>) {
            next unless /kind=operator-contract/;
            /\bstart=(\d+) end=(\d+) kind=operator-contract(?:\s|$)/ or die "operator span missing";
            substr($source, $1, $2-$1) eq $ARGV[2] or die "operator token changed";
            $seen++;
        }
        $seen == 1 or die "operator reference count";
    ' "$work/source/query.vva" "$work/$kind-references" "$token"
done
query uses std::ops::Neg::neg > "$work/generated-uses"
grep -F 'kind=operator-contract' "$work/generated-uses" | grep -Fq 'origin=generated'
cp "$work/source/query.vva" "$work/before"
cat > "$work/request" <<'REQUEST'
{"version":1,"operations":[{"op":"rename","id":"std::ops::Neg::neg","name":"negated"}]}
REQUEST
if "$compiler" edit query.vva "${common[@]}" --request "$work/request" > "$work/edit.log" 2>&1; then
    echo 'operator punctuation treated as editable method spelling' >&2; exit 1
fi
grep -q 'E_EDIT_GENERATED_REFERENCE' "$work/edit.log"
cmp "$work/before" "$work/source/query.vva"
printf 'ok operator traits: checked units, private-trait refusal, atomic publication, canonical binary/unary references, generated unary references and edit refusal\n'
