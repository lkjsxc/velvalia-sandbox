"""Tour stops, and the compiler runs that verify every panel at build time.

Each stop is a real program in examples/velvalia_com/tour. The build checks it,
exports its checked IR, builds a native executable from that IR, runs it, runs
the same source on the independent interpreter, and requires identical stdout,
stderr and exit status. Every twin must be refused (or trap) with the stated
code. Nothing here runs on the public server; the site only serves the record.
"""
import os
import subprocess
import tempfile

STOPS = [
    {
        "slug": "capabilities",
        "short": "Capabilities",
        "title": "Effects need capabilities",
        "kicker": "World and Stdout",
        "lead": "A velvalia program has no ambient authority. The entry receives a World, and every effect "
                "flows from a capability derived from it. This program can write to standard output only "
                "because main asked World for an owned Stdout.",
        "points": [
            "The output is exact bytes, including the zero and 0xFF bytes written from a fixed array.",
            "The authority report lists every host operation reachable from the entry, from the checked IR.",
            "Printing from a helper without a capability is refused at check time, with a fix in the message.",
        ],
        "program": "capabilities.vva",
        "fixtures": [
            {"file": "capabilities.refused.vva", "kind": "refuse", "code": "E_CAPABILITY",
             "label": "A helper tries to print without a capability"},
        ],
    },
    {
        "slug": "authority",
        "short": "Authority",
        "title": "Authority ceilings",
        "kicker": "#[authority(...)]",
        "lead": "A function can declare the host operations that it and all of its callees may reach. "
                "The checker proves the bound over the checked IR, including transitive calls and cleanup. "
                "An empty set still allows allocation and computation, but no host operation.",
        "points": [
            "prefix is pure: its empty ceiling is proven, together with its contract.",
            "announce may write to Stdout and nothing else.",
            "Giving announce an empty ceiling is refused, with the call path that exceeds it.",
        ],
        "program": "authority.vva",
        "fixtures": [
            {"file": "authority.refused.vva", "kind": "refuse", "code": "E_AUTHORITY",
             "label": "An empty ceiling on a function that writes"},
        ],
    },
    {
        "slug": "contracts",
        "short": "Contracts",
        "title": "Contracts on signatures",
        "kicker": "#[requires] and #[ensures]",
        "lead": "Preconditions and postconditions are part of a function's checked interface. "
                "Callers must establish the precondition; when the source checker cannot prove it, the call is "
                "refused. Both engines also enforce the contract at run time, so a body that breaks its "
                "postcondition traps at the same place natively and in the interpreter.",
        "points": [
            "The passing program takes a 7-byte prefix of a 17-byte literal.",
            "Asking for 9 bytes of a 6-byte input is refused before any code is emitted.",
            "A body that returns the wrong length traps with R0010 on both engines.",
        ],
        "program": "contracts.vva",
        "fixtures": [
            {"file": "contracts.refused.vva", "kind": "refuse", "code": "E_CONTRACT",
             "label": "A call that cannot meet the precondition"},
            {"file": "contracts.trap.vva", "kind": "trap", "code": "R0010",
             "label": "A body that breaks its postcondition"},
        ],
    },
    {
        "slug": "ownership",
        "short": "Ownership",
        "title": "Ownership and moves",
        "kicker": "Moves, loans and drops",
        "lead": "Values have one owner. Passing a Report by value moves it; borrowing it lends it without "
                "giving it up. The checked IR makes every move, loan and drop explicit, and the independent "
                "IR checker verifies them before native emission.",
        "points": [
            "record takes the report by value and hands it back; longest only borrows it.",
            "In the IR, each loan is a borrow instruction and each scope exit is an explicit drop.",
            "Reading a report after moving it away is refused at the exact field use.",
        ],
        "program": "ownership.vva",
        "fixtures": [
            {"file": "ownership.refused.vva", "kind": "refuse", "code": "E_MOVE",
             "label": "Reading a value after it moved"},
        ],
    },
    {
        "slug": "overflow",
        "short": "Overflow",
        "title": "Overflow, found at the call",
        "kicker": "Exact integer facts",
        "lead": "Arithmetic overflow traps at run time on both engines. When a direct call's integer "
                "arguments are known exactly, source checking goes further: it evaluates the callee's "
                "checked arithmetic and refuses the call that would overflow, naming the operation.",
        "points": [
            "100 + 55 fits in u8; checked_add handles the case that does not.",
            "add(200, 100) is refused at the call, with the overflowing operation in add's body.",
        ],
        "program": "overflow.vva",
        "fixtures": [
            {"file": "overflow.refused.vva", "kind": "refuse", "code": "E_OVERFLOW",
             "label": "A call whose exact arguments overflow"},
        ],
    },
    {
        "slug": "arenas",
        "short": "Arenas",
        "title": "Branded arena handles",
        "kicker": "std::arena",
        "lead": "Long-lived graphs use arenas with generational handles. Every arena is a brand, and the "
                "compiler infers which arena issued each handle without annotations. A removed handle is "
                "detected at run time; a handle from the wrong arena is refused at check time.",
        "points": [
            "Removing a step invalidates its handle: contains reports false.",
            "Using a handle from draft with plan is refused, naming both creation sites.",
        ],
        "program": "arenas.vva",
        "fixtures": [
            {"file": "arenas.refused.vva", "kind": "refuse", "code": "E_BRAND",
             "label": "A handle carried into another arena"},
        ],
    },
    {
        "slug": "checked-ir",
        "short": "Checked IR",
        "title": "The checked IR is the boundary",
        "kicker": "Producers are untrusted",
        "lead": "Everything before the checked IR is an untrusted producer, including the compiler's own "
                "elaboration. The IR checker is independent of elaboration, and native emission assumes only "
                "checked IR. Change one operand in exported IR and the checker refuses it on its own.",
        "points": [
            "This is the IR of the first stop, exported with velvalia ir.",
            "The edited copy borrows local 13, the temporary array already moved into bytes.",
            "velvalia check on the .vvair file refuses it: no source is involved.",
        ],
        "program": "capabilities.vva",
        "fixtures": [],
        "ir_edit": {
            "from": "@5:15 slice-borrow 16 shared 14",
            "to": "@5:15 slice-borrow 16 shared 13",
            "file": "capabilities.edited.vvair",
            "code": "E_MOVE",
            "label": "One operand changed in the exported IR",
        },
    },
]

TIMEOUT = 60


class TourError(Exception):
    pass


def run(command, cwd):
    completed = subprocess.run(command, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=TIMEOUT)
    return completed.returncode, completed.stdout, completed.stderr


def diagnostics(stdout, stderr):
    """Human diagnostic lines; the machine-readable item report is omitted."""
    text = (stdout + stderr).decode("utf-8")
    return "\n".join(line for line in text.split("\n") if line and not line.startswith("VELVALIA_ITEMS "))


def verify(compiler, tour_dir):
    compiler = os.path.abspath(compiler)
    results = []
    with tempfile.TemporaryDirectory(prefix="velvalia-com-tour.") as work:
        for stop in STOPS:
            results.append(verify_stop(compiler, tour_dir, work, stop))
    return results


def verify_stop(compiler, tour_dir, work, stop):
    program = stop["program"]
    name = program[:-4]
    status, out, err = run([compiler, "check", program], tour_dir)
    if status != 0 or out or err:
        raise TourError(f"{program}: check failed: {diagnostics(out, err)}")
    ir_path = os.path.join(work, f"{stop['slug']}.vvair")
    status, out, err = run([compiler, "ir", program, "-o", ir_path], tour_dir)
    if status != 0:
        raise TourError(f"{program}: ir export failed: {diagnostics(out, err)}")
    with open(ir_path, encoding="utf-8") as handle:
        ir_text = handle.read()
    executable = os.path.join(work, stop["slug"])
    status, out, err = run([compiler, "build", ir_path, "-o", executable], tour_dir)
    if status != 0:
        raise TourError(f"{program}: native build from IR failed: {diagnostics(out, err)}")
    native = run([executable], tour_dir)
    interpreted = run([compiler, "run", program, "--engine", "interpreter"], tour_dir)
    if native != interpreted:
        raise TourError(f"{program}: native and interpreter outcomes differ: {native!r} != {interpreted!r}")
    if native[0] != 0:
        raise TourError(f"{program}: exited with status {native[0]}")
    status, out, err = run([compiler, "authority", program], tour_dir)
    if status != 0:
        raise TourError(f"{program}: authority report failed: {diagnostics(out, err)}")
    authority = out.decode("utf-8")
    with open(os.path.join(tour_dir, program), encoding="utf-8") as handle:
        source = handle.read()
    record = {
        "stop": stop, "name": name, "source": source, "ir": ir_text, "stdout": native[1],
        "stderr": native[2], "status": native[0], "authority": authority, "fixtures": [],
    }
    for fixture in stop["fixtures"]:
        record["fixtures"].append(verify_fixture(compiler, tour_dir, work, fixture))
    edit = stop.get("ir_edit")
    if edit:
        if ir_text.count(edit["from"] + "\n") != 1:
            raise TourError(f"{program}: IR edit anchor must occur exactly once")
        edited = ir_text.replace(edit["from"] + "\n", edit["to"] + "\n")
        edit_dir = os.path.join(work, "edit")
        os.makedirs(edit_dir, exist_ok=True)
        with open(os.path.join(edit_dir, edit["file"]), "w", encoding="utf-8") as handle:
            handle.write(edited)
        status, out, err = run([compiler, "check", edit["file"]], edit_dir)
        message = diagnostics(out, err)
        first = message.split("\n", 1)[0]
        if status == 0 or f": {edit['code']} " not in first:
            raise TourError(f"{edit['file']}: expected refusal {edit['code']}, got {status}: {message}")
        line = ir_text[: ir_text.index(edit["from"] + "\n")].count("\n") + 1
        record["edit"] = {"edit": edit, "message": message, "line": line}
    return record


def verify_fixture(compiler, tour_dir, work, fixture):
    path = fixture["file"]
    with open(os.path.join(tour_dir, path), encoding="utf-8") as handle:
        source = handle.read()
    if fixture["kind"] == "refuse":
        status, out, err = run([compiler, "check", path], tour_dir)
        message = diagnostics(out, err)
        first = message.split("\n", 1)[0]
        if status == 0 or f": {fixture['code']} " not in first:
            raise TourError(f"{path}: expected refusal {fixture['code']}, got {status}: {message}")
        interpreted = run([compiler, "run", path, "--engine", "interpreter"], tour_dir)
        if interpreted[0] == 0 or diagnostics(interpreted[1], interpreted[2]) != message:
            raise TourError(f"{path}: interpreter route did not refuse identically")
        return {"fixture": fixture, "source": source, "message": message, "command": f"velvalia check {path}"}
    executable = os.path.join(work, path[:-4])
    status, out, err = run([compiler, "build", path, "-o", executable], tour_dir)
    if status != 0:
        raise TourError(f"{path}: build failed: {diagnostics(out, err)}")
    native = run([executable], tour_dir)
    interpreted = run([compiler, "run", path, "--engine", "interpreter"], tour_dir)
    if native != interpreted:
        raise TourError(f"{path}: native and interpreter traps differ: {native!r} != {interpreted!r}")
    message = diagnostics(native[1], native[2])
    if native[0] == 0 or f" {fixture['code']} " not in message:
        raise TourError(f"{path}: expected trap {fixture['code']}, got {native!r}")
    return {"fixture": fixture, "source": source, "message": message, "status": native[0],
            "command": f"velvalia build {path} -o {path[:-4]} && ./{path[:-4]}"}
