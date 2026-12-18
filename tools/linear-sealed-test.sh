#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
fixtures="$PWD/tests/fixtures/linear-sealed"
mkdir -p target
work=$(mktemp -d "$PWD/target/linear-sealed.XXXXXX")
trap 'status=$?; if ((status)); then echo "linear sealed evidence: $work" >&2; else rm -rf -- "$work"; fi' EXIT

refuse() {
    local label=$1 code=$2 reason=$3
    shift 3
    if "$@" >"$work/$label.out" 2>"$work/$label.err"; then
        echo "accepted $label" >&2
        return 1
    fi
    if ! grep -Eq ":[0-9]+:[0-9]+: $code " "$work/$label.err" || ! grep -Fq "$reason" "$work/$label.err"; then
        echo "unexpected diagnostic for $label" >&2
        cat "$work/$label.err" >&2
        return 1
    fi
    grep -E ':[0-9]+:[0-9]+: E_' "$work/$label.err"
}
both() {
    local source=$1
    for engine in native interpreter; do
        "$compiler" run "$source" --no-store --engine "$engine" > "$work/$engine.out"
        cmp "$work/42" "$work/$engine.out"
    done
}
printf '42\n' > "$work/42"

cat > "$work/old-sealed.vva" <<'VVA'
#[sealed]
pub struct Owner { value: i64 }
fn main() {}
VVA
refuse old-sealed E_SEAL "use the sealed declaration modifier" \
    "$compiler" check "$work/old-sealed.vva" --no-store
cat > "$work/old-must-consume.vva" <<'VVA'
#[must_consume]
struct Ticket { data: Box<i64> }
fn main() {}
VVA
refuse old-must-consume E_OBLIGATION "use the linear declaration modifier" \
    "$compiler" check "$work/old-must-consume.vva" --no-store

both "$fixtures/vector_facts.vva"
delivery=tests/fixtures/cancel-delivery/runtime_delivery.vva
both "$delivery"
echo 'ok linear vector cleanup and 12 runtime delivery cuts on both engines'
sed '/receipts.push(recipient::rollback/i\
                if pending.len() + 1usize == next { drop(ticket); continue; }' "$delivery" > "$work/missing-rollback.vva"
refuse missing-rollback E_OBLIGATION 'cannot drop recipient::InFlight: live must-consume obligation' \
    "$compiler" check "$work/missing-rollback.vva" --no-store

for fault in stale_pop other_pop join_pop; do
    "$compiler" ir "$fixtures/$fault.vva" --no-store -o "$work/$fault-plain.vvair"
    sed 's/^type "Ticket" struct move/type "Ticket" struct consume/' \
        "$work/$fault-plain.vvair" > "$work/$fault.vvair"
    refuse "$fault-raw" E_OBLIGATION 'cannot drop Vec<' \
        "$compiler" check "$work/$fault.vvair" --no-store
done

"$compiler" ir "$fixtures/vector_facts.vva" --no-store -o "$work/vector.vvair"
"$compiler" check "$work/vector.vvair" --no-store
sed -E '/^fn "settle\$/, /^endfn$/ s/(read [0-9]+) move ([0-9]+ field 0)$/\1 copy \2/' \
    "$work/vector.vvair" > "$work/scalar-copy.vvair"
refuse scalar-copy E_OBLIGATION 'cannot drop self: live must-consume obligation' \
    "$compiler" check "$work/scalar-copy.vvair" --no-store

sed 's/struct consume/struct move/' "$fixtures/captured_queue.vvair" > "$work/ordinary-capture.vvair"
"$compiler" check "$work/ordinary-capture.vvair" --no-store
refuse captured-queue E_OBLIGATION 'a callable cannot capture access to a must-consume owner' \
    "$compiler" check "$fixtures/captured_queue.vvair" --no-store

sed 's/struct consume/struct move/' "$fixtures/erased_queue.vvair" > "$work/ordinary-dyn.vvair"
"$compiler" check "$work/ordinary-dyn.vvair" --no-store
refuse erased-queue E_OBLIGATION 'must-consume type cannot be erased' \
    "$compiler" check "$fixtures/erased_queue.vvair" --no-store

payload="$fixtures/payload-push.vvair"
"$compiler" check "$payload" --no-store
both "$payload"
payload_reason='a protected linear owner loan may not replace, move, drop or escape its payload'
payload_refuse() {
    local label=$1 site=$2
    sed 's/^type "Batch" struct consume /type "Batch" struct sealed move /' \
        "$work/$label.vvair" > "$work/$label-ordinary.vvair"
    "$compiler" check "$work/$label-ordinary.vvair" --no-store
    for engine in native interpreter; do
        refuse "$label-$engine" E_OBLIGATION "$payload_reason" \
            "$compiler" run "$work/$label.vvair" --no-store --engine "$engine"
        grep -Fq ":$site: E_OBLIGATION " "$work/$label-$engine.err"
    done
}
sed -e 's/^@21:9 .*/@21:9 intrinsic 7 "replace" 2 8/' \
    -e 's/^@23:5 .*/@23:5 drop 7\n@23:6 unit 3/' "$payload" > "$work/replace-payload.vvair"
payload_refuse replace-payload 21:9
sed -e 's/^@21:9 .*/@21:9 intrinsic 3 "vec_push" 5 1/' \
    -e 's/^@22:5 .*/@22:5 intrinsic 7 "replace" 2 8/' \
    -e 's/^@23:5 .*/@23:5 drop 7/' "$payload" > "$work/wrong-push-receiver.vvair"
payload_refuse wrong-push-receiver 22:5
both "$fixtures/payload-clean-release.vvair"
sed 's/^@21:9 .*/@21:9 call 3 1 2 1/' "$payload" > "$work/forward-payload.vvair"
both "$work/forward-payload.vvair"
sed '/^@21:9 /c\
@21:8 if 6\n@21:9 intrinsic 3 "vec_push" 2 1\n@21:10 else\n@21:11 drop 2\n@21:12 unit 3\n@21:13 end' "$payload" > "$work/branch-between-payload-and-push.vvair"
both "$work/branch-between-payload-and-push.vvair"
sed -e '/^@20:9 /i @20:5 trap "dormant row"' \
    -e 's/^@21:9 .*/@21:9 call 3 1 2 1/' "$payload" > "$work/dormant-payload-loan.vvair"
"$compiler" check "$work/dormant-payload-loan.vvair" --no-store
for engine in native interpreter; do
    if "$compiler" run "$work/dormant-payload-loan.vvair" --no-store --engine "$engine" \
        > "$work/dormant-$engine.out" 2> "$work/dormant-$engine.err"; then
        echo "expected a trap on the dormant control ($engine)" >&2
        exit 1
    fi
    grep -Fq 'payload-push.vvair:20: R0016 dormant row' "$work/dormant-$engine.err"
done

loans=tests/conformance/linear_loans
both "$loans/copy_payload.vva"
sed -e 's/^linear struct/sealed struct/' -e '/^fn main()/,$d' "$loans/exchange_payload.vva" > "$work/ordinary-exchange.vva"
cat >> "$work/ordinary-exchange.vva" <<'VVA'
impl Batch {
    fn demo() -> i64 {
        let mut batch = Batch { entries: vec![19i64] };
        let mut other = vec![23i64];
        batch.exchange(&mut other);
        let Batch { entries } = batch;
        entries[0usize] * 100i64 + other[0usize]
    }
}
pub fn probe() -> i64 { Batch::demo() }
VVA
printf '2319\n' > "$work/2319"
for engine in native interpreter; do
    "$compiler" run "$work/ordinary-exchange.vva" --engine "$engine" --no-store > "$work/$engine.out"
    cmp "$work/2319" "$work/$engine.out"
done
"$compiler" ir "$work/ordinary-exchange.vva" --no-store -o "$work/ordinary-exchange.vvair"
sed 's/^type "Batch" struct sealed move /type "Batch" struct consume /' \
    "$work/ordinary-exchange.vvair" > "$work/exchange-payload-raw.vvair"
refuse exchange-payload-raw E_OBLIGATION "$payload_reason" \
    "$compiler" check "$work/exchange-payload-raw.vvair" --no-store
grep -Fq ':5:19: E_OBLIGATION ' "$work/exchange-payload-raw.err"

for case in move_payload:4:48 drop_payload:4:34 exchange_payload:5:19 leak_payload:4:5; do
    name=${case%%:*}
    site=${case#*:}
    refuse "$name" E_OBLIGATION "$payload_reason" "$compiler" check "$loans/$name.vva" --no-store
    grep -Fq ":$site: E_OBLIGATION " "$work/$name.err"
done
refuse return-owner-loan E_OBLIGATION 'a linear owner loan cannot be returned' \
    "$compiler" check "$loans/return_owner_loan.vva" --no-store
refuse discharge-while-borrowed E_BORROW 'batch conflicts with exclusive borrow held by loan' \
    "$compiler" check "$loans/discharge_while_borrowed.vva" --no-store
grep -Fq ':11:5: E_BORROW ' "$work/discharge-while-borrowed.err"

umask 077
head -c 32 /dev/urandom > "$work/key"
mkdir "$work/src" "$work/store" "$work/cold-store"
cp "$fixtures/"{owner,app,whole,units}.vva "$work/src"
common=(units.vva --source-dir "$work/src" --library-dir library --store-key "$work/key" --stats)
link() {
    local phase=$1 store=$2
    if ! "$compiler" build-units "${common[@]}" --store "$store" --grant out -o "$work/image" > "$work/$phase.log" 2>&1; then
        cat "$work/$phase.log" >&2
        return 1
    fi
    "$work/image" > "$work/native.out"
    cmp "$work/42" "$work/native.out"
    grep '^VELVALIA_UNITS ' "$work/$phase.log"
}
link first "$work/store"
link warm "$work/store"
grep -Fxq 'VELVALIA_UNITS checked=0 reused=2 emitted=0 total=2' "$work/warm.log"
cp "$work/image" "$work/warm-image"
link cold "$work/cold-store"
cmp "$work/image" "$work/warm-image"
"$compiler" run whole.vva --source-dir "$work/src" --library-dir library --engine interpreter --grant out > "$work/interpret.out"
cmp "$work/42" "$work/interpret.out"

sed -i '/fn identity/a\
    fn discard(self) -> T { self.left }' "$work/src/owner.vva"
refuse owner-discard E_OBLIGATION 'live must-consume obligation' \
    "$compiler" build-units "${common[@]}" --store "$work/store" --grant out -o "$work/image"
cmp "$work/image" "$work/warm-image"

cp "$fixtures/cross-unit-owner.vva" "$work/src/owner.vva"
cp "$fixtures/cross-unit-forge.vva" "$work/src/app.vva"
refuse cross-unit-forge E_SEAL 'sealed' \
    "$compiler" build-units "${common[@]}" --store "$work/store" -o "$work/image"
cmp "$work/image" "$work/warm-image"

effects="$fixtures/mutations"
for action in replace take assign steal swap return-alias; do
    case "$action" in
        replace) statement='let _ = std::mem::replace(&mut self.entries, vec![31i64]);'; result=42 ;;
        take) statement='let _ = std::mem::take(&mut self.entries);'; result=41 ;;
        assign) statement='let payload = &mut self.entries; *payload = Vec::new();'; result=41 ;;
        steal) statement='let _ = steal(&mut self.entries);'; result=41 ;;
        swap) statement='swap(&mut self.entries, other);'; result=42 ;;
        return-alias) statement='let (loan, _) = alias_pair(&mut self.entries); drop(loan);'; result=42 ;;
    esac
    sed "s|ACTION|${statement//&/\\&}|" "$effects/actions.vva.in" > "$work/$action.vva"
    sed 's/^linear struct/sealed struct/' "$work/$action.vva" > "$work/$action-ordinary.vva"
    "$compiler" ir "$work/$action-ordinary.vva" --no-store -o "$work/$action-ordinary.vvair"
    sed 's/^type "Batch" struct sealed move /type "Batch" struct consume /' \
        "$work/$action-ordinary.vvair" > "$work/$action.vvair"

    for engine in native interpreter; do
        [[ $("$compiler" run "$work/$action-ordinary.vvair" --no-store --engine "$engine") == "$result" ]]
        for form in vva vvair; do
            label="$action-$engine-$form"
            refuse "$label" E_OBLIGATION "$payload_reason" \
                "$compiler" run "$work/$action.$form" --no-store --engine "$engine"
            grep -Eq ':17:[0-9]+: E_OBLIGATION ' "$work/$label.err"
        done
    done
done

mkdir "$work/mutations" "$work/summary-store" "$work/summary-cold"
cp "$effects/"{owner,app,whole,units}.vva "$work/mutations/"
summary_options=(units.vva --source-dir "$work/mutations" --library-dir library --store-key "$work/key"
    --stats --grant out -o "$work/summary-image")
"$compiler" build-units "${summary_options[@]}" --store "$work/summary-store"
"$compiler" build-units "${summary_options[@]}" --store "$work/summary-store" > "$work/summary-warm"
grep -Fx 'VELVALIA_UNITS checked=0 reused=2 emitted=0 total=2' "$work/summary-warm"
cp "$work/summary-image" "$work/summary-before"
"$work/summary-image" > "$work/summary.out"
cmp "$work/42" "$work/summary.out"
whole=(whole.vva --source-dir "$work/mutations" --library-dir library --no-store)
"$compiler" ir "${whole[@]}" -o "$work/summary.vvair"
awk '
    FNR == NR {
        if ($1 != "fn") next
        if ($2 == "\"owner::lawful\"") lawful = functions
        if ($2 == "\"owner::destructive\"") destructive = functions
        functions++
        next
    }
    $2 == "call" && $4 == lawful {
        sub(" call " $3 " " $4 " ", " call " $3 " " destructive " ")
        edited++
    }
    { print }
    END { if (lawful == "" || destructive == "" || edited != 1) exit 1 }
' "$work/summary.vvair" "$work/summary.vvair" > "$work/summary-selected.vvair"
for engine in native interpreter; do
    "$compiler" run "${whole[@]}" --grant out --engine "$engine" > "$work/summary.out"
    cmp "$work/42" "$work/summary.out"
    "$compiler" run "$work/summary.vvair" --grant out --no-store --engine "$engine" > "$work/summary-ir.out"
    cmp "$work/42" "$work/summary-ir.out"
    refuse "summary-selected-ir-$engine" E_OBLIGATION "$payload_reason" \
        "$compiler" run "$work/summary-selected.vvair" --grant out --no-store --engine "$engine"
    grep -Fq 'summary-selected.vvair:7:13: E_OBLIGATION ' "$work/summary-selected-ir-$engine.err"
done

sed -i 's/::lawful(alias/::destructive(alias/' "$work/mutations/app.vva"
for store in summary-cold summary-store; do
    refuse "summary-$store" E_OBLIGATION "$payload_reason" \
        "$compiler" build-units "${summary_options[@]}" --store "$work/$store"
    grep -Eq 'app.vva:7:[0-9]+: E_OBLIGATION ' "$work/summary-$store.err"
    cmp "$work/summary-image" "$work/summary-before"
done
for engine in native interpreter; do
    refuse "summary-selected-$engine" E_OBLIGATION "$payload_reason" \
        "$compiler" run "${whole[@]}" --grant out --engine "$engine"
    grep -Eq 'app.vva:7:[0-9]+: E_OBLIGATION ' "$work/summary-selected-$engine.err"
done
cp "$effects/app.vva" "$work/mutations/app.vva"
sed -i 's/drop(first);/replace_first(first);/' "$work/mutations/owner.vva"
refuse summary-provider-widened E_OBLIGATION "$payload_reason" \
    "$compiler" build-units "${summary_options[@]}" --store "$work/summary-store"
grep -Eq 'app.vva:7:[0-9]+: E_OBLIGATION ' "$work/summary-provider-widened.err"
cmp "$work/summary-image" "$work/summary-before"
echo 'ok checked mutation summaries across source, raw IR, engines and cold and warm units'
