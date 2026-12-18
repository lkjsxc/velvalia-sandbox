#!/bin/sh
# Exercise source admission, checked IR admission and the firmware boot path.
set -eu
cd "$(dirname "$0")/.."
compiler=${1:-target/velvalia}
qemu=${QEMU_SYSTEM_X86_64:-qemu-system-x86_64}
machine=${QEMU_UEFI_MACHINE:-pc-q35-8.2}
code=${OVMF_CODE:-/usr/share/OVMF/OVMF_CODE_4M.fd}
vars=${OVMF_VARS:-/usr/share/OVMF/OVMF_VARS_4M.fd}
mkdir -p target
work=$(mktemp -d "$PWD/target/uefi-s1.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

build() {
    "$compiler" build "$1" --target x86_64-uefi --no-store -o "$2"
}

boot() {
    name=$1 expected=$2
    esp="$work/esp-$name"
    mkdir -p "$esp/EFI/BOOT"
    cp "$work/$name.efi" "$esp/EFI/BOOT/BOOTX64.EFI"
    cp "$vars" "$work/vars-$name.fd"
    status=0
    timeout 45s "$qemu" -machine "$machine,accel=tcg" -smp 1 -m 128M \
        -nodefaults -no-reboot -display none -serial none -monitor none -net none \
        -drive "if=pflash,format=raw,readonly=on,file=$code" \
        -drive "if=pflash,format=raw,file=$work/vars-$name.fd" \
        -drive "format=raw,file=fat:rw:$esp" \
        -device isa-debug-exit,iobase=0xf4,iosize=4 >"$work/$name.log" 2>&1 || status=$?
    if [ "$status" -ne "$expected" ]; then
        printf 'FAIL %s: QEMU status %s, expected %s\n' "$name" "$status" "$expected" >&2
        cat "$work/$name.log" >&2
        exit 1
    fi
    printf 'ok %s QEMU exit %s\n' "$name" "$status"
}

for name in scalar stack; do
    input="tests/uefi/$name.vva"
    "$compiler" check "$input" --target x86_64-uefi --no-store
    build "$input" "$work/$name.efi"
    build "$input" "$work/$name-repeat.efi"
    cmp "$work/$name.efi" "$work/$name-repeat.efi"
    "$compiler" ir "$input" --no-store -o "$work/$name.vvair"
    build "$work/$name.vvair" "$work/$name-ir.efi"
    cmp "$work/$name.efi" "$work/$name-ir.efi"
    # The Linux growth transaction starts by saving its continuation and R10.
    perl -0777 -ne 'die "Linux grow_stack in firmware" if /\x49\x89\x44\x24\x38\x4d\x89\x94\x24\xe0\x00\x00\x00/' "$work/$name.efi"
    sha256sum "$work/$name.efi"
done

"$compiler" check tests/uefi/host.vva --target x86_64-uefi --no-store
if "$compiler" build tests/uefi/host.vva --target x86_64-uefi --entry host --no-store \
    -o "$work/refused.efi" >"$work/refusal" 2>&1; then
    echo 'FAIL UEFI accepted a host-capability entry' >&2
    exit 1
fi
grep -F 'E_TARGET x86_64-uefi requires fn() -> u8' "$work/refusal"
test ! -e "$work/refused.efi"

for resource in Image Worker ReadRegion Channel; do
    printf 'fn main() -> u8 { let _local: %s; 42u8 }\n' "$resource" > "$work/$resource.vva"
    if build "$work/$resource.vva" "$work/refused.efi" >"$work/refusal" 2>&1; then
        echo "FAIL UEFI accepted $resource storage" >&2
        exit 1
    fi
    grep -F 'E_TARGET local or result storage is outside the x86_64-uefi route' "$work/refusal"
    test ! -e "$work/refused.efi"
done

# Keep the resource operations reachable in checked IR without a host entry.
# These instructions require locals that UEFI rejects before opcode admission.
cat > "$work/linux.vva" <<'SOURCE'
fn image() -> Image { image() }
fn main() -> u8 {
    let mut local = image();
    let _worker = local.spawn(!0usize).unwrap();
    let mut file = local.buffer(b"payload").unwrap();
    let _region = file.map_readonly().unwrap();
    42u8
}
SOURCE
"$compiler" ir "$work/linux.vva" --no-store -o "$work/linux.vvair"
for intrinsic in image_spawn image_buffer file_map_readonly; do
    grep -E "intrinsic [0-9]+ \"$intrinsic\"" "$work/linux.vvair"
done
if build "$work/linux.vvair" "$work/refused.efi" >"$work/refusal" 2>&1; then
    echo 'FAIL UEFI accepted Linux resource operations' >&2
    exit 1
fi
grep -F 'E_TARGET local or result storage is outside the x86_64-uefi route' "$work/refusal"
test ! -e "$work/refused.efi"

boot scalar 85
boot stack 255
