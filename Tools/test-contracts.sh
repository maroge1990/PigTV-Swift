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
xcrun swiftc -parse-as-library -module-name PigTVContractTests \
  -module-cache-path "$BUILD_DIR/module-cache" \
  PigTV/Models.swift PigTV/ChannelQuality.swift PigTV/DVRModels.swift PigTV/RecordingThumbnails.swift PigTV/APIClient.swift PigTV/PrivateCaches.swift PigTV/PlaybackCapabilities.swift PigTV/Labs.swift PigTV/ProviderReminders.swift PigTV/PageState.swift \
  PigTV/SportModels.swift PigTV/FeedQualityLabel.swift PigTV/SportsGameModels.swift PigTV/F1PageModels.swift PigTV/SportBannerModels.swift PigTV/SportFrontBannerModels.swift PigTV/SportFrontModels.swift PigTV/CricketPageModels.swift PigTV/CricketNations.swift \
  PigTV/SportFollowModels.swift PigTV/NFLPageModels.swift PigTV/LeaguePageModels.swift PigTV/SportEventsModels.swift \
  PigTV/SportFixtureModels.swift PigTV/SportMotorModels.swift PigTV/SportSkeletonModels.swift PigTV/LibrarySearchModels.swift \
  PigTVTests/ContractChecks.swift PigTVTests/GoldenChecks.swift \
  Tools/RunContractChecks.swift -o "$BUILD_DIR/contracts"
"$BUILD_DIR/contracts"
