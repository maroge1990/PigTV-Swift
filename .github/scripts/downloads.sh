#!/bin/bash
# iPhone: the download tests on the fix, then again with the old rule put back (those must fail).
set -uo pipefail
sign=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=)
id="$(xcrun simctl list devices available --json | jq -r '[.devices|to_entries[]|select(.key|contains("SimRuntime.iOS"))]|sort_by(.key|[scan("[0-9]+")|tonumber])|reverse|.[].value[]|select(.name|startswith("iPhone"))|.udid' | head -1)"
xcrun simctl boot "$id" || true
xcrun simctl bootstatus "$id" -b > /dev/null
run() {
  xcodebuild test -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$id" -derivedDataPath build "${sign[@]}" \
    -only-testing:PigTVTests/RecordingDownloadsTests -only-testing:PigTVTests/RemoveDownloadUndoTests \
    -resultBundlePath "$1.xcresult" > "$1.log" 2>&1
  grep -E "error:" "$1.log" | sort -u | head -60
  xcrun xcresulttool get test-results tests --path "$1.xcresult" > "$1.json" && python3 .github/scripts/units-report.py "$GITHUB_STEP_SUMMARY" "$1.json" "$1"
}
run iPhone-fix || exit 1
python3 - <<'P'
p='PigKit/Sources/RecordingsCore/RecordingDownloads.swift'; s=open(p).read()
a="        if a == b { return .same }\n"; assert s.count(a)==1
open(p,'w').write(s.replace(a, "        if a == b || identities.isEmpty && a.isEmpty { return .same }\n        if a != b { return .other } // the old rule\n"))
P
run iPhone-old-rule
