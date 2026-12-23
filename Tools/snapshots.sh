#!/bin/sh
# Restructure phase 0 [R1-M1] (PigTV docs/specs/restructure-plan.md): the snapshot baseline and its comparison.
#
#   sh Tools/snapshots.sh capture <label>          every screenshot suite (Tools/test.sh VISUAL, SnapshotBaselineUITests
#                                                   among them) on each device, light and dark where a suite sets it; the
#                                                   shots go to build/snapshots/<label>/<device>/<attachment name>.png
#   sh Tools/snapshots.sh compare <base> <cand> [<base-2>]
#                                                   Tools/snapshot-diff.swift per device; <base-2> (a second capture of the
#                                                   baseline's build) masks what changes by itself (a caret);
#                                                   the two sets' <device>/moving/ pictures do so for a spinner.
#                                                   Diff images go to build/snapshots/<cand>-vs-<base>/<device>/.
#
# A build against the last release, without taking the last release's pictures again (Mark, 23 Dec 2026):
#   sh Tools/snapshots.sh reference                every screen of SnapshotBaselineUITests in dark (the 13-inch iPad in
#                                                   landscape too), twice (the second is the mask), kept in the store as
#                                                   this commit's pictures
#   sh Tools/snapshots.sh check [<commit>]         takes the screens the change since <commit> (default: the newest ancestor
#                                                   in the store) can reach (Tools/snapshot-select.py) and compares them with
#                                                   the store's. Exit 0: all match. 1: some differ, look at them. 2: it could
#                                                   not compare. 3: nothing to take, no picture shows what changed
#   sh Tools/snapshots.sh accept                   after a check, once every difference is as intended: takes the screens that
#                                                   differed a second time (each picture's mask is a pair of one build) and keeps
#                                                   this commit's pictures: those, and the stored pairs of all that matched
# Every picture that should be there is accounted for, on both sides, before anything is compared or kept (Tools/snapshot-store.py).
# PIGTV_SNAPSHOT_ALL=1: check takes every screen. The store: PIGTV_SNAPSHOT_STORE, default ~/pigtv-build/pictures.
# PIGTV_SNAPSHOT_APPEARANCE=light: reference, check and accept in light mode, with pictures of their own (<store>/light); a run each.
#
# The app runs on a fixed clock and time zone (Tools/snapshot-clock.c), so a picture is the same at any hour; a run whose
# app did not have that clock fails. PIGTV_SNAPSHOT_CLOCK=real turns it off (capture only).
#
# Devices (PIGTV_SNAPSHOT_DEVICES, default "tv ipad13 ipad11 iphone"): the Apple TV the gate uses, the first iPad 13-inch
# and 11-inch and iPhone 17e (PIGTV_SNAPSHOT_SIM_<DEVICE> names one). Pinned: a baseline is only compared with a capture
# on the same simulators and runtimes, recorded in build/snapshots/<label>/conditions.txt. One simulator at a time (8 GB Mac).
# Baselines are re-recorded only by this command; never during a gate.
set -eu
export PYTHONDONTWRITEBYTECODE=1 # nothing new in the checkout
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

# Why the app crashed, if it did since the file $1 was written: its reports' reason and the crashed thread's first frames.
crashes() {
    find "$HOME/Library/Logs/DiagnosticReports" -maxdepth 1 -name 'PigTV-*.ips' -newer "$1" 2>/dev/null | head -5 | while read -r report; do
        /usr/bin/python3 - "$report" <<'PY' || true
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    f.readline()
    r = json.load(f)
print("   CRASHED %s: %s %s" % (sys.argv[1], r.get("exception"), r.get("asi", "")))
images = r.get("usedImages", [])
for t in r.get("threads", []):
    for frame in t.get("frames", [])[:15] if t.get("triggered") else []:
        print("      %s %s" % (images[frame["imageIndex"]].get("name"), frame.get("symbol", frame.get("imageOffset"))))
PY
    done
}

# This checkout's own products, so a picture can only be of the app just built.
DERIVED="$(pwd)/$ROOT/derived"

# The .xctestrun just built, with the fixed clock in the app's launch environment, written beside it. $1 the simulator SDK, $2 the
# file each launch writes the time it read to.
clocked_run() {
    products="$DERIVED/Build/Products"
    built="$(ls "$products"/*"$1"*.xctestrun 2>/dev/null | grep -v '/pictures-[^/]*$' || true)"
    [ "$(echo "$built" | grep -c .)" = 1 ] || { echo "snapshots: not one .xctestrun for $1 in $products: $built" >&2; return 1; }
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
        echo "build arguments: ${PIGTV_SNAPSHOT_XCARGS:-none}"
        if [ "$CLOCK" = fixed ]; then echo "clock $CLOCK_AT $CLOCK_ZONE $(shasum Tools/snapshot-clock.c | cut -c1-12)"; else echo "clock real"; fi
    } > "$out/conditions.txt"
    status=0; ready=""
    for device in $DEVICES; do
        # Pictures to keep or check are all or nothing: no use going on to the next device.
        if [ "$status" != 0 ] && [ -n "${WHOLE:-}" ]; then break; fi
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
        : > "$out/$device.began"
        result="$out/$device.xcresult"; proof="$(pwd)/$out/$device.clock"
        if [ "$CLOCK" = fixed ]; then
            case " $ready " in *" $sdk "*) ;; *)
                rm -f build/snapshots/derived/Build/Products/*"$sdk"*.xctestrun
                # shellcheck disable=SC2086
                xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "platform=$platform,id=$udid" \
                    -derivedDataPath "$DERIVED" build-for-testing ${PIGTV_SNAPSHOT_XCARGS:-} || { echo "snapshots: the build failed for $device" >&2; status=1; continue; }
                ready="$ready $sdk" ;;
            esac
            run="$(clocked_run "$sdk" "$proof")" || { status=1; continue; }
            xcrun simctl bootstatus "$udid" -b >/dev/null
            # A fresh app: what an earlier launch saved carries the real date.
            xcrun simctl uninstall "$udid" "$APP_ID" >/dev/null 2>&1 || true
            [ "$device" = tv ] || xcrun simctl status_bar "$udid" override --time "$CLOCK_BAR" --batteryState charged --batteryLevel 100
            took="$(date +%s)"
            xcodebuild -quiet -xctestrun "$run" -destination "platform=$platform,id=$udid" -resultBundlePath "$result" \
                -derivedDataPath "$DERIVED" test-without-building "$@" || { echo "snapshots: some screenshot tests failed on $device (shots kept)"; status=1; }
            [ "$device" = tv ] || xcrun simctl status_bar "$udid" clear >/dev/null 2>&1 || true
            [ -s "$proof" ] || { echo "snapshots: the app did not have the fixed clock on $device" >&2; status=1; }
        else
            took="$began"
            # shellcheck disable=SC2086
            xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "platform=$platform,id=$udid" \
                -resultBundlePath "$result" test "$@" ${PIGTV_SNAPSHOT_XCARGS:-} || { echo "snapshots: some screenshot tests failed on $device (shots kept)"; status=1; }
        fi
        ended="$(date +%s)"
        failures "$result"
        crashes "$out/$device.began"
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
        if re.search(r"-moving-\d+\.png$", name):  # where a screen that never settled moves: beside the pictures, not one of them
            os.makedirs(os.path.join(folder, "moving"), exist_ok=True)
            shutil.copyfile(src, os.path.join(folder, "moving", name))
            continue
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
    echo "== snapshots: $out ($(find "$out" -name '*.png' ! -path '*/moving/*' | wc -l | tr -d ' ') shots)"
    return $status
}

# $1 <base>, $2 <cand>, $3 <base-2> (folders); $4 a folder for each device's verdicts (check). 0 all match, 1 some differ, 2 not compared.
# Called where a failure is caught, so `set -e` does not stop it: every step says so itself.
compare_sets() {
    # A check goes through the devices that must be there; a plain comparison through the baseline's own.
    compared="$DEVICES"
    [ -n "$4" ] || compared="$(for dir in "$1"/*/; do [ ! -d "$dir" ] || basename "$dir"; done)"
    [ -n "$compared" ] || { echo "snapshots: no pictures in $1" >&2; return 2; }
    for dir in "$2"/*/; do
        [ ! -d "$dir" ] || [ -d "$1/$(basename "$dir")" ] || echo "== $(basename "$dir"): not in the baseline, not compared"
    done
    differ_tool || return 2
    worst=0
    for device in $compared; do
        echo "== $device"
        rc=0
        "$bin/snapshot-diff" "$1/$device" "$2/$device" --out "$2-vs-$(basename "$1")/$device" ${3:+--noise "$3/$device"} \
            ${4:+--results "$4/$device.tsv"} ${ONLY:+--screens "$ONLY"} || rc=$?
        [ "$rc" -le 1 ] || rc=2
        [ -z "$4" ] || [ -s "$4/$device.tsv" ] || rc=2
        [ "$rc" -le "$worst" ] || worst=$rc
    done
    rm -rf "${bin:?}"
    return $worst
}

differ_tool() {
    bin="$(mktemp -d)" || return 1
    xcrun swiftc -O Tools/snapshot-diff.swift -o "$bin/snapshot-diff" || { rm -rf "${bin:?}"; echo "snapshots: the comparison did not build" >&2; return 1; }
}

# What moves by itself between two captures ($1, $2) of one build (of the screens $3): said before they are kept, since a check does not look there.
pair() {
    differ_tool || exit 2
    echo "== snapshots: what moves by itself (masked in every check; look at any that should stand still)"
    for device in $DEVICES; do
        "$bin/snapshot-diff" "$1/$device" "$2/$device" --pair ${3:+--screens "$3"} || exit 2
    done
    rm -rf "${bin:?}"
}

compare() {
    [ -n "$1" ] && [ -n "$2" ] || { echo "usage: snapshots.sh compare <base> <cand> [<base-2>]" >&2; exit 2; }
    compare_sets "$ROOT/$1" "$ROOT/$2" "${3:+$ROOT/$3}" ""
}

# The store: <commit>/shots and <commit>/again (a pair of captures of one build for each picture), conditions.txt.
STORE="${PIGTV_SNAPSHOT_STORE:-$HOME/pigtv-build/pictures}"
export PIGTV_SNAPSHOT_APPEARANCE="${PIGTV_SNAPSHOT_APPEARANCE:-dark}"
case "$PIGTV_SNAPSHOT_APPEARANCE" in
    dark) SUITE_TEST=testEveryFixtureScreenDark ;;
    light) SUITE_TEST=testEveryFixtureScreenLight; STORE="$STORE/light" ;;
    *) echo "snapshots: PIGTV_SNAPSHOT_APPEARANCE is dark or light" >&2; exit 2 ;;
esac
store() { /usr/bin/python3 Tools/snapshot-store.py "$@"; }
# The checkout is still exactly the commit the run began with (new files count: the package builds what it finds).
unmoved() { [ "$(git rev-parse HEAD)" = "$HEAD" ] && changes="$(git status --porcelain --untracked-files=normal)" && [ -z "$changes" ]; }
# No source was written since the file $1, not even changed and put back (by change time, as Tools/mac-gate.sh looks).
untouched() {
    written="$(find PigKit PigTV* Tools AppConfiguration*.plist -type f -cnewer "$1" ! -path '*/xcuserdata/*' ! -path '*/__pycache__/*' ! -name .DS_Store)" && [ -z "$written" ]
}
standard() {
    [ "$CLOCK" = fixed ] || { echo "snapshots: only pictures on the fixed clock are kept" >&2; exit 2; }
    HEAD="$(git rev-parse HEAD)"
    unmoved || { echo "snapshots: commit first: pictures are kept by commit" >&2; exit 2; }
    PIGTV_SNAPSHOT_ONLY="SnapshotBaselineUITests/$SUITE_TEST"
    LANDSCAPE="SnapshotBaselineUITests/testEveryFixtureScreenInLandscapeOnIPad"
    export TEST_RUNNER_PIGTV_SNAPSHOT_APPEARANCES="$PIGTV_SNAPSHOT_APPEARANCE"
    WHOLE=1
}

# A capture of the screens $2 (empty: all) that is whole, as <root>/$1; else the script ends here.
capture_whole() {
    export TEST_RUNNER_PIGTV_SNAPSHOT_SCREENS="$2"
    mkdir -p "$ROOT" && : > "$ROOT/began" || exit 2
    capture "$1" || { echo "snapshots: the capture '$1' was not whole" >&2; exit 2; }
    # Each capture builds: an edit in between would be in one of a pair only, and so in its mask.
    { unmoved && untouched "$ROOT/began"; } || { echo "snapshots: the checkout changed during the capture '$1': its pictures are of no one commit" >&2; exit 2; }
    store whole "$ROOT/$1" --devices "$DEVICES" ${2:+--screens "$2"} --at "$CLOCK_AT" || exit 2
}

# $1 the commit, $2 its pictures, $3 their second capture, $4 the conditions. Copied beside, then moved, so a stopped copy is never a
# reference.
keep() {
    commit="$1"
    unmoved || { echo "snapshots: the checkout changed: nothing kept" >&2; exit 2; }
    mkdir -p "$STORE" && part="$(mktemp -d "$STORE/part.XXXXXX")" || exit 2
    cp -R "$2" "$part/shots" && cp -R "$3" "$part/again" && cp "$4" "$part/conditions.txt" || exit 2
    rm -rf "${STORE:?}/${commit:?}"
    mv "$part" "$STORE/$commit" || exit 2
    echo "== snapshots: kept as $STORE/$commit"
}

reference() {
    standard
    capture_whole reference ""
    capture_whole reference-again ""
    cmp "$ROOT/reference/conditions.txt" "$ROOT/reference-again/conditions.txt" || exit 2
    pair "$ROOT/reference" "$ROOT/reference-again"
    keep "$HEAD" "$ROOT/reference" "$ROOT/reference-again" "$ROOT/reference/conditions.txt"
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
    mkdir -p "$ROOT"; rm -f "$ROOT/checked.json"
    theirs="$(git show "$from:PigTVUITests/SnapshotBaselineUITests.swift" | store screens)" || exit 2
    for side in shots again; do
        store whole "$STORE/$from/$side" --devices "$DEVICES" --screens "$theirs" --any-screens || {
            echo "snapshots: the stored pictures of $from are not whole: take a new reference there" >&2; exit 2; }
    done
    screens="*"
    [ "${PIGTV_SNAPSHOT_ALL:-}" = 1 ] || screens="$(/usr/bin/python3 Tools/snapshot-select.py --base "$from")" || screens="*"
    [ -n "$screens" ] || screens="*"
    echo "== snapshots: against $from: $screens"
    ONLY="$screens"
    case "$screens" in
        -) echo "== snapshots: nothing to take: no picture shows what changed. $from stays the reference"; exit 3 ;;
        '*') ONLY="" ;;
    esac
    capture_whole check "$ONLY"
    cmp "$STORE/$from/conditions.txt" "$ROOT/check/conditions.txt" || {
        echo "snapshots: not compared: another Xcode, simulator or clock than the stored pictures. Take a new reference at $from" >&2; exit 2; }
    rm -rf build/snapshots/check-vs-shots build/snapshots/verdicts
    mkdir -p "$ROOT/verdicts"
    before="$(store digests "$STORE/$from" "$ROOT/check")" || exit 2
    differs=0
    compare_sets "$STORE/$from/shots" "$ROOT/check" "$STORE/$from/again" "$ROOT/verdicts" || differs=$?
    [ "$differs" -le 1 ] || { echo "snapshots: NOT compared" >&2; exit 2; }
    cat "$ROOT/verdicts"/*.tsv > "$ROOT/verdicts.tsv" || exit 2
    store record "$STORE/$from" "$ROOT/check" "$ROOT/verdicts.tsv" "$ROOT/checked.json" --from "$from" --head "$HEAD" --devices "$DEVICES" --before "$before" || exit 2
    exit "$differs"
}

accept() {
    standard
    [ -f "$ROOT/checked.json" ] || { echo "snapshots: run check first" >&2; exit 2; }
    from="$(store from "$ROOT/checked.json")" || exit 2
    differed="$(store differ "$ROOT/checked.json" "$STORE/$from" "$ROOT/check" --head "$HEAD")" || exit 2
    again="$ROOT/check"
    if [ "$differed" != "-" ]; then
        echo "== snapshots: the second capture of what differed: $differed"
        capture_whole check-again "$differed"
        cmp "$ROOT/check/conditions.txt" "$ROOT/check-again/conditions.txt" || exit 2
        pair "$ROOT/check" "$ROOT/check-again" "$differed"
        again="$ROOT/check-again"
    fi
    rm -rf build/snapshots/merged
    store merge "$STORE/$from" "$ROOT/check" "$again" "$ROOT/checked.json" "$ROOT/merged" || exit 2
    keep "$HEAD" "$ROOT/merged/shots" "$ROOT/merged/again" "$ROOT/check/conditions.txt"
}

case "$CMD" in
    capture) capture "${2:-}" ;;
    compare) compare "${2:-}" "${3:-}" "${4:-}" ;;
    reference) reference ;;
    check) check "${2:-}" ;;
    accept) accept ;;
    *) echo "usage: sh Tools/snapshots.sh capture <label> | compare <base> <cand> [<base-2>] | reference | check [<commit>] | accept" >&2; exit 2 ;;
esac
