#!/bin/sh
# Tests for Tools/test-contracts.sh's own housekeeping (#466), with a stand-in compiler: sh Tools/test_contracts_test.sh.
# The changed and fast tiers run it. The checks themselves run for real in every tier.
set -eu
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/tmp" "$work/kept" "$work/golden"
echo '{}' > "$work/golden/routes.json"   # a sentinel fixture: the stand-in checks only that it is found
export PIGTV_GOLDEN_DIR="$work/golden"
# The stand-in `xcrun swiftc ... -o <out>` writes an <out> that passes only when it is told the golden answers are
# required and where they are (as GoldenChecks reads them).
cat > "$work/bin/xcrun" <<'STUB'
#!/bin/sh
out=""
while [ $# -gt 0 ]; do [ "$1" = "-o" ] && out="$2"; shift; done
cat > "$out" <<'RUN'
#!/bin/sh
[ "${PIGTV_GOLDEN_REQUIRED:-}" = 1 ] && [ -f "${PIGTV_GOLDEN_DIR:-/nonexistent}/routes.json" ]
RUN
chmod +x "$out"
STUB
chmod +x "$work/bin/xcrun"
fail=0
# 1. Run twice with no PIGTV_TEST_BUILD_DIR: nothing is left in TMPDIR.
for _ in 1 2; do
    env -u PIGTV_TEST_BUILD_DIR PATH="$work/bin:$PATH" TMPDIR="$work/tmp" sh Tools/test-contracts.sh >/dev/null
done
left="$(ls -A "$work/tmp")"
[ -z "$left" ] || { echo "FAIL: test-contracts.sh left in TMPDIR: $left" >&2; fail=1; }
# 2. A caller's PIGTV_TEST_BUILD_DIR is kept, with the build in it.
PATH="$work/bin:$PATH" TMPDIR="$work/tmp" PIGTV_TEST_BUILD_DIR="$work/kept" sh Tools/test-contracts.sh >/dev/null
[ -x "$work/kept/contracts" ] || { echo "FAIL: the caller's PIGTV_TEST_BUILD_DIR was not kept" >&2; fail=1; }
# 3. Codex R1 + fix check: without the golden answers the checks stop (no opt-out, PIGTV_GOLDEN_OPTIONAL is ignored);
# with them, the checks run told the answers are required.
if PATH="$work/bin:$PATH" TMPDIR="$work/tmp" PIGTV_GOLDEN_DIR="$work/no-golden" PIGTV_GOLDEN_OPTIONAL=1 \
    sh Tools/test-contracts.sh >/dev/null 2>&1; then
    echo "FAIL: test-contracts.sh passed without golden answers" >&2; fail=1
fi
env -u PIGTV_GOLDEN_REQUIRED PATH="$work/bin:$PATH" TMPDIR="$work/tmp" sh Tools/test-contracts.sh >/dev/null \
    || { echo "FAIL: test-contracts.sh did not run the checks with the golden answers required" >&2; fail=1; }
# 4. Codex R1: only the declared folders are source. A copy under another PigKit/Sources/<folder> is ignored; a copy in
# a second area's folder stops the checks. Run on a copy of the tree.
models="PigKit/Sources/PigBase/Models.swift"
mkdir "$work/tree"
tar --exclude ./.git --exclude ./build -cf - . | tar -xf - -C "$work/tree"
mkdir -p "$work/tree/PigKit/Sources/Scratch" && cp "$models" "$work/tree/PigKit/Sources/Scratch/"
(cd "$work/tree" && PATH="$work/bin:$PATH" TMPDIR="$work/tmp" sh Tools/test-contracts.sh >/dev/null) \
    || { echo "FAIL: a stray PigKit/Sources/Scratch copy stopped the checks" >&2; fail=1; }
cp "$models" "$work/tree/PigKit/Sources/PigState/"
if (cd "$work/tree" && PATH="$work/bin:$PATH" TMPDIR="$work/tmp" sh Tools/test-contracts.sh >/dev/null 2>&1); then
    echo "FAIL: Models.swift in both PigBase and PigState passed" >&2; fail=1
fi
rm "$work/tree/PigKit/Sources/PigState/Models.swift" && cp "$models" "$work/tree/PigTV/"
if (cd "$work/tree" && PATH="$work/bin:$PATH" TMPDIR="$work/tmp" sh Tools/test-contracts.sh >/dev/null 2>&1); then
    echo "FAIL: Models.swift in both PigBase and PigTV/ passed" >&2; fail=1
fi
[ "$fail" = 0 ] && echo "test-contracts housekeeping: passed"
exit "$fail"
