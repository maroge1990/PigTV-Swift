#!/usr/bin/env python3
"""App Store Connect (Xcode Cloud) calls for Tools/tf-release.sh. Standard library plus openssl, so it runs
as-is on the Mac, where the API key lives (~/.pigtv-testflight.env, names in .env.example; never printed).

  python3 Tools/asc-ci.py find  <tag> <commit-sha>   # prints the "TestFlight release" run for that tag, or nothing
  python3 Tools/asc-ci.py start <tag>                # starts that workflow on the tag; prints the new run

Exit 0 with a line "run <number> <id> <status>" when there is a run, 1 for none (find), 2 on an error.
PIGTV_CI_WORKFLOW names the workflow (default "TestFlight release"); PIGTV_CI_PRODUCT_ID picks the product
when the account has more than one.
"""
import base64, json, os, subprocess, sys, tempfile, time, urllib.error, urllib.parse, urllib.request

API = "https://api.appstoreconnect.apple.com"
WORKFLOW = os.environ.get("PIGTV_CI_WORKFLOW", "TestFlight release")


def die(msg):
    print(f"asc-ci: {msg}", file=sys.stderr)
    sys.exit(2)


def load_env():
    path = os.path.expanduser("~/.pigtv-testflight.env")
    if os.path.exists(path):
        for line in open(path):
            line = line.strip()
            if line.startswith("export "):
                line = line[7:]
            if "=" in line and not line.startswith("#"):
                k, v = line.split("=", 1)
                os.environ.setdefault(k.strip(), os.path.expandvars(v.strip().strip("'\"")))
    for k in ("PIGTV_ASC_KEY_ID", "PIGTV_ASC_ISSUER_ID", "PIGTV_ASC_KEY_PATH"):
        if not os.environ.get(k):
            die(f"{k} is not set (environment or ~/.pigtv-testflight.env)")
    os.environ["PIGTV_ASC_KEY_PATH"] = os.path.expanduser(os.environ["PIGTV_ASC_KEY_PATH"])
    if not os.path.isfile(os.environ["PIGTV_ASC_KEY_PATH"]):
        die("no API key file at PIGTV_ASC_KEY_PATH")


def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(der):
    """openssl writes an ECDSA signature as DER SEQUENCE{r, s}; a JWT wants r || s, 32 bytes each."""
    if der[0] != 0x30:
        raise ValueError("not a DER sequence")
    i = 3 if der[1] & 0x80 else 2
    out = b""
    for _ in range(2):
        if der[i] != 0x02:
            raise ValueError("not a DER integer")
        n = der[i + 1]
        out += der[i + 2:i + 2 + n].lstrip(b"\x00").rjust(32, b"\x00")
        i += 2 + n
    return out


def token():
    now = int(time.time())
    head = b64(json.dumps({"alg": "ES256", "kid": os.environ["PIGTV_ASC_KEY_ID"], "typ": "JWT"}).encode())
    body = b64(json.dumps({"iss": os.environ["PIGTV_ASC_ISSUER_ID"], "iat": now, "exp": now + 1200,
                           "aud": "appstoreconnect-v1"}).encode())
    signing_input = f"{head}.{body}".encode()
    sig = subprocess.run(["openssl", "dgst", "-sha256", "-sign", os.environ["PIGTV_ASC_KEY_PATH"]],
                         input=signing_input, capture_output=True, check=True).stdout
    return f"{head}.{body}.{b64(der_to_raw(sig))}"


def call(method, path, body=None):
    url = path if path.startswith("http") else API + path
    req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": f"Bearer {token()}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        die(f"{method} {urllib.parse.urlparse(url).path} -> HTTP {e.code}: {e.read().decode()[:400]}")


def pages(path):
    while path:
        page = call("GET", path)
        yield from page.get("data", [])
        path = page.get("links", {}).get("next")


def product():
    if os.environ.get("PIGTV_CI_PRODUCT_ID"):
        return os.environ["PIGTV_CI_PRODUCT_ID"]
    ids = [p["id"] for p in pages("/v1/ciProducts?limit=200")]
    if len(ids) != 1:
        die(f"{len(ids)} Xcode Cloud products: set PIGTV_CI_PRODUCT_ID")
    return ids[0]


def workflow(pid):
    for w in pages(f"/v1/ciProducts/{pid}/workflows?limit=200"):
        if w["attributes"].get("name") == WORKFLOW:
            return w["id"]
    die(f'no workflow named "{WORKFLOW}"')


def show(run):
    a = run["attributes"]
    print(f"run {a.get('number')} {run['id']} {a.get('executionProgress')}/{a.get('completionStatus') or '-'}")


def find(tag, sha):
    wid = workflow(product())
    page = call("GET", f"/v1/ciWorkflows/{wid}/buildRuns?limit=20&include=sourceBranchOrTag")
    refs = {r["id"]: r["attributes"].get("name") for r in page.get("included", [])
            if r["type"] == "scmGitReferences"}
    for run in page.get("data", []):
        ref = (run.get("relationships", {}).get("sourceBranchOrTag", {}).get("data") or {}).get("id")
        commit = (run["attributes"].get("sourceCommit") or {}).get("commitSha", "")
        if refs.get(ref) == tag or (sha and commit == sha):
            show(run)
            return 0
    return 1


def start(tag):
    pid = product()
    wid = workflow(pid)
    repos = call("GET", f"/v1/ciProducts/{pid}/primaryRepositories").get("data", [])
    if len(repos) != 1:
        die(f"{len(repos)} primary repositories for the product")
    ref = next((r["id"] for r in pages(f"/v1/scmRepositories/{repos[0]['id']}/gitReferences?limit=200")
                if r["attributes"].get("canonicalName") == f"refs/tags/{tag}"), None)
    if not ref:
        die(f"App Store Connect does not see refs/tags/{tag} yet")
    run = call("POST", "/v1/ciBuildRuns", {"data": {"type": "ciBuildRuns", "relationships": {
        "workflow": {"data": {"type": "ciWorkflows", "id": wid}},
        "sourceBranchOrTag": {"data": {"type": "scmGitReferences", "id": ref}}}}})["data"]
    show(run)
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 3 or sys.argv[1] not in ("find", "start"):
        die("usage: asc-ci.py find <tag> <sha> | start <tag>")
    load_env()
    sys.exit(find(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else "") if sys.argv[1] == "find"
             else start(sys.argv[2]))
