"""Optional Linux/x86-64 boundary checks. Run via native-stack-test.sh --debug.

Use a private local specimen. Replay the actual emitted stack operations, vary
only the idle space under its current return word and selected syscall results.
No production entry points, ABI options or stack limits are added for tests.
"""
import gdb
import os
import re

PAGE = 4096
ARGS = "rdi rsi rdx rcx r8 r9 r10".split()
SAVED = "rbx rbp r12 r14 r15".split()
MASK = 2**64 - 1
path = gdb.current_progspace().filename
child = path.endswith("/worker")
profile = path.endswith("/profile")
if not child and not profile:
    with open(path + ".sites") as sites:
        entries = {name: (int(pc, 16), int(amount)) for name, pc, amount in
                   (line.split() for line in sites)}
with open(path, "rb") as elf:
    code = elf.read()
base = int.from_bytes(code[80:88], "little")
code = code[:int.from_bytes(code[96:104], "little")]


def unique(pattern):
    key = bytes.fromhex(pattern)
    assert code.count(key) == 1, pattern
    return base + code.index(key)


switch = unique("498b642430")
grow = unique("49894424384d899424e0000000")
request = unique("4989742448")
trim = unique("4989842498000000")
exhausted = unique("4d8b7424204d8b7c2428b808000000")
# Two five-byte context loads, one immediate and a near jump to p.trap.
assert code[exhausted-base+15:exhausted-base+20] == bytes.fromhex("e900000000")
trap = exhausted + 20
calls = [base + m.start() for m in re.finditer(b"\x0f\x05", code)
         if grow <= base + m.start() < trim]
acquire, wrong_release, enable, last, rollback = calls


def run(command):
    return gdb.execute(command, to_string=True)


def reg(name):
    return int(gdb.parse_and_eval("$" + name)) & MASK


def setreg(name, value):
    run(f"set ${name} = {value & MASK:#x}")


def snapshot(names):
    return {name: reg(name) for name in names}


def read(addr, count):
    return bytes(gdb.selected_inferior().read_memory(addr, count))


def word(addr):
    return int.from_bytes(read(addr, 8), "little")


def stop(pc):
    gdb.Breakpoint(f"*{pc}", temporary=True, internal=True)
    run("continue")
    assert reg("rip") == pc, (hex(reg("rip")), hex(pc))


def maps():
    with open(f"/proc/{gdb.selected_inferior().pid}/maps") as f:
        for row in f:
            extent, prot, *_ = row.split()
            lo, hi = extent.split("-")
            yield int(lo, 16), int(hi, 16), prot


def mapped(lo, hi, prot):
    for start, end, perms in maps():
        if start <= lo < end:
            assert perms == prot, (hex(lo), perms, prot)
            lo = min(end, hi)
            if lo == hi:
                return
    raise AssertionError(f"missing [{lo:#x},{hi:#x}) {prot}")


def check():
    floor = reg("r13")
    top = word(reg("r12") + 48)
    assert 0 < floor < top and not (floor | top) % PAGE
    mapped(floor - PAGE, floor, "---p")
    mapped(floor, top, "rw-p")
    return floor, top


def refuse(pc):
    stop(pc)
    setreg("rax", -12)
    setreg("rip", pc+2)


def start():
    run(f"starti >{path}.out 2>{path}.err")
    stop(request)
    floor, top = check()
    assert top-floor == PAGE
    # Last optional reserve. Refuse it so recursion exercises actual growth.
    setreg("rsi", 2 * PAGE)
    refuse(acquire)
    stop(switch)
    assert check() == (floor, top)
    return floor


def source_location(site):
    unit = path.endswith("/warm")
    filename = "units.vva" if unit and site is None else "main.vva"
    if site is None:
        return filename, 1
    root = os.path.dirname(path)
    with open(os.path.join(root, "source" if unit else "", filename)) as source:
        text = source.read()
    token = {"image_spawn": ".spawn(", "map_readonly": ".map_readonly(",
             "warm": "let frame ="}[site]
    return filename, text.count("\n", 0, text.rindex(token)) + 1


def finish(status=0, site=None):
    run("continue")
    assert reg("_exitcode") == status
    assert os.stat(path + ".out").st_size == 0
    with open(path + ".err") as stream:
        error = stream.read()
    if status == 1:
        filename, line = source_location(site)
        assert error.endswith(f"/{filename}:{line}: R0008 stack exhausted\n"), error
        print(error.strip())
    else:
        assert not error, error


def enter(name, delta, initial, failure=False):
    pc, charge = entries[name]
    stop(pc)
    floor, top = check()
    assert floor < initial
    saved = snapshot(SAVED)
    args = snapshot(ARGS)
    sp = reg("rsp")
    ret = word(sp)
    assert base < ret < base + len(code) and read(ret - 5, 1) == b"\xe8"
    if charge > 8:
        assert ret + int.from_bytes(read(ret-4, 4), "little", signed=True) == pc
    # Move only the incoming return word. Keep all original live bytes intact.
    new = floor + charge + delta
    assert floor <= new < sp and not new % 8
    gdb.selected_inferior().write_memory(new, read(sp, 8))
    setreg("rsp", new)
    if failure:
        stop(request)
        setreg("rsi", PAGE)
        refuse(acquire)
        stop(exhausted)
        assert check() == (floor, top)
        assert snapshot(SAVED) == saved and snapshot(ARGS) == args
        finish(1, name)
        return
    stop(pc + 52)
    after, high = check()
    assert high == top and (after < floor if delta < 0 else after == floor)
    assert snapshot(SAVED) == saved and snapshot(ARGS) == args
    assert reg("rsp") == new and word(new) == ret
    if delta == 0 and name in ("image_spawn", "worker_drop"):
        nested = "ready" if name == "image_spawn" else "terminate"
        child, _ = entries[nested]
        stop(child)
        assert reg("rsp") == floor
        child_regs = snapshot(ARGS + SAVED)
        stop(child+52)
        assert check()[0] < floor and snapshot(ARGS + SAVED) == child_regs
        print(f"{name} -> {nested} gap=0 floor={floor:#x}->{reg('r13'):#x}")
    stop(ret)
    assert snapshot(SAVED) == saved and reg("rsp") == new+8
    assert word(sp) == ret and check()[1] == top
    setreg("rsp", sp+8)
    print(f"{name} gap={new-floor} charge={charge} floor={floor:#x}->{after:#x}")


def helpers():
    for delta in (-8, 0, -24):
        initial = start()
        for name in ("file_open", "open_directory", "map_readonly"):
            enter(name, max(delta, -8) if name != "map_readonly" else delta, initial)
        if path.endswith("/direct"):
            for name in ("image_spawn", "send", "receive", "send_file", "receive_file", "wait", "worker_drop"):
                enter(name, delta, initial)
        finish()
    for name in (["map_readonly", "image_spawn"] if path.endswith("/direct") else ["map_readonly"]):
        enter(name, -24, start(), failure=True)


run("set disable-randomization off")
run("set confirm off")
run("set pagination off")
run("set print thread-events off")


def guard_fault():
    addr = start() - 1
    setreg("rsi", addr)
    setreg("rip", base + code.index(bytes.fromhex("0fb606"), trim - base))
    run("stepi")
    assert reg("_siginfo.si_signo") == 11 and reg("_siginfo.si_code") == 2
    assert reg("_siginfo._sifields._sigfault.si_addr") == addr
    print(f"guard byte {addr:#x} SIGSEGV/SEGV_ACCERR")
    run("kill")


def system_call(number, *args):
    # Use a syscall instruction in this private inferior for mapping probes.
    saved = snapshot(ARGS + ["rax", "r11", "rip"])
    for name, value in zip(ARGS[:3]+["r10", "r8", "r9"], args):
        setreg(name, value)
    setreg("rax", number)
    setreg("rip", acquire)
    run("stepi")
    assert reg("rip") == acquire+2
    result = reg("rax")
    for name, value in saved.items():
        setreg(name, value)
    return result


def absent(low, high):
    assert all(b <= low or a >= high for a, b, _ in maps())


def transactions():
    floor = start()
    top = floor + PAGE
    setreg("rsp", top-64)
    saved = snapshot(ARGS + SAVED)
    guard = floor - PAGE
    assert system_call(9, guard, PAGE, 3, 0x100022, -1, 0) == (-17 & MASK)
    hint = system_call(9, guard, PAGE, 3, 0x22, -1, 0)
    assert 0 < hint < 2**63 and hint != guard
    assert system_call(11, hint, PAGE) == 0
    # An occupied page just below the proposed guard survives all transactions.
    sentinel = guard - 4*PAGE
    assert system_call(9, sentinel, PAGE, 3, 0x100022, -1, 0) == sentinel
    gdb.selected_inferior().write_memory(sentinel, b"retained")
    for needed, failure in [(4, None), (3, acquire), (3, enable), (3, last),
                            (3, wrong_release), (1, None), (3, None), (3, None)]:
        assert check() == (floor, top)
        setreg("rax", switch)
        setreg("r11", floor-needed*PAGE)
        setreg("rip", grow)
        stop(acquire)
        low = guard - needed*PAGE
        assert (reg("rdi"), reg("rsi"), reg("rdx")) == (low, needed*PAGE, 0)
        if failure == acquire:
            setreg("rax", -12)
            setreg("rip", acquire+2)
        elif failure == wrong_release:
            # Simulate a kernel treating the address as a hint. Return a
            # real alternate mapping and require the emitted code to free it.
            other = system_call(9, 0, needed*PAGE, 0, 0x22, -1, 0)
            assert 0 < other < 2**63 and other != low
            setreg("rax", other)
            setreg("rip", acquire+2)
            stop(wrong_release)
            assert (reg("rdi"), reg("rsi")) == (other, needed*PAGE)
        elif failure:
            refuse(failure)
            stop(rollback)
            assert (reg("rdi"), reg("rsi")) == (low, needed*PAGE)
        stop(switch)
        assert snapshot(ARGS + SAVED) == saved
        if failure == wrong_release:
            absent(other, other+needed*PAGE)
        if failure or needed == 4:
            assert not reg("rax") and check() == (floor, top)
        else:
            assert reg("rax") == 1 and check() == (floor-needed*PAGE, top)
            for refuse_trim in (True, False):
                setreg("rax", switch)
                setreg("rip", trim)
                if refuse_trim:
                    refuse(base + code.index(b"\x0f\x05", trim-base))
                stop(switch)
                assert reg("rax") == int(not refuse_trim)
                assert check() == (floor-needed*PAGE if refuse_trim else floor, top)
                for name, value in saved.items():
                    setreg(name, value)
        mapped(sentinel, sentinel+PAGE, "rw-p")
        assert read(sentinel, 8) == b"retained"
        absent(sentinel+PAGE, guard)
        print(f"growth [{low:#x},{guard:#x}) failure={failure} guard={guard:#x} sentinel intact")
    # A required address below the first complete guard cannot be serviced.
    setreg("rax", switch)
    setreg("r11", 0)
    setreg("rip", grow)
    stop(switch)
    assert not reg("rax") and check() == (floor, top)
    run("kill")


def ambiguous():
    initial = start()
    stop(entries["map_readonly"][0])
    floor, top = check()
    assert floor < initial
    setreg("rsp", floor)
    refuse(last)
    refuse(rollback)
    stop(exhausted)
    assert check() == (floor, top)
    finish(1, "map_readonly")


def stale_site():
    # Deliberately leave unrelated terminal coordinates in the helper slots.
    site = (777).to_bytes(8, "little") + (2).to_bytes(8, "little")
    gdb.selected_inferior().write_memory(reg("r12")+32, site)


def static_rollback_refusal():
    # Select the large static frame by its charge and source line.
    _, line = source_location("warm")
    guards = (m.start() for m in re.finditer(bytes.fromhex("4989e3b8"), code))
    pc, = [i for i in guards if int.from_bytes(code[i+4:i+8], "little") >= 2*PAGE
           and code[i+47:i+53] == bytes.fromhex("41be") + line.to_bytes(4, "little")]
    start()
    stop(base+pc)
    floor, top = check()
    saved = snapshot(ARGS + SAVED)
    stale_site()
    gdb.selected_inferior().write_memory(floor, read(reg("rsp"), 8))
    setreg("rsp", floor)
    stop(grow)
    continuation = reg("rax")
    assert continuation == base+pc+38
    refuse(last)
    refuse(rollback)
    stop(continuation)
    assert not reg("rax") and snapshot(ARGS + SAVED) == saved
    assert check() == (floor, top) and reg("rsp") == floor
    finish(1, "warm")


def platform_failure():
    stop(trap)
    assert (reg("rax"), reg("r14"), reg("r15")) == (8, 1, 0)
    finish(126 if child else 1)


def reservation_rollback_refusal():
    run(f"starti >{path}.out 2>{path}.err")
    stop(request)
    assert word(reg("r12")+64) == 0
    stale_site()
    setreg("rsi", 2*PAGE)
    refuse(last)
    refuse(rollback)
    platform_failure()


def trim_release_refusal(primitive, entry):
    initial = start()
    stop(entries["file_open"][0])
    stop(word(reg("rsp")))
    # A completed helper left a real source line in the context. Neither
    # ordinary primitive carries that site into the terminal trim failure.
    stale = word(reg("r12")+32)
    assert stale > 1
    floor, top = check()
    high = reg("rsp") & -PAGE
    assert floor < initial and floor < high < top
    setreg("rip", entry)
    setreg("rdi", PAGE if primitive == "map" else 0)
    setreg("rsi", PAGE)
    setreg("rdx", 2*PAGE)
    refuse(base + code.index(b"\x0f\x05", entry-base))
    stop(trim)
    syscall = base + code.index(bytes.fromhex("b80b0000000f05"), trim-base) + 5
    refuse(syscall)
    assert reg("rdi") == floor-PAGE and reg("rsi") == high-floor
    mapped(high-PAGE, high, "---p")
    assert reg("r13") == floor
    print(f"trim {primitive} stale line={stale}")
    platform_failure()


def bootstrap_refusal():
    run(f"starti >{path}.out 2>{path}.err")
    syscall = base + code.rindex(bytes.fromhex("b80a0000000f05"), 0, switch-base) + 5
    stop(syscall)
    address = reg("rdi")
    assert reg("rsi") == PAGE and reg("rdx") == 3
    mapped(address-PAGE, address+PAGE, "---p")
    setreg("rax", -12)
    setreg("rip", syscall+2)
    stop(exhausted)
    absent(address-PAGE, address+PAGE)
    finish(126 if child else 1)


def profile_growth():
    # Force a sample while a guard needs growth and the interrupted thread
    # still has only a single usable page. The handler must use its own stack.
    run("handle SIGPROF nostop noprint pass")
    floor = start()
    stop(grow)
    assert reg("r11") < floor
    _, top = check()
    sp = reg("rsp")
    continuation = reg("rax")
    handler = unique("4c8b20498b442418b9010000004801c84989442418") - 10
    assert read(handler, 6) == bytes.fromhex("4989d2488d05")
    gdb.Breakpoint(f"*{handler}", temporary=True, internal=True)
    run("signal SIGPROF")
    assert reg("rip") == handler and reg("rdi") == 27
    assert word(reg("rdx")+160) == sp and word(reg("rdx")+168) == grow
    alt = reg("rsp")
    assert not floor-PAGE <= alt < top
    stop(continuation)
    assert reg("rsp") == sp and check()[0] < floor
    print(f"profile growth sp={sp:#x} alt={alt:#x} floor={floor:#x}->{reg('r13'):#x}")
    run("continue")
    assert reg("_exitcode") == 0 and not os.stat(path+".err").st_size


if profile:
    profile_growth()
else:
    bootstrap_refusal()
    reservation_rollback_refusal()
if not child and not profile:
    helpers()
    guard_fault()
    transactions()
    ambiguous()
    static_rollback_refusal()
    trim_release_refusal("map", unique("4989bc2480000000498bb42480000000"))
    trim_release_refusal("remap", unique("4989bc24800000004989b42488000000"))
print("ok emitted native stack boundary checks")
