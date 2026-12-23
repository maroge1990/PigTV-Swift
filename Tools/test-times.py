"""Every test's result and seconds from an .xcresult, one tab-separated line each: device, suite, test, result, seconds."""
import json, subprocess, sys

device, bundle = sys.argv[1:3]
raw = subprocess.run(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", bundle],
                     check=True, capture_output=True).stdout


def seconds(node):
    if isinstance(node.get("durationInSeconds"), (int, float)):
        return node["durationInSeconds"]
    text = str(node.get("duration", "0")).replace(",", ".")
    total = 0.0
    for part in text.replace("min", "m").split():
        unit = part.lstrip("0123456789.")
        total += float(part[: len(part) - len(unit)] or 0) * {"h": 3600, "m": 60}.get(unit, 1)
    return total


def walk(node, suite):
    kind = node.get("nodeType")
    if kind == "Test Suite":
        suite = node.get("name")
    if kind == "Test Case":
        print("TIME", device, suite, node.get("name"), node.get("result"), round(seconds(node), 2), sep="\t")
    if kind == "Failure Message":
        print("FAILURE", device, suite, " ".join(node.get("name", "").split())[:700], sep="\t")
    for child in node.get("children", []):
        walk(child, suite if kind != "Test Case" else "%s/%s" % (suite, node.get("name")))


for top in json.loads(raw).get("testNodes", []):
    walk(top, None)
