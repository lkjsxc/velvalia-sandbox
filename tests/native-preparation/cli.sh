#!/usr/bin/env bash
# Compare real producer routes at one logical input and one profile output path.
set -euo pipefail
work=$1
shift
umask 077
mkdir "$work"/{input,reference}
head -c 32 /dev/urandom > "$work/key"
source_file=tests/native-preparation/graph.vva
root="$work/input"
graph="$root/main.vva"
same() {
    if [[ $side == A && ! -e "$work/reference/$1" ]]; then cp "$2" "$work/reference/$1"
    else cmp "$2" "$work/reference/$1"; fi
}
field() {
    sed -n "s/.*\"$1\":\([0-9][0-9]*\).*/\1/p" "$work/build.log" |
        awk '{total += $1} END {print total+0}'
}
build() {
    local stage=$1
    shift
    "$compiler" build "$input" "${common[@]}" "${profile[@]}" "$@" --stats -o "$work/image" \
        > "$work/out" 2> "$work/build.log" || { cat "$work/build.log" >&2; return 1; }
    test ! -s "$work/out"
    test "$(grep -c '^VELVALIA_STATS ' "$work/build.log")" -eq 1
    if grep -Ev '^VELVALIA_(STATS|STORE_IO) ' "$work/build.log" >&2; then return 1; fi
    grep -q '^VELVALIA_STATS .*"stopped_stage":"done"' "$work/build.log"
    [[ $(field build_reused) == 0 ]]
    same "$stem-$stage" "$work/image"
}
set_graph() {
    if [[ $1 == original ]]; then cp "$source_file" "$graph"
    else sed 's/fn suffix() -> i64 { 1 }/fn suffix() -> i64 { 2 }/' "$source_file" > "$graph"; fi
    "$compiler" ir main.vva "${common[@]}" --no-store > "$root/graph.vvair"
    same "$1.vvair" "$root/graph.vvair"
}
for side in A B; do
    compiler=$1
    common=(--source-dir "$root" --entry probe --inline-limit 0)
    shift
    for input in main.vva graph.vvair; do
        for mode in plain profile; do
            stem=$input-$mode
            set_graph original
            profile=()
            if [[ $mode == profile ]]; then profile=(--profile --profile-ir "$work/selected.vvair"); fi
            build fresh --no-store
            if [[ $mode == profile ]]; then
                same "$stem-selected.vvair" "$work/selected.vvair"
                grep -aFq '$platform::unix_connect' "$work/image"
                if grep -aFq '$platform::file_storage_open' "$work/image"; then exit 1; fi
                profile=(--profile)
            fi
            cp "$work/image" "$work/fresh"
            store="$work/$side-$stem"
            mkdir "$store"
            cached=(--store "$store" --store-key "$work/key")
            build cold "${cached[@]}"
            cmp "$work/fresh" "$work/image"
            [[ $(field emitted_reused) == 0 ]]
            find "$store" -maxdepth 1 -name 'inputs-image-*' -type f -delete
            build warm "${cached[@]}"
            cmp "$work/fresh" "$work/image"
            warm=$(field emitted_reused)
            find "$store" -maxdepth 1 -name 'inputs-image-*' -type f -delete
            set_graph edited
            build mixed "${cached[@]}"
            mixed=$(field emitted_reused)
            printf '%s %s accepted %s warm, %s mixed\n' "$side" "$stem" "$warm" "$mixed"
            ((warm == 6 && mixed == 5))
            cp "$work/image" "$work/mixed"
            build edited --no-store
            cmp "$work/mixed" "$work/image"
            if cmp -s "$work/fresh" "$work/image"; then exit 1; fi
        done
        set_graph original
        for engine in native interpreter; do
            "$compiler" run "$input" "${common[@]}" --no-store --engine "$engine" > "$work/out" 2> "$work/err"
            printf '42\n' | cmp - "$work/out"
            test ! -s "$work/err"
        done
    done
    printf '\npub fn storage(mut file: File) { file.sync().unwrap(); }\n' >> "$graph"
    input=main.vva
    stem=storage
    profile=(--profile)
    build explicit --no-store
    grep -aFq '$platform::file_storage_open' "$work/image"
    sed 's/assert_eq!(self.value, 20)/assert_eq!(self.value, 21)/' "$source_file" > "$graph"
    for engine in native interpreter; do
        status=0
        "$compiler" run main.vva "${common[@]}" --no-store --engine "$engine" > "$work/out" 2> "$work/err" || status=$?
        [[ $status == 1 && ! -s $work/out ]]
        printf '%s/main.vva:6: R0005 assertion failed\n' "$root" | cmp - "$work/err"
        same "trap-$engine" "$work/err"
    done
    for name in scalar stack three-way; do
        source="tests/uefi/$name.vva"
        if [[ $name == three-way ]]; then source="tests/native-preparation/$name.vva"; fi
        "$compiler" ir "$source" --no-store -o "$work/$name.vvair"
        same "$name.vvair" "$work/$name.vvair"
        for firmware in "$source" "$work/$name.vvair"; do
            "$compiler" build "$firmware" --target x86_64-uefi --no-store -o "$work/firmware"
            if [[ $firmware == *.vva ]]; then cp "$work/firmware" "$work/$name.efi"
            else cmp "$work/firmware" "$work/$name.efi"; fi
            if [[ $name == three-way ]]; then
                "$compiler" build "$firmware" --inline-limit 0 --no-store -o "$work/three-way.elf"
                same three-way.elf "$work/three-way.elf"
            fi
        done
        same "$name.efi" "$work/firmware"
    done
    # An unused Image enables helpers but has no data relocation. An unused
    # Environment still contributes its platform symbols. Both bodies restore.
    sed '/^fn "twice"/i type "Image" image\ntype "Environment" environment' \
        "$work/scalar.vvair" > "$root/unused.vvair"
    common=(--source-dir "$root" --entry main --inline-limit 0)
    input=unused.vvair
    stem=unused
    store="$work/$side-$stem"
    mkdir "$store"
    cached=(--store "$store" --store-key "$work/key")
    build cold "${cached[@]}"
    grep -aFq '$platform::environment_lookup' "$work/image"
    cp "$work/image" "$work/unused-cold"
    find "$store" -maxdepth 1 -name 'inputs-image-*' -type f -delete
    build warm "${cached[@]}"
    cmp "$work/unused-cold" "$work/image"
    [[ $(field emitted_reused) == 2 ]]
done
for mode in plain profile; do
    for stage in fresh cold warm mixed edited; do
        cmp "$work/reference/main.vva-$mode-$stage" "$work/reference/graph.vvair-$mode-$stage"
    done
done
echo 'ok source and serialized IR, cache, profile, execution, traps and firmware'
