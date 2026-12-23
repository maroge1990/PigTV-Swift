#!/bin/sh
# Push gate for the Apple client (D-77), run on the MacBook from here: Tools/test.sh <tier> there, then clean up.
#
#   sh Tools/mac-gate.sh [tier]              tier = fast | push (default) | changed | light | release | visual | all | perf | profile | ios | cloud | record;
#                                            tests the commit (HEAD, via git archive)
#   sh Tools/mac-gate.sh changed [--worktree]  the changed-area gate before every push (Mark, 19 Dec 2026): the selection
#                                    comes from Tools/test-impact.py here (printed into the log), the Mac runs Tools/test.sh
#                                    changed. A commit run leaves build/impact-state.json; the next changed run on a
#                                    descendant reruns its failures and what changed since, and reuses what passed.
#   sh Tools/mac-gate.sh release      the one full run before a TestFlight (Mark, 23 Dec 2026): Tools/test.sh release on the
#                                    commit. The Mac first checks that the files it received are the commit's (git's
#                                    fingerprint, Tools/tree-id.sh), checks again after the tests, and only then writes
#                                    ~/pigtv-build/release-passed (commit, fingerprint, Xcode, time), which Tools/testflight.sh needs.
#   sh Tools/mac-gate.sh light        before a 0.0.1 TestFlight (Mark, 23 Dec 2026): Tools/test.sh light on the commit, with the UI
#                                    suites of every area changed since the last full run that passed (test-impact.py select
#                                    --areas --light). It refuses a change that needs everything, a version that is not a
#                                    fix on top of that run's (x.y.z, z above 0, the same x.y), and a last full run that did
#                                    not pass. It leaves ~/pigtv-build/light-passed, made and withdrawn as release-passed is.
#   sh Tools/mac-gate.sh record       record the test impact map at HEAD (hours; every UI suite alone with coverage on the
#                                    Apple TV, the iPhone and the iPad) into Tools/test-impact-map.json, to commit.
#   sh Tools/mac-gate.sh [tier] --worktree   test the working tree (tracked + untracked) for a pre-commit run
#   sh Tools/mac-gate.sh push --only "PigTVTests/CacheTests"   rerun just those tests (xcodebuild -only-testing ids)
#   sh Tools/mac-gate.sh visual --shots <dir>   and copy the screenshots back: the UI tests save to PIGTV_SCREENSHOT_DIR
#                                    (TEST_RUNNER_PIGTV_SCREENSHOT_DIR, a folder on the Mac), which comes back into <dir>
#   --dest "<xcodebuild destination>"  with --only: another simulator (an iPad for the touch screenshots)
#
# PIGTV_MAC_HOST (default mac) and PIGTV_MAC_SSH_OPTS (e.g. "-o HostName=<ip>") say how to reach the Mac.
# PIGTV_GUIDEPERF_* (numeric Guide speed budgets, #362) are passed on to the tests there (unset: record only).
# Output goes to .gate-logs/; one record line per run is appended to .gate-log. Exit 0 only on PASS, 3 if the Mac is unreachable.
# The build folders and DerivedData the run created are deleted at the end, and the simulators are shut down.
set -u
cd "$(dirname "$0")/.."
REPO=apple; MODE=commit; ONLY=""; TIER=push; SHOTS=""; DEST=""
while [ $# -gt 0 ]; do
    case "$1" in
        --worktree) MODE=worktree ;;
        --only) ONLY="${2:-}"; shift ;;
        --shots) SHOTS="${2:-}"; shift; [ -n "$SHOTS" ] || { echo "mac-gate: --shots needs a folder" >&2; exit 2; } ;;
        --dest) DEST="${2:-}"; shift ;;
        fast|push|changed|light|release|visual|all|perf|profile|ios|cloud|record) TIER="$1" ;;
        *) echo "usage: sh Tools/mac-gate.sh [fast|push|changed|light|release|visual|all|perf|profile|ios|cloud|record] [--worktree] [--only \"Target/Suite ...\"] [--shots <dir>] [--dest \"<destination>\"]" >&2; exit 2 ;;
    esac
    shift
done
STRICT=0; case "$TIER" in release|light) STRICT=1 ;; esac
if [ $STRICT = 1 ] && [ "$MODE$ONLY$DEST" != commit ]; then
    echo "mac-gate: $TIER tests a whole commit on its three devices: no --worktree, --only or --dest" >&2; exit 2
fi
HOST="${PIGTV_MAC_HOST:-mac}"
SSH_OPTS="-o BatchMode=yes -o ConnectTimeout=10 ${PIGTV_MAC_SSH_OPTS:-}"
# shellcheck disable=SC2086
mac() { ssh $SSH_OPTS "$HOST" "$@"; }

if ! mac true 2>/dev/null; then echo "mac-gate: cannot reach the Mac (host '$HOST'; set PIGTV_MAC_HOST / PIGTV_MAC_SSH_OPTS)" >&2; exit 3; fi

# Codex round 1 (high): one commit for the whole run. The selection, the export, the recorded map and the resume state all
# name SHA, read once here, so a commit made while the Mac tests cannot take this run's results.
SHA="$(git rev-parse HEAD)"
TREE=""; [ $STRICT = 1 ] && TREE="$(git rev-parse "$SHA^{tree}")"
if [ "$MODE" = worktree ]; then WHAT="worktree (dirty)"; else WHAT="$(git rev-parse --short "$SHA")"; fi
[ "$TIER" = record ] && [ "$MODE" = worktree ] && { echo "mac-gate: record maps a commit: commit first (no --worktree)" >&2; exit 2; }
# changed: the selection, made here where the git history is; the state of the last commit run lets this one resume.
SEL_ENV=""; SEL_TEXT=""
if [ "$TIER" = changed ] && [ -z "$ONLY" ]; then
    STATE_ARG=""; [ -f build/impact-state.json ] && STATE_ARG="--state build/impact-state.json"
    # Codex fix check (high): this run's own folder for the selector and its selection, so another gate started from
    # this checkout cannot swap them.
    SELDIR="$(mktemp -d "${TMPDIR:-/tmp}/pigtv-select.XXXXXX")" || { echo "mac-gate: no temporary folder" >&2; exit 1; }
    trap 'rm -rf "$SELDIR"' EXIT
    # Codex round 2 (high): a commit run selects with the commit's own selector, map and UI tests (not the working tree),
    # and the log and the Mac get the same one selection (--env-out).
    if [ "$MODE" = worktree ]; then
        SELECTOR=Tools/test-impact.py; WT="--worktree"
    else
        SELECTOR="$SELDIR/impact-select.py"; WT="--head $SHA"
        git show "$SHA:Tools/test-impact.py" > "$SELECTOR" 2>/dev/null || SELECTOR=""
    fi
    SEL_OK=0
    if [ -n "$SELECTOR" ]; then
        # The extracted selector finds the checkout from its own folder; tell it where the checkout is.
        # shellcheck disable=SC2086
        if SEL_TEXT="$(PIGTV_REPO_ROOT="$(pwd)" python3 "$SELECTOR" select $WT $STATE_ARG --format text --env-out "$SELDIR/select.env" 2>&1)"; then
            SEL_OK=1
        else
            SEL_TEXT="selection failed: every suite runs ($SEL_TEXT)"
        fi
    else
        SEL_TEXT="no selector in $SHA: every suite runs"
    fi
    # Only a selector that finished gives a selection; else every platform's whole set (test.sh's default).
    [ $SEL_OK = 1 ] && [ -s "$SELDIR/select.env" ] && SEL_ENV="$(tr '\n' ' ' < "$SELDIR/select.env")"
    printf '%s\n' "$SEL_TEXT"
fi
if [ "$TIER" = light ]; then
    no() { echo "mac-gate: no light run: $1. Run: sh Tools/mac-gate.sh release" >&2; exit 2; }
    # Every configuration's version. Only the one way Xcode writes the line is read, so a line with the setting's name written
    # any other way (split, quoted, with a condition) is refused below.
    versions() { git show "$1:PigTV.xcodeproj/project.pbxproj" | sed -n 's/^[[:space:]]*MARKETING_VERSION = \([0-9.]*\);$/\1/p'; }
    named() { git show "$1:PigTV.xcodeproj/project.pbxproj" | grep -o MARKETING_VERSION | grep -c .; }
    version() { versions "$1" | sort -u; }
    FULLRUN="$(mac "cat ~/pigtv-build/last-full 2>/dev/null")"; BASE="${FULLRUN%% *}"
    [ -n "$BASE" ] || no "the last full run did not pass, or there was none"
    git merge-base --is-ancestor "$BASE" "$SHA" 2>/dev/null || no "the last full run's commit ($BASE) is not before this one"
    NOW="$(version "$SHA")"; WAS="$(version "$BASE")"
    printf '%s\n' "$NOW" | grep -Eqx '(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.[1-9][0-9]*' && [ "$(printf '%s\n' "$NOW" | grep -c .)" = 1 ] \
        || no "version $(echo $NOW) is not a fix-only version"
    [ "$(versions "$SHA" | grep -c .)" = "$(named "$SHA")" ] || no "a configuration's version is written in a way it cannot read"
    [ "$(versions "$SHA" | grep -c .)" = "$(versions "$BASE" | grep -c .)" ] || no "a configuration has lost or gained its version"
    [ "${NOW%.*}" = "${WAS%.*}" ] || no "version $NOW is not a fix on top of $WAS, the last fully tested one"
    SELDIR="$(mktemp -d "${TMPDIR:-/tmp}/pigtv-select.XXXXXX")" || { echo "mac-gate: no temporary folder" >&2; exit 1; }
    trap 'rm -rf "$SELDIR"' EXIT
    git show "$SHA:Tools/test-impact.py" > "$SELDIR/impact-select.py" || no "the commit has no selector"
    SEL_TEXT="$(PIGTV_REPO_ROOT="$(pwd)" python3 "$SELDIR/impact-select.py" select --areas --light --base "$BASE" --head "$SHA" \
        --format text --env-out "$SELDIR/select.env" 2>&1)" || no "the selection failed ($SEL_TEXT)"
    printf 'since the last full run, %s:\n%s\n' "$BASE" "$SEL_TEXT"
    grep -q "='\*'" "$SELDIR/select.env" && no "this change needs every suite"
    [ "$(grep -c '^PIGTV_SEL_' "$SELDIR/select.env")" = 3 ] || no "the selection is not complete"
    SEL_ENV="$(tr '\n' ' ' < "$SELDIR/select.env")"
fi
[ -n "$ONLY" ] && TIER="$TIER+only"
mkdir -p .gate-logs
LOG=".gate-logs/$(date -u +%Y%m%dT%H%M%SZ)-$REPO-${TIER%%+*}.log"
B='$HOME/pigtv-build'; G="$B/gate-$REPO"

# One gate at a time on the Mac: a lock folder; a lock older than 3 h is reported, not taken over.
if ! mac "mkdir -p $B && mkdir $B/gate.lock 2>/dev/null && echo \"$REPO \$(date -u +%FT%TZ)\" > $B/gate.lock/owner"; then
    OWNER="$(mac "cat $B/gate.lock/owner 2>/dev/null")"
    if [ -n "$(mac "find $B/gate.lock -maxdepth 0 -mmin +180 2>/dev/null")" ]; then
        echo "mac-gate: STALE lock (older than 3 h, owner: $OWNER). Check the Mac, then: ssh $HOST 'rm -rf ~/pigtv-build/gate.lock'" >&2
    else
        echo "mac-gate: another gate run is in progress on the Mac (owner: $OWNER)" >&2
    fi
    exit 4
fi
# An earlier pass is withdrawn before anything else: a run that stops anywhere leaves none. A full run also takes back the
# word that the last one passed, so after one that failed there is no light run until a full one passes.
GONE="$B/release-passed $B/light-passed"; [ "$TIER" = release ] && GONE="$GONE $B/last-full"
if [ $STRICT = 1 ] && ! mac "rm -f $GONE && ! ls $GONE >/dev/null 2>&1"; then
    mac "rm -rf $B/gate.lock"; echo "mac-gate: the last release pass could not be withdrawn: nothing tested" >&2; exit 1
fi
# The selection was made before the lock was ours: a full run in between may have taken its base back.
if [ "$TIER" = light ] && [ "$(mac "cat $B/last-full 2>/dev/null")" != "$FULLRUN" ]; then
    mac "rm -rf $B/gate.lock"; echo "mac-gate: no light run: the last full run changed meanwhile: nothing tested. Try again" >&2; exit 2
fi
KEEP_BUILD=0
cleanup() {
    # the build folders and DerivedData this run made, the simulators, then the lock; build/ stays when it holds a perf
    # output that could not be copied back (KEEP_BUILD=1)
    [ -n "${SELDIR:-}" ] && rm -rf "$SELDIR"
    KEEP=""; [ "$KEEP_BUILD" = 1 ] || KEEP="$G/src/build"
    mac "export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer; xcrun simctl shutdown all >/dev/null 2>&1; rm -rf $KEEP $G/src/DerivedData $G/dd; for d in \$HOME/Library/Developer/Xcode/DerivedData/PigTV-*; do grep -q \"$G/src\" \"\$d/info.plist\" 2>/dev/null && rm -rf \"\$d\"; done; rm -rf $B/gate.lock" >/dev/null 2>&1
}
trap cleanup EXIT

START=$(date +%s)
{
    echo "== export $WHAT -> Mac"
    mac "mkdir -p $G && rm -rf $G/src && mkdir -p $G/src"
    if [ "$MODE" = worktree ]; then
        rsync -a -e "ssh $SSH_OPTS" --exclude .git --exclude build --exclude DerivedData --exclude xcuserdata --exclude .gate-log \
            --exclude .gate-logs --exclude .claude --exclude node_modules ./ "$HOST:pigtv-build/gate-apple/src/" || exit 1
    else
        git archive "$SHA" | mac "tar -x -C $G/src"
    fi
    echo "== run on the Mac: ${ONLY:+only $ONLY, else }Tools/test.sh ${TIER%%+*}"
    [ -n "$SEL_TEXT" ] && printf '== selection\n%s\n' "$SEL_TEXT"
    # Numbers only, so they need no quoting on the way.
    BUDGETS="$(env | grep -E '^PIGTV_GUIDEPERF_[A-Z_]+=[0-9.]+$' | tr '\n' ' ')"
    # The script goes over first as a file, then runs with its stdin from /dev/null: fed on ssh's stdin, anything in a tier
    # that reads stdin (ffmpeg in the visual tier did) ate the rest of the script after the tests had passed.
    mac "cat > $G/gate-run.sh" <<'REMOTE' || exit 1
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
for v in $(env | sed -n 's/^\(PIGTV_GUIDEPERF_[A-Z_]*\)=[0-9.]*$/\1/p'); do eval "export TEST_RUNNER_$v=\"\$$v\""; done
export PATH=/opt/homebrew/bin:$PATH
cd "$REPO_G/src" || exit 1
# --shots: the screenshot folder on the Mac (emptied first), passed to the UI test runner
if [ -n "$SHOTS_G" ]; then rm -rf "$SHOTS_G"; mkdir -p "$SHOTS_G"; export TEST_RUNNER_PIGTV_SCREENSHOT_DIR="$SHOTS_G"; fi
[ -n "$DEST_G" ] && export PIGTV_TEST_DESTINATION="$DEST_G"
RC=0
# release and light: the files here must be the commit's before the tests and after them, and none may have been added where Xcode
# builds what it finds (a run leaves only build output behind: checked on the Mac, 23 Dec).
RECORD="$HOME/pigtv-build/$T-passed"
STRICT=0; case "$T" in release|light) STRICT=1 ;; esac
list_files() {
    find . \( -path ./build -o -path ./DerivedData \) -prune \
        -o \( -type f -o -type l \) -print0
}
same_files() { [ "$(sh Tools/tree-id.sh < "$REPO_G/files.list")" = "$TREE" ]; }
if [ $STRICT = 1 ]; then
    # An edit put back before the end, or a file added and removed, leaves the same fingerprint; the file's or folder's change
    # time still tells. (Only the top folder itself is out: build/ is made in it.) The mark is made before the first fingerprint
    # and read after the last, so no moment lies between them.
    # Xcode makes these two empty folders in a fresh copy (seen on the Mac, 23 Dec): made first, they are no change during the run.
    mkdir -p PigKit/.swiftpm/xcode PigTV.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/configuration
    touch "$REPO_G/tests-began" && sleep 1 || TREE=""
    list_files > "$REPO_G/files.list" || TREE=""
    if [ -z "$TREE" ] || ! same_files; then
        echo "== $T: the files on the Mac are not the commit's: nothing tested"; echo "GATE-RESULT FAIL"; exit 1
    fi
    echo "== $T: the files on the Mac are the commit's ($TREE)"
    xcode() { xcodebuild -version | tr ' \n' '__'; }
    XCODE="$(xcode)"
    # What light leaves out was last tested by the full run, so that must have been with this Xcode.
    if [ "$T" = light ] && [ "$(cut -d' ' -f2 "$HOME/pigtv-build/last-full")" != "$XCODE" ]; then
        echo "== light: the last full run had another Xcode than $XCODE: nothing tested. Run: sh Tools/mac-gate.sh release"; echo "GATE-RESULT FAIL"; exit 1
    fi
    export PYTHONDONTWRITEBYTECODE=1
fi
if [ -n "$ONLY" ]; then
    # same destination and plan as Tools/test.sh, only the named tests
    ARGS=""; for t in $ONLY; do ARGS="$ARGS -only-testing:$t"; done
    rm -rf "$REPO_G/only.xcresult"
    xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -resultBundlePath "$REPO_G/only.xcresult" \
        -destination "${PIGTV_TEST_DESTINATION:-platform=tvOS Simulator,name=Apple TV 4K (3rd generation),OS=27.0}" test $ARGS || RC=1
    xcrun simctl shutdown all >/dev/null 2>&1
    # The quiet run prints no assert text: on a failure, each failing test's messages from the result bundle.
    if [ $RC != 0 ] && [ -d "$REPO_G/only.xcresult" ]; then
        echo "== failure messages"
        xcrun xcresulttool get test-results tests --path "$REPO_G/only.xcresult" 2>/dev/null | python3 -c '
import json, sys
def walk(node, test):
    kind = node.get("nodeType")
    if kind == "Test Case": test = node.get("name")
    if kind == "Failure Message": print("FAILURE", test, "::", node.get("name", "")[:600])
    for child in node.get("children", []): walk(child, test)
for node in json.load(sys.stdin).get("testNodes", []): walk(node, None)
' || echo "(no failure messages read)"
    fi
else
    sh Tools/test.sh "$T" || RC=1
fi
if [ $STRICT = 1 ] && [ $RC = 0 ]; then
    # The second list is made afresh, so an added file changes the fingerprint as an edited one does.
    SAME=0; list_files > "$REPO_G/files.list" && same_files && SAME=1
    TOUCHED="$(find . \( -path ./build -o -path ./DerivedData \) -prune \
        -o -newercm "$REPO_G/tests-began" ! -path . -print)" || TOUCHED="(the files could not be read)"
    if [ -z "$XCODE" ] || [ "$(xcode)" != "$XCODE" ]; then
        echo "== $T: Xcode changed during the run ($XCODE, now $(xcode)): no pass"; RC=1
    elif [ -n "$TOUCHED" ]; then
        echo "== $T: files were changed during the run: no pass"; echo "$TOUCHED" | head -20; RC=1
    elif [ $SAME = 1 ]; then
        echo "$PIGTV_COMMIT $TREE $XCODE $(date -u +%FT%TZ)" > "$RECORD.new" && mv "$RECORD.new" "$RECORD" || RC=1
        if [ "$T" = release ] && [ $RC = 0 ]; then echo "$PIGTV_COMMIT $XCODE" > "$HOME/pigtv-build/last-full"; fi
    else
        echo "== $T: a file changed during the run: no pass"; RC=1
    fi
fi
[ $RC = 0 ] && echo "GATE-RESULT PASS" || echo "GATE-RESULT FAIL"
exit $RC
REMOTE
    SHOTS_G=""; [ -n "$SHOTS" ] && SHOTS_G="$G/shots"
    mac "$BUDGETS $SEL_ENV PIGTV_COMMIT=$SHA TREE=$TREE REPO_G=$G ONLY='$ONLY' T='${TIER%%+*}' SHOTS_G=$SHOTS_G DEST_G='$DEST' sh $G/gate-run.sh </dev/null" </dev/null
} >"$LOG" 2>&1
RC=$?
SECS=$(( $(date +%s) - START ))
# perf: the run's full output comes back next to the log, before the cleanup deletes build/; the GUIDE-SCROLL lines are in
# the log already. Copied from the exact folder Tools/test.sh printed ("-- perf run folder: build/perf-<UTC time>"), and
# checked: a copy that fails or comes back empty is said loudly, and the Mac's copy (and build/) is left in place.
PERF_NOTE=""
if [ "${TIER%%+*}" = perf ] && [ -z "$ONLY" ]; then
    RUN_DIR="$(sed -n 's/^-- perf run folder: //p' "$LOG" | tail -1)"
    PERF_LOCAL="${LOG%.log}-perf-output.log"
    REMOTE_PERF="$G/src/$RUN_DIR/perf-output.log"
    if [ -z "$RUN_DIR" ]; then
        PERF_NOTE="mac-gate: NO PERF OUTPUT: Tools/test.sh printed no run folder (the run stopped before the perf tests)"
    elif mac "cat \"$REMOTE_PERF\"" > "$PERF_LOCAL" 2>/dev/null && [ -s "$PERF_LOCAL" ]; then
        echo "perf output: $PERF_LOCAL" >> "$LOG"
    else
        rm -f "$PERF_LOCAL"
        KEEP_BUILD=1
        # Out of the export folder too, which the next gate run replaces (if the Mac answers; else build/ is all there is).
        KEPT="$B/perf-kept/$(basename "${LOG%.log}")-perf-output.log"
        if mac "mkdir -p $B/perf-kept && cp \"$REMOTE_PERF\" \"$KEPT\"" 2>/dev/null; then WHERE="$KEPT"; else WHERE="$REMOTE_PERF (until the next gate run)"; fi
        PERF_NOTE="mac-gate: PERF OUTPUT NOT COPIED BACK. It is still on the Mac: $HOST:$(echo "$WHERE" | sed 's|^\$HOME|~|')"
    fi
    [ -n "$PERF_NOTE" ] && echo "$PERF_NOTE" >> "$LOG"
fi

# record: the map comes back before the cleanup deletes build/.
MAP_NOTE=""
if [ "${TIER%%+*}" = record ]; then
    if mac "cat $G/src/build/impact/map.json" > Tools/test-impact-map.json.new 2>/dev/null && [ -s Tools/test-impact-map.json.new ]; then
        mv Tools/test-impact-map.json.new Tools/test-impact-map.json
        MAP_NOTE="map: Tools/test-impact-map.json (commit it: test-only, no build number)"
    else
        rm -f Tools/test-impact-map.json.new
        MAP_NOTE="mac-gate: NO MAP came back (the record run stopped early?)"
    fi
    echo "$MAP_NOTE" >> "$LOG"
fi

# changed: each suite's result, for the next run to resume from (a commit run only: a dirty tree is no commit).
if [ "${TIER%%+*}" = changed ] && [ -z "$ONLY" ] && [ "$MODE" = commit ]; then
    mkdir -p build
    python3 - "$LOG" "$SHA" build/impact-state.json "$SEL_ENV" <<'PY' || true
import json, os, re, sys
log, commit, out, sel = sys.argv[1:5]
text = open(log, encoding="utf-8", errors="replace").read()
state = {"commit": commit}
for p in ("tvos", "iphone", "ipad"):
    rows = re.findall(r"^IMPACT-RESULT %s (pass|fail|skip|unverified) (\S+)$" % p, text, re.M)
    unknown = re.search(r"^IMPACT-RESULT %s unknown$" % p, text, re.M)
    m = re.search(r"PIGTV_SEL_%s='([^']*)'" % p.upper(), sel)
    selected = (m.group(1).split() if m and m.group(1) != "*" else None)
    passed = {s for r, s in rows if r == "pass"}
    # unverified (skipped only, or the run stopped early): neither passed nor reusable, so it runs again next time
    failed = {s for r, s in rows if r in ("fail", "skip", "unverified")}
    if unknown or (selected is not None and set(selected) - passed - failed):
        failed |= set(selected or []) - passed  # selected but no result: not known good
    # what this run reused from the last one (unchanged since it passed there) stays known good
    m = re.search(r"PIGTV_REUSED_%s='([^']*)'" % p.upper(), sel)
    reused = set(m.group(1).split()) if m and selected is not None else set()
    state[p] = {"passed": sorted((passed | reused) - failed), "failed": sorted(failed)}
json.dump(state, open(out, "w"), indent=1)
PY
fi

# #444: a failed changed run's result bundles (the timed steps, the screenshots at the failure) outlive the cleanup, on the
# Mac: ~/pigtv-build/failed-results/<log's name>/. The two newest runs are kept. Before, a random failure left no evidence.
FAILED_NOTE=""
if { [ "${TIER%%+*}" = changed ] || [ $STRICT = 1 ]; } && [ -z "$ONLY" ] && [ "$RC" != 0 ]; then
    PARTS="tvos iphone ipad"
    if [ $STRICT = 1 ]; then  # any part may be the one that is not proven, so all five are kept
        PARTS="$PARTS unit visual"
        mac "cd $G/src/build && for R in unit visual; do test -d \$R.xcresult && mv \$R.xcresult changed-\$R.xcresult; done" 2>/dev/null
    fi
    for P in $PARTS; do
        [ $STRICT = 1 ] || grep -Eq "^IMPACT-RESULT $P (fail|unverified|unknown)" "$LOG" || continue
        KEPT="$B/failed-results/$(basename "${LOG%.log}")"
        mac "test -d $G/src/build/changed-$P.xcresult && mkdir -p $KEPT && mv $G/src/build/changed-$P.xcresult $KEPT/" 2>/dev/null \
            && FAILED_NOTE="result bundles: $HOST:$(echo "$KEPT" | sed 's|^\$HOME|~|')"
    done
    mac "ls -dt $B/failed-results/*/ 2>/dev/null | tail -n +3 | while read -r D; do rm -rf \"\$D\"; done" >/dev/null 2>&1
    [ -n "$FAILED_NOTE" ] && echo "$FAILED_NOTE" >> "$LOG"
fi

# --shots: the screenshots come back (also after a failed run: they show what failed), before the cleanup.
SHOTS_NOTE=""
if [ -n "$SHOTS" ]; then
    mkdir -p "$SHOTS"
    # shellcheck disable=SC2086
    if mac "test -d $G/shots" && scp -q $SSH_OPTS "$HOST:pigtv-build/gate-$REPO/shots/*.png" "$SHOTS/" 2>/dev/null; then
        SHOTS_NOTE="screenshots: $(ls "$SHOTS"/*.png 2>/dev/null | wc -l | tr -d ' ') in $SHOTS"
    else
        SHOTS_NOTE="mac-gate: NO SCREENSHOTS came back (none saved, or the copy failed)"
    fi
    echo "$SHOTS_NOTE" >> "$LOG"
    mac "rm -rf $G/shots" >/dev/null 2>&1
fi

if [ $RC = 0 ] && grep -q "^GATE-RESULT PASS" "$LOG"; then RES=PASS; else RES=FAIL; RC=1; fi
# failed tests: the "Failing tests:" block xcodebuild ends with (tab-indented names), else per-test failure lines
FAILED="$(awk '/^Failing tests:/{f=1;next} f&&/^\t/{sub(/^\t+/,"");print;next} f{f=0}' "$LOG" | awk '!s[$0]++' | head -10 | paste -sd'|' -)"
if [ -z "$FAILED" ]; then
    FAILED="$(grep -E "(Test [Cc]ase .* failed|^[[:space:]]*✘ Test)" "$LOG" | sed -E "s/^.*Test [Cc]ase '?//; s/^[[:space:]]*✘ Test //; s/'? failed.*$//" \
        | awk '!s[$0]++' | head -10 | paste -sd'|' -)"
fi
echo "$(date -u +%FT%TZ) $REPO $WHAT $TIER $RES ${SECS}s ${FAILED:--}" >> .gate-log
# -quiet output carries no counts; show which steps ran instead
COUNTS="$(grep -E '^== ' "$LOG" | sed 's/^== //' | paste -sd',' -)"
echo "mac-gate $REPO $WHAT $TIER: $RES in ${SECS}s ${COUNTS:+($COUNTS)}"
[ -n "$FAILED" ] && echo "failed: $FAILED"
echo "log: $LOG"
[ -n "$PERF_NOTE" ] && echo "$PERF_NOTE" >&2
[ -n "$SHOTS_NOTE" ] && echo "$SHOTS_NOTE"
[ -n "$MAP_NOTE" ] && echo "$MAP_NOTE"
[ -n "$FAILED_NOTE" ] && echo "$FAILED_NOTE"
exit $RC
