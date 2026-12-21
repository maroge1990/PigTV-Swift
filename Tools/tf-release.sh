#!/bin/sh
# Push a release tag so Xcode Cloud's "TestFlight release" workflow really runs (AGENTS.md › Pushing the tag).
# Tags pushed seconds after main started nothing, so this pushes the tag on its own a minute after main is on
# origin, watches App Store Connect for the tag's run, and when none appears within 5 minutes starts one
# through the API (POST /v1/ciBuildRuns). It never pushes main, never uploads, never moves a tag.
#
#   sh Tools/tf-release.sh 412     # tag tf/412 must exist locally (annotated, on a commit already in origin/main)
#
# The tag push goes through the normal pre-push gate hook. The API calls run Tools/asc-ci.py here when
# ~/.pigtv-testflight.env exists, otherwise on the Mac over `ssh mac` (the key stays there, never printed).
# TF_TAG_DELAY (60), TF_WAIT (300) and TF_POLL (30) are seconds.

set -eu
cd "$(dirname "$0")/.."

build=${1:-}
case "$build" in ''|*[!0-9]*) echo "usage: sh Tools/tf-release.sh <build number>" >&2; exit 2 ;; esac
tag="tf/$build"
delay=${TF_TAG_DELAY:-60} wait=${TF_WAIT:-300} poll=${TF_POLL:-30}

[ "$(git cat-file -t "refs/tags/$tag" 2>/dev/null)" = tag ] || { echo "tf-release: $tag is not an annotated local tag" >&2; exit 1; }
sha=$(git rev-parse "$tag^{commit}")
git fetch -q origin main
git merge-base --is-ancestor "$sha" origin/main || { echo "tf-release: $sha is not in origin/main yet: push main first" >&2; exit 1; }

asc() {
    if [ -f "$HOME/.pigtv-testflight.env" ]; then python3 Tools/asc-ci.py "$@"
    else ssh mac python3 - "$@" < Tools/asc-ci.py; fi
}

if git ls-remote --exit-code --tags origin "refs/tags/$tag" >/dev/null 2>&1; then
    echo "tf-release: $tag is already on origin; checking its run"
else
    echo "tf-release: waiting ${delay}s after main before pushing $tag alone"
    sleep "$delay"
    git push origin "refs/tags/$tag"
fi

waited=0
while [ "$waited" -lt "$wait" ]; do
    sleep "$poll"; waited=$((waited + poll))
    set +e; out=$(asc find "$tag" "$sha"); rc=$?; set -e
    [ "$rc" -eq 0 ] && { echo "tf-release: Xcode Cloud started $tag: $out"; exit 0; }
    [ "$rc" -eq 1 ] || exit "$rc"
    echo "tf-release: no run for $tag after ${waited}s"
done

echo "tf-release: none in ${wait}s; starting one through the API"
out=$(asc start "$tag")
echo "tf-release: started $tag: $out"
