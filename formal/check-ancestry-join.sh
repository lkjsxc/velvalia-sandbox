#!/bin/sh
# Ancestry join Slice 1: Lean proofs, complete theorem/axiom audit and
# file-bound fixture packets. Lean elaboration only; no compiler build.
set -eu
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
case "$("$lean" --version)" in
    "Lean (version 4.19.0,"*) ;;
    *) echo "expected Lean 4.19.0" >&2; exit 1 ;;
esac

aj=formal/ancestry-join
fixtures=$aj/fixtures
fail() { echo "$*" >&2; exit 1; }

mkdir -p target
tmp=$(mktemp -d "$PWD/target/ancestry-join.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"

# 1. Source closure. Local imports resolve to exactly one file under formal/
#    or formal/ancestry-join/; only the toolchain's Init and Std may come
#    from elsewhere. The closure is pinned, so a new helper or import cannot
#    escape the scan below unnoticed.
roots="formal/AncestryJoinControls.lean $aj/Bindings.lean formal/QuoteIR.lean"
expected_closure="formal/AncestryGhost.lean
formal/AncestryJoin.lean
formal/AncestryJoinControls.lean
formal/AncestryJoinSound.lean
formal/QuoteIR.lean
$aj/Bindings.lean"
resolve() {
    case $1 in Init|Std) return 0 ;; esac
    module=$1
    # shellcheck disable=SC2046
    set -- $(for dir in formal "$aj"; do [ -f "$dir/$module.lean" ] && echo "$dir/$module.lean"; done)
    [ $# -eq 1 ] || { echo "import $module resolves to $# local files" >&2; return 1; }
    echo "$1"
}
closure=$(
    todo=$roots; visited=''
    while [ -n "$todo" ]; do
        # shellcheck disable=SC2086
        set -- $todo; file=$1; shift; todo=$*
        case " $visited " in *" $file "*) continue ;; esac
        [ -f "$file" ] && [ -r "$file" ] || { echo "unreadable source $file" >&2; exit 1; }
        visited="$visited $file"
        modules=$(awk '/^[[:space:]]*import([[:space:]]|$)/ { for (i = 2; i <= NF; i++) print $i }' "$file")
        for module in $modules; do
            path=$(resolve "$module") || exit 1
            [ -z "$path" ] || todo="$todo $path"
        done
    done
    # shellcheck disable=SC2086
    printf '%s\n' $visited | LC_ALL=C sort
) || fail 'cannot resolve the ancestry join source closure'
[ "$closure" = "$expected_closure" ] || fail "ancestry join source closure changed:
$closure"

# 2. Token-aware proof-escape scan of the whole closure (and, below, of every
#    generated harness file). Exit 1 means an escape token, anything else a
#    scan error; only 0 passes. This complements the transitive axiom audit;
#    it is a lexical guard, not a boundary against a hostile host.
scan() {
    for file in "$@"; do
        [ -f "$file" ] && [ -r "$file" ] && [ -s "$file" ] || {
            echo "escape scan: cannot read $file" >&2; return 2; }
    done
    status=0
    awk -f "$aj/scan-escapes.awk" "$@" || status=$?
    [ "$status" -le 1 ] || status=2
    return "$status"
}
scan_or_fail() {
    status=0
    scan "$@" || status=$?
    case $status in
        0) ;;
        1) fail "proof escape in $*" ;;
        *) fail "escape scan error on $*" ;;
    esac
}
expect_scan() {
    want=$1; label=$2; shift 2
    got=0
    scan "$@" 2>/dev/null || got=$?
    [ "$got" -eq "$want" ] || fail "escape scan control $label: status $got, expected $want"
}
# shellcheck disable=SC2086
scan_or_fail $closure
cp formal/AncestryJoinSound.lean "$tmp/Clean.lean"
expect_scan 0 'unchanged copy' "$tmp/Clean.lean"
for escape in 'sorry' 'axiom bad : False' 'native_decide' '@[implemented_by f]' \
        '@[extern "c"]' 'unsafe def f' 'admit' 'by decide
    +native' 'by decide  +native' 'def «sorry» := 0' 'Lean.ofReduceBool' \
        'run_cmd pure ()' '#eval 0' 'elab "x" : term => default'; do
    cp formal/AncestryJoinSound.lean "$tmp/Escape.lean"
    printf '%s\n' "$escape" >> "$tmp/Escape.lean"
    expect_scan 1 "$escape" "$tmp/Escape.lean"
done
expect_scan 2 'missing file' "$tmp/missing.lean"
expect_scan 2 'directory' "$tmp"
: > "$tmp/Empty.lean"
expect_scan 2 'empty file' "$tmp/Empty.lean"
expect_scan 2 'missing file after a clean one' "$tmp/Clean.lean" "$tmp/missing.lean"

# 3. Strict record-aware axiom audit (audit-axioms.awk): the log must consist
#    of exactly the expected records, each either Lean's no-axioms form or a
#    complete allowlisted [propext, Quot.sound] list. Module builds must
#    print nothing at all.
audit() { awk -v expected="$2" -f "$aj/audit-axioms.awk" "$1"; }
compile() {
    "$lean" -DwarningAsError=true -o "$tmp/$1.olean" "$2" > "$tmp/$1.log" 2>&1 || {
        cat "$tmp/$1.log" >&2; exit 1; }
    audit "$tmp/$1.log" '' || fail "module $1 printed unexpected output"
}
compile AncestryJoin formal/AncestryJoin.lean
compile AncestryGhost formal/AncestryGhost.lean
compile AncestryJoinSound formal/AncestryJoinSound.lean
compile AncestryJoinControls formal/AncestryJoinControls.lean
compile Bindings "$aj/Bindings.lean"

theorems='prefixB_iff
containsOrigin_sound
overlapsB_false_disjoint
covers_permit_cell
along_permission_sound
vacuous_parents_sound
join_parent_left_sound
join_parent_right_sound
join_restrictions_le
join_state_ok
join_certificate_sound
parent_exemption_sound
incoming_restrictions_preserved
flattening_counterexample
retired_footprint_counterexample
active_vacuity_counterexample
retired_vacuity_counterexample
genuine_vacuity_positive
disjoint_support_positive
bind_joins_sound
retired_mode_counterexample
operand_swap_sound
regrouping_sound
flattening_finite
retired_footprint_finite
active_vacuity_finite
vacuity_finite
disjoint_finite
representsB_sound
checkPackets_accepted
shape_controls
weak_representation_counterexample
decodeIR_valid
decodeCapture_nonempty'
expected=$(printf '%s\n' "$theorems" | wc -l | tr -d ' ')
full=$(for theorem in $theorems; do printf 'Vva.AncestryJoin.%s ' "$theorem"; done)
{
    printf '%s\n' 'import AncestryJoinControls' 'import Bindings'
    for theorem in $theorems; do
        printf '#print axioms Vva.AncestryJoin.%s\n' "$theorem"
    done
} > "$tmp/Audit.lean"
scan_or_fail "$tmp/Audit.lean"
"$lean" -DwarningAsError=true "$tmp/Audit.lean" > "$tmp/axioms" 2>&1 || {
    cat "$tmp/axioms" >&2; exit 1; }
audit "$tmp/axioms" "$full" || fail 'axiom audit failed'

# Audit regressions: each must be refused. The first record must be a
# complete one-line prefixB_iff record so the edits below hit one record.
first='Vva.AncestryJoin.prefixB_iff'
head -n 1 "$tmp/axioms" > "$tmp/first"
audit "$tmp/first" "$first" || fail 'first audit record is not a complete prefixB_iff record'
refuse_audit() {
    if audit "$1" "${3-$full}" 2>/dev/null; then fail "axiom audit accepted $2"; fi
}
others() { sed '1d' "$tmp/axioms"; }
: > "$tmp/empty"
refuse_audit "$tmp/empty" 'an empty log'
others > "$tmp/partial"
refuse_audit "$tmp/partial" 'a partial log'
{ cat "$tmp/axioms"; head -n 1 "$tmp/axioms"; } > "$tmp/duplicate"
refuse_audit "$tmp/duplicate" 'a duplicated record'
{ others; printf "'%s' depends on axioms: [propext, Classical.choice]\n" "$first"; } > "$tmp/choice"
refuse_audit "$tmp/choice" 'Classical.choice'
{ others; printf "'%s' depends on axioms: [propext,\n sorryAx]\n" "$first"; } > "$tmp/wrapped"
refuse_audit "$tmp/wrapped" 'a wrapped forbidden axiom'
{ others; printf "'%s' depends on axioms: [propext\n" "$first"; } > "$tmp/unterminated"
refuse_audit "$tmp/unterminated" 'an unterminated list'
{ others; printf "'%s' depends on axioms: [propext,, Quot.sound]\n" "$first"; } > "$tmp/malformed"
refuse_audit "$tmp/malformed" 'a malformed list'
{ others; printf "'%s' depends on axioms: [Vva.unlisted]\n" "$first"; } > "$tmp/unlisted"
refuse_audit "$tmp/unlisted" 'an unlisted axiom'
{ cat "$tmp/axioms"; printf "'Vva.AncestryJoin.extra' does not depend on any axioms\n"; } > "$tmp/extra"
refuse_audit "$tmp/extra" 'an unexpected record'
{ others; printf "'%s' depends on everything\n" "$first"; } > "$tmp/body"
refuse_audit "$tmp/body" 'a malformed record body under a surviving header'
{ others; printf "'%s'\n" "$first"; } > "$tmp/header"
refuse_audit "$tmp/header" 'a header without a record body'
{ others; printf "'%s' depends on axioms:\n" "$first"; } > "$tmp/nolist"
refuse_audit "$tmp/nolist" 'a dependency phrase without a list'
{ others; printf "'%s' [propext]\n" "$first"; } > "$tmp/nophrase"
refuse_audit "$tmp/nophrase" 'a list without the dependency phrase'
{ others; printf "'%s' depends on axioms: []\n" "$first"; } > "$tmp/emptylist"
refuse_audit "$tmp/emptylist" 'an empty dependency list'
{ others; printf "'%s' does not depend on any axioms yet\n" "$first"; } > "$tmp/notail"
refuse_audit "$tmp/notail" 'trailing text after the no-axioms form'
{ others; printf "'%s' depends on axioms: [propext] extra\n" "$first"; } > "$tmp/tail"
refuse_audit "$tmp/tail" 'trailing text after a list'
{ cat "$tmp/axioms"; printf '  Quot.sound]\n'; } > "$tmp/continuation"
refuse_audit "$tmp/continuation" 'an unexpected continuation line'
{ printf 'warning: unexpected\n'; cat "$tmp/axioms"; } > "$tmp/leading"
refuse_audit "$tmp/leading" 'text before the records'
{ head -n 1 "$tmp/axioms"; echo; others; } > "$tmp/blank"
refuse_audit "$tmp/blank" 'a blank line between records'
printf 'Vva.AncestryJoin.prefixB_iff does not depend on any axioms\n' > "$tmp/unquoted"
refuse_audit "$tmp/unquoted" 'an unquoted header' "$first"
refuse_audit "$tmp/axioms" 'a log for an empty module' ''

# 4. File bindings. Each capture names its IR by stem and its expected outcome
#    by suffix; Lean's kernel must reduce the binder to exactly that outcome,
#    and accepted captures instantiate `bind_joins_sound`.
#
#    Module names are collision-free: a directory tag (F fixtures, G generated)
#    plus the hex encoding of the complete file name. A registry refuses any
#    module name claimed by two different paths, and quoted IR is cached by
#    its full path only.
hexname() { printf '%s' "$1" | od -An -v -tx1 | tr -d ' \n'; }
modname() {
    case ${1%/*} in
        "$fixtures") tag=F ;;
        "$tmp/generated") tag=G ;;
        *) fail "file outside the fixture directories: $1" ;;
    esac
    base=${1##*/}
    [ ${#base} -le 100 ] || fail "fixture file name too long: $base"
    printf 'AJ%s_%s' "$tag" "$(hexname "$base")"
}
mkdir -p "$tmp/registry"
register() {
    if [ -f "$tmp/registry/$1" ]; then
        [ "$(cat "$tmp/registry/$1")" = "$2" ] || fail "module name $1 is ambiguous: $2"
    else
        printf '%s' "$2" > "$tmp/registry/$1"
    fi
}
quote() {
    register "$2" "$1"
    [ -f "$tmp/$2.olean" ] && return 0
    "$lean" --run formal/QuoteIR.lean "$1" "$tmp/$2.lean" Bindings "$2"
    compile "$2" "$tmp/$2.lean"
}
# Strict capture names: STEM[.LABEL].KIND.capture with one known KIND.
outcome_of() {
    printf '%s\n' "$1" | awk -F. '
        NF < 3 || NF > 4 || $NF != "capture" || $1 !~ /^[a-z0-9_]+$/ { bad = 1 }
        NF == 4 && $2 !~ /^[a-z0-9-]+$/ { bad = 1 }
        {
            kind = $(NF - 1)
            if (kind == "accept") out = ".accepted"
            else if (kind == "census") out = ".censusMismatch"
            else if (kind == "malformed") out = ".malformedPacket"
            else if (kind == "ir-refused") out = ".irRefused"
            else if (kind ~ /^(rejected|context|not-consumed)-(0|[1-9][0-9]*)$/) {
                n = kind; sub(/^.*-/, "", n)
                ctor = kind; sub(/-[0-9]+$/, "", ctor)
                if (ctor == "context") ctor = "contextMismatch"
                else if (ctor == "not-consumed") ctor = "notConsumed"
                out = "(." ctor " " n ")"
            }
        }
        END { if (bad || out == "") exit 1; print out }' || fail "unclassified capture $1"
}

# Generated controls, each derived from the flattening fixture and differing
# from it in one stated respect.
base_ir=$fixtures/join_support_flatten.vvair
accept=$fixtures/join_support_flatten.accept.capture
gen=$tmp/generated
mkdir -p "$gen"
cp "$base_ir" "$gen/join_support_flatten.vvair"
{ cat "$accept"; echo 'X'; } > "$gen/join_support_flatten.trailing.malformed.capture"
sed 's/^ANCESTRY_JOIN_1 /ANCESTRY_JOIN_2 /' "$accept" > "$gen/join_support_flatten.version.malformed.capture"
sed 's/ J 0 7 6 3 / J 0 07 6 3 /' "$accept" > "$gen/join_support_flatten.leading-zero.malformed.capture"
sed 's/ END$//' "$accept" > "$gen/join_support_flatten.truncated.malformed.capture"
grep '^#' "$accept" > "$gen/join_support_flatten.empty.malformed.capture"
sed 's/^ANCESTRY_JOIN_1 G 2 D P 2 0 1 /ANCESTRY_JOIN_1 G 2 D P 2 0 2 /' "$accept" > "$gen/join_support_flatten.bad-bool.malformed.capture"
for f in "$gen"/*.malformed.capture; do
    cmp -s "$f" "$accept" && fail "generated mutant equals the original: $f"
done

# Line edits require exactly one matching line, so a stale pattern fails.
# Anchor and text travel through files: awk applies escape processing to
# -v and (in mawk) ENVIRON values, which would rewrite `\u0041`.
splice() {
    printf '%s\n' "$4" > "$tmp/anchor"
    printf '%s\n' "$5" > "$tmp/text"
    awk -v mode="$1" -v anchor_file="$tmp/anchor" -v text_file="$tmp/text" '
        BEGIN {
            getline anchor < anchor_file
            while ((getline line < text_file) > 0) text = text (n++ ? "\n" : "") line
        }
        $0 == anchor { hit++; if (mode == "after") print; print text; next }
        { print }
        END { exit hit == 1 ? 0 : 1 }' "$2" > "$3" || fail "line edit missed in $3: $4"
    while IFS= read -r line; do
        grep -Fxq -e "$line" "$3" || fail "line edit altered its text in $3: $line"
    done < "$tmp/text"
}
replace_line() { splice replace "$@"; }
insert_after() { splice after "$@"; }
# An IR mutant that must refuse the whole file: STEM CHANGE-COMMAND ARGS...
refused_ir() {
    stem=$1; shift
    "$@"
    cmp -s "$gen/$stem.vvair" "$base_ir" && fail "IR mutant $stem unchanged"
    cp "$accept" "$gen/$stem.refused.ir-refused.capture"
}
edit() { replace_line "$base_ir" "$gen/$1.vvair" "$2" "$3"; }
add() { insert_after "$base_ir" "$gen/$1.vvair" "$2" "$3"; }
helper='fn "helper" 0 5
local "r" 5 let
@20:1 int 0 7
@21:1 return 0
endfn'
# Excluded control and calls, including in a function without joins.
refused_ir join_loop edit join_loop '@2:1 if 0' '@2:1 loop'
refused_ir join_call edit join_call '@1:1 int 1 3' '@1:1 call 1 0'
refused_ir join_invoke edit join_invoke '@1:1 int 1 3' '@1:1 invoke 1 0'
refused_ir join_dyn_call edit join_dyn_call '@1:1 int 1 3' '@1:1 dyn-call 1 0 0'
refused_ir join_intrinsic edit join_intrinsic '@1:1 int 1 3' '@1:1 intrinsic 1 "vec_new"'
refused_ir join_unknown_op edit join_unknown_op '@1:1 int 1 3' '@1:1 frobnicate 1 3'
refused_ir join_helper_call add join_helper_call 'endfn' "$(printf '%s\n' "$helper" | sed 's/^@20:1 int 0 7$/@20:1 call 0 0/')"
refused_ir join_helper_local add join_helper_local 'endfn' "$(printf '%s\n' "$helper" | sed 's/^local "r" 5 let$/local "r" 99 let/')"
# Types: an excluded type (even unused), a reference to it, an out-of-range target.
refused_ir join_excluded_type add join_excluded_type 'type "&mut u8" ref mut 5' 'type "Vec<u8>" vec 5'
refused_ir join_ref_excluded edit join_ref_excluded 'type "&mut u8" ref mut 5' 'type "&mut u8" ref mut 8
type "str" str'
refused_ir join_ref_range edit join_ref_range 'type "&mut u8" ref mut 5' 'type "&mut u8" ref mut 9'
# Malformed rows and operands.
refused_ir join_malformed_local edit join_malformed_local 'local "owner" 5 mut' 'local "owner" 5'
refused_ir join_extra_operand edit join_extra_operand '@2:1 if 0' '@2:1 if 0 0'
refused_ir join_missing_place edit join_missing_place '@3:1 borrow 2 mut 1' '@3:1 borrow 2 mut'
refused_ir join_bad_location edit join_bad_location '@1:1 int 1 3' '@1:x int 1 3'
refused_ir join_leading_zero edit join_leading_zero '@1:1 int 1 3' '@1:1 int 1 03'
refused_ir join_open_quote edit join_open_quote 'type "u8" int 8 unsigned' 'type "u8 int 8 unsigned'
refused_ir join_int_width edit join_int_width 'type "u8" int 8 unsigned' 'type "u8" int 7 unsigned'
refused_ir join_local_range edit join_local_range '@1:1 int 1 3' '@1:1 int 9 3'
refused_ir join_bad_field edit join_bad_field '@9:1 read 4 copy 3 deref' '@9:1 read 4 copy 3 deref field 0'
refused_ir join_index edit join_index '@9:1 read 4 copy 3 deref' '@9:1 read 4 copy 3 index 0'
refused_ir join_deref_scalar edit join_deref_scalar '@9:1 read 4 copy 3 deref' '@9:1 read 4 copy 4 deref'
# Source metadata: order, canonical quoting, arity and file references.
refused_ir join_source_late add join_source_late 'type "()" unit' 'source "late.vva"'
refused_ir join_source_slash add join_source_slash 'velvalia-ir 1' 'source "a\/b.vva"'
refused_ir join_source_upper add join_source_upper 'velvalia-ir 1' "$(printf 'source "a\134u001Bb.vva"')"
refused_ir join_source_printable add join_source_printable 'velvalia-ir 1' "$(printf 'source "\134u0041.vva"')"
refused_ir join_source_tab add join_source_tab 'velvalia-ir 1' "$(printf 'source "a\tb.vva"')"
refused_ir join_source_extra add join_source_extra 'velvalia-ir 1' 'source "a.vva" extra'
refused_ir join_source_glued add join_source_glued 'velvalia-ir 1' 'source "a.vva"x'
refused_ir join_file_range edit join_file_range '@1:1 int 1 3' '@0/1:1 int 1 3'
# Positive twins: a joinless helper function (whole-file scope) and an f32
# local whose origin must appear in the context.
add join_helper 'endfn' "$helper"
cp "$accept" "$gen/join_helper.accept.capture"
insert_after "$base_ir" "$gen/f32.tmp" 'type "&mut u8" ref mut 5' 'type "f32" f32'
insert_after "$gen/f32.tmp" "$gen/join_f32.vvair" 'local "result" 5 let' 'local "ratio" 8 let'
rm "$gen/f32.tmp"
replace_line "$accept" "$gen/join_f32.accept.capture" \
    "$(grep '^ANCESTRY_JOIN_1 ' "$accept")" \
    "$(grep '^ANCESTRY_JOIN_1 ' "$accept" | sed 's/ 3 P 0 0 P 1 0 P 4 0 J / 4 P 0 0 P 1 0 P 4 0 P 5 0 J /')"
cmp -s "$gen/join_f32.accept.capture" "$accept" && fail 'f32 capture unchanged'
cp "$accept" "$gen/join_f32.stale.context-0.capture"

checks=0
refused=0
for capture in "$fixtures"/*.capture "$gen"/*.capture; do
    name=${capture##*/}
    stem=${name%%.*}
    ir=${capture%/*}/$stem.vvair
    [ -f "$ir" ] || fail "missing IR for $name"
    outcome=$(outcome_of "$name")
    irmod=$(modname "$ir"); capmod=$(modname "$capture")
    quote "$ir" "$irmod"
    quote "$capture" "$capmod"
    {
        printf 'import %s\nimport %s\nset_option maxRecDepth 16384\n' "$irmod" "$capmod"
        printf 'open Vva.AncestryJoin\n'
        printf 'theorem bound : bindCapture %s.rows %s.rows = %s := by decide +kernel\n' \
            "$irmod" "$capmod" "$outcome"
        if [ "$outcome" = '.accepted' ]; then
            printf 'example := bind_joins_sound bound\n'
        fi
        printf '#print axioms bound\n'
    } > "$tmp/Check_$capmod.lean"
    scan_or_fail "$tmp/Check_$capmod.lean"
    "$lean" -DwarningAsError=true "$tmp/Check_$capmod.lean" > "$tmp/Check_$capmod.log" 2>&1 || {
        cat "$tmp/Check_$capmod.log" >&2; fail "fixture $name did not reach $outcome"; }
    audit "$tmp/Check_$capmod.log" bound || fail "fixture $name: axiom audit failed"
    checks=$((checks + 1))
    [ "$outcome" != '.irRefused' ] || refused=$((refused + 1))
done

# Harness controls: a wrong expected outcome must fail to elaborate, and a
# bound log without its print record must fail the singleton audit.
irmod=$(modname "$base_ir")
capmod=$(modname "$fixtures/join_support_flatten.flat-union.rejected-0.capture")
printf 'import %s\nimport %s\nset_option maxRecDepth 16384\nopen Vva.AncestryJoin\ntheorem bound : bindCapture %s.rows %s.rows = .accepted := by decide +kernel\n' \
    "$irmod" "$capmod" "$irmod" "$capmod" > "$tmp/Wrong.lean"
if "$lean" -DwarningAsError=true "$tmp/Wrong.lean" > "$tmp/Wrong.log" 2>&1; then
    fail 'a rejected capture elaborated as accepted'
fi
capmod=$(modname "$accept")
grep -v '^#print axioms bound$' "$tmp/Check_$capmod.lean" > "$tmp/NoPrint.lean"
cmp -s "$tmp/NoPrint.lean" "$tmp/Check_$capmod.lean" && fail 'print record control unchanged'
"$lean" -DwarningAsError=true "$tmp/NoPrint.lean" > "$tmp/NoPrint.log" 2>&1 || {
    cat "$tmp/NoPrint.log" >&2; fail 'print record control did not elaborate'; }
refuse_audit "$tmp/NoPrint.log" 'a bound log without its print record' bound
{ cat "$tmp/Check_$capmod.log"; cat "$tmp/Check_$capmod.log"; } > "$tmp/twice"
refuse_audit "$tmp/twice" 'a bound log with two print records' bound
sed "s/^'bound'/'other'/" "$tmp/Check_$capmod.log" > "$tmp/other"
refuse_audit "$tmp/other" 'a bound log for another name' bound

echo "ok ancestry join: $expected audited results, $checks bound captures ($refused IR refusals), escape, closure and audit controls"
