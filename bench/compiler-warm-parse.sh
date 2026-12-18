#!/usr/bin/env bash
# Matched, same-host comparison on the compiler root, with disjoint stores.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."
if (($# != 2 && $# != 3)); then
    printf 'usage: %s BASELINE CANDIDATE|- [SOURCE_REVISION]\n' "$0" >&2
    exit 2
fi
baseline=$(realpath "$1")
candidate=$2
if [[ $candidate != - ]]; then candidate=$(realpath "$candidate"); fi
revision=$(git rev-parse --verify "${3:-HEAD}^{commit}")
unset VELVALIA_STORE VELVALIA_STORE_KEY
umask 077
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
mkdir "$work/source" "$work/A" "$work/B"
git archive "$revision" src library | tar -x -C "$work/source"
cp "$baseline" "$work/baseline"
if [[ $candidate != - ]]; then cp "$candidate" "$work/candidate"; fi
head -c 32 /dev/urandom > "$work/key"
bash bench/compiler-warm-edits.sh "$work/source/src/driver.vva" "$work"
cd "$work/source"
printf '# source=%s baseline=%s candidate=%s started_utc=%s\n' "$revision" \
    "$(sha256sum "$work/baseline" | cut -d' ' -f1)" \
    "$(if [[ $candidate != - ]]; then sha256sum "$work/candidate" | cut -d' ' -f1; else echo '-'; fi)" "$(date -u +%FT%TZ)"
printf '%s\n' $'label\tproducer\tvariant\twall_s\tpeak_rss_KiB\tload_before_1_5_15\tload_after_1_5_15\tload_parse_ms\tresolve_ms\ttype_ms\tkey_hash_ms\tfront_restore_ms\tbuild_ir_ms\tcheck_body_ms\tstore_io_ms\tparsed_files\treused_files\tresolve_reused\tfrontend_definitions\tIR_bodies_checked\tIR_proofs_reused'
sample() {
    local label=$1 role=$2 variant=$3 exe before after wall rss
    if [[ $role == A ]]; then exe=$work/baseline; else exe=$work/candidate; fi
    cp "$work/$variant" src/driver.vva
    before=$(cut -d' ' -f1-3 /proc/loadavg)
    if ! /usr/bin/time -f '%e %M' -o "$work/$label.time" \
        timeout --kill-after=10s 900s "$exe" check src/main.vva --library-dir library \
        --store "$work/$role" --store-key "$work/key" --store-bytes 2147483648 --stats \
        > "$work/$label.out" 2> "$work/$label.err"; then
        cat "$work/$label.err" >&2
        exit 1
    fi
    after=$(cut -d' ' -f1-3 /proc/loadavg)
    read -r wall rss < "$work/$label.time"
    sed -n 's/^VELVALIA_STATS //p' "$work/$label.err" | jq -er \
        --arg label "$label" --arg role "$role" --arg variant "$variant" \
        --arg wall "$wall" --arg rss "$rss" --arg before "$before" --arg after "$after" '
        [$label, $role, $variant, $wall, $rss, $before, $after,
         .load_parse_ms, (.resolve_ms // "-"), (.type_ms // "-"), .key_hash_ms,
         (.front_restore_ms // "-"), (.build_ir_ms // "-"), (.check_body_ms // "-"),
         (.store_io_ms // "-"), (.parse_files_parsed // "-"), (.parse_files_reused // "-"),
         (.resolve_reused // "-"), .front_definitions, (.ir_functions - .checked_reused),
         .checked_reused] | @tsv'
    if [[ $label =~ ^literal ]]; then
        sed -n 's/^VELVALIA_STATS //p' "$work/$label.err" | jq -e '
            .front_definitions == 1 and .ir_functions - .checked_reused == 1' >/dev/null
        if [[ $role == B ]]; then
            sed -n 's/^VELVALIA_STATS //p' "$work/$label.err" | jq -e '
                .parse_files_parsed == 1 and .parse_files_reused > 0' >/dev/null
        fi
    fi
}
pair() {
    local label=$1 variant=$2 order=$3
    if [[ $candidate == - ]]; then sample "$label-A" A "$variant"; return; fi
    if [[ $order == AB ]]; then
        sample "$label-A" A "$variant"
        sample "$label-B" B "$variant"
    else
        sample "$label-B" B "$variant"
        sample "$label-A" A "$variant"
    fi
}
pair cold base AB
pair unchanged base AB
orders=(AB BA BA AB AB BA)
for n in {1..6}; do pair "literal-$n" "edit$n" "${orders[n-1]}"; done
# Restore the baseline source in each store before measuring cumulative real
# edits. This reset is not a timed edited observation.
pair reset base AB
for n in {1..6}; do pair "real-$n" "real$n" "${orders[n-1]}"; done
