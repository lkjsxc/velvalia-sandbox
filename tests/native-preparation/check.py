"""Assert work and independent route expectations after exact file comparison."""
from collections import namedtuple
from functools import cache
from hashlib import sha256
from pathlib import Path
import csv
import sys

root = Path(sys.argv[1])
# The first pair counts all old slot tests, or actual emissions in B.
Counts = namedtuple("Counts", "functions drops types instructions cache_tests "
                    "requests unique pushes pops comparisons peak image_visits "
                    "restored_calls restored_drops injected layout_ns census_ns prepare_ns assemble_ns")


def counts(directory, side):
    result = {}
    for line in (directory / f"{side}.counts").read_text().splitlines():
        name, *fields = line.split()
        assert name not in result, line
        result[name] = Counts(*map(int, fields))
    return result


def read(name, suffix):
    if name in workloads:
        return (root / "workloads" / name / f"B.{suffix}").read_bytes()
    return (root / "B" / f"{name}.{suffix}").read_bytes()


@cache
def trace(name):
    return [tuple(map(int, line.split())) for line in read(name, "trace").splitlines()]


def program(name):
    return [(w, k, i) for w, k, i, _ in trace(name) if k != 2]


workloads = ["http", "map", "compiler"] if (root / "workloads").is_dir() else []
old, new = counts(root, "A"), counts(root, "B")
for name in workloads:
    for side, data in [("A", old), ("B", new)]:
        data[name] = counts(root / "workloads" / name, side)["workload"]
assert old.keys() == new.keys()
for name, row in new.items():
    events = program(name)
    assert len(set((k, i) for w, k, i in events)) == len(events), name
    assert events == sorted(events), name
    assert row.cache_tests == 0 and row.requests >= row.unique, name
    assert row.unique == row.pushes == row.pops == len(events), name
    assert row.functions + row.drops == len(events), name
    sweeps = events[-1][0] + 2
    assert old[name].functions % sweeps == 0 and old[name].drops == row.types * sweeps, name
    assert old[name].image_visits - row.image_visits in (0, row.instructions), name
    assert row.peak >= 1, name
    assert old[name][12:15] == row[12:15], name
    assert all(a[3] < b[3] for a, b in zip(trace(name), trace(name)[1:])), name

# The owned witness in F2 reaches F7 and D21 via relative entries. D21
# schedules the outer destructor and D20. D20 discovers the inner destructor.
expected = [(0, 0, 2), (0, 0, 3), (0, 0, 7), (0, 1, 21), (0, 1, 29),
            (1, 0, 0), (1, 0, 1), (1, 0, 6), (1, 1, 20), (2, 0, 5)]
for tag in ["plain", "profile"]:
    assert program(f"{tag}-fresh") == expected, program(f"{tag}-fresh")
    for suffix in ["trace", "bytes"]:
        fresh = read(f"{tag}-fresh", suffix)
        assert fresh == read(f"{tag}-cold", suffix) == read(f"{tag}-warm", suffix)
        assert read(f"{tag}-mixed", suffix) == read(f"{tag}-edited", suffix)
    assert read(f"{tag}-fresh", "bytes") != read(f"{tag}-edited", "bytes")
    assert read(f"{tag}-warm", "accepted").split() == b"2 3 7 0 6 5".split()
    assert read(f"{tag}-mixed", "accepted").split() == b"2 7 0 6 5".split()
    for stage in ["warm", "mixed"]:
        before, after = old[f"{tag}-{stage}"], new[f"{tag}-{stage}"]
        assert before.cache_tests > 0 and after.requests > after.unique
        assert (after.restored_calls, after.restored_drops) == (5, 2)
    assert len(list((root / "B").glob(f"{tag}-*.record"))) == 6
assert read("mutant", "result") == b"E_EMIT 7 3 unbound x86-64 label\n"
for name in ["scalar", "stack"]:
    assert program(name) == [(0, 0, 0), (0, 0, 1)], name
# F1 calls F0 before F2. FIFO would emit F1 F0 F2 on the direct route.
assert program("three-way") == [(0, 0, 0), (0, 0, 1), (0, 0, 2)]
assert program("three-way-cold") == [(0, 0, 1), (0, 0, 2), (1, 0, 0)]
assert trace("three-way-warm") == trace("three-way-cold")
assert program("provider") == [(0, 0, 0), (0, 0, 1)]
assert program("consumer") == [(0, 0, 1), (0, 0, 2)]
assert program("graph-unit") == ([(0, 0, i) for i in range(10)]
                                 + [(0, 1, i) for i in (21, 29, 36, 43)]
                                 + [(1, 1, 20), (1, 1, 42)])
for bad in ["bad-copy", "bad-append"]:
    assert program(bad) == [(0, 0, 2), (1, 0, 0)]
    assert new[bad].injected == 1
    assert read(bad, "accepted").split() == [b"0"]
model = [i for _, k, i in program("model") if k == 0]
assert model == list(range(len(model))) and len(model) > 0
tail_cases = [name for name in new if name != "model"]
tail_cases.extend(f"table-{i}" for i in range(5))
for name in tail_cases + ["three-way-cold", "three-way-warm"]:
    assert [i for _, k, i, _ in trace(name) if k == 2] == model

def capacity(peak):
    # Native VecPush starts at four slots and doubles at capacity.
    return max(4, 1 << (peak - 1).bit_length())


print("shape size old-slots pops op-tests-before/after comparisons peak peak-capacity")
for n in [64, 256, 1024, 4096]:
    for shape in ["ascending", "descending", "fanout", "sparse", "alternating"]:
        name = f"{shape}-{n}"
        before, after = old[name], new[name]
        if shape == "descending":
            expected = [(i, 0, n - i - 1) for i in range(n)]
        elif shape == "sparse":
            expected = [(0, 0, n - 1), (1, 0, 0)]
        elif shape == "alternating":
            expected = [e for i in range(n) for e in [(i, 0, i), (i, 1, 7 + 2 * i)]] + [(n, 0, n)]
        else:
            expected = [(0, 0, i) for i in range(n)]
        assert program(name) == expected, name
        sweeps = expected[-1][0] + 2
        ops = 4 * n - 4 if shape == "fanout" else 2 * n
        functions, types, drops = n, 7, 0
        if shape == "alternating":
            functions, types, drops, ops = n + 1, 7 + 2 * n, n, 5 * n + 2
        assert before[:4] == (functions * sweeps, types * sweeps, 7 * types, 15 * ops), name
        assert after[:4] == (len(expected) - drops, drops, types, ops), name
        assert before.image_visits - after.image_visits == ops, name
        assert after.peak == (n - 1 if shape == "fanout" else 1), name
        assert (after.comparisons > 0) == (shape == "fanout"), name
        print(shape, n, sum(before[:2]), after.pops, f"{before.instructions}/{after.instructions}", after.comparisons, after.peak, capacity(after.peak))

# The observer clocks layout and census only on uncached synthetic and real inputs.
with (root / "visits.tsv").open("w") as file:
    writer = csv.writer(file, delimiter="\t", lineterminator="\n")
    writer.writerow(("case waves A_fn_tests A_drop_tests emitted_fns emitted_drops A_types B_types A_ops B_ops "
                     "A_cache_image_tests A_image_ops B_image_ops B_requests B_unique B_push B_pop B_comparisons "
                     "B_peak B_capacity restored_fn_refs restored_drop_refs A_layout_ns A_census_ns A_prepare_ns "
                     "A_assemble_ns B_layout_ns B_census_ns B_prepare_ns B_assemble_ns events trace_sha256 "
                     "image_sha256").split())
    for name, a in old.items():
        b = new[name]
        timers = [n or "-" for n in (*a[15:], *b[15:])]
        writer.writerow([name, program(name)[-1][0] + 1, a.functions, a.drops, b.functions, b.drops,
                         a.types, b.types, a.instructions, b.instructions, a.cache_tests, a.image_visits,
                         b.image_visits, *b[5:11], capacity(b.peak), b.restored_calls, b.restored_drops, *timers,
                         len(trace(name)), sha256(read(name, "trace")).hexdigest(), sha256(read(name, "bytes")).hexdigest()])
