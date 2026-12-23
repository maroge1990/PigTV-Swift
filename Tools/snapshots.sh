#!/bin/sh
# Restructure phase 0 [R1-M1] (PigTV docs/specs/restructure-plan.md): the snapshot baseline and its comparison.
#
#   sh Tools/snapshots.sh capture <label>          every screenshot suite (Tools/test.sh VISUAL, SnapshotBaselineUITests
#                                                   among them) on each device, light and dark where a suite sets it; the
#                                                   shots go to build/snapshots/<label>/<device>/<attachment name>.png
#   sh Tools/snapshots.sh compare <base> <cand> [<base-2>]
#                                                   Tools/snapshot-diff.swift per device; <base-2> (a second capture of the
#                                                   baseline's build) masks what changes by itself (a spinner).
#                                                   Diff images go to build/snapshots/<cand>-vs-<base>/<device>/.
#
# A build against the last release, without taking the last release's pictures again (Mark, 23 Dec 2026):
#   sh Tools/snapshots.sh reference                every screen of SnapshotBaselineUITests in dark (the 13-inch iPad in
#                                                   landscape too), twice (the second is the mask), kept in the store as
#                                                   this commit's pictures
#   sh Tools/snapshots.sh check [<commit>]         takes the screens the change since <commit> (default: the newest ancestor
#                                                   in the store) can reach (Tools/snapshot-select.py) and compares them with
#                                                   the store's. Exit 0: all match. 1: some differ, look at them. 2: nothing
#                                                   was compared
#   sh Tools/snapshots.sh accept                   after a check, once every difference is as intended: this commit's
#                                                   pictures = the stored ones with those just taken in their place
# PIGTV_SNAPSHOT_ALL=1: check takes every screen. The store: PIGTV_SNAPSHOT_STORE, default ~/pigtv-build/pictures.
#
# The app runs on a fixed clock and time zone (Tools/snapshot-clock.c), so a picture is the same at any hour; a run whose
# app did not have that clock fails. PIGTV_SNAPSHOT_CLOCK=real turns it off (capture only).
#
# Devices (PIGTV_SNAPSHOT_DEVICES, default "tv ipad13 ipad11 iphone"): the Apple TV the gate uses, the first iPad 13-inch
# and 11-inch and iPhone 17e (PIGTV_SNAPSHOT_SIM_<DEVICE> names one). Pinned: a baseline is only compared with a capture
# on the same simulators and runtimes, recorded in build/snapshots/<label>/conditions.txt. One simulator at a time (8 GB Mac).
# Baselines are re-recorded only by this command; never during a gate.
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
CMD="${1:-}"
ROOT="build/snapshots"
DEVICES="${PIGTV_SNAPSHOT_DEVICES:-tv ipad13 ipad11 iphone}"
CLOCK="${PIGTV_SNAPSHOT_CLOCK:-fixed}"
# The fixed moment: Wednesday 16 December 2026, 7:42:05 pm in Sydney, well inside a Guide half hour. Changing it, or the
# library, makes every stored picture stale (conditions.txt): take a new reference.
CLOCK_AT=1797410525
CLOCK_ZONE="Australia/Sydney"
CLOCK_BAR="2026-12-16T08:42:00.000Z"
APP_ID="au.markrogers.PigTV"

sim_for() {
    eval "chosen=\${PIGTV_SNAPSHOT_SIM_$(echo "$1" | tr '[:lower:]' '[:upper:]'):-}"
    if [ -n "$chosen" ]; then echo "$chosen"; return; fi
    list="$(xcrun simctl list devices available 2>/dev/null | sed -nE 's/^ +(.*) \([0-9A-F-]{36}\).*$/\1/p')"
    case "$1" in
        tv) echo "Apple TV 4K (3rd generation)" ;;
        ipad13) echo "$list" | grep -E '^iPad.*13-inch' | head -1 ;;
        ipad11) echo "$list" | grep -E '^iPad.*11-inch' | head -1 ;;
        iphone) echo "$list" | grep -qx "iPhone 17e" && echo "iPhone 17e" || echo "$list" | grep -E '^iPhone' | head -1 ;;
        *) echo "" ;;
    esac
}

# The id of the simulator called $1, on the newest runtime that has one: a name alone is refused when Xcode's newest runtime
# has no such device, and is ambiguous when two have.
sim_id() {
    xcrun simctl list devices available --json | /usr/bin/python3 -c '
import json, re, sys
found = [([int(n) for n in re.findall(r"\d+", runtime)], d["udid"]) for runtime, devices in json.load(sys.stdin)["devices"].items()
         for d in devices if d["name"] == sys.argv[1]]
print(max(found)[1] if found else "")' "$1"
}

# Why tests failed: xcodebuild says only which.
failures() {
    xcrun xcresulttool get test-results summary --path "$1" 2>/dev/null | /usr/bin/python3 -c '
import json, sys
for f in json.load(sys.stdin).get("testFailures", [])[:20]: print("   FAILED %s: %s" % (f.get("testName"), f.get("failureText", "")[:500]))' || true
}

# The built .xctestrun with the fixed clock in the app's launch environment, written beside it. $1 the simulator SDK, $2 the
# file each launch writes the time it read to.
clocked_run() {
    products="$(xcodebuild -project PigTV.xcodeproj -scheme PigTV -showBuildSettings -json 2>/dev/null \
        | /usr/bin/python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["buildSettings"]["BUILD_DIR"])')"
    built="$(ls -t "$products"/*"$1"*.xctestrun 2>/dev/null | grep -v /pictures- | head -1)"
    [ -n "$built" ] || { echo "snapshots: no .xctestrun for $1 in $products" >&2; return 1; }
    lib="$(pwd)/$ROOT/clock-$1.dylib"
    case "$1" in appletvsimulator) os=tvos ;; *) os=ios ;; esac
    xcrun --sdk "$1" clang -dynamiclib -O2 -Wall -Werror -target "$(uname -m)-apple-${os}26.5-simulator" \
        -framework CoreFoundation Tools/snapshot-clock.c -o "$lib" || return 1
    /usr/bin/python3 - "$built" "$products/pictures-$1.xctestrun" "$lib" "$2" "$CLOCK_AT" "$CLOCK_ZONE" <<'PY'
import plistlib, sys
source, dest, lib, proof, at, zone = sys.argv[1:]
with open(source, "rb") as f:
    run = plistlib.load(f)
targets = [t for c in run.get("TestConfigurations", []) for t in c["TestTargets"]] or [v for v in run.values() if isinstance(v, dict)]
found = 0
for t in targets:
    if "UITargetAppPath" not in t:
        continue
    env = t.setdefault("UITargetAppEnvironmentVariables", {})
    env["DYLD_INSERT_LIBRARIES"] = ":".join(x for x in (env.get("DYLD_INSERT_LIBRARIES"), lib) if x)
    env.update(PIGTV_CLOCK_AT=at, PIGTV_CLOCK_PROOF=proof, TZ=zone)
    # The tests that move a fixture's times to now need the app's now (UIFixture.now).
    t.setdefault("EnvironmentVariables", {}).update(PIGTV_CLOCK_AT=at, TZ=zone)
    found += 1
if not found:
    sys.exit("snapshots: no UI test target in " + source)
with open(dest, "wb") as f:
    plistlib.dump(run, f)
print(dest)
PY
}

# At least one launch wrote the time it read, and none read a time away from the fixed moment.
clock_held() {
    /usr/bin/python3 - "$1" "$CLOCK_AT" <<'PY'
import os, sys
lines = open(sys.argv[1]).read().splitlines() if os.path.exists(sys.argv[1]) else []
off = [l for l in lines if abs(float(l.rsplit(" ", 1)[1]) - float(sys.argv[2])) > 5]
print("   fixed clock: %d launches, %d off" % (len(lines), len(off)))
sys.exit(0 if lines and not off else 1)
PY
}

capture() {
    label="$1"
    [ -n "$label" ] || { echo "usage: snapshots.sh capture <label>" >&2; exit 2; }
    out="$ROOT/$label"
    rm -rf "build/snapshots/${label:?}"; mkdir -p "$out"
    # PIGTV_SNAPSHOT_ONLY: these suites (or Suite/test) instead of all, for a part taken again.
    visual="${PIGTV_SNAPSHOT_ONLY:-$(sed -n 's/^VISUAL="\(.*\)"$/\1/p' Tools/test.sh)}"
    [ -n "$visual" ] || { echo "snapshots: no VISUAL list in Tools/test.sh" >&2; exit 1; }
    echo "commit $(git rev-parse HEAD)$(git diff --quiet HEAD || echo ' (+ uncommitted changes)')" > "$out/commit.txt"
    {
        xcodebuild -version | tr '\n' ' '; echo
        if [ "$CLOCK" = fixed ]; then echo "clock $CLOCK_AT $CLOCK_ZONE $(shasum Tools/snapshot-clock.c | cut -c1-12)"; else echo "clock real"; fi
    } > "$out/conditions.txt"
    status=0; ready=""
    for device in $DEVICES; do
        began="$(date +%s)"
        name="$(sim_for "$device")"
        udid="$(sim_id "$name")"
        [ -n "$udid" ] || { echo "snapshots: no simulator for $device" >&2; status=1; continue; }
        case "$device" in tv) platform="tvOS Simulator"; sdk=appletvsimulator ;; *) platform="iOS Simulator"; sdk=iphonesimulator ;; esac
        runtime="$(xcrun simctl list devices available | grep -B200 -F "($udid)" | grep -E '^-- ' | tail -1 || true)"
        echo "$device: $name $runtime" >> "$out/conditions.txt"
        echo "== snapshots: $device ($name)"
        set --
        for s in $visual; do set -- "$@" "-only-testing:PigTVUITests/$s"; done
        if [ -n "${LANDSCAPE:-}" ] && [ "$device" = ipad13 ]; then set -- "$@" "-only-testing:PigTVUITests/$LANDSCAPE"; fi
        result="$out/$device.xcresult"; proof="$(pwd)/$out/$device.clock"
        if [ "$CLOCK" = fixed ]; then
            case " $ready " in *" $sdk "*) ;; *)
                # shellcheck disable=SC2086
                xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "platform=$platform,id=$udid" \
                    build-for-testing ${PIGTV_SNAPSHOT_XCARGS:-} || { echo "snapshots: the build failed for $device" >&2; status=1; continue; }
                ready="$ready $sdk" ;;
            esac
            run="$(clocked_run "$sdk" "$proof")" || { status=1; continue; }
            xcrun simctl bootstatus "$udid" -b >/dev/null
            # A fresh app: what an earlier launch saved carries the real date.
            xcrun simctl uninstall "$udid" "$APP_ID" >/dev/null 2>&1 || true
            [ "$device" = tv ] || xcrun simctl status_bar "$udid" override --time "$CLOCK_BAR" --batteryState charged --batteryLevel 100
            took="$(date +%s)"
            xcodebuild -quiet -xctestrun "$run" -destination "platform=$platform,id=$udid" -resultBundlePath "$result" \
                test-without-building "$@" || { echo "snapshots: some screenshot tests failed on $device (shots kept)"; status=1; }
            [ "$device" = tv ] || xcrun simctl status_bar "$udid" clear >/dev/null 2>&1 || true
            clock_held "$proof" || { echo "snapshots: the app did not have the fixed clock on $device: these pictures can't be compared" >&2; status=1; }
        else
            took="$began"
            # shellcheck disable=SC2086
            xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "platform=$platform,id=$udid" \
                -resultBundlePath "$result" test "$@" ${PIGTV_SNAPSHOT_XCARGS:-} || { echo "snapshots: some screenshot tests failed on $device (shots kept)"; status=1; }
        fi
        ended="$(date +%s)"
        failures "$result"
        xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
        mkdir -p "$out/$device/raw"
        xcrun xcresulttool export attachments --path "$result" --output-path "$out/$device/raw" >/dev/null || status=1
        /usr/bin/python3 - "$out/$device" <<'PY' || status=1
import json, os, re, shutil, sys
folder = sys.argv[1]
raw = os.path.join(folder, "raw")
with open(os.path.join(raw, "manifest.json")) as f:
    manifest = json.load(f)
n = 0
for test in manifest:
    for a in test.get("attachments", []):
        src = os.path.join(raw, a["exportedFileName"])
        if not src.endswith(".png"):
            continue
        name = re.sub(r"_\d+_[0-9A-F-]{36}(?=\.png$)", "", a.get("suggestedHumanReadableName") or a["exportedFileName"])
        name = re.sub(r"[^A-Za-z0-9._-]+", "-", name)
        dest = os.path.join(folder, name)
        k = 2
        while os.path.exists(dest):
            dest = os.path.join(folder, name[:-4] + "-%d.png" % k); k += 1
        shutil.copyfile(src, dest); n += 1
shutil.rmtree(raw)
print("   %d shots" % n)
PY
        rm -rf "${result:?}"
        echo "   $device: ready in $((took - began)) s, taken in $((ended - took)) s"
    done
    echo "== snapshots: $out ($(find "$out" -name '*.png' | wc -l | tr -d ' ') shots)"
    return $status
}

compare() {
    base="$1"; cand="$2"; base2="${3:-}"
    [ -n "$base" ] && [ -n "$cand" ] || { echo "usage: snapshots.sh compare <base> <cand> [<base-2>]" >&2; exit 2; }
    bin="$(mktemp -d)"
    trap 'rm -rf "${bin:?}"' EXIT
    xcrun swiftc -O Tools/snapshot-diff.swift -o "$bin/snapshot-diff"
    status=0
    for dir in "$ROOT/$base"/*/; do
        device="$(basename "$dir")"
        case " $DEVICES " in *" $device "*) ;; *) echo "== $device: not taken"; continue ;; esac
        echo "== $device"
        set -- "$ROOT/$base/$device" "$ROOT/$cand/$device" --out "$ROOT/$cand-vs-$base/$device"
        [ -z "$base2" ] || set -- "$@" --noise "$ROOT/$base2/$device"
        [ -z "${PIGTV_SNAPSHOT_SCREENS:-}" ] || set -- "$@" --screens "$PIGTV_SNAPSHOT_SCREENS"
        "$bin/snapshot-diff" "$@" || status=1
    done
    return $status
}

# The store: <commit>/shots (the pictures), <commit>/again (a second capture, the mask), conditions.txt.
STORE="${PIGTV_SNAPSHOT_STORE:-$HOME/pigtv-build/pictures}"
standard() {
    [ "$CLOCK" = fixed ] || { echo "snapshots: only pictures on the fixed clock are kept" >&2; exit 2; }
    git diff --quiet HEAD || { echo "snapshots: commit first: pictures are kept by commit" >&2; exit 2; }
    HEAD="$(git rev-parse HEAD)"
    PIGTV_SNAPSHOT_ONLY="SnapshotBaselineUITests/testEveryFixtureScreenDark"
    LANDSCAPE="SnapshotBaselineUITests/testEveryFixtureScreenInLandscapeOnIPad"
    export TEST_RUNNER_PIGTV_SNAPSHOT_APPEARANCES=dark
}

# $1 the commit, $2 its pictures, $3 the second capture. Copied beside, then moved, so a stopped copy is never a reference.
keep() {
    commit="$1"
    mkdir -p "$STORE"
    part="$(mktemp -d "$STORE/part.XXXXXX")"
    cp -R "$2" "$part/shots"; cp -R "$3" "$part/again"; cp "$2/conditions.txt" "$part/"
    rm -rf "${STORE:?}/${commit:?}"
    mv "$part" "$STORE/$commit"
    echo "== snapshots: kept as $STORE/$commit"
}

reference() {
    standard
    capture reference || { echo "snapshots: not kept, the capture was not whole" >&2; exit 2; }
    capture reference-again || { echo "snapshots: not kept, the second capture was not whole" >&2; exit 2; }
    cmp "$ROOT/reference/conditions.txt" "$ROOT/reference-again/conditions.txt" || exit 2
    keep "$HEAD" "$ROOT/reference" "$ROOT/reference-again"
}

check() {
    standard
    from=""
    if [ -n "$1" ]; then
        from="$(git rev-parse "$1^{commit}")"
    else
        for commit in $(git rev-list --max-count=400 HEAD); do
            if [ -d "$STORE/$commit" ]; then from="$commit"; break; fi
        done
    fi
    [ -n "$from" ] && [ -d "$STORE/$from" ] || { echo "snapshots: no pictures of an earlier commit in $STORE: take them there with 'reference'" >&2; exit 2; }
    mkdir -p "$ROOT"; rm -f "$ROOT/checked.txt"
    screens="*"
    [ "${PIGTV_SNAPSHOT_ALL:-}" = 1 ] || screens="$(/usr/bin/python3 Tools/snapshot-select.py --base "$from")"
    [ -n "$screens" ] || screens="*"
    echo "== snapshots: against $from: $screens"
    if [ "$screens" = "-" ]; then
        echo "$from $HEAD none" > "$ROOT/checked.txt"
        echo "== snapshots: nothing to take"
        return 0
    fi
    PIGTV_SNAPSHOT_SCREENS="$screens"; [ "$screens" != "*" ] || PIGTV_SNAPSHOT_SCREENS=""
    export TEST_RUNNER_PIGTV_SNAPSHOT_SCREENS="$PIGTV_SNAPSHOT_SCREENS"
    capture check || { echo "snapshots: not compared, the capture was not whole" >&2; exit 2; }
    cmp "$STORE/$from/conditions.txt" "$ROOT/check/conditions.txt" || {
        echo "snapshots: not compared: another Xcode, simulator or clock than the stored pictures. Take a new reference at $from" >&2; exit 2; }
    rm -rf build/snapshots/stored build/snapshots/stored-again build/snapshots/check-vs-stored
    cp -R "$STORE/$from/shots" "$ROOT/stored"; cp -R "$STORE/$from/again" "$ROOT/stored-again"
    differs=0
    compare stored check stored-again || differs=1
    echo "$from $HEAD taken" > "$ROOT/checked.txt"
    return $differs
}

accept() {
    standard
    [ -f "$ROOT/checked.txt" ] || { echo "snapshots: run check first" >&2; exit 2; }
    read -r from checked what < "$ROOT/checked.txt"
    [ "$checked" = "$HEAD" ] || { echo "snapshots: the last check was of $checked, not of this commit" >&2; exit 2; }
    rm -rf build/snapshots/merged
    cp -R "$STORE/$from/shots" "$ROOT/merged"
    if [ "$what" = taken ]; then
        # The screen's old picture goes first: its name also says whether the screen had settled.
        (cd "$ROOT/check" && find . -name '*.png') | while read -r shot; do
            bare="${shot%.png}"; bare="${bare%-unsettled}"
            rm -f "$ROOT/merged/$bare.png" "$ROOT/merged/$bare-unsettled.png"
            cp "$ROOT/check/$shot" "$ROOT/merged/$shot"
        done
    fi
    keep "$HEAD" "$ROOT/merged" "$STORE/$from/again"
}

case "$CMD" in
    capture) capture "${2:-}" ;;
    compare) compare "${2:-}" "${3:-}" "${4:-}" ;;
    reference) reference ;;
    check) check "${2:-}" ;;
    accept) accept ;;
    *) echo "usage: sh Tools/snapshots.sh capture <label> | compare <base> <cand> [<base-2>] | reference | check [<commit>] | accept" >&2; exit 2 ;;
esac
