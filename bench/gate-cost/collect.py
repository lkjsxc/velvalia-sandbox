"""Collect one cold gate from its measured checkout before moving target."""

import csv
import hashlib
import json
import re
import sys
from collections import Counter
from pathlib import Path

if not __debug__:
    sys.exit("Run with Python assertions enabled")
out = Path(sys.argv[1]).resolve()
assert out.name in ("before", "after")
gate = (out / "gate.log").read_text()
assert "status=0" in (out / "time").read_text() and "\nok gate (" in gate and "FAIL " not in gate


def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def table(name, header, rows):
    path = out / (name + ".tsv")
    with path.open("w") as f:
        writer = csv.writer(f, delimiter="\t", lineterminator="\n")
        writer.writerow(header.split())
        writer.writerows(rows)
    print(digest(path), name)


def details(suite):
    return (out / "logs" / f"details-{suite}.log").read_text().splitlines()


def valid(value):
    return re.fullmatch("[0-9a-f]{64}", value)


def workers(suite, lines):
    totals = Counter()
    for line in lines:
        if line.startswith("VELVALIA_STATS "):
            entry = json.loads(line.split(" ", 1)[1])
            assert entry["test_reused"] == entry["checked_reused"] == 0
            assert entry["inline_attempts"] == entry["inline_accepted"] + entry["inline_rejected"]
            if entry["test_rerun"]:
                totals.update({k: v for k, v in entry.items() if k.endswith("_ms") or k in counters})
                yield entry
        elif line.startswith("GATE_COMPARE "):
            totals["parent_compare_ms"] += int(line.split()[2]) / 1e6
        elif match := re.match(r"^ok .*: \d+ cases, (\d+) route checks, (\d+) pending ", line):
            totals["passed"] += int(match[1])
            totals["pending"] += int(match[2])
    if suite != "toolchain":
        assert totals["passed"] + totals["pending"] == 2 * totals["test_rerun"]
    for key, value in sorted(totals.items()):
        if key.endswith("_ms"):
            phases.append((suite, key[:-3], f"{value / 1000:.6f}"))
    counts.append((suite, *(totals[key] for key in counters)))


def requests(suite, lines):
    live = {}
    calls = []
    reports = list(workers(suite, lines))
    worker = 0
    position = 0
    paired_run = out.name == "after" and suite in paired
    for line in lines:
        if not line.startswith("GATE_"):
            continue
        tag, *fields = line.split()
        if tag == "GATE_INPUT":
            value, path = fields
            assert path == "target/programs-library-selection.traced/case.vva" and valid(value)
            live[path] = value
        elif tag == "GATE_COMPARE":
            assert int(fields[0]) == 2 * position == 2 * reports[worker]["test_rerun"]
            assert not paired_run or position % 2 == 0
            worker += 1
            position = 0
        elif tag == "GATE_REQUEST":
            index, mode, path = line.split(" ", 3)[1:]
            assert int(index) == position
            label = suite
            if paired_run and position % 2:
                label = "optimized-" + suite
            source = live.pop(path) if path in live else digest(Path(path))
            call = {"worker": worker, "row": position // 2 if paired_run else position}
            position += 1
            calls.append(((label, mode, path, source), call))
        elif tag != "GATE_RECORDS":
            if tag != "GATE_RUN_ELF":
                assert fields.pop(0) == index
            if tag in ("GATE_COMPILE", "GATE_REJECT"):
                assert "ns" not in call
                call["ns"] = int(fields.pop(0))
                assert call["ns"] >= 0
            if tag != "GATE_COMPILE":
                assert len(fields) == 1 and valid(fields[0]) and tag not in call
                call[tag] = fields[0]
    assert not live and not position and worker == len(reports)
    assert len(calls) == sum(row["test_rerun"] for row in reports)
    assert sum("GATE_OPT_IR" in call for _, call in calls) == sum(row["inline_accepted"] for row in reports)
    for key, call in calls:
        label, mode, *_ = key
        assert mode in ("check", "run") and "ns" in call
        assert ("GATE_REJECT" in call) != ("GATE_OUTCOME" in call)
        assert ("GATE_IR" in call) == ("GATE_OUTCOME" in call)
        assert "GATE_OPT_IR" not in call or ("GATE_IR" in call and label.startswith("optimized-"))
        assert "GATE_ELF" not in call or "GATE_IR" in call
        assert "GATE_RUN_ELF" not in call or "GATE_ELF" in call
        assert ("GATE_RUN_ELF" in call) == (mode == "run")
        times.append((*key, call["worker"], call["row"], call["ns"]))
        yield (*key, *(call.get("GATE_" + tag, "-") for tag in tags))


wall = re.findall(r"^ok ([a-z0-9-]+) \(([0-9.]+) s, load .*?; gate\+", gate, re.M)
cpu = re.findall(r"^gate cpu suite=([a-z0-9-]+) user_s=([0-9.]+) system_s=([0-9.]+)$", gate, re.M)
plan = [line.split()[1] for line in (out / "plan").read_text().splitlines()]
assert Counter(plan) == Counter(k for k, _ in wall) == Counter(k for k, _, _ in cpu)
assert len(set(plan)) == len(plan)
seconds = {k: float(u) + float(s) for k, u, s in cpu}
table("suites", "suite wall_s cpu_s", ((k, v, f"{seconds[k]:.3f}") for k, v in sorted(wall)))

paired = ("conformance", "generated")
tags = "REJECT IR OPT_IR ELF RUN_ELF OUTCOME".split()
counters = (
    "test_rerun test_shared_front checked_rechecked checked_local_reused "
    "inline_calls inline_functions inline_accepted inline_rejected passed pending"
).split()
times, counts, phases = [], [], []
cases = Counter()
for suite in (*paired, "optimized-conformance", "optimized-generated", "diagnostic-cases", "references", "semantic-cases"):
    if suite in plan:
        cases.update(requests(suite, details(suite)))
assert len(cases) == cases.total() == 9626
table("artifacts", "suite mode root sha256 rejection ir optimized_ir elf run_elf outcomes count",
      ((*key, n) for key, n in sorted(cases.items())))
table("requests", "suite mode root sha256 worker row compile_ns", sorted(times))

tools = []
for entry in workers("toolchain", details("toolchain")):
    records = {}
    for key, count in entry.items():
        if key.startswith(("gate_extra_", "gate_image_")):
            _, kind, slot, *values = key.split("_")
            ident = (int(slot), kind)
            assert ident not in records and count == 1 and all(valid(value) for value in values)
            assert len(values) == (1 if kind == "image" else 5)
            records[ident] = values
    for slot in range(1, entry["test_rerun"] + 1):
        tools.append(records.pop((slot, "extra")) + records.pop((slot, "image")))
    assert not records
assert len(tools) == 100
table("toolchain", "request input_closure original_ir selected_ir outcomes run_elf", tools)
table("phases", "suite phase worker_wall_s", phases)
table("counts", "suite " + " ".join(counters), counts)

closed = []
for suite in ("closed-semantics", "semantic-structure", "program-directory", "http"):
    for line in details(suite):
        if line.startswith("VELVALIA_CLOSED_GATE "):
            fields = dict(pair.split("=", 1) for pair in line.split()[1:])
            assert fields["reused"] == "0" and int(fields["rerun"]) > 0 and valid(fields["closure"])
            closed.append((suite, int(fields["rerun"]), fields["closure"]))
assert sum(n for _, n, _ in closed) == 812
assert re.findall(r"^ok gate selection: skipped (\d+) .*reran (\d+) misses", gate, re.M) == [("0", "10538")]
table("closed", "suite rerun checked_closure", sorted(closed))
images = ["cases", "live", "structure-main", *(f"structure-source_{i}" for i in range(4))]
products = ["runner", "cases.vvair", "structure.vvair", *images, *(f"{name}.authority" for name in images)]
assert digest(Path("target/velvalia")) == (out / "compiler").read_text().split()[0]
table("closed-products", "file sha256", ((name, digest(Path("target/gate/closed") / name)) for name in products))
