#!/bin/sh
# Git's fingerprint (tree id) of files as they are on disk now, read afresh: nothing is taken from a repository's index, so
# a stale or doctored one cannot hide a change. Equal to `git rev-parse <commit>^{tree}` only when every byte, name and
# executable bit is that commit's.
#
#   <NUL-separated file list> | sh Tools/tree-id.sh       run in the folder the names are relative to
#
# Tools/mac-gate.sh release takes it before and after the tests, Tools/testflight.sh before an upload. Exit 1 when a named
# file is missing or cannot be read.
set -eu
STORE="$(mktemp -d "${TMPDIR:-/tmp}/pigtv-tree.XXXXXX")"
trap 'rm -rf "$STORE"' EXIT
unset GIT_INDEX_FILE GIT_WORK_TREE GIT_OBJECT_DIRECTORY GIT_PREFIX 2>/dev/null || true
git init -q --bare "$STORE/git"
g() {
    GIT_LITERAL_PATHSPECS=1 git --git-dir="$STORE/git" --work-tree=. -c core.bare=false -c core.fileMode=true \
        -c core.autocrlf=false -c core.safecrlf=false -c core.attributesFile=/dev/null "$@"
}
g add -f --pathspec-from-file=- --pathspec-file-nul
g write-tree
