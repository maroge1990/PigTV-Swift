#!/bin/bash
# Builds the app and its tests for Apple TV and for iPad and iPhone at the end of .github/series. BASE = the 1.23.0 commit.
set -uo pipefail
BASE=93a8dbee
SERIES="$(mktemp -d)"; cp .github/series/*.patch "$SERIES/"
git config user.name series; git config user.email series@example.invalid
git checkout -q --detach "$BASE" && git am -q "$SERIES"/*.patch || exit 1
RC=0
for P in tvOS iOS; do
  xcodebuild build-for-testing -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "generic/platform=$P Simulator" \
    -derivedDataPath build ARCHS=arm64 CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= > "$P.log" 2>&1 && echo "BUILT $P" || { echo "FAILED $P"; RC=1; }
  grep -E "error:|PigTV(UI)?Tests/.*warning:" "$P.log" | sort -u | head -60
done
# The one unit test changed since the last full proof, on an iPad.
ID="$(xcrun simctl list devices available --json | jq -r '[.devices|to_entries[]|select(.key|contains("SimRuntime.iOS"))]|sort_by(.key|[scan("[0-9]+")|tonumber])|reverse|.[].value[]|select(.name|startswith("iPad Pro 13-inch"))|.udid' | head -1)"
xcodebuild test-without-building -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$ID" -derivedDataPath build \
  -only-testing:PigTVTests/TouchPagesJourneyRulesTests -resultBundlePath pages.xcresult > pages.log 2>&1 || RC=1
python3 Tools/test-times.py ipad pages.xcresult
exit $RC
