#!/bin/bash
# Trial: compile everything for one simulator (UI tests too), then run its unit suite, or only $3's classes.
set -uo pipefail
P=$1 M=$2 ONLY=${3:-}
export PIGTV_GOLDEN_DIR="$PWD/server-golden/test/golden" SIMULATOR_PIGTV_GOLDEN_DIR="$PWD/server-golden/test/golden"
if [ "$P" = tvOS ] && [ -z "$ONLY" ]; then
  for t in "sh Tools/test-contracts.sh" "sh Tools/test_contracts_test.sh" "python3 Tools/test_impact_test.py" "bash Tools/test_release_gate_test.sh"; do
    if $t > step.log 2>&1; then echo "PASSED $t"; else echo "FAILED $t"; tail -40 step.log; echo "::warning title=FAILED::$t"; fi
  done
fi
sign=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=)
id="$(xcrun simctl list devices available --json | jq -r --arg p "$P" --arg m "$M" \
  '[.devices|to_entries[]|select(.key|contains("SimRuntime."+$p))]|sort_by(.key|[scan("[0-9]+")|tonumber])|reverse|.[].value[]|select(.name==$m or (.name|startswith($m+" (")))|.udid' | head -1)"
[ -n "$id" ] || { xcrun simctl list devices available; echo "no $M simulator"; exit 1; }
args=(-project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$id" -derivedDataPath build-out)
xcodebuild build-for-testing -IDEBuildingContinueBuildingAfterErrors=YES "${args[@]}" "${sign[@]}" > build.log 2>&1 || {
  echo "COMPILE FAILED"; grep -E "error:" build.log | sort -u | head -100; tail -30 build.log; exit 1; }
echo COMPILED; grep "warning:" build.log | sort -u | cut -c1-260 | head -60
xcrun simctl boot "$id" || true; xcrun simctl bootstatus "$id" -b > /dev/null
only=(-only-testing:PigTVTests -skip-testing:PigTVTests/PigTVTests/testServerContracts)
if [ -n "$ONLY" ]; then only=(); for c in $ONLY; do only+=("-only-testing:${BUNDLE:-PigTVTests}/$c"); done; fi
xcodebuild test-without-building "${args[@]}" "${only[@]}" ${REPEAT:+-test-iterations "$REPEAT"} -resultBundlePath units.xcresult > test.log 2>&1 || true
[ -z "${REPEAT:-}" ] || grep -E "ran out before the pause|^Test Case.*(passed|failed)|error: -" test.log | cut -c1-900
xcrun simctl shutdown "$id" || true
[ -d units.xcresult ] || { tail -40 test.log; exit 1; }
xcrun xcresulttool get test-results tests --path units.xcresult > tests.json || exit 1
python3 .github/scripts/units-report.py "$GITHUB_STEP_SUMMARY" tests.json "$P $M"
