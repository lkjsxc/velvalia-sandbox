#!/usr/bin/env bash
# Bind the first-order obligation proof to the emitted delivery and fault rows.
set -euo pipefail
cd "$(dirname "$0")/.."
lean=${LEAN:-lean}
compiler=${VELVALIA_COMPILER:-target/velvalia}
case "$("$lean" --version)" in
    'Lean (version 4.19.0,'*) ;;
    *) echo 'expected Lean 4.19.0' >&2; exit 1 ;;
esac
mkdir -p target
tmp=$(mktemp -d "$PWD/target/obligation.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export LEAN_PATH="$tmp"
fixtures=tests/fixtures/cancel-delivery

compile() {
    local name=$1 path=$2
    "$lean" -DwarningAsError=true -o "$tmp/$name.olean" "$path" | tee "$tmp/$name.log"
    awk '/depends on axioms:/ {
        sub(/^.*depends on axioms: /,"")
        gsub(/\[|\]|,/, " ")
        for (i=1; i<=NF; ++i) if ($i != "propext" && $i != "Quot.sound") exit 1
    }' "$tmp/$name.log"
}

for module in Obligation ObligationFacts DeliveryRows; do
    compile "$module" "formal/$module.lean"
done

"$compiler" ir "$fixtures/delivery.vva" --no-store -o "$tmp/Good.vvair"
# Ordinary affine lowering yields the same fault rows without admitting an
# invalid marked source. Keep the source locations by replacing one line.
for pair in 'missing_rollback Missing' 'early_return Early'; do
    read -r src name <<<"$pair"
    sed 's/^linear struct /struct /' "$fixtures/$src.vva" > "$tmp/$src.vva"
    "$compiler" ir "$tmp/$src.vva" --no-store -o "$tmp/$name-unmarked.vvair"
    sed '/^type "Pending" struct move/ {
        s/struct move/struct consume/
        a\
seal-members 24 4 5
    }' "$tmp/$name-unmarked.vvair" > "$tmp/$name.vvair"
done
# Forge a direct projected drop, and separately leave the whole moved local
# in the frame until Return. They exercise different guards.
sed 's/^@31:23 read 2 move 0 field 0$/@31:23 drop 0 field 0/' "$tmp/Good.vvair" > "$tmp/Drop.vvair"
sed '/^@41:9 drop 15$/d' "$tmp/Missing.vvair" > "$tmp/Omitted.vvair"
# Make the receiver mutable and use a correctly typed replacement value so
# shape/permission validation reaches the marked payload's Assign rule. The
# read and assign share @31:23. Lean identifies ordinal 1; the compiler also
# needs its exact replacement reason to distinguish the second instruction.
sed '/^fn "compensate\$origin_50656e64696e673a3a636f6d70656e73617465\$f4</,/^endfn$/ {
    s/^local "pending" 24 let$/local "pending" 24 mut/
    /^@31:23 read 2 move 0 field 0$/a\
@31:23 assign 2 0 field 0
}' "$tmp/Good.vvair" > "$tmp/Replace.vvair"
# This loan's result is a real &mut Box<i64> local. Its complete unmarked
# twin must pass ordinary checking, including the loan's explicit drop.
sed -e '/^fn "deliver"/i\
type "&mut t25" ref mut 25' -e '/^fn "compensate\$origin_50656e64696e673a3a636f6d70656e73617465\$f4</,/^endfn$/ {
    s/^local "pending" 24 let$/local "pending" 24 mut/
    /^@31:23 read 2 move 0 field 0$/i\
local "$" 70 let\
@31:22 borrow 8 mut 0 field 0\
@31:22 drop 8
}' "$tmp/Good.vvair" > "$tmp/Loan.vvair"
sed -e 's/type "Pending" struct consume/type "Pending" struct move/' \
    -e '/^seal-members 24 /d' "$tmp/Loan.vvair" > "$tmp/loan-unmarked.vvair"
"$compiler" check "$tmp/loan-unmarked.vvair" --no-store
sed 's/^@31:23 read 2 move 0 field 0$/@31:23 intrinsic 2 "box_new" 0/' "$tmp/Good.vvair" > "$tmp/Intrinsic.vvair"
# Box still lies outside the checked storage rule. Insert one unused type
# declaration to isolate the indirection from any function-body fault.
boxed_type=$(grep -c '^type ' "$tmp/Good.vvair")
sed '/^fn "deliver"/i\
type "box t24" box 24' "$tmp/Good.vvair" > "$tmp/Boxed.vvair"

# Lower a well-typed Box<Cell<i64>> delivery. Its marked twin differs only
# in the owner flag. The cell is reachable beyond a heap indirection.
sed -e 's/^linear struct \(.*\)/use std::cell::Cell;\nstruct \1/' \
    -e 's/struct Pending { request: Box<i64> }/struct Pending { request: Box<Cell<i64>> }/' \
    -e 's/Box::new(request)/Box::new(Cell::new(request))/' \
    -e 's/\*request/(*request).get()/g' "$fixtures/delivery.vva" > "$tmp/cell-unmarked.vva"
"$compiler" ir "$tmp/cell-unmarked.vva" --no-store -o "$tmp/cell-unmarked.vvair"
sed 's/type "Pending" struct move/type "Pending" struct consume/' "$tmp/cell-unmarked.vvair" > "$tmp/Cell.vvair"

# The public slot of Store returns an i64; only its erased implementation
# reveals the Cell that can be mutated through a shared receiver.
sed -e 's/^linear struct \(.*\)/use std::cell::Cell;\nstruct \1/' \
    -e 's/struct Pending { request: Box<i64> }/struct Pending { request: Box<dyn Store> }/' \
    -e 's/Box::new(request)/erase(request)/' \
    -e 's/let request = pending.request;/let saved = pending.request.read(); let request = pending.request; assert_eq!(request.read(), 0i64);/' \
    -e 's/\*request/saved/g' "$fixtures/delivery.vva" > "$tmp/dyn-unmarked.vva"
cat >> "$tmp/dyn-unmarked.vva" <<'SOURCE'
trait Store { fn read(&self) -> i64; }
struct Hidden { cell: Cell<i64> }
impl Store for Hidden {
    fn read(&self) -> i64 { self.cell.replace(0i64) }
}
fn erase(request: i64) -> Box<dyn Store> {
    let erased: Box<dyn Store> = Box::new(Hidden { cell: Cell::new(request) });
    erased
}
SOURCE
"$compiler" ir "$tmp/dyn-unmarked.vva" --no-store -o "$tmp/dyn-unmarked.vvair"
grep -Fqx 'type "dyn Store" dyn' "$tmp/dyn-unmarked.vvair"
grep -Fqx 'slot "read" shared 3' "$tmp/dyn-unmarked.vvair"
grep -Fqx 'type "Hidden" struct move "cell" 29' "$tmp/dyn-unmarked.vvair"
grep -Fq 'witness owned 25 28 none ' "$tmp/dyn-unmarked.vvair"
sed 's/type "Pending" struct move/type "Pending" struct consume/' "$tmp/dyn-unmarked.vvair" > "$tmp/Dyn.vvair"

cat > "$tmp/expected" <<'OUT'
request=41 done=true r1=true r2=true trace=AB eof=true
request=41 done=false r1=false r2=false trace=AR eof=true
OUT

for caseName in Good Missing Early Drop Omitted Replace Loan Intrinsic Boxed Cell Dyn; do
    ir="$tmp/$caseName.vvair"
    proof="$tmp/Bound$caseName.lean"
    "$lean" --run formal/DeliveryRows.lean "$ir" "$proof"
    # Function ID, instruction ordinal within the body, and source token.
    case "$caseName" in
        Good)
            expected='.ok [⟨4,4,"@25:5"⟩,⟨6,12,"@26:5"⟩,⟨5,10,"@30:5"⟩,⟨0,24,"@43:9"⟩,⟨0,41,"@36:1"⟩]'
            ;;
        Missing) fid=0; ord=12; pos=41:9; diag=E_OBLIGATION; reason='live must-consume obligation' ;;
        Early) fid=0; ord=16; pos=43:9; diag=E_OBLIGATION; reason='live must-consume obligation' ;;
        Drop) fid=5; ord=0; pos=31:23; diag=E_OBLIGATION; reason='live must-consume obligation' ;;
        Omitted) fid=0; ord=23; pos=43:9; diag=E_IR; reason='return leaves a value without an explicit drop' ;;
        Replace) fid=5; ord=1; pos=31:23; diag=E_OBLIGATION; reason='cannot replace an obligation payload' ;;
        Loan) fid=5; ord=0; pos=31:22; diag=E_OBLIGATION; reason='cannot mutably borrow an obligation payload' ;;
        Intrinsic) fid=5; ord=0; pos=31:23; diag=E_OBLIGATION; reason='intrinsics cannot transfer or discharge an obligation' ;;
        Cell)
            expected='.error (.atType 24 "type \"Pending\" struct consume \"request\" 26")'
            pos=1:1; diag=E_OBLIGATION; reason='must-consume payload cannot contain Cell or RefCell'
            ;;
        Dyn)
            expected='.error (.atType 24 "type \"Pending\" struct consume \"request\" 27")'
            pos=1:1; diag=E_OBLIGATION; reason='must-consume payload cannot contain dyn because its concrete storage is erased'
            ;;
        Boxed)
            expected=".error (.atType $boxed_type \"type \\\"box t24\\\" box 24\")"
            pos=1:1; diag=E_OBLIGATION; reason='must-consume type cannot be nested or borrowed'
            ;;
    esac
    if [[ $caseName != Good && $caseName != Boxed && $caseName != Cell && $caseName != Dyn ]]; then
        expected=".error (.atRow ⟨$fid,$ord,\"@$pos\"⟩)"
    fi
    printf 'theorem observed : verdict rows = %s := by rfl\n#print axioms observed\n' "$expected" >> "$proof"
    if [[ $caseName == Good ]]; then
        cat >> "$proof" <<'LEAN'
theorem allLiveAccounted : AccountedFile rows := file_accounts (by rfl)
#print axioms allLiveAccounted
LEAN
    fi
    compile "Bound$caseName" "$proof"
    for engine in check native interpreter; do
        args=(run "$ir" --engine "$engine")
        [[ $engine != check ]] || args=(check "$ir")
        rc=0
        "$compiler" "${args[@]}" --no-store >"$tmp/out" 2>"$tmp/err" || rc=$?
        if [[ $caseName == Good ]]; then
            [[ $rc == 0 && ! -s $tmp/err ]]
            if [[ $engine == check ]]; then [[ ! -s $tmp/out ]]; else cmp "$tmp/expected" "$tmp/out"; fi
        else
            [[ $rc == 1 && ! -s $tmp/out && $(wc -l < "$tmp/err") == 1 ]]
            grep -Fq "$ir:$pos: $diag " "$tmp/err"
            grep -Fq "$reason" "$tmp/err"
        fi
    done
    printf '%s: %s (check, native, interpreter)\n' "$caseName" "$expected"
done
