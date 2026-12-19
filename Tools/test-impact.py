#!/usr/bin/env python3
"""The app's test impact map: which UI test suites a change needs, per simulator (server D-82, for the Apple client).

    python3 Tools/test-impact.py select [--map F] [--base SHA | --worktree] [--state F] [--format text|env]
    python3 Tools/test-impact.py merge  --platform tvos|iphone|ipad --dir build/impact/<platform> [--map F] [--commit SHA]
    python3 Tools/test-impact.py suites --platform tvos|iphone|ipad

The map (Tools/test-impact-map.json, committed) says, per platform, which app source files each UI test suite ran
(code coverage, one suite at a time: `sh Tools/test.sh record <platform>`) and which files the app was built from there.
`select` diffs the commit the map was recorded at (never an older or unrelated base) to HEAD, adds the working tree with
--worktree, and turns the changed files into UI suites for the Apple TV, the iPhone (Xcode Cloud's plan) and the iPad.
The unit tests are not selected: the changed tier runs all of them every time (they take a few minutes).

It FAILS OPEN: anything it cannot judge runs that platform's whole set (no map, an unreadable diff, a file outside the
app's sources and the tests, a project change beyond the build number and file entries, the test plans, the gate scripts,
the UI tests' shared helpers). A suite the map does not know (new) always runs where it compiles; a suite whose recording
failed always runs. It never decides for a release: before every tf tag the cloud tier runs Xcode Cloud's whole iPhone
plan.

--state F (resume): F is the state the last changed run on an ancestor commit left (build/impact-state.json, written
by Tools/mac-gate.sh). A suite that passed there and that no change since that run touches is not run again; a suite
that failed there runs again. Without a map nothing is reused (any change could touch any suite).
"""
import argparse
import json
import os
import re
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
DEFAULT_MAP = os.path.join(ROOT, "Tools", "test-impact-map.json")
MAP_VERSION = 1
PLATFORMS = ("tvos", "iphone", "ipad")
# The compile condition each platform builds under.
PLATFORM_OS = {"tvos": "tvOS", "iphone": "iOS", "ipad": "iOS"}
# A map more commits behind HEAD than this is recorded again rather than trusted for a long diff.
MAX_MAP_AGE = 60

# Changed files no UI test needs: docs, the unit tests (the changed tier runs every unit test), the evidence.
IGNORED = [r"^docs/", r"\.md$", r"^PigTVTests/(?!Fixtures/)", r"^\.github/", r"^\.gitignore$", r"^README",
           r"^Tools/(bump-build|set-version|testflight|install-device|generate-brand-review-media|sync-brand|"
           r"render-launch|analyse-tab-flash|profile-summary)\b", r"^Tools/ExportOptions", r"^ci_scripts/",
           r"^Tools/test-impact-map\.json$"]
# Changed files that run every UI suite: what every UI test runs on, or the selection itself.
FULL = [r"^PigTVUITests/(?!.*UITests\.swift$)", r"\.xctestplan$", r"^Tools/(test\.sh|mac-gate\.sh|test-impact\.py|"
        r"test-contracts\.sh|RunContractChecks\.swift)$", r"^PigTV/Assets\.xcassets/", r"^PigTV\.xcodeproj/xcshareddata/",
        r"\.plist$", r"\.entitlements$", r"^Shared/", r"^PigTVTopShelf/"]
# Speed suites: only the perf tier runs them (Tools/test.sh PERF).
NEVER = {"GuidePerfUITests"}


def git(*args):
    return subprocess.run(["git", "-C", ROOT, *args], capture_output=True, text=True, check=True).stdout


def ui_suites(root=ROOT):
    """{suite: {"file": path, "os": set of "tvOS"/"iOS"}} from PigTVUITests/*.swift, following #if os(...) blocks."""
    out = {}
    folder = os.path.join(root, "PigTVUITests")
    for name in sorted(os.listdir(folder)):
        if not name.endswith(".swift"):
            continue
        stack = []  # each entry: set of OSes allowed by that #if branch
        with open(os.path.join(folder, name), encoding="utf-8") as f:
            for line in f:
                s = line.strip()
                m = re.match(r"#if\s+os\((\w+)\)\s*$", s)
                if m:
                    stack.append({"cond": m.group(1), "neg": False})
                    continue
                if s.startswith("#if"):
                    stack.append({"cond": None, "neg": False})
                    continue
                if s.startswith("#else") and stack:
                    stack[-1]["neg"] = not stack[-1]["neg"]
                    continue
                if s.startswith("#endif") and stack:
                    stack.pop()
                    continue
                m = re.search(r"\bclass\s+(\w+)\s*:\s*XCTestCase\b", s)
                if m:
                    oses = {"tvOS", "iOS"}
                    for frame in stack:
                        if frame["cond"] in ("tvOS", "iOS"):
                            oses &= ({frame["cond"]} if not frame["neg"] else {"tvOS", "iOS"} - {frame["cond"]})
                    out[m.group(1)] = {"file": "PigTVUITests/" + name, "os": oses}
    return out


def platform_suites(platform, suites):
    return sorted(s for s, v in suites.items() if PLATFORM_OS[platform] in v["os"] and s not in NEVER)


def load_map(path):
    try:
        with open(path, encoding="utf-8") as f:
            m = json.load(f)
    except (OSError, ValueError):
        return None
    if not isinstance(m, dict) or m.get("version") != MAP_VERSION or not isinstance(m.get("platforms"), dict):
        return None
    return m


def project_change_is_harmless(diff_text):
    """The project file changed only in its build and version numbers (Codex round 1: anything else, file entries
    included, can change what is compiled, so it runs the whole set)."""
    for line in diff_text.splitlines():
        if not line or line[0] not in "+-" or line.startswith(("+++", "---")):
            continue
        body = line[1:]
        if not body.strip():
            continue
        if re.fullmatch(r"\s*(CURRENT_PROJECT_VERSION|MARKETING_VERSION)\s*=\s*[0-9.]+;\s*", body):
            continue
        return False
    return True


def plan(changed, mapping, suites, project_ok=True, state=None, since_state=None):
    """changed: repo paths (None when unknown). mapping: the map (or None). suites: ui_suites().
    state: {platform: {"passed": [...], "failed": [...]}} from the last run on an ancestor; since_state: the files
    changed since that run (None: unknown, nothing is reused).
    Returns {platform: {"mode": "full"|"selected"|"none", "reason": str, "run": [suites], "why": {suite: [files]}}}."""
    result = {}
    for p in PLATFORMS:
        allp = platform_suites(p, suites)
        result[p] = _plan_one(p, allp, changed, mapping, suites, project_ok)
        if state and since_state is not None and mapping and result[p]["mode"] != "full":
            _resume(result[p], p, allp, since_state, mapping, suites, state.get(p) or {})
    return result


def _plan_one(p, allp, changed, mapping, suites, project_ok):
    def full(reason):
        return {"mode": "full", "reason": reason, "run": allp, "why": {}}
    if mapping is None:
        return full("no test impact map (record one: sh Tools/mac-gate.sh record)")
    if changed is None:
        return full("no usable list of changed files")
    pm = mapping["platforms"].get(p)
    if not isinstance(pm, dict) or not isinstance(pm.get("suites"), dict):
        return full("the map has no %s recording" % p)
    known_here = set(pm.get("files") or [])
    known_any = set()
    for q in mapping["platforms"].values():
        known_any.update((q or {}).get("files") or [])
    why = {}

    def add(suite, f):
        if suite in allp:
            why.setdefault(suite, []).append(f)

    for f in changed:
        if f == "PigTV.xcodeproj/project.pbxproj":
            if not project_ok:
                return full("the project changed beyond build numbers and file entries")
            continue
        if any(re.search(r, f) for r in FULL):
            return full("%s changed (every UI suite runs on it)" % f)
        if re.match(r"^PigTVUITests/.*UITests\.swift$", f):
            for s, v in suites.items():
                if v["file"] == f:
                    add(s, f)
            continue  # a deleted test file selects nothing
        if re.match(r"^PigTVTests/Fixtures/", f):
            # Codex round 1: suites also load fixtures through shared helpers (PopUpSportFixture), so no name search.
            return full("fixture %s changed (UI suites read fixtures through shared helpers)" % os.path.basename(f))
        if any(re.search(r, f) for r in IGNORED):
            continue
        if re.match(r"^PigTV/.*\.swift$", f):
            if f in known_here:
                for s, files in pm["suites"].items():
                    if files is not None and f in files:
                        add(s, f)
                continue
            if f in known_any:
                continue  # not compiled for this platform
            # Codex round 1: a file no recording knows (new) can change behaviour anywhere.
            return full("%s is new to the map" % f)
        return full("%s is outside what the map can judge" % f)
    # A suite the map does not know, or whose recording failed, always runs where it compiles.
    for s in allp:
        if s not in pm["suites"]:
            why.setdefault(s, []).append("(new suite: not in the map)")
        elif pm["suites"][s] is None:
            why.setdefault(s, []).append("(its recording failed)")
    run = sorted(why)
    return {"mode": "selected" if run else "none", "reason": "from the map at %s" % mapping.get("commit", "?")[:9],
            "run": run, "why": why}


def _resume(entry, p, allp, since, mapping, suites, last):
    """Drops from entry['run'] the suites that passed in the last run and that nothing changed since touches."""
    again = _plan_one(p, allp, since, mapping, suites, True)
    if again["mode"] == "full":
        return
    touched = set(again["run"])
    passed = set(last.get("passed") or [])
    failed = set(last.get("failed") or []) & set(allp)
    # Codex round 1 (high): the last run's failures and whatever changed since always run, even if this selection
    # (diffed from the map) no longer names them; only confirmed passes nothing since touches are reused.
    for s in sorted((failed | touched) - set(entry["run"])):
        entry["why"].setdefault(s, []).append("(failed in the last run)" if s in failed else "(changed since the last run)")
    run = set(entry["run"]) | failed | touched
    keep = sorted(s for s in run if s in touched or s in failed or s not in passed)
    entry["reused"] = sorted(run - set(keep))
    entry["run"] = keep
    entry["mode"] = "selected" if keep else "none"


def changed_files(base, worktree, head="HEAD"):
    files = set(x for x in git("diff", "--name-only", "%s..%s" % (base, head)).splitlines() if x)
    if worktree:
        files.update(x for x in git("diff", "--name-only", "HEAD").splitlines() if x)
        files.update(x for x in git("ls-files", "--others", "--exclude-standard").splitlines() if x)
    return sorted(files)


def project_ok(base, worktree, head="HEAD"):
    d = git("diff", "%s..%s" % (base, head), "--", "PigTV.xcodeproj/project.pbxproj")
    if worktree:
        d += git("diff", "HEAD", "--", "PigTV.xcodeproj/project.pbxproj")
    return project_change_is_harmless(d)


def cmd_select(a):
    mapping = load_map(a.map)
    suites = ui_suites()
    changed, ok, since, state = None, True, None, None
    base = a.base or (mapping or {}).get("commit")
    head = a.head
    if a.worktree and head != "HEAD":
        sys.exit("select: --worktree diffs the working tree, so --head must be HEAD")
    try:
        if base:
            git("merge-base", "--is-ancestor", base, head)
            age = int(git("rev-list", "--count", "%s..%s" % (base, head)).strip())
            if mapping and not a.base and age > MAX_MAP_AGE:
                mapping = None  # too old: record again
            else:
                changed = changed_files(base, a.worktree, head)
                ok = project_ok(base, a.worktree, head)
    except (subprocess.CalledProcessError, ValueError):
        changed = None
    if a.state and os.path.exists(a.state):
        try:
            with open(a.state, encoding="utf-8") as f:
                state = json.load(f)
            git("merge-base", "--is-ancestor", state["commit"], head)
            since = changed_files(state["commit"], a.worktree, head)
            if not project_ok(state["commit"], a.worktree, head):
                since = None
        except (OSError, ValueError, KeyError, subprocess.CalledProcessError):
            state, since = None, None
    result = plan(changed, mapping, suites, ok, state, since)
    if a.format == "env":
        for p in PLATFORMS:
            r = result[p]
            print("PIGTV_SEL_%s='%s'" % (p.upper(), "*" if r["mode"] == "full" else " ".join(r["run"])))
            print("PIGTV_REUSED_%s='%s'" % (p.upper(), " ".join(r.get("reused") or [])))
        return
    if a.format == "json":
        print(json.dumps(result, indent=1, sort_keys=True))
        return
    for p in PLATFORMS:
        r = result[p]
        print("%s: %s (%s)" % (p, r["mode"], r["reason"]))
        if r["mode"] != "full":
            for s in r["run"]:
                print("  %s  <- %s" % (s, ", ".join(r["why"].get(s, ["(failed in the last run)"])[:4])))
            if r.get("reused"):
                print("  reused from the last run: %s" % " ".join(r["reused"]))


def cmd_suites(a):
    print(" ".join(platform_suites(a.platform, ui_suites())))


def cmd_merge(a):
    """build/impact/<platform>/<Suite>.json (xccov's report, or {"failed": true}) -> the map's platform entry."""
    mapping = load_map(a.map) or {"version": MAP_VERSION, "platforms": {}}
    entry = {"suites": {}, "files": []}
    allfiles = set()
    for name in sorted(os.listdir(a.dir)):
        if not name.endswith(".json"):
            continue
        suite = name[:-5]
        with open(os.path.join(a.dir, name), encoding="utf-8") as f:
            report = json.load(f)
        if report.get("failed"):
            entry["suites"][suite] = None
            continue
        covered, seen = set(), 0
        for target in report.get("targets", []):
            if not str(target.get("name", "")).endswith(".app"):
                continue
            for fe in target.get("files", []):
                rel = _relative(os.path.realpath(fe.get("path", "")))
                if not rel:
                    continue
                allfiles.add(rel)
                seen += 1
                if fe.get("coveredLines", 0) > 0:
                    covered.add(rel)
        # Codex round 1: a report with no app file under this checkout, or that ran nothing, is unknown, not "touches
        # nothing": the suite then always runs.
        entry["suites"][suite] = sorted(covered) if seen and covered else None
    entry["files"] = sorted(allfiles)
    if not entry["files"]:
        sys.exit("merge: no app files in the reports under %s (was coverage on?)" % a.dir)
    mapping["platforms"][a.platform] = entry
    if a.commit:
        if mapping.get("commit") not in (None, a.commit):
            # Platforms recorded at different commits: keep the oldest, so every diff starts early enough.
            try:
                git("merge-base", "--is-ancestor", mapping["commit"], a.commit)
            except subprocess.CalledProcessError:
                mapping["commit"] = a.commit
        else:
            mapping["commit"] = a.commit
    with open(a.map, "w", encoding="utf-8") as f:
        json.dump(mapping, f, indent=1, sort_keys=True)
        f.write("\n")
    print("merge: %s: %d suites, %d app files -> %s" % (a.platform, len(entry["suites"]), len(entry["files"]), a.map))


def _relative(path, root=ROOT):
    """An absolute source path from the run (<root>/PigTV/X.swift) as a repository path; None outside the sources."""
    root = os.path.realpath(root).rstrip("/") + "/"
    for prefix in (root, os.path.abspath(root.rstrip("/")) + "/"):
        if path.startswith(prefix):
            rel = path[len(prefix):]
            return rel if re.match(r"^(PigTV|Shared|PigTVTopShelf)/", rel) else None
    return None


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("select")
    s.add_argument("--map", default=DEFAULT_MAP)
    s.add_argument("--base")
    s.add_argument("--worktree", action="store_true")
    s.add_argument("--head", default="HEAD", help="the commit to select for (mac-gate.sh passes the one it tests)")
    s.add_argument("--state")
    s.add_argument("--format", default="text", choices=["text", "env", "json"])
    s.set_defaults(fn=cmd_select)
    m = sub.add_parser("merge")
    m.add_argument("--platform", required=True, choices=PLATFORMS)
    m.add_argument("--dir", required=True)
    m.add_argument("--map", default=DEFAULT_MAP)
    m.add_argument("--commit")
    m.set_defaults(fn=cmd_merge)
    u = sub.add_parser("suites")
    u.add_argument("--platform", required=True, choices=PLATFORMS)
    u.set_defaults(fn=cmd_suites)
    a = ap.parse_args(argv)
    a.fn(a)


if __name__ == "__main__":
    main()
