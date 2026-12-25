#!/bin/bash
# Trial only: the fixes' own tests on an iPhone 17e, then with the old code back.
set -uo pipefail
mkdir -p out
SUM="$GITHUB_STEP_SUMMARY"
sign=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=)
id="$(xcrun simctl list devices available --json | jq -r '[.devices|to_entries[]|select(.key|contains("SimRuntime.iOS"))]|sort_by(.key|[scan("[0-9]+")|tonumber])|reverse|.[].value[]|select(.name|startswith("iPhone 17e"))|.udid' | head -1)"
base=(-project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$id" -derivedDataPath build)
compile() { xcodebuild build-for-testing "${base[@]}" "${sign[@]}" > "out/build-$1.log" 2>&1 && { echo "COMPILED $1"; return 0; }
  echo "COMPILE FAILED $1"; grep -E "error:" "out/build-$1.log" | sort -u | head -60; return 1; }
run() { local n="$1"; shift; local only=(); for t in "$@"; do only+=("-only-testing:$t"); done
  xcodebuild test-without-building "${base[@]}" "${only[@]}" -resultBundlePath "$n.xcresult" > "out/$n.log" 2>&1
  xcrun xcresulttool get test-results tests --path "$n.xcresult" > "out/$n.json" && python3 .github/scripts/units-report.py "$SUM" "out/$n.json" "$n" || tail -40 "out/$n.log"; }
U=PigTVTests; D=$U/RecordingDownloadsTests; R=$U/RecordedDeleteTests; F=$U/SportListFilterHostedTests
S=PigKit/Sources
git checkout -q "$(cat .github/scripts/old)" -- $S/RecordingsCore/RecordingDownloads.swift $S/RecordingsCore/RecordingsData.swift $S/SportUI/SportListFilter.swift || exit 1
# The old code has no short wait to set: a stand-in, so that test compiles and shows the long hold.
printf '\nextension RecordingsData { package var replayAskTimeout: TimeInterval { get { 8 } set {} } }\n' >> $S/RecordingsCore/RecordingsData.swift
compile old || exit 1
run old-units $D/testAFileWithNoLeftoverRecordIsDeletedOnceItCanBeAfterARelaunch $D/testAFileLeftByDeletingAnUnreadableListIsDeletedOnceItCanBe \
  $R/testALeftOverDeleteThatWasKeptIsNamedBeforeTheLibraryHasLoaded $R/testALeftOverDeletesWordsNeverReplaceANewerDeletes $R/testAServerThatHangsHoldsUpLeftOverDeletesOnlyOnce $F
exit 0
