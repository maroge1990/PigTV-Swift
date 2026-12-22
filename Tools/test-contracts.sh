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
# Restructure (phase 2): each app source resolves from the old layout (PigTV/, Shared/) or the package's two targets
# (PigKit/Sources/PigKit/, PigKit/Sources/PigShared/), from exactly one of them: a name in two, or in none, stops the checks.
# Only these declared roots count (Codex R1: any other PigKit/Sources/<folder>, a generator's or a stray copy, is not app
# source). Both layouts resolve until phase 6. The split by area: a file whose parts went to several areas is X.swift in
# one and X+<Area>.swift in <Area>'s folder; the parts are printed with it.
AREAS="PigBase SportCore RecordingsCore PlayerCore GuideCore SearchCore PigState PlayerUI SportUI RecordingsUI GuideUI SearchUI SettingsUI"
src() {
    found=""
    parts=""
    for f in "PigTV/$1" "Shared/$1" $(for a in PigShared $AREAS PigKit; do echo "PigKit/Sources/$a/$1"; done); do
        area="$(basename "$(dirname "$f")")"
        part="$(dirname "$f")/${1%.swift}+$area.swift"
        [ ! -f "$part" ] || parts="$parts
$part"
        [ -f "$f" ] || continue
        [ -z "$found" ] || { echo "test-contracts: $1 is in more than one source folder ($found, $f)" >&2; return 1; }
        found="$f"
    done
    [ -n "$found" ] || { echo "test-contracts: $1 is in no source folder" >&2; return 1; }
    printf '%s%s\n' "$found" "$parts"
}
# Codex R1 + fix check: the golden decode checks skip (and pass) without the server's golden answers, so this run needs
# them (PIGTV_GOLDEN_DIR, else ../PigTV/test/golden) and tells the checks they are required (PIGTV_GOLDEN_REQUIRED=1:
# GoldenChecks then fails if it finds none or checks none). No opt-out.
GOLDEN="${PIGTV_GOLDEN_DIR:-$(cd .. && pwd)/PigTV/test/golden}"
[ -f "$GOLDEN/routes.json" ] || { echo "test-contracts: no golden answers at $GOLDEN (set PIGTV_GOLDEN_DIR)" >&2; exit 1; }
export PIGTV_GOLDEN_DIR="$GOLDEN" PIGTV_GOLDEN_REQUIRED=1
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
# The checks compile as one module, without the package: the areas' own imports are left out of the copies, and the module
# takes the lowest area's name, which the sources use where a bare name is ambiguous (PigBase.Category).
mkdir -p "$BUILD_DIR/sources"
rm -f "$BUILD_DIR"/sources/*.swift
own="$(echo "PigShared $AREAS PigKit" | tr ' ' '|')"
for path in $SOURCES; do
    sed -E "/^(@testable )?import ($own)\$/d" "$path" > "$BUILD_DIR/sources/$(basename "$path")"
done
xcrun swiftc -parse-as-library -module-name PigBase -package-name pigkit \
  -module-cache-path "$BUILD_DIR/module-cache" \
  "$BUILD_DIR"/sources/*.swift \
  PigTVTests/ContractChecks.swift PigTVTests/GoldenChecks.swift \
  Tools/RunContractChecks.swift -o "$BUILD_DIR/contracts"
"$BUILD_DIR/contracts"
