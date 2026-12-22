#!/bin/bash
# Every commit of the series compiles where it stands.
RC=0; cp "$0" /tmp/each.sh
for c in $(git rev-list --reverse "$BASE"..HEAD~1); do
  git checkout -q "$c"; T=$(date +%s)
  if xcodebuild build-for-testing -project PigTV.xcodeproj -scheme PigTV -testPlan PigTV -destination "generic/platform=$1 Simulator" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > build.log 2>&1; then
    echo "RESULT ok $(( $(date +%s) - T ))s $(git log -1 --format='%h %s')"
  else
    RC=1; echo "RESULT FAILS $(( $(date +%s) - T ))s $(git log -1 --format='%h %s')"
    grep -E "error:" build.log | sort -u | cut -c1-300 | head -40
  fi
done
exit $RC
