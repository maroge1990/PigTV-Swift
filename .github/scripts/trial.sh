#!/bin/bash
# <platform> <simulator> [test classes...]: compile (unless NOBUILD), then the unit tests (all, or those named).
set -uo pipefail
export PIGTV_GOLDEN_DIR="$PWD/server-golden/test/golden" SIMULATOR_PIGTV_GOLDEN_DIR="$PWD/server-golden/test/golden"
p=$1; m=$2; shift 2; only=(); for t in "$@"; do only+=("-only-testing:PigTVTests/$t"); done; [ $# -gt 0 ] || only=(-only-testing:PigTVTests)
id="$(xcrun simctl list devices available --json | jq -r --arg p "$p" --arg m "$m" '[.devices|to_entries[]|select(.key|contains("SimRuntime."+$p))]|sort_by(.key|[scan("[0-9]+")|tonumber])|reverse|.[].value[]|select(.name|startswith($m))|.udid' | head -1)"
[ -n "$id" ] || { xcrun simctl list devices available; exit 1; }
args=(-project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "id=$id" -derivedDataPath build-x)
if [ -z "${NOBUILD:-}" ]; then
  xcodebuild build-for-testing "${args[@]}" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= > build.log 2>&1 || { echo "COMPILE FAILED"; grep -E "error:" build.log | sort -u | head -80; tail -20 build.log; exit 1; }
  echo "COMPILED"; grep -E "warning:" build.log | grep -E "Recorded|Recordings|PigPopUpHost|AppPresenter|LateNotice|RecordWhile" | sort -u | head -20
fi
xcrun simctl boot "$id" || true; xcrun simctl bootstatus "$id" -b > /dev/null
rm -rf u.xcresult; xcodebuild test-without-building "${args[@]}" "${only[@]}" -skip-testing:PigTVTests/PigTVTests/testServerContracts -resultBundlePath u.xcresult > test.log 2>&1; r=$?
xcrun xcresulttool get test-results tests --path u.xcresult > tests.json || { tail -40 test.log; exit 1; }
python3 .github/scripts/units-report.py "$GITHUB_STEP_SUMMARY" tests.json "$p $m ${EXPECT_FAIL:+(old code)}"
[ -z "${EXPECT_FAIL:-}" ] || { [ $r -ne 0 ]; exit $?; }
exit $r
