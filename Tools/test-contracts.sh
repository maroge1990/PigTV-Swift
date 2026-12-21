#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
# #466: a folder this script makes is removed on exit (56 leaked folders, 3.9 GB, filled the Mac on 21 Dec); a caller's
# PIGTV_TEST_BUILD_DIR is the caller's to keep.
if [ -n "${PIGTV_TEST_BUILD_DIR:-}" ]; then
    BUILD_DIR="$PIGTV_TEST_BUILD_DIR"
else
    BUILD_DIR="$(mktemp -d)"
    trap 'rm -rf "$BUILD_DIR"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
fi
mkdir -p "$BUILD_DIR"
# Restructure (phase 2): each app source resolves from the old layout (PigTV/) or the package (PigKit/Sources/<target>/),
# from exactly one of them: a name in both, or in neither, stops the checks. Both layouts resolve until phase 6.
src() {
    found=""
    for f in "PigTV/$1" PigKit/Sources/*/"$1"; do
        [ -f "$f" ] || continue
        [ -z "$found" ] || { echo "test-contracts: $1 is in more than one source folder ($found, $f)" >&2; return 1; }
        found="$f"
    done
    [ -n "$found" ] || { echo "test-contracts: $1 is in no source folder" >&2; return 1; }
    printf '%s\n' "$found"
}
SOURCES=""
for name in Models.swift ChannelQuality.swift DVRModels.swift RecordingThumbnails.swift APIClient.swift PrivateCaches.swift \
    PlaybackCapabilities.swift Labs.swift ProviderReminders.swift PageState.swift \
    SportModels.swift FeedQualityLabel.swift SportsGameModels.swift F1PageModels.swift SportBannerModels.swift \
    SportFrontBannerModels.swift SportFrontModels.swift CricketPageModels.swift CricketNations.swift \
    SportFollowModels.swift NFLPageModels.swift LeaguePageModels.swift SportEventsModels.swift \
    SportFixtureModels.swift SportMotorModels.swift SportSkeletonModels.swift LibrarySearchModels.swift; do
    path="$(src "$name")"
    SOURCES="$SOURCES $path"
done
# shellcheck disable=SC2086 # the paths hold no spaces (Swift file names)
xcrun swiftc -parse-as-library -module-name PigTVContractTests \
  -module-cache-path "$BUILD_DIR/module-cache" \
  $SOURCES \
  PigTVTests/ContractChecks.swift PigTVTests/GoldenChecks.swift \
  Tools/RunContractChecks.swift -o "$BUILD_DIR/contracts"
"$BUILD_DIR/contracts"
