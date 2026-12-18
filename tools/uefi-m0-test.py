#!/usr/bin/env python3
"""Compare the sealed machine probe in the interpreter and QEMU."""
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parent.parent
SOURCE = "platform/uefi/main.vva"
TARGET = ["--target", "x86_64-uefi", "--no-store"]
GRANTS = ["--grant", "serial/com1", "--grant", "timer"]


def compile_probe(compiler, work):
    def invoke(*args, **kwargs):
        return subprocess.run([compiler, *args], cwd=ROOT, **kwargs)

    refusal = invoke("check", SOURCE, *TARGET, "--grant", "timer", capture_output=True)
    if refusal.returncode != 1 or b"E_GRANT x86_64-uefi requires --grant serial/com1" not in refusal.stderr:
        raise RuntimeError(f"missing serial grant refusal: {refusal.stderr!r}")
    invoke("check", SOURCE, *TARGET, *GRANTS, check=True)
    for entry in ("main", "masked"):
        invoke("build", SOURCE, *TARGET, *GRANTS, "--entry", entry,
               "-o", str(work / f"{entry}.efi"), check=True)
    invoke("build", SOURCE, *TARGET, *GRANTS, "-o", str(work / "repeat.efi"), check=True)
    ir = str(work / "probe.vvair")
    invoke("ir", SOURCE, "--no-store", "-o", ir, check=True)
    invoke("build", ir, *TARGET, *GRANTS, "-o", str(work / "checked-ir.efi"), check=True)
    image = (work / "main.efi").read_bytes()
    for image_name in ("repeat.efi", "checked-ir.efi"):
        if (work / image_name).read_bytes() != image:
            raise RuntimeError(f"machine PE bytes differ for {image_name}")
    print("ok missing serial grant refusal and reproducible machine PE")


def interpreter(compiler, entry, byte):
    process = subprocess.run([compiler, "run", SOURCE, *TARGET, *GRANTS,
                              "--engine", "interpreter", "--entry", entry, "--", str(byte)],
                             cwd=ROOT, check=True, capture_output=True, text=True)
    return process.stdout


def wait_marker(process, debug, marker):
    deadline = time.monotonic() + 45
    while time.monotonic() < deadline:
        trace = debug.read_bytes() if debug.exists() else b""
        if marker in trace:
            return
        if process.poll() is not None:
            raise RuntimeError(f"QEMU exited before {marker!r} with status {process.returncode}")
        time.sleep(0.025)
    raise TimeoutError(f"QEMU did not reach marker {marker!r}")


def boot(work, entry, byte):
    qemu = os.getenv("QEMU_SYSTEM_X86_64", "qemu-system-x86_64")
    machine = os.getenv("QEMU_UEFI_MACHINE", "pc-q35-8.2")
    code = os.getenv("OVMF_CODE", "/usr/share/OVMF/OVMF_CODE_4M.fd")
    seed_vars = os.getenv("OVMF_VARS", "/usr/share/OVMF/OVMF_VARS_4M.fd")
    esp = work / "esp"
    (esp / "EFI/BOOT").mkdir(parents=True)
    shutil.copyfile(work.parent / f"{entry}.efi", esp / "EFI/BOOT/BOOTX64.EFI")
    vars_file = work / "vars.fd"
    shutil.copyfile(seed_vars, vars_file)
    serial = work / "serial.sock"
    debug = work / "debug.log"
    command = [qemu, "-machine", f"{machine},accel=tcg", "-smp", "1", "-m", "128M",
               "-nodefaults", "-no-reboot", "-display", "none", "-monitor", "none", "-net", "none",
               "-serial", f"unix:{serial},server=on,wait=off", "-debugcon", f"file:{debug}",
               "-drive", f"if=pflash,format=raw,readonly=on,file={code}",
               "-drive", f"if=pflash,format=raw,file={vars_file}",
               "-drive", f"format=raw,file=fat:rw:{esp}",
               "-device", "isa-debug-exit,iobase=0xf4,iosize=4"]
    log = work / "qemu.log"
    with log.open("wb") as output, subprocess.Popen(command, stdout=output, stderr=output) as process:
        try:
            wait_marker(process, debug, b"R")
            with socket.socket(socket.AF_UNIX) as console:
                console.connect(str(serial))
                console.sendall(bytes([byte]))
                wait_marker(process, debug, b"T")
                serial_data, exit_value = observe(process, console, entry == "masked")
            trace = debug.read_bytes()
            if trace != (b"SRT" if entry == "masked" else b"SRT\x20"):
                raise RuntimeError(f"unexpected firmware, serial and timer trace: {trace!r}")
            vector = "none" if entry == "masked" else str(trace[3])
            serial_line = f"serial {serial_data.hex()}" if serial_data else "serial"
            return f"{serial_line}\nvector {vector}\nretries {trace.count(b'S')}\nexit {exit_value}\n"
        except Exception as error:
            trace = debug.read_bytes() if debug.exists() else b""
            raise RuntimeError(f"{entry} input {byte}: {error}; debug={trace!r}; {log.read_text()}") from error
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()


def observe(process, console, masked):
    if masked:
        console.settimeout(1)
        try:
            data = console.recv(8)
        except TimeoutError:
            if process.poll() is None:
                return b"", "idle"
            raise RuntimeError(f"masked timer exited: {process.returncode}")
        raise RuntimeError(f"masked timer serial became readable: {data!r}")
    console.settimeout(5)
    data = b""
    while chunk := console.recv(8):
        data += chunk
        if len(data) > 1:
            raise RuntimeError(f"unexpected serial bytes: {data.hex()}")
    status = process.wait(timeout=5)
    if status != 65:
        raise RuntimeError(f"one-shot timer QEMU status {status}, expected 65")
    return data, str(status >> 1)


def main():
    compiler = str(Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / "target/velvalia").resolve())
    # A short path keeps the socket within sockaddr_un on Linux.
    with tempfile.TemporaryDirectory(prefix="vva-uefi-") as temporary:
        work = Path(temporary)
        compile_probe(compiler, work)
        for entry, byte, expected in (("main", 0x41, "serial 42\nvector 32\nretries 1\nexit 32\n"),
                                      ("main", 0xff, "serial 00\nvector 32\nretries 1\nexit 32\n"),
                                      ("masked", 0x41, "serial\nvector none\nretries 1\nexit idle\n")):
            execution = work / f"{entry}-{byte}"
            execution.mkdir()
            model = interpreter(compiler, entry, byte)
            native = boot(execution, entry, byte)
            if model != expected or native != expected:
                raise RuntimeError(f"{entry}/{byte:#04x}: model={model!r}, native={native!r}, expected={expected!r}")
            trace = ", ".join(native.splitlines())
            print(f"ok {entry} input {byte:#04x}: {trace}")


if __name__ == "__main__":
    main()
