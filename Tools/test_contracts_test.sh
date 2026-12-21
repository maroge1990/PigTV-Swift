#!/bin/sh
# Tests for Tools/test-contracts.sh's own housekeeping (#466), with a stand-in compiler: sh Tools/test_contracts_test.sh.
# The changed and fast tiers run it. The checks themselves run for real in every tier.
set -eu
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/tmp" "$work/kept"
# The stand-in `xcrun swiftc ... -o <out>` writes an <out> that exits 0.
cat > "$work/bin/xcrun" <<'STUB'
#!/bin/sh
out=""
while [ $# -gt 0 ]; do [ "$1" = "-o" ] && out="$2"; shift; done
printf '#!/bin/sh\nexit 0\n' > "$out" && chmod +x "$out"
STUB
chmod +x "$work/bin/xcrun"
fail=0
# 1. Run twice with no PIGTV_TEST_BUILD_DIR: nothing is left in TMPDIR.
for _ in 1 2; do
    env -u PIGTV_TEST_BUILD_DIR PIGTV_GOLDEN_OPTIONAL=1 PATH="$work/bin:$PATH" TMPDIR="$work/tmp" sh Tools/test-contracts.sh >/dev/null
done
left="$(ls -A "$work/tmp")"
[ -z "$left" ] || { echo "FAIL: test-contracts.sh left in TMPDIR: $left" >&2; fail=1; }
# 2. A caller's PIGTV_TEST_BUILD_DIR is kept, with the build in it.
PIGTV_GOLDEN_OPTIONAL=1 PATH="$work/bin:$PATH" TMPDIR="$work/tmp" PIGTV_TEST_BUILD_DIR="$work/kept" sh Tools/test-contracts.sh >/dev/null
[ -x "$work/kept/contracts" ] || { echo "FAIL: the caller's PIGTV_TEST_BUILD_DIR was not kept" >&2; fail=1; }
# 3. Codex R1: without the golden answers the checks stop, unless PIGTV_GOLDEN_OPTIONAL=1; with them, they run.
if env -u PIGTV_GOLDEN_OPTIONAL PATH="$work/bin:$PATH" TMPDIR="$work/tmp" PIGTV_GOLDEN_DIR="$work/no-golden" \
    sh Tools/test-contracts.sh >/dev/null 2>&1; then
    echo "FAIL: test-contracts.sh passed without golden answers" >&2; fail=1
fi
mkdir -p "$work/golden" && echo '{}' > "$work/golden/routes.json"
env -u PIGTV_GOLDEN_OPTIONAL PATH="$work/bin:$PATH" TMPDIR="$work/tmp" PIGTV_GOLDEN_DIR="$work/golden" \
    sh Tools/test-contracts.sh >/dev/null || { echo "FAIL: test-contracts.sh stopped with golden answers" >&2; fail=1; }
# 4. Codex R1: only the declared roots are source. A copy under another PigKit/Sources/<folder> is ignored; a copy in
# Shared/ (a declared root) beside PigTV/'s stops the checks. Run on a copy of the tree.
models="$(ls PigTV/Models.swift PigKit/Sources/PigKit/Models.swift 2>/dev/null | head -1)"
mkdir "$work/tree"
tar --exclude ./.git --exclude ./build -cf - . | tar -xf - -C "$work/tree"
mkdir -p "$work/tree/PigKit/Sources/Scratch" && cp "$models" "$work/tree/PigKit/Sources/Scratch/"
(cd "$work/tree" && PIGTV_GOLDEN_OPTIONAL=1 PATH="$work/bin:$PATH" TMPDIR="$work/tmp" sh Tools/test-contracts.sh >/dev/null) \
    || { echo "FAIL: a stray PigKit/Sources/Scratch copy stopped the checks" >&2; fail=1; }
mkdir -p "$work/tree/Shared" && cp "$models" "$work/tree/Shared/"
if (cd "$work/tree" && PIGTV_GOLDEN_OPTIONAL=1 PATH="$work/bin:$PATH" TMPDIR="$work/tmp" sh Tools/test-contracts.sh >/dev/null 2>&1); then
    echo "FAIL: Models.swift in both $models and Shared/ passed" >&2; fail=1
fi
[ "$fail" = 0 ] && echo "test-contracts housekeeping: passed"
exit "$fail"
