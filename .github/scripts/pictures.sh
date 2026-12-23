#!/bin/bash
# 1 a reference (two captures of the same build: how still the pictures are), 2 a planted change in sign-in, which check must
# find while it takes only what it must, 3 the same screens after the change is undone: all must match.
set -uo pipefail
if [ $# != 1 ]; then # one device at a time, so that one that fails does not hide the other
  START=$(git rev-parse HEAD); BAD=0
  for d in tv iphone; do git reset -q --hard "$START"; bash .github/scripts/pictures.sh "$d" || BAD=1; done
  exit $BAD
fi
echo "=================== $1"
[ "$1" != tv ] || python3 Tools/snapshot_diff_test.py || { echo "PROOF FAILED: the comparison's own test"; exit 1; }
export PIGTV_SNAPSHOT_DEVICES="$1" PIGTV_SNAPSHOT_STORE="$PWD/build/store-$1"
export PIGTV_SNAPSHOT_XCARGS="CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER="
git config user.name proof; git config user.email proof@example.invalid
mkdir -p build/out
S=build/snapshots
xcrun simctl list devices available | grep -E "Apple TV|iPhone 17|iPad" | head -20
step() { echo "=== $1 $(date -u +%H:%M:%S)"; }
FAILED=0
save() { mkdir -p "build/out/$1"; cp -R "$2"/. "build/out/$1"/ 2>/dev/null; true; }

only_sign_in() { # the planted change is on these screens and no other
  local got; got=$(grep -v "^ok" $S/verdicts.tsv | cut -f2 | sort | tr '\n' ' ')
  [ "$got" = "$1-onboarding-dark $1-pairing-dark " ] || { echo "PROOF FAILED: differing: $got"; FAILED=1; }
}
step "reference"
sh Tools/snapshots.sh reference 2>&1 | grep -v "^note:"; RC=${PIPESTATUS[0]}
[ -d $S/reference ] && save reference $S/reference
cat $S/reference/*.clock 2>/dev/null | head -5
thumbs() { # small copies of $1's pictures through the log, to look at them
  local d; d=$(mktemp -d); find "$1" -name '*.png' | while read -r f; do sips -Z 420 -s format jpeg -s formatOptions 45 "$f" --out "$d/$(basename "${f%.png}").jpg" >/dev/null 2>&1; done
  echo "THUMBS-$2-BEGIN"; tar cf - -C "$d" . | base64 -b 4000; echo; echo "THUMBS-$2-END"
}
thumbs $S/reference "$1"
du -sh $S/* "$PIGTV_SNAPSHOT_STORE"
[ "$RC" = 0 ] || { echo "PROOF FAILED: reference $RC"; exit 1; }
step "the two captures against each other, no mask"
sh Tools/snapshots.sh compare reference reference-again | grep -v "^ok"
save still $S/reference-again-vs-reference

step "a planted change in sign-in"
python3 - <<'P'
p = "PigKit/Sources/SettingsUI/SignInView.swift"
t = open(p).read()
a = 'Text("SERVER").font(SignInType.eyebrow).tracking(1)'
assert t.count(a) == 1
open(p, "w").write(t.replace(a, 'Text("SERVER").font(SignInType.eyebrow).tracking(6)'))
P
git commit -qam planted
sh Tools/snapshots.sh check 2>&1 | grep -v "^note:"; RC=${PIPESTATUS[0]}
only_sign_in "$1"
save planted $S/check-vs-shots
thumbs $S/check-vs-shots "$1-planted"
[ "$RC" = 1 ] || { echo "PROOF FAILED: the planted change gave $RC"; FAILED=1; }

step "accepted as intended"
sh Tools/snapshots.sh accept 2>&1 | grep -v "^note:"; RC=${PIPESTATUS[0]}
[ "$RC" = 0 ] || { echo "PROOF FAILED: accept gave $RC"; FAILED=1; }

step "the change undone: it must be found again, the rest must match"
git revert --no-edit HEAD >/dev/null
sh Tools/snapshots.sh check 2>&1 | grep -v "^note:"; RC=${PIPESTATUS[0]}
only_sign_in "$1"
[ "$RC" = 1 ] || { echo "PROOF FAILED: the undone change gave $RC"; FAILED=1; }
du -sh $S/derived $S/reference $S/reference-again "$PIGTV_SNAPSHOT_STORE" 2>/dev/null
step "end"
exit $FAILED
# trial 3, after Codex's last findings
