#!/bin/bash
# player.sh <full|quick|proof> <platform> <simulator>. Trial only: compile, then the player's tests (quick), all unit tests and the player's
# screen tests (full), or the new tests on the old behaviour, which must fail (proof). What fails runs once more, alone.
set -uo pipefail
mode=$1; p=$2; m=$3; E=${4:-expected.txt}; mkdir -p out; bad=0; H=.github/scripts
export PIGTV_GOLDEN_DIR="$PWD/server-golden/test/golden" SIMULATOR_PIGTV_GOLDEN_DIR="$PWD/server-golden/test/golden"
sign=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=)
compile() { xcodebuild build-for-testing -IDEBuildingContinueBuildingAfterErrors=YES -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV "$@" "${sign[@]}" > out/build.log 2>&1 \
  || { echo "COMPILE FAILED $*"; grep -E "error:" out/build.log | sort -u | head -80; tail -15 out/build.log; return 1; }; echo "COMPILED $1 $2"; }
[ "$mode" != base ] || cp .github/scripts/old-tests/PlayerPhoneTests.swift PigTVTests/ || exit 1
[ "$mode" != base ] || cp .github/scripts/old-tests/HostedScreen.swift PigTVTests/Support/ || exit 1
[ "$mode" != proof ] || python3 $H/mutate.py || exit 1
if [ "$mode" = quick ]; then sh Tools/test-contracts.sh > out/contracts.log 2>&1 && echo "PASSED contracts" || { bad=1; echo "FAILED contracts"; tail -30 out/contracts.log; }; fi
if [ "$mode" = quick ]; then compile -destination 'generic/platform=tvOS Simulator' ARCHS=arm64 -derivedDataPath build-tv || bad=1; rm -rf build-tv; fi
id="$(xcrun simctl list devices available --json | jq -r --arg p "$p" --arg m "$m" '[.devices|to_entries[]|select(.key|contains("SimRuntime."+$p))]|sort_by(.key|[scan("[0-9]+")|tonumber])|reverse|.[].value[]|select(.name==$m or (.name|startswith($m+" (")))|.udid' | head -1)"
[ -n "$id" ] || { xcrun simctl list devices available; exit 1; }
if [ "$mode" != proof ]; then # the players' screen tests skip without the review movie
  command -v ffmpeg >/dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install -q ffmpeg > out/brew.log 2>&1
  zsh Tools/generate-brand-review-media.sh > out/media.log 2>&1; [ -f /private/tmp/pig-deep-media/review.mp4 ] || { echo "FAILED no review movie"; tail -5 out/media.log; exit 1; }
fi
args=(-project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$id" -derivedDataPath build)
compile -destination "id=$id" -derivedDataPath build || exit 1
xcrun simctl boot "$id" || true; xcrun simctl bootstatus "$id" -b > /dev/null
run() { local n=$1; shift
  xcodebuild test-without-building "${args[@]}" "$@" -resultBundlePath "$n.xcresult" > "out/$n.log" 2>&1
  xcrun xcresulttool get test-results tests --path "$n.xcresult" > "out/$n.json" || { tail -40 "out/$n.log"; bad=1; return; }
  python3 $H/units-report.py "$GITHUB_STEP_SUMMARY" "out/$n.json" "$n $m" | tee "out/$n.txt"; }
again() { # what failed in $1, target $2, once more
  local o=(); while read -r t; do o+=("-only-testing:$2/$t"); done < <(sed -n 's/^FAILED \([^ ]*\)().*/\1/p; s/^FAILED \([^ (]*\) .*/\1/p' "out/$1.txt" | sort -u)
  [ ${#o[@]} -gt 0 ] || return 0; [ ${#o[@]} -le 40 ] || { bad=1; return; }
  run "again-$1" "${o[@]}"; ! grep -q '^FAILED' "out/again-$1.txt" || bad=1; }
only() { sed "s/^/-only-testing:$1\//" "$2" | tr '\n' ' '; }
case "$mode" in
diag) run diag -only-testing:PigTVTests/RealPlaybackTests/testDiagLatePause; grep -h DIAG out/diag.log | cut -c1-900
  for i in 1 2 3; do run "start-$i" -only-testing:PigTVTests/RealPlaybackTests/testTheStartWaitFollowsThePlayer; done ;;
pad) ui="-only-testing:PigTVUITests/TouchPlayerButtonsUITests"; [[ "$m" != iPad* ]] || ui="$ui -only-testing:PigTVUITests/PadPlayerUITests"
  for i in 1 2 3; do run "calm-$i" $ui; done ;;
cure) run ui -only-testing:PigTVUITests/TouchPlayerButtonsUITests; run touch-after -only-testing:PigTVTests/TouchJourneyRulesTests -only-testing:PigTVTests/TouchPagesJourneyRulesTests -only-testing:PigTVTests/PlayerPhoneTests; run units -only-testing:PigTVTests -skip-testing:PigTVTests/PigTVTests/testServerContracts; again units PigTVTests
  sed -i '' 's/, keepsSize: true)/)/' PigTVTests/PlayerPhoneTests.swift; compile -destination "id=$id" -derivedDataPath build || exit 1
  run old -only-testing:PigTVTests/PlayerPhoneTests/testTheScreenKeepsItsSizeInAnUprightWindow; grep -q '^FAILED' out/old.txt && echo 'UNITS PROVEN' || echo 'UNITS NOT PROVEN' ;;
fresh) run touch-first -only-testing:PigTVTests/TouchJourneyRulesTests -only-testing:PigTVTests/TouchPagesJourneyRulesTests; run units -only-testing:PigTVTests -skip-testing:PigTVTests/PigTVTests/testServerContracts; run touch-after -only-testing:PigTVTests/TouchJourneyRulesTests -only-testing:PigTVTests/TouchPagesJourneyRulesTests; again units PigTVTests ;;
base) run touch-first -only-testing:PigTVTests/TouchJourneyRulesTests -only-testing:PigTVTests/TouchPagesJourneyRulesTests; for c in TouchPlayerButtonsUITests PlayerSlowStartUITests OutsidePlayUITests; do run "ui-$c" -only-testing:PigTVUITests/$c; run "touch-after-$c" -only-testing:PigTVTests/TouchJourneyRulesTests -only-testing:PigTVTests/TouchPagesJourneyRulesTests; done ;;
card) touch /tmp/pig-turn; for i in 1 2 3; do run "turning-$i" -only-testing:PigTVTests/PlayerPhoneTests; done; rm /tmp/pig-turn
  run screens -only-testing:PigTVUITests/TouchPlayerButtonsUITests -only-testing:PigTVUITests/PlayerSlowStartUITests -only-testing:PigTVUITests/OutsidePlayUITests
  run after -only-testing:PigTVTests/PlayerPhoneTests; run units -only-testing:PigTVTests -skip-testing:PigTVTests/PigTVTests/testServerContracts; again units PigTVTests
  sed -i '' 's/, keepsSize: true)/)/' PigTVTests/PlayerPhoneTests.swift; compile -destination "id=$id" -derivedDataPath build || exit 1
  run old -only-testing:PigTVTests/PlayerPhoneTests/testTheScreenKeepsItsSizeWhileThePhoneTurnsBack; grep -q '^FAILED' out/old.txt && echo "UNITS PROVEN" || echo "UNITS NOT PROVEN"
  touch /tmp/pig-turn; run oldcard -only-testing:PigTVTests/PlayerPhoneTests/testAGameHasItsScoreAndButtonsOnOneCard ;;
turn) run diagturn -only-testing:PigTVTests/PlayerPhoneTests/testDiagLeftoverTurn; grep -h DIAG out/diagturn.log | cut -c1-900
  for i in 1 2 3 4 5; do run "order-$i" -only-testing:PigTVTests/PlayerCoverTests/testThePlayersViewStaysThroughAReconnect -only-testing:PigTVTests/PlayerPhoneTests/testAGameHasItsScoreAndButtonsOnOneCard; done
  for i in 1 2; do run "alone-$i" -only-testing:PigTVTests/PlayerPhoneTests/testAGameHasItsScoreAndButtonsOnOneCard; done
  run classes -only-testing:PigTVTests/PlayerCoverTests -only-testing:PigTVTests/PlayerGamesTests -only-testing:PigTVTests/PlayerLookTests -only-testing:PigTVTests/PlayerPhoneLayoutTests -only-testing:PigTVTests/PlayerPhoneTests ;;
closing) run units -only-testing:PigTVTests/PlayerPhoneTests -only-testing:PigTVTests/ZapListTests -only-testing:PigTVTests/ChannelIdentityTests -only-testing:PigTVTests/PlayerCoverTests -only-testing:PigTVTests/PlayerGamesTests -only-testing:PigTVTests/PlayerTuningCardTests -only-testing:PigTVTests/PlayerButtonsTests -only-testing:PigTVTests/RealPlaybackTests -only-testing:PigTVTests/RecordingStopTests -only-testing:PigTVTests/BrandRulesTests; again units PigTVTests
  sed -i '' '/closedWith = PlayContext/d' PigKit/Sources/PigState/AppModel.swift; ! grep -q 'closedWith = PlayContext' PigKit/Sources/PigState/AppModel.swift || exit 1
  compile -destination "id=$id" -derivedDataPath build || exit 1
  run old -only-testing:PigTVTests/PlayerCoverTests/testAClosingTuningCardKeepsItsGame -only-testing:PigTVTests/PlayerPhoneTests/testAClosingPlayersControlsStayTheGames; grep '^FAILED' out/old.txt && echo "UNITS PROVEN" || echo "UNITS NOT PROVEN" ;;
fix) run units -only-testing:PigTVTests/RealPlaybackTests -only-testing:PigTVTests/RecordingStopTests -only-testing:PigTVTests/InterruptedPlayTests -skip-testing:PigTVTests/RealPlaybackTests/testDiagLatePause; again units PigTVTests
  run diag -only-testing:PigTVTests/RealPlaybackTests/testDiagLatePause; grep -h DIAG out/diag.log | cut -c1-600
  git apply .github/scripts/old-app.patch && compile -destination "id=$id" -derivedDataPath build || exit 1
  run old -only-testing:PigTVTests/RealPlaybackTests/testAPauseAsTheStartWaitRunsOutIsKept; grep -q '^FAILED' out/old.txt && echo "UNITS PROVEN" || echo "UNITS NOT PROVEN" ;;
quick) run units $(only PigTVTests $H/quick.txt); again units PigTVTests ;;
proof) run proof $(only PigTVTests $H/$E)
  while read -r t; do grep -q "^FAILED $t" out/proof.txt && echo "PROVEN $t" || { echo "NOT PROVEN $t"; bad=1; }; done < $H/$E ;;
screens) run screens $(only PigTVUITests $H/screens.txt); again screens PigTVUITests
  run units -only-testing:PigTVTests/TopShelfGamesTests; again units PigTVTests ;;
full) run screens $(only PigTVUITests $H/screens.txt); again screens PigTVUITests
  run units -only-testing:PigTVTests -skip-testing:PigTVTests/PigTVTests/testServerContracts; again units PigTVTests ;;
esac
exit $bad
