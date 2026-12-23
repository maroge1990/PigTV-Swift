#!/usr/bin/env python3
"""The files behind Tools/snapshots.sh reference | check | accept: is a set of pictures whole, what was compared, what is kept.

    whole  <set> --devices "tv ipad13" [--screens a,b]     every picture that should be there is, once, readable, and every launch
                                                            had the fixed clock (<set>/<device>.clock); else says what is not, exit 1
    digests <stored> <set>                                  both sides, before a comparison
    record <stored> <set> <results> <out> --from C --head C --before D  after a whole comparison: its verdicts, and a digest of both
                                                            sides, if they are still what it compared; else exit 1
    differ <out> --head C <stored> <set>                    the screens that did not match, comma separated ("-": none), if the
                                                            record is of this commit and of exactly these pictures; else exit 1
    screens (a suite's text on stdin) | from <record>      its screens, comma separated | the commit the record compared with
    merge  <stored> <set> <again> <record> <out>            the stored pairs, with the pictures that did not match replaced by the new
                                                            pair (<set>, <again>: two captures of the same build)

A stored set is <stored>/shots and <stored>/again: a pair of captures of ONE build for each picture, so what differs within a
pair is only what moves by itself. A picture that matched keeps its old pair: small changes can't add up unseen.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SUITE = "PigTVUITests/SnapshotBaselineUITests.swift"
APPEARANCE = os.environ.get("PIGTV_SNAPSHOT_APPEARANCE") or "dark"
LANDSCAPE = ("ipad13",)  # Tools/snapshots.sh runs the landscape test on these
PNG = b"\x89PNG\r\n\x1a\n"


def screens_in(text):
    m = re.search(r"static let screens = \[(.*?)\]", text, re.S)
    names = re.findall(r'"([\w-]+)"', m.group(1)) if m else []
    if not names:
        sys.exit("snapshots: the suite's list of screens cannot be read")
    return names


def screens_of_suite():
    with open(os.path.join(ROOT, SUITE), encoding="utf-8") as f:
        return screens_in(f.read())


def expected(device, screens):
    """{picture: its screen}, as SnapshotBaselineUITests names them."""
    out = {"%s-%s-%s" % (device, s, APPEARANCE): s for s in screens}
    if device in LANDSCAPE:
        out.update({"%s-%s-landscape-%s" % (device, s, APPEARANCE): s for s in screens})
    return out


def shots(folder):
    """{picture: [files]}; "-unsettled" says only that the screen kept moving."""
    out = {}
    for name in sorted(os.listdir(folder)) if os.path.isdir(folder) else []:
        if name.endswith(".png"):
            key = re.sub(r"-unsettled$", "", name[:-4])
            out.setdefault(key, []).append(os.path.join(folder, name))
    return out


def moving(folder, key):
    """The extra pictures of one that never settled, which say where it moves (Tools/snapshot-diff.swift masks that)."""
    beside = os.path.join(folder, "moving")
    named = re.compile(re.escape(key) + r"-moving-\d+\.png$")
    return [os.path.join(beside, n) for n in sorted(os.listdir(beside)) if named.match(n)] if os.path.isdir(beside) else []


def keep(folder, key, files, out):
    shutil.copy(files[0], out)
    for path in moving(folder, key):
        os.makedirs(os.path.join(out, "moving"), exist_ok=True)
        shutil.copy(path, os.path.join(out, "moving"))


def problems(folder, devices, screens, at=None):
    found = []
    for device in devices:
        want, have = expected(device, screens), shots(os.path.join(folder, device))
        for key in sorted(set(want) | set(have)):
            files = have.get(key, [])
            if key not in want:
                found.append("%s: not one of the pictures asked for" % key)
            elif len(files) != 1:
                found.append("%s: %s" % (key, "missing" if not files else "there %d times" % len(files)))
            else:
                with open(files[0], "rb") as f:
                    if f.read(8) != PNG:
                        found.append("%s: not a picture" % key)
        if at is None:
            continue
        # One line per launch: <time read> <screen> <appearance>. As many launches of each screen as pictures of it, no fewer, no more.
        launches = {}
        path = os.path.join(folder, device + ".clock")
        for line in open(path, encoding="utf-8").read().splitlines() if os.path.exists(path) else []:
            m = re.match(r"^(\d+) (\S+) (\S+)$", line)
            if not m or abs(int(m.group(1)) - at) > 5:
                found.append("%s: a launch without the fixed clock (%s)" % (device, line[:80]))
            else:
                launches[(m.group(2), m.group(3))] = launches.get((m.group(2), m.group(3)), 0) + 1
        need = {}
        for screen in want.values():
            need[(screen, APPEARANCE)] = need.get((screen, APPEARANCE), 0) + 1
        for key in sorted(set(need) | set(launches)):
            if need.get(key, 0) != launches.get(key, 0):
                found.append("%s: %s was launched on the fixed clock %d times, not %d" % (device, key[0], launches.get(key, 0), need.get(key, 0)))
    return found


def digest(folder):
    h = hashlib.sha256()
    for where, folders, names in os.walk(folder):
        folders.sort()
        for name in sorted(names):
            path = os.path.join(where, name)
            if name.endswith(".png"):
                h.update(os.path.relpath(path, folder).encode() + b"\0")
                with open(path, "rb") as f:
                    h.update(hashlib.sha256(f.read()).digest())
    return h.hexdigest()


def cmd_whole(a):
    names = screens_of_suite()
    chosen = a.screens.split(",") if a.screens else names
    unknown = sorted(set(chosen) - set(names)) if not a.any_screens else []
    found = ["%s is not a screen" % s for s in unknown] + problems(a.set, a.devices.split(), chosen, a.at)
    for line in found[:40]:
        print("   NOT WHOLE %s" % line)
    sys.exit(1 if found else 0)


def both(a):
    return digest(a.stored) + " " + digest(a.set)


def cmd_record(a):
    if both(a) != a.before:
        sys.exit("snapshots: the pictures changed while they were compared (another run?): run check again")
    verdicts = {}
    with open(a.results, encoding="utf-8") as f:
        for line in f:
            verdict, key = line.rstrip("\n").split("\t")
            verdicts[key] = verdict
    # The fingerprints of what was compared, not read again: what is put there from now on does not match them.
    stored, taken = a.before.split()
    with open(a.out, "w", encoding="utf-8") as f:
        json.dump({"from": getattr(a, "from"), "head": a.head, "stored": stored, "taken": taken,
                   "devices": a.devices, "verdicts": verdicts}, f, indent=1, sort_keys=True)


def read_record(path, head, stored, taken):
    with open(path, encoding="utf-8") as f:
        r = json.load(f)
    if r["head"] != head:
        sys.exit("snapshots: the last check was of %s, not of this commit" % r["head"])
    if r["stored"] != digest(stored) or r["taken"] != digest(taken):
        sys.exit("snapshots: these are not the pictures the last check compared: run check again")
    return r


def screen_of(key):
    parts = key.split("-")[1:-1]
    return "-".join(parts[:-1] if parts[-1:] == ["landscape"] else parts)


def cmd_differ(a):
    r = read_record(a.record, a.head, a.stored, a.set)
    # A screen that is gone from the suite has no new picture to take.
    names = set(screens_of_suite())
    print(",".join(sorted(set(screen_of(k) for k, v in r["verdicts"].items() if v != "ok") & names)) or "-")


def cmd_merge(a):
    with open(a.record, encoding="utf-8") as f:
        r = json.load(f)
    if r["taken"] != digest(a.set) or r["stored"] != digest(a.stored):
        sys.exit("snapshots: these are not the pictures the last check compared: run check again")
    names = set(screens_of_suite())
    differs = set(k for k, v in r["verdicts"].items() if v != "ok")
    for side, new in (("shots", a.set), ("again", a.again)):
        for device in r["devices"].split():
            out = os.path.join(a.out, side, device)
            os.makedirs(out)
            old, taken = os.path.join(a.stored, side, device), os.path.join(new, device)
            for key, files in shots(old).items():
                if screen_of(key) in names and key not in differs:
                    keep(old, key, files, out)
            for key, files in shots(taken).items():
                if key in differs:
                    keep(taken, key, files, out)
    if r["taken"] != digest(a.set) or r["stored"] != digest(a.stored):
        sys.exit("snapshots: the pictures changed while they were copied: run check again")
    found = [p for side in ("shots", "again") for p in problems(os.path.join(a.out, side), r["devices"].split(), sorted(names))]
    for line in found[:40]:
        print("   NOT WHOLE %s" % line)
    sys.exit(1 if found else 0)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    w = sub.add_parser("whole")
    w.add_argument("set")
    w.add_argument("--devices", required=True)
    w.add_argument("--screens")
    w.add_argument("--any-screens", action="store_true", help="the names are another commit's")
    w.add_argument("--at", type=int, help="the fixed moment: check the launches too")
    w.set_defaults(fn=cmd_whole)
    r = sub.add_parser("record")
    for name in ("stored", "set", "results", "out"):
        r.add_argument(name)
    b = sub.add_parser("digests")
    b.add_argument("stored")
    b.add_argument("set")
    b.set_defaults(fn=lambda a: print(both(a)))
    for name in ("--from", "--head", "--devices", "--before"):
        r.add_argument(name, required=True)
    r.set_defaults(fn=cmd_record)
    d = sub.add_parser("differ")
    d.add_argument("record")
    d.add_argument("stored")
    d.add_argument("set")
    d.add_argument("--head", required=True)
    d.set_defaults(fn=cmd_differ)
    sub.add_parser("screens").set_defaults(fn=lambda a: print(",".join(screens_in(sys.stdin.read()))))
    o = sub.add_parser("from")
    o.add_argument("record")
    o.set_defaults(fn=lambda a: print(json.load(open(a.record, encoding="utf-8"))["from"]))
    m = sub.add_parser("merge")
    for name in ("stored", "set", "again", "record", "out"):
        m.add_argument(name)
    m.set_defaults(fn=cmd_merge)
    a = ap.parse_args()
    a.fn(a)


if __name__ == "__main__":
    main()
