"""Check 6: screen-test minutes per device before and after the old tests go, from one release run's TIME lines (old and new
tests together). Before: every screen test but the new journeys. After: the ones that stay, the journeys and the new unit
tests (*JourneyRulesTests). saving.py <log> <commit or list before the series> <commit or list after it>"""
import collections, re, subprocess, sys

log, old_ref, new_ref = sys.argv[1:4]


def screen_tests(ref):
    """The tests at a commit, or from a saved list: one Suite/test a line."""
    if ref.endswith(".txt"):
        return {tuple(line.split("/")) for line in open(ref).read().split()}
    def git(*a):
        return subprocess.check_output(["git", *a], text=True)
    found = set()
    for path in git("ls-tree", "-r", "--name-only", ref, "PigTVUITests/").split():
        if not path.endswith(".swift"):
            continue
        suite = None
        for line in git("show", f"{ref}:{path}").split("\n"):
            if m := re.search(r"class (\w+): \w+", line):
                suite = m.group(1)
            elif m := re.search(r"func (test\w+)\(", line):
                found.add((suite, m.group(1)))
    return found


old, new = screen_tests(old_ref), screen_tests(new_ref)
runs = {}  # a test run twice counts once, as its last run
for line in open(log, errors="replace"):
    if m := re.search(r"TIME\t([\w-]+)\t(\w+)\t(test\w+)\(\)\t(\w+)\t([\d.]+)", line):
        runs[m.group(1, 2, 3)] = (m.group(4), float(m.group(5)))
for device in sorted({d for d, *_ in runs}):
    sums, unknown, kept = collections.Counter(), set(), []
    for (d, suite, test), (result, secs) in runs.items():
        if d != device:
            continue
        key = (suite, test)
        if suite.endswith("JourneyRulesTests"):
            sums["new unit tests"] += secs
        elif key in old:
            sums["before"] += secs
            sums["removed" if key not in new else "stays"] += secs
        elif key in new:
            sums["journeys"] += secs
        elif suite.endswith("UITests"):
            unknown.add(key)
        if key in new:
            kept.append((secs, f"{suite}/{test}"))
    after = sums["stays"] + sums["journeys"] + sums["new unit tests"]
    print(f"== {device}: before {sums['before']:.0f} s, after {after:.0f} s, saved {(sums['before'] - after) / 60:.1f} min;",
          ", ".join(f"{k} {sums[k]:.0f}" for k in ("removed", "stays", "journeys", "new unit tests")),
          f"; not recognised {sorted(unknown)}")
    print("   results", dict(collections.Counter(r for (d, *_), (r, _) in runs.items() if d == device)))
    for secs, name in sorted(kept, reverse=True)[:10]:
        print(f"   {secs:6.1f} {name}")
