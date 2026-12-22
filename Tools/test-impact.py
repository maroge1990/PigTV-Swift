#!/usr/bin/env python3
"""The app's test impact map: which UI test suites a change needs, per simulator (server D-82, for the Apple client).

    python3 Tools/test-impact.py select [--map F] [--base SHA | --worktree] [--state F] [--format text|env]
    python3 Tools/test-impact.py merge  --platform tvos|iphone|ipad --dir build/impact/<platform> [--map F] [--commit SHA]
    python3 Tools/test-impact.py suites --platform tvos|iphone|ipad
    python3 Tools/test-impact.py select --areas [the options above]    choose by area instead of by the map
    python3 Tools/test-impact.py compare --base SHA --head SHA         what the map runs and the areas would not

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

--areas (the split by area, not the gate's choice until it is proven): Tools/test-areas.json names, per UI suite, the areas
whose behaviour it asserts. A change in PigKit/Sources/<area>/ runs the suites that name the area; one in a shared area
(everything reads it), in a folder the table does not know, or a table that disagrees with the package's own list of areas,
runs every suite. It reads the repository's own paths, both sides of a move, never the map's old names.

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

# mac-gate.sh runs the commit's own copy of this file from a temporary folder and names the checkout.
ROOT = os.environ.get("PIGTV_REPO_ROOT") or os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
DEFAULT_MAP = os.path.join(ROOT, "Tools", "test-impact-map.json")
MAP_VERSION = 1
DEFAULT_AREAS = os.path.join(ROOT, "Tools", "test-areas.json")
AREAS_VERSION = 1
# A shared area's key in the area selection: never in a map, so it always runs every suite.
SHARED = "PigTV/@shared:"
PLATFORMS = ("tvos", "iphone", "ipad")
# The compile condition each platform builds under.
PLATFORM_OS = {"tvos": "tvOS", "iphone": "iOS", "ipad": "iOS"}
# The test plan each platform's UI suites run under in Tools/test.sh changed (the iPhone: Xcode Cloud's).
PLATFORM_PLAN = {"tvos": "PigTV.xctestplan", "iphone": "XcodeCloud.xctestplan", "ipad": "PigTV.xctestplan"}
# A map more commits behind HEAD than this is recorded again rather than trusted for a long diff.
MAX_MAP_AGE = 60

# Changed files no UI test needs: docs, the unit tests (the changed tier runs every unit test), the evidence.
IGNORED = [r"^docs/", r"\.md$", r"^PigTVTests/(?!Fixtures/)", r"^\.github/", r"^\.gitignore$", r"^README",
           r"^Tools/(bump-build|set-version|testflight|install-device|generate-brand-review-media|sync-brand|"
           r"render-launch|analyse-tab-flash|profile-summary|snapshots|snapshot-diff)\b", r"^Tools/ExportOptions", r"^ci_scripts/",
           r"^Tools/test-impact-map\.json$"]
# Changed files that run every UI suite: what every UI test runs on, or the selection itself.
FULL = [r"^PigTVUITests/(?!.*UITests\.swift$)", r"\.xctestplan$", r"^Tools/(test\.sh|mac-gate\.sh|test-impact\.py|"
        r"test-contracts\.sh|RunContractChecks\.swift|test-areas\.json)$", r"^PigTV/Assets\.xcassets/", r"^PigTV\.xcodeproj/xcshareddata/",
        r"\.plist$", r"\.entitlements$", r"^Shared/", r"^PigTVTopShelf/", r"^PigKit/(?!Sources/)"]
# Speed suites: only the perf tier runs them (Tools/test.sh PERF).
PERF_SUITES = {"GuidePerfUITests"}


def _test_sh_list(name, root=None, rev=None):
    """A suite list from Tools/test.sh (VISUAL=...), the one place it is kept; empty if unreadable. With `rev`, from that
    commit's test.sh (Codex round 1, medium: a commit run is tested by the commit's runner, so it must exclude the
    commit's list, not the working tree's)."""
    try:
        if rev:
            text = git("show", "%s:Tools/test.sh" % rev)
        else:
            with open(os.path.join(root or ROOT, "Tools", "test.sh"), encoding="utf-8") as f:
                text = f.read()
    except (OSError, subprocess.CalledProcessError):
        return set()
    for line in text.splitlines():
        m = re.match(r'^%s="(.*)"\s*$' % name, line)
        if m:
            return set(m.group(1).split())
    return set()


def never_suites(rev=None):
    """The suites the changed gate never runs: speed and screenshot suites, from the commit's test.sh when given."""
    return PERF_SUITES | _test_sh_list("VISUAL", rev=rev)


# Mark (21 Dec, "both trims"): the screenshot suites (Tools/test.sh VISUAL) run only in the visual pass, never in the
# changed gate, selected or full. With the speed suites, they are never selected here.
VISUAL_SUITES = _test_sh_list("VISUAL")
NEVER = PERF_SUITES | VISUAL_SUITES


# Restructure (phase 2): the package layout's paths stand for the old layout's, so the map (recorded on either) keeps its
# keys: PigKit/Sources/PigKit/X.swift is PigTV/X.swift and PigKit/Sources/PigShared/X.swift is Shared/X.swift. Both
# layouts resolve until phase 6 removes the old one. Anything else under PigKit/ (the manifest) runs every suite.
# The split by area: PigKit/Sources/<area>/X.swift is PigTV/X.swift too, and so is a part of X, X+<area>.swift in that
# area's folder. A folder not named here is not canonical, so a change in it runs every suite.
AREAS = "PigBase|SportCore|RecordingsCore|PlayerCore|GuideCore|SearchCore|PigState|PlayerUI|SportUI|RecordingsUI|GuideUI|SearchUI|SettingsUI|PigKit"
LAYOUT = [(r"^PigKit/Sources/(%s)/(\w+)\+\1\.swift$" % AREAS, r"PigTV/\2.swift"),
          (r"^PigKit/Sources/(?:%s)/" % AREAS, "PigTV/"), (r"^PigKit/Sources/PigShared/", "Shared/")]


def canonical(path):
    """A repository path in the old layout's terms (the map's keys)."""
    for pattern, old in LAYOUT:
        if re.match(pattern, path):
            return re.sub(pattern, old, path)
    return path


def git(*args):
    return subprocess.run(["git", "-C", ROOT, *args], capture_output=True, text=True, check=True).stdout


def _ui_sources(root, rev):
    """(name, text) of PigTVUITests/*.swift: from commit `rev` when given (Codex round 2: a commit run reads the commit,
    not the working tree), else from the folder."""
    if rev:
        names = [n.split("/")[-1] for n in git("ls-tree", "--name-only", rev, "PigTVUITests/").splitlines()]
        for name in sorted(n for n in names if n.endswith(".swift")):
            yield name, git("show", "%s:PigTVUITests/%s" % (rev, name))
        return
    folder = os.path.join(root, "PigTVUITests")
    for name in sorted(os.listdir(folder)):
        if name.endswith(".swift"):
            with open(os.path.join(folder, name), encoding="utf-8") as f:
                yield name, f.read()


def ui_suites(root=ROOT, rev=None):
    """{suite: {"file": path, "os": set of "tvOS"/"iOS"}} from PigTVUITests/*.swift, following #if os(...) blocks."""
    out = {}
    for name, text in _ui_sources(root, rev):
        stack = []  # each entry: set of OSes allowed by that #if branch
        current = None
        for line in text.splitlines():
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
                current = m.group(1)
                out[current] = {"file": "PigTVUITests/" + name, "os": oses, "tests": set()}
                continue
            m = re.search(r"\bfunc\s+(test\w*)\s*\(", s)
            if m and current:
                out[current]["tests"].add(m.group(1))
    return out


def plan_skipped_suites(suites, rev=None, root=ROOT):
    """{platform: suites its test plan leaves out whole}: a suite named in the plan's PigTVUITests skippedTests, or every
    one of whose tests is (the iPhone runs Xcode Cloud's plan, which skips e.g. PlayerSlowStartUITests' only test). Such a
    suite can leave no result there, so the changed tier never selects it on that platform."""
    out = {}
    for p, plan_file in PLATFORM_PLAN.items():
        try:
            if rev:
                data = json.loads(git("show", "%s:%s" % (rev, plan_file)))
            else:
                with open(os.path.join(root, plan_file), encoding="utf-8") as f:
                    data = json.load(f)
        except (OSError, ValueError, subprocess.CalledProcessError):
            out[p] = set()
            continue
        skipped = set()
        for target in data.get("testTargets", []):
            if (target.get("target") or {}).get("name") == "PigTVUITests":
                skipped.update(str(x).replace("\\/", "/") for x in target.get("skippedTests", []))
        whole = set()
        for suite, v in suites.items():
            tests = v.get("tests") or set()
            if suite in skipped or (tests and all("%s/%s()" % (suite, t) in skipped for t in tests)):
                whole.add(suite)
        out[p] = whole
    return out


def platform_suites(platform, suites, excluded=None, never=None):
    never = NEVER if never is None else never
    return sorted(s for s, v in suites.items()
                  if PLATFORM_OS[platform] in v["os"] and s not in never and s not in ((excluded or {}).get(platform) or ()))


def load_map(path, rev=None):
    try:
        if rev:
            m = json.loads(git("show", "%s:%s" % (rev, os.path.relpath(os.path.abspath(path), ROOT))))
        else:
            with open(path, encoding="utf-8") as f:
                m = json.load(f)
    except (OSError, ValueError, subprocess.CalledProcessError):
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


def plan(changed, mapping, suites, project_ok=True, state=None, since_state=None, excluded=None, never=None):
    """changed: repo paths (None when unknown). mapping: the map (or None). suites: ui_suites().
    state: {platform: {"passed": [...], "failed": [...]}} from the last run on an ancestor; since_state: the files
    changed since that run (None: unknown, nothing is reused).
    Returns {platform: {"mode": "full"|"selected"|"none", "reason": str, "run": [suites], "why": {suite: [files]}}}."""
    # Restructure (phase 2): either layout's paths, in the map's terms.
    changed = None if changed is None else sorted(set(canonical(f) for f in changed))
    since_state = None if since_state is None else sorted(set(canonical(f) for f in since_state))
    result = {}
    for p in PLATFORMS:
        allp = platform_suites(p, suites, excluded, never)
        result[p] = _plan_one(p, allp, changed, mapping, suites, project_ok)
        if state and result[p]["mode"] != "full":
            _resume(result[p], p, allp, since_state, mapping, suites, state.get(p) or {})
        pm = ((mapping or {}).get("platforms") or {}).get(p) or {}
        result[p]["skip_ok"] = sorted(s for s, v in (pm.get("suites") or {}).items() if v == "skip")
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
        if f.startswith(SHARED):
            return full("%s changed (every screen uses it)" % f[len(SHARED):])
        if re.match(r"^PigTV/.*\.swift$", f):
            if f in known_here:
                for s, files in pm["suites"].items():
                    if isinstance(files, list) and f in files:
                        add(s, f)
                continue
            if f in known_any:
                continue  # not compiled for this platform
            # Codex round 1: a file no recording knows (new) can change behaviour anywhere.
            return full("%s is new to the map" % f)
        return full("%s is outside what the map can judge" % f)
    # A suite the map does not know, or whose recording failed, always runs where it compiles.
    for s in allp:
        if pm["suites"].get(s) == "skip":
            continue  # it skips every test on this device (an iPad suite on the iPhone): only its own file selects it
        if s not in pm["suites"]:
            why.setdefault(s, []).append("(new suite: not in the map)")
        elif pm["suites"][s] is None:
            why.setdefault(s, []).append("(its recording failed)")
    run = sorted(why)
    return {"mode": "selected" if run else "none", "reason": "by area" if mapping.get("commit") == "areas" else "from the map at %s" % mapping.get("commit", "?")[:9],
            "run": run, "why": why}


def _resume(entry, p, allp, since, mapping, suites, last):
    """Drops from entry['run'] the suites that passed in the last run and that nothing changed since touches."""
    # Codex round 2 (high): a change since the last run that this map cannot judge (unknown, or one that runs the whole
    # set: a fixture, the project file, a new file) makes this run full, whatever the map-relative diff now says (a
    # revert to the map's state must not drop a known failure).
    again = _plan_one(p, allp, since, mapping, suites, True) if since is not None and mapping else None
    if again is None or again["mode"] == "full":
        entry.update({"mode": "full", "run": allp, "why": {},
                      "reason": "since the last run: %s" % (again["reason"] if again else "an unknown change")})
        return
    touched = set(again["run"])
    passed = set(last.get("passed") or [])
    failed = set(last.get("failed") or []) & set(allp)
    # Codex round 1 (high): the last run's failures and whatever changed since always run, even if this selection
    # (diffed from the map) no longer names them; only confirmed passes nothing since touches are reused.
    for s in sorted((failed | touched) - set(entry["run"])):
        entry["why"].setdefault(s, []).append("(failed in the last run)" if s in failed else "(changed since the last run)")
    run = set(entry["run"]) | failed | touched
    # Codex round 2 (high): the map is older than the last run, so a change since then to app code may reach a suite
    # through code the map never saw it run. Passes are reused only when nothing since changed the app's sources.
    app_changed = any(re.match(r"^(PigTV|Shared|PigTVTopShelf)/", f) for f in since)
    keep = sorted(s for s in run if s in touched or s in failed or s not in passed or app_changed)
    entry["reused"] = sorted(run - set(keep))
    entry["run"] = keep
    entry["mode"] = "selected" if keep else "none"


def changed_files(base, worktree, head="HEAD", name=None):
    """--no-renames: a moved file is a change where it was and where it is."""
    files = set(x for x in git("diff", "--name-only", "--no-renames", "%s..%s" % (base, head)).splitlines() if x)
    if worktree:
        files.update(x for x in git("diff", "--name-only", "--no-renames", "HEAD").splitlines() if x)
        files.update(x for x in git("ls-files", "--others", "--exclude-standard").splitlines() if x)
    return sorted(set((name or canonical)(x) for x in files))


def load_areas(path, rev=None):
    """(the area table, None) or (None, why it can't be used)."""
    def text(p):
        if rev:
            return git("show", "%s:%s" % (rev, os.path.relpath(os.path.abspath(p), ROOT)))
        with open(p, encoding="utf-8") as f:
            return f.read()
    try:
        table = json.loads(text(path))
        manifest = text(os.path.join(ROOT, "PigKit", "Package.swift"))
    except (OSError, ValueError, subprocess.CalledProcessError):
        return None, "the area table or the package's manifest cannot be read"
    problem = areas_problem(table, manifest)
    return (None, problem) if problem else (table, None)


def manifest_areas(text):
    """{area: [areas it uses]} from PigKit/Package.swift's own list."""
    m = re.search(r"(?ms)^let areas: .*?= \[\n(.*?)^\]", text)
    return {} if not m else {a: re.findall(r'"(\w+)"', uses) for a, uses in re.findall(r'\("(\w+)", \[([^\]]*)\]\)', m.group(1))}


def areas_problem(table, manifest):
    """Why this table can't choose suites for this package; None when it can."""
    if not isinstance(table, dict) or table.get("version") != AREAS_VERSION:
        return "the area table has another version"
    if not isinstance(table.get("suites"), dict) or not isinstance(table.get("shared"), dict) or not isinstance(table.get("areas"), list):
        return "the area table is damaged"
    areas, shared = set(table["areas"]), set(table["shared"])
    built = set(manifest_areas(manifest))
    if areas & shared or built != areas | shared:
        return "the area table's areas are not the package's: %s" % " ".join(sorted(built ^ (areas | shared)) or sorted(areas & shared))
    for suite, v in table["suites"].items():
        if not isinstance(v, dict) or not isinstance(v.get("areas"), list) or not set(v["areas"]) <= areas:
            return "%s names an area the package does not have" % suite
    return None


def area_name(table):
    """A repository path -> its key in the area selection (`area_map`)."""
    def name(path):
        m = re.match(r"^PigKit/Sources/(\w+)/.*\.swift$", path)
        if not m:
            return path  # anything else in the package runs every suite, as it does with the map
        area = m.group(1)
        return "PigTV/@%s.swift" % area if area in table["areas"] else SHARED + area
    return name


def area_map(table, mapping):
    """The table in the map's form, so both selections share one set of rules (fail open, new suites, resume). A suite that
    skips itself whole on a device keeps the map's word for it."""
    files = ["PigTV/@%s.swift" % a for a in table["areas"]]
    out = {"version": MAP_VERSION, "commit": "areas", "platforms": {}}
    for p in PLATFORMS:
        old = (((mapping or {}).get("platforms") or {}).get(p) or {}).get("suites") or {}
        out["platforms"][p] = {"files": files, "suites": {
            s: "skip" if old.get(s) == "skip" else ["PigTV/@%s.swift" % a for a in v["areas"]] for s, v in table["suites"].items()}}
    return out


def project_ok(base, worktree, head="HEAD"):
    d = git("diff", "%s..%s" % (base, head), "--", "PigTV.xcodeproj/project.pbxproj")
    if worktree:
        d += git("diff", "HEAD", "--", "PigTV.xcodeproj/project.pbxproj")
    return project_change_is_harmless(d)


def read_state(path, head, worktree, name=None):
    """(state, files changed since its run or None, bad): bad when the file exists but cannot be placed before head."""
    try:
        with open(path, encoding="utf-8") as f:
            state = json.load(f)
        git("merge-base", "--is-ancestor", state["commit"], head)
        since = changed_files(state["commit"], worktree, head, name)
        if not project_ok(state["commit"], worktree, head):
            since = None
        return state, since, False
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError):
        return None, None, True


def cmd_select(a):
    head = a.head
    if a.worktree and head != "HEAD":
        sys.exit("select: --worktree diffs the working tree, so --head must be HEAD")
    rev = None if a.worktree else head
    mapping = load_map(a.map, rev)
    try:
        suites = ui_suites(rev=rev)
    except subprocess.CalledProcessError:
        sys.exit("select: cannot read the UI tests at %s" % head)
    table = no_table = name = None
    if a.areas:
        table, no_table = load_areas(a.areas_file, rev)
        name = area_name(table) if table else None
    changed, ok, since, state, state_bad = None, True, None, None, False
    base = a.base or (mapping or {}).get("commit")
    try:
        if base:
            git("merge-base", "--is-ancestor", base, head)
            age = int(git("rev-list", "--count", "%s..%s" % (base, head)).strip())
            if mapping and not a.base and age > MAX_MAP_AGE:
                mapping = None  # too old: record again
            else:
                changed = changed_files(base, a.worktree, head, name)
                ok = project_ok(base, a.worktree, head)
    except (subprocess.CalledProcessError, ValueError):
        changed = None
    if a.state and os.path.exists(a.state):
        state, since, state_bad = read_state(a.state, head, a.worktree, name)
    excluded = plan_skipped_suites(suites, rev)
    never = never_suites(rev)
    if a.areas:
        mapping = area_map(table, mapping) if table and changed is not None else None
    result = plan(changed, mapping, suites, ok, state, since, excluded, never)
    if no_table:
        for p in PLATFORMS:
            result[p]["reason"] = no_table
    if state_bad:
        # Codex fix check (high): a state file whose run cannot be placed before this commit (history rewritten, a
        # damaged file) may hold failures this selection would drop: run everything rather than guess.
        for p in PLATFORMS:
            result[p].update({"mode": "full", "run": platform_suites(p, suites, excluded, never), "why": {}, "reused": [],
                              "reason": "the last run's state cannot be checked against this commit"})
    if a.env_out:
        with open(a.env_out, "w", encoding="utf-8") as f:
            f.write(env_lines(result))
    if a.format == "env":
        sys.stdout.write(env_lines(result))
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


def compare(base, head, mapping, table, suites, excluded=None, never=None):
    """{platform: (suites the map runs, suites the areas run)} for the push base..head; None for a side that runs every suite."""
    ok = project_ok(base, False, head)
    by_map = plan(changed_files(base, False, head), mapping, suites, ok, excluded=excluded, never=never)
    by_area = plan(changed_files(base, False, head, area_name(table)), area_map(table, mapping), suites, ok, excluded=excluded, never=never)
    side = lambda r: None if r["mode"] == "full" else set(r["run"])
    return {p: (side(by_map[p]), side(by_area[p])) for p in PLATFORMS}


def cmd_compare(a):
    table, problem = load_areas(a.areas_file, a.head)
    if not table:
        sys.exit("compare: %s" % problem)
    suites = ui_suites(rev=a.head)
    result = compare(a.base, a.head, load_map(a.map, a.head), table, suites, plan_skipped_suites(suites, a.head), never_suites(a.head))
    for p, (by_map, by_area) in result.items():
        count = lambda side: "all" if side is None else str(len(side))
        print("%s: the map runs %s, the areas %s" % (p, count(by_map), count(by_area)))
        every = set(platform_suites(p, suites, plan_skipped_suites(suites, a.head), never_suites(a.head)))
        for s in sorted((every if by_map is None else by_map) - (every if by_area is None else by_area)):
            print("  not run by area: %s (%s)" % (s, (table["suites"].get(s) or {}).get("asserts", "?")))


def env_lines(result):
    out = []
    for p in PLATFORMS:
        r = result[p]
        out.append("PIGTV_SEL_%s='%s'" % (p.upper(), "*" if r["mode"] == "full" else " ".join(r["run"])))
        out.append("PIGTV_REUSED_%s='%s'" % (p.upper(), " ".join(r.get("reused") or [])))
        out.append("PIGTV_SKIPOK_%s='%s'" % (p.upper(), " ".join(r.get("skip_ok") or [])))
    return "\n".join(out) + "\n"


def cmd_suites(a):
    # every suite that compiles there (the recording runs them all, under the full plan)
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
        if report.get("skipped"):
            entry["suites"][suite] = "skip"
            continue
        covered, seen, framework_seen = set(), 0, False
        for target in report.get("targets", []):
            # Restructure (phase 2, Codex round 1 high on the gate inputs): the app's code is in PigKit.framework after
            # the move, so its coverage counts with the app's; it is canonicalised to the map's old keys by _relative.
            tname = str(target.get("name", ""))
            if not (tname.endswith(".app") or tname == "PigKit.framework"):
                continue
            for fe in target.get("files", []):
                rel = _relative(os.path.realpath(fe.get("path", "")))
                if not rel:
                    continue
                allfiles.add(rel)
                seen += 1
                if tname == "PigKit.framework":
                    framework_seen = True
                if fe.get("coveredLines", 0) > 0:
                    covered.add(rel)
        # Codex round 1: a report with no app file under this checkout, or that ran nothing, is unknown, not "touches
        # nothing": the suite then always runs. In the package layout, a report without the framework's files is
        # unknown too: the app target alone holds only the entry point.
        package_layout = os.path.isdir(os.path.join(ROOT, "PigKit", "Sources"))
        usable = seen and covered and (framework_seen or not package_layout)
        entry["suites"][suite] = sorted(covered) if usable else None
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


def _relative(path, root=None):
    """An absolute source path from the run (<root>/PigTV/X.swift) as a repository path; None outside the sources."""
    root = os.path.realpath(root or ROOT).rstrip("/") + "/"
    for prefix in (root, os.path.abspath(root.rstrip("/")) + "/"):
        if path.startswith(prefix):
            rel = canonical(path[len(prefix):])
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
    s.add_argument("--areas", action="store_true", help="choose by area (Tools/test-areas.json) instead of by the map")
    s.add_argument("--areas-file", default=DEFAULT_AREAS)
    s.add_argument("--format", default="text", choices=["text", "env", "json"])
    s.add_argument("--env-out", help="also write the env lines of this same selection to this file")
    s.set_defaults(fn=cmd_select)
    m = sub.add_parser("merge")
    m.add_argument("--platform", required=True, choices=PLATFORMS)
    m.add_argument("--dir", required=True)
    m.add_argument("--map", default=DEFAULT_MAP)
    m.add_argument("--commit")
    m.set_defaults(fn=cmd_merge)
    c = sub.add_parser("compare")
    c.add_argument("--base", required=True)
    c.add_argument("--head", default="HEAD")
    c.add_argument("--map", default=DEFAULT_MAP)
    c.add_argument("--areas-file", default=DEFAULT_AREAS)
    c.set_defaults(fn=cmd_compare)
    u = sub.add_parser("suites")
    u.add_argument("--platform", required=True, choices=PLATFORMS)
    u.set_defaults(fn=cmd_suites)
    a = ap.parse_args(argv)
    a.fn(a)


if __name__ == "__main__":
    main()
