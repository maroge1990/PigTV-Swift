#!/bin/sh
# Push a release tag so Xcode Cloud's "TestFlight release" workflow really runs (AGENTS.md › Pushing the tag).
# Tags pushed seconds after main started nothing, so this pushes the tag on its own a minute after main is on
# origin, watches App Store Connect for the tag's run, and when none appears within 5 minutes starts one
# through the API (POST /v1/ciBuildRuns). It never pushes main, never uploads, never moves a tag.
#
#   sh Tools/tf-release.sh 412     # tag tf/412 must exist locally (annotated, on a commit already in origin/main)
#
# The tag push goes through the normal pre-push gate hook. The API calls run Tools/asc-ci.py here when
# ~/.pigtv-testflight.env exists (or TF_ASC_LOCAL=1), otherwise on the Mac over `ssh mac` (the key stays there).
# A run is started only after a clean "none found"; any error stops the script. TF_TAG_DELAY (60),
# TF_WAIT (300) and TF_POLL (30) are whole seconds; TF_POLL must be at least 1. Tools/test-tf-release.sh tests it.

set -eu
cd "$(dirname "$0")/.."
usage() { echo "usage: sh Tools/tf-release.sh <build number>" >&2; exit 2; }

[ $# -eq 1 ] || usage
build=$1
case "$build" in ''|*[!0-9]*) usage ;; esac
delay=${TF_TAG_DELAY:-60} wait=${TF_WAIT:-300} poll=${TF_POLL:-30}
for v in "$delay" "$wait" "$poll"; do
    case "$v" in ''|*[!0-9]*|0?*) echo "tf-release: TF_TAG_DELAY, TF_WAIT and TF_POLL are whole seconds" >&2; exit 2 ;; esac
done
[ "$poll" -ge 1 ] || { echo "tf-release: TF_POLL must be at least 1" >&2; exit 2; }
tag="tf/$build"

[ "$(git cat-file -t "refs/tags/$tag" 2>/dev/null)" = tag ] || { echo "tf-release: $tag is not an annotated local tag" >&2; exit 1; }
obj=$(git rev-parse "refs/tags/$tag")
sha=$(git rev-parse "$tag^{commit}")
git fetch -q origin main
git merge-base --is-ancestor "$sha" origin/main || { echo "tf-release: $sha is not in origin/main yet: push main first" >&2; exit 1; }

asc() {
    if [ "${TF_ASC_LOCAL:-}" = 1 ] || [ -f "$HOME/.pigtv-testflight.env" ]; then python3 Tools/asc-ci.py "$@"
    else ssh mac python3 - "$@" < Tools/asc-ci.py; fi
}

remote=$(git ls-remote --tags origin "refs/tags/$tag") || { echo "tf-release: cannot read origin's tags" >&2; exit 1; }
if [ -n "$remote" ]; then
    [ "${remote%%[[:space:]]*}" = "$obj" ] || { echo "tf-release: origin's $tag is a different tag object than the local one: stopping" >&2; exit 1; }
    echo "tf-release: $tag is already on origin (same tag object); checking its run"
else
    echo "tf-release: waiting ${delay}s after main before pushing $tag alone"
    sleep "$delay"
    git push --no-follow-tags origin "$obj:refs/tags/$tag"
fi

waited=0
while [ "$waited" -lt "$wait" ]; do
    sleep "$poll"; waited=$((waited + poll))
    rc=0; out=$(asc find "$tag") || rc=$?
    case "$rc" in
        0) echo "tf-release: Xcode Cloud started $tag: $out"; exit 0 ;;
        3) echo "tf-release: no run for $tag after ${waited}s" ;;
        *) echo "tf-release: could not check App Store Connect (exit $rc): stopping, nothing started" >&2; exit 1 ;;
    esac
done

echo "tf-release: none in ${wait}s; starting one through the API"
rc=0; out=$(asc start "$tag") || rc=$?
case "$rc" in
    0) echo "tf-release: $tag: $out" ;;
    4) echo "tf-release: the start answer was unclear: check App Store Connect before running this again" >&2; exit 1 ;;
    *) echo "tf-release: could not start a run (exit $rc): check App Store Connect" >&2; exit 1 ;;
esac
