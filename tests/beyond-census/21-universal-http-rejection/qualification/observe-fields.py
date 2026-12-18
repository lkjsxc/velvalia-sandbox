"""GDB replay for the Row 21 mixed owned-field fixture on Linux x86-64."""
from pathlib import Path
import tempfile
import traceback

import gdb


def require(ok, message):
    if not ok:
        raise ValueError(message)


def reg(name):
    return int(gdb.parse_and_eval("$" + name)) % (1 << 64)


def read(p, n):
    return bytes(gdb.selected_inferior().read_memory(p, n))


def word(p):
    return int.from_bytes(read(p, 8), "little")


def descriptor(home):
    return tuple(word(home + i) for i in (0, 8, 16))


def allocation(home):
    p, n, cap = descriptor(home)
    cls = word(p-16)
    require(cls <= 16 and n <= cap <= (16 << cls), "live pooled vector bounds")
    read(p, 16 << cls)  # Presence throughout the class, including padding.
    return p, n, cap, 16 << cls


PREFIX = (b"GET / HTTP/1.1\r\nAuthorization:" + b"A"*65 +
          b"\r\nConnection: keep-alive, CLOSE\r\nX-Desk:d\r\nLast-Event-ID:l\r\nBad")
WIRE = PREFIX + b"/Name: x\r\nHost: local\r\n\r\n"
EXPECTED = [(b"A"*65, 2320), (b"d", 2352), (b"l", 2384)]
active = {}
borrows = completed = appends = 0
copies = []
failures = []


def step(pc):
    global borrows, completed, appends
    if pc == 0x3f93:
        p, n, cap, size = allocation(reg("rbp")-128)
        pair = reg("rdi")
        require((word(pair), word(pair+8)) == (p, n) and n < cap, "initialized caller loan")
        borrows += 1
        if read(p, n) == WIRE:
            require(not active and completed == 0, "unique mixed rejection")
            active.update(p=p, n=n, cap=cap, size=size, rows=[], installs=[], flags=[], owners=set(),
                          appending={}, released=[], ready=False, result=False)
        return
    if not active:
        return
    p, n = active["p"], active["n"]
    require(read(p, n) == WIRE, "caller request changed")
    if "methods" in active:
        require(read(active["methods"], 9) == b"GET, HEAD", "method bytes changed")
    if pc == 0x6865:
        parent = reg("rbp")
        active.update(base=parent-10304, methods=word(reg("rdx")), dest=reg("rdi"))
        require((reg("rsp"),reg("rsi"),reg("rdx"),reg("rdi")) ==
                (parent-368,parent-32,parent-48,parent-272), "wrapper frame")
        require((word(parent-32),word(parent-24),word(parent-40)) == (p,n,9), "caller descriptors")
    elif pc == 0x69e7:
        base = active["base"]
        bp = reg("rbp")
        require(reg("rsp") == base and bp == base+9920 and reg("r13") <= base-8, "guarded entry")
        require(tuple(word(bp-i) for i in (16,8,32,24)) == (p,n,active["methods"],9), "parser copies")
        require(word(base+8) == active["dest"] and word(base+9928) == 0x40686a and
                base+9936 <= active["dest"] and active["dest"]+224 <= word(bp), "output extent")
        active["ready"] = True
    elif pc == 0x7b92:
        bp = reg("rbp")
        lengths = []
        for payload, offset in EXPECTED:
            home = bp-offset
            tag = word(home)
            require(tag in (0,1), "option tag")
            if tag:
                ptr, count, cap, size = allocation(home+8)
                require(read(ptr, count) == payload, "installed prefix")
                require(active["appending"][ptr] == (count,cap,size), "descriptor of appended bytes")
                lengths.append(count)
            else:
                lengths.append(0)
        active["rows"].append(tuple(lengths)+tuple(read(bp-2386, 2)))
    elif pc == 0x4a68:
        home = reg("r8")
        ptr, count, cap, size = allocation(home)
        dst = reg("rdi")
        require(dst == ptr+count and count < cap and (dst < p or p+active["size"] <= dst),
                "append destination inside actual allocation")
        active["appending"][ptr] = (count+1,cap,size)
        appends += 1
    elif pc == 0x1a28:
        src, dst, count = reg("rsi"), reg("rdi"), reg("rdx")
        if src in active["appending"]:
            size = active["appending"][src][2]
            require(count == size and src != dst and word(dst-16) <= 16 and count <= 16 << word(dst-16),
                    "resize uses actual class extents")
            copies.append(count)
    elif pc in (0x8eae,0x9398,0x9882):
        payload, offset = EXPECTED[len(active["installs"])]
        tag, ptr, count, cap = (reg(s) for s in ("r8","r9","r10","r11"))
        require(tag == 1 and reg("rdi") == reg("rbp")-offset and count == len(payload) and
                read(ptr,count) == payload and active["appending"][ptr][:2] == (count,cap), "option installation")
        active["installs"].append(ptr)
        active["owners"].add(ptr)
    elif pc in (0x9af8,0x9b25):
        active["flags"].append(reg("r9") & 255)
    elif pc == 0x14f85:
        ptr = reg("rdi")
        require(ptr != p, "caller owner released")
        if ptr in active["owners"]:
            active["owners"].remove(ptr)
            active["released"].append(ptr)
    elif pc == 0x81de:
        bp = reg("rbp")
        require(not active["owners"] and word(bp-3648) == 1 and read(bp-3640,2) == (400).to_bytes(2,"little"),
                "error source after cleanup")
    elif pc == 0x686a:
        dst = active["dest"]
        require(word(dst) == 1 and read(dst+8,2) == (400).to_bytes(2,"little"), "copied rejection")
        active["result"] = True
    elif pc == 0x3f98:
        require(reg("rax") == 400 and active["ready"] and active["result"], "caller status")
        require(active["rows"] == [(0,0,0,0,0),(65,0,0,0,0),(65,0,0,1,1),(65,1,0,1,1),(65,1,1,1,1)]
                and active["flags"] == [1,1] and active["released"] == active["installs"][::-1],
                "field execution and reverse releases")
        require(copies == [16,32,64] and appends == 67, "three relocations and all initialized writes")
        print(f"request length {n}, capacity {active['cap']}, mapped payload {active['size']}, "
              f"{appends} append destinations, copies {copies}, 5 field cuts, 3 releases, returned 400")
        completed += 1
        active.clear()


class Point(gdb.Breakpoint):
    def __init__(self, pc):
        super().__init__("*" + hex(0x400000+pc), internal=True)
        self.pc = pc

    def stop(self):
        try:
            step(self.pc)
            return False
        except Exception:
            failures.append(traceback.format_exc())
            return True


for pc in (0x3f93,0x6865,0x69e7,0x7b92,0x4a68,0x1a28,0x8eae,0x9398,0x9882,
           0x9af8,0x9b25,0x14f85,0x81de,0x686a,0x3f98):
    Point(pc)
with tempfile.TemporaryDirectory() as directory:
    output = Path(directory)/"stdout"
    gdb.execute("set disable-randomization off")
    gdb.execute("run > " + str(output))
    if failures:
        raise ValueError(failures[0])
    require(gdb.selected_inferior().pid == 0 and (borrows,completed) == (93,1) and
            output.read_bytes() == b"93,400,400,505\n", "complete family and version precedence")
