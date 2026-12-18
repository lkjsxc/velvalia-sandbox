"""Build a local comparison host. Any changed hook must be reviewed."""
import argparse
from pathlib import Path
import shutil
import subprocess


def observe(source, cached):
    def change(before, after, count=1):
        nonlocal source
        if source.count(before) != count:
            raise ValueError(f"unexpected number of hooks for {before!r}")
        source = source.replace(before, after)

    # Count actual constructor entries, separate from calls to the inliner.
    change("fn new(function: &Function) -> Self {",
           "fn new(function: &Function, visits: &mut crate::Visits) -> Self {\n"
           "        visits.enter(function);")
    change("Uses::new(function)", "Uses::new(function, &mut work.caller)")
    change("Uses::new(callee)", "Uses::new(callee, &mut work.callee)")
    change("threshold: usize) -> Rewrite", "threshold: usize, work: &mut crate::Work) -> Rewrite")
    change("fn rewrite(\n", "fn rewrite(owner: usize, work: &mut crate::Work,\n")
    change("    Some((rewritten, calls))", "    work.versions[owner] += 1;\n    Some((rewritten, calls))")
    append = "append(&mut rewritten.body, callee, instruction, args, *dst, &mapping, shape);"
    change(append, append + "\n                work.site(owner, at, *called, shape.direct, mapping);")
    if cached:
        change("fn rewrite_at(\n", "fn rewrite_at(work: &mut crate::Work,\n")
        change("rewrite_at(index,", "rewrite_at(work, index,", 2)
        change("rewrite(&functions[index]", "rewrite(index, work, &functions[index]")
        change("fn addressed(&mut self,", "fn addressed(&mut self, work: &mut crate::Work,")
        change("analysis.addressed(callee)", "analysis.addressed(work, callee)")
        change("if !current {", "if !current {\n            work.create(callee.locals.len());")
        change("        &entry.addressed\n",
               "        work.projections.push(entry.addressed.clone());\n        &entry.addressed\n")
        change("analysis.expanded();", """assert_eq!(analysis.version, work.versions[*called]);
                analysis.expanded();
                work.after(*called, analysis.entry.is_some(), callee.locals.len());""")
    else:
        change("rewrite(&candidate.functions[index]", "rewrite(index, work, &candidate.functions[index]", 2)
        change("fn inline_locals(\n", "fn inline_locals(work: &mut crate::Work,\n")
        change("let mapping = inline_locals(", "let mapping = inline_locals(work,")
        change("let callee_uses = Uses::new(callee, &mut work.callee);",
               "let callee_uses = Uses::new(callee, &mut work.callee);\n"
               "    work.projections.push(callee_uses.addressed.clone());")
    return source


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("compiler", type=Path)
    parser.add_argument("base")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    out = args.output
    out.mkdir(parents=True, exist_ok=False)
    baseline = subprocess.check_output(["git", "show", args.base + ":src/optimizer.vva"], text=True)
    candidate = Path("src/optimizer.vva").read_text()
    (out / "parent.vva").write_text(observe(baseline, False))
    (out / "candidate.vva").write_text(observe(candidate, True))
    shutil.copy("bench/common.vva", out)
    for root in ("compare.vva", "time.vva"):
        shutil.copy(Path(__file__).with_name(root), out)
        subprocess.run(["sh", "tools/harness-closure.sh", out / root, out, root], check=True)

    def build(root, name):
        subprocess.run([args.compiler, "build", out / root, "--no-store", "-o", out / name], check=True)

    build("compare.vva", "compare")
    for name, optimizer in (("parent", baseline), ("candidate", candidate)):
        (out / "optimizer.vva").write_text(optimizer)
        build("time.vva", "time-" + name)


if __name__ == "__main__":
    main()
