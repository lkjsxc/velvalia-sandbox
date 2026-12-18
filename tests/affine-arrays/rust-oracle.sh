#!/usr/bin/env bash
# Optional witness: only World/Stdout adapters and entry naming differ.
# The authored expected stdout remains the independent oracle.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=${VELVALIA_AFFINE_RUST_OUT:-target/affine-arrays-rust}
mkdir -p "$out"
rustc --version > "$out/compiler.txt"
printf 'case\ttrace\n' > "$out/trace-parity.tsv"
for source in tests/conformance/affine_arrays/{zero,one,many,early_break,early_return,partial_named,partial_temporary,partial_return,branch,nested,boxed,iterator_drop,iterator_back,partial_segments,partial_nested_false,partial_reassignment}.vva; do
    name=${source##*/}; name=${name%.vva}
    sed 's/pub fn main(/fn scenario(/' "$source" > "$out/$name.rs"
    cat >> "$out/$name.rs" <<'RS'
struct World;
struct Stdout;
impl World { fn stdout(&mut self) -> Stdout { Stdout } }
impl Stdout { fn write(&mut self, bytes: &[u8]) { std::io::Write::write_all(&mut std::io::stdout(), bytes).unwrap(); } }
fn main() { scenario(World); }
RS
    rustc --edition=2024 -Awarnings "$out/$name.rs" -o "$out/$name" 2> "$out/$name.build.stderr"
    "$out/$name" > "$out/$name.stdout" 2> "$out/$name.stderr"
    hex=$(sed -n 's@// expect: output @@p' "$source")
    : > "$out/$name.expected"
    for ((index=0; index<${#hex}; index+=2)); do printf '%b' "\\x${hex:index:2}" >> "$out/$name.expected"; done
    # Check owner conservation and full byte-for-byte drop-order parity.
    od -An -tu1 -v "$out/$name.expected" | tr ' ' '\n' | sed '/^$/d' | sort -n > "$out/$name.expected-owners"
    od -An -tu1 -v "$out/$name.stdout" | tr ' ' '\n' | sed '/^$/d' | sort -n > "$out/$name.actual-owners"
    cmp "$out/$name.expected-owners" "$out/$name.actual-owners"
    cmp "$out/$name.expected" "$out/$name.stdout"
    parity=identical
    printf '%s\t%s\n' "$name" "$parity" >> "$out/trace-parity.tsv"
    test ! -s "$out/$name.stderr"
    printf 'ok Rust owner inventory %s (%s trace)\n' "$name" "$parity"
done

# The same source compiles on both languages without World/Stdout adapters.
# Rust aborts with its own status, while velvalia reports terminal R0016.
panic_source=tests/affine-arrays/partial_drop_order.vva
rustc --edition=2024 -Awarnings -C panic=abort "$panic_source" -o "$out/partial_drop_order"
ulimit -c 0
status=0
{ "$out/partial_drop_order" > "$out/partial_drop_order.stdout" 2> "$out/partial_drop_order.stderr" || status=$?; } 2>/dev/null
[[ $status != 0 && ! -s $out/partial_drop_order.stdout ]]
rg -q 'second element' "$out/partial_drop_order.stderr"
! rg -q 'first element' "$out/partial_drop_order.stderr"
printf 'ok Rust partial_drop_order panic: second element (exit %s)\n' "$status"
