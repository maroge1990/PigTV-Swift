#!/bin/bash
# Trial only: build for the Apple TV simulator, run the #671 tests, print what the bar said.
set -uo pipefail; mkdir -p out
id="$(xcrun simctl list devices available --json | jq -r '[.devices|to_entries[]|select(.key|contains("SimRuntime.tvOS"))]|sort_by(.key|[scan("[0-9]+")|tonumber])|reverse|.[].value[]|select(.name|startswith("Apple TV 4K"))|.udid' | head -1)"
args=(-project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$id" -derivedDataPath build)
xcodebuild build-for-testing "${args[@]}" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= > out/build.log 2>&1 \
  || { echo "COMPILE FAILED"; grep -E "error:" out/build.log | sort -u | head -40; tail -10 out/build.log; exit 1; }
echo COMPILED; xcrun simctl boot "$id" || true; xcrun simctl bootstatus "$id" -b > /dev/null
only=(); for t in PigTVUITests/SportHomeUITests PigTVUITests/TabPushUITests PigTVUITests/SportJourneysUITests PigTVTests/TabPushTests PigTVTests/SportListFilterTests PigTVTests/PigChoiceTests; do only+=("-only-testing:$t"); done
xcodebuild test-without-building "${args[@]}" "${only[@]}" -resultBundlePath t.xcresult > out/test.log 2>&1; r=$?
grep -E "T671|error:|Test Case.*(passed|failed)" out/test.log
xcrun xcresulttool export attachments --path t.xcresult --output-path shots > /dev/null 2>&1
mkdir -p out/shots; cp shots/manifest.json out/shots/; for f in shots/*.png; do sips -Z 960 -s format jpeg "$f" --out "out/shots/$(basename "$f" .png).jpg" > /dev/null; done
exit $r
