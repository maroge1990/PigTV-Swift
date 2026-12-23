#!/usr/bin/env python3
"""Does a result bundle prove that a part of the release run really ran? (Tools/test.sh release)

  xcrun xcresulttool get test-results tests --path X.xcresult | python3 Tools/release-evidence.py check \\
      --device "Apple TV"|iPhone|iPad --expected list.json --suites "SuiteA SuiteB" --targets "PigTVTests PigTVUITests"
  python3 Tools/release-evidence.py list <the same>  before the run: is the list itself what the sources say it must hold?
  python3 Tools/release-evidence.py skips            every skip reason written in the tests is known here

xcodebuild ends cleanly when tests skip, or when none ran, so its exit code alone is no proof. --expected is what xcodebuild
itself lists for the same products, device, plan and filters (-enumerate-tests, flat JSON): each of those tests must have a
result here, each suite in --suites (from the sources) must be among them, nothing may have failed, and a test may skip only
for a reason in SKIPS, on a device it does not belong to. Exit 0 = proven; else 1, with the reasons.
"""
import argparse
import glob
import json
import os
import re
import sys

TV, PHONE, PAD = "Apple TV", "iPhone", "iPad"
# A skip's words -> the devices the test belongs to, where it must run and so may not skip.
SKIPS = [
    (r"\biPhone (layout |players )?only\b", {PHONE}),
    (r"\bApple TV and iPad only\b", {TV, PAD}),
    (r"(?<!and )\biPad (layout |players )?only\b", {PAD}),
    (r"the (Apple )?TV's$", {TV}),
    (r"the television's Sport home has no header row", {PHONE, PAD}),
    (r"no header row on the iPad Sport home|no Start over on the iPad player|the iPad has no long-press menu", {TV, PHONE}),
    (r"the iPhone's Guide has no grid", {TV, PAD}),
    (r"stacked below 1100 pt", {PAD}),  # an iPad test: a gate iPad too narrow for it must not pass as one
]
# Tests that are no part of a release, or that a simulator may rule out: these alone, and only with these words.
EXCEPT = {
    "PigTVUITests/StagingF1UITests/testTheF1PageOnStaging": "no staging server given",  # looks at a real server, by hand
    "PigTVUITests/StagingSportTVUITests/testTheSportPagesOnStaging": "no staging server given",
    "PigTVTests/RealPlaybackTests/testNoCompatibleAlternatesFallsBackToTheStreamPlaylist": "This simulator plays the PQ variant",
}
# Never fine: something the test needed was missing, or it gave up. Named so that a new reason has to go in one list or the
# other. (The profile tier's test is in a suite no release part runs.)
MISSING = re.compile(r"review media|golden answers|fixture missing|no fixture|timed out|not the sport content|no session card|"
                     r"the profile tier only")


def belongs(text):
    """The devices a skip with these words may not happen on; None when the words are not a known good reason."""
    if MISSING.search(text):
        return None
    for pattern, devices in SKIPS:
        if re.search(pattern, text):
            return devices
    return None


def key(identifier):
    """PigTVUITests/SuiteA/testB() -> PigTVUITests/SuiteA/testB: the target stays, as two may name a test alike."""
    return "/".join(str(identifier).replace("()", "").split("/")[-3:])


def expected_tests(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    if data.get("errors"):
        raise ValueError("xcodebuild listed the tests with errors: %s" % str(data["errors"])[:200])
    return {key(t["identifier"]) for v in data["values"] for t in v["enabledTests"]}


def texts(node):
    for child in node.get("children") or []:
        yield str(child.get("name", "")) + " " + str(child.get("details", ""))
        yield from texts(child)


def cases(node, target="?", suite="?"):
    kind = node.get("nodeType")
    if kind in ("Unit test bundle", "UI test bundle"):
        target = node.get("name")
    if kind == "Test Suite":
        suite = node.get("name")
    if kind == "Test Case":
        yield "%s/%s/%s" % (target, suite, node.get("name")), node
        return
    for child in node.get("children") or []:
        yield from cases(child, target, suite)


def list_problems(expected, suites, targets):
    listed = {name.split("/")[-2] for name in expected}
    out = ["%s is in the sources but not among the tests xcodebuild lists" % s for s in suites if s not in listed]
    return out + ["no %s test is listed" % t for t in targets if not any(n.startswith(t + "/") for n in expected)]


def problems(data, device, suites, targets, expected, must=()):
    out = []
    names = [str(d.get("deviceName", "")) + " " + str(d.get("modelName", "")) for d in data.get("devices") or []]
    if len(names) != 1 or device not in names[0]:
        out.append("ran on %s, not on one %s" % (names or "no device", device))
    seen, passed = set(), set()
    for node in data.get("testNodes") or []:
        for path, case in cases(node):
            result = case.get("result")
            name = key(path)
            seen.add(name)
            if result == "Passed":
                passed.add(name)
            elif result == "Skipped":
                why = " | ".join(texts(case)).strip()
                home = belongs(why)
                if (home is None or device in home) and not (name in EXCEPT and EXCEPT[name] in why):
                    out.append("%s skipped: %s" % (name, why[:200] or "no reason given"))
            else:
                out.append("%s: %s" % (name, result))
    out += ["%s has no result" % name for name in sorted(expected - seen)]
    out += list_problems(expected, suites, targets)
    out += ["no %s test passed" % t for t in targets if not any(n.startswith(t + "/") for n in passed)]
    out += ["%s must pass here and did not" % t for t in must if "PigTVUITests/" + t not in passed]
    return out, len(passed), len(seen)


def cmd_list(a):
    try:
        expected = expected_tests(a.expected)
    except (OSError, ValueError, KeyError, TypeError) as e:
        print("NOT PROVEN %s: no readable list of tests (%s)" % (a.device, e))
        return 1
    found = list_problems(expected, a.suites.split(), a.targets.split())
    for line in found:
        print("NOT PROVEN %s: %s" % (a.device, line))
    print("%s: %d tests to run" % (a.device, len(expected)))
    return 1 if found else 0


def cmd_check(a):
    try:
        data = json.load(sys.stdin)
        expected = expected_tests(a.expected)
    except (OSError, ValueError, KeyError, TypeError) as e:
        print("NOT PROVEN %s: no readable result bundle or list of tests (%s)" % (a.device, e))
        return 1
    found, passed, total = problems(data, a.device, a.suites.split(), a.targets.split(), expected, a.must.split())
    for line in found:
        print("NOT PROVEN %s: %s" % (a.device, line))
    print("%s: %d of %d tests passed%s" % (a.device, passed, total, "" if found else ", the rest belong elsewhere"))
    return 1 if found else 0


def cmd_skips(a):
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
    bad = []
    for path in sorted(glob.glob(os.path.join(root, "PigTV*Tests", "**", "*.swift"), recursive=True)):
        with open(path, encoding="utf-8") as f:
            for i, line in enumerate(f, 1):
                for text in re.findall(r'XCTSkip(?:If|Unless)?\(.*?"(.*)"\)', line):
                    text = text.replace('\\(idiom == .pad ? "iPad" : "iPhone")', "iPad")
                    if belongs(text) is None and not MISSING.search(text) and not any(w in text for w in EXCEPT.values()):
                        bad.append("%s:%d: %s" % (os.path.relpath(path, root), i, text))
    for line in bad:
        print("a skip reason Tools/release-evidence.py does not know: " + line)
    return 1 if bad else 0


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    s = p.add_subparsers(dest="cmd", required=True)
    for name in ("check", "list"):
        c = s.add_parser(name)
        c.add_argument("--device", required=True, choices=[TV, PHONE, PAD])
        for option in ("--expected", "--suites", "--targets"):
            c.add_argument(option, required=True)
        c.add_argument("--must", default="", help="UI tests (Suite/test) that must pass, not skip: the smoke tests")
    s.add_parser("skips")
    a = p.parse_args()
    return {"check": cmd_check, "list": cmd_list, "skips": cmd_skips}[a.cmd](a)


if __name__ == "__main__":
    sys.exit(main())
