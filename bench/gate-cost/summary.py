"""Summarize both sides after compare.py has matched their workloads."""

import csv
import sys
from collections import Counter, defaultdict
from decimal import Decimal
from pathlib import Path

if not __debug__:
    sys.exit("Run with Python assertions enabled")
root = Path(sys.argv[1])
paired = {"conformance", "generated"}


def rows(side, name):
    with (root / side / (name + ".tsv")).open() as f:
        yield from csv.DictReader(f, delimiter="\t")


def summary(side):
    data = Counter()
    timing = dict(field.split("=") for field in (root / side / "time").read_text().split())
    assert timing["status"] == "0"
    data["gate", "wall_s"] = Decimal(timing["elapsed"])
    data["gate", "cpu_s"] = Decimal(timing["user"]) + Decimal(timing["system"])
    data["gate", "maxrss_kib"] = int(timing["maxrss_kib"])
    # Both suites occupy every worker slot, so their wall intervals are disjoint.
    for row in rows(side, "suites"):
        name = row["suite"].removeprefix("optimized-")
        if name in paired:
            for metric in ("wall_s", "cpu_s"):
                data[name, metric] += Decimal(row[metric])
                data["paired", metric] += Decimal(row[metric])
    for metric in ("wall_s", "cpu_s"):
        data["rest", metric] = data["gate", metric] - data["paired", metric]

    roots = defaultdict(set)
    for row in rows(side, "requests"):
        labels = roots[row["root"], row["sha256"]]
        label = row["suite"]
        assert label not in labels
        labels.add(label)
        duration = Decimal(row["compile_ns"]) / 10**9
        data["expectations", "compile_s"] += duration
        if label.removeprefix("optimized-") in paired:
            data["paired", "compile_s"] += duration
            if label.startswith("optimized-"):
                data["paired", "second_compile_s"] += duration
    repeats = [names for names in roots.values() if len(names) > 1]
    assert len(roots) == 5082 and len(repeats) == 4544
    assert all(any(names == {s, "optimized-" + s} for s in paired) for names in repeats)

    for row in rows(side, "phases"):
        name = row["suite"].removeprefix("optimized-")
        metric = row["phase"] + "_s"
        duration = Decimal(row["worker_wall_s"])
        group = "toolchain" if name == "toolchain" else "expectations"
        data[group, metric] += duration
        if name in paired:
            data["paired", metric] += duration
    return data


before, after = summary("before"), summary("after")
writer = csv.writer(sys.stdout, delimiter="\t", lineterminator="\n")
writer.writerow(("scope", "metric", "before", "after"))
for key in sorted(before.keys() | after.keys()):
    writer.writerow((*key, *(f"{data[key]:.6f}" for data in (before, after))))
