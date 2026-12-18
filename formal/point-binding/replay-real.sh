#!/usr/bin/env bash
# Replay-only measurement on three existing library bodies. No native omission.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
out=$(realpath "${1:-target/point-binding}")
stack=$root/target/stack
compiler=$stack/target/velvalia
lean=${LEAN:-lean}
export LEAN_PATH="$out/lean"
test -f "$out/verified"
"$lean" -DwarningAsError=true -o "$LEAN_PATH/FreshPoint.olean" formal/FreshPoint.lean
mkdir -p "$out/real"
cd "$out/real"
cat > ascii.vva <<'SRC'
pub fn probe() -> bool { "Hello".is_ascii() }
SRC
cat > equal.vva <<'SRC'
pub fn probe() -> bool { std::hmac::constant_time_eq(&[1u8,2u8,3u8], &[1u8,2u8,3u8]) }
SRC
cat > casefold.vva <<'SRC'
pub fn probe() -> bool { "HeLlo".eq_ignore_ascii_case("hello") }
SRC
# Only a private copy of the library is edited, with a transparent local
# alias inserted immediately before the selected read. This moves its PC
# and operand IDs rather than merely changing source locations.
mkdir -p before-lib edited-lib
cp -a "$stack/library/." before-lib/
cp -a "$stack/library/." edited-lib/
node --input-type=module <<'JS'
import fs from 'node:fs';
function edit(path, before, after) {
    let text=fs.readFileSync(path,'utf8');
    if(text.split(before).length!==2) throw Error("unexpected source drift: "+before);
    fs.writeFileSync(path,text.replace(before,after));
}
edit('edited-lib/str.vva','        if bytes[i] >= 128u8 {','        let current = i;\n        if bytes[current] >= 128u8 {');
edit('edited-lib/str.vva','        if lower(a[i]) != lower(b[i]) {','        let current = i;\n        if lower(a[current]) != lower(b[i]) {');
edit('edited-lib/hmac.vva','        difference |= left[index] ^ right[index];','        let current = index;\n        difference |= left[current] ^ right[index];');
JS
printf 'case\tphase\tseconds\tmax_rss_kib\n' > "$out/real-cost.tsv"
printf 'case\told_site\tnew_site\told_bytes\tnew_bytes\n' > "$out/real-sites.tsv"
measure() {
    local case=$1 phase=$2; shift 2
    /usr/bin/time -a -o "$out/real-cost.tsv" -f "$case\t$phase\t%e\t%M" "$@"
}
first_site() {
    awk -v name="\"$2\"" '$1=="fn" {fid++; pc=0; active=($2==name)}
      /^@/ {if(active && $2=="read" && $4=="copy" && $6=="deref" && $7=="index" && NF==8) {
          print fid-1,pc,$5,$8; exit
      } pc++}' "$1"
}
for case in ascii equal casefold; do
    case "$case" in
      ascii) fn='$std::str::__velvalia_is_ascii';;
      equal) fn='$std::hmac::constant_time_eq';;
      casefold) fn='$std::str::__velvalia_eq_ignore_ascii_case';;
    esac
    for variant in base edited; do
        label="$case-$variant"
        name="${case^}${variant^}"
        opts=(--library-dir before-lib); if [[ $variant == edited ]]; then opts=(--library-dir edited-lib); fi
        start=$(date +%s%N)
        measure "$label" ir "$compiler" ir "$case.vva" --no-store "${opts[@]}" -o "$label.original.vvair"
        measure "$label" selection "$compiler" build "$label.original.vvair" --entry probe --no-store --profile --profile-ir "$label.selected.vvair" -o "$label.profile"
        measure "$label" check "$compiler" check "$label.selected.vvair" --no-store
        first_site "$label.selected.vvair" "$fn" > "$label.site"
        read -r f pc d i < "$label.site"
        data="$LEAN_PATH/${name}IR.lean"
        proof="$LEAN_PATH/${name}Proof.lean"
        measure "$label" quote "$lean" --run "$root/formal/QuoteIR.lean" "$label.selected.vvair" "$data" Init
        sed -i "/^def rows/i namespace $name" "$data"
        printf 'end %s\n' "$name" >> "$data"
        (cd "$root"; measure "$label" input "$lean" -DwarningAsError=true -o "$LEAN_PATH/${name}IR.olean" "$data")
        cat > "$proof" <<PROOF
import ${name}IR
import FreshPoint
set_option maxRecDepth 32768
set_option maxHeartbeats 4000000
open Vva.PointBinding
namespace ${name}Proof
def site : Site := ⟨$f, $pc, $d, $i⟩
def cert : Certificate := ⟨$name.rows, site⟩
theorem verified : Vva.FreshPoint.bind cert $name.rows site = true := by decide
def fact := Vva.FreshPoint.bound cert $name.rows site verified
-- The narrower native-omission rule does not authorize these bodies.
example : bind cert $name.rows site = false := by decide
#print axioms verified
#print axioms fact
end ${name}Proof
PROOF
        (cd "$root"; measure "$label" local-replay "$lean" -DwarningAsError=true -o "$LEAN_PATH/${name}Proof.olean" "$proof") | tee "$label.proof.log"
        awk '/depends on axioms:/ { names=substr($0,index($0,"axioms:")+7); gsub(/propext|Quot[.]sound|,| |\[|\]/,"",names); if(length(names)) exit 1 }' "$label.proof.log"
        end=$(date +%s%N)
        awk -v label="$label" -v ns="$((end-start))" 'BEGIN {printf "%s\tend-to-end\t%.3f\t-\n", label,ns/1e9}' >> "$out/real-cost.tsv"
        for engine in native interpreter; do
            "$compiler" run "$label.selected.vvair" --entry probe --no-opt --no-store --engine "$engine" > "$label.$engine.out" 2> "$label.$engine.err"
            test ! -s "$label.$engine.err"
        done
        cmp "$label.native.out" "$label.interpreter.out"
    done
    read -r f pc d i < "$case-base.site"
    read -r ef epc ed ei < "$case-edited.site"
    test "$pc" != "$epc"
    test "$i" != "$ei"
    ! cmp -s "$case-base.selected.vvair" "$case-edited.selected.vvair"
    cmp "$case-base.native.out" "$case-edited.native.out"
    cmp <(printf 'true\n') "$case-base.native.out"
    cat > "$LEAN_PATH/${case^}Stale.lean" <<PROOF
import ${case^}BaseProof
import ${case^}EditedProof
set_option maxRecDepth 32768
set_option maxHeartbeats 4000000
open Vva.PointBinding
example : Vva.FreshPoint.bind ${case^}BaseProof.cert ${case^}Edited.rows ${case^}EditedProof.site = false := by decide
example : Vva.FreshPoint.bind ${case^}BaseProof.cert ${case^}Edited.rows ${case^}BaseProof.site = false := by decide
example : Vva.FreshPoint.bind ⟨${case^}Edited.rows, ${case^}BaseProof.site⟩ ${case^}Edited.rows ${case^}BaseProof.site = false := by decide
PROOF
    (cd "$root"; measure "$case-edited" stale-replay "$lean" -DwarningAsError=true "$LEAN_PATH/${case^}Stale.lean")
    printf '%s\t%s\t%s\t%s\t%s\n' "$case" "$f $pc $d $i" "$ef $epc $ed $ei" "$(wc -c < "$case-base.selected.vvair")" "$(wc -c < "$case-edited.selected.vvair")" >> "$out/real-sites.tsv"
done
cat "$out/real-sites.tsv"
cat "$out/real-cost.tsv"
