#!/usr/bin/env python3
"""Which screens to photograph for a change (Tools/snapshots.sh check).

    python3 Tools/snapshot-select.py --base SHA [--head HEAD]

Prints one line for the script, then why on stderr: `*` (every screen), `-` (none: nothing a picture shows changed), or the
screens, comma separated. The areas, who uses what, and which files count for everything are Tools/test-impact.py's own; only
the table of screens (Tools/snapshot-areas.json) is ours. Like the test choice it FAILS OPEN: whatever it can't judge takes every
screen. It follows a changed file to the areas that name what it declares, one step, so the full set is still taken for a
change in shared code, and the key screens with every change.
"""
import argparse
import importlib.util
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SUITE_FILE = "PigTVUITests/SnapshotBaselineUITests.swift"
# Files the test choice runs everything for, but no picture depends on: the gate's own tools, Xcode Cloud's plan, and the other UI
# tests' helpers (SnapshotBaselineUITests uses none). The scheme and the PigTV plan do count: the pictures are taken with them.
# How the pictures are taken or chosen (the test choice ignores some of these).
TAKEN_WITH = {"Tools/snapshots.sh", "Tools/snapshot-clock.c", "Tools/snapshot-areas.json", "Tools/snapshot-select.py"}
NO_PICTURE = [r"^Tools/", r"^XcodeCloud\.xctestplan$",
              r"^PigTVUITests/(?!SnapshotBaselineUITests\.swift$)"]


def load_impact():
    spec = importlib.util.spec_from_file_location("test_impact", os.path.join(HERE, "test-impact.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def screens_in(text):
    """SnapshotBaselineUITests' own list of screens."""
    m = re.search(r"static let screens = \[(.*?)\]", text, re.S)
    return re.findall(r'"([\w-]+)"', m.group(1)) if m else []


def choose(changed, project_ok, screens, table, areas, name, impact):
    """("*" | "-" | "a,b", why). changed: the repository's paths (None: unknown). name: test-impact's area_name(...)."""
    if changed is None:
        return "*", "no usable list of changed files"
    if not screens:
        return "*", "the list of screens cannot be read"
    known = set(areas["areas"])
    if not isinstance(table, dict) or table.get("version") != 1 or any(not set(a) <= known for a in table["screens"].values()):
        return "*", "the table of screens does not fit the package's areas"
    if set(changed) & TAKEN_WITH:
        return "*", "how the pictures are taken changed"
    keys = set()
    for path in changed:
        if any(re.search(r, path) for r in NO_PICTURE):
            continue
        key = name(path)
        keys.update([key] if isinstance(key, str) else key)
    suites = {s: {"file": SUITE_FILE, "os": {"tvOS", "iOS"}} for s in screens}
    mapping = impact.area_map({"areas": areas["areas"], "skips": {}, "suites": {s: {"areas": a} for s, a in table["screens"].items()}})
    result = impact.plan(sorted(keys), mapping, suites, project_ok, never=set())["tvos"]
    if result["mode"] == "full":
        return "*", result["reason"]
    # A screen the table does not name is always in the plan; that alone is no change.
    if not any(not f.startswith("(new suite") for files in result["why"].values() for f in files):
        return "-", "no screen shows what changed"
    run = set(result["run"]) | (set(table["key"]) & set(screens))
    return ",".join(s for s in screens if s in run), "%d of %d screens: %s" % (
        len(run), len(screens), ", ".join(sorted(set(re.sub(r"^PigTV/@|\.swift$", "", f) for files in result["why"].values() for f in files))))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--base", required=True)
    ap.add_argument("--head", default="HEAD")
    a = ap.parse_args(argv)
    impact = load_impact()
    try:
        impact.git("merge-base", "--is-ancestor", a.base, a.head)
        changed = impact.changed_files(a.base, False, a.head, name=lambda p: p)
        ok = impact.project_ok(a.base, False, a.head)
        screens = screens_in(impact.git("show", "%s:%s" % (a.head, SUITE_FILE)))
        table = json.loads(impact.git("show", "%s:Tools/snapshot-areas.json" % a.head))
        areas, problem = impact.load_areas(impact.DEFAULT_AREAS, a.head)
        if problem:
            answer, why = "*", problem
        else:
            users = impact.area_users(impact.package_sources(a.head), areas["uses"], areas["shared"])
            answer, why = choose(changed, ok, screens, table, areas, impact.area_name(areas, users), impact)
    except (subprocess.CalledProcessError, OSError, ValueError, KeyError, TypeError) as e:
        answer, why = "*", "the change cannot be judged (%s)" % type(e).__name__
    print(answer)
    print("snapshots: %s" % why, file=sys.stderr)


if __name__ == "__main__":
    main()
