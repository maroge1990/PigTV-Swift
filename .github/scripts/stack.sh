#!/bin/bash
# Makes the MacBook proof's checkout on DESKTOP: 1.23.0, the one-run gate, the area guides, then the series.
#   bash stack.sh <PigTV-Swift clone> <new folder> [new|end]   new (default) = nothing removed yet; end = the slow tests gone
set -euo pipefail
HERE="$(cd "$(dirname "$0")/../stack" && pwd)"; CLONE="$1"; DEST="$2"; PART="${3:-new}"
PATCHES=("$HERE"/0[1-6]-*.patch); [ "$PART" = end ] && PATCHES=("$HERE"/*.patch)
git -C "$CLONE" fetch -q origin main
git -C "$CLONE" -c core.autocrlf=false worktree add -q --detach "$DEST" abae9e0d
git -C "$DEST" -c core.autocrlf=false am -q "${PATCHES[@]}"
git -C "$DEST" log --oneline abae9e0d..HEAD
echo "tree $(git -C "$DEST" rev-parse 'HEAD^{tree}')"
