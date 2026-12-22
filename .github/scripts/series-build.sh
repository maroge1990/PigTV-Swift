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
    -derivedDataPath build ARCHS=arm64 CODE_SIGNING_ALLOWED=NO > "$P.log" 2>&1 && echo "BUILT $P" || { echo "FAILED $P"; RC=1; }
  grep -E "error:|PigTV(UI)?Tests/.*warning:" "$P.log" | sort -u | head -60
done
exit $RC
