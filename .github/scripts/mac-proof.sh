#!/bin/bash
# The quicker tests' proof on the MacBook: every new test as the app is, then with its rule broken. Never merged.
# From WSL, in a PigTV-Swift checkout at the commit with the new tests (series-new), with the coordinator's go:
#   bash mac-proof.sh start            copies the commit over and starts it there, detached (it holds gate.lock)
#   bash mac-proof.sh start <Suite/test>   one Apple TV journey only: three times as the app is, then with its rule broken
#   bash mac-proof.sh status           the summary so far; its last line is DONE PASS or DONE FAIL when it has ended
# On the Mac (called by start):  mac-proof.sh run <folder>
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
HOST="${PIGTV_MAC_HOST:-mac}"
WORK=pigtv-build/quicktests

case "${1:-}" in
start)
  SHA="$(git rev-parse --short HEAD)"
  git ls-tree --name-only HEAD PigTVUITests/ | grep -q SportJourneysUITests || { echo "HEAD $SHA has no new tests"; exit 2; }
  ssh -o BatchMode=yes "$HOST" "mkdir -p pigtv-build && mkdir pigtv-build/gate.lock && echo \"quicktests $SHA \$(date -u +%FT%TZ)\" > pigtv-build/gate.lock/owner" ||
    { echo "the Mac is busy or unreachable:"; ssh "$HOST" "cat pigtv-build/gate.lock/owner"; exit 4; }
  # From here the lock is ours: let it go if the run never starts.
  if ssh "$HOST" "rm -rf $WORK && mkdir -p $WORK/src" &&
     git -c core.autocrlf=false archive HEAD | ssh "$HOST" "tar -x -C $WORK/src" &&
     tar -C "$HERE" -c faults.py journey-faults.py test-times.py mac-proof.sh | ssh "$HOST" "mkdir -p $WORK/src/.github/scripts && tar -x -C $WORK/src/.github/scripts" &&
     ssh "$HOST" "cd $WORK && { nohup caffeinate -i bash src/.github/scripts/mac-proof.sh run \"\$PWD\" ${2:-} > run.log 2>&1 < /dev/null & } && sleep 5 && test -s summary.txt"
  then echo "started for $SHA"; else ssh "$HOST" "rm -rf pigtv-build/gate.lock"; echo "NOT started"; exit 1; fi
  exit ;;
status) ssh -o BatchMode=yes "$HOST" "cat $WORK/summary.txt; tail -3 $WORK/run.log"; exit ;;
run) ;;
*) sed -n 2,8p "$0"; exit 2 ;;
esac

export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer PATH="/opt/homebrew/bin:$PATH"
G="$2"; ONE="${3:-}"; cd "$G/src" || exit 1
SUM="$G/summary.txt"; FAILED=0
TV='platform=tvOS Simulator,name=Apple TV 4K (3rd generation),OS=27.0'
PAD='platform=iOS Simulator,name=iPad Pro 13-inch (M5)'
PHONE='platform=iOS Simulator,name=iPhone 17e'
UNITS=(); for c in $(sed -nE 's/^(@MainActor )?final class ([A-Za-z0-9]+): XCTestCase.*/\2/p' PigTVTests/*JourneyRulesTests.swift); do UNITS+=("-only-testing:PigTVTests/$c"); done
JOURNEYS=(-only-testing:PigTVUITests/GuideJourneysUITests -only-testing:PigTVUITests/RecordingsJourneysUITests -only-testing:PigTVUITests/SportJourneysUITests)

say() { echo "$(date +%H:%M:%S) $*" | tee -a "$SUM"; }
finish() {
  xcrun simctl shutdown all > /dev/null 2>&1   # ours: we hold the lock
  [ -d "$G/PigKit.asis" ] && rm -rf "$G/PigKit.asis"
  rm -rf "$G/dd" "$HOME/pigtv-build/gate.lock"
  [ $FAILED = 0 ] && say "DONE PASS" || say "DONE FAIL"
}
trap finish EXIT
trap 'FAILED=1; exit 1' INT TERM HUP

build() { # build <name> <destination>
  say "build $1"
  xcodebuild build-for-testing -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "$2" -derivedDataPath "$G/dd" > "$G/build-$1.log" 2>&1 && return
  grep -E "error:" "$G/build-$1.log" | sort -u | head -40
  say "BUILD FAILED $1"; FAILED=1; exit 1
}
tests() { # tests <name> <destination> <expected to pass: yes|no> <tests>
  local name="$1" dest="$2" pass="$3" rc=0 t0; shift 3; t0=$(date +%s)
  xcodebuild test-without-building -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "$dest" -derivedDataPath "$G/dd" \
    "$@" -resultBundlePath "$G/$name.xcresult" > "$G/$name.log" 2>&1 || rc=1
  python3 .github/scripts/test-times.py "$name" "$G/$name.xcresult" > "$G/$name.tsv" || rc=1
  local ran; ran=$(grep -c "^TIME" "$G/$name.tsv")
  [ "$ran" -gt 0 ] || { say "NOTHING RAN $name"; FAILED=1; }
  if [ "$pass" = yes ]; then
    [ $rc = 0 ] && say "pass $name: $ran tests, $(( $(date +%s) - t0 )) s" || { say "FAIL $name"; grep "^FAILURE" "$G/$name.tsv" | tee -a "$SUM"; FAILED=1; }
  else # a test the fault stops halfway leaves its setting saved (the Guide speed readout, 23 Dec): drop the broken build and its data
    xcrun simctl uninstall booted au.markrogers.PigTV || say "NOT CLEANED $name: remove PigTV from its simulator before the next run"
  fi
}
# Copies back only what the faults changed, with a new time, so the next build sees it.
restore() { (cd "$G/PigKit.asis" && find . -type f) | while IFS= read -r f; do cmp -s "$G/PigKit.asis/$f" "PigKit/$f" || cp "$G/PigKit.asis/$f" "PigKit/$f"; done; }
caught() { # caught <name> <script> <arguments>
  local name="$1"; shift
  python3 "$@" > "$G/$name.txt" 2>&1 || FAILED=1
  say "$name: $(grep -c '^CAUGHT' "$G/$name.txt") caught, $(grep -c '^MISSED' "$G/$name.txt") missed"
  grep -E "^MISSED|^ALSO FAILED|Error" "$G/$name.txt" | tee -a "$SUM"
}

say "start, ${#UNITS[@]} unit test classes"
cp -Rp PigKit "$G/PigKit.asis"
python3 .github/scripts/faults.py plant > "$G/plant.txt" && restore && python3 .github/scripts/journey-faults.py plant >> "$G/plant.txt" && restore ||
  { say "the planted faults no longer fit this code"; cat "$G/plant.txt" | tail -3; FAILED=1; exit 1; }

if [ -n "$ONE" ]; then
  build tv "$TV"
  for n in 1 2 3; do tests "one-$n" "$TV" yes "-only-testing:PigTVUITests/$ONE"; done
  python3 .github/scripts/journey-faults.py plant > /dev/null
  build tv-broken "$TV"
  tests one-broken "$TV" no "-only-testing:PigTVUITests/$ONE"
  python3 .github/scripts/journey-faults.py check "$G/one-broken.xcresult" ${ONE#*/} > "$G/faults-one.txt" 2>&1 || FAILED=1
  tee -a "$SUM" < "$G/faults-one.txt"
  exit $FAILED
fi

# 0. The shortest step first: the three simulators are there, the Apple TV build works and its unit tests pass once.
SIMS="$(xcrun simctl list devices available)"
for d in "$TV" "$PAD" "$PHONE"; do
  name="${d#*name=}"; name="${name%%,*}"
  case "$SIMS" in *"    $name ("*) true ;; *) false ;; esac || { say "NO SIMULATOR: $name"; echo "$SIMS"; FAILED=1; exit 1; }
done
build tv "$TV"
tests tv-units-1 "$TV" yes "${UNITS[@]}"
[ $FAILED = 0 ] || { say "the trial was not clean: stopped"; exit 1; }
say "trial clean: going on"

# 1. As the app is: the unit tests three times on each device, the journeys twice (the gate that adds them is the third).
for n in 2 3; do tests "tv-units-$n" "$TV" yes "${UNITS[@]}"; done
for n in 1 2; do tests "tv-journeys-$n" "$TV" yes "${JOURNEYS[@]}"; done
xcrun simctl shutdown all
build ios "$PAD"
for n in 1 2 3; do tests "ipad-units-$n" "$PAD" yes "${UNITS[@]}"; done
xcrun simctl shutdown all
for n in 1 2 3; do tests "iphone-units-$n" "$PHONE" yes "${UNITS[@]}"; done
xcrun simctl shutdown all

# 2. With the rules broken: every fault must make its own test fail.
python3 .github/scripts/faults.py plant > /dev/null
build ios-broken "$PAD"
tests ipad-broken "$PAD" no "${UNITS[@]}"; xcrun simctl shutdown all
tests iphone-broken "$PHONE" no "${UNITS[@]}"; xcrun simctl shutdown all
caught faults-ios .github/scripts/faults.py check ios "$G/ipad-broken.xcresult" "$G/iphone-broken.xcresult"
build tv-broken "$TV"
tests tv-broken "$TV" no "${UNITS[@]}"
caught faults-tv .github/scripts/faults.py check tvos "$G/tv-broken.xcresult"
restore
python3 .github/scripts/journey-faults.py plant > /dev/null
build tv-journeys-broken "$TV"
tests tv-journeys-broken "$TV" no "${JOURNEYS[@]}"
caught faults-journeys .github/scripts/journey-faults.py check "$G/tv-journeys-broken.xcresult"
restore
exit $FAILED
