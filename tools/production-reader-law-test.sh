#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
library=$PWD/library
spec=$PWD/tests/beyond-census/18-decoder-cursor
umask 077
mkdir -p target
work=$(mktemp -d "$PWD/target/production-reader-law.XXXXXX")
cleanup() {
    status=$?
    rm -f "$work/key"
    if [ "$status" -ne 0 ] || [ "${VELVALIA_READER_LAW_KEEP:-0}" = 1 ]; then
        printf 'Reader evidence retained at %s\n' "$work" >&2
    else
        rm -rf "$work"
    fi
    exit "$status"
}
trap cleanup EXIT
sh tools/stage-compiler-check-units.sh "$work/source"
head -c 32 /dev/urandom > "$work/key"
provider=$work/source/compiler_ir/ir_binary.vva
cp "$provider" "$work/decoder"
cp "$spec/behavior_main.vva" "$work/source/"
printf 'decoded\n' > "$work/expected"
printf 'true 1 2 true 578437695752307201 9\ntrue true true 42 true 23 true\n' > "$work/behavior.expected"
manifest=cursor_units.vva
states=9

unit() {
    command=$1
    shift
    "$compiler" "$command" "$manifest" --source-dir "$work/source" --library-dir "$library" \
        --store "$store" --store-key "$work/key" --stats "$@"
}

build() { unit build-units --grant out -o "$work/image"; }
disposition() { grep -Fq "VELVALIA_UNITS $2 total=2" "$1" || { cat "$1" >&2; exit 1; }; }
state_count() {
    grep -Eq "\"unit_transition_valid_states\":$states[,}]" "$1" || { cat "$1" >&2; exit 1; }
}
accept() {
    log=$work/$1.log
    build > "$log" 2>&1 || { cat "$log" >&2; exit 1; }
    disposition "$log" "$2"
    state_count "$log"
    "$work/image" > "$work/result"
    cmp "$work/expected" "$work/result"
    sed -n "s/.*\"unit_transition_replay_ms\":\([^,}]*\).*/$1 \1 ms/p" "$log"
}

sha256sum "$compiler"
for pair in 1 2 3; do
    store=$work/pair-$pair
    mkdir "$store"
    accept "cold-$pair" 'checked=2 reused=0 emitted=2'
    cp "$work/image" "$work/previous"
    accept "warm-$pair" 'checked=0 reused=2 emitted=0'
    cmp "$work/previous" "$work/image"
done
sha256sum "$work/image"
unit check-units > "$work/check-units.log" 2>&1
state_count "$work/check-units.log"

behavior() {
    "$compiler" run behavior_main.vva --source-dir "$work/source" --library-dir "$library" \
        --no-store --engine "$1" --grant out
}
cat "$spec/behavior.vva" >> "$provider"
for engine in native interpreter; do
    behavior "$engine" > "$work/behavior.$engine"
    cmp "$work/behavior.expected" "$work/behavior.$engine"
done

for edit in "$spec"/wrong-*.sed; do
    name=$(basename "$edit" .sed)
    reason=$(sed -n 's/^# reason: //p' "$edit")
    sed -f "$edit" "$work/decoder" > "$provider"
    if cmp -s "$provider" "$work/decoder"; then
        printf 'Reader edit failed to apply in %s\n' "$name" >&2
        exit 1
    fi
    store=$work/$name
    mkdir "$store"
    for phase in cold warm; do
        log=$work/$name-$phase.log
        if build > "$log" 2>&1; then
            printf 'unexpected Reader publication for %s %s\n' "$name" "$phase" >&2
            exit 1
        fi
        grep -E '(ir_binary|cursor_probe)\.vva:[0-9]+:[0-9]+: E_UNIT_LAW ' "$log" |
            grep -F "$reason" || { cat "$log" >&2; exit 1; }
        detail=checked
        if [ "$phase" = warm ]; then detail=reused; fi
        grep -Fq "name=compiler_ir disposition=$detail" "$log"
        grep -Fq "name=cursor_probe disposition=$detail" "$log"
        cmp "$work/previous" "$work/image"
    done

    cat "$spec/behavior.vva" >> "$provider"
    behavior interpreter > "$work/$name.behavior"
    if [ "$name" = wrong-decoy-boolean ] || [ "$name" = wrong-unseal ]; then
        cmp "$work/behavior.expected" "$work/$name.behavior"
    elif cmp -s "$work/behavior.expected" "$work/$name.behavior"; then
        printf 'Reader behavior unchanged in %s\n' "$name" >&2
        exit 1
    fi
done
printf 'ok production Reader law (9 symbolic exits, native/interpreter controls, cold/warm refusal)\n'

manifest=cursor_slice_units.vva
states=3
cp "$work/decoder" "$provider"
store=$work/slice
mkdir "$store"
accept slice-cold 'checked=2 reused=0 emitted=2'
cp "$work/image" "$work/previous"
accept slice-warm 'checked=0 reused=2 emitted=0'
cmp "$work/previous" "$work/image"

# The cursor and slice end still agree. The returned view starts too late.
sed '/Some(&self.data\[start\.\.end\])/s/start\.\.end/end..end/' "$work/decoder" > "$provider"
if cmp -s "$work/decoder" "$provider"; then
    printf 'Reader slice edit failed to apply\n' >&2
    exit 1
fi
store=$work/slice-wrong-start
mkdir "$store"
for detail in checked reused; do
    log=$work/slice-wrong-start-$detail.log
    if build > "$log" 2>&1; then
        printf 'unexpected Reader slice publication on %s path\n' "$detail" >&2
        exit 1
    fi
    grep -E 'ir_binary\.vva:[0-9]+:[0-9]+: E_UNIT_LAW ' "$log" |
        grep -F 'reader payload differs from the client method model' || { cat "$log" >&2; exit 1; }
    grep -Fq "name=compiler_ir disposition=$detail" "$log"
    grep -Fq "name=cursor_probe disposition=$detail" "$log"
    cmp "$work/previous" "$work/image"
done
printf 'ok production Reader exact slice law (3 symbolic exits, cold/warm refusal)\n'
