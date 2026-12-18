"""Check writes and the cleanup order from the Row 21 native header-loop entry."""

import argparse
from collections import defaultdict, deque
from dataclasses import dataclass, field
import hashlib
import os
from pathlib import Path
import re
import runpy
import shutil
import struct
import subprocess
import tempfile

elf = runpy.run_path(str(Path(__file__).with_name("http-name-status-bytes.py")))
require = elf["require"]

SLOTS = (-2384, -2352, -2320)
# Caller-visible words, relative to parser RBP, including saved RBP and PC.
SAVED = (-9784, -9776, -9768, -9912, 0, 8)
FLAGS = (-2385, -2386)


# Resolve bodies within this checked probe by their guarded entries and source
# locations. The audit below decodes every reached instruction and checks each
# call edge, including generated drops with identical source locations.
class Layout:
    def __init__(self, audit):
        rx = audit.data[:audit.limit]
        def relative(end):
            return end + struct.unpack_from("<i", rx, end-4)[0]

        frames = {}
        for match in re.finditer(rb"\x49\x89\xe3\xb8", rx):
            pc = match.start()
            if rx[pc+69:pc+73] != bytes.fromhex("554889e5"):
                continue
            require(rx[pc+8:pc+26] == bytes.fromhex("4929c30f821e0000004d39eb0f832b000000")
                    and rx[pc+26:pc+34] == bytes.fromhex("488d0505000000e9")
                    and rx[pc+38:pc+49] == bytes.fromhex("4885c00f851600000041be")
                    and rx[pc+53:pc+55] == bytes.fromhex("41bf")
                    and rx[pc+59:pc+65] == bytes.fromhex("b808000000e9"), "unexpected guarded entry")
            frames[pc] = tuple(struct.unpack_from("<I", rx, pc+k)[0] for k in (4, 49, 55))
        pcs = list(frames)
        require(len(pcs) > 1 and all(relative(p+38) == relative(pcs[0]+38)
                    and relative(p+69) == relative(pcs[0]+69) for p in pcs), "guard destinations")
        self.grow, self.trap = relative(pcs[0]+38), relative(pcs[0]+69)
        ends = dict(zip(pcs, pcs[1:] + [len(rx.rstrip(b"\0"))]))

        def entry(size, line, file, length=None, *, pair=None):
            found = [p for p in pcs if frames[p] == (size+16, line, file)
                     and (length is None or ends[p]-p == length)]
            require(len(found) == (1 if pair is None else 2),
                    f"ambiguous guard for {size} bytes at {file}:{line}")
            return found[pair or 0]

        self.probe = entry(848, 13, 0)
        self.status = entry(368, 5, 0)
        self.parser = entry(9920, 407, 1)
        self.vector = entry(208, 339, 8)
        self.string_drop = entry(48, 1, 0, 107, pair=0)
        self.vector_drop = entry(48, 1, 0, 123)
        self.drop = entry(48, 1, 0, 160, pair=0)
        self.other_drop = entry(48, 1, 0, 107, pair=1)
        self.convert = entry(288, 275, 1)
        self.value = entry(480, 88, 1)
        self.release = entry(144, 122, 53)
        self.resize = entry(240, 144, 53)
        self.allocate = entry(144, 169, 53)
        self.primitive = entry(0, 1, 0, 133) - 26
        self.primitives = ((self.vector, ends[self.vector]), (self.trap, self.trap+30),
                           (self.grow, pcs[0]), (self.primitive, self.allocate))
        self.result_width = {
            entry(608, 365, 1): 40, self.value: 40, entry(384, 58, 1): 16, entry(304, 161, 1): 16,
            self.vector: 24, entry(304, 20, 9): 32, self.convert: 32, entry(464, 112, 1): 32,
            entry(416, 140, 1): 16,
        }
        entries = [
            *self.result_width, self.string_drop, self.vector_drop, self.parser, entry(128, 258, 8),
            entry(96, 81, 52, pair=0), entry(96, 81, 52, pair=1), self.drop, entry(208, 22, 1),
            entry(96, 35, 1), entry(144, 129, 1), entry(240, 191, 1), entry(160, 39, 36),
            entry(96, 171, 52), self.other_drop, entry(96, 15, 1), entry(96, 55, 1),
            entry(144, 102, 1), self.allocate, entry(96, 213, 53),
        ]
        self.bodies = {p: ends[p] for p in entries}
        require(len(self.bodies) == 28, "body identity collision")

        def call(source, target, count=1):
            code = audit.decode(source, ends[source])
            matches = [p for p, insn in code.items() if insn == ("call", [hex(target)])]
            require(len(matches) == count and all(rx[p] == 0xe8 for p in matches), "direct callers")
            return matches[0]

        self.probe_call = call(self.probe, self.status, 4)
        self.status_call = call(self.status, self.parser)
        self.status_return = 0x400000 + self.status_call + 5
        # Allocator state is materialized with a RIP-relative LEA in the
        # memory primitive. The slow guard has a separate LEA into RX.
        addresses = [relative(m.end()) for m in re.compile(rb"\x48\x8d\x05....", re.S)
                     .finditer(rx, self.primitive, self.allocate) if relative(m.end()) >= audit.limit]
        require(len(addresses) == 1, "allocator state origin")
        self.allocator, = addresses

        self.start = self.parser + 0x1191
        self.end = self.parser + 0x3239
        self.flag_writes = {self.parser + k: v for k, v in {
            0x11fa: -2385, 0x120b: -2386, 0x31be: -2385, 0x31eb: -2386,
        }.items()}
        self.copies = {self.parser + k: v for k, v in {
            0x1357: -2728, 0x1509: -3024, 0x16e3: -3376, 0x18a4: -3648,
            0x1a13: -3928, 0x1bc7: -4224, 0x1d46: -4504, 0x1ead: -4776,
            0x21b2: -5152, 0x24a5: -5480, 0x269c: -5792, 0x298f: -6120,
            0x2b86: -6432, 0x2e79: -6760, 0x30f7: -7096,
        }.items()}


WIDTH = {"BYTE": 1, "WORD": 2, "DWORD": 4, "QWORD": 8, "XMMWORD": 16}
MEM = re.compile(r"\[(\w+)([+-]0x[0-9a-f]+)?\]")
BRANCH = {"jmp", "ja", "jae", "jb", "jbe", "je", "jne"}
SAVED_REGS = ("rbx", "r12", "r14", "r15")
VOLATILE = ("rax", "rcx", "rdx", "rdi", "rsi", "r8", "r9", "r10", "r11", "df")
REGS = {}
for names in ("rax eax ax al ah", "rbx ebx bx bl bh", "rcx ecx cx cl ch",
              "rdx edx dx dl dh", "rsi esi si sil", "rdi edi di dil",
              "rbp ebp bp bpl", "rsp esp sp spl"):
    aliases = names.split()
    REGS.update(dict.fromkeys(aliases, aliases[0]))
for i in range(8, 16):
    REGS.update({f"r{i}{suffix}": f"r{i}" for suffix in ("", "d", "w", "b")})


def separate(a, n, b, w):
    return a + n <= b or b + w <= a


def address(arg, state):
    match = MEM.fullmatch(arg)
    if match:
        return plus(state.get(match[1]), int(match[2] or "0", 0))


def plus(value, offset):
    if value is not None:
        base, old = value
        return base, old + offset


def immediate(arg):
    return int(arg, 16) if arg.startswith("0x") else None


def read(arg, state):
    if arg in state:
        return state[arg]
    if arg == "ax":
        reg = state.get("rax")
        if reg and reg[0] == "lit":
            return "lit", reg[1] & 0xffff
    literal = immediate(arg)
    if literal is not None:
        return "lit", literal
    if arg.startswith(("QWORD PTR ", "WORD PTR ")):
        addr = address(arg.split()[-1], state)
        if addr and addr[0] == "frame":
            return state.get(addr[1] if arg.startswith("QWORD") else ("word", addr[1]))


@dataclass
class Effects:
    # Only writes through the hidden first argument escape a helper frame.
    output: set = field(default_factory=set)
    calls: dict = field(default_factory=dict)
    writes: dict = field(default_factory=dict)
    cuts: set = field(default_factory=set)


def frame_size(a, fn, code, pcs):
    size = immediate(code[fn+3][1][1])
    guard = [
        ("mov", ["r11", "rsp"]), ("mov", ["eax", hex(size)]), ("sub", ["r11", "rax"]),
        ("jb", [hex(fn+47)]), ("cmp", ["r11", "r13"]), ("jae", [hex(fn+69)]),
        ("lea", ["rax", "[rip+0x5]"]), ("jmp", [hex(a.grow)]), ("test", ["rax", "rax"]),
        ("jne", [hex(fn+69)]),
    ]
    require([code[p] for p in pcs[:10]] == guard and pcs[8] == pcs[7]+5 == fn+38
            and pcs[10] == fn+47, "guard continuation")
    for p, reg in zip(pcs[10:12], ("r14d", "r15d")):
        op, args = code[p]
        require(op == "mov" and len(args) == 2 and args[0] == reg
                and immediate(args[1]) is not None, "guard trap location")
    require(code[pcs[12]] == ("mov", ["eax", "0x8"])
            and code[pcs[13]] == ("jmp", [hex(a.trap)]), "guard trap")
    frame = size - 16
    require(frame > 0 and pcs[14] == fn+69 and [code[p] for p in pcs[14:18]] == [
        ("push", ["rbp"]), ("mov", ["rbp", "rsp"]), ("mov", ["eax", hex(frame)]),
        ("sub", ["rsp", "rax"]),
    ], "guard/frame size")
    return frame


class Audit:
    def __init__(self, path, name_status):
        self.data = path.read_bytes()
        self.path = path
        self.name_status = name_status
        self.first, self.limit, bias = elf["executable_segment"](self.data)
        # The three program headers are the entire mapping. Adjacent, aligned
        # loads prevent both virtual and file aliases after page rounding.
        phoff, = struct.unpack_from("<Q", self.data, 32)
        _, count = struct.unpack_from("<HH", self.data, 54)
        require(count == 3 and self.first == 0 and bias == 0x400000
                and self.limit % 4096 == 0, "unexpected image layout")
        rx, rw, stack = [struct.unpack_from("<IIQQQQQQ", self.data, phoff + 56*i)
                         for i in range(count)]
        require(rx == (1, 5, 0, bias, bias, self.limit, self.limit, 4096)
                and rw == (1, 6, self.limit, bias+self.limit, bias+self.limit, rw[5], rw[5], 4096)
                and 0 < rw[5] <= 2**64-bias-self.limit
                and stack == (0x6474e551, 6, 0, 0, 0, 0, 0, 16), "unexpected load or stack")
        self.layout = Layout(self)
        self.checked = {}
        self.active = set()

    def decode(self, lo, hi):
        require(self.first <= lo < hi <= self.limit, "function outside RX bytes")
        listing = subprocess.check_output([
            "objdump", "-D", "-z", "-b", "binary", "-m", "i386:x86-64", "-Mintel",
            "--no-show-raw-insn", "--start-address=" + hex(lo), "--stop-address=" + hex(hi),
            self.path,
        ], text=True)
        code = {}
        for line in listing.splitlines():
            row = re.match(r"\s*([0-9a-f]+):\s+(\S+)\s*(.*)", line)
            if row:
                args = row[3].split("#")[0].strip()
                code[int(row[1], 16)] = (row[2], args.split(",") if args else [])
        require(lo in code, "missing function entry")
        return code

    def check_primitives(self):
        a = self.layout
        require(all(self.first <= lo < hi <= self.limit for lo, hi in a.primitives),
                "runtime outside executable segment")
        linked = b"".join(self.data[lo:hi] for lo, hi in a.primitives)
        require(hashlib.sha256(linked).hexdigest() ==
                "fc354e51ab279628960e5eaeadc320faf25913afbd9c131f79aa177da7a76531",
                "vector append or linked runtime differs from qualified bytes")

    def function(self, fn):
        a = self.layout
        if fn in self.checked:
            return self.checked[fn]
        require(fn in a.bodies and fn not in self.active, f"unknown or recursive call {fn:#x}")
        self.active.add(fn)
        code = self.decode(fn, a.bodies[fn])
        pcs = list(code)
        fall = dict(zip(pcs, pcs[1:] + [a.bodies[fn]]))
        # Check both guard continuations before treating the function as having
        # a stable frame. The slow guard returns to the test through RAX.
        frame = frame_size(a, fn, code, pcs)
        if fn == a.drop:
            # None and other tags reach the epilogue. Only Some (1) drops
            # the String stored at offset eight of this exact Option.
            expected = [
                "mov QWORD PTR [rbp-0x8],rdi", "mov rdi,QWORD PTR [rbp-0x8]",
                "mov rax,QWORD PTR [rdi]", "mov ecx,0x0", "cmp rax,rcx",
                f"jne {a.drop+0x6f:#x}", f"jmp {a.drop+0x96:#x}", "mov rdi,QWORD PTR [rbp-0x8]",
                "mov rax,QWORD PTR [rdi]", "mov ecx,0x1", "cmp rax,rcx",
                f"jne {a.drop+0x96:#x}", "mov rdi,QWORD PTR [rbp-0x8]", "lea rdi,[rdi+0x8]",
                f"call {a.string_drop:#x}", f"jmp {a.drop+0x96:#x}", "mov eax,0x0",
            ]
            require((pcs[25], pcs[34]) == (a.drop+0x6f, a.drop+0x96)
                    and [op + " " + ",".join(args) for op, args in
                     (code[p] for p in pcs[18:-3])] == expected, "option tag dispatch")
        entry = a.start if fn == a.parser else pcs[18]
        initial = {"rbp": ("frame", 0)}
        if fn != a.parser:
            initial.update({r: (r, 0) for r in (*SAVED_REGS, "rdi")})
        else:
            require(frame == 9920, "parser frame size")
            for pc, (op, args) in code.items():
                if op in BRANCH and not a.start <= pc < a.end:
                    require(not a.start < int(args[0], 16) < a.end, "external edge into header loop")
        effects = Effects()
        preds = defaultdict(set)
        states = {entry: initial}
        pending = deque([entry])

        def step(pc, incoming):
            state = incoming.copy()
            op, args = code[pc]
            dst = args[0] if args else ""
            src = args[1] if len(args) == 2 else ""
            after = fall[pc]

            def store(addr, n, value=None, via_call=False):
                require(addr is not None, f"unresolved write at {pc:#x}")
                origin, off = addr
                if origin == "rdi" and fn != a.parser:
                    require(0 <= off and off+n <= 224, "out-of-range aggregate return")
                    effects.output.add((off, n))
                    return
                require(origin == "frame" and -frame <= off and off+n <= 0,
                        f"write outside local frame at {pc:#x}")
                if fn == a.parser:
                    require(all(separate(off, n, x, 8) for x in SAVED), "saved word overwritten")
                    if pc in a.flag_writes and not via_call:
                        require((off, n) == (a.flag_writes[pc], 1), "flag store width or address")
                    else:
                        require(all(separate(off, n, x, 1) for x in FLAGS), "flag overwritten")
                    if via_call:
                        require(all(separate(off, n, x, 32) for x in SLOTS), "owner overwritten")
                    effects.writes.setdefault(pc, set()).add((off, n))
                    for base in a.copies.values():
                        if not separate(off, n, base+8, 2):
                            key = ("payload", base)
                            state.pop(key, None)
                            if not via_call and (off, n) == (base+8, 2) and args == ["WORD PTR [rdi]", "ax"]:
                                state[key] = ("store", pc)
                for key in list(state):
                    if isinstance(key, int) and not separate(off, n, key, 8):
                        del state[key]
                    elif isinstance(key, tuple) and key[0] == "word" and not separate(off, n, key[1], 2):
                        del state[key]
                if n == 8 and value is not None:
                    state[off] = value
                if n == 2 and value is not None:
                    state["word", off] = value

            if fn == a.parser and pc in a.copies:
                require((op, args) == ("mov", ["rdi", "QWORD PTR [rbp-0x26b8]"])
                        and code[after] == ("lea", ["rsi", f"[rbp-{hex(-a.copies[pc])}]"]),
                        "result copy operands")
                require(state.get(a.copies[pc]) == ("lit", 1) and ("payload", a.copies[pc]) in state,
                        "error tag or payload missing on incoming path")
                if pc == a.parser+0x18a4:
                    require(state.get(("word", a.copies[pc]+8)) == ("lit", self.name_status),
                            "invalid-name status spill or payload")
                effects.cuts.add(pc)
                return [], state
            if op in BRANCH:
                target = int(dst, 16)
                return ([target] if op == "jmp" else [after, target]), state
            if op == "call":
                target = int(dst, 16)
                effects.calls[pc] = (target, state.get("rdi"))
                if target in (a.resize, a.release, a.primitive):
                    require((pc, target) in {(a.vector+0x1d4, a.resize), (a.vector_drop+0x6c, a.release)} or
                            (fn == a.allocate and target == a.primitive), "unexpected primitive call")
                else:
                    child = self.function(target)
                    for off, n in child.output:
                        store(plus(incoming.get("rdi"), off), n, via_call=True)
                if fn == a.drop and target == a.string_drop:
                    require(state.get("rdi") == ("rdi", 8), "option payload projection")
                if fn in (a.string_drop, a.other_drop) and target == a.vector_drop:
                    require(state.get("rdi") == ("rdi", 0), "descriptor projection")
                if target == a.release:
                    require(state.get("rdi") == ("descriptor word", 0), "release pointer origin")
                for register in VOLATILE:
                    state.pop(register, None)
            elif op == "mov" and args == ["rsp", "rbp"]:
                require(fn != a.parser and code[after] == ("pop", ["rbp"])
                        and code[fall[after]] == ("ret", [])
                        and fall[fall[after]] == a.bodies[fn], "unexpected epilogue")
                require(all(state.get(r) == (r, 0) for r in SAVED_REGS), "callee-save restore")
                effects.cuts.add(pc)
                return [], state
            elif op in ("cmp", "test"):
                pass
            elif op in ("cld", "std"):
                state["df"] = ("lit", int(op == "std"))
            elif op == "rep":
                require(args == ["movs BYTE PTR es:[rdi]", "BYTE PTR ds:[rsi]"], "string operation")
                count, direction = state.get("rcx"), state.get("df")
                require(count and count[0] == "lit" and direction and 0 < count[1] <= 224,
                        "unresolved string copy")
                store(plus(state.get("rdi"), (1-count[1]) * direction[1]), count[1])
                for r in ("rsi", "rdi", "rcx"):
                    state.pop(r, None)
            elif " PTR " in dst:
                width, operand = dst.split(" PTR ")
                require(op in ("mov", "movdqu") and width in WIDTH, "unexpected memory instruction")
                if pc == a.vector+0x202:
                    # The joined byte-vector resize/push contract supplies the
                    # exclusive heap byte for this one dynamic destination.
                    require(fn == a.vector and (op, args) == ("mov", ["BYTE PTR [rdi]", "al"]),
                            "vector byte store")
                else:
                    store(address(operand, state), WIDTH[width], read(src, state))
            elif op == "movdqu" and re.fullmatch(r"xmm[0-9]+", dst):
                pass  # XMM contents are never used to resolve a write address.
            elif op == "mul" and len(args) == 1:
                state.pop("rax", None)
                state.pop("rdx", None)
            else:
                reg = REGS.get(dst)
                require(reg and reg not in ("rsp", "rbp", "r13"), f"unexpected destination at {pc:#x}")
                value = None
                if op in ("mov", "movabs") or (op == "movzx" and src.startswith("WORD PTR ")):
                    value = read(src, state)
                    if fn == a.vector_drop and src.startswith("QWORD PTR "):
                        loc = address(src.split()[-1], state)
                        if loc and loc[0] == "rdi":
                            value = ("descriptor word", loc[1])
                elif op == "lea":
                    value = address(src, state)
                elif op in ("add", "sub"):
                    amount = read(src, state)
                    if amount and amount[0] == "lit":
                        value = plus(state.get(dst), amount[1] if op == "add" else -amount[1])
                elif op not in ("movzx", "xor", "or", "imul", "shl", "seta", "setae",
                                "setb", "setbe", "sete", "setne"):
                    raise ValueError(f"unexpected instruction {op} at {pc:#x}")
                require(len(args) == (1 if op.startswith("set") else 2), "unexpected implicit effects")
                if dst != reg and not (dst.startswith("e") and value and value[0] == "lit"):
                    value = None
                if value is None:
                    state.pop(reg, None)
                else:
                    state[reg] = value
            return [after], state

        while pending:
            pc = pending.popleft()
            edges, state = step(pc, states[pc])
            for target in edges:
                if target == a.trap or (fn == a.parser and target == a.end):
                    continue
                require(target in code and pcs[18] <= target and
                        (fn != a.parser or a.start <= target < a.end), f"unqualified edge at {pc:#x}")
                preds[target].add(pc)
                if target in states:
                    old = states[target]
                    state_at_join = {k: v for k, v in old.items() if state.get(k) == v}
                    if state_at_join == old:
                        continue
                else:
                    state_at_join = state
                states[target] = state_at_join
                pending.append(target)

        if fn == a.parser:
            require(effects.cuts == set(a.copies), "missing error return")
            drops = {a.parser+0x2552: SLOTS[2], a.parser+0x2a3c: SLOTS[1], a.parser+0x2f26: SLOTS[0]}
            for pc in a.copies:
                # Walk the reached incoming edges, including alternative field
                # paths. Every copy must follow the complete three-drop suffix.
                for slot in reversed(SLOTS):
                    for expected in (("call", [hex(a.drop)]), ("mov", ["rdi", "r10"]),
                                     ("lea", ["r10", f"[rbp-{hex(-slot)}]"])):
                        require(len(preds[pc]) == 1, "cleanup predecessor")
                        pc, = preds[pc]
                        require(code[pc] == expected, "cleanup order or slot")
                        if expected[0] == "call":
                            drops[pc] = slot
            require({p: arg for p, (target, arg) in effects.calls.items() if target == a.drop}
                    == {p: ("frame", off) for p, off in drops.items()}, "option drop argument")
            self.check_returns(a, code, pcs, effects)
        else:
            require(len(effects.cuts) == 1, "missing callee return")
            changed = {i for start, n in effects.output for i in range(start, start+n)}
            require(changed == set(range(a.result_width.get(fn, 0))), f"aggregate return layout at {fn:#x}")
        self.active.remove(fn)
        self.checked[fn] = effects
        return effects

    @staticmethod
    def check_returns(a, code, pcs, effects):
        epilogue = [
            "mov rbx,QWORD PTR [rbp-0x2628]", "mov r14,QWORD PTR [rbp-0x2630]",
            "mov r15,QWORD PTR [rbp-0x2638]", "mov rsp,rbp", "pop rbp", "ret",
        ]
        def instructions(start, count):
            index = pcs.index(start)
            return [f"{op} {','.join(args)}".rstrip() for op, args in
                    (code[p] for p in pcs[index:index+count])]
        require(instructions(a.parser+0x42ff, len(epilogue)) == epilogue, "parser epilogue")
        for pc, base in a.copies.items():
            seq = [
                "mov rdi,QWORD PTR [rbp-0x26b8]", f"lea rsi,[rbp-{hex(-base)}]",
                "cmp rdi,rsi", f"jbe {hex(pc+66)}", "mov rax,rsi", "mov ecx,0xe0",
                "add rax,rcx", "cmp rdi,rax", f"jae {hex(pc+66)}", "add rdi,rcx",
                "add rsi,rcx", "lea rdi,[rdi-0x1]", "lea rsi,[rsi-0x1]", "std",
                "rep movs BYTE PTR es:[rdi],BYTE PTR ds:[rsi]", "cld", f"jmp {hex(pc+74)}",
                "mov ecx,0xe0", "cld", "rep movs BYTE PTR es:[rdi],BYTE PTR ds:[rsi]",
                "mov eax,0x0", f"jmp {a.parser+0x42ff:#x}",
            ]
            index = pcs.index(pc)
            require(instructions(pc, len(seq)) == seq and pcs[index+17] == pc+66
                    and pcs[index+20] == pc+74, "224-byte result transport")
            require(-9920 <= base and base+224 <= 0, "result outside parser frame")
        temporary_drops = set()
        for maker, base, drops in [(a.parser+0x2259, -5224, (a.parser+0x232c, a.parser+0x2432)),
                                  (a.parser+0x2743, -5864, (a.parser+0x2816, a.parser+0x291c)),
                                  (a.parser+0x2c2d, -6504, (a.parser+0x2d00, a.parser+0x2e06))]:
            require(effects.calls[maker] == (a.convert, ("frame", base))
                    and all(effects.calls[p] == (a.string_drop, ("frame", base+8)) for p in drops),
                    "temporary must drop its own returned payload")
            temporary_drops.update(drops)
        require(temporary_drops == {pc for pc, (target, _) in effects.calls.items() if target == a.string_drop},
                "unexpected temporary drop")


def quote(a, effects):
    """Use the same caller-relative origin for direct, return-address and aggregate stores."""
    all_stores = set()
    call_stores = set()
    for pc in effects.calls:
        call_stores.add((pc, 0, 8))
    for pc, writes in effects.writes.items():
        for offset, size in writes:
            row = pc, offset+9928, size
            all_stores.add(row)
            if pc in effects.calls:
                call_stores.add(row)
    all_stores.update(call_stores)
    lines = ["import HttpHeaderFrame", "namespace HeaderFrameSites", "open Vva.HttpRejection.HeaderFrame"]
    # Select PCs by the observed writes to proved frame-relative homes.
    # Shared host errors use the same source home. The two stores to each
    # owner or flag are its initialization and subsequent assignment.
    lines.append(f"abbrev statusReturn : Nat := {a.status_return:#x}")
    def stores_at(offset, width, count):
        hits = sorted(pc for pc, writes in effects.writes.items() if (offset, width) in writes)
        require(len(hits) == count, f"store count at {offset}")
        return hits

    def sites(offset, width, names):
        for name, pc in zip(names, stores_at(offset, width, len(names))):
            lines.append(f"abbrev {name} : Nat := {pc:#x}")

    errors = []
    for offset in a.copies.values():
        tag, = stores_at(offset, 8, 1)
        payload, = stores_at(offset+8, 2, 1)
        require(tag < payload, f"error store order at {offset}")
        errors.append(f"({-offset},{tag:#x},{payload:#x})")
    lines.append("def errorStores : List (Nat × Nat × Nat) := [" + ", ".join(errors) + "]")
    for index, offset in enumerate(reversed(SLOTS)):
        sites(offset, 8, [f"initOwner{index}", f"installOwner{index}"])
    for index, offset in enumerate(FLAGS):
        sites(offset, 1, [f"initFlag{index}", f"writeFlag{index}"])
    headers = ", ".join(f"⟨{off+9928},10⟩" for off in a.copies.values())
    copies = ", ".join(f"(0x{pc:x},{-off})" for pc, off in a.copies.items())
    lines += [f"def headers : List Area := [{headers}]",
              f"def copies : List (Nat × Nat) := [{copies}]",
              "def acrossCalls := saved ++ ownersAndFlags ++ headers"]
    for label, stores, cells in (("body", all_stores, "saved"), ("calls", call_stores, "acrossCalls")):
        rows = sorted(stores)
        parts = []
        for at in range(0, len(rows), 12):
            part = f"{label}{at}"
            parts.append(part)
            literals = ", ".join(f"(0x{pc:x}, ⟨{off},{n}⟩)" for pc, off, n in rows[at:at+12])
            lines += [f"def {part} : List Store := [{literals}]",
                      f"theorem {part}OK : {part}.all (safe {cells}) = true := by decide"]
        lines += [f"def {label} := " + " ++ ".join(parts),
                  f"theorem {label}OK : {label}.all (safe {cells}) = true := by",
                  f"  simp [{label}, " + ", ".join(p+"OK" for p in parts) + "]"]
    lines += ["theorem fits : acrossCalls.all (fun c => decide (c.stop ≤ 9944)) = true := by decide",
              "end HeaderFrameSites", ""]
    return "\n".join(lines)


def controls(a, image, scratch, name_status):
    # Static controls are read as data by objdump. Each rejection identifies
    # the failed semantic check, independently of the full-image identity.
    cases = [
        (a.parser+0x124d, "60f6ffff", "b0f6ffff", "owner overwritten"),
        (a.value+0x676, "f30f7f4f10", "f30f7f4f20", "aggregate return layout"),
        (a.drop+0x76, "b901000000", "b902000000", "option tag dispatch"),
        (a.vector_drop+0x68, "488b7df0", "488b7de8", "release pointer origin"),
        (a.convert+0x336, "488b9d50ffffff", "488b9d58ffffff", "callee-save restore"),
        (a.parser+0x1881, "e81b430000", "e80ee5ffff", "cleanup order or slot"),
        (a.parser+0x23f2, "0f846c000000", "0f848f000000", "cleanup predecessor"),
        (a.parser+0x1844, "0f84b3000000", "0f842d000000", "error tag or payload missing"),
        (a.parser+0x186d, "0fb785a4f2ffff", "0fb785a2f2ffff", "invalid-name status spill or payload"),
        (a.parser+0x18de, "f3a4fc", "f3a4fd", "224-byte result transport"),
    ]
    changed = scratch / "control"
    for pc, old, new, reason in cases:
        old, new = bytes.fromhex(old), bytes.fromhex(new)
        require(len(old) == len(new) and image[pc:pc+len(old)] == old, "control preimage")
        changed.write_bytes(image[:pc] + new + image[pc+len(old):])
        try:
            audit = Audit(changed, name_status)
            audit.check_primitives()
            audit.function(a.parser)
        except ValueError as err:
            require(reason in str(err), f"control at {pc:#x} expected {reason}, got {err}")
        else:
            raise ValueError(f"accepted control at {pc:#x}")
    return len(cases)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("image", type=Path)
    cli.add_argument("--lean", default="lean")
    cli.add_argument("--name-status", type=int, default=400, help="expected invalid-name status")
    cli.add_argument("--emit-sites", type=Path, help="save the kernel-checked site table")
    args = cli.parse_args()
    lean = shutil.which(args.lean)
    if lean is None:
        cli.error(f"cannot find Lean executable {args.lean!r}")
    lean = os.path.abspath(lean)
    source = Path(__file__).with_name("HttpHeaderFrame.lean").resolve()
    image = args.image.read_bytes()
    with tempfile.TemporaryDirectory() as tmp:
        scratch = Path(tmp)
        path = scratch / "image"
        path.write_bytes(image)
        audit = Audit(path, args.name_status)
        a = audit.layout
        audit.check_primitives()
        effects = audit.function(a.parser)
        require(len(effects.calls) == 83 and set(audit.checked) == set(a.bodies), "incomplete call graph")
        sites = quote(a, effects)
        (scratch / source.name).write_bytes(source.read_bytes())
        (scratch / "HeaderFrameSites.lean").write_text(sites)
        for module in ("HttpHeaderFrame", "HeaderFrameSites"):
            subprocess.run([lean, "-DwarningAsError=true", "-o", module+".olean", module+".lean"],
                           check=True, cwd=scratch, env={**os.environ, "LEAN_PATH": tmp})
        n = controls(a, image, scratch, args.name_status)
        if args.emit_sites:
            args.emit_sites.write_text(sites)
    print(f"{hashlib.sha256(image).hexdigest()}  {args.image.name}")
    print(f"{len(effects.calls)} header calls, {len(audit.checked)-1} helper bodies, "
          f"{len(effects.cuts)} ordered cleanups and result copies, name status {args.name_status}, "
          f"{n} refused controls")
    print(f"{hashlib.sha256(sites.encode()).hexdigest()}  HeaderFrameSites.lean")


if __name__ == "__main__":
    main()
