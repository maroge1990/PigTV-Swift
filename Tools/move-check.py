#!/usr/bin/env python3
import sys
sys.dont_write_bytecode = True
"""Restructure phase 2 source check (PigTV docs/specs/restructure-plan.md): the move's commits change nothing but
where files are.

  python3 Tools/move-check.py <base> [<head>]     (head defaults to HEAD)

Every change from <base> to <head> must be one of:
  - a pure rename (git's 100% similarity), or
  - a rename or edit whose changed lines are all import lines (`import X`, `@testable import X`, `#if canImport(X)`), or
  - a file named in Tools/move-allowlist.txt (one "path  reason" per line): the listed entry declarations, the project,
    the manifest, and each test edit that is not an import (each reviewed on its own, with the build check).
Anything else fails, with the file and the first offending line. Exit 0: mechanical; 1: not.
"""
import os
import re
import subprocess

ROOT = os.environ.get("PIGTV_MOVE_CHECK_ROOT") or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IMPORT = re.compile(r"^\s*(@testable\s+)?import\s+[A-Za-z_][A-Za-z0-9_.]*\s*$|^\s*#if\s+canImport\([A-Za-z_][A-Za-z0-9_]*\)\s*$")


def git(*args):
    return subprocess.run(["git", "-C", ROOT, *args], capture_output=True, text=True, check=True).stdout


def allowlist(path):
    out = {}
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#"):
                    name, _, reason = line.partition(" ")
                    out[name] = reason.strip()
    return out


def changed_lines(base, head, old, new):
    """The +/- lines of one file's diff (rename-aware), without the headers."""
    diff = git("diff", "-M", "--unified=0", "%s..%s" % (base, head), "--", *sorted({old, new}))
    lines = []
    for line in diff.splitlines():
        if line.startswith(("+++", "---", "diff ", "index ", "@@", "similarity", "rename ", "new file", "deleted file")):
            continue
        if line.startswith(("+", "-")):
            lines.append(line)
    return lines


def check(base, head, allowed):
    problems = []
    status = git("diff", "-M", "--name-status", "%s..%s" % (base, head))
    for row in status.splitlines():
        parts = row.split("\t")
        code = parts[0]
        if code.startswith("R"):
            old, new = parts[1], parts[2]
            if code == "R100" or new in allowed:
                continue
            bad = [l for l in changed_lines(base, head, old, new) if l[1:].strip() and not IMPORT.match(l[1:])]
            if bad:
                problems.append("%s -> %s: renamed with a change beyond imports: %s" % (old, new, bad[0]))
        elif code in ("M", "T"):
            path = parts[1]
            if path in allowed:
                continue
            bad = [l for l in changed_lines(base, head, path, path) if l[1:].strip() and not IMPORT.match(l[1:])]
            if bad:
                problems.append("%s: edited beyond imports: %s" % (path, bad[0]))
        elif code == "A":
            if parts[1] not in allowed:
                problems.append("%s: added, not in the allowlist" % parts[1])
        elif code == "D":
            if parts[1] not in allowed:
                problems.append("%s: deleted, not in the allowlist" % parts[1])
        else:
            problems.append("%s: unexpected change %s" % (parts[-1], code))
    return problems


def main(argv):
    if len(argv) < 1:
        print(__doc__)
        return 2
    base, head = argv[0], (argv[1] if len(argv) > 1 else "HEAD")
    allowed = allowlist(os.path.join(ROOT, "Tools", "move-allowlist.txt"))
    problems = check(base, head, allowed)
    for p in problems:
        print("MOVE-CHECK: " + p)
    print("move-check: %s..%s %s (%d allowlisted)" % (base[:9], head[:9], "not mechanical" if problems else "mechanical", len(allowed)))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
