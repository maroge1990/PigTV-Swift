#!/bin/bash
# Advisory, trial branch only (#444): the changed unit test classes, repeated on a quiet and on a busy Mac, with the new
# tests and (iOS) with the old ones, so a pass is not luck. BASE = the commit before the test fixes.
set -uo pipefail
BASE="$1"
NEW="$(git rev-parse HEAD)"
CLASSES="$(git diff "$BASE" --name-only -- PigTVTests | grep '\.swift$' | xargs sed -nE 's/^(@MainActor )?(final )?class ([A-Za-z0-9]+): *XCTestCase.*/\3/p' | sort -u)"
[ -n "$CLASSES" ] || { echo "no classes"; exit 1; }
echo "classes: $(echo $CLASSES)"
ONLY=(); for c in $CLASSES; do ONLY+=("-only-testing:PigTVTests/$c"); done
SIGN=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=)
LOAD=()
busy() { for _ in $(seq $(($(sysctl -n hw.ncpu) * 2))); do yes > /dev/null & LOAD+=($!); done; }
quiet() { [ ${#LOAD[@]} -gt 0 ] || return 0; kill "${LOAD[@]}" 2> /dev/null; wait "${LOAD[@]}" 2> /dev/null; LOAD=(); }
trap quiet EXIT

device() { # platform, name
  xcrun simctl list devices available --json | jq -r --arg p "$1" --arg m "$2" \
    '[.devices|to_entries[]|select(.key|contains("SimRuntime."+$p))]|sort_by(.key|[scan("[0-9]+")|tonumber])|reverse|.[].value[]|select(.name|startswith($m))|.udid' | head -1
}
build() { # label, udid
  xcodebuild build-for-testing -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$2" -derivedDataPath build "${SIGN[@]}" \
    > "$1-build.log" 2>&1 && { echo "BUILT $1"; return 0; }
  echo "BUILD FAILED $1"; grep -E "error:" "$1-build.log" | sort -u | head -60; return 1
}
run() { # label, udid, times
  local only=("${ONLY[@]}"); [ -z "$PICK" ] || only=($PICK)
  xcodebuild test-without-building -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$2" -derivedDataPath build \
    "${only[@]}" -test-iterations "$3" -resultBundlePath "$1.xcresult" "${SIGN[@]}" > "$1.log" 2>&1
  local rc=$?
  echo "RUN $1 x$3: exit $rc, passed $(grep -cE "^Test [Cc]ase .* passed" "$1.log"), failed $(grep -cE "^Test [Cc]ase .* failed" "$1.log")"
  grep -E "^Test [Cc]ase .* failed" "$1.log" | sed -E 's/ \(.*//' | sort | uniq -c
  grep -E "error: " "$1.log" | sed -E 's/^.*error: //' | cut -c1-300 | sort | uniq -c | head -40
  return $rc
}

PICK=
RC=0
start() { ID="$(device "$1" "$2")"; [ -n "$ID" ] || { echo "no $2"; exit 1; }; xcrun simctl boot "$ID"; xcrun simctl bootstatus "$ID" -b > /dev/null; }
start iOS "iPhone 17"
echo "cores: $(sysctl -n hw.ncpu)"
# Each cause made certain, three times: the new tests pass with it, the old ones fail.
PICK="$(python3 .github/scripts/plant.py)" && build new-planted "$ID" && run new-planted "$ID" 3 || RC=1
grep -E "^Test [Cc]ase .*(passed|failed)" new-planted.log
git checkout -q "$NEW" -- PigTVTests PigKit
PICK=; ONLY=(); for c in CacheTests SignInFlowTests SportFollowSettingsModelTests RealPlaybackTests QuickRecordPressReadTests RecordPressSupersededReadTests RecordingDownloadsTests PlaybackLifecycleTests ChannelArtworkTests; do ONLY+=("-only-testing:PigTVTests/$c"); done
build new-iOS "$ID" && run new-iOS "$ID" 3 || RC=1 # as they are, nothing planted
xcrun simctl shutdown "$ID"
start tvOS "Apple TV 4K"
build new-tvOS "$ID" && run new-tvOS "$ID" 3 || RC=1
exit $RC
