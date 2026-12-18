#!/usr/bin/env bash
# Shared source semantics only. The package checker owns seal and reuse proofs.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
rustc=$(command -v "${2:-rustc}")
fixtures=$PWD/tests/fixtures/package-rule
library=$PWD/library
mkdir -p target
umask 077
work=$(mktemp -d "$PWD/target/package-witness.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/src" "$work/store"
head -c 32 /dev/urandom > "$work/key"
cd "$work"
units=(units.vva --source-dir src --library-dir "$library" --store-key "$work/key" --stats)
cat > client.rs <<'RS'
extern crate owner;
struct World;
struct Stdout;
impl World { fn stdout(&mut self) -> Stdout { Stdout } }
impl Stdout {
    fn write(&mut self, bytes: &[u8]) {
        std::io::Write::write_all(&mut std::io::stdout(), bytes).unwrap();
    }
}
mod app {
    use crate::{Stdout, World};
    include!("src/app.vva");
}
RS

stage() {
    local argument
    cp "$fixtures/$1/owner.vva" "$fixtures/$1/units.vva" src/
    cp "$fixtures/$1/${2:-app}.vva" src/app.vva
    # Keep the unit entry and the whole-program and Rust adapters in agreement.
    if grep -Fq 'pub fn main(mut out: Stdout)' src/app.vva; then
        grants=(--grant out)
        argument='world.stdout()'
    else
        grants=()
        argument=world
    fi
    printf 'mod owner; mod app; fn main(mut world: World) { app::main(%s); }\n' "$argument" > src/whole.vva
    cat client.rs > main.rs
    printf 'fn main() { let mut world = World; app::main(%s); }\n' "$argument" >> main.rs
}

# Preserve the owner/client boundary. Rust's private fields enforce ordinary
# module privacy. The additional velvalia seal has no Rust syntax.
rust_build() {
    local flags=(--edition=2021 --error-format=short -Awarnings -C overflow-checks=yes -C "opt-level=$1")
    sed 's/^pub sealed struct /pub struct /' src/owner.vva > owner.rs
    rm -f libowner.rlib rust-client
    "$rustc" "${flags[@]}" --crate-type=rlib owner.rs -o libowner.rlib &&
        "$rustc" "${flags[@]}" main.rs --extern owner=libowner.rlib -o rust-client
}

fail() { echo "package witness: $*" >&2; exit 1; }
observe() {
    local label=$1 status=0
    shift
    "$@" > "$label.out" 2> "$label.err" || status=$?
    if [[ $label == drop-trap-rust-* ]]; then
        [[ $status == 101 && ! -s $label.out ]] && grep -Fq 'panicked at src/app.vva:3:51:' "$label.err" &&
            grep -Fxq 'payload drop reached' "$label.err" ||
            { cat "$label.err" >&2; fail "$label panic"; }
    elif [[ $label == drop-trap-* ]]; then
        # Only the linked entry is granted Stdout alone. Its diagnostic must
        # occupy that stream without any client output before or after it.
        local diagnostic=$label.err empty=$label.out
        if [[ $label == drop-trap-linked ]]; then diagnostic=$label.out; empty=$label.err; fi
        [[ $status == 1 && ! -s $empty ]] && cmp expected "$diagnostic" ||
            { cat "$label.out" "$label.err" >&2; fail "$label trap"; }
    else
        [[ $status == 0 && ! -s $label.err ]] && cmp expected "$label.out" ||
            { cat "$label.err" >&2; fail "$label output differs"; }
    fi
}
admit() {
    local name=$1 expected=$2 store=${3:-store} opt engine
    printf '%s\n' "$expected" > expected
    for opt in 0 3; do
        rust_build "$opt"
        observe "$name-rust-$opt" ./rust-client
    done
    mkdir -p "$store"
    "$compiler" build-units "${units[@]}" "${grants[@]}" --store "$store" -o "$name.elf" > "$name.log" 2>&1 ||
        { cat "$name.log" >&2; fail "$name unit build"; }
    observe "$name-linked" "./$name.elf"
    "$compiler" ir whole.vva --source-dir src --library-dir "$library" --no-store -o "$name.vvair"
    for engine in native interpreter; do
        observe "$name-$engine" "$compiler" run "$name.vvair" --no-store --engine "$engine"
    done
    printf 'ok package witness %s\n' "$name"
}

refuse() {
    local name=$1 file=$2 line=$3 code=$4 rust_code=$5 status=0 rust_source=src/app.vva
    if [[ $file == owner ]]; then rust_source=owner.rs; fi
    rust_build 0 2> rust.err || status=$?
    [[ $status == 1 && ! -e rust-client ]] &&
        grep -F "$rust_source:$line:" rust.err | grep -Fq ": error[$rust_code]:" ||
        { cat rust.err >&2; fail "$name Rust refusal"; }
    status=0
    "$compiler" build-units "${units[@]}" "${grants[@]}" --store store -o refused.elf > units.out 2> units.err || status=$?
    [[ $status == 1 && ! -e refused.elf ]] &&
        grep -Eq "(^|/)$file[.]vva:$line:[0-9]+: $code " units.err ||
        { cat units.err >&2; fail "$name unit refusal"; }
    printf 'ok package refusal %s\n' "$name"
}

stage source
admit vault 42
sed -i 's/{ Vault { value: value } }/{ let first = Vault { value: value }; Vault { value: value } }/' src/owner.vva
refuse abstract-move owner 3 E_MOVE E0382
stage source copy
admit copy 42
sed -i '/^#\[derive(Clone, Copy)\]/d' src/app.vva
refuse moved-client app 5 E_MOVE E0382
stage source drop
admit cleanup $'drop\n42'
stage source drop-trap
admit drop-trap 'src/app.vva:3: R0018 payload drop reached'

stage borrowing
admit loans 42
sed -i '/let item = stack.peek().unwrap();/a\    drop(stack);' src/app.vva
refuse stack-loan app 15 E_BORROW E0505
stage borrowing
sed -i 's/let bytes = \[/let bytes = vec![/; /let mut reader = make_reader/a\    drop(bytes);' src/app.vva
refuse reader-loan app 8 E_BORROW E0505

stage ordering
admit ordered 42
sed -i 's/fn max_of<T: Ord>/fn max_of<T>/' src/owner.vva
refuse missing-bound owner 6 E_TRAIT E0599
stage ordering
sed -i 's/(B, A) { (b, a) }/(B, A) { (a, b) }/' src/owner.vva
refuse swapped-binders owner 17 E_TYPE E0308

# Edit only the operation. The ordinary local helper participates in the
# client's checks. Changing its body would force a fresh admission.
stage ordering
sed -i 's/value: max_of(a, b)/value: if 0i64 == 0i64 { max_of(a, b) } else { a }/' src/owner.vva
cat > src/app.vva <<'VVA'
use crate::owner::Winner;
pub fn main(mut world: World) {
    let a = Winner::choose(42i64, 17i64).take();
    let b = Winner::choose(-42i64, -17i64).take();
    let c = Winner::choose(7u64, 7u64).take();
    world.stdout().write(format!("{a} {b} {c}\n").as_bytes());
}
VVA
admit maximum '42 -17 7' private
sed -i 's/0i64 == 0i64/0i64 == 1i64/' src/owner.vva
admit first '42 -42 7' private
grep -Fq 'VELVALIA_UNIT_DETAIL name=app disposition=reused checked_bodies=0 ' first.log &&
    grep -Fxq 'VELVALIA_UNITS checked=1 reused=1 emitted=1 total=2' first.log ||
    { cat first.log >&2; fail 'private edit did not reuse the consumer'; }
admit cold '42 -42 7' fresh
cmp first.elf cold.elf
printf 'ok package witness private edit and cold image identity\n'
