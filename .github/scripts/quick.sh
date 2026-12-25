#!/bin/bash
# One Mac: compile for the Apple TV and the iPhone 17e, the test classes #646 to #650 touch, then the unit ones again with old rules put back.
set -uo pipefail
bad=0
sign=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=)
units=(ChannelIdentityTests PlaceholderFallbackTests SignInFlowTests SignInRestoreTests SignInStepTests TopShelfTests TopShelfCardTests GuideGridMathTests GuideCategoriesTests GuideChromeTests GuideExtendOffMainTests ZapListTests PlayOverCoversTests MeasuredQualityTests PlayerQualityListTests SearchPhoneTests RecordingDownloadsTests RemoveDownloadUndoTests SettingsPhoneTests PlayerRowPanelTests SharedLookTests PlayerSharedTests GuideLoadReviewTests GuideModelTests AlertTests WatchReminderTests TopShelfGamesTests)
only=(); for u in "${units[@]}"; do only+=("-only-testing:PigTVTests/$u"); done
sim() { xcrun simctl list devices available --json | jq -r --arg p "$1" --arg m "$2" \
  '[.devices|to_entries[]|select(.key|contains("SimRuntime."+$p))]|sort_by(.key|[scan("[0-9]+")|tonumber])|reverse|.[].value[]|select(.name|startswith($m))|.udid' | head -1; }
compile() { # platform, id
  xcodebuild build-for-testing -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$2" -derivedDataPath "build-$1" "${sign[@]}" > "build-$1.log" 2>&1 \
    && echo "COMPILED $1" | tee -a "$GITHUB_STEP_SUMMARY" && return 0
  echo "COMPILE FAILED $1" | tee -a "$GITHUB_STEP_SUMMARY"
  grep -E "error:" "build-$1.log" | sort -u | head -100 | tee -a "$GITHUB_STEP_SUMMARY"; tail -30 "build-$1.log"; return 1
}
run() { # name, platform, id, tests...
  local n="$1" p="$2" id="$3"; shift 3
  xcodebuild test-without-building -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$id" -derivedDataPath "build-$p" "$@" -resultBundlePath "$n.xcresult" > "$n.log" 2>&1
  xcrun xcresulttool get test-results tests --path "$n.xcresult" > "$n.json" && python3 .github/scripts/units-report.py "$GITHUB_STEP_SUMMARY" "$n.json" "$n" || { tail -40 "$n.log"; return 1; }
  [ "$n" = tv-old-rules ] || [ "${n%-again}" != "$n" ] && return 0
  local again=(); while read -r t; do again+=("-only-testing:$t"); done < <(jq -r '..|objects|select(.nodeType=="Test Case" and .result=="Failed")|.nodeIdentifier' "$n.json" | sort -u | sed "s|^|$( [[ $n == *ui ]] && echo PigTVUITests || echo PigTVTests )/|; s|()$||")
  [ ${#again[@]} = 0 ] || run "$n-again" "$p" "$id" "${again[@]}" || return 1
}
tv="$(sim tvOS 'Apple TV 4K')"; phone="$(sim iOS 'iPhone 17e')"; [ -n "$tv" ] && [ -n "$phone" ] || { xcrun simctl list devices available; exit 1; }
if compile tvOS "$tv"; then
  run tv-units tvOS "$tv" "${only[@]}" || bad=1
  run tv-ui tvOS "$tv" -only-testing:PigTVUITests/OfflineUITests -only-testing:PigTVUITests/SignInUITests -only-testing:PigTVUITests/SettingsUITests -only-testing:PigTVUITests/TopShelfCardsUITests || bad=1
  xcrun simctl shutdown "$tv" || true
else bad=1; fi
pad="$(sim iOS 'iPad Pro 13-inch')"
if compile iOS "$phone"; then
  run phone-units iOS "$phone" "${only[@]}" || bad=1
  run phone-ui iOS "$phone" -only-testing:PigTVUITests/OfflineTouchUITests || bad=1
  xcrun simctl shutdown "$phone" || true
  run pad-units iOS "$pad" "${only[@]}" || bad=1
  run pad-ui iOS "$pad" -only-testing:PigTVUITests/IPadSettingsUITests -only-testing:PigTVUITests/OfflineTouchUITests || bad=1
  xcrun simctl shutdown "$pad" || true
else bad=1; fi
rm -rf build-iOS
[ $bad = 0 ] || exit 1
# The proof: with the old rules back, the new tests must fail.
python3 - <<'P'
import re
def put(p, a, b):
    p = 'PigKit/Sources/' + p; s = open(p).read(); assert s.count(a) >= 1, (p, a); open(p, 'w').write(s.replace(a, b))
put('PigBase/Models.swift', '        return identityKey == other.identityKey\n', '        return id == other.id\n')
put('PigBase/Models.swift', '        return identityKey == row.identityKey\n', '        return id == row.id || identityKey == row.identityKey\n')
put('PigBase/DVRModels.swift', 'keys.contains(identityKey) || (identityKey == id ? positions.contains(id) : keys.contains(id))', 'keys.contains(identityKey) || keys.contains(id) || positions.contains(id)')
put('PigBase/DVRModels.swift', 'slice[updated[index].identityKey] ?? slice[updated[index].id]', 'slice[updated[index].id]')
put('GuideCore/GuideData.swift', 'merged[channel.identityKey, default: []]', 'merged[channel.id, default: []]')
put('GuideCore/GuideData.swift', '        let there = guideChannel(id: id)\n', '        if let old = guideChannel(id: id) { return old }\n        let there: GuideChannel? = nil\n')
put('PigState/PlaybackModel.swift', '|| !sameIdentity else', 'else')
put('PigState/AppModel.swift', '        if case PigTVError.http(let status) = error { return (300..<400)', '        if true { return false }\n        if case PigTVError.http(let status) = error { return (300..<400)')
put('PigState/AppModel.swift', '                keepsLink = true\n', '')
put('PigState/AppModel.swift', 'pendingAlert.map({ $0.recipient == nil }) ?? !keepsLink', '!keepsLink')
put('PigState/AppModel.swift', 'try await withTaskCancellationHandler { try await userAnswer.value } onCancel: { userAnswer.cancel() }', 'try await userAnswer.value')
put('PigState/TopShelfExport.swift', '?? (programme.start >= now)', '?? (programme.start >= now) && slots.count < 2')
put('RecordingsCore/RecordingDownloads.swift', 'for item in Array(items.values) { setAside(item) }', 'store.removeEverything(); items = [:]; save()')
put('RecordingsCore/RecordingDownloads.swift', 'username == account.username else { return false }', 'username != "" else { return here }')
P
if compile tvOS "$tv"; then run tv-old-rules tvOS "$tv" "${only[@]}"; else exit 1; fi
