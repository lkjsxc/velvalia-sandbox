#!/usr/bin/env python3
"""Measure checked change notes over the first parents of compiler commits."""

import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import re
from statistics import median
import subprocess
import tempfile
import threading
import time


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def emit(**fields):
    print(json.dumps(fields, sort_keys=True), flush=True)


def measure(command):
    start = time.monotonic()
    result = subprocess.run(command, capture_output=True)
    seconds = time.monotonic() - start
    if result.returncode:
        error = result.stderr.decode(errors="replace")
        code = re.search(r"\bE_[A-Z0-9_]+\b", error)
        if result.returncode != 1 or not code:
            raise RuntimeError(f"{command} exited {result.returncode}: {error[:1000]}")
        return seconds, code[0], error.splitlines()[0]
    return seconds, None, result.stdout


def replay(args, work):
    head = git("rev-parse", "--verify", "--end-of-options", args.head + "^{commit}")
    revisions = git("log", "--since=" + args.since, "--format=%H %P", head, "--", "src", "library")
    commits = [row.split() for row in revisions.splitlines()]
    pairs = [(row[0], row[1]) for row in commits if len(row) > 1]
    if not pairs:
        raise ValueError("no first-parent pairs")
    compiler = work / "velvalia"
    compiler.write_bytes(Path(args.compiler).read_bytes())
    compiler.chmod(0o700)
    emit(head=head, compiler=hashlib.sha256(compiler.read_bytes()).hexdigest(),
         commits=len(commits), no_parent=len(commits) - len(pairs), pairs=len(pairs))

    # A docs-only gap between two selected commits need not rebuild either
    # input. Only the two exported Git trees are visible to the producer.
    keys = {rev: git("rev-parse", rev + ":src", rev + ":library").replace("\n", "-")
            for pair in pairs for rev in pair}
    locks = {key: threading.Lock() for key in set(keys.values())}
    cache = {}

    def build(rev):
        key = keys[rev]
        with locks[key]:
            if key not in cache:
                output = work / (key + ".vvair")
                with tempfile.TemporaryDirectory(dir=work) as root:
                    archive = subprocess.check_output(["git", "archive", rev, "src", "library"])
                    subprocess.run(["tar", "-xf", "-", "-C", root], input=archive, check=True)
                    seconds, code, detail = measure([
                        compiler, "ir", "src/main.vva", "--source-dir", root,
                        "--library-dir", root + "/library", "--no-store", "-o", output])
                cache[key] = (output, code, detail, seconds)
            return cache[key]

    def review(pair):
        candidate, parent = pair
        start = time.monotonic()
        row = dict(candidate_commit=candidate, parent_commit=parent)
        before, after = build(parent), build(candidate)
        for side, (_, code, detail, _) in zip(("parent", "candidate"), (before, after)):
            if code:
                row.update(refusal=code, side=side, diagnostic=detail)
                break
        else:
            duration, code, text = measure([compiler, "certificate", after[0], "--against", before[0],
                                            "--format", "note", "--limit", str(args.limit), "--no-store"])
            row.update(certificate_seconds=duration)
            if code:
                row.update(refusal=code, side="certificate", diagnostic=text)
            else:
                lines = text.decode().splitlines()
                if len(lines) < 5 or not lines[-1].startswith("certificate v1 level=checked-ir "):
                    raise ValueError(f"incomplete note at {candidate}")
                counts = {k: int(v) for k, v in re.findall(r"([a-z-]+)=(\d+)", "\n".join(lines[:4]))}
                if counts["candidate"] != sum(counts[k] for k in ("affected", "unaffected", "unknown")):
                    raise ValueError(f"bad partition at {candidate}")
                row.update(counts, lines=len(lines), bytes=len(text))
        row["seconds"] = time.monotonic() - start
        emit(**row)
        return row

    first = review(pairs[0])
    # Estimate serial elapsed time with one IR export per distinct tree pair.
    forecast = median(value[3] for value in cache.values()) * len(locks)
    forecast += first.get("certificate_seconds", 0) * len(pairs)
    selected = pairs
    if forecast > 6 * 3600 and len(pairs) > args.sample:
        selected = [pairs[round(i * (len(pairs) - 1) / (args.sample - 1))] for i in range(args.sample)]
    emit(serial_hours=forecast / 3600, trees=len(locks), selected=len(selected), jobs=args.jobs)
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        rows = [first, *pool.map(review, selected[1:])]
    notes = [row for row in rows if "refusal" not in row]
    summary = {}
    for key in ("lines", "bytes", "seconds", "certificate_seconds", "authority", "ceilings",
                "requires", "ensures", "signatures", "modified", "added", "removed", "layouts",
                "types", "destructors", "candidate", "affected", "unaffected", "unknown"):
        values = [row[key] for row in notes]
        if values:
            summary[key] = dict(median=median(values), maximum=max(values), total=sum(values))
    emit(expected=len(selected), completed=len(rows), notes=len(notes), trees_built=len(cache),
         refusals=Counter(row["refusal"] for row in rows if "refusal" in row),
         summary=summary, status="complete" if notes else "failed: no notes")
    return 0 if notes else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--head", default="HEAD")
    parser.add_argument("--since", default="2026-12-07T00:00:00+09:00")
    parser.add_argument("--compiler", default="target/velvalia")
    parser.add_argument("--jobs", type=int, default=1)
    parser.add_argument("--sample", type=int, default=7, help="even sample size above six serial hours")
    parser.add_argument("--limit", type=int, default=27)
    options = parser.parse_args()
    if options.sample < 2 or options.jobs < 1 or options.limit < 0:
        parser.error("require sample >= 2, jobs >= 1 and limit >= 0")
    os.chdir(Path(__file__).resolve().parents[1])
    with tempfile.TemporaryDirectory(prefix="change-note-") as directory:
        raise SystemExit(replay(options, Path(directory)))
