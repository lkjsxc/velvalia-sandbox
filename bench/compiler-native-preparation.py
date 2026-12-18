"""Export retained production observations and describe paired B/A ratios."""
import csv
import filecmp
import json
from pathlib import Path
from statistics import fmean, median
import sys


def observation(path, kind, pair, side):
    prefix = path / "raw" / f"{kind}-{pair}-{side}"
    build = prefix.with_suffix(".time").read_text().split()
    run = Path(f"{prefix}-run.time").read_text().split()
    assert build[-1] == run[-1] == "0"
    assert not prefix.with_suffix(".out").stat().st_size
    assert not Path(f"{prefix}-run.err").stat().st_size
    assert Path(f"{prefix}-run.out").read_bytes() == (path / f"{kind}.stdout").read_bytes()
    tag, fields = prefix.with_suffix(".err").read_text().split(" ", 1)
    assert tag == "VELVALIA_STATS"
    stats = json.loads(fields)
    assert stats["stopped_stage"] == "done" and stats["build_reused"] == 0
    assert stats["emitted_reused"] == 0
    assert stats["inline_accepted"] == int(kind in ("http", "map"))
    assert stats["inline_rejected"] == int(kind == "compiler")
    assert stats["emitted_bytes"] == (path / f"{kind}.image").stat().st_size
    stages = {key: stats[key] for key in ["total_ms", "emit_ms", "assemble_ms", "emitted_bytes"]}
    for key in ("load_parse_ms", "parse_ir_ms", "resolve_ms", "type_ms", "build_ir_ms", "inline_ms", "check_body_ms"):
        stages[key] = stats.get(key, "-")
    before, after = [line.split()[0] for line in prefix.with_suffix(".load").read_text().splitlines()]
    return dict(kind=kind, pair=pair, side=side, **stages,
                load_before=before, load_after=after,
                wall_s=build[0], user_s=build[1], sys_s=build[2], max_rss_kib=build[3],
                run_wall_s=run[0], run_user_s=run[1], run_sys_s=run[2], run_max_rss_kib=run[3])


metrics = ("total_ms", "emit_ms", "assemble_ms", "cpu_s", "max_rss_kib", "wall_s", "run_wall_s")


def value(row, metric):
    if metric == "cpu_s":
        return float(row["user_s"]) + float(row["sys_s"])
    return float(row[metric])


def summary(kind, rows, pairs):
    index = {(r["pair"], r["side"]): r for r in rows}
    for metric in metrics:
        a, b = [[value(index[pair, side], metric) for pair in range(1, pairs + 1)] for side in "AB"]
        if min(a + b) == 0:
            continue
        ratios = [y / x for x, y in zip(a, b)]
        ordered = sorted(ratios)
        rank = 1 if pairs == 6 else 5
        print(f"{kind} {metric} medians {median(a):.3f}/{median(b):.3f}, means {fmean(a):.3f}/{fmean(b):.3f}, "
              f"B/A median {median(ratios):.5f}, mean {fmean(ratios):.5f}, range {min(ratios):.5f}–{max(ratios):.5f}, "
              f"median interval {ordered[rank-1]:.5f}–{ordered[-rank]:.5f}, pairs " + " ".join(f"{r:.5f}" for r in ratios), file=sys.stderr)


if __name__ == "__main__":
    if len(sys.argv) not in (3, 5):
        raise SystemExit(f"usage: {sys.argv[0]} REPRESENTATIVE GRAPH [APPLICATION-REPEAT GRAPH-REPEAT]")
    writer = None
    apps = ["http", "map"]
    graphs = ["ascending", "descending", "fanout", "sparse", "alternating"]
    groups = [(sys.argv[1], apps + ["compiler"], 6), (sys.argv[2], graphs, 6)]
    if len(sys.argv) == 5:
        groups.extend([(sys.argv[3], apps, 18), (sys.argv[4], graphs, 18)])
    references = {}
    for path, kinds, pairs in groups:
        path = Path(path)
        for side in "AB":
            assert filecmp.cmp(path / side, Path(sys.argv[1]) / side, shallow=False)
        for kind in kinds:
            reference = references.setdefault(kind, path)
            for suffix in ["image", "stdout"]:
                name = f"{kind}.{suffix}"
                assert filecmp.cmp(reference / name, path / name, shallow=False), name
            rows = [observation(path, kind, pair, side) for pair in ["warm", *range(1, pairs + 1)]
                    for side in ("BA" if pair != "warm" and pair % 2 == 0 else "AB")]
            if pairs == 18:
                kind += "-repeat"
                for row in rows:
                    row["kind"] = kind
            before = {r["pair"]: r for r in rows if r["side"] == "A"}
            for row in rows:
                a = before[row["pair"]]
                for key in metrics:
                    ratio = "-"
                    if row["side"] == "B" and value(a, key) > 0:
                        ratio = f"{value(row, key) / value(a, key):.6f}"
                    row[key + "_B_A"] = ratio
            if writer is None:
                writer = csv.DictWriter(sys.stdout, fieldnames=rows[0], delimiter="\t", lineterminator="\n")
                writer.writeheader()
            writer.writerows(rows)
            summary(kind, rows, pairs)
