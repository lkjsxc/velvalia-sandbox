#!/usr/bin/env python3
"""Select advisory checks for the exact GitHub push or PR merge under test."""

import functools
import json
import os
import re
import subprocess
import sys


# Only lint these reviewed pages. Other Markdown includes hashed benchmark
# protocols, HTTP fixtures and proof inputs. No page waives admission checks.
PROSE = {
    b"bench/gat.md", b"bench/macros.md", b"bench/numeric-traits.md",
    b"bench/positional-traits.md", b"bench/type-defaults.md", b"bench/type-outlives.md",
}
INTERPRETER = {
    b"src/interpreter.vva", b"src/interpreter/callable.vva", b"src/interpreter/cells.vva",
    b"src/interpreter/diagnostics.vva", b"src/interpreter/dyn_objects.vva",
    b"src/interpreter/finite.vva", b"src/interpreter/image_data.vva", b"src/interpreter/io.vva",
    b"src/interpreter/machine.vva", b"src/interpreter/scalar.vva", b"src/interpreter/spec_contracts.vva",
}
WORLD = b"tools/world-test.vva"
# Scheduling limits for a quick response. Larger inputs use the full checks.
MAX_COMMITS = 32
MAX_BYTES = 1024 * 1024
MAX_EDIT_LINES = 80
MODIFICATION = re.compile(rb":100644 100644 ([0-9a-f]{40}) ([0-9a-f]{40}) M")
DIFF = ("--no-renames", "--no-ext-diff", "--no-textconv", "--ignore-submodules=none")


class Full(Exception):
    """No focused route for this event."""


def require(condition, reason):
    if not condition:
        raise Full(reason)


def git(*args):
    return subprocess.check_output(["git", "--no-replace-objects", *args], timeout=20)


def commit(value):
    require(re.fullmatch("[0-9a-f]{40}", value) and value != "0" * 40, "invalid commit")
    require(git("cat-file", "-t", value) == b"commit\n", "not a commit")
    return value


@functools.cache
def check_text(oid):
    size = int(git("cat-file", "-s", oid))
    require(size <= MAX_BYTES, "large blob")
    blob = git("cat-file", "blob", oid)
    require(len(blob) == size and b"\0" not in blob, "invalid text")
    blob.decode("utf-8")


def modifications(raw):
    fields = raw.split(b"\0")
    require(fields.pop() == b"" and len(fields) % 2 == 0, "malformed diff")
    require(0 < len(fields) <= 2 * len(PROSE), "empty or broad diff")
    paths = set()
    for header, path in zip(fields[::2], fields[1::2]):
        match = MODIFICATION.fullmatch(header)
        require(match and match[1] != match[2] and path not in paths, "non-regular change")
        require(path in PROSE or path in INTERPRETER or path == WORLD, "outside feedback scope")
        paths.add(path)
        for oid in match.groups():
            require(oid != b"0" * 40, "invalid blob")
            check_text(oid)
    return paths


@functools.cache
def delta(base, head):
    paths = modifications(git("diff-tree", "--no-commit-id", "--no-abbrev", "--raw",
                              "-r", "-z", *DIFF, base, head, "--"))
    if paths <= PROSE:
        return "docs", None
    require(len(paths) == 1, "mixed changes")
    path = paths.pop()
    stats = git("diff", "--numstat", "-z", *DIFF, base, head, "--")
    match = re.fullmatch(rb"([0-9]+)\t([0-9]+)\t([^\0]+)\0", stats)
    require(match and match[3] == path, "inconsistent diff statistics")
    require(int(match[1]) + int(match[2]) <= MAX_EDIT_LINES, "large edit")
    return ("world" if path == WORLD else "interpreter"), path


def select(anchor, name, ref, tested, event):
    require(git("rev-parse", "--is-shallow-repository") == b"false\n", "shallow checkout")
    require(git("rev-parse", "--verify", "HEAD").decode().strip() == commit(tested), "wrong checkout")
    commit(anchor)
    if name == "push":
        require(ref.startswith("refs/heads/work/") and event["ref"] == ref, "not a work push")
        git("check-ref-format", ref)
        require(event["after"] == tested, "wrong push commit")
        require(all(event[k] is False for k in ("created", "deleted", "forced")), "ambiguous push")
        base, head = anchor, tested
        before = commit(event["before"])
    elif name == "pull_request":
        pr = event["pull_request"]
        require(event["action"] in ("opened", "synchronize", "reopened")
                and ref == f"refs/pull/{event['number']}/merge", "unexpected PR event")
        require(pr["base"]["ref"] == "main" and pr["base"]["sha"] == anchor, "wrong PR base")
        require(pr.get("merge_commit_sha") in (None, tested), "wrong PR merge commit")
        head = commit(pr["head"]["sha"])
        parents = git("rev-list", "--parents", "-1", tested).decode().split()
        require(parents == [tested, anchor, head], "wrong merge parents")
        bases = git("merge-base", "--all", anchor, head).decode().splitlines()
        require(len(bases) == 1, "ambiguous merge base")
        base = before = bases[0]
    else:
        raise Full("not a development event")

    # Check the tested tree and the whole branch, including edits later reverted.
    # A push must start on this linear chain rooted at the fetched main commit.
    route = delta(anchor, tested)
    require(delta(base, head) == route, "branch and tested tree differ")
    history = git("rev-list", "--parents", f"--max-count={MAX_COMMITS + 1}",
                  f"{base}..{head}", "--").decode().splitlines()
    require(0 < len(history) <= MAX_COMMITS, "empty or long history")
    cursor = head
    seen_before = False
    for row in history:
        fields = row.split()
        require(len(fields) == 2 and fields[0] == cursor, "nonlinear history")
        parent = fields[1]
        require(delta(parent, cursor) == route, "mixed history")
        seen_before |= parent == before
        cursor = parent
    require(cursor == base and seen_before, "unrelated history")
    require(delta(before, head) == route, "push and branch differ")
    print(f"policy={anchor} base={base} before={before} head={head} tested={tested}", file=sys.stderr)
    return route[0]


if __name__ == "__main__":
    try:
        with open(os.environ["GITHUB_EVENT_PATH"], "rb") as payload:
            scope = select(sys.argv[1], os.environ["GITHUB_EVENT_NAME"], os.environ["GITHUB_REF"],
                           os.environ["GITHUB_SHA"], json.load(payload))
    except Full as error:
        print(f"scope=full\nreason={error}")
    except (KeyError, TypeError, ValueError, OSError, subprocess.SubprocessError):
        print("scope=full\nreason=invalid or unavailable event or Git data")
    else:
        print(f"scope={scope}\nreason=verified change\nbase={sys.argv[1]}")
