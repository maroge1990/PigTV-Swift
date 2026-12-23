#!/bin/bash
# Trial only: screenshots of the players' glass over two CC BY 2.0 photos (Open Images), played as video.
set -uo pipefail
D=/private/tmp/pig-glass; mkdir -p $D "$PWD/shots"
command -v ffmpeg || HOMEBREW_NO_AUTO_UPDATE=1 brew install -q ffmpeg || exit 1
B=https://open-images-dataset.s3.amazonaws.com/validation
curl -sf -o $D/bright.jpg $B/b71cea8606ae7834.jpg && curl -sf -o $D/ordinary.jpg $B/5bf354dac89b06c7.jpg || exit 1
for n in bright ordinary; do
  ffmpeg -v error -y -loop 1 -framerate 25 -i $D/$n.jpg -f lavfi -i anullsrc=r=48000:cl=stereo -t 120 \
    -vf "scale=1920:1080:force_original_aspect_ratio=increase:flags=lanczos,crop=1920:1080,format=yuv420p" \
    -c:v libx264 -preset veryfast -tune stillimage -crf 16 -g 50 -c:a aac -movflags +faststart $D/$n.mp4 || exit 1
done
sign=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=)
bad=0
one() {
  local id
  id="$(xcrun simctl list devices available --json | jq -r --arg p "$1" --arg m "$2" \
    '[.devices|to_entries[]|select(.key|contains("SimRuntime."+$p))]|sort_by(.key|[scan("[0-9]+")|tonumber])|reverse|.[].value[]|select(.name==$m or (.name|startswith($m)))|.udid' | head -1)"
  [ -n "$id" ] || return 1
  xcrun simctl list devices available | grep "$id"
  local args=(-project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$id" -derivedDataPath "build-$1")
  if ! xcodebuild build-for-testing "${args[@]}" "${sign[@]}" > "build-$1.log" 2>&1; then
    echo "COMPILE FAILED $1"; grep -E "error:" "build-$1.log" | sort -u | head -40; return 1
  fi
  echo "COMPILED $1"
  xcrun simctl boot "$id" || true; xcrun simctl bootstatus "$id" -b > /dev/null
  TEST_RUNNER_PIGTV_SCREENSHOT_DIR="$PWD/shots" xcodebuild test-without-building "${args[@]}" \
    -only-testing:PigTVUITests/RolloutShotsUITests > "test-$1.log" 2>&1 || bad=1
  grep -E "GLASS|error:|Executed|SKIP" "test-$1.log" | head -60
  xcrun simctl shutdown "$id" || true
  ls shots
}
one tvOS "Apple TV 4K" || bad=1
rm -rf build-tvOS
one iOS "iPad Pro 13-inch" || bad=1
exit $bad
