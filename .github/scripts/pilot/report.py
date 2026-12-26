"""report.py <part> <xcresulttool's tests JSON> <file for the failed ids>: a RESULT line per test (seconds), FAILED lines with their words."""
import collections, json, sys

part, source, failed_file = sys.argv[1:4]
count, failed = collections.Counter(), []


def messages(node):
    for child in node.get("children") or []:
        if child.get("nodeType") == "Failure Message":
            yield " ".join(child.get("name", "").split())[:700]
        yield from messages(child)


def seconds(node):
    if isinstance(node.get("durationInSeconds"), (int, float)):
        return round(node["durationInSeconds"], 1)
    return node.get("duration", "?")


def walk(node, target, suite):
    kind, name = node.get("nodeType"), node.get("name", "")
    if kind in ("Unit test bundle", "UI test bundle"):
        target = name
    if kind == "Test Suite":
        suite = name
    if kind == "Test Case":
        test, result = "%s/%s/%s" % (target, suite, name.replace("()", "")), node.get("result")
        count[result] += 1
        times = [c.get("result") for c in node.get("children") or [] if c.get("nodeType") == "Repetition"]
        if times:
            print("PILOT REPEAT", test, dict(collections.Counter(times)), "".join("F" if r == "Failed" else "." for r in times))
        print("RESULT", part, test, result, seconds(node), sep="\t")
        if result == "Failed":
            failed.append(test)
            print("FAILED", part, test, " | ".join(list(messages(node))[:3]), sep="\t")
        return
    for child in node.get("children") or []:
        walk(child, target, suite)


print("::group::every test of " + part)
for top in json.load(open(source)).get("testNodes", []):
    walk(top, "?", "?")
print("::endgroup::")
print("PILOT SUM %s: %s" % (part, ", ".join("%d %s" % (n, r) for r, n in sorted(count.items()))))
for test in failed:
    print("PILOT FAILED %s: %s" % (part, test))
open(failed_file, "w").write("".join(t + "\n" for t in failed))
