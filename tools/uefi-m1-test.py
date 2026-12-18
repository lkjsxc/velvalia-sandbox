#!/usr/bin/env python3
"""Compare the checked M1 kernel on the machine model and pinned q35 TCG."""
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
KERNEL = "platform/uefi/kernel.vva"
GRANTS = ("--grant", "serial/com1", "--grant", "timer")
USER_TARGET = ("--target", "velvalia-user", "--no-store")
KERNEL_TARGET = ("--target", "x86_64-uefi", *GRANTS, "--no-store")


def boot(work, image):
    qemu = os.getenv("QEMU_SYSTEM_X86_64", "qemu-system-x86_64")
    machine = os.getenv("QEMU_UEFI_MACHINE", "pc-q35-8.2")
    code = os.getenv("OVMF_CODE", "/usr/share/OVMF/OVMF_CODE_4M.fd")
    vars_template = os.getenv("OVMF_VARS", "/usr/share/OVMF/OVMF_VARS_4M.fd")
    esp = work / "esp"
    (esp / "EFI/BOOT").mkdir(parents=True)
    shutil.copyfile(image, esp / "EFI/BOOT/BOOTX64.EFI")
    variables = work / "vars.fd"
    shutil.copyfile(vars_template, variables)
    serial = work / "serial.bin"
    debug = work / "debug.log"
    command = [qemu, "-machine", f"{machine},accel=tcg", "-smp", "1", "-m", "128M",
               "-nodefaults", "-no-reboot", "-display", "none", "-monitor", "none", "-net", "none",
               "-serial", f"file:{serial}", "-debugcon", f"file:{debug}",
               "-drive", f"if=pflash,format=raw,readonly=on,file={code}",
               "-drive", f"if=pflash,format=raw,file={variables}",
               "-drive", f"format=raw,file=fat:rw:{esp}",
               "-device", "isa-debug-exit,iobase=0xf4,iosize=4"]
    result = subprocess.run(command, capture_output=True, timeout=45)
    stderr = result.stderr.decode(errors="replace")
    serial_bytes = serial.read_bytes() if serial.exists() else b""
    retries = debug.read_bytes()
    if result.returncode != 1 or retries:
        raise RuntimeError(f"{image.name}: QEMU exit {result.returncode}, serial={serial_bytes.hex()}, "
                           f"debug={retries!r}, stderr={stderr}")
    # OVMF uses COM1 before ExitBootServices. The checked kernel starts with
    # its four refusal markers, and the parity comparison consumes all later bytes.
    start = serial_bytes.find(b"EWHD")
    if start < 0:
        raise RuntimeError(f"{image.name}: kernel trace missing from COM1: {serial_bytes!r}")
    return trace(serial_bytes[start:])


def trace(serial):
    return "serial" + "".join(f" {byte:02x}" for byte in serial) + "\nvector none\nretries 0\nexit 0\n"


def refuse(result, explanation, artifact):
    if result.returncode != 1 or explanation not in result.stderr or artifact.exists():
        raise RuntimeError(f"expected refusal {explanation!r} without {artifact}: {result.stderr!r}")


def verify_inventory(image, user_stats, efi, kernel_stats):
    def counts(output):
        return json.loads(output.strip().splitlines()[-1].removeprefix("VELVALIA_STATS "))

    user = counts(user_stats)
    kernel = counts(kernel_stats)
    user_text = sum(user[f"user_{part}_text_bytes"] for part in ("entry", "trap", "checked"))
    if user_text + user["user_format_bytes"] != image.stat().st_size:
        raise RuntimeError(f"{image.name}: user inventory differs from artifact")
    platform_text = sum(kernel[f"uefi_{part}_text_bytes"] for part in ("entry", "trap", "leaf", "veneer"))
    if platform_text != kernel["uefi_platform_text_bytes"] or user_text != kernel["uefi_embedded_text_bytes"]:
        raise RuntimeError(f"{efi.name}: embedded or platform inventory differs")
    text = platform_text + kernel["uefi_checked_text_bytes"] + user_text + kernel["uefi_section_padding_bytes"]
    pe = efi.read_bytes()
    header_at, = struct.unpack_from("<I", pe, 0x3C)
    sections, = struct.unpack_from("<H", pe, header_at + 6)
    optional_bytes, = struct.unpack_from("<H", pe, header_at + 20)
    optional_at = header_at + 24
    headers, = struct.unpack_from("<I", pe, optional_at + 60)
    layout = {}
    for index in range(sections):
        section = optional_at + optional_bytes + index * 40
        name = pe[section:section + 8].rstrip(b"\0")
        layout[name] = struct.unpack_from("<IIII", pe, section + 8)
    text_bytes, text_rva, text_file, text_at = layout[b".text"]
    zero_fill, _, bss_file, bss_at = layout[b".bss"]
    reloc_bytes, _, reloc_file, reloc_at = layout[b".reloc"]
    reloc = struct.pack("<III", text_rva, 12, 0)
    if (headers, text_at, text_bytes, text_file, zero_fill, bss_file, bss_at,
        reloc_bytes, reloc_file, reloc_at, len(pe)) != (
        512, 512, text, text, 131072, 0, 0, 12, 512, 512 + text, 1024 + text
    ) or pe[reloc_at:] != reloc.ljust(512, b"\0"):
        raise RuntimeError(f"{efi.name}: PE inventory differs from artifact")


def qualify(compiler, work):
    def run(*args, check=True):
        result = subprocess.run([compiler, *args], cwd=ROOT, capture_output=True, text=True)
        if check and result.returncode:
            raise RuntimeError(f"{args}: {result.stderr.strip()}")
        return result

    kernel_ir = work / "kernel.vvair"
    run("ir", KERNEL, "--no-store", "-o", kernel_ir)
    fixtures = {
        "success": b"X" + struct.pack("<Q", 42),
        "supervisor": b"F" + struct.pack("<QQQ", 5, 0, 2),
        "trap": b"P" + struct.pack("<QQQ", 16, 0, 2),
        "write_code": b"F" + struct.pack("<QQQ", 7, 0, 2),
        "execute_stack": b"F" + struct.pack("<QQQ", 21, 0, 2),
        "deadline": b"Y",
    }
    for name, event in fixtures.items():
        source = f"tests/uefi/user/{name}.vva"
        image = work / f"{name}.vvauser"
        image_ir = work / f"{name}.vvair"
        image_repeat = work / f"{name}-ir.vvauser"
        stats = run("build", source, *USER_TARGET, "--stats", "-o", image)
        run("ir", source, "--no-store", "-o", image_ir)
        run("build", image_ir, *USER_TARGET, "-o", image_repeat)
        if image.read_bytes() != image_repeat.read_bytes():
            raise RuntimeError(f"{name}: user image source and IR bytes differ")
        args = (*KERNEL_TARGET, "--user-image", image)
        efi = work / f"{name}.efi"
        repeat = work / f"{name}-ir.efi"
        efi_stats = run("build", KERNEL, *args, "--stats", "-o", efi)
        run("build", kernel_ir, *args, "-o", repeat)
        if efi.read_bytes() != repeat.read_bytes():
            raise RuntimeError(f"{name}: kernel PE source and IR bytes differ")
        model = run("run", KERNEL, *args, "--engine", "interpreter").stdout
        execution = work / name
        execution.mkdir()
        native = boot(execution, efi)
        expected = trace(b"EWHD" + b"T" + event + b"UR")
        if native != expected or model != expected:
            raise RuntimeError(f"{name}: expected={expected!r}, model={model!r}, QEMU={native!r}")
        (work / f"{name}.stats").write_text(stats.stderr + efi_stats.stderr)
        verify_inventory(image, stats.stderr, efi, efi_stats.stderr)
        print(f"ok {name}: {native.strip().replace(chr(10), ', ')}")

    wrong = work / "linux.elf"
    output = work / "must-refuse.efi"
    run("build", "tests/uefi/user/success.vva", "--no-store", "-o", wrong)
    refuse(run("build", KERNEL, *KERNEL_TARGET, "--user-image", wrong, "-o", output, check=False),
           "E_TARGET expected velvalia-user v1 image", output)
    mutated = work / "mutated.vvauser"
    bytes_ = bytearray((work / "success.vvauser").read_bytes())
    bytes_[-1] ^= 1
    mutated.write_bytes(bytes_)
    refuse(run("build", KERNEL, *KERNEL_TARGET, "--user-image", mutated, "-o", output, check=False),
           "E_TARGET velvalia-user bytes differ from checked IR", output)
    refuse(run("build", KERNEL, "--target", "x86_64-uefi", "--grant", "serial/com1",
               "--user-image", work / "success.vvauser", "-o", output, check=False),
           "E_GRANT x86_64-uefi requires --grant timer", output)
    print("ok wrong target, changed native bytes and missing timer grant refused")

    # Acyclic and short enough for the one-page user text limit. The native
    # frame exceeds the user stack. The model has no physical stack limit.
    large = work / "large.vva"
    locals_count = 550
    large.write_text("fn main() -> u8 {\n" +
                     "".join(f"    let _v{i}: u64;\n" for i in range(locals_count)) +
                     "    42u8\n}\n")
    child = work / "large.vvauser"
    run("build", large, *USER_TARGET, "-o", child)
    args = (*KERNEL_TARGET, "--user-image", child)
    efi = work / "large.efi"
    run("build", KERNEL, *args, "-o", efi)
    model = run("run", KERNEL, *args, "--engine", "interpreter").stdout
    execution = work / "large"
    execution.mkdir()
    if model != trace(b"EWHDTX" + struct.pack("<Q", 42) + b"UR"):
        raise RuntimeError(f"unexpected model for oversized user frame: {model!r}")
    native = boot(execution, efi)
    if native != trace(b"EWHDTP" + struct.pack("<QQQ", 8, 0, locals_count+2) + b"UR"):
        raise RuntimeError(f"missing located child stack trap: {native!r}")
    print("ok fixed user stack refused with trap 8")


if __name__ == "__main__":
    compiler = Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / "target/velvalia").resolve()
    if len(sys.argv) > 2:
        work = Path(sys.argv[2]).resolve()
        work.mkdir()
        qualify(compiler, work)
    else:
        with tempfile.TemporaryDirectory(prefix="vva-m1-") as directory:
            qualify(compiler, Path(directory))
