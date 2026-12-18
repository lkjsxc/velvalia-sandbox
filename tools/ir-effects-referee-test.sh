#!/usr/bin/env bash
# The production ownership checker referees tools/ir-effects.table: the real
# table must agree on every observed operand, and each role mutation below
# must be refused at its own row. Independent of tools/ir-effects.py.
set -euo pipefail
[[ $# == 1 ]] || { echo "usage: $0 COMPILER" >&2; exit 2; }
compiler=$(realpath "$1")
cd "$(dirname "$0")/.."
mkdir -p target
work=$(mktemp -d "$PWD/target/ir-effects-referee.XXXXXX")
trap 'rm -rf "$work"' EXIT
(cd tools/fixtures/ir-effects && "$compiler" ir roles.vva --no-store -o "$work/roles.vvair")
"$compiler" check "$work/roles.vvair" --no-store
inputs=("$work/roles.vvair"
    tests/conformance/cells/ir_callable_cell.vvair
    tools/fixtures/ir-effects/invoke_args.vvair
    tests/conformance/ir/drop_if_owned.vvair
    tests/conformance/ir/enum_alternative_join.vvair
    tests/conformance/ir/range_full_extent.vvair
    tests/semantics/values/source_carriers_can_die_after_their_stored_references_are_returned_0.vvair)
# Every operand field these inputs exercise, so a field with no instance
# cannot pass unjudged; immediates-only and terminator rows have nothing to
# observe.
required=array:dst,array:elements,assign:place,assign:src,binary:dst,binary:left,binary:right
required+=,bind:dst,bind:environment,borrow:dst,borrow:place,call:args,call:dst,drop-if:place,drop:place
required+=,dyn-bind:dst,dyn-bind:source,dyn-call:args,dyn-call:callee,dyn-call:dst,float:dst
required+=,if:condition,int:dst,intrinsic:args,intrinsic:dst,invoke:args,invoke:callee,invoke:dst
required+=,read:dst,read:place,slice-borrow:dst,slice-borrow:place,struct:dst,struct:fields
required+=,tag-test-place:dst,tag-test-place:place,tag-test:dst,tag-test:place,text:dst,unary:dst
required+=,unary:src,unit:dst,variant:dst,variant:fields,view-range:dst,view-range:end
required+=,view-range:place,view-range:start
referee() {
    VELVALIA_REFEREE_TABLE="$1" VELVALIA_REFEREE_COMPILER="$compiler" VELVALIA_REFEREE_WORK="$2" \
        VELVALIA_REFEREE_COMPILER_ID="$compiler_id" \
        awk -v required="$required" -f tools/ir-effects-referee.awk "${inputs[@]}"
}
compiler_id=$(sha256sum "$compiler" | cut -d " " -f1)
mkdir "$work/real"
referee tools/ir-effects.table "$work/real"

# Mutations reuse the real run's checker observations; only the table differs.
mutation() {
    local name=$1 expression=$2 expected=$3 dir="$work/$1"
    mkdir "$dir"
    sed "$expression" tools/ir-effects.table > "$dir/table"
    if cmp -s "$dir/table" tools/ir-effects.table; then
        echo "mutation $name did not change the table" >&2; exit 1
    fi
    if referee "$dir/table" "$work/real" > "$dir/out" 2> "$dir/err"; then
        echo "mutation $name escaped the ownership referee" >&2; exit 1
    fi
    grep -Fq "$expected" "$dir/err" || { echo "mutation $name refused without $expected" >&2; cat "$dir/err" >&2; exit 1; }
    echo "referee control $name: refused ($(grep -c . "$dir/err") observations)"
}
mutation binary-drop '/^op binary /s/right:use/right:observe/' 'binary right:observe'
mutation borrow-base '/^op borrow /s/place:place-loan/place:place-observe/' 'borrow place:place-observe'
mutation range-base '/^op view-range /s/place:place-loan/place:place-observe/' 'view-range place:place-observe'
mutation slice-base '/^op slice-borrow /s/place:place-loan/place:place-observe/' 'slice-borrow place:place-observe'
mutation int-def '/^op int /s/dst:def/dst:use/' 'int dst:use'
mutation if-condition '/^op if /s/condition:use/condition:observe/' 'if condition:observe'
mutation call-args '/^op call /s/args:uses/args:observe/' 'call args:observe'
mutation read-move '/^op read /s/place:place-move-moving/place:place-observe/' 'read place:place-observe'
mutation assign-source '/^op assign /s/src:use/src:observe/' 'assign src:observe'
mutation drop-place '/^op drop /s/place:place-write/place:place-observe/' 'drop place:place-observe'
mutation tag-test-def '/^op tag-test-place /s/dst:def/dst:observe/' 'tag-test-place dst:observe'
mutation invoke-args '/^op invoke /s/args:uses/args:observe/' 'invoke args:observe'
mutation dyncall-args '/^op dyn-call /s/args:uses/args:observe/' 'dyn-call args:observe'
# Strengthening mutations: sound for the kernel, but the roles now tell them apart.
mutation int-write '/^op int /s/dst:def/dst:place-write/' 'int dst:place-write'
mutation binary-write '/^op binary /s/right:use/right:place-write/' 'binary right:place-write'
mutation tag-test-loan '/^op tag-test-place /s/place:place-observe/place:place-loan/' 'tag-test-place place:place-loan'
mutation drop-assign '/^op drop /s/place:place-write/place:place-observe/;/^op assign /s/src:use/src:observe/' 'drop place:place-observe'
echo "ok ir-effects referee: real table agrees, 17 role mutations refused"
