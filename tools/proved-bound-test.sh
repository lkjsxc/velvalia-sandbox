#!/usr/bin/env bash
# One differential proof-result test over the real document component.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { echo "usage: $0 COMPILER" >&2; exit 2; }
compiler=$(realpath "$1")
library=$PWD/library
example=$PWD/examples/document_units
mkdir -p target
work=$(mktemp -d "$PWD/target/proved-bound.XXXXXX")
cleanup() {
    local status=$?
    if ((status)); then
        for log in "$work"/{query,build.err,native.err,interpreter.err,native.out,interpreter.out}; do
            [[ ! -s $log ]] || tail -n 30 "$log" >&2
        done
    fi
    if [[ ${VELVALIA_SPEC_KEEP:-0} == 1 ]]; then echo "retained_fixture=$work" >&2; else rm -rf "$work"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
fail() { echo "proved-bound: $*" >&2; exit 1; }
umask 077
mkdir "$work/source" "$work/store"
cp "$example/"{whole,components,app}.vva "$work/source/"
head -c 32 /dev/urandom > "$work/key"
options=(--source-dir "$work/source" --library-dir "$library" --store "$work/store" --store-key "$work/key")
heading='<components::Heading as components::Component>::lay_out'
trait='components::Component::lay_out'
query() {
    "$compiler" query whole.vva "${options[@]}" --kind contracts --id "$1" > "$work/query" 2> "$work/build.err" || fail "query $1"
}
unproved() {
    query "$1"
    grep -Fq 'fact=contract' "$work/query" || fail "missing contract $1"
    if grep -Eq 'fact=contract-proof|truth=statically-proven' "$work/query"; then fail "spurious proof $1"; fi
}
routes=0
for variant in heading zero dependent extra-return mutable forged; do
    cp "$example/components.vva" "$work/source/components.vva"
    case "$variant" in
        heading) ;;
        zero) sed -i 's/^        1usize$/        0usize/' "$work/source/components.vva" ;;
        dependent) sed -i 's/^        1usize$/        depth + 1usize/' "$work/source/components.vva" ;;
        extra-return) sed -i 's/^        1usize$/        if depth == 0usize { return 0usize; } 1usize/' "$work/source/components.vva" ;;
        mutable) sed -i 's/^        1usize$/        let mut answer = 1usize; answer = 0usize; answer/' "$work/source/components.vva" ;;
        forged) sed -i 's/ensures(result >= 1usize)/ensures(result >= 2usize)/' "$work/source/components.vva" ;;
    esac
    case "$variant" in
        zero|mutable|forged)
            minimum=1
            [[ $variant != forged ]] || minimum=2
            if "$compiler" build whole.vva "${options[@]}" --grant output --index -o "$work/refused" \
                > "$work/build.out" 2> "$work/build.err"; then fail "$variant unconditional return admitted"; fi
            [[ ! -e "$work/refused" ]] || fail "$variant published refused image"
            grep -Fq 'components.vva:31:5: E_CONTRACT cannot prove inherited postcondition' "$work/build.err" || fail "$variant refusal"
            grep -Fq "result >= ${minimum}usize (declared at $work/source/components.vva:17:5)" "$work/build.err" || fail "$variant clause"
            # A nonzero depth can meet the bound. Depth zero still exercises the exit guard.
            sed -i '/page.line(depth, "# ", self.title.as_str());/a\        if depth != 0usize { return 2usize; }' "$work/source/components.vva"
            ;;
    esac
    "$compiler" build whole.vva "${options[@]}" --grant output --index -o "$work/image" > "$work/build.out" 2> "$work/build.err" || fail "$variant index build"
    if [[ $variant == heading ]]; then
        query "$heading"
        grep -Fq 'kind=ensures clause=0000000000000000 rule=constant-return-lower-bound scope=checked-instance bound=1 minimum=1 enforcement=runtime' "$work/query" || fail 'heading proof missing'
        grep -Fq 'enforcement=runtime truth=statically-proven' "$work/query" || fail 'heading truth missing'
        [[ $(grep -c 'fact=contract-proof' "$work/query") == 1 ]] || fail 'duplicate heading proof'
        instance=$(sed -n 's/^"\([^"]*\)".*fact=contract-proof.*/\1/p' "$work/query")
        query "$instance"
        grep -Fq 'rule=constant-return-lower-bound scope=checked-instance bound=1 minimum=1 enforcement=runtime' "$work/query" || fail 'instance proof missing'
        unproved '<components::Paragraph as components::Component>::lay_out'
        unproved '<components::Checklist as components::Component>::lay_out'
    else
        unproved "$heading"
    fi
    unproved "$trait"
    # All three actual dyn witness adapters must be present, not just a bare
    # abstract source declaration with no evidence.
    [[ $(grep -c "fact=contracts" "$work/query") == 3 ]] || fail "dynamic witness population"
    for component in Heading Paragraph Checklist; do
        grep -Fq "ir:trait-authority:components::Component::lay_out=><components::$component as components::Component>::lay_out" "$work/query" || fail "missing $component witness adapter"
    done
    for engine in native interpreter; do
        status=0
        "$compiler" run whole.vva "${options[@]}" --grant output --engine "$engine" > "$work/$engine.out" 2> "$work/$engine.err" || status=$?
        case "$variant" in
            heading|dependent)
                [[ $status == 0 ]] || fail "$variant/$engine status $status"
                cmp "$example/expected.txt" "$work/$engine.out" || fail "$variant/$engine output"
                [[ ! -s "$work/$engine.err" ]] || fail "$variant/$engine stderr"
                ;;
            *)
                [[ $status != 0 ]] || fail "$variant/$engine did not trap"
                grep -Fq 'R0010 postcondition failed' "$work/$engine.out" "$work/$engine.err" || fail "$variant/$engine wrong trap"
                ;;
        esac
        routes=$((routes + 1))
    done
done
echo "ok proved bound: $routes engine routes, concrete heading only, extra return, mutable local, dynamic witness and forged predicate controls"
