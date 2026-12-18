"""Match the two schedules and compare checker work before reporting costs."""

import csv
import re
import sys
from collections import Counter
from decimal import Decimal
from pathlib import Path

if not __debug__:
    sys.exit("Run with Python assertions enabled")
root = Path(sys.argv[1])
paired = ("conformance", "generated")


def rows(side, table):
    with (root / side / (table + ".tsv")).open() as f:
        yield from csv.DictReader(f, delimiter="\t")


def counts(side):
    result = {}
    for row in rows(side, "counts"):
        name = row.pop("suite")
        assert name not in result
        stats = Counter({key: int(value) for key, value in row.items()})
        shared = stats.pop("test_shared_front")
        if side == "after" and name in paired:
            assert 0 < 2 * shared <= stats["test_rerun"]
            print(f"{name} shared {shared} front ends", file=sys.stderr)
        else:
            assert shared == 0
        result[name] = stats
    return result


def mutation(side):
    log = (root / side / "logs/details-ir-mutation.log").read_text()
    verdict, sep, _ = log.partition(";")
    assert sep and verdict.startswith("ok mutation: 128 mutants, ") and verdict.endswith(", 0 findings")
    return verdict


def records(side, suite):
    log = (root / side / "logs" / f"details-{suite}.log").read_text()
    return re.findall(r"^GATE_RECORDS ([0-9a-f]{64})$", log, re.M)


def assignments(side):
    work = {}
    for row in rows(side, "requests"):
        slot = row["suite"], row["worker"], row["row"]
        assert slot not in work and int(row["compile_ns"]) >= 0
        work[slot] = row["mode"], row["root"], row["sha256"]
    assert len(work) == 9626
    # Pairing must preserve the request at each position on both routes.
    for (suite, worker, row), request in work.items():
        if suite in paired:
            assert work["optimized-" + suite, worker, row] == request
    return work


for name in ("head", "seed", "cpus", "artifacts.tsv", "toolchain.tsv"):
    assert (root / "before" / name).read_bytes() == (root / "after" / name).read_bytes(), name
old_plan = (root / "before/plan").read_text().splitlines()
folded = {"suite optimized-" + suite for suite in paired}
assert [line for line in old_plan if line not in folded] == (root / "after/plan").read_text().splitlines()
assert mutation("before") == mutation("after")
assert assignments("before") == assignments("after")
# Unpaired workers also keep the exact wire encoding, including indices.
# Paired workers interleave indices. Compare their per-request outcomes above.
for suite, workers in (("diagnostic-cases", 2), ("references", 1), ("semantic-cases", 4)):
    expected = records("before", suite)
    assert len(expected) == workers and records("after", suite) == expected, suite


# The two measured trees contain different test_runner.vva sources. Check
# those inputs with closed.sh. Keep every other closed comparison exact here.
def closed(side):
    groups, remaining = [], []
    for row in rows(side, "closed"):
        (groups if row["suite"] == "closed-semantics" else remaining).append(row)
    assert len(groups) == 1 and groups[0]["rerun"] == "28" and len(remaining) == 27
    products = {row["file"]: row["sha256"] for row in rows(side, "closed-products")}
    assert len(products) == 17
    print(side, groups[0]["checked_closure"], file=sys.stderr)
    for name in ("cases.vvair", "cases", "cases.authority"):
        print(name, products.pop(name), file=sys.stderr)
    return remaining, products


assert closed("before") == closed("after")
before = counts("before")
for name in paired:
    optimized = before.pop("optimized-" + name)
    assert optimized["test_rerun"] == before[name]["test_rerun"]
    before[name].update(optimized)
after = counts("after")
assert before == after, (before, after)

# Keep the actual separate timings. The combined execution has no standalone
# inline-limit timing and no defensible split between the two policies.
def times(side):
    return {row["suite"]: (row["wall_s"], row["cpu_s"]) for row in rows(side, "suites")}


old, new = times("before"), times("after")
assert old.keys() - new.keys() == {"optimized-" + name for name in paired}
assert not new.keys() - old.keys()
assert len(old) == 165
writer = csv.writer(sys.stdout, delimiter="\t", lineterminator="\n")
writer.writerow("suite wall_before_s cpu_before_s wall_after_s cpu_after_s".split())
for name in sorted(old):
    writer.writerow((name, *old[name], *new.get(name, ("-", "-"))))
for name in paired:
    combined = [Decimal(x) + Decimal(y) for x, y in zip(old[name], old["optimized-" + name])]
    print(name, "wall and CPU seconds", *combined, "->", *new[name], file=sys.stderr)
