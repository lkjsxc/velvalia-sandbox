"""Bind both borrowed arguments at probe -> status -> parse_with_methods."""
import argparse
from pathlib import Path
import re
import runpy
import struct
import tempfile

header = runpy.run_path(str(Path(__file__).with_name("http-header-frame.py")))
require = header["require"]
METHODS = b"GET, HEAD"


def checked_ir(path):
    text = path.read_text()
    require(text.startswith("velvalia-ir 1\n"), "IR version")
    functions = re.split(r'^fn ', text, flags=re.M)[1:]
    status, probe, parser = (functions[i] for i in (0, 1, 24))
    require(status.startswith('"status" 1 9\n') and probe.startswith('"probe" 1 0\n')
            and parser.startswith('"http_protocol::parse_with_methods" 2 41 file 1\n'), "function identities")
    def operations(body, needle):
        lines = [line.split(" ", 1)[1] for line in body.splitlines() if line.startswith("@")]
        return sum(lines[i:i+len(needle)] == needle for i in range(len(lines))) == 1
    require(operations(probe, ["borrow 58 shared 38", "slice-borrow 59 shared 58 deref",
                               "drop 58", "call 60 0 59"]), "shared vector borrow")
    require(operations(status, ["read 1 copy 0", f'text 2 "{METHODS.hex()}"', "call 3 24 1 2"]),
            "parser arguments")


def binding(path):
    audit = header["Audit"](path, 400)
    a = audit.layout
    # Use offsets from the eventual parser stack bottom. Stack words are
    # symbolic except for pointers into these frames and constants in the file.
    regs = {"rbx": "bx", "r14": "r14", "r15": "r15"}
    words = {}
    def guard(pc, size):
        code = audit.decode(pc, pc+81)
        require(header["frame_size"](a, pc, code, sorted(code)) == size, "frame reservation")
        return code

    def block(lo, hi, frame, call=None):
        code = audit.decode(lo, hi)
        pcs = list(code)
        def address(arg, next_pc):
            match = header["MEM"].fullmatch(arg)
            require(match is not None, "memory operand")
            base, offset = match.groups()
            return (0x400000 + next_pc if base == "rip" else regs[base]) + int(offset or "0", 0)
        for pc, next_pc in zip(pcs, pcs[1:]+[hi]):
            op, args = code[pc]
            dst = args[0]
            if op == "call":
                require(pc == hi-5 and int(dst, 0) == call, "call destination")
                regs["rsp"] -= 8
                words[regs["rsp"]] = 0x400000 + hi
            elif op == "push" and dst == "rbp":
                regs["rsp"] -= 8
                words[regs["rsp"]] = regs["rbp"]
            elif op == "sub" and args == ["rsp", "rax"]:
                regs["rsp"] -= regs["rax"]
            elif op == "lea":
                regs[dst] = address(args[1], next_pc)
            elif op == "mov":
                src = args[1]
                if src.startswith("QWORD PTR "):
                    value = words[address(src[10:], next_pc)]
                else:
                    value = int(src, 0) if src.startswith("0x") else regs[src]
                if dst.startswith("QWORD PTR "):
                    loc = address(dst[10:], next_pc)
                    require(frame[0] <= loc and loc+8 <= frame[1], "local store")
                    words[loc] = value
                else:
                    regs["rax" if dst == "eax" else dst] = value
            else:
                raise ValueError(f"unexpected transfer at {pc:x}")

    guard(a.probe, 848)
    probe_bp = 10304 + 16 + 848
    regs.update(rbp=probe_bp, rsp=probe_bp-848)
    vec = probe_bp-128
    words.update({vec: "pointer", vec+8: "length", vec+16: "capacity"})
    block(a.probe_call-80, a.probe_call+5, (regs["rsp"], probe_bp), a.status)
    guard(a.status, 368)
    block(a.status+69, a.status_call+5, (10304-368, 10304), a.parser)
    require((regs["rbp"], regs["rsp"], regs["rdi"], regs["rsi"], regs["rdx"])
            == (10304, 9928, 10032, 10272, 10256), "status caller geometry")
    literal = words[10256] - 0x400000
    phoff, = struct.unpack_from("<Q", audit.data, 32)
    size, = struct.unpack_from("<Q", audit.data, phoff+56+32)
    require(audit.limit <= literal and literal+9 <= audit.limit+size and
            audit.data[literal:literal+9] == METHODS, "file-backed methods")
    require(literal+9 <= a.allocator or a.allocator+536 <= literal, "literal overlaps allocator table")
    require((words[10272], words[10280], words[10264], words[9928])
            == ("pointer", "length", 9, a.status_return), "slice descriptors and return PC")
    code = guard(a.parser, 9920)
    require(code[a.parser+47] == ("mov", ["r14d", "0x197"]) and
            code[a.parser+53] == ("mov", ["r15d", "0x1"]), "parser guard location")
    block(a.parser+69, a.parser+173, (0, 9920))
    require([words[i] for i in (9920,152,144,136,8,24,16,9904,9912,9888,9896)] ==
            [10304,"bx","r14","r15",10032,10272,10256,"pointer","length",words[10256],9],
            "parser saves and copied slices")
    return literal, a


def controls(image, a):
    # Each variant is decoded only. The expected diagnostic singles out a
    # read of the wrong vector word, a different result home or a short view.
    data = image.read_bytes()
    cases = [(a.probe_call-53, 8, 16, "slice descriptors and return PC"),
             (a.status_call-12, 0xf0, 0xe8, "status caller geometry"),
             (a.status_call-23, 9, 8, "slice descriptors and return PC")]
    with tempfile.TemporaryDirectory() as directory:
        out = Path(directory)/"control"
        for offset, old, new, reason in cases:
            require(data[offset] == old, "unexpected control operand")
            out.write_bytes(data[:offset] + bytes([new]) + data[offset+1:])
            try:
                binding(out)
            except ValueError as exc:
                require(str(exc) == reason, f"control at {offset:x} reached {exc}")
            else:
                raise ValueError(f"accepted changed caller at {offset:x}")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("ir", type=Path)
    cli.add_argument("elf", type=Path)
    args = cli.parse_args()
    checked_ir(args.ir)
    literal, a = binding(args.elf)
    controls(args.elf, a)
    print(f"3 caller controls refused, probe {a.probe_call:#x}, status {a.status_call:#x}, return {a.status_return:#x}, methods 0x{literal+0x400000:x}+9, result 10032+224")
