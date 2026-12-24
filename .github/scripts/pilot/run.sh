#!/bin/bash
# Pilot (25 Dec 2026), trial branches only, never merged, not a gate, uploads nothing: one device's part of `Tools/test.sh release` on a GitHub Mac.
# run.sh tv|iphone|ipad. The functions, filters and proof are test.sh's own, taken from the commit under test; only the last lines, which
# choose the parts, are written here. Unlike the gate it goes on after a failure, and runs what failed once more to tell slow from broken.
set -uo pipefail
PART="$1"; HERE="$PWD/.github/scripts/pilot"
say() { echo "PILOT $(date -u +%T) $*"; }
say "part $PART: $(sysctl -n machdep.cpu.brand_string), $(sysctl -n hw.ncpu) cores, $(( $(sysctl -n hw.memsize) / 1073741824 )) GB, macOS $(sw_vers -productVersion), $(xcodebuild -version | tr '\n' ' ')"
export PIGTV_GOLDEN_DIR="$PWD/server-golden/test/golden" SIMULATOR_PIGTV_GOLDEN_DIR="$PWD/server-golden/test/golden"
[ -f "$PIGTV_GOLDEN_DIR/routes.json" ] || { say "no golden answers"; exit 1; }
if ! command -v ffmpeg >/dev/null; then say "installing ffmpeg"; HOMEBREW_NO_AUTO_UPDATE=1 brew install -q ffmpeg >brew.log 2>&1 || { tail -20 brew.log; exit 1; }; rm -f brew.log; fi

# A runner has no signing identity: every build is signed to run locally, as in the unit test trials.
mkdir -p "$RUNNER_TEMP/bin"
cat > "$RUNNER_TEMP/bin/xcodebuild" <<'SHIM'
#!/bin/bash
case " $* " in *" -project "*) set -- "$@" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= ;; esac
exec /usr/bin/xcodebuild "$@"
SHIM
chmod +x "$RUNNER_TEMP/bin/xcodebuild"; export PATH="$RUNNER_TEMP/bin:$PATH"

# The MacBook's simulators: Apple TV 4K (3rd generation) on tvOS 27.0, iPhone 17e and iPad Pro 13-inch (M5) on iOS 27.3.
case "$PART" in
  tv) OS=tvOS; NAME="Apple TV 4K (3rd generation)" ;;
  iphone) OS=iOS; NAME="iPhone 17e" ;;
  ipad) OS=iOS; NAME="iPad Pro 13-inch (M5)" ;;
esac
xcrun simctl list runtimes available | grep "$OS"
read -r VERSION ID < <(xcrun simctl list devices available --json | python3 -c '
import json, re, sys
os_, name, first = sys.argv[1:4]
found = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    m = re.search(r"SimRuntime\.%s-([0-9-]+)$" % os_, runtime)
    if m:
        v = m.group(1).replace("-", ".")
        found += [(v == first, [int(x) for x in v.split(".")], v, d["udid"]) for d in devices if d["name"] == name]
if found: print(*max(found)[2:])
' "$OS" "$NAME" "$([ "$PART" = tv ] && echo 27.0 || echo 27.3)")
[ -n "${ID:-}" ] || { say "no $NAME simulator here"; xcrun simctl list devices available; exit 1; }
say "simulator: $NAME, $OS $VERSION"
xcrun simctl boot "$ID"; xcrun simctl bootstatus "$ID" -b >/dev/null; say "simulator started"

mkdir -p build
grep -q '^if \[ "\$TIER" = ios \]; then ios_unit' Tools/test.sh || { say "test.sh has another shape than this script knows"; exit 1; }
sed '/^if \[ "\$TIER" = ios \]; then ios_unit/,$d' Tools/test.sh > build/pilot-test.sh
cat "$HERE/parts.sh" >> build/pilot-test.sh
export PILOT_PART="$PART" PILOT_DEST="platform=$OS Simulator,id=$ID" PILOT_HERE="$HERE"
[ "$PART" = tv ] && export PIGTV_TEST_DESTINATION="$PILOT_DEST"
sh build/pilot-test.sh release; RC=$?
say "part $PART ended: $([ $RC = 0 ] && echo PASS || echo FAIL)"
exit $RC
