#!/bin/bash
# Trial only: compile for one device, run the #544 tests, print the results and small pictures (made-up test games only).
set -uo pipefail; mkdir -p out
find_sim() { xcrun simctl list devices available --json | jq -r --arg os "$1" --arg n "$2" '[.devices|to_entries[]|select(.key|contains("SimRuntime."+$os))]|sort_by(.key|[scan("[0-9]+")|tonumber])|reverse|.[].value[]|select(.name==$n)|.udid' | head -1; }
case "$1" in
  tv) id=$(find_sim tvOS "Apple TV 4K (3rd generation)"); ui="SportSeasonUITests SportUpcomingPagedUITests SportUpcomingUITests" ;;
  iphone) id=$(find_sim iOS "iPhone 17e"); ui="SportSeasonUITests TrialShotsUITests" ;;
  ipad) id=$(find_sim iOS "iPad Pro 13-inch (M5)"); ui="SportSeasonUITests IPadSportUpcomingPagedUITests IPadSportUpcomingUITests" ;;
esac
echo "T544 sim $1 ${id:-none}"; [ -n "$id" ] || { xcrun simctl list devices available; exit 1; }
base=(-project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -derivedDataPath build)
xcodebuild build-for-testing "${base[@]}" -destination "id=$id" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= > out/build.log 2>&1 \
  || { echo "COMPILE FAILED"; grep -E "error:" out/build.log | sort -u | head -40; tail -10 out/build.log; exit 1; }
echo COMPILED
only=(); for t in $ui; do only+=("-only-testing:PigTVUITests/$t"); done
for t in SportUpcomingPagingTests SportScheduleRulesTests SportScheduleMemoTests SportListFilterTests SportHomePhoneTests SportHomeRulesTests PigChoiceTests; do only+=("-only-testing:PigTVTests/$t"); done
shots() { # $1 bundle, $2 prefix: each attachment as a small JPEG, base64 in the log
  xcrun xcresulttool export attachments --path "$1" --output-path "shots-$2" > /dev/null 2>&1
  jq -r '.[].attachments[]|[.exportedFileName,.suggestedHumanReadableName]|@tsv' "shots-$2/manifest.json" | grep -E "544|trial-" | while IFS=$'\t' read -r f n; do
    sips -Z 1100 -s format jpeg -s formatOptions 55 "shots-$2/$f" --out o.jpg > /dev/null
    base64 -i o.jpg | tr -d '\n' | fold -w 3000 | sed "s|^|PIC $2-$n |"; echo
  done; }
run() { xcodebuild test-without-building "${base[@]}" -destination "id=$1" "${only[@]}" -resultBundlePath "$2.xcresult" > "out/$2.log" 2>&1; local r=$?
  grep -E "error:|Test Case.*(failed|UITests.*passed)|Executed" "out/$2.log"; shots "$2.xcresult" "$2"; return $r; }
xcrun simctl boot "$id" || true; xcrun simctl bootstatus "$id" -b > /dev/null
run "$id" "$1"; r=$?; echo "T544 $1 result $r"
if [ "$1" = iphone ]; then
  big=$(find_sim iOS "iPhone 17 Pro Max"); xcrun simctl shutdown "$id"
  [ -n "$big" ] && { xcrun simctl boot "$big"; xcrun simctl bootstatus "$big" -b > /dev/null; only=(-only-testing:PigTVUITests/TrialShotsUITests); run "$big" big; echo "T544 big result $?"; }
fi
exit $r
