#!/usr/bin/env bash
# Exercise the independent fixture producer on live Git and archive mutations.
set -euo pipefail
export LC_ALL=C GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT
work=$(mktemp -d "$1/package-inventory.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
source="$work/source"
mkdir -p "$source/src"
printf 'permission\n' > "$source/LICENSE"
printf 'pub fn answer() -> u8 { 7 }\n' > "$work/code"
cp "$work/code" "$source/src/lib.rs"
git_at() {
    git -c core.hooksPath=/dev/null -c core.fsmonitor=false -c commit.gpgsign=false \
        -c user.name=Fixture -c user.email=fixture@example.invalid -C "$source" "$@"
}
git_at init -q
git_at add LICENSE src/lib.rs
git_at commit -qm fixture
revision=$(git_at rev-parse HEAD)
cases=0
produce() {
    local want=$1 route=$2 input=$3 reason=$4 checksum=${5:-} child=${6:-} status=0
    ((cases+=1))
    local prefix="$work/package-$cases"
    local -a command=(bash tools/programs-package-fixture.sh "$route" "$source" "$input")
    if [[ $route == archive ]]; then command+=("$checksum"); fi
    command+=(fixture 1.0 "$prefix")
    if [[ -n $child ]]; then command+=("$child"); fi
    if [[ -p $input ]]; then command=(timeout --kill-after=1s 5s "${command[@]}"); fi
    "${command[@]}" > "$work/tree" 2> "$work/stderr" || status=$?
    if [[ $status != "$want" ]]; then
        printf 'inventory control %s: expected status %s, got %s\n' "$cases" "$want" "$status" >&2
        cat "$work/stderr" >&2
        exit 1
    fi
    if [[ $want == 0 ]]; then
        test ! -s "$work/stderr"
        test -s "$prefix.pin.json"
        test -s "$prefix.manifest.json"
    else
        test ! -e "$prefix.pin.json"
        test ! -e "$prefix.manifest.json"
        test ! -s "$work/tree"
        grep -Fx -- "$reason" "$work/stderr" > /dev/null
    fi
}
produce 0 git "$revision" ''
cp "$work/tree" "$work/git-tree"
ln -s "$work/package-1.pin.json" "$work/linked-pin"
produce 1 git "$revision" "not a regular fixture dependency pin" "" "$work/linked-pin"
printf 'pub fn answer() -> u8 { 8 }\n' > "$source/src/lib.rs"
produce 1 git "$revision" 'tracked source differs from Git object'
git_at add src/lib.rs
produce 1 git "$revision" 'Git index differs from HEAD'
git_at reset -q HEAD -- src/lib.rs
cp "$work/code" "$source/src/lib.rs"
rm "$source/src/lib.rs"
ln -s ../LICENSE "$source/src/lib.rs"
produce 1 git "$revision" 'symlink source node'
rm "$source/src/lib.rs"
cp "$work/code" "$source/src/lib.rs"

# Independently authored regular-file ustar specimen (Archive::Tar); replay its
# exact tar bytes through the host gzip -n fixture profile for portability.
gzip -dc tools/fixtures/programs-package.tar.gz > "$work/original.tar"
gzip -n -c "$work/original.tar" > "$work/original.crate"
archive_case() {
    local want=$1 bytes=$2 reason=$3 checksum=${4:-}
    if [[ -z $checksum ]]; then read -r checksum _ < <(sha256sum "$bytes"); fi
    produce "$want" archive "$bytes" "$reason" "$checksum"
}
archive_case 0 "$work/original.crate" ''
cmp "$work/git-tree" "$work/tree"
# The independent reference producer's logical digest of the two-file tree.
printf 'a019ff527623668cf9577dce42ac639a16d3a89b0e227a3fdbcd3f8313ef0c31\n' > "$work/expected-tree"
cmp "$work/expected-tree" "$work/tree"
printf -v wrong_checksum '%064d' 0
archive_case 1 "$work/original.crate" 'archive checksum mismatch' "$wrong_checksum"
mkfifo "$work/archive-fifo"
archive_case 1 "$work/archive-fifo" 'not a regular file' "$wrong_checksum"
cat "$work/original.crate" "$work/original.crate" > "$work/concat.crate"
archive_case 1 "$work/concat.crate" 'noncanonical compressed payload'
{ cat "$work/original.crate"; printf 'trailing compressed payload'; } > "$work/trailing.crate"
archive_case 1 "$work/trailing.crate" 'invalid compressed payload'
cat "$work/original.tar" "$work/original.tar" | gzip -n -c > "$work/concat-tar.crate"
archive_case 1 "$work/concat-tar.crate" 'trailing tar payload'
cp "$work/original.tar" "$work/short.tar"
truncate -s -1 "$work/short.tar"
gzip -n -c "$work/short.tar" > "$work/short.crate"
archive_case 1 "$work/short.crate" 'tar length is not block-aligned'
cp "$work/original.tar" "$work/bad-header.tar"
printf X | dd of="$work/bad-header.tar" bs=1 conv=notrunc status=none
gzip -n -c "$work/bad-header.tar" > "$work/bad-header.crate"
archive_case 1 "$work/bad-header.crate" 'tar header checksum mismatch'

# The first member is the 11-byte LICENSE. Change only the last byte of its
# data block, leaving the header checksum and all owned file bytes intact.
cp "$work/original.tar" "$work/bad-data-padding.tar"
printf X | dd of="$work/bad-data-padding.tar" bs=1 seek=1023 conv=notrunc status=none
gzip -n -c "$work/bad-data-padding.tar" > "$work/bad-data-padding.crate"
archive_case 1 "$work/bad-data-padding.crate" 'non-zero tar data padding'
cmp "$work/stderr" <(printf '%s\n' 'non-zero tar data padding')

# Mutate one byte of the first header, then independently recompute its
# unsigned checksum (with the eight checksum bytes treated as spaces).
header_refusal() {
    local label=$1 offset=$2 reason=$3 tar checksum
    tar="$work/$label.tar"
    cp "$work/original.tar" "$tar"
    printf X | dd of="$tar" bs=1 seek="$offset" conv=notrunc status=none
    checksum=$(od -An -v -tu1 -N512 "$tar" | awk '
        { for (i=1;i<=NF;i++) { sum+=(at>=148 && at<156 ? 32 : $i); at++ } }
        END { print sum }')
    printf '%06o\0 ' "$checksum" | dd of="$tar" bs=1 seek=148 conv=notrunc status=none
    gzip -n -c "$tar" > "$work/$label.crate"
    archive_case 1 "$work/$label.crate" "$reason"
    cmp "$work/stderr" <(printf '%s\n' "$reason")
}
header_refusal bad-magic 257 'invalid ustar magic'
header_refusal bad-magic-nul 262 'invalid ustar magic'
header_refusal bad-version 263 'invalid ustar version'
header_refusal bad-linkname 157 'non-empty tar linkname'
header_refusal bad-header-padding 511 'non-zero tar header padding'
printf 'different bytes\n' > "$source/src/lib.rs"
archive_case 1 "$work/original.crate" 'extracted source differs from archive member'
git_at add src/lib.rs
git_at commit -qm substitute
substitute=$(git_at rev-parse HEAD)
git_at reset --soft "$revision"
git_at replace "$revision" "$substitute"
produce 1 git "$revision" 'Git index differs from HEAD'
printf 'ok package inventory: %s controls, exact Git/archive trees and compressed/tar framing refusals\n' "$cases"
