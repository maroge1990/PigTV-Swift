
# ---- from here: the pilot's choice of parts (.github/scripts/pilot/parts.sh)
say() { echo "PILOT $(date -u +%T) $*"; }
# $1 bundle name under build/, $2 destination: every test's result, then what failed once more, alone.
report() {
    [ -d "build/$1.xcresult" ] || { say "$1: no result bundle"; return 0; }
    xcrun xcresulttool get test-results tests --path "build/$1.xcresult" > "build/results-$1.json" || return 0
    /usr/bin/python3 "$PILOT_HERE/report.py" "$1" "build/results-$1.json" "build/failed-$1.txt"
    N="$(grep -c . "build/failed-$1.txt" || true)"
    case "$1" in again-*) return 0 ;; esac
    [ "$N" -gt 0 ] || return 0
    [ "$N" -le 60 ] || { say "$1: $N failed, too many to run again"; return 0; }
    say "$1: running the $N that failed once more"
    set -- "$1" "$2" -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "$2" -resultBundlePath "build/again-$1.xcresult"
    B="$1"; D="$2"; shift 2
    while read -r T; do set -- "$@" "-only-testing:$T"; done < "build/failed-$B.txt"
    xcodebuild -quiet "$@" test-without-building > "build/again-$B.log" 2>&1 || true
    report "again-$B" "$D"
}
step() { S="$1"; shift; say "begin $S"; if "$@"; then say "ok $S"; else say "FAILED $S"; FAILED=1; fi; }
unit_part() {
    # shellcheck disable=SC2086
    listed unit "Apple TV" "" PigTVTests -testPlan PigTV -destination "$DEST" $UNIT || return 1
    U=0
    # shellcheck disable=SC2086
    xc test-without-building $UNIT -resultBundlePath build/unit.xcresult || U=1
    proven unit "Apple TV" "" PigTVTests || U=1
    return $U
}
TIER=release; FAILED=0
ALL="-only-testing:PigTVUITests"; for s in $PERF $VISUAL; do ALL="$ALL -skip-testing:PigTVUITests/$s"; done
step "review movie" review_media
if [ -s "$PILOT_HERE/only.txt" ]; then  # just these tests (one xcodebuild id a line), on this device
    only_part() {
        [ "$PILOT_PART" = tv ] || DEST="$PILOT_DEST"
        xc build-for-testing || return 1
        rm -rf build/only.xcresult; set --
        while read -r T; do set -- "$@" "-only-testing:$T"; done < "$PILOT_HERE/only.txt"
        xc test-without-building -test-iterations 100 -resultBundlePath build/only.xcresult "$@"
    }
    step "only the named tests" only_part
    report only "$DEST"
    [ -s build/results-only.json ] || FAILED=1
    exit $FAILED
fi
case "$PILOT_PART" in
tv)
    step "build for testing" xc build-for-testing
    [ $FAILED = 0 ] || exit 1
    step "contract checks" sh Tools/test-contracts.sh
    step "contract check tests" sh Tools/test_contracts_test.sh
    step "release gate tests" sh Tools/test_release_gate_test.sh
    step "selector tests" /usr/bin/python3 Tools/test_impact_test.py
    step "unit tests" unit_part
    report unit "$DEST"
    step "screen tests" changed_ui tvos "$DEST" PigTV "*" "$ALL" ""
    report changed-tvos "$DEST"
    step "screenshot suites" visual_ui
    report visual "$DEST" ;;
iphone|ipad)
    step "unit and screen tests" changed_ui "$PILOT_PART" "$PILOT_DEST" PigTV "*" "$ALL $UNIT" ""
    report "changed-$PILOT_PART" "$PILOT_DEST" ;;
esac
exit $FAILED
