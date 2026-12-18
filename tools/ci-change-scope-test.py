#!/usr/bin/env python3
"""Drive the advisory selector with actual Git objects and GitHub event files."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


classifier = Path(__file__).with_name("ci-change-scope.py").resolve()
work = "refs/heads/work/docs/topic"
page = "bench/gat.md"
source = "src/interpreter/cells.vva"
world = "tools/world-test.vva"
outside = [
    "bench/README.md", "bench/compiler-cache-io.protocol.md", "bench/compiler-index-pages-plan.md",
    "bench/compiler-strict-derived.producer.md", "README.md", "formal/TransferTable.lean",
    "bench/data/note.md", "bench/not\nplain.md", "docs/language.md", "seed/velvalia.gz",
    "library/runtime.vva", ".github/workflows/check.yml", "tools/ir-effects.table",
    "src/interpreter/future.vva", "src/main.vva", "tests/fixtures/site/note.md",
    "examples/velvalia_com/content/search.txt",
]
with tempfile.TemporaryDirectory(prefix="ci-change-scope.") as directory:
    root = Path(directory) / "repo"
    root.mkdir()
    payload = root.parent / "event.json"

    def git(*args):
        return subprocess.check_output(["git", *args], cwd=root, text=True).strip()

    def append(path, content=b"content\n"):
        file = root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        with file.open("ab") as output:
            output.write(content)

    def commit():
        git("add", "-A")
        git("commit", "-qm", "Fixture")
        return git("rev-parse", "HEAD")

    def reset(revision):
        git("reset", "--hard", revision)

    git("init", "-q")
    git("config", "user.name", "Fixture")
    git("config", "user.email", "fixture@example.invalid")
    git("config", "commit.gpgsign", "false")
    git("config", "core.hooksPath", "/dev/null")
    git("config", "core.filemode", "true")
    for path in [page, "bench/macros.md", source, "src/interpreter/scalar.vva", world, *outside]:
        append(path)
    policy = "tools/ci-change-scope.py"
    (root / policy).write_bytes(classifier.read_bytes())
    main = commit()

    def check(label, expected="full", *, name="push", ref=work, anchor=main, sha=None, **fields):
        tested = sha or git("rev-parse", "HEAD")
        event = dict(ref=ref, before=anchor, after=tested, created=False, deleted=False, forced=False)
        event.update(fields)
        payload.write_text(json.dumps(event))
        # Like the workflow, run the policy in main, isolated from candidate code.
        script = subprocess.check_output(["git", "cat-file", "blob", f"{anchor}:{policy}"], cwd=root)
        actual = subprocess.check_output(
            [sys.executable, "-I", "-", anchor], input=script, cwd=root,
            stderr=subprocess.PIPE,
            env=dict(os.environ, GITHUB_EVENT_PATH=str(payload), GITHUB_EVENT_NAME=name,
                     GITHUB_REF=ref, GITHUB_SHA=tested),
        ).decode()
        result = dict(row.split("=", 1) for row in actual.splitlines())
        if (result.get("scope") != expected or not result.get("reason")
                or (expected != "full" and result.get("base") != anchor)):
            sys.exit(f"{label}: expected {expected}, got {actual}")
        print(f"ok {label!r} -> {expected}")

    check("identical tree")
    append(page)
    docs = commit()
    check("benchmark prose", "docs")
    check("checkout mismatch", sha=main)
    check("after mismatch", after=main)
    check("forced push", forced=True)
    check("branch creation", before="0" * 40, created=True)
    check("branch deletion", deleted=True)
    check("invalid SHA", before=f"{main}\n{docs}")
    check("noncommit", before=git("rev-parse", "HEAD^{tree}"))
    check("missing commit", before="1" * 40)
    for ref in ("refs/heads/main", "refs/tags/v1", "refs/heads/release"):
        check(ref, ref=ref)
    for name in ("workflow_call", "workflow_dispatch", "merge_group", "workflow_run"):
        check(name, name=name)

    append("bench/macros.md")
    commit()
    check("two pages", "docs", before=docs)
    git("restore", "--source", docs, "bench/macros.md")
    commit()
    check("empty push delta within a prose branch", before=docs)
    append(source)
    commit()
    check("mixed branch across commits", before=docs)

    chain = main
    for index in range(33):
        tree = main if index % 2 else docs
        chain = git("commit-tree", f"{tree}^{{tree}}", "-p", chain, "-m", "Prose")
    reset(chain)
    check("long branch")

    reset(main)
    append(source, b"// small compiler edit\n")
    interpreter = commit()
    check("small compiler edit", "interpreter")
    append(page)
    commit()
    check("compiler then prose", before=interpreter)
    reset(interpreter)
    append("src/interpreter/scalar.vva")
    commit()
    check("two compiler files", before=interpreter)
    reset(main)
    append(world)
    commit()
    check("World test", "world")
    append(source)
    commit()
    check("tool and compiler")

    for path in outside:
        reset(main)
        append(path)
        commit()
        check(path)
    reset(main)
    (root / policy).write_text("print('scope=docs')\n")
    commit()
    check("candidate selector change")
    reset(main)
    append("src/main.vva")
    commit()
    git("restore", "--source", main, "src/main.vva")
    reverted = commit()
    append(page)
    commit()
    check("reverted compiler edit", before=reverted)

    for content in (b"\0", b"\xff", b"x" * (1024 * 1024)):
        reset(main)
        append(page, content)
        invalid = commit()
        check("invalid new blob")
        (root / page).write_bytes(b"text\n")
        commit()
        check("invalid old blob", anchor=invalid)
    reset(main)
    append(source, b"line\n" * 80)
    limit = commit()
    check("80 edited lines", "interpreter")
    append(source)
    commit()
    check("cumulative 81 lines", before=limit)

    for operation in ("add", "delete", "rename", "symlink", "executable"):
        reset(main)
        file = root / page
        if operation == "add":
            append("bench/new.md")
        elif operation == "delete":
            file.unlink()
        elif operation == "rename":
            file.rename(root / "bench/new.md")
        elif operation == "symlink":
            file.unlink()
            file.symlink_to("macros.md")
        else:
            file.chmod(0o755)
        commit()
        check(operation)

    def pull_request(label, head, expected="full", anchor=main, **extra):
        pr = {"base": {"ref": "main", "sha": anchor}, "head": {"sha": head}, **extra}
        check(label, expected, anchor=anchor, name="pull_request", ref="refs/pull/7/merge",
              action="synchronize", number=7, pull_request=pr)

    def merge(tree, first, second):
        reset(git("commit-tree", f"{tree}^{{tree}}", "-p", first, "-p", second, "-m", "Merge"))

    merge(docs, main, docs)
    pull_request("verified prose merge", docs, "docs")
    check("ordinary push containing a merge")
    pull_request("wrong PR head", interpreter)
    pull_request("stale PR merge", docs, merge_commit_sha=main)
    merge(interpreter, main, interpreter)
    pull_request("verified compiler merge", interpreter, "interpreter")
    merge(interpreter, interpreter, main)
    pull_request("reversed merge parents", interpreter)
    merge(interpreter, main, docs)
    pull_request("merge tree changes scope", docs)
    reset(main)
    append("src/main.vva")
    advanced = commit()
    git("merge", "--no-ff", "-qm", "Merge", docs)
    pull_request("main advanced before merge", docs, "docs", anchor=advanced)
    merge(docs, docs, interpreter)
    left = git("rev-parse", "HEAD")
    merge(interpreter, interpreter, docs)
    right = git("rev-parse", "HEAD")
    merge(interpreter, left, right)
    pull_request("multiple merge bases", right, anchor=left)
    reset(docs)
    check("divergent push", before=interpreter)
    check("stale main", anchor=interpreter)
    git("checkout", "-q", "--detach", docs)
    (root / ".git/shallow").write_text(main + "\n")
    check("shallow checkout")

print("ok CI change scope")
