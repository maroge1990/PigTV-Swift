#!/bin/bash
# 1 a reference (two captures of the same build: how still the pictures are), 2 a planted change in sign-in, which check must
# find while it takes only what it must, 3 the same screens after the change is undone: all must match.
set -uo pipefail
export PIGTV_SNAPSHOT_DEVICES="${1:-tv iphone}" PIGTV_SNAPSHOT_STORE="$PWD/build/store"
export PIGTV_SNAPSHOT_XCARGS="CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER="
git config user.name proof; git config user.email proof@example.invalid
mkdir -p out
S=build/snapshots
xcrun simctl list devices available | grep -E "Apple TV|iPhone 17|iPad" | head -20
step() { echo "=== $1 $(date -u +%H:%M:%S)"; }
FAILED=0
save() { mkdir -p "out/$1"; cp -R "$2"/. "out/$1"/ 2>/dev/null; true; }

step "reference"
sh Tools/snapshots.sh reference 2>&1 | grep -v "^note:"; RC=${PIPESTATUS[0]}
[ -d $S/reference ] && save reference $S/reference
cat $S/reference/*.clock 2>/dev/null | head -5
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
save planted $S/check-vs-stored
[ "$RC" = 1 ] || { echo "PROOF FAILED: the planted change gave $RC"; FAILED=1; }

step "the change undone"
git revert --no-edit HEAD >/dev/null
sh Tools/snapshots.sh check HEAD~2 2>&1 | grep -v "^note:"; RC=${PIPESTATUS[0]}
echo "undone: $RC"
step "end"
exit $FAILED
