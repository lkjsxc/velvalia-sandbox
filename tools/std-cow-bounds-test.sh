#!/usr/bin/env bash
# Source trait bounds and returned views stay independently checked in ordinary IR.
set -euo pipefail
if [[ $# -lt 1 || $# -gt 2 ]]; then
    printf 'usage: %s COMPILER [LIBRARY_DIR]\n' "$0" >&2
    exit 2
fi
compiler=$(realpath -- "$1")
library=$(realpath -- "${2:-library}")
cd "$(dirname "$0")/.."
mkdir -p target
work=$(mktemp -d "$PWD/target/std-cow-bounds.XXXXXX")
suite=tests/conformance/std_cow_bounds
count=0
for mode in off on; do
    "$compiler" test "$suite" --library-dir "$library" --debug-assertions "$mode" \
        --inline-limit 0 --jobs 1 --no-store
    for name in inherited-lifetime-unbounded constructor-explicit-borrow; do
        ir=$work/$name.$mode.vvair
        "$compiler" ir "$suite/$name.vva" --library-dir "$library" --debug-assertions "$mode" \
            --inline-limit 0 --no-store --entry probe -o "$ir"
        for engine in native interpreter; do
            "$compiler" run "$ir" --engine "$engine" --no-store --entry probe > "$work/output"
            printf '42\n' | cmp - "$work/output"
        done
    done
    while IFS='|' read -r name expected; do
        [[ -n $name ]] || continue
        source=$suite/$name.vva
        log=$work/$name.$mode.log
        if "$compiler" check "$source" --library-dir "$library" --debug-assertions "$mode" --no-store > "$log" 2>&1; then
            printf 'unexpected admission: %s (%s)\n' "$source" "$mode" >&2
            exit 1
        fi
        first=$(sed -n '1p' "$log")
        if [[ $first != "$source:$expected" ]]; then
            printf 'wrong refusal owner or cause: %s (%s)\n' "$source" "$mode" >&2
            cat "$log" >&2
            exit 1
        fi
        count=$((count + 1))
    done <<'CASES'
associated-duplicate|3:36: E_TYPE duplicate ?Sized relaxation
associated-explicit-sized|5:1: E_TRAIT associated type does not establish its declared bound
associated-family-boundary|3:30: E_UNSUPPORTED ?Sized is supported on named type parameters and plain trait associated types; other relaxations remain unsupported
associated-no-implicit-sized|4:1: E_TYPE this source position requires Sized; ?Sized values need a borrowed type
associated-other-relaxation|3:27: E_UNSUPPORTED relaxed bounds require the builtin Sized trait
associated-retain-default-sized|5:22: E_TRAIT associated type must establish its implicit Sized bound
associated-self-boundary|3:13: E_UNSUPPORTED ?Sized is supported on named type parameters and plain trait associated types; other relaxations remain unsupported
constructor-reference-impl-boundary|5:10: E_UNSUPPORTED regional trait arguments require independent trait parameters and no associated members or supertraits
constructor-reference-bound-only|4:19: E_UNSUPPORTED regional trait arguments require independent trait parameters and no associated members or supertraits
constructor-missing-borrow|5:40: E_TYPE type mismatch: expected &i64, found i64; help: make the expression and its declared context use the same type
inherited-associated-mismatch|7:25: E_TRAIT implementation method type differs from trait signature
inherited-associated-wrong-application|8:25: E_TRAIT implementation method type differs from trait signature
inherited-sized-premise|8:5: E_TRAIT implementation method type differs from trait signature
inherited-trait-premise|7:5: E_TRAIT implementation method type differs from trait signature
inherited-where-premise|7:5: E_TRAIT implementation method type differs from trait signature
inherited-equality-premise|8:5: E_TRAIT implementation method type differs from trait signature
inherited-lifetime-premise|7:39: E_TRAIT implementation method type differs from trait signature
overlap-relaxed|5:1: E_TRAIT overlapping trait implementations; previous implementation at tests/conformance/std_cow_bounds/overlap-relaxed.vva:4:1
overlap-shadow-str|6:1: E_TRAIT overlapping trait implementations; previous implementation at tests/conformance/std_cow_bounds/overlap-shadow-str.vva:5:1
overlap-sized|5:1: E_TRAIT overlapping trait implementations; previous implementation at tests/conformance/std_cow_bounds/overlap-sized.vva:4:1
CASES
done
[[ $count == 40 ]]
printf 'ok standard library bounds: 40 exact refusal owners and causes, 8 additional native/interpreter IR values across both configurations\n'
rm -rf -- "$work"
