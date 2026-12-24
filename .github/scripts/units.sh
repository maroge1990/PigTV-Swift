#!/bin/bash
export UI_ONLY=1 UNIT_ONLY="-only-testing:PigTVTests/WatchReminderTests -only-testing:PigTVTests/SportStartGapTests"
set -uo pipefail
mkdir -p out; bad=0
export PIGTV_GOLDEN_DIR="$PWD/server-golden/test/golden" SIMULATOR_PIGTV_GOLDEN_DIR="$PWD/server-golden/test/golden"
sign=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=)
id="$(xcrun simctl list devices available --json | jq -r --arg p "$1" --arg m "$2" \
  '[.devices|to_entries[]|select(.key|contains("SimRuntime."+$p))]|sort_by(.key|[scan("[0-9]+")|tonumber])|reverse|.[].value[]|select(.name==$m or (.name|startswith($m+" (")))|.udid' | head -1)"
[ -n "$id" ] || { xcrun simctl list devices available; exit 1; }
args=(-project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$id" -derivedDataPath build)
if ! xcodebuild build-for-testing -IDEBuildingContinueBuildingAfterErrors=YES "${args[@]}" "${sign[@]}" > out/build.log 2>&1; then
  grep -E "error:" out/build.log | sort -u | head -60 | tee -a "$GITHUB_STEP_SUMMARY"; exit 1
fi
xcrun simctl boot "$id" || true; xcrun simctl bootstatus "$id" -b > /dev/null
run() { # name, xcodebuild options
  local n=$1; shift
  xcodebuild test-without-building "${args[@]}" "$@" -resultBundlePath "$n.xcresult" > "out/$n.log" 2>&1 || bad=1
  [ -d "$n.xcresult" ] || { tail -40 "out/$n.log"; return; }
  xcrun xcresulttool get test-results tests --path "$n.xcresult" > "out/$n.json"
  python3 .github/scripts/units-report.py "$GITHUB_STEP_SUMMARY" "out/$n.json" "$n" | tee "out/$n.txt"
}
if [ -z "${UI_ONLY:-}" ]; then run units -only-testing:PigTVTests -skip-testing:PigTVTests/PigTVTests/testServerContracts
else run units $UNIT_ONLY; fi
run ui $(for s in WatchReminderUITests OutsidePlayUITests SportHomeUITests; do [ -n "${UI_ONLY:-}" ] && [ $s != WatchReminderUITests ] && continue; echo -only-testing:PigTVUITests/$s; done)
xcrun xcresulttool export attachments --path ui.xcresult --output-path out/shots || true
exit $bad
