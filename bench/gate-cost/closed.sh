#!/usr/bin/env bash
# Compare every closed receipt. The 28-contract bundle includes test_runner.vva
# itself, so build each of its actual source snapshots with both compilers.
set -euo pipefail
root=$(realpath "${1:?external results directory}")
unset VELVALIA_STORE VELVALIA_STORE_KEY
base=f24afcf5524335bc3f729a8fabab389da06777e9
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git archive "$base" src library tools/closed-semantics.sh | tar -x -C "$work"
cd "$work"
dir=target/gate/closed
for source in before after; do
    data="$root/$source"
    [[ $(cat "$data/head") = "$base" ]]
    other=before
    if [[ $source = before ]]; then other=after; fi
    compiler="$root/$other/compiler.bin"
    [[ $(sha256sum "$compiler" | cut -d' ' -f1) = $(cut -d' ' -f1 "$root/$other/compiler") ]]

    # The source's own gate already built these products with its own compiler.
    git apply --include=src/test_runner.vva "$data/diff.patch"
    printf 'source=%s compiler=%s\n' "$source" "$other"
    sha256sum src/test_runner.vva
    mkdir -p "$dir"
    "$compiler" build src/gate_reuse_main.vva -o "$dir/runner" --no-store
    "$compiler" ir src/closed_semantics.vva -o "$dir/cases.vvair" --no-store
    "$compiler" build-entries "$dir/cases.vvair" -o "$dir" --artifact cases=main --no-store
    for name in runner cases.vvair cases cases.authority; do
        digest=$(sha256sum "$dir/$name" | cut -d' ' -f1)
        printf '%s  %s\n' "$digest" "$name"
        grep -Fqx "$name"$'\t'"$digest" "$data/closed-products.tsv"
    done
    bash tools/closed-semantics.sh "$compiler" run > rerun.log
    grep '^VELVALIA_CLOSED_GATE ' "$data/logs/details-closed-semantics.log" | cmp - rerun.log
    receipt=$(sed -n 's/^VELVALIA_CLOSED_GATE reused=0 rerun=28 .* closure=//p' rerun.log)
    grep -Fqx $'closed-semantics\t28\t'"$receipt" "$data/closed.tsv"
    cat rerun.log
    git apply --reverse --include=src/test_runner.vva "$data/diff.patch"
    mv "$dir" "$source"
done
