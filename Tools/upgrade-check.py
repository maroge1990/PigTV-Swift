#!/usr/bin/env python3
"""Restructure phase 2 upgrade check (PigTV docs/specs/restructure-plan.md): the new build installed over the old one keeps
the sign-in and this device's settings.

  python3 Tools/upgrade-check.py <old> <new> [tv] [iphone] [ipad]        (commits; default: all three devices)

For each device, on the Mac's simulator, against a stub server this script runs on 127.0.0.1 (never a real one):
  1. <old> is built (Debug), installed fresh and launched with a saved sign-in, written by its own code
     (PIGTV_UI_TEST_LAUNCH=saved): the stub must see its token.
  2. The app and the simulator are stopped, and settings are written into the app's preferences, with a file beside them.
  3. <new> is built, installed over it and launched plainly: the stub must see the same token (the Keychain item and the
     server address were read), and afterwards every setting and the file must be as they were.
The stub's port is new each time, so a sign-in left by an earlier run cannot pass for this one's. Follows, favourites and
resume points live on the server and are asked for with that sign-in. Screenshots of <new> go to build/upgrade-check/.
Hold the Mac's gate lock while it runs. Exit 1 when anything was lost.
"""
import http.server
import json
import os
import plistlib
import shutil
import subprocess
import sys
import threading
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "build", "upgrade-check")
APP = "au.markrogers.PigTV"
TOKEN = "Bearer fixture"  # LaunchFixture.applySavedSignIn
DEVICES = {"tv": ("tvOS", "Apple TV 4K (3rd generation)"), "iphone": ("iOS", "iPhone 17e"), "ipad": ("iOS", "iPad Pro 13-inch")}
SETTINGS = {
    "pigtv.appearance": "dark",
    "pigtv.guide.filter": "favourites",
    "pigtv.recordings.autoSkip": True,
    "pigtv.search.recent": ["upgrade check"],
    "pigtv.upgradeCheck.resume.offline": {"position": 754.5, "revision": "upgrade-check"},
}
MARKER = os.path.join("Library", "Caches", "upgrade-check.txt")
ANSWERS = {
    "/api/info": {"name": "PigTV", "version": "3.14.0", "build": "9999", "apiVersion": 1,
                  "features": {"library": True, "playbackResolve": True}},
    "/api/auth/me": {"id": 1, "username": "upgrade-check", "role": "user"},
}


class Stub(http.server.BaseHTTPRequestHandler):
    """Answers the sign-in restore; everything else is a 404. `seen` = (path, Authorization) of each request."""
    seen = []

    def answer(self):
        path = self.path.split("?")[0]
        Stub.seen.append((path, self.headers.get("Authorization")))
        body = json.dumps(ANSWERS.get(path, {"error": "not in the stub"})).encode()
        self.send_response(200 if path in ANSWERS else 404)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    do_GET = do_POST = do_PUT = do_DELETE = answer

    def log_message(self, *args):
        pass


def run(*args, env=None, check=True, cwd=None):
    result = subprocess.run(args, capture_output=True, text=True, env=env, cwd=cwd)
    if check and result.returncode != 0:
        sys.exit("upgrade-check: %s failed:\n%s" % (" ".join(args[:4]), (result.stdout + result.stderr)[-3000:]))
    return result.stdout.strip()


def simctl(*args, **kwargs):
    return run("xcrun", "simctl", *args, **kwargs)


def simulator(platform, name):
    """The udid of the newest runtime's device whose name starts with `name`."""
    runtimes = json.loads(simctl("list", "devices", "available", "-j"))["devices"]

    def version(runtime):
        return [int(n) for n in runtime.rsplit("%s-" % platform, 1)[1].split("-")]
    for runtime in sorted((r for r in runtimes if ".%s-" % platform in r), key=version, reverse=True):
        for device in runtimes[runtime]:
            if device["name"].startswith(name):
                return device["udid"]
    sys.exit("upgrade-check: no %s simulator named %s" % (platform, name))


def build(rev, label, platform):
    """Builds `rev` in its own worktree. -> the .app, kept under OUT."""
    app = os.path.join(OUT, "%s-%s.app" % (label, platform))
    if os.path.isdir(app):
        return app
    tree, derived = os.path.join(OUT, "src-" + label), os.path.join(OUT, "dd")
    if not os.path.isdir(tree):
        run("git", "-C", ROOT, "worktree", "add", "--detach", tree, rev)
    run("xcodebuild", "-quiet", "-project", "PigTV.xcodeproj", "-scheme", "PigTV", "-configuration", "Debug",
        "-destination", "generic/platform=%s Simulator" % platform, "-derivedDataPath", derived, "build", cwd=tree)
    products = os.path.join(derived, "Build", "Products")
    built = [os.path.join(products, d, "PigTV.app") for d in os.listdir(products) if d.startswith("Debug-")]
    shutil.move(next(p for p in built if os.path.isdir(p)), app)
    shutil.rmtree(derived)
    return app


def container(udid):
    return simctl("get_app_container", udid, APP, "data")


def boot(udid):
    simctl("boot", udid, check=False)
    simctl("bootstatus", udid, "-b")


def stop(udid):
    """The app, then the simulator: its preferences are then on disk, and nothing caches them."""
    simctl("terminate", udid, APP, check=False)
    simctl("shutdown", udid)


def wait_for_token(seconds=90):
    """True once a request to auth/me carried the fixture's token."""
    until = time.time() + seconds
    while time.time() < until:
        if ("/api/auth/me", TOKEN) in Stub.seen:
            return True
        time.sleep(1)
    return False


def check(device, old, new):
    platform, name = DEVICES[device]
    udid = simulator(platform, name)
    apps = [build(old, "old", platform), build(new, "new", platform)]
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Stub)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    address = "http://127.0.0.1:%d" % server.server_port
    problems = []
    try:
        boot(udid)
        simctl("uninstall", udid, APP, check=False)
        simctl("install", udid, apps[0])
        Stub.seen.clear()
        simctl("launch", udid, APP, env=dict(os.environ, SIMCTL_CHILD_PIGTV_UI_TEST_LAUNCH="saved",
                                             SIMCTL_CHILD_PIGTV_UI_TEST_LAUNCH_SERVER=address))
        if not wait_for_token():
            return ["the old build never signed in to the stub (nothing was checked); it asked for %s" % Stub.seen]
        data = container(udid)
        stop(udid)
        preferences = os.path.join(data, "Library", "Preferences", APP + ".plist")
        with open(preferences, "rb") as f:
            before = plistlib.load(f)
        if before.get("pigtv.server") != address:
            return ["the old build did not save the stub's address (nothing was checked)"]
        before.update(SETTINGS)
        with open(preferences, "wb") as f:
            plistlib.dump(before, f, fmt=plistlib.FMT_BINARY)
        os.makedirs(os.path.dirname(os.path.join(data, MARKER)), exist_ok=True)
        with open(os.path.join(data, MARKER), "w") as f:
            f.write(address)

        boot(udid)
        simctl("install", udid, apps[1])
        Stub.seen.clear()
        simctl("launch", udid, APP)
        if not wait_for_token():
            problems.append("the new build did not use the saved sign-in; it asked for %s" % Stub.seen)
        time.sleep(8)  # past the splash
        simctl("io", udid, "screenshot", os.path.join(OUT, device + ".png"), check=False)
        data = container(udid)
        stop(udid)
        with open(os.path.join(data, "Library", "Preferences", APP + ".plist"), "rb") as f:
            after = plistlib.load(f)
        for key, value in dict(SETTINGS, **{"pigtv.server": address}).items():
            if after.get(key) != value:
                problems.append("%s was %r, is now %r" % (key, value, after.get(key)))
        lost = sorted(set(before) - set(after))
        if lost:
            problems.append("preferences gone: %s" % ", ".join(lost))
        if not os.path.exists(os.path.join(data, MARKER)):
            problems.append("the app's files were not kept")
    finally:
        server.shutdown()
        server.server_close()
        simctl("shutdown", udid, check=False)
    return problems


def main():
    args = sys.argv[1:]
    devices = args[2:] or list(DEVICES)
    if len(args) < 2 or any(d not in DEVICES for d in devices):
        sys.exit(__doc__)
    os.environ.setdefault("DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer")
    shutil.rmtree(OUT, ignore_errors=True)
    run("git", "-C", ROOT, "worktree", "prune")
    os.makedirs(OUT)
    failed = False
    try:
        for device in devices:
            problems = check(device, args[0], args[1])
            failed = failed or bool(problems)
            print("upgrade-check: %-6s %s" % (device, "FAILED" if problems else "kept the sign-in and %d settings" % (len(SETTINGS) + 1)))
            for problem in problems:
                print("   " + problem)
    finally:
        for name in os.listdir(OUT):
            if not name.endswith(".png"):
                shutil.rmtree(os.path.join(OUT, name), ignore_errors=True)
        run("git", "-C", ROOT, "worktree", "prune")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
