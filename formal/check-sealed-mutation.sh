#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
compiler=${VELVALIA_COMPILER:-target/velvalia}
case "$("$lean" --version)" in "Lean (version 4.19.0,"*) ;; *) echo 'expected Lean 4.19.0' >&2; exit 1;; esac
mkdir -p target
tmp=$(mktemp -d "$PWD/target/sealed-mutation.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"
for module in Scalar Native Input Calls Bundle CallInput CallRules SealedOwners SealedInvariants \
        SealedMutation MutationCounter; do
    "$lean" -DwarningAsError=true -o "$tmp/$module.olean" "formal/$module.lean" > "$tmp/lean.log" || {
        cat "$tmp/lean.log"; exit 1;
    }
    cat "$tmp/lean.log"
    awk '/depends on axioms:/ {
        sub(/^.*depends on axioms: /,"")
        gsub(/\[|\]|,/, " ")
        for (i=1; i<=NF; ++i) if ($i != "propext" && $i != "Quot.sound") exit 1
    }' "$tmp/lean.log"
done

src=formal/examples/sealed/mutable-counter.vva
for scenario in carry full; do
    case $scenario in
        carry) cp "$src" "$tmp/source.vva";;
        full) sed 's/Counter::make(255i64)/Counter::make(256i64)/' "$src" > "$tmp/source.vva";;
    esac
    "$compiler" ir "$tmp/source.vva" --no-store -o "$tmp/program.vvair"
    "$compiler" check "$tmp/program.vvair" --no-store
    for engine in native interpreter; do
        status=0
        "$compiler" run "$tmp/program.vvair" --engine "$engine" --no-store >"$tmp/out" 2>"$tmp/err" || status=$?
        case $scenario in
            carry) printf '1\n' > "$tmp/expected"
                test "$status" = 0 && cmp "$tmp/expected" "$tmp/out" || { cat "$tmp/err"; exit 1; };;
            full) test "$status" = 1 && test ! -s "$tmp/out" && grep -Fq 'counter full' "$tmp/err" || {
                    cat "$tmp/out" "$tmp/err"; exit 1;
                };;
        esac
        echo "$scenario: $engine checked"
    done
done
