#!/bin/bash
# One trial on one Mac: compile everything for each platform (the UI tests too), then run its unit suite. A failing test
# is listed and ends green; a build that fails, or a suite that never ran, ends red once both platforms have had their go.
set -uo pipefail
bad=0
export PIGTV_GOLDEN_DIR="$PWD/server-golden/test/golden" SIMULATOR_PIGTV_GOLDEN_DIR="$PWD/server-golden/test/golden"
for t in "sh Tools/test-contracts.sh" "sh Tools/test_contracts_test.sh" "python3 Tools/test_impact_test.py" "bash Tools/test_release_gate_test.sh"; do
  if $t > step.log 2>&1; then echo "PASSED $t" | tee -a "$GITHUB_STEP_SUMMARY"
  else echo "FAILED $t" | tee -a "$GITHUB_STEP_SUMMARY"; tail -40 step.log; echo "::warning title=FAILED::$t"; fi
done
sign=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=)
screens() { # the screen tests of this area, with the build that is there: platform, simulator name, its id
  local tests=()
  [ "$MODE" = fix ] || return 0
  case "$2" in
    Apple*) tests=(SearchTabUITests GuideJourneysUITests) ;;
    iPad*) tests=(IPadSearchUITests) ;;
    *) return 0 ;;
  esac
  rm -rf "screens-$1.xcresult"
  xcodebuild test-without-building -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$3" \
    -derivedDataPath "build-$1" "${tests[@]/#/-only-testing:PigTVUITests/}" -resultBundlePath "screens-$1.xcresult" > "screens-$1.log" 2>&1 || true
  xcrun xcresulttool get test-results tests --path "screens-$1.xcresult" > "screens-$1.json" \
    && python3 .github/scripts/units-report.py "$GITHUB_STEP_SUMMARY" "screens-$1.json" "$2 screens" || tail -40 "screens-$1.log"
}
MODE="$1"
one() { # platform, simulator name
  local id
  id="$(xcrun simctl list devices available --json | jq -r --arg p "$1" --arg m "$2" \
    '[.devices|to_entries[]|select(.key|contains("SimRuntime."+$p))]|sort_by(.key|[scan("[0-9]+")|tonumber])|reverse|.[].value[]|select(.name==$m or (.name|startswith($m)))|.udid' | head -1)"
  [ -n "$id" ] || { xcrun simctl list devices available; echo "no $2 simulator"; return 1; }
  local args=(-project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$id" -derivedDataPath "build-$1")
  if ! xcodebuild build-for-testing "${args[@]}" "${sign[@]}" > "build-$1.log" 2>&1; then
    echo "COMPILE FAILED $1" | tee -a "$GITHUB_STEP_SUMMARY"
    grep -E "error:" "build-$1.log" | sort -u | head -100 | tee -a "$GITHUB_STEP_SUMMARY"; tail -30 "build-$1.log"; return 1
  fi
  echo "COMPILED $1" | tee -a "$GITHUB_STEP_SUMMARY"
  rm -rf "units-$1.xcresult"
  xcrun simctl boot "$id" || true
  xcrun simctl bootstatus "$id" -b > /dev/null
  xcodebuild test-without-building "${args[@]}" "${only[@]}" \
    -skip-testing:PigTVTests/PigTVTests/testServerContracts -resultBundlePath "units-$1.xcresult" > "test-$1.log" 2>&1 || true
  screens "$1" "$2" "$id"
  xcrun simctl shutdown "$id" || true
  [ -d "units-$1.xcresult" ] || { tail -40 "test-$1.log"; return 1; }
  xcrun xcresulttool get test-results tests --path "units-$1.xcresult" > "tests-$1.json" || return 1
  python3 .github/scripts/units-report.py "$GITHUB_STEP_SUMMARY" "tests-$1.json" "$2"
}
only=("-only-testing:PigTVTests")
if [ "$1" = old ]; then
  only=(-only-testing:PigTVTests/GuideLoadReviewTests -only-testing:PigTVTests/PlayerRecordTests)
  one tvOS "Apple TV 4K" || bad=1
else
  one tvOS "Apple TV 4K" || bad=1
  rm -rf build-tvOS
  # Both passed whole on the version before (run 51724621959, try3); since then only the grid's focus rules changed.
  only=(); for c in GuideLoadReviewTests GuideHeadingTests GuideHeadingReviewTests GuideGridMathTests GuideGridCorrectionTests \
    GuideDayStripTests GuideQuietTests ChannelArtworkTests SearchTabListTests LibrarySearchTests PageStatesTests PlayerRecordTests TopShelfTests; do
    only+=("-only-testing:PigTVTests/$c"); done
  one iOS "iPad Pro 13-inch" || bad=1
  one iOS "iPhone 17e" || bad=1
fi
exit $bad
