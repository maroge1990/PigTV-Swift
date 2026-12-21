#!/usr/bin/env python3
"""App Store Connect (Xcode Cloud) calls for Tools/tf-release.sh. Standard library plus openssl, so it runs
as-is on the Mac, where the API key lives (~/.pigtv-testflight.env, names in .env.example; never printed).

  python3 Tools/asc-ci.py find  <tag>   # the "TestFlight release" run built from refs/tags/<tag>, if any
  python3 Tools/asc-ci.py start <tag>   # checks again, then starts that workflow on the tag

Exit codes (tf-release.sh starts a run only on a clean NONE):
  0 a run exists (or was started): prints "run <number> <id> <progress>/<status>"
  3 NONE: the API answered and no run for the tag exists
  2 error: usage, settings, signing, network, HTTP or an unexpected answer. Nothing is known: do not start a run
  4 the start request was sent but its answer is unclear: check App Store Connect before anything else
PIGTV_CI_WORKFLOW names the workflow (default "TestFlight release"); PIGTV_CI_PRODUCT_ID picks the product
when the account has more than one. Both may also be set in the env file.
"""
import base64, json, os, subprocess, sys, time, urllib.error, urllib.parse, urllib.request

API = "https://api.appstoreconnect.apple.com"
FOUND, ERROR, NONE, UNCLEAR = 0, 2, 3, 4


class Fail(Exception):
    """A fixed, key-free message and the exit code it maps to."""
    def __init__(self, msg, code=ERROR):
        super().__init__(msg)
        self.code = code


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
            raise Fail(f"{k} is not set (environment or ~/.pigtv-testflight.env)")
    os.environ["PIGTV_ASC_KEY_PATH"] = os.path.expanduser(os.environ["PIGTV_ASC_KEY_PATH"])
    if not os.path.isfile(os.environ["PIGTV_ASC_KEY_PATH"]):
        raise Fail("no API key file at PIGTV_ASC_KEY_PATH")


def workflow_name():
    return os.environ.get("PIGTV_CI_WORKFLOW", "TestFlight release")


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
    try:
        now = int(time.time())
        head = b64(json.dumps({"alg": "ES256", "kid": os.environ["PIGTV_ASC_KEY_ID"], "typ": "JWT"}).encode())
        body = b64(json.dumps({"iss": os.environ["PIGTV_ASC_ISSUER_ID"], "iat": now, "exp": now + 1200,
                               "aud": "appstoreconnect-v1"}).encode())
        signing_input = f"{head}.{body}".encode()
        sig = subprocess.run(["openssl", "dgst", "-sha256", "-sign", os.environ["PIGTV_ASC_KEY_PATH"]],
                             input=signing_input, capture_output=True, check=True).stdout
        return f"{head}.{body}.{b64(der_to_raw(sig))}"
    except Exception:
        raise Fail("could not sign the API token") from None


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None  # a 3xx then surfaces as an HTTPError: the token never follows a redirect


OPENER = urllib.request.build_opener(NoRedirect)


def api_url(path):
    url = path if path.startswith("http") else API + path
    p = urllib.parse.urlsplit(url)
    if p.scheme != "https" or p.netloc != "api.appstoreconnect.apple.com":
        raise Fail("refusing a URL outside https://api.appstoreconnect.apple.com")
    return url


def call(method, path, body=None):
    url = api_url(path)
    where = urllib.parse.urlsplit(url).path
    req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": f"Bearer {token()}", "Content-Type": "application/json"})
    try:
        with OPENER.open(req, timeout=60) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        raise Fail(f"{method} {where} -> HTTP {e.code}") from None
    except Exception:
        raise Fail(f"{method} {where} failed (network or unreadable answer)") from None


def pages(path):
    while path:
        page = call("GET", path)
        if not isinstance(page.get("data"), list):
            raise Fail("unexpected API answer")
        yield page
        path = (page.get("links") or {}).get("next")


def items(path):
    for page in pages(path):
        yield from page["data"]


def product():
    if os.environ.get("PIGTV_CI_PRODUCT_ID"):
        return os.environ["PIGTV_CI_PRODUCT_ID"]
    ids = [p["id"] for p in items("/v1/ciProducts?limit=200")]
    if len(ids) != 1:
        raise Fail(f"{len(ids)} Xcode Cloud products: set PIGTV_CI_PRODUCT_ID")
    return ids[0]


def workflow(pid):
    for w in items(f"/v1/ciProducts/{pid}/workflows?limit=200"):
        if w["attributes"].get("name") == workflow_name():
            return w["id"]
    raise Fail(f'no workflow named "{workflow_name()}"')


def describe(run):
    a = run.get("attributes") or {}
    return f"run {a.get('number')} {run['id']} {a.get('executionProgress')}/{a.get('completionStatus') or '-'}"


def tag_ref(pid, tag):
    """The id of App Store Connect's git reference for refs/tags/<tag>, or None while it does not see the tag."""
    repos = call("GET", f"/v1/ciProducts/{pid}/primaryRepositories").get("data") or []
    if len(repos) != 1:
        raise Fail(f"{len(repos)} primary repositories for the product")
    return next((r["id"] for r in items(f"/v1/scmRepositories/{repos[0]['id']}/gitReferences?limit=200")
                 if (r.get("attributes") or {}).get("canonicalName") == f"refs/tags/{tag}"), None)


def run_for_tag(wid, tag, ref_id):
    """Every run of the workflow, all pages, matched on its own git reference: the tag's reference id, or an
    included reference named refs/tags/<tag>. While App Store Connect does not list the tag's reference, a run
    whose reference the answer does not name is an error, never a miss, so it can't lead to a second run."""
    want = f"refs/tags/{tag}"
    unnamed = False
    for page in pages(f"/v1/ciWorkflows/{wid}/buildRuns?limit=200&include=sourceBranchOrTag"):
        named = {r["id"]: (r.get("attributes") or {}).get("canonicalName") for r in page.get("included", [])
                 if r.get("type") == "scmGitReferences"}
        for run in page["data"]:
            ref = (((run.get("relationships") or {}).get("sourceBranchOrTag") or {}).get("data") or {}).get("id")
            if ref and (ref == ref_id or named.get(ref) == want):
                return run
            unnamed = unnamed or (ref_id is None and bool(ref) and ref not in named)
    if unnamed:
        raise Fail("a run's git reference is not named in the answer: check App Store Connect")
    return None


def find(tag):
    pid = product()
    wid = workflow(pid)
    run = run_for_tag(wid, tag, tag_ref(pid, tag))
    if run:
        print(describe(run))
        return FOUND
    return NONE


def start(tag):
    pid = product()
    wid = workflow(pid)
    ref = tag_ref(pid, tag)
    if not ref:
        raise Fail(f"App Store Connect does not see refs/tags/{tag} yet")
    run = run_for_tag(wid, tag, ref)  # the last check, right before starting (no lock: one person releases)
    if run:
        print(describe(run))
        return FOUND
    try:
        answer = call("POST", "/v1/ciBuildRuns", {"data": {"type": "ciBuildRuns", "relationships": {
            "workflow": {"data": {"type": "ciWorkflows", "id": wid}},
            "sourceBranchOrTag": {"data": {"type": "scmGitReferences", "id": ref}}}}})
        run = answer["data"]
        if run.get("type") != "ciBuildRuns" or not run.get("id"):
            raise ValueError
        print(describe(run))
        return FOUND
    except Exception:
        raise Fail("the start request was sent but its answer is unclear: check App Store Connect", UNCLEAR) from None


def main(argv):
    if len(argv) != 3 or argv[1] not in ("find", "start") or not argv[2].startswith("tf/") \
            or not argv[2][3:].isdigit():
        raise Fail("usage: asc-ci.py find|start tf/<build>")
    load_env()
    return find(argv[2]) if argv[1] == "find" else start(argv[2])


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except Fail as f:
        print(f"asc-ci: {f}", file=sys.stderr)
        sys.exit(f.code)
    except Exception as e:
        print(f"asc-ci: unexpected error ({type(e).__name__})", file=sys.stderr)
        sys.exit(ERROR)
