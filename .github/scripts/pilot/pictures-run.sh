#!/bin/bash
# Pilot, trial branches only, never merged, not a gate: every offline screen (Tools/snapshots.sh, the suite's fixtures) of two commits, taken on this one
# Mac with the same Xcode, simulator and fixed clock, then compared. pictures-run.sh <device> <old commit> <new commit> [dark|light]
set -uo pipefail
D="$1"; OLD="$2"; NEW="$3"; export PIGTV_SNAPSHOT_APPEARANCE="${4:-dark}"
say() { echo "PILOT $(date -u +%T) $*"; }
export PIGTV_SNAPSHOT_DEVICES="$D" PIGTV_SNAPSHOT_STORE="$RUNNER_TEMP/store" PIGTV_SNAPSHOT_ALL=1
export PIGTV_SNAPSHOT_XCARGS="CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER="
OUT="$PWD/pictures-out"; mkdir -p "$OUT"; REPO="$PWD"
git worktree add -q --detach "$RUNNER_TEMP/old" "$OLD" && git worktree add -q --detach "$RUNNER_TEMP/new" "$NEW" || exit 1
say "pictures $D $PIGTV_SNAPSHOT_APPEARANCE: old $(git rev-parse --short "$OLD^{tree}"), new $(git rev-parse --short "$NEW^{tree}")"
cd "$RUNNER_TEMP/old"; sh Tools/snapshots.sh reference; RC=$?; say "reference ended: $RC"
[ $RC = 0 ] || { sh Tools/snapshots.sh reference; RC=$?; say "reference, second go, ended: $RC"; }
[ $RC = 0 ] || exit 1
cat build/snapshots/reference/conditions.txt; rm -rf build/snapshots/derived build/snapshots/reference*/*.xcresult
cd "$RUNNER_TEMP/new"; sh Tools/snapshots.sh check "$OLD"; RC=$?
[ $RC != 2 ] || { say "check not whole: once more"; sh Tools/snapshots.sh check "$OLD"; RC=$?; }
say "check ended: $RC (0 all match, 1 some differ, 2 not compared)"
[ -f build/snapshots/verdicts.tsv ] && sort build/snapshots/verdicts.tsv | sed 's/^/VERDICT	/' && cut -f1 build/snapshots/verdicts.tsv | sort | uniq -c | sed 's/^/PILOT SUM pictures /'
cp build/snapshots/verdicts.tsv "$OUT/" 2>/dev/null
if [ $RC = 1 ]; then  # only what differed is kept: old, old again, new, and the difference
    STORED="$PIGTV_SNAPSHOT_STORE"; [ "$PIGTV_SNAPSHOT_APPEARANCE" = dark ] || STORED="$STORED/light"
    S="$STORED/$(git rev-parse "$OLD")"
    awk -F'\t' '$1 != "ok" { print $NF }' build/snapshots/verdicts.tsv | sed 's/.*\///; s/\.png$//' | while read -r N; do
        for P in "$S/shots:old" "$S/again:old-again" "build/snapshots/check:new" "build/snapshots/check-vs-shots:diff"; do
            find "${P%%:*}/$D" -maxdepth 1 -name "$N*.png" -exec sh -c 'cp "$1" "$2/$(basename "$1" .png).$3.png"' _ {} "$OUT" "${P##*:}" \; 2>/dev/null
        done
    done
fi
cd "$REPO"; say "part pictures-$D ended: $([ $RC = 0 ] && echo PASS || echo FAIL)"
exit $RC
