#!/bin/bash
# The whole proof for one platform on one machine: the new unit tests as the app is, then with the faults planted; on
# Apple TV also the Upcoming journey both ways and what a press does after a hold. Advisory, never merged.
#   sh .github/scripts/proof.sh tvos | ios
set -uo pipefail
WHERE="$1"
[ "$WHERE" = tvos ] && { PLATFORM=tvOS; DEVICES=("Apple TV 4K"); } || { PLATFORM=iOS; DEVICES=("iPad Pro 13-inch" "iPhone 17"); }
git apply .github/patches/settings-press.patch

UNITS=()
for c in $(sed -nE 's/^(@MainActor )?final class ([A-Za-z0-9]+): XCTestCase.*/\2/p' PigTVTests/*JourneyRulesTests.swift); do UNITS+=("-only-testing:PigTVTests/$c"); done
UPCOMING="PigTVUITests/SportJourneysUITests/testUpcomingRecordsOverItselfAndTheWeekendOpensItsSessions"

simulator() {
  xcrun simctl list devices available --json | jq -r --arg p "$PLATFORM" --arg m "$1" \
    '[.devices|to_entries[]|select(.key|contains("SimRuntime."+$p))]|sort_by(.key|[scan("[0-9]+")|tonumber])|reverse|.[].value[]|select(.name==$m or (.name|startswith($m+" (")))|.udid' | head -1
}

# run <name> <device id> <xcodebuild arguments>
run() {
  local name="$1" id="$2"; shift 2
  echo "== $name $(date -u +%H:%M)"
  xcodebuild test -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$id" -derivedDataPath build "$@" \
    -resultBundlePath "$name.xcresult" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= > "$name.log" 2>&1
  local rc=$?
  grep -E "error:" "$name.log" | sort -u | head -60
  return $rc
}

FAILED=0
IDS=()
for d in "${DEVICES[@]}"; do
  ID="$(simulator "$d")"
  [ -n "$ID" ] || { echo "no $d simulator"; exit 1; }
  IDS+=("$ID")
done

for n in "${!IDS[@]}"; do
  xcrun simctl boot "${IDS[$n]}"; xcrun simctl bootstatus "${IDS[$n]}" -b > /dev/null
  run "units-$n" "${IDS[$n]}" "${UNITS[@]}" || FAILED=1
  python3 .github/scripts/test-times.py "$WHERE-$n" "units-$n.xcresult"
  xcrun simctl shutdown "${IDS[$n]}"
done

if [ "$WHERE" = tvos ]; then
  xcrun simctl boot "${IDS[0]}"; xcrun simctl bootstatus "${IDS[0]}" -b > /dev/null
  cp .github/scripts/ProbePressUITests.swift PigTVUITests/
  run journey "${IDS[0]}" "-only-testing:$UPCOMING" "-only-testing:PigTVUITests/SportJourneysUITests/testProbeAPressAfterAHold"
  python3 .github/scripts/test-times.py journey journey.xcresult
  rm PigTVUITests/ProbePressUITests.swift
  python3 .github/scripts/journey-faults.py plant
  run journey-broken "${IDS[0]}" "-only-testing:$UPCOMING"
  python3 .github/scripts/journey-faults.py check journey-broken.xcresult | grep "TV13"
  git checkout -q PigKit
  git apply .github/patches/settings-press.patch
  xcrun simctl shutdown "${IDS[0]}"
fi

python3 .github/scripts/faults.py plant || FAILED=1
for n in "${!IDS[@]}"; do
  xcrun simctl boot "${IDS[$n]}"; xcrun simctl bootstatus "${IDS[$n]}" -b > /dev/null
  run "broken-$n" "${IDS[$n]}" "${UNITS[@]}"
  xcrun simctl shutdown "${IDS[$n]}"
done
python3 .github/scripts/faults.py check "$WHERE" broken-*.xcresult || FAILED=1
exit $FAILED
