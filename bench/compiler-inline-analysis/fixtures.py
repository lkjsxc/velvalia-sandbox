"""Generate direct-call graphs and small forwarding controls for compare.vva."""
from pathlib import Path
import sys


HEADER = """velvalia-ir 1
source "calls.vva"
source "callee.vva"
type "()" unit
type "bool" bool
type "i32" int 32 signed
type "i64" int 64 signed
type "usize" int 64 unsigned
type "u8" int 8 unsigned
type "f64" f64
type "&t3" ref shared 3
"""


def function(name, params, types, body, line=1, contract="", mutable=()):
    locals_ = [f'local "v{i}" {ty} {"mut" if i in mutable else "let"}' for i, ty in enumerate(types)]
    code = [f"@{line}:{i} {op}" for i, op in enumerate(body, 1)]
    return "\n".join([f'fn "{name}" {params} 3', *contract.splitlines(), *locals_, *code, "endfn", ""])


def borrow(slot, root):
    # Only one address differs. Size and local types cannot identify a body.
    return function(f"borrow{slot}", 1, [3, 3, 7, 3], [
        "read 1 copy 0", f"borrow 2 shared {root}", "read 3 copy 2 deref",
        "drop 2", "drop 3", "drop 0", "return 1",
    ], 10 + slot)


def invoke(name, callees):
    calls = [f"call {i+1} {callee} {i}" for i, callee in enumerate(callees)]
    return function(name, 0, [3] * (len(calls) + 1), ["int 0 42", *calls, f"return {len(calls)}"], 100)


def identity(name, locals_=2):
    return function(name, 1, [3] * locals_, ["read 1 move 0", "return 1"], 12)


def graphs():
    leaf = identity("leaf")
    mid = function("mid", 1, [3] * 3, ["call 1 0 0", "call 2 1 1", "return 2"], 15)
    add = function("sum2", 2, [3] * 3, ['binary 2 "+" 0 1', "return 2"], 16, mutable=(0, 2))
    # Redefinition, a destination overlapping an argument, then loop entry.
    probe = function("probe", 0, [3] * 11, [
        "int 0 7", "call 1 0 0", "int 0 7", "call 2 1 0", "call 3 0 2",
        "call 4 2 3", "call 5 2 4", "read 2 copy 5", "call 6 3 5 2", "call 6 3 6 1",
        "call 7 4 6", "loop", "call 8 4 7", "break", "end", "read 2 copy 8",
        "call 9 3 8 2", "call 10 1 9", "return 10",
    ], 100)
    for root in (0, 1):
        yield f"forward{root}", [borrow(0, root), borrow(1, 1 - root), mid, add, leaf, probe]

    def recursive(name, target):
        return function(name, 1, [3] * 3, ["call 1 0 0", f"call 2 {target} 1", "return 2"])

    yield "cycles", [leaf, recursive("self", 1), recursive("mutualA", 3),
                     recursive("mutualB", 2), recursive("blocked", 3), invoke("probe", [0, 0])]
    guarded = function("guarded", 1, [3], ["return 0"], 11,
                       "requires @0/11:1 param:0 int:0 binary:>=:0:1")
    multiple = function("multiple", 1, [3, 3, 3, 1], [
        "read 1 copy 0", "int 2 0", 'binary 3 "==" 1 2', "if 3", "return 0",
        "else", "return 0", "end",
    ], 12)
    never = function("never", 1, [3], ['trap "unreachable"'], 13)
    ensured = function("ensured", 1, [3], ["return 0"], 14,
                       "ensures @0/14:1 result int:0 binary:>=:0:1")
    yield "boundary", [guarded, multiple, never, ensured, invoke("unused", [2]), invoke("probe", [0, 1, 3])]
    for name, body in [
        ("overflow", ["int 1 9223372036854775807", 'binary 2 "+" 0 1', "return 2"]),
        ("trap", ['trap "callee fault"', "return 0"]),
    ]:
        fault = function("fault", 1, [3] * 3, body, "1/23")
        yield name, [fault, invoke("probe", [0, 0])]
    yield "nocalls", [invoke("probe", [])]
    yield "limit", [leaf, invoke("probe", [0, 0])]
    # Two deliberately unchecked inputs. Ordinary admission must refuse them.
    yield "invalid", [leaf, invoke("probe", [0, 9])]
    yield "duplicate", [add, function("probe", 0, [3, 3], ["int 0 21", "call 1 0 0 0", "return 1"])]
    yield "local-heavy", [identity("many", 128), invoke("probe", [0] * 512)]
    yield "repeated", [leaf, invoke("probe", [0] * 4096)]
    leaves = [identity(f"f{i}") for i in range(512)]
    yield "distinct", [*leaves, invoke("probe", range(512))]
    chain = [leaf]
    for i in range(1, 129):
        chain.append(function(f"f{i}", 1, [3] * 4, [
            f"call 1 {i-1} 0", "int 2 0", 'binary 3 "+" 1 2', "return 3",
        ]))
    yield "chain", [*chain, invoke("probe", list(range(129)) * 2)]
    callers = [invoke(f"caller{i}", range(128)) for i in range(32)]
    yield "fan", [*leaves[:128], *callers, invoke("probe", range(128))]


def mixed(flip):
    """The reviewed mixed graph. Leaves 0 and 1 share a layout and borrow opposite roots.

    The middle function 3 forwards a caller parameter, so swapping the roots costs one
    more local: it fits at limit 11 only with flip 0 and at 12 with either root.
    """
    header = HEADER.replace('source "calls.vva"\nsource "callee.vva"\n',
                            "".join(f'source "f{i}.vva"\n' for i in range(8)))

    def node(i, params, types, body, contract="", mutable=()):
        locals_ = [f'local "v{k}" {ty} {"mut" if k in mutable else "let"}' for k, ty in enumerate(types)]
        code = [f"@{100 + i}:{k} {op}" for k, op in enumerate(body, 1)]
        return "\n".join([f'fn "f{i}" {params} 3 file {i}', *contract.splitlines(),
                          *locals_, *code, "endfn", ""])

    def leaf(i, root):
        return node(i, 1, [3, 3, 7], ["read 1 copy 0", f"borrow 2 shared {root}", "drop 2", "return 1"],
                    mutable=(0, 1))

    def chain(i, parameter, edges, contract=""):
        body = [] if parameter else ["int 0 42"]
        body += [f"call {k + 1} {f} {k}" for k, f in enumerate(edges)]
        return node(i, int(parameter), [3] * (len(edges) + 1), [*body, f"return {len(edges)}"], contract)

    return header + "".join([
        leaf(0, flip), leaf(1, 1 - flip), chain(2, True, [], "requires @2/1:1 bool:true"),
        chain(3, True, [0, 2, 1]), chain(4, False, [0, 1, 0, 3, 3, 1]),
        chain(5, True, [5, 3, 0, 0]), chain(6, True, [5, 1, 3]), chain(7, False, [0, 1, 0]),
    ])


if __name__ == "__main__":
    output = Path(sys.argv[1])
    output.mkdir(parents=True, exist_ok=False)
    for label, functions in graphs():
        (output / f"{label}.vvair").write_text(HEADER + "".join(functions))
    for flip in (0, 1):
        (output / f"mixed{flip}.vvair").write_text(mixed(flip))
