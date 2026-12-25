import collections, json, sys
runs = collections.defaultdict(list)
def visit(n, suite=""):
    if n.get("nodeType") == "Test Case":
        words = []
        def gather(x):
            if x.get("nodeType") == "Failure Message": words.append(x.get("name", "").replace("\n", "\n    ")[:5000])
            for c in x.get("children", []): gather(c)
        gather(n); runs[suite + "/" + n["name"]].append((n.get("result"), words))
    for c in n.get("children", []):
        if n.get("nodeType") != "Test Case": visit(c, n["name"] if n.get("nodeType") == "Test Suite" else suite)
for n in json.load(open(sys.argv[2])).get("testNodes", []): visit(n)
count = collections.Counter(r[-1][0] for r in runs.values())
lines = ["UNITS " + sys.argv[3] + ": " + ", ".join("%d %s" % (v, k) for k, v in sorted(count.items()))]
lines += ["FAILED %s | %s" % (k, "; ".join(w[1][:2])) for k, r in sorted(runs.items()) for w in r[-1:] if w[0] == "Failed"]
lines += ["SKIPPED %s" % k for k, r in sorted(runs.items()) if r[-1][0] == "Skipped"]
print("\n".join(lines)); open(sys.argv[1], "a").write("```\n" + "\n".join(lines[:300]) + "\n```\n")
if not runs: sys.exit("no test ran")
if count["Failed"]: print("::warning title=UNIT TESTS FAILED (" + sys.argv[3] + ")::%d, listed in the summary" % count["Failed"])
