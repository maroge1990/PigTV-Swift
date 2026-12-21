#!/bin/sh
# Restructure phase 0 [R1-M1] (PigTV docs/specs/restructure-plan.md): the snapshot baseline and its comparison.
#
#   sh Tools/snapshots.sh capture <label>          every screenshot suite (Tools/test.sh VISUAL, SnapshotBaselineUITests
#                                                   among them) on each device, light and dark where a suite sets it; the
#                                                   shots go to build/snapshots/<label>/<device>/<attachment name>.png
#   sh Tools/snapshots.sh compare <base> <cand> [<base-2>]
#                                                   Tools/snapshot-diff.swift per device; <base-2> (a second capture of the
#                                                   baseline's build) masks what changes by itself (clocks, live times).
#                                                   Diff images go to build/snapshots/<cand>-vs-<base>/<device>/.
#
# Devices (PIGTV_SNAPSHOT_DEVICES, default "tv ipad13 ipad11 iphone"): the Apple TV the gate uses, the first iPad 13-inch
# and 11-inch and iPhone 17e (PIGTV_SNAPSHOT_SIM_<DEVICE> names one). Pinned: a baseline is only compared with a capture
# on the same simulators and runtimes, recorded in build/snapshots/<label>/devices.txt. One simulator at a time (8 GB Mac).
# Baselines are re-recorded only by this command; never during a gate.
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
CMD="${1:-}"
ROOT="build/snapshots"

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

capture() {
    label="$1"
    [ -n "$label" ] || { echo "usage: snapshots.sh capture <label>" >&2; exit 2; }
    out="$ROOT/$label"
    rm -rf "$out"; mkdir -p "$out"
    # PIGTV_SNAPSHOT_ONLY: these suites (or Suite/test) instead of all, for a part taken again.
    visual="${PIGTV_SNAPSHOT_ONLY:-$(sed -n 's/^VISUAL="\(.*\)"$/\1/p' Tools/test.sh)}"
    [ -n "$visual" ] || { echo "snapshots: no VISUAL list in Tools/test.sh" >&2; exit 1; }
    echo "commit $(git rev-parse HEAD)$(git diff --quiet HEAD || echo ' (+ uncommitted changes)')" > "$out/devices.txt"
    status=0
    for device in ${PIGTV_SNAPSHOT_DEVICES:-tv ipad13 ipad11 iphone}; do
        name="$(sim_for "$device")"
        [ -n "$name" ] || { echo "snapshots: no simulator for $device" >&2; status=1; continue; }
        case "$device" in tv) platform="tvOS Simulator" ;; *) platform="iOS Simulator" ;; esac
        runtime="$(xcrun simctl list devices available | grep -B200 -F "    $name (" | grep -E '^-- ' | tail -1 || true)"
        echo "$device: $name $runtime" >> "$out/devices.txt"
        echo "== snapshots: $device ($name)"
        set --
        for s in $visual; do set -- "$@" "-only-testing:PigTVUITests/$s"; done
        result="$out/$device.xcresult"
        xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "platform=$platform,name=$name" \
            -resultBundlePath "$result" test "$@" || { echo "snapshots: some screenshot tests failed on $device (shots kept)"; status=1; }
        xcrun simctl shutdown all >/dev/null 2>&1 || true
        mkdir -p "$out/$device/raw"
        xcrun xcresulttool export attachments --path "$result" --output-path "$out/$device/raw" >/dev/null
        /usr/bin/python3 - "$out/$device" <<'PY'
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
        rm -rf "$result"
    done
    echo "== snapshots: $out ($(find "$out" -name '*.png' | wc -l | tr -d ' ') shots)"
    exit $status
}

compare() {
    base="$1"; cand="$2"; base2="${3:-}"
    [ -n "$base" ] && [ -n "$cand" ] || { echo "usage: snapshots.sh compare <base> <cand> [<base-2>]" >&2; exit 2; }
    bin="$(mktemp -d)"
    trap 'rm -rf "$bin"' EXIT
    xcrun swiftc -O Tools/snapshot-diff.swift -o "$bin/snapshot-diff"
    status=0
    for dir in "$ROOT/$base"/*/; do
        device="$(basename "$dir")"
        echo "== $device"
        set -- "$ROOT/$base/$device" "$ROOT/$cand/$device" --out "$ROOT/$cand-vs-$base/$device"
        [ -z "$base2" ] || set -- "$@" --noise "$ROOT/$base2/$device"
        "$bin/snapshot-diff" "$@" || status=1
    done
    exit $status
}

case "$CMD" in
    capture) capture "${2:-}" ;;
    compare) compare "${2:-}" "${3:-}" "${4:-}" ;;
    *) echo "usage: sh Tools/snapshots.sh capture <label> | compare <base> <cand> [<base-2>]" >&2; exit 2 ;;
esac
