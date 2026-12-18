"""File bridge for the qualified cc6d82f8 M1 kernel and success PE."""
from hashlib import sha256
from pathlib import Path
from struct import unpack_from
import sys


def require(ok, message):
    if not ok:
        raise SystemExit(f"M1 binding failed at {message}")


def pinned(path, digest):
    data = path.read_bytes()
    require(sha256(data).hexdigest() == digest, f"{path.name} SHA-256")
    return data


work = Path(sys.argv[1])
ir = pinned(work / "kernel.vvair", "085e543d71fc2d65a98dde587cf0e2b2be47025b27d82b42c897df545b70b838")
pe = pinned(work / "success.efi", "f2d0a26c4aef543d7ca72c098a9cce2fbc6a22127ecb7e89a5469a9047dc41ba")
lines = ir.decode().splitlines()
types = [line.split('"')[1] for line in lines if line.startswith("type ")]
functions = [i for i, line in enumerate(lines) if line.startswith("fn ")]
require(lines[2] == 'source "platform/uefi/memory.vva"', "source 1")
require(types[20:24] == ["memory::" + t for t in ("Frame", "FrameProvider", "Child", "Cpu")],
        "type slots 20-23")
require(lines[functions[3]] == 'fn "main" 1 5', "entry 3")
leaves = ["memory", "frame_take", "frame_release", "child_map", "child_unmap",
          "cpu_run", "child_close", "frame_finish"]
for slot, name in enumerate(leaves, 4):
    body = lines[functions[slot]:functions[slot + 1]]
    site = 10 + 4 * (slot - 4)
    require(body[0].startswith(f'fn "memory::{name}" ') and body[0].endswith(" file 1")
            and body[-3] == f'@{site}:5 trap "sealed {name.replace("_", " ") if slot != 4 else "machine memory"}"',
            f"function {slot} at 1:{site}:5")
for wrapper, leaf in [(24, 7), (25, 9), (26, 8)]:
    calls = [int(r.split()[3]) for r in lines[functions[wrapper]:functions[wrapper+1]] if " call " in r]
    require(calls == [leaf], f"wrapper {wrapper} to leaf {leaf}")

header, = unpack_from("<I", pe, 0x3c)
optional, = unpack_from("<H", pe, header + 20)
section = header + 24 + optional
name, size, rva, raw_size, offset = unpack_from("<8sIIII", pe, section)
require((name, size, rva, raw_size, offset) == (b".text\0\0\0", 0x5000, 0x1000, 0x5000, 512),
        "PE .text")


def region(start, end):
    require(rva <= start < end <= rva + size, "text extent")
    return pe[offset + start - rva:offset + end - rva]


for site, dest in [(0x4899, 0x3944), (0x4d36, 0x3a72), (0x4974, 0x3b6e)]:
    opcode, disp = unpack_from("<Bi", region(site, site + 5))
    require(opcode == 0xe8 and site + 5 + disp == dest, f"call at {site:#x}")

# The two variable groups are quoted as bytes. The adjacent fixed groups
# use hex strings so Lean compares the entire block including displacements.
with (work / "M1Input.lean").open("w") as output:
    print("import M1Native\nnamespace M1.Native\ndef actual : Capture := {", file=output)
    for field, start, end in [
        ("mapHead", 0x3944, 0x39fe), ("occupied", 0x39fe, 0x3a04),
        ("mapTail", 0x3a04, 0x3a72), ("unmapHead", 0x3a72, 0x3b27),
        ("retirement", 0x3b27, 0x3b4f), ("unmapTail", 0x3b4f, 0x3b6e),
        ("runHead", 0x3b6e, 0x3c05), ("runTail", 0x3d43, 0x3d6d),
    ]:
        data = region(start, end)
        literal = list(data) if field in ("occupied", "retirement") else f'"{data.hex()}"'
        print(f"  {field} := {literal}", file=output)
    print("}\nend M1.Native", file=output)
print("ok M1 kernel IR, sealed sites, success PE and leaf calls")
