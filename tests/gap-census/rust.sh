#!/usr/bin/env bash
# Independent Rust witness for each compatible source, with no syntax rewrite.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=tests/gap-census
out=${VELVALIA_CENSUS_OUT:-target/gap-census}/rust
mkdir -p "$out"
rustc --version >"$out/version"
printf 'program\tcurrent\tdesired\n'
witness() {
    local id=$1 source=$2 expected=$3 dir="$out/$1" rc=0
    if grep -Eq '^\s*#\[(requires|ensures|sealed|must_consume)|std::arena::' "$source"; then
        printf 'not-comparable'
        return
    fi
    mkdir -p "$dir"
    { cat "$source"; printf '\nfn main() { println!("{}", probe()); }\n'; } >"$dir/source.rs"
    printf 'rustc --edition=2024 --crate-name census -Awarnings %q -o %q\n' "$dir/source.rs" "$dir/image" >"$dir/compile.cmd"
    timeout 120s rustc --edition=2024 --crate-name census -Awarnings "$dir/source.rs" -o "$dir/image" >"$dir/compile.stdout" 2>"$dir/compile.stderr" || rc=$?
    if (( rc != 0 )); then
        code=$(grep -Eom1 'E[0-9]{4}' "$dir/compile.stderr" | head -1 || :)
        printf 'reject:%s' "${code:-other}"
        return
    fi
    timeout 120s "$dir/image" >"$dir/run.stdout" 2>"$dir/run.stderr" || rc=$?
    if (( rc != 0 )); then printf 'runtime:%s' "$rc"
    elif cmp -s "$dir/run.stdout" <(printf '%s\n' "$expected"); then printf 'ok'
    else printf 'wrong:%s' "$(sha256sum "$dir/run.stdout" | cut -c1-12)"; fi
}
while IFS=$'\t' read -r name expected gap note; do
    a=$(witness "$name/current" "$root/current/$name.vva" "$expected")
    b=same
    if [[ -f "$root/desired/$name.vva" ]]; then b=$(witness "$name/desired" "$root/desired/$name.vva" "$expected"); fi
    printf '%s\t%s\t%s\n' "$name" "$a" "$b"
done <"$root/corpus.tsv"
