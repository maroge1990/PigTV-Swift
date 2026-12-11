#!/bin/sh
# Set the app's version (MARKETING_VERSION, CFBundleShortVersionString) in every target and configuration: the app,
# the Top Shelf extension and the test targets, Debug and Release. Run on the release commit before each tf/<build> tag
# (AGENTS.md › TestFlight): MAJOR for a rework that needs a new server or drops support, MINOR for new features or design
# changes, PATCH for fixes only. Every TestFlight raises it at least one PATCH, so each version starts a fresh
# build-number train (Xcode Cloud's numbers and the Mac's never collide).
#
#   sh Tools/set-version.sh            # print the current version
#   sh Tools/set-version.sh 1.1.0      # set it
#
# Every line must agree before the change, or nothing is changed (as Tools/bump-build.sh does for the build number).

set -e
cd "$(dirname "$0")/.."
pbxproj="PigTV.xcodeproj/project.pbxproj"

values=$(sed -n 's/.*MARKETING_VERSION = \([^;]*\);.*/\1/p' "$pbxproj" | sort -u)
count=$(printf '%s\n' "$values" | grep -c . || true)
if [ "$count" -ne 1 ]; then
    echo "error: expected one MARKETING_VERSION in $pbxproj, found: $(echo $values)" >&2
    exit 1
fi
current=$values

if [ -z "${1:-}" ]; then
    echo "$current"
    exit 0
fi
new=$1
if ! printf '%s' "$new" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
    echo "error: the version is MAJOR.MINOR.PATCH (e.g. 1.1.0), not: $new" >&2
    exit 1
fi

lines=$(grep -c "MARKETING_VERSION = $current;" "$pbxproj")
# -i.bak, not -i '': the same on BSD sed (the Mac) and GNU sed (Linux, WSL).
sed -i.bak "s/MARKETING_VERSION = $current;/MARKETING_VERSION = $new;/" "$pbxproj"
rm -f "$pbxproj.bak"
if [ "$(grep -c "MARKETING_VERSION = $new;" "$pbxproj")" -ne "$lines" ]; then
    echo "error: not every line was updated" >&2
    exit 1
fi
echo "version $current -> $new"
