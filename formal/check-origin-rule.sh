#!/bin/sh
# LEAN=/absolute/path/to/lean-4.19.0/bin/lean sh formal/check-origin-rule.sh
set -eu
umask 077
unset LEAN_PATH LEAN_SRC_PATH LEAN_SYSROOT
export LEAN

refuse() {
    printf 'Origin rule: %s\n' "$1" >&2
    exit 1
}

case ${LEAN:-} in
    /*) ;;
    *) refuse 'set LEAN to the absolute path of Lean 4.19.0' ;;
esac
[ "$("$LEAN" --short-version)" = 4.19.0 ] || refuse 'expected Lean 4.19.0'
here=$(CDPATH= cd "$(dirname "$0")" && pwd -P)
root=$(CDPATH= cd "$here/.." && pwd -P)
out=$(mktemp -d /tmp/velvalia-origin-rule.XXXXXXXX)
trap 'rm -rf "$out"' 0
trap 'exit 1' HUP INT TERM
cd "$out"
mkdir spec src deps
# The compiler under test: VELVALIA_COMPILER, or the stored seed.
if [ -n "${VELVALIA_COMPILER:-}" ]; then
    cp "$VELVALIA_COMPILER" velvalia
else
    gzip -dc "$root/seed/velvalia.gz" >velvalia
fi
chmod 700 velvalia
cp "$here/AncestryJoin.lean" "$here/AncestryGhost.lean" "$here/OriginRule.lean" src/
# The Slice 1 model exactly as its owner audited it at
# 71c7dc4ddaf604e2fb8a50341bcec0b714580d9e.
sha256sum -c <<'PIN'
24c2eb4459130d15bdd4009d356ccc649b8064fee68f21e27cbc0a798f3ea7f9  src/AncestryJoin.lean
cbd7a141056aff116a2adc90e65cff9f21fbede41f51580a90f3645200146126  src/AncestryGhost.lean
PIN

# Verdict matrix: the compiler's exact verdict on every program must be one
# whole measured column. Before the footprint form entered the checker it is
# the baseline (`today`, also the spec/*.expect files); since then it is the
# `footprint` column the scratch compiler measured.
table=$here/origin-rule/measured.tsv
blocked='1:1: E_BLOCKED remaining semantic analysis: each invalid IR body stops at its diagnostic; no artifact is produced'
count=0 today=0 footprint=0
for program in "$here"/origin-rule/spec/*.vva; do
    name=$(basename "$program" .vva)
    cp "$program" spec/
    status=0
    (cd spec && ../velvalia check "$name.vva" --library-dir "$root/library" --no-store \
        >"$name.out" 2>"$name.err") || status=$?
    [ ! -s "spec/$name.out" ] || refuse "$name wrote to standard output"
    if [ -s "spec/$name.err" ]; then want=1; else want=0; fi
    [ "$status" -eq "$want" ] || refuse "$name: exit $status"
    cell=accepted
    if [ "$want" -eq 1 ]; then
        cell=$(sed -n "1s/^$name\.vva://p" "spec/$name.err")
        [ "$(wc -l <"spec/$name.err")" -eq 2 ] && [ "$(sed -n 2p "spec/$name.err")" = "$name.vva:$blocked" ] ||
            refuse "$name: refusal is not one diagnostic and the blocked line"
    fi
    if cmp -s "spec/$name.err" "$here/origin-rule/spec/$name.expect" &&
        [ "$(awk -F '\t' -v name="$name" '$1 == name { print $2 }' "$table")" = "$cell" ]; then
        today=$((today + 1))
    fi
    [ "$(awk -F '\t' -v name="$name" '$1 == name { print $5 }' "$table")" = "$cell" ] &&
        footprint=$((footprint + 1))
    count=$((count + 1))
done
[ "$count" -eq 18 ] || refuse 'expected 18 programs'
accepted=$(find spec -name '*.err' -size 0 | wc -l)
if [ "$today" -eq 18 ]; then
    column=today
    [ "$accepted" -eq 6 ] || refuse 'expected 6 accepted programs'
elif [ "$footprint" -eq 18 ]; then
    column=footprint
    [ "$accepted" -eq 7 ] || refuse 'expected 7 accepted programs'
else
    refuse "verdicts match neither the today ($today of 18) nor the footprint ($footprint of 18) column"
fi
# The other columns were measured with scratch compilers this runner cannot
# rebuild. It binds what the README says about them to the recorded table.
[ "$(wc -l <"$table")" -eq 19 ] || refuse 'expected 18 measured rows'
[ "$(sed -n 1p "$table")" = "$(printf 'program\ttoday\trule\tmisapplied\tfootprint')" ] ||
    refuse 'measured table header'
changed() {
    awk -F '\t' -v column="$1" 'NR > 1 && NF == 5 && $column != $2 {
        printf "%s%s", sep, $1 ($column == "accepted" ? "+" : ""); sep = " " }' "$table"
}
[ "$(changed 3)" = 'cycle-around gap-direct+ sibling-copy+ sibling-direct+' ] ||
    refuse 'measured rule column'
[ "$(changed 4)" = 'cycle-around gap-direct+ sibling-copy+ sibling-direct+ stored-mut-outlive stored-mut-read' ] ||
    refuse 'measured misapplied column'
[ "$(changed 5)" = 'cycle-around gap-direct+' ] || refuse 'measured footprint column'
[ "$(awk -F '\t' 'NF != 5' "$table" | wc -l)" -eq 0 ] || refuse 'measured table shape'

# The borrows the model quotes, from the IR the checker admitted.
quote() {
    quoted=$1
    shift
    (cd spec && ../velvalia ir "$quoted.vva" --library-dir "$root/library" --no-store \
        -o "$quoted.vvair")
    for line do
        grep -Fxq "$line" "spec/$quoted.vvair" || refuse "$quoted: missing $line"
    done
}
quote gap-copy '@4:40 slice-borrow 8 shared 7' '@4:74 borrow 12 mut 11' \
    '@4:108 read 16 copy 13 deref field 0' '@4:13 assign 16 17' \
    '@4:117 borrow 19 shared 17 deref index 18'
quote sibling-direct-quiet '@5:30 borrow 4 shared 3' \
    '@5:36 borrow 7 shared 6 field 0 deref field 0'

cat >modules <<'MODULES'
AncestryJoin
AncestryGhost
OriginRule
MODULES
printf '%s %s\n' "$out/src/OriginRule.lean" AncestryGhost >manifest
"$LEAN" -j1 -DwarningAsError=true --run "$here/ProofSourcePolicy.lean" "$out/manifest"
awk -f "$here/ancestry-join/scan-escapes.awk" src/AncestryJoin.lean src/AncestryGhost.lean \
    src/OriginRule.lean || refuse 'escape scan'
export LEAN_PATH="$out/deps"
while read -r module; do
    "$LEAN" -j1 --root=src -DwarningAsError=true -o "deps/$module.olean" "src/$module.lean"
done <modules
echo OriginRule >audit.imports
cat >audit.names <<'NAMES'
Vva.OriginRule.today_step
Vva.OriginRule.rule_step_shared
Vva.OriginRule.rule_forgets_path
Vva.OriginRule.rule_step_exclusive
Vva.OriginRule.copy_step
Vva.OriginRule.no_copy_form_for_exclusive
Vva.OriginRule.gap_direct_today
Vva.OriginRule.gap_copy_today
Vva.OriginRule.gap_rule_is_copy_form
Vva.OriginRule.gap_rule_spares_exclusive_borrow
Vva.OriginRule.stored_mut_rule_keeps_link
Vva.OriginRule.exclusive_holder_refuted
Vva.OriginRule.sibling_rows
Vva.OriginRule.dropped_link_not_vacuous
Vva.OriginRule.copy_form_address
Vva.OriginRule.item_survives_holder_write
Vva.OriginRule.shared_holder_cannot_write
Vva.OriginRule.exclusive_holder_writes_item
Vva.OriginRule.unguarded_cycle_never_ends
Vva.OriginRule.guarded_cycle_ends
NAMES
[ "$(wc -l <audit.names)" -eq 20 ] || refuse 'expected 20 named results'
sh "$here/check-axioms.sh" "$out/audit.imports" "$out/audit.names" "$out/audit"
cat audit.log

# The kernel must refute both ways of applying the rule to an exclusive
# holder: that a copy form exists, and that the unlinked item is usable.
wrong() {
    printf 'import OriginRule\nopen Vva.OriginRule in\nexample : %s := by decide\n' "$2" >"$1.lean"
    status=0
    "$LEAN" -j1 -DwarningAsError=true "$1.lean" >"$1.log" 2>&1 || status=$?
    if [ "$status" -ne 1 ] ||
        ! grep -Fq "error: tactic 'decide' proved that the proposition" "$1.log" ||
        ! grep -Fxq 'is false' "$1.log"; then
        cat "$1.log" >&2
        refuse "expected the kernel to refute $1"
    fi
}
wrong CopyExists '(copyLoan mutState (pl 11 [0]) (pl 17 [])).isSome = true'
wrong Usable 'useRefused (item []) mutHolder = false'
wrong Vacuous 'writeRefused (endLink (shared (pl 6 [0]) (pl 3 [])) 9 (siblingItem [linkTo (pl 6 [0])])) (exactB (pl 3 [1])) = false'
for module in AncestryJoin AncestryGhost OriginRule; do cmp "src/$module.lean" "$here/$module.lean"; done
echo "Origin rule passed: 18 verdicts exact ($column column), measured table bound, 20 results audited, exclusive holder refuted"
