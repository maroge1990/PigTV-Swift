#!/bin/sh
# The tvOS tests in tiers, cheapest first, so a failure shows within a minute instead of after the UI suites.
#
#   sh Tools/test.sh fast     contract checks, then the unit tests (~1 min after the build)
#   sh Tools/test.sh push     fast, then the regression UI tests (once per batch: before its review and before the push)
#   sh Tools/test.sh visual   the screenshot and appearance UI tests (before a release or a brand change, ~18 min with the review media)
#   sh Tools/test.sh ios      the unit tests (PigTVTests) and TouchPlayerButtonsUITests on one iPad simulator, then one iPhone simulator, one after the other
#                             (#53). Not part of `all`; PIGTV_IPAD_SIM / PIGTV_IPHONE_SIM name the devices (default: the first
#                             available iPad, and iPhone 17e or else the first available iPhone; the choice is printed)
#   sh Tools/test.sh cloud    the Xcode Cloud workflow's Test - iOS: the XcodeCloud plan (unit and UI tests, its skips) on
#                             one iPhone (PIGTV_IPHONE_SIM, default iPhone 17e). Not part of `all`; run it before a tf tag
#                             (1.16.0: tf/648 and tf/651 failed iPhone UI tests no tier ran)
#   sh Tools/test.sh changed  the changed-area gate (Mark, 19 Dec): the contract checks and every unit test, once, on the Apple
#                             TV, then only the UI suites the change touched (never a VISUAL suite, Mark 21 Dec), per simulator, as PIGTV_SEL_TVOS, PIGTV_SEL_IPHONE
#                             and PIGTV_SEL_IPAD name them (Tools/test-impact.py select; "*" = that platform's whole set,
#                             empty = none). The iPhone runs Xcode Cloud's plan. Every platform runs even after a failure, and
#                             each suite's result is printed (IMPACT-RESULT lines) so the next run can resume. Tools/mac-gate.sh
#                             changed computes the selection.
#   sh Tools/test.sh record   the test impact map: every UI suite alone with code coverage, on each of PIGTV_RECORD_PLATFORMS
#                             (default "tvos iphone ipad"), merged into build/impact/map.json (Tools/mac-gate.sh record brings
#                             it back as Tools/test-impact-map.json). Hours long; not a gate.
#   sh Tools/test.sh all      push, then visual, on the Apple TV only. CI does not run it (D-49)
#   sh Tools/test.sh release  the one full run before a TestFlight (Mark, 23 Dec 2026): everything `changed` can run and the
#                             unit tests, on the Apple TV, the iPhone and the iPad, with no selection and nothing reused, then `visual` (the
#                             Apple TV, as always), and every part must be proven by its results (Tools/release-evidence.py). It
#                             unlocks an upload only through Tools/mac-gate.sh release, which checks the files and keeps the record
#   sh Tools/test.sh light    before a 0.0.1 TestFlight (Mark, 23 Dec 2026): the contract checks, every unit test on each device,
#                             the UI suites Tools/mac-gate.sh light names, and the smoke tests below on each device, proven as
#                             in `release`. What it leaves out, the full run each night covers.
#   sh Tools/test.sh perf     the speed tests only (#362): GuidePerfUITests and the 1,000-channel tab switch; prints their
#                             GUIDE-SCROLL / TABSWITCH lines and the host's facts. In no other tier.
#   sh Tools/test.sh profile  #360 (E1): a Time Profiler trace of the app while GuidePerfUITests.testProfileScenarios presses
#                             down, up and right, summarised by Tools/profile-summary.py (main-thread ms per press by
#                             phase and symbol). The trace is deleted after the summary. In no other tier.
#
# PIGTV_TEST_DESTINATION overrides the simulator. The simulator is shut down at the end: a booted tvOS simulator left
# running crash-loops its system daemons and loads the Mac.
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
TIER="${1:-push}"
# #362: the Guide speed budgets (PIGTV_GUIDEPERF_*, numbers; unset = record only) reach the UI test runner, which takes
# the variables xcodebuild passes on with the TEST_RUNNER_ prefix.
for v in $(env | sed -n 's/^\(PIGTV_GUIDEPERF_[A-Z_]*\)=[0-9.]*$/\1/p'); do
    eval "export TEST_RUNNER_$v=\"\$$v\""
done
DEST="${PIGTV_TEST_DESTINATION:-platform=tvOS Simulator,name=Apple TV 4K (3rd generation),OS=27.0}"

# Screenshot/appearance suites. Every other UI suite is a regression test and runs before a push, so a new suite
# is in the push tier unless it is added here.
VISUAL="SportRedesignShotsUITests SportLiveGridShotsUITests SportReorderShotsUITests RolloutShotsUITests GuideScreensUITests BrandDepthUITests TabFlashUITests BrandSplashUITests TopShelfCardsUITests PigTVUITests PigTVUITestsLaunchTests SnapshotBaselineUITests"
# Speed suites (#362): minutes long and a record, not a gate; only the perf tier runs them.
PERF="GuidePerfUITests"

# The app opens, every tab, sign-in, play and record: single tests, always in the light tier, which must pass, not skip.
SMOKE_TVOS="SplashPageReadyUITests/testTheSplashHandsOverOnlyOnceTheOpeningPageHasItsContent PageHeaderPlacementUITests/testThePigAndTitleStayPutAcrossTabs SignInUITests/testEachStepChangeFocusesItsFirstControl OutsidePlayUITests/testAPlayLinkClosesAnOpenGuidePageAndThePlayerAppears RecordPageUITests/testAProgrammeOffersWhatAndTwoRows"
SMOKE_IPHONE="TouchLayoutUITests/testPhoneRecordSheetStacksItsActionsAndSaysItsExtraTime TouchPlayerButtonsUITests/testLiveTVHasStartOverAtTheBarsStartAndGoToLiveAtItsEnd"
SMOKE_IPAD="IPadSportUpcomingUITests/testRecordFromARowOpensOverUpcomingAndClosingItLeavesUpcomingOpen PadPlayerUITests/testOneTapShowsCardPillsAndTransportAndASecondHidesThem"

# The contract checks run once, in the standalone step below; the unit-test wrapper that runs them again is skipped.
UNIT="-only-testing:PigTVTests -skip-testing:PigTVTests/PigTVTests/testServerContracts"

# -testPlan PigTV: the full plan. The scheme's default is XcodeCloud, which Xcode Cloud's workflow can only take as "Use
# scheme settings" (Xcode 27 offers no plan choice there, #351).
xc() { xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "$DEST" "$@"; }

# #53: the unit tests on iOS. One simulator at a time (an 8 GB Mac): each is shut down before the next one boots.
# $1 = a name the user set (empty: pick), $2 = the pattern to prefer, $3 = the family to fall back to.
pick_sim() {
    if [ -n "$1" ]; then echo "$1"; return; fi
    LIST="$(xcrun simctl list devices available 2>/dev/null | grep -E "^ +$3" | sed -E 's/^ +(.*) \([0-9A-F-]{36}\).*$/\1/')"
    if [ -n "$2" ] && echo "$LIST" | grep -qx "$2"; then echo "$2"; else echo "$LIST" | head -1; fi
}
ios_unit() {
    IPAD="$(pick_sim "${PIGTV_IPAD_SIM:-}" "" iPad)"
    IPHONE="$(pick_sim "${PIGTV_IPHONE_SIM:-}" "iPhone 17e" iPhone)"
    for name in "$IPAD" "$IPHONE"; do
        [ -n "$name" ] || { echo "no iPad / iPhone simulator found (set PIGTV_IPAD_SIM / PIGTV_IPHONE_SIM)" >&2; exit 2; }
        echo "== unit tests on iOS: $name"
        # shellcheck disable=SC2086
        # Codex review of 406: and the touch players' button checks (TouchPlayerButtonsUITests; they skip without the
        # review movie), which no other tier runs on iOS.
        xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "platform=iOS Simulator,name=$name" \
            test $UNIT -only-testing:PigTVUITests/TouchPlayerButtonsUITests -only-testing:PigTVUITests/PhoneGuideOrientationUITests -only-testing:PigTVUITests/PadPlayerUITests
        xcrun simctl shutdown all >/dev/null 2>&1 || true
    done
}
trap 'xcrun simctl shutdown all >/dev/null 2>&1 || true' EXIT

fast() {
    echo "== contract checks"
    sh Tools/test-contracts.sh
    sh Tools/test_contracts_test.sh
    echo "== unit tests"
    # shellcheck disable=SC2086
    xc test-without-building $UNIT
}
regression_ui() {
    echo "== regression UI tests"
    set --
    for s in $VISUAL $PERF; do set -- "$@" "-skip-testing:PigTVUITests/$s"; done
    xc test-without-building -only-testing:PigTVUITests "$@"
}
# release: a part counts only when its result bundle shows that its tests ran on the right device (a clean exit alone also
# follows skips, or no tests at all). First, before the part's time is spent, xcodebuild lists the tests it is about to run:
# $1 the part's name, $2 device, $3 the suites the sources say must be there, $4 the test targets that must be there; the
# rest = the run's own xcodebuild arguments. Then proven, with the same first four.
strict() { [ "$TIER" = release ] || [ "$TIER" = light ]; }
listed() {
    strict || return 0
    PART="$1"; DEVICE="$2"; SUITES="$3"; TARGETS="$4"; shift 4
    mkdir -p build; rm -rf "build/expected-$PART.json"
    xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV "$@" test-without-building -enumerate-tests -test-enumeration-style flat \
        -test-enumeration-format json -test-enumeration-output-path "build/expected-$PART.json" \
        || { echo "NOT PROVEN $DEVICE: xcodebuild could not list the tests"; return 1; }
    /usr/bin/python3 Tools/release-evidence.py list --device "$DEVICE" --expected "build/expected-$PART.json" --suites "$SUITES" --targets "$TARGETS"
}
proven() {
    strict || return 0
    [ -d "build/$1.xcresult" ] || { echo "NOT PROVEN $2: no result bundle (build/$1.xcresult)"; return 1; }
    xcrun xcresulttool get test-results tests --path "build/$1.xcresult" 2>/dev/null \
        | /usr/bin/python3 Tools/release-evidence.py check --device "$2" --expected "build/expected-$1.json" --suites "$3" --targets "$4" --must "${5:-}"
}
visual_ui() {
    # BrandDepthUITests' player checks need a local review movie; make it when ffmpeg is here, else they skip.
    if [ ! -f /private/tmp/pig-deep-media/review.mp4 ] && command -v ffmpeg >/dev/null 2>&1; then
        zsh Tools/generate-brand-review-media.sh >/dev/null 2>&1 || echo "(review media not generated; the player checks will skip)"
    fi
    echo "== visual UI tests"
    rm -rf build/visual.xcresult
    set --
    for s in $VISUAL; do set -- "$@" "-only-testing:PigTVUITests/$s"; done
    listed visual "Apple TV" "$VISUAL" PigTVUITests -testPlan PigTV -destination "$DEST" "$@" || return 1
    xc test-without-building -resultBundlePath build/visual.xcresult "$@" || return 1
    proven visual "Apple TV" "$VISUAL" PigTVUITests
}

perf_facts() {
    echo "-- perf $1: $(sysctl -n hw.model 2>/dev/null) macOS $(sw_vers -productVersion 2>/dev/null)," \
        "$(sysctl -n hw.ncpu 2>/dev/null) CPUs, $(( $(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1073741824 )) GB," \
        "load $(sysctl -n vm.loadavg 2>/dev/null), $(memory_pressure 2>/dev/null | grep -i 'free percentage' | sed 's/.*: //') free"
}
perf_ui() {
    # Not -quiet: the tests' printed lines are the point. Each run keeps its own folder, build/perf-<UTC time>/ (the result
    # bundle and the full output), so a second run neither fails on a used result-bundle path nor overwrites the first's log.
    echo "== perf UI tests"
    RUN="build/perf-$(date -u +%Y%m%dT%H%M%SZ)"
    while [ -e "$RUN" ]; do RUN="$RUN-x"; done
    mkdir -p "$RUN"
    echo "-- perf run folder: $RUN"
    echo "-- perf simulator: $DEST"
    perf_facts before
    RC=0
    xcodebuild -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "$DEST" -resultBundlePath "$RUN/perf.xcresult" \
        test-without-building -only-testing:PigTVUITests/GuidePerfUITests \
        -only-testing:PigTVUITests/TabSwitchUITests/testSwitchingTabsOnAThousandChannelsIsQuick > "$RUN/perf-output.log" 2>&1 || RC=$?
    xcrun simctl list devices booted 2>/dev/null | grep -i "apple tv" | sed 's/^ */-- perf booted: /'
    perf_facts after
    grep -E "GUIDE-SCROLL|GUIDE-SIGNPOST|TABSWITCH|measured \[|error:|Test Case .*(passed|failed)" "$RUN/perf-output.log" || true
    echo "-- perf output: $RUN/perf-output.log"
    if [ "$RC" != 0 ]; then tail -40 "$RUN/perf-output.log"; exit "$RC"; fi
}

# #360 (E1): the profile tier. The UI test launches the app and waits before its presses; xctrace attaches to the app's
# process as soon as it exists and records until the app quits (the test's end).
profile_ui() {
    echo "== profile UI test"
    RUN="build/profile-$(date -u +%Y%m%dT%H%M%SZ)"
    mkdir -p "$RUN"
    perf_facts before
    export TEST_RUNNER_PIGTV_GUIDEPERF_PROFILE=1
    xcodebuild -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "$DEST" -resultBundlePath "$RUN/profile.xcresult" \
        test-without-building -only-testing:PigTVUITests/GuidePerfUITests/testProfileScenarios > "$RUN/profile-output.log" 2>&1 &
    XPID=$!
    APP=""
    i=0
    while [ -z "$APP" ] && [ $i -lt 600 ]; do
        APP="$(pgrep -n -x PigTV || true)"
        [ -n "$APP" ] || { sleep 0.2; i=$((i + 1)); }
    done
    SIM="$(xcrun simctl list devices booted 2>/dev/null | grep -i "apple tv" | grep -oE '[0-9A-F-]{36}' | head -1)"
    echo "-- profile app pid: ${APP:-none}, simulator: ${SIM:-none}"
    if [ -n "$APP" ] && [ -n "$SIM" ]; then
        # A simulator app is attached through its simulator device (a host-side attach does not find it).
        xcrun xctrace record --template 'Time Profiler' --instrument os_signpost --device "$SIM" --attach "$APP" --time-limit 240s \
            --no-prompt --output "$RUN/guide.trace" > "$RUN/xctrace.log" 2>&1 || echo "-- xctrace record exited $?"
        tail -5 "$RUN/xctrace.log"
    fi
    RC=0
    wait $XPID || RC=$?
    grep -E "GUIDE-SCROLL|PROFILE-|error:|Test Case .*(passed|failed|skipped)" "$RUN/profile-output.log" || true
    if [ -d "$RUN/guide.trace" ]; then
        xcrun xctrace export --input "$RUN/guide.trace" --xpath '/trace-toc/run[@number="1"]/data/table[@schema="time-profile"]' \
            --output "$RUN/time-profile.xml" > /dev/null 2>&1 || echo "-- time-profile export failed"
        xcrun xctrace export --input "$RUN/guide.trace" --xpath '/trace-toc/run[@number="1"]/data/table[@schema="os-signpost"]' \
            --output "$RUN/signposts.xml" > /dev/null 2>&1 || echo "-- signpost export failed"
        PRESSES="$(sed -n 's/.*PROFILE-PRESSES \([0-9,]*\).*/\1/p' "$RUN/profile-output.log" | tail -1)"
        /usr/bin/python3 Tools/profile-summary.py "$RUN/time-profile.xml" "$RUN/signposts.xml" "$PRESSES" "$RUN/samples.json.gz" \
            || echo "-- summary failed"
        # The main thread's samples (time, weight, stack), compressed, for summarising again off the Mac.
        if [ -s "$RUN/samples.json.gz" ]; then echo "PROFILE-DATA-BEGIN"; base64 < "$RUN/samples.json.gz"; echo "PROFILE-DATA-END"; fi
        du -sh "$RUN/guide.trace" "$RUN"/*.xml 2>/dev/null | sed 's/^/-- size /'
        rm -rf "$RUN/guide.trace" "$RUN/time-profile.xml" "$RUN/signposts.xml" "$RUN/samples.json.gz"
    else
        echo "-- no trace recorded"; cat "$RUN/xctrace.log"
    fi
    perf_facts after
    if [ "$RC" != 0 ]; then tail -40 "$RUN/profile-output.log"; exit "$RC"; fi
}

# The changed tier and the record tier (Mark, 19 Dec 2026: the app's gate runs what a change touched, as the server's
# D-82 does). The suites come from Tools/test-impact.py.
IPHONE_DEST() { echo "platform=iOS Simulator,name=$(pick_sim "${PIGTV_IPHONE_SIM:-}" "iPhone 17e" iPhone)"; }
IPAD_DEST() { echo "platform=iOS Simulator,name=$(pick_sim "${PIGTV_IPAD_SIM:-}" "" iPad)"; }

# $1 platform, $2 result bundle, $3 xcodebuild's exit code: one IMPACT-RESULT line per suite (pass / fail / unverified).
# Codex round 1 (high): a pass needs every case passed or skipped with at least one passed, and a run that exited cleanly;
# a suite of skips only, or any suite of a run that stopped with an error, is unverified (it runs again next time).
impact_results() {
    [ -d "$2" ] || { echo "IMPACT-RESULT $1 unknown"; return 0; }
    xcrun xcresulttool get test-results tests --path "$2" 2>/dev/null | /usr/bin/python3 -c '
import json, sys
platform, clean = sys.argv[1], sys.argv[2] == "0"
res = {}
def walk(node, suite, ui):
    kind = node.get("nodeType")
    if kind == "Unit test bundle" or kind == "UI test bundle": ui = node.get("name") == "PigTVUITests"
    if kind == "Test Suite": suite = node.get("name")
    if kind == "Test Case" and suite and ui:
        res.setdefault(suite, set()).add(node.get("result", ""))
    if kind == "Failure Message":
        # the assert text, which the quiet run never prints and the cleanup deletes with the bundle
        print("FAILURE %s %s :: %s" % (platform, suite, node.get("name", "")[:600]))
    for child in node.get("children", []): walk(child, suite, ui)
for node in json.load(sys.stdin).get("testNodes", []): walk(node, None, False)
for suite, rs in sorted(res.items()):
    if "Failed" in rs: verdict = "fail"
    elif clean and "Passed" in rs and rs <= {"Passed", "Skipped"}: verdict = "pass"
    elif clean and rs == {"Skipped"}: verdict = "skip"  # every case skipped, in a run that ended cleanly
    else: verdict = "unverified"
    print("IMPACT-RESULT %s %s %s" % (platform, verdict, suite))
' "$1" "$3" || echo "IMPACT-RESULT $1 unknown"
}

# $1 platform, $2 destination, $3 plan, $4 selection ("*" or suite names), $5 the full set's xcodebuild arguments,
# $6 suites that may skip every test here (PIGTV_SKIPOK_*: the map saw them skip on this device).
# Codex round 2 (medium): a selection must leave evidence. Every selected suite needs a pass or a failure in the result
# bundle; one that only skipped (unless the map says it skips here), or that has no result, fails the gate. The whole set
# ("*") is judged by xcodebuild's exit code, as the push tier always was.
changed_ui() {
    SMOKE=""
    if [ "$TIER" = light ]; then
        case "$1" in tvos) SMOKE="$SMOKE_TVOS" ;; iphone) SMOKE="$SMOKE_IPHONE" ;; ipad) SMOKE="$SMOKE_IPAD" ;; esac
    fi
    [ -n "$4$SMOKE" ] || { echo "== $1: no UI suite touched"; return 0; }
    rm -rf "build/changed-$1.xcresult"
    if [ "$4" = "*" ]; then
        echo "== $1: every UI suite (the selection could not judge)"
        # shellcheck disable=SC2086
        set -- "$1" "$2" "$3" "$4" "$6" $5
    else
        # Codex round 1 (medium, gate trims): this runner never runs a speed or screenshot suite in the changed gate; a
        # selection that names one disagrees with it (a selector reading another list), so the gate fails, not runs it.
        for s in $4; do
            case " $PERF $VISUAL " in *" $s "*) echo "== $1: the selection names $s, a speed/screenshot suite this runner never runs here: the gate fails"; return 1 ;; esac
        done
        echo "== $1 UI suites: $4"
        [ -z "$SMOKE" ] || echo "== $1 smoke tests: $SMOKE"
        ARGS=""; for s in $4 $SMOKE; do ARGS="$ARGS -only-testing:PigTVUITests/$s"; done
        # The Apple TV cannot run the tests of the touch screens, and Xcode Cloud does not run before this upload.
        [ "$TIER" != light ] || [ "$1" = tvos ] || ARGS="$ARGS $UNIT"
        # shellcheck disable=SC2086
        set -- "$1" "$2" "$3" "$4" "$6" $ARGS
    fi
    P="$1"; D="$2"; PLAN="$3"; SEL="$4"; SKIPOK="$5"; shift 5
    RC=0
    if strict; then
        TARGETS="PigTVUITests PigTVTests"
        case "$P" in tvos) ON="Apple TV"; TARGETS=PigTVUITests ;; iphone) ON=iPhone ;; *) ON=iPad ;; esac
        SOURCES="$(/usr/bin/python3 Tools/test-impact.py suites --platform "$P" || echo unknown)"
        [ "$TIER" != light ] || SOURCES="$SEL"
        xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -testPlan "$PLAN" -destination "$D" build-for-testing || return 1
        listed "changed-$P" "$ON" "$SOURCES" "$TARGETS" -testPlan "$PLAN" -destination "$D" "$@" || return 1
    fi
    xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -testPlan "$PLAN" -destination "$D" \
        -resultBundlePath "build/changed-$P.xcresult" test "$@" || RC=$?
    RES="$(impact_results "$P" "build/changed-$P.xcresult" "$RC")"
    printf '%s\n' "$RES"
    # how long each screen test took, one TIME line each (a report only, never a reason to fail)
    /usr/bin/python3 Tools/test-times.py "$P" "build/changed-$P.xcresult" 2>/dev/null | grep "^TIME" || true
    if strict; then proven "changed-$P" "$ON" "$SOURCES" "$TARGETS" "$SMOKE" || RC=1; fi
    xcrun simctl shutdown all >/dev/null 2>&1 || true
    if [ "$SEL" != "*" ] && [ "$RC" = 0 ]; then
        for s in $SEL; do
            V="$(printf '%s\n' "$RES" | sed -n "s/^IMPACT-RESULT $P \([a-z]*\) $s\$/\1/p" | head -1)"
            case "$V" in
                pass|fail) ;;
                skip) case " $SKIPOK " in *" $s "*) ;; *) echo "== $P: $s left no pass (skipped only): the gate fails"; RC=1 ;; esac ;;
                unverified) echo "== $P: $s did not finish cleanly: the gate fails"; RC=1 ;;
                *) echo "== $P: $s has no result in the bundle: the gate fails"; RC=1 ;;
            esac
        done
    fi
    return $RC
}

# The local review movie the player suites play (Tools/generate-brand-review-media.sh, ffmpeg).
review_media() {
    [ -f /private/tmp/pig-deep-media/review.mp4 ] && return 0
    command -v ffmpeg >/dev/null 2>&1 || return 1
    zsh Tools/generate-brand-review-media.sh >/dev/null 2>&1 && [ -f /private/tmp/pig-deep-media/review.mp4 ]
}

# A release run that can no longer pass stops here: the long parts are still to come, and all of it has to run again.
# Not used between the devices' parts: once those have begun, the run goes on so that one run shows every failure.
release_can_pass() {
    ! strict || [ $FAILED = 0 ] || { echo "== $TIER: failed already, so the rest is not run"; exit 1; }
}
changed_tier() {
    FAILED=0
    echo "== build for testing"
    xc build-for-testing || exit 1
    echo "== contract checks"
    sh Tools/test-contracts.sh || FAILED=1
    sh Tools/test_contracts_test.sh || FAILED=1
    if strict; then
        echo "== release gate tests"
        sh Tools/test_release_gate_test.sh || FAILED=1
        release_can_pass
        # The tests of every Apple TV part are listed now, so a list that is not as expected stops the run here, not in 2 h.
        # shellcheck disable=SC2086
        listed unit "Apple TV" "" PigTVTests -testPlan PigTV -destination "$DEST" $UNIT || FAILED=1
        release_can_pass
    fi
    echo "== unit tests"
    rm -rf build/unit.xcresult
    # shellcheck disable=SC2086
    xc test-without-building $UNIT -resultBundlePath build/unit.xcresult || FAILED=1
    proven unit "Apple TV" "" PigTVTests || FAILED=1
    release_can_pass
    echo "== selector tests"
    /usr/bin/python3 Tools/test_impact_test.py >/dev/null 2>&1 || { /usr/bin/python3 Tools/test_impact_test.py; FAILED=1; }
    release_can_pass
    # The player suites need the local review movie; without it they would only skip (and a selected one fails).
    review_media || echo "(review media not generated; a selected player suite will fail for want of it)"
    # Every platform's whole set is every suite but the speed suites and the screenshot suites (Mark, 21 Dec, "both
    # trims": the screenshot suites run only in the visual pass; Tools/test-impact.py never selects them either).
    ALL="-only-testing:PigTVUITests"; for s in $PERF $VISUAL; do ALL="$ALL -skip-testing:PigTVUITests/$s"; done
    changed_ui tvos "$DEST" PigTV "${PIGTV_SEL_TVOS-*}" "$ALL" "${PIGTV_SKIPOK_TVOS-}" || FAILED=1
    # Mark (21 Dec, "both trims"): the unit tests run once, on the Apple TV above; the iPhone and iPad run only their UI
    # suites. The iPhone's run under Xcode Cloud's plan (its skips and missing sources apply, as on Cloud). The iOS
    # build is still proven: by a selected iOS suite, or else one iPhone build for testing; the cloud tier runs the
    # iOS unit tests before every tf tag, and GitHub CI builds both.
    # A release run leaves nothing out: there the iPhone has the full plan too, and both have the unit tests (as in light).
    IPHONE_PLAN=XcodeCloud; [ "$TIER" != light ] || IPHONE_PLAN=PigTV
    if [ "$TIER" = release ]; then IPHONE_PLAN=PigTV; ALL="$ALL $UNIT"; fi
    changed_ui iphone "$(IPHONE_DEST)" "$IPHONE_PLAN" "${PIGTV_SEL_IPHONE-*}" "$ALL" "${PIGTV_SKIPOK_IPHONE-}" || FAILED=1
    changed_ui ipad "$(IPAD_DEST)" PigTV "${PIGTV_SEL_IPAD-*}" "$ALL" "${PIGTV_SKIPOK_IPAD-}" || FAILED=1
    if [ -z "${PIGTV_SEL_IPHONE-*}" ] && [ -z "${PIGTV_SEL_IPAD-*}" ]; then
        echo "== iOS: no UI suite touched; one iPhone build for testing"
        xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "$(IPHONE_DEST)" build-for-testing \
            || FAILED=1
    fi
    [ $FAILED = 0 ] && echo "== changed: passed"
    return $FAILED
}

record_tier() {
    # Codex fix check (high): the player suites' review movie first, so they record what they cover instead of a skip.
    review_media || { echo "record: the review movie could not be made: the player suites would record as skips" >&2; return 1; }
    COMMIT="${PIGTV_COMMIT:-$(git rev-parse HEAD 2>/dev/null || echo unknown)}"
    rm -rf build/impact; mkdir -p build/impact
    for P in ${PIGTV_RECORD_PLATFORMS:-tvos iphone ipad}; do
        case "$P" in tvos) D="$DEST" ;; iphone) D="$(IPHONE_DEST)" ;; ipad) D="$(IPAD_DEST)" ;; *) echo "record: unknown platform $P" >&2; return 2 ;; esac
        echo "== record $P on $D"
        mkdir -p "build/impact/$P"
        xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "$D" -enableCodeCoverage YES build-for-testing
        for S in $(/usr/bin/python3 Tools/test-impact.py suites --platform "$P"); do
            B="build/impact/$P/$S.xcresult"
            if xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "$D" -enableCodeCoverage YES \
                -resultBundlePath "$B" test-without-building "-only-testing:PigTVUITests/$S" >/dev/null 2>&1 \
                && xcrun xccov view --report --json "$B" > "build/impact/$P/$S.json" 2>/dev/null; then
                V="$(impact_results "$P" "$B" 0 | sed -n "s/^IMPACT-RESULT $P \([a-z]*\) $S\$/\1/p" | head -1)"
                if [ "$V" = skip ]; then
                    echo '{"skipped": true}' > "build/impact/$P/$S.json"   # every case skipped on this device
                    echo "-- $P $S skips here"
                elif [ "$V" = pass ]; then
                    echo "-- $P $S recorded"
                else
                    echo '{"failed": true}' > "build/impact/$P/$S.json"
                    echo "-- $P $S has no clear result (it will always run)"
                fi
            else
                echo '{"failed": true}' > "build/impact/$P/$S.json"
                echo "-- $P $S FAILED (it will always run until recorded again)"
            fi
            rm -rf "$B"
        done
        xcrun simctl shutdown all >/dev/null 2>&1 || true
        /usr/bin/python3 Tools/test-impact.py merge --platform "$P" --dir "build/impact/$P" --map build/impact/map.json --commit "$COMMIT"
    done
    echo "== record: done"
}

if [ "$TIER" = ios ]; then ios_unit; echo "== ios: passed"; exit 0; fi
if [ "$TIER" = cloud ]; then
    IPHONE="$(pick_sim "${PIGTV_IPHONE_SIM:-}" "iPhone 17e" iPhone)"
    [ -n "$IPHONE" ] || { echo "no iPhone simulator found (set PIGTV_IPHONE_SIM)" >&2; exit 2; }
    echo "== the Xcode Cloud plan on iOS: $IPHONE"
    rm -rf build/cloud.xcresult
    # tf/757 (run 431): Xcode Cloud builds on one machine and tests on another with no source tree, so a source scan
    # skips there; here it read the checkout and passed. As the cloud does: build a copy of the checkout, delete the
    # copy's PigTV/ and PigKit/ (where the scans look, by #filePath), then test without building. The checkout itself is never moved.
    CLOUD="$(mktemp -d "${TMPDIR:-/tmp}/pigtv-cloud.XXXXXX")" || exit 1
    trap 'xcrun simctl shutdown all >/dev/null 2>&1 || true; rm -rf "$CLOUD"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP
    # The copy is written to an archive first, so a failed read stops the tier (a pipe reports only the extractor).
    tar --exclude ./build --exclude ./.git -cf "$CLOUD/src.tar" . || { echo "cloud: archiving the checkout failed" >&2; exit 1; }
    mkdir "$CLOUD/src" && tar -xf "$CLOUD/src.tar" -C "$CLOUD/src" || { echo "cloud: unpacking the copy failed" >&2; exit 1; }
    rm -f "$CLOUD/src.tar"
    # The server's golden answers, as ci_post_clone.sh fetches them for Xcode Cloud: the copy has no ../PigTV beside it,
    # so the build is told where they are, and the tier fails without them rather than pass with GoldenChecks skipped.
    GOLDEN="${PIGTV_GOLDEN_DIR:-$(cd .. && pwd)/PigTV/test/golden}"
    [ -f "$GOLDEN/routes.json" ] || { echo "cloud: no golden answers at $GOLDEN (set PIGTV_GOLDEN_DIR)" >&2; exit 1; }
    (cd "$CLOUD/src" && PIGTV_GOLDEN_DIR="$GOLDEN" xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -testPlan XcodeCloud \
        -destination "platform=iOS Simulator,name=$IPHONE" -derivedDataPath "$CLOUD/dd" build-for-testing) || exit $?
    # Restructure (phase 2): the package's sources (PigKit/) go too, as Cloud's test machine has neither layout.
    rm -rf "$CLOUD/src/PigTV" "$CLOUD/src/PigKit" "$CLOUD/src/Shared"
    [ ! -e "$CLOUD/src/PigTV" ] || { echo "cloud: the copy's PigTV/ is still there" >&2; exit 1; }
    [ ! -e "$CLOUD/src/Shared" ] || { echo "cloud: the copy's Shared/ is still there" >&2; exit 1; }
    [ ! -e "$CLOUD/src/PigKit" ] || { echo "cloud: the copy's PigKit/ is still there" >&2; exit 1; }
    ls "$CLOUD"/dd/Build/Products/*/PigTVTests.xctest/golden/routes.json >/dev/null 2>&1 \
        || ls "$CLOUD"/dd/Build/Products/*/PigTV.app/PlugIns/PigTVTests.xctest/golden/routes.json >/dev/null 2>&1 \
        || { echo "cloud: the test bundle has no golden answers" >&2; exit 1; }
    RUNFILE="$(ls "$CLOUD"/dd/Build/Products/*XcodeCloud*.xctestrun 2>/dev/null | head -1)"
    [ -n "$RUNFILE" ] || { echo "cloud: no XcodeCloud .xctestrun was built" >&2; exit 1; }
    xcodebuild -quiet -destination "platform=iOS Simulator,name=$IPHONE" -resultBundlePath build/cloud.xcresult \
        -xctestrun "$RUNFILE" test-without-building || exit $?
    echo "== cloud: passed (without the source tree, as on Xcode Cloud)"; exit 0
fi
if [ "$TIER" = changed ]; then changed_tier; exit $?; fi
if [ "$TIER" = light ]; then
    # The selection comes from Tools/mac-gate.sh; one that says "everything" is a release run's work.
    for v in "${PIGTV_SEL_TVOS-*}" "${PIGTV_SEL_IPHONE-*}" "${PIGTV_SEL_IPAD-*}"; do
        [ "$v" != "*" ] || { echo "light: no selection for a device: run sh Tools/mac-gate.sh light, or release" >&2; exit 2; }
    done
fi
if strict; then
    [ -z "${PIGTV_TEST_DESTINATION:-}${PIGTV_IPHONE_SIM:-}${PIGTV_IPAD_SIM:-}" ] \
        || { echo "$TIER: runs on the usual three simulators: unset PIGTV_TEST_DESTINATION, PIGTV_IPHONE_SIM and PIGTV_IPAD_SIM" >&2; exit 2; }
    review_media || { echo "$TIER: the review movie could not be made, so the player checks would only skip" >&2; exit 1; }
fi
if [ "$TIER" = light ]; then changed_tier || exit 1; echo "== light: passed"; exit 0; fi
if [ "$TIER" = release ]; then
    # Nothing from outside may narrow this run: no selection, no other device.
    unset PIGTV_SEL_TVOS PIGTV_SEL_IPHONE PIGTV_SEL_IPAD PIGTV_SKIPOK_TVOS PIGTV_SKIPOK_IPHONE PIGTV_SKIPOK_IPAD
    RELEASE_RC=0
    changed_tier || RELEASE_RC=1
    visual_ui || RELEASE_RC=1
    [ $RELEASE_RC = 0 ] && echo "== release: passed"
    exit $RELEASE_RC
fi
if [ "$TIER" = record ]; then record_tier; exit $?; fi
echo "== build for testing"
xc build-for-testing
case "$TIER" in
    fast)   fast ;;
    push)   fast; regression_ui ;;
    visual) visual_ui ;;
    all)    fast; regression_ui; visual_ui ;;
    perf)   perf_ui ;;
    profile) profile_ui ;;
    *)      echo "usage: sh Tools/test.sh fast|push|changed|light|release|visual|all|perf|profile|ios|cloud|record" >&2; exit 2 ;;
esac
echo "== $TIER: passed"
