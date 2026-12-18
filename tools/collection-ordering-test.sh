#!/usr/bin/env bash
# Public programs, exact ownership observations, and mutations of the production
# algorithms. All compiler invocations use ordinary checked admission.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { echo "usage: $0 COMPILER" >&2; exit 2; }
compiler=$(realpath "$1")
mkdir -p target
out=${VELVALIA_COLLECTION_OUT:-$(mktemp -d "$PWD/target/collection-ordering.XXXXXX")}
mkdir -p "$out"
out=$(realpath "$out")
[[ ! -e $out/results.tsv ]] || { echo "choose a fresh collection output directory: $out" >&2; exit 2; }
limit=${VELVALIA_COLLECTION_TIMEOUT:-120}
printf 'case\tphase\texit\tverdict\n' > "$out/results.tsv"
run() {
    local name=$1 phase=$2; shift 2
    local log="$out/$name/$phase"
    mkdir -p "$out/$name"
    printf '%q ' "$@" > "$log.cmd"; printf '\n' >> "$log.cmd"
    result=0
    timeout --kill-after=5s "$limit" "$@" > "$log.stdout" 2> "$log.stderr" || result=$?
    printf '%s\n' "$result" > "$log.status"
}
record() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$result" "$3" >> "$out/results.tsv"; }
fail() { echo "FAIL $1 $2; logs: $out/$1" >&2; cat "$out/$1/$2.stderr" >&2; exit 1; }
success() {
    run "$@"
    [[ $result == 0 && ! -s $out/$1/$2.stderr ]] || fail "$1" "$2"
    record "$1" "$2" PASS
}
mutate() {
    local file=$1 from=$2 to=$3
    awk -v from="$from" -v to="$to" '
        { at=index($0,from); if(at){ count++; print substr($0,1,at-1) to substr($0,at+length(from)); } else print; }
        END { if(count != 1) exit 1; }
    ' "$file" > "$file.edit" || { echo "mutation anchor mismatch: $file: $from" >&2; exit 1; }
    mv "$file.edit" "$file"
}
# Fixed event framing and exact per-ID multiplicities; no heap-layout/tie-order
# prediction is derived from the implementation being tested.
drop_oracle() {
    local data group
    [[ $(wc -c < "$1") == 36 ]] || return 1
    data=$(cat "$1")
    [[ $data =~ ^PS([A-F]{6})\|ER([A-F]{6})\|CS([A-F]{6})\|VS([A-F]{6})!$ ]] || return 1
    local groups=("${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" "${BASH_REMATCH[4]}")
    for group in "${groups[@]}"; do
        [[ $(printf '%s' "$group" | fold -w1 | LC_ALL=C sort | tr -d '\n') == ABCDEF ]] || return 1
    done
}

# Preserve the authored desired programs; check, build, and both execution routes.
for name in 06-priority-scheduler 30-sort-records; do
    source="tests/gap-census/desired/$name.vva"
    success "$name" check "$compiler" check "$source" --no-store
    success "$name" build "$compiler" build "$source" --no-store -o "$out/$name/image"
    success "$name" image "$out/$name/image"
    [[ ! -s $out/$name/image.stdout ]] || fail "$name" image
    for engine in native interpreter; do
        success "$name" "$engine" "$compiler" run "$source" --engine "$engine" --no-store
        cmp -s "$out/$name/$engine.stdout" <(printf '42\n') || fail "$name" "$engine"
    done
    success "$name" export "$compiler" ir "$source" --no-store -o "$out/$name/program.vvair"
    success "$name" ir-check "$compiler" check "$out/$name/program.vvair" --no-store
    for engine in native interpreter; do
        success "$name" "ir-$engine" "$compiler" run "$out/$name/program.vvair" --engine "$engine" --no-store
        cmp -s "$out/$name/ir-$engine.stdout" <(printf '42\n') || fail "$name" "ir-$engine"
    done
done
success public conformance "$compiler" test tests/conformance/collection_ordering --no-store --jobs "${VELVALIA_GATE_JOBS:-4}"

# Add only a test entry and export to a private source-library copy. The heap,
# comparator wrappers and transfer functions remain byte-for-byte production.
cp -R library "$out/observed-library"
cat tests/collection-ordering/heap_drop_extension.vva >> "$out/observed-library/binary_heap.vva"
mutate "$out/observed-library/lib.vva" '    pub use crate::binary_heap::BinaryHeap;' $'    pub use crate::binary_heap::BinaryHeap;\n    pub use crate::binary_heap::collection_drop_probe;'
source=tests/collection-ordering/heap_drop.vva
success heap-drops check "$compiler" check "$source" --library-dir "$out/observed-library" --no-store
success heap-drops build "$compiler" build "$source" --library-dir "$out/observed-library" --no-store -o "$out/heap-drops/image"
success heap-drops image "$out/heap-drops/image"
drop_oracle "$out/heap-drops/image.stdout" || fail heap-drops image
for engine in native interpreter; do
    success heap-drops "$engine" "$compiler" run "$source" --library-dir "$out/observed-library" --engine "$engine" --no-store
    drop_oracle "$out/heap-drops/$engine.stdout" || fail heap-drops "$engine"
done

for mutant in duplicate-payload drop-payload heap-order unstable-keys duplicate-owner; do
    lib="$out/$mutant/library"
    mkdir -p "$out/$mutant"
    cp -R library "$lib"
    source=tests/conformance/collection_ordering/heap_affine.vva
    case $mutant in
        duplicate-payload)
            mutate "$lib/binary_heap.vva" 'impl<T: Ord> BinaryHeap<T>' 'impl<T: Ord + Clone> BinaryHeap<T>'
            mutate "$lib/binary_heap.vva" 'fn pop_by<T, F:' 'fn pop_by<T: Clone, F:'
            mutate "$lib/binary_heap.vva" 'let mut removed = values.swap_remove(0);' 'let mut removed = values[0].clone(); drop(values.pop());'
            ;;
        drop-payload)
            mutate "$lib/binary_heap.vva" 'values.push(spare);' 'drop(spare);'
            ;;
        heap-order)
            mutate "$lib/binary_heap.vva" 'if !less(&values[position], &values[child]) { break; }' 'if less(&values[position], &values[child]) { break; }'
            source=tests/conformance/collection_ordering/heap_basic.vva
            ;;
        unstable-keys)
            mutate "$lib/sequence.vva" 'key(left) <= key(right)' 'key(left) < key(right)'
            source=tests/conformance/collection_ordering/sort_stability.vva
            ;;
        duplicate-owner)
            mutate "$lib/binary_heap.vva" 'let held = std::mem::replace(&mut values[left], spare);' 'let stolen = spare; let held = std::mem::replace(&mut values[left], spare);'
            ;;
    esac
    if [[ $mutant == duplicate-owner ]]; then
        run "$mutant" check "$compiler" check "$source" --library-dir "$lib" --no-store
        [[ $result == 1 ]] && grep -q -F 'E_MOVE spare is uninitialized or moved on a reachable path' "$out/$mutant/check.stderr" || fail "$mutant" check
        record "$mutant" check REFUSED
        continue
    fi
    success "$mutant" check "$compiler" check "$source" --library-dir "$lib" --no-store
    success "$mutant" build "$compiler" build "$source" --library-dir "$lib" --no-store -o "$out/$mutant/image"
    for engine in native interpreter; do
        run "$mutant" "$engine" "$compiler" run "$source" --library-dir "$lib" --engine "$engine" --no-store
        # The independent fixture assertion must kill the admitted algorithm;
        # a parser/type failure or an implementation-internal trap is no credit.
        [[ $result == 1 ]] && grep -q -E 'R0005' "$out/$mutant/$engine.stderr" && grep -q -F "$source:" "$out/$mutant/$engine.stderr" || fail "$mutant" "$engine"
        record "$mutant" "$engine" KILLED
    done
done

# A logical drop may run its destructor exactly once yet lose a payload. The
# event oracle also checks that it is not destroyed during rearrangement.
mutate "$out/observed-library/binary_heap.vva" 'values.push(spare);' 'drop(spare);'
for engine in native interpreter; do
    run premature-drop "$engine" "$compiler" run tests/collection-ordering/heap_drop.vva --library-dir "$out/observed-library" --engine "$engine" --no-store
    [[ $result == 0 && ! -s $out/premature-drop/$engine.stderr ]] || fail premature-drop "$engine"
    if drop_oracle "$out/premature-drop/$engine.stdout"; then fail premature-drop "$engine"; fi
    record premature-drop "$engine" KILLED
    cmp -s "$out/heap-drops/$engine.stdout" "$out/premature-drop/$engine.stdout" && fail premature-drop "$engine"
done

# Ordinary frontend checkpoint reuse retains exact checked operation identity.
mkdir -p "$out/checkpoint/store"
(umask 077; head -c 32 /dev/urandom > "$out/checkpoint/key")
trap 'rm -f "$out/checkpoint/key"' EXIT
for specimen in heap_affine sort_stability; do
    for state in cold warm; do
        "$compiler" ir "tests/conformance/collection_ordering/$specimen.vva" --library-dir library \
            --store "$out/checkpoint/store" --store-key "$out/checkpoint/key" --stats \
            -o "$out/checkpoint/$specimen-$state.vvair" > "$out/checkpoint/$specimen-$state.stdout" 2> "$out/checkpoint/$specimen-$state.stderr"
    done
    cmp "$out/checkpoint/$specimen-cold.vvair" "$out/checkpoint/$specimen-warm.vvair"
    grep -q -E '"front_reused":[1-9][0-9]*' "$out/checkpoint/$specimen-warm.stderr"
    grep -q -E '"checked_reused":0([,}])' "$out/checkpoint/$specimen-warm.stderr"
    grep -q -E '"checked_rechecked":[1-9][0-9]*' "$out/checkpoint/$specimen-warm.stderr"
done
printf 'ok collection ordering: %s phase observations; logs: %s\n' "$(($(wc -l < "$out/results.tsv")-1))" "$out"
