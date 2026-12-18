"""Count fresh candidate body checks in a disposable copy of the compiler."""
from pathlib import Path
import json
import shutil
import subprocess
import sys


def edit(path, changes):
    text = path.read_text()
    for old, new, count in changes:
        if text.count(old) != count:
            raise ValueError(f"unexpected number of occurrences of {old!r} in {path}")
        text = text.replace(old, new)
    path.write_text(text)


def stage(work):
    src = work / "src"
    shutil.copytree("src", src)
    shutil.copytree("library", work / "library")
    # Preserve the driver's actual choice of entry point and the kernel's
    # order, error handling and proof reuse. Count only visits to fresh bodies.
    entries = ["recheck_all", "recheck_all_cached", "recheck_for_selection", "recheck_for_selection_cached"]
    helpers = ["check_reusing_proof", "recheck_prepared"]
    params = [(f"fn {name}(\n", f"fn {name}(\n    visits: &mut usize,\n", 1)
              for name in entries + helpers]
    edit(src / "check/kernel.vva", params + [
        ("check_reusing_proof(Some(", "check_reusing_proof(visits, Some(", 3),
        ("recheck_prepared(original,", "recheck_prepared(visits, original,", 2),
        ("    check_reusing_proof(None,", "    let mut unused = 0usize;\n    check_reusing_proof(&mut unused, None,", 1),
        ("    let (checked, _) = check_reusing_proof(None,",
         "    let mut unused = 0usize;\n    let (checked, _) = check_reusing_proof(&mut unused, None,", 1),
        ("        let checked = check_function_observed(&program, function, &facts, None, Some(&mut body));",
         "        *visits += 1usize;\n        let checked = check_function_observed(&program, function, &facts, None, Some(&mut body));", 1),
    ])
    edit(src / "test_generators.vva", [
        ("let result = check::recheck_all_cached(original,",
         "let mut unused = 0usize;\n        let result = check::recheck_all_cached(&mut unused, original,", 1),
        ("match check::recheck_all(original,",
         "let mut unused = 0usize;\n        match check::recheck_all(&mut unused, original,", 1),
    ])
    calls = [(f"::{name}(original,", f"::{name}(&mut visits, original,", 1) for name in entries]
    edit(src / "check/driver.vva", calls + [
        ("    memo.check_attempts += 1usize;", "    let mut visits = 0usize;\n    memo.check_attempts += 1usize;", 1),
        ("    if let Some(expected) = expected {\n        let identical =",
         '    if prior.is_some() { stats.count("fresh_visits", visits); }\n    if let Some(expected) = expected {\n        let identical =', 1),
    ])


def check(compiler, work):
    here = Path(__file__).resolve().parent
    first = work / "first.vvair"
    subprocess.run([compiler, "ir", here / "first.vva", "--no-store", "-o", first], check=True)
    cases = [(first, 36, 5, 5, 0), (first, 37, 1, 5, 1), (first, 64, 1, 5, 1)]
    two = (here / "sealed.vvair").read_text() + """fn "later" 0 3
local "result" 3 let
@40:1 call 0 0
@41:1 return 0
endfn
"""
    for name, members, visits, rejected in [("two", "", 1, 1), ("late", " 1", 2, 1), ("granted", " 1 2", 2, 0)]:
        ir = work / f"{name}.vvair"
        ir.write_text(two.replace("seal-members 7 0", "seal-members 7 0" + members))
        cases.append((ir, 64, visits, 2, rejected))
    for ir, limit, direct, verified, rejected in cases:
        for flags, count in [([], direct), (["--roundtrip"], verified)]:
            args = [compiler, "build", ir, "--entry", "probe", "--stats", "--no-store",
                    "--inline-limit", str(limit), *flags, "-o", work / "result"]
            run = subprocess.run(args, stderr=subprocess.PIPE, text=True)
            if run.returncode:
                raise RuntimeError(run.stderr)
            row, = [json.loads(line.removeprefix("VELVALIA_STATS ")) for line in run.stderr.splitlines()
                    if line.startswith("VELVALIA_STATS ")]
            values = [row[k] for k in ("check_attempts", "inline_rejected", "inline_accepted", "fresh_visits")]
            print(ir.name, limit, flags, values)
            if values != [2, rejected, 1 - rejected, count]:
                raise ValueError("unexpected verdict or fresh candidate visit count")


if __name__ == "__main__":
    seed, work = map(Path, sys.argv[1:])
    work.mkdir()
    stage(work)
    probe = work / "probe"
    subprocess.run([seed, "build", work / "src/main.vva", "--library-dir", "library",
                    "--runtime-source", "library/runtime.vva", "--no-opt", "--no-store", "-o", probe], check=True)
    check(probe, work)
