#!/bin/sh
# Offline tests for Tools/tf-release.sh and Tools/asc-ci.py: no network, no Mac, no App Store Connect, nothing
# pushed anywhere but throwaway local repositories.   sh Tools/test-tf-release.sh
set -eu
cd "$(dirname "$0")/.."
root=$(pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (got $2, want $3)"; fails=$((fails + 1)); fi; }

# --- tf-release.sh, against a throwaway origin and a stub asc-ci.py ------------------------------------------
git init -q --bare "$tmp/origin.git"
git init -q -b main "$tmp/work"
cd "$tmp/work"
git config user.email t@example.invalid; git config user.name test
mkdir Tools
cp "$root/Tools/tf-release.sh" Tools/
cat > Tools/asc-ci.py <<'EOF'
import os, sys
open(os.environ["STUB_LOG"], "a").write(" ".join(sys.argv[1:]) + "\n")
sys.exit(int(os.environ.get("STUB_" + sys.argv[1].upper(), "3")))
EOF
git add . && git commit -q -m one
git remote add origin "$tmp/origin.git"
git push -q origin main
git tag -a tf/7 -m "release 7"
git tag -a tf/8 -m "other"
export TF_ASC_LOCAL=1 TF_TAG_DELAY=0 TF_WAIT=2 TF_POLL=1 STUB_LOG="$tmp/stub.log"
run() { rc=0; sh Tools/tf-release.sh "$@" >"$tmp/out" 2>&1 || rc=$?; echo "$rc"; }

# 5: arguments and settings
check "no build number" "$(run)" 2
check "extra argument" "$(run 7 8)" 2
check "non-digit build" "$(run 7a)" 2
check "TF_WAIT not a number" "$(TF_WAIT=5m run 7)" 2
check "TF_POLL zero" "$(TF_POLL=0 run 7)" 2
check "TF_TAG_DELAY negative" "$(TF_TAG_DELAY=-1 run 7)" 2
check "TF_POLL with a leading zero" "$(TF_POLL=08 run 7)" 2

# push: the pinned tag object alone, then a run found
: > "$STUB_LOG"
check "push and find" "$(STUB_FIND=0 run 7)" 0
check "origin has the same tag object" "$(git --git-dir="$tmp/origin.git" rev-parse refs/tags/tf/7)" "$(git rev-parse refs/tags/tf/7)"
check "no other tag pushed" "$(git --git-dir="$tmp/origin.git" tag -l 'tf/8')" ""

# 1: an API error stops the script and never starts a run
: > "$STUB_LOG"
check "find error exits 1" "$(STUB_FIND=2 run 7)" 1
check "no start after an error" "$(grep -c '^start' "$STUB_LOG" || true)" 0
: > "$STUB_LOG"
check "none found, then start" "$(STUB_FIND=3 STUB_START=0 run 7)" 0
check "start called once" "$(grep -c '^start' "$STUB_LOG")" 1
check "unclear start exits 1" "$(STUB_FIND=3 STUB_START=4 run 7)" 1

# 2: origin's tag differs from the local one
git tag -d tf/7 >/dev/null
git tag -a tf/7 -m "re-made"
: > "$STUB_LOG"
check "different tag object on origin" "$(STUB_FIND=0 run 7)" 1
check "nothing asked of the API" "$(wc -l < "$STUB_LOG" | tr -d ' ')" 0
cd "$root"

# --- asc-ci.py, with the network replaced --------------------------------------------------------------------
printf 'not a key\n' > "$tmp/bad.p8"
openssl ecparam -name prime256v1 -genkey -noout 2>/dev/null | openssl pkcs8 -topk8 -nocrypt -out "$tmp/k.p8"
python3 -I - "$root/Tools/asc-ci.py" "$tmp" <<'EOF' || fails=$((fails + 1))
import importlib.util, io, json, os, sys, urllib.error
spec = importlib.util.spec_from_file_location("asc", sys.argv[1]); a = importlib.util.module_from_spec(spec)
spec.loader.exec_module(a)
tmp = sys.argv[2]
os.environ.update(PIGTV_ASC_KEY_ID="KEYID123", PIGTV_ASC_ISSUER_ID="iss", PIGTV_ASC_KEY_PATH=f"{tmp}/k.p8",
                  PIGTV_CI_PRODUCT_ID="P")
fails = 0
def check(name, got, want):
    global fails
    ok = got == want; fails += not ok
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f" (got {got!r}, want {want!r})"))
def code(f, *args):
    try: return ("ret", f(*args))
    except a.Fail as e: return ("fail", e.code, str(e))

class Net:
    def __init__(self, routes): self.routes, self.seen = routes, []
    def open(self, req, timeout=None):
        self.seen.append((req.get_method(), req.full_url))
        for key, answer in self.routes:
            post = key.startswith("POST")
            if (req.get_method() == "POST") == post and (post or key in req.full_url):
                if isinstance(answer, Exception): raise answer
                return io.BytesIO(json.dumps(answer).encode())
        raise urllib.error.URLError("no route")
    @staticmethod
    def make(*routes): n = Net(list(routes)); a.OPENER = n; return n

WF = ("/workflows", {"data": [{"id": "W", "attributes": {"name": "TestFlight release"}}]})
def runs(tag): return ("/buildRuns", {"data": [{"id": "R1", "attributes": {"number": 9},
    "relationships": {"sourceBranchOrTag": {"data": {"id": "G1"}}}}],
    "included": [{"type": "scmGitReferences", "id": "G1", "attributes": {"canonicalName": f"refs/tags/{tag}"}}]})

# 3: the token goes only to the App Store Connect API, never through a redirect
check("other host refused", code(a.api_url, "https://evil.example/v1/x")[:2], ("fail", 2))
check("plain http refused", code(a.api_url, "http://api.appstoreconnect.apple.com/v1")[:2], ("fail", 2))
check("look-alike host refused", code(a.api_url, "https://api.appstoreconnect.apple.com.evil.example/v1")[:2], ("fail", 2))
check("redirects not followed", a.NoRedirect().redirect_request(None, None, 302, "", {}, "https://evil.example"), None)
GR = ("/gitReferences", {"data": [{"id": "G1", "attributes": {"canonicalName": "refs/tags/tf/7"}}]})
PR = ("/primaryRepositories", {"data": [{"id": "S"}]})
n = Net.make(WF, PR, GR, ("/buildRuns", {"data": [], "links": {"next": "https://evil.example/next"}}))
check("next-page link to another host stops", code(a.find, "tf/7")[:2], ("fail", 2))
check("token never sent there", any("evil" in u for _, u in n.seen), False)

# 1: errors are not "none found"
Net.make(WF, PR, GR, ("/buildRuns", urllib.error.URLError("down")))
check("network error is 2", code(a.find, "tf/7")[:2], ("fail", 2))
Net.make(WF, PR, GR, ("/buildRuns", urllib.error.HTTPError("u", 500, "x", {}, io.BytesIO(b"oops"))))
check("HTTP error is 2", code(a.find, "tf/7")[:2], ("fail", 2))
Net.make(WF, PR, GR, ("/buildRuns", {"errors": []}))
check("unexpected answer is 2", code(a.find, "tf/7")[:2], ("fail", 2))
Net.make(WF, PR, GR, ("/buildRuns", {"data": []}))
check("clean none is 3", code(a.find, "tf/7"), ("ret", 3))
Net.make(WF, PR, ("/gitReferences", {"data": []}), runs("tf/6"))
check("a run of another tag is not ours", code(a.find, "tf/7"), ("ret", 3))
Net.make(WF, PR, GR, runs("tf/7"))
check("our tag's run is found", code(a.find, "tf/7"), ("ret", 0))

# 6: a run with the tag's reference id but no included reference is ours; an unnamed one is an error
bare = ("/buildRuns", {"data": [{"id": "R1", "attributes": {}, "relationships": {"sourceBranchOrTag": {"data": {"id": "G1"}}}}]})
Net.make(WF, PR, GR, bare)
check("matched on the reference id alone", code(a.find, "tf/7"), ("ret", 0))
n = Net.make(WF, PR, GR, bare, ("POST", {"data": {"type": "ciBuildRuns", "id": "N"}}))
check("so start posts nothing", (code(a.start, "tf/7"), [m for m, _ in n.seen].count("POST")), (("ret", 0), 0))
Net.make(WF, PR, ("/gitReferences", {"data": []}), bare)
check("unnamed reference before the tag is listed is an error", code(a.find, "tf/7")[:2], ("fail", 2))
mixed = ("/buildRuns", {"data": [
    {"id": "R0", "attributes": {}, "relationships": {"sourceBranchOrTag": {"data": {"id": "G9"}}}},
    {"id": "R1", "attributes": {}, "relationships": {"sourceBranchOrTag": {"data": {"id": "G1"}}}}],
    "included": [{"type": "scmGitReferences", "id": "G1", "attributes": {"canonicalName": "refs/tags/tf/7"}}]})
Net.make(WF, PR, ("/gitReferences", {"data": []}), mixed)
check("an unnamed run before ours does not hide ours", code(a.find, "tf/7"), ("ret", 0))

# 4: start checks again, and an unclear answer is 4
n = Net.make(WF, PR, GR, runs("tf/7"), ("POST", {"data": {"type": "ciBuildRuns", "id": "N"}}))
check("start finds a run made meanwhile", code(a.start, "tf/7"), ("ret", 0))
check("so it posts nothing", [m for m, _ in n.seen].count("POST"), 0)
Net.make(WF, PR, GR, ("/buildRuns", {"data": []}), ("POST", {"data": {"type": "ciBuildRuns", "id": "N"}}))
check("start posts", code(a.start, "tf/7"), ("ret", 0))
Net.make(WF, PR, GR, ("/buildRuns", {"data": []}), ("POST", {}))
check("unclear start answer is 4", code(a.start, "tf/7")[:2], ("fail", 4))

# 8: signing errors say nothing about the key
os.environ["PIGTV_ASC_KEY_PATH"] = f"{tmp}/bad.p8"
r = code(a.token)
check("bad key is a fixed message", r, ("fail", 2, "could not sign the API token"))
check("usage needs tf/<digits>", code(a.main, ["x", "find", "main"])[:2], ("fail", 2))
sys.exit(1 if fails else 0)
EOF
[ "$fails" -eq 0 ] && echo "test-tf-release: all passed" || { echo "test-tf-release: $fails failed"; exit 1; }
