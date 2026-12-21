#!/bin/sh
# Restructure phase 2 build check [R1-H2] (PigTV docs/specs/restructure-plan.md): what the move changes in how the app is
# built and packaged, listed for review. Not a gate by itself: its output goes to the move's evidence.
#
#   sh Tools/build-check.sh <base> <head> [<out>]      (default out: build/build-check)
#
# For each commit (a clean worktree under <out>), for tvOS and iOS simulators, Release:
#   - every target's effective build settings (xcodebuild -showBuildSettings), with paths, dates and build-product
#     folders normalised;
#   - the built PigTV.app (and PigTVTopShelf.appex): its file list (resources, frameworks, plug-ins), Info.plist keys,
#     bundle IDs, entitlements (codesign -d --entitlements), deployment targets.
# Then a unified diff of each (base vs head) into <out>/diff-*.txt and a summary line per file. Exit 0 always (review).
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
BASE="${1:?usage: build-check.sh <base> <head> [<out>]}"
HEAD_REV="${2:?usage: build-check.sh <base> <head> [<out>]}"
OUT="${3:-build/build-check}"
rm -rf "$OUT"; mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"

capture() {
    rev="$1"; label="$2"
    tree="$OUT/$label/src"
    mkdir -p "$OUT/$label"
    git worktree add --detach "$tree" "$rev" >/dev/null 2>&1
    for sdk in appletvsimulator iphonesimulator; do
        case "$sdk" in appletvsimulator) dest="generic/platform=tvOS Simulator" ;; *) dest="generic/platform=iOS Simulator" ;; esac
        dd="$OUT/$label/dd-$sdk"
        (cd "$tree" && xcodebuild -project PigTV.xcodeproj -scheme PigTV -configuration Release -destination "$dest" \
            -showBuildSettings -json 2>/dev/null) > "$OUT/$label/settings-$sdk.json" || true
        /usr/bin/python3 - "$OUT/$label/settings-$sdk.json" "$tree" > "$OUT/$label/settings-$sdk.txt" <<'PY'
import json, re, sys
path, tree = sys.argv[1], sys.argv[2]
try:
    data = json.load(open(path))
except Exception as e:
    print("unreadable: %s" % e); sys.exit(0)
skip = re.compile(r"(_DIR|_PATH|_ROOT|ROOT|TEMP|DERIVED|BUILD_DIR|OBJROOT|SYMROOT|DSTROOT|SRCROOT|PROJECT_FILE_PATH|LOCROOT|"
                  r"_TIMESTAMP|UID|USER|HOME|SCRIPT_|DEVELOPMENT_LANGUAGE)$")
for target in sorted(data, key=lambda t: t.get("target", "")):
    name = target.get("target", "?")
    for k, v in sorted(target.get("buildSettings", {}).items()):
        if skip.search(k):
            continue
        v = v.replace(tree, "<src>")
        v = re.sub(r"/Users/[^/ ]+", "<home>", v)
        v = re.sub(r"DerivedData/PigTV-[a-z]+", "DerivedData/PigTV-<id>", v)  # named from the checkout's path
        print("%s  %s = %s" % (name, k, v))
PY
        rm -f "$OUT/$label/settings-$sdk.json"
        (cd "$tree" && xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -configuration Release -destination "$dest" \
            -derivedDataPath "$dd" CODE_SIGNING_ALLOWED=YES build >/dev/null 2>&1) || echo "build failed: $label $sdk" >> "$OUT/$label/notes.txt"
        app="$(ls -d "$dd"/Build/Products/Release-*/PigTV.app 2>/dev/null | head -1)"
        if [ -n "$app" ]; then
            (cd "$app" && find . -type f | sed 's|^\./||' | grep -v '_CodeSignature/\|\.car$' | sort) > "$OUT/$label/files-$sdk.txt"
            { for b in "$app" "$app"/PlugIns/*.appex "$app"/Frameworks/*.framework; do
                  [ -e "$b" ] || continue
                  echo "== $(basename "$b")"
                  plutil -convert json -o - "$b/Info.plist" 2>/dev/null | /usr/bin/python3 -c 'import json,sys; d=json.load(sys.stdin); [print("  %s = %s" % (k, json.dumps(d[k], sort_keys=True))) for k in sorted(d) if k not in ("DTPlatformBuild","DTSDKBuild","DTXcodeBuild","BuildMachineOSBuild")]'
                  echo "  entitlements:"; codesign -d --entitlements - --xml "$b" 2>/dev/null | plutil -convert json -o - - 2>/dev/null | sed 's/^/    /'; echo
              done; } > "$OUT/$label/bundles-$sdk.txt"
        fi
        rm -rf "$dd"
    done
    git worktree remove --force "$tree"
}

capture "$BASE" base
capture "$HEAD_REV" head
for f in "$OUT"/base/*.txt; do
    name="$(basename "$f")"
    if diff -u "$f" "$OUT/head/$name" > "$OUT/diff-$name"; then
        echo "same      $name"; rm -f "$OUT/diff-$name"
    else
        echo "DIFFERS   $name ($(grep -c '^[-+][^-+]' "$OUT/diff-$name") lines): $OUT/diff-$name"
    fi
done
