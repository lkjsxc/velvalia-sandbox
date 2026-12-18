"""Change one request-entry obligation at a time in an ordinarily admitted file."""
from pathlib import Path
import subprocess
import sys

ir, ordinal, work, compiler, lean = sys.argv[1:]
parser = int(ordinal)
reader = Path(__file__).with_name("AuditHttpRequestEntry.lean")
rows = Path(ir).read_text().splitlines(keepends=True)
functions = []
for line, row in enumerate(rows):
    if row.startswith("fn "):
        functions.append([])
    elif row.startswith("@"):
        functions[-1].append(line)

call = rows[functions[parser][385]].split()
if len(call) != 6 or call[1] != "call":
    raise ValueError("expected the allowlist call at instruction 385")
allow = int(call[3])
cases = [
    ("flags", "request entry execution", [
        (parser, 382, "assign 190 191", "assign 190 195"),
        (parser, 386, "assign 194 195", "assign 194 191"),
    ]),
    ("initial", "request entry execution", [(parser, 393, "int 202 0", "int 202 1")]),
    ("wire", "request and header operands", [(parser, 22, "read 12 copy 4 field 1", "read 12 copy 4 field 0")]),
    ("method", "request and header operands", [(parser, 383, "read 192 copy 18", "read 192 copy 61")]),
    ("version11", "request and header operands", [(parser, 236, "int 122 0", "int 122 1")]),
    ("version10", "request and header operands", [
        (parser, 227, 'text 117 "485454502f312e30"', 'text 117 "485454502f312e31"'),
    ]),
    ("cursor", "request byte scan frame", [(parser, 205, "read 104 copy 78", "read 104 copy 35")]),
    ("target", "request byte scan paths", [(parser, 175, "int 95 127", "int 95 126")]),
    ("allow", "allowlist instructions", [(allow, 19, "borrow 20 shared 19 deref", "borrow 20 shared 0 deref")]),
]

for name, reason, edits in cases:
    changed = rows.copy()
    for fn, pc, original, replacement in edits:
        line = functions[fn][pc]
        location, instruction = changed[line].rstrip("\n").split(" ", 1)
        if instruction != original or original == replacement:
            raise ValueError(f"{name}: unexpected instruction at {fn}/{pc}: {instruction}")
        changed[line] = f"{location} {replacement}\n"
    path = Path(work) / f"entry-{name}.vvair"
    path.write_text("".join(changed))
    subprocess.run([compiler, "check", path, "--no-store"], check=True)
    audit = subprocess.run([lean, "-DwarningAsError=true", "--run", reader, path, ordinal],
                           capture_output=True, text=True)
    output = audit.stdout + audit.stderr
    (Path(work) / f"entry-{name}.log").write_text(output)
    if audit.returncode != 1 or f"uncaught exception: {reason}" not in output.splitlines():
        raise ValueError(f"{name}: expected {reason!r}, got exit {audit.returncode}: {output}")
    print(f"rejected entry-{name}: {reason}", flush=True)
