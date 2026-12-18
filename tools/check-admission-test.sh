#!/usr/bin/env bash
# A/B: executable controls against the actual checker and compile-time authority attacks.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=$(realpath "${1:-target/velvalia}")
library=$PWD/library
mkdir -p target
work=$(mktemp -d "$PWD/target/check-admission.XXXXXX")
trap 'status=$?; if ((status)); then echo "retained_fixture=$work" >&2; else rm -rf "$work"; fi' EXIT
mkdir "$work/source"
sh tools/harness-closure.sh tests/fixtures/check_admission_core.vva "$work/source"
cp "$work/source/main.vva" "$work/positive.vva"
"$compiler" build main.vva --source-dir "$work/source" --library-dir "$library" --grant out --no-store -o "$work/positive" > "$work/positive.log" 2>&1 || { cat "$work/positive.log" >&2; exit 1; }
"$work/positive" > "$work/positive.out"
grep -Fx 'admission A/B controls passed' "$work/positive.out"
# Retain real production modules, replacing only the consumer.
head -n 4 "$work/positive.vva" > "$work/prefix"
reject() {
    local name=$1 expected=$2 source=$3
    cat "$work/prefix" > "$work/source/main.vva"
    printf '%s\n' "$source" >> "$work/source/main.vva"
    if "$compiler" check main.vva --source-dir "$work/source" --library-dir "$library" --no-store > "$work/$name.log" 2>&1; then
        echo "$name unexpectedly admitted" >&2; exit 1
    fi
    grep -E "$expected" "$work/$name.log" || { cat "$work/$name.log" >&2; exit 1; }
}
reject literal 'E_PRIVACY' 'fn forge(program: ir::Program) -> check::CheckedProgram { check::CheckedProgram { program } }'
reject field 'E_PRIVACY' 'fn forge(value: check::CheckedProgram) -> ir::Program { value.program }'
reject update 'E_PRIVACY' 'fn forge(value: check::CheckedProgram, program: ir::Program) -> check::CheckedProgram { check::CheckedProgram { program, ..value } }'
reject mutate 'E_PRIVACY' 'fn forge(value: &mut check::CheckedProgram, program: ir::Program) { value.program = program; }'
reject generic 'E_PRIVACY' 'fn forge<T>(program: ir::Program, unused: T) -> check::CheckedProgram { check::CheckedProgram { program } } fn main() { let x = forge::<i64>(ir_binary::read(&[]).unwrap(), 0); drop(x); }'
reject closure 'E_PRIVACY' 'fn forge(program: ir::Program) -> check::CheckedProgram { let f = |p: ir::Program| check::CheckedProgram { program: p }; f(program) }'
reject projection 'E_PRIVACY' 'struct Boxed { value: check::CheckedProgram } fn forge(value: Boxed) -> ir::Program { value.value.program }'
reject decode 'E_TYPE' 'fn forge(bytes: &[u8]) -> check::CheckedProgram { ir_binary::read(bytes).unwrap() }'
reject cached 'E_PRIVACY' 'fn forge(value: check::CheckedProgram, keys: reuse::Keys) -> check::Checked { check::Checked::cached(value, keys) }'
reject receipt 'E_PRIVACY' 'fn forge() -> check::units::InterfaceReceipt { check::units::InterfaceReceipt { digest: [0u8; 32] } }'
reject restore 'E_PRIVACY' 'fn forge(domain: &reuse::ProofDomain, payload: reuse::VerifiedPayload) -> Option<check::units::Interface> { check::units::Interface::restore_driver(domain, "p", "i", &[], payload) }'
echo 'check admission A/B compile-time attacks refused'

reject unit-field 'E_PRIVACY' 'fn forge(value: check::units::CheckedUnit) -> ir::Program { value.program }'
reject interface-field 'E_PRIVACY' 'fn forge(value: check::units::Interface) -> ir::Program { value.program }'
