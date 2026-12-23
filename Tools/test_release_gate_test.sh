#!/bin/sh
# What must unlock a TestFlight upload, and what must not: the real Tools/mac-gate.sh, test.sh, testflight.sh, tree-id.sh,
# test-impact.py and release-evidence.py, with stand-ins for the Mac, Xcode and App Store Connect: sh Tools/test_release_gate_test.sh.
# Nothing is built, booted or sent.
set -u
cd "$(dirname "$0")/.."
SRC="$(pwd)"
S="$(mktemp -d "${TMPDIR:-/tmp}/pigtv-release-test.XXXXXX")" || exit 1
trap 'rm -rf "$S"' EXIT
FAILS=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; FAILS=$((FAILS + 1)); }

mkdir -p "$S/repo/PigKit/Sources/PigBase" "$S/repo/PigKit/Sources/SportUI" "$S/repo/PigKit/Sources/GuideUI" "$S/bin" "$S/home" "$S/tmp" "$S/repo/Tools" "$S/repo/PigTV" "$S/repo/PigTV.xcodeproj" "$S/repo/PigTVUITests" "$S/repo/PigTVTests"
export HOME="$S/home" PATH="$S/bin:$PATH" TMPDIR="$S/tmp" UPLOADS="$S/uploads" HOOK="$S/hook" CALLS="$S/calls" CLONE_DIR="$S/repo"
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset PIGTV_MAC_HOST PIGTV_MAC_SSH_OPTS PIGTV_TEST_DESTINATION PIGTV_IPHONE_SIM PIGTV_IPAD_SIM PIGTV_REPO_ROOT TREE ONLY T REPO_G PIGTV_COMMIT
RECORD="$HOME/pigtv-build/release-passed"; LIGHT="$HOME/pigtv-build/light-passed"; FULL="$HOME/pigtv-build/last-full"; GSRC="$HOME/pigtv-build/gate-apple/src"
: > "$UPLOADS"
# $HOOK.<name> files tell the stand-ins what goes wrong; hook clears them all, then sets the ones named.
hook() { rm -f "$HOOK".*; for h in "$@"; do touch "$HOOK.$h"; done; }

# ssh runs the command here. send: the files arrive changed. nostage: the script to run cannot be written.
cat > "$S/bin/ssh" <<'X'
#!/bin/sh
while [ "$1" = -o ]; do shift 2; done
shift
unset DEVELOPER_DIR
case "$*" in *"mkdir "*"gate.lock"*) [ -f "$HOOK.baseline" ] && rm -f "$HOME/pigtv-build/last-full" ;; esac
case "$*" in *"/gate-run.sh"*) [ -f "$HOOK.nostage" ] && exit 1 ;; esac
sh -c "$*"; RC=$?
case "$*" in *"tar -x"*) [ -f "$HOOK.send" ] && echo changed >> "$HOME/pigtv-build/gate-apple/src/PigTV/App.swift" ;; esac
exit $RC
X
# xcodebuild: writes down each call; a test run leaves a result bundle (one JSON file) with the suites its filters ask for.
cat > "$S/bin/xcodebuild" <<'X'
#!/usr/bin/env python3
import glob, json, os, re, sys
a = sys.argv[1:]
if a == ["-version"]: print("Xcode 28.0" if os.path.exists(os.environ["HOOK"] + ".xcode") else "Xcode 27.3\nBuild version 27D1"); sys.exit(0)
hook = lambda n: os.path.exists(os.environ["HOOK"] + "." + n)
value = lambda n: a[a.index(n) + 1] if n in a else ""
if "-exportArchive" in a:
    out = json.load(open(value("-archivePath") + "/built.json"))
    open(os.environ["UPLOADS"], "a").write("upload %s\n" % out["app"].strip())
    if hook("rerun"):                                                  # a release run starts while this is being sent
        rc = os.system("cd '%s' && sh Tools/mac-gate.sh release >/dev/null 2>&1" % os.environ["CLONE_DIR"]) >> 8
        open(os.environ["HOOK"] + ".rerun", "w").write(str(rc))
    sys.exit(0)
if "archive" in a:
    clone = os.environ["CLONE_DIR"] + "/PigTV/App.swift"
    before = open(clone).read()
    if hook("undone"): open(clone, "w").write("let a = 666\n")        # an edit in the clone, taken back afterwards
    os.makedirs(value("-archivePath"))
    json.dump({"app": open("PigTV/App.swift").read()}, open(value("-archivePath") + "/built.json", "w"))
    if hook("undone"): open(clone, "w").write(before)
    if hook("withdrawn"): os.remove(os.environ["HOME"] + "/pigtv-build/release-passed")
    if hook("overlap"):                                                # another run archives meanwhile
        os.remove(os.environ["HOOK"] + ".overlap")
        os.system("cd '%s' && sh Tools/testflight.sh tvos --archive >/dev/null 2>&1" % os.environ["CLONE_DIR"])
    sys.exit(0)
if "build-for-testing" in a:                                           # as Xcode does in a fresh copy
    for d in ("PigKit/.swiftpm/xcode", "PigTV.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/configuration"): os.makedirs(d, exist_ok=True)
    sys.exit(1 if hook("nobuild") else 0)
if hook("manifest"): open("PigKit/Package@swift-6.swift", "w").close(); os.remove("PigKit/Package@swift-6.swift")
if hook("xcodefile"): os.makedirs("PigKit/.swiftpm/xcode", exist_ok=True); open("PigKit/.swiftpm/xcode/Added.swift", "w").close()
if hook("edit"): open("PigTV/App.swift", "a").write("changed\n")
if hook("newxcode"): open(os.environ["HOOK"] + ".xcode", "w").close()
if hook("back"):                                                   # an edit during the run, taken back
    was = open("PigTV/App.swift").read(); open("PigTV/App.swift", "w").write("let a = 666\n"); open("PigTV/App.swift", "w").write(was)
if hook("project"): was = open("PigTV.xcodeproj/project.pbxproj").read(); open("PigTV.xcodeproj/project.pbxproj", "a").write("x"); open("PigTV.xcodeproj/project.pbxproj", "w").write(was)
if hook("addback"): open("PigTV/Added.swift", "w").close(); os.remove("PigTV/Added.swift")
if hook("add"): open("PigTV/Added.swift", "w").write("let z = 1\n")
if hook("hidden"):
    os.makedirs("PigTV/xcuserdata", exist_ok=True); open("PigTV/xcuserdata/Added.swift", "w").write("let z = 1\n")
if hook("nomedia"):
    if os.path.exists(os.environ["HOOK"] + "-media/review.mp4"): os.remove(os.environ["HOOK"] + "-media/review.mp4")
dest = value("-destination")
device = "Apple TV" if "tvOS" in dest else re.search(r"name=(iP\w+)", dest).group(1)
only = [x.split(":", 1)[1] for x in a if x.startswith("-only-testing:")]
skip = {x.split(":", 1)[1].split("/")[-1] for x in a if x.startswith("-skip-testing:")}
unit = only == ["PigTVTests"]
ios = "PigTVTests" in only and not unit
if ios: only.remove("PigTVTests"); skip.discard("testServerContracts")
listing = "-enumerate-tests" in a
if not listing:
    with open(os.environ["CALLS"], "a") as f:
        f.write("%s|%s|%s\n" % (device, value("-testPlan"), "unit" if unit else ("unit and " if ios else "") + "all but " + " ".join(sorted(skip)) if only == ["PigTVUITests"] else ("unit and " if ios else "") + " ".join(o.split("/")[-1] for o in only)))
suites = ["RulesTests"] if unit else list(dict.fromkeys(o.split("/")[1] for o in only if "/" in o))
if only == ["PigTVUITests"]:
    suites = [s for s in re.findall(r"class (\w+): XCTestCase", "".join(open(p).read() for p in glob.glob("PigTVUITests/**/*.swift", recursive=True))) if s not in skip]
if ios: suites.append("RulesTests")
single = {o.split("/")[1]: o.split("/")[2] for o in only if o.count("/") == 2 and o.rsplit("/", 1)[0] not in only}
part = "unit" if unit else "visual" if "BrandDepthUITests" in suites else device.replace(" ", "")
case = lambda s, result, why="": {"nodeType": "Test Suite", "name": s, "children": [
    {"nodeType": "Test Case", "name": "testA()", "result": result, "children": [{"nodeType": "Skip Message", "name": why}] if why else []},
    {"nodeType": "Test Case", "name": "testB()", "result": "Skipped", "children": [{"nodeType": "Skip Message", "name": "Test skipped - %s layout only" % ("iPhone" if device == "iPad" else "iPad")}]}]}
if listing:
    if hook("nolist-" + part): sys.exit(1)
    if hook("nounits-" + part): suites.remove("RulesTests")
    json.dump({"errors": [], "values": [{"testPlan": "PigTV", "disabledTests": [], "enabledTests":
        [{"identifier": "%s/%s/%s" % ("PigTVTests" if s == "RulesTests" else "PigTVUITests", s, t)} for s in suites for t in ([single[s]] if s in single else ["testA", "testB()"])]}]}, open(value("-test-enumeration-output-path"), "w"))
    sys.exit(0)
nodes = []
for s in [x for x in suites if x in single]:
    why = "Test skipped - Apple TV and iPad only" if hook("smokeskip-" + part) and s == sorted(single)[0] else ""
    if hook("smokelost-" + part) and s == sorted(single)[0]: continue
    nodes.append({"nodeType": "Test Suite", "name": s, "children": [{"nodeType": "Test Case", "name": single[s] + "()", "result": "Skipped" if why else "Passed",
        "children": [{"nodeType": "Skip Message", "name": why}] if why else []}]})
suites = [x for x in suites if x not in single]
for s in suites:
    if hook("lost-" + part) and s == suites[0]: continue
    if hook("needs-" + part) and s == suites[0]: nodes.append(case(s, "Skipped", "Test skipped - Generate local review media first."))
    elif hook("own-" + part) and s == suites[0]: nodes.append(case(s, "Skipped", "Test skipped - %s only" % device if device != "Apple TV" else "the step-down is the Apple TV's"))
    else: nodes.append(case(s, "Failed" if hook("fail-" + part) else "Passed"))
    if hook("short-" + part) and s == suites[0]: nodes[-1]["children"].pop()
if hook("none-" + part): nodes = []
if value("-resultBundlePath") and not hook("nobundle-" + part):
    if os.path.exists(value("-resultBundlePath")): sys.exit("the bundle's path is taken")
    os.makedirs(value("-resultBundlePath"))
    if hook("wide-" + part): nodes[0]["children"][1]["children"][0]["name"] = "Test skipped - stacked below 1100 pt (1024.0)"
    if hook("fixture-" + part): nodes[0]["children"][1]["children"][0]["name"] = "Test skipped - no session card in the fixture"
    if hook("stage-" + part): nodes[0]["children"][1]["children"][0]["name"] = "Test skipped - no staging server given"
    rules = [n for n in nodes if n["name"] == "RulesTests"]             # the unit tests; a UI suite has the same name
    if hook("twin-" + part): rules = rules[1:]
    ui = [n for n in nodes if n["name"] != "RulesTests"] + ([case("RulesTests", "Passed")] if ios else [])
    json.dump({"devices": [{"deviceName": device}], "testNodes": [{"nodeType": "UI test bundle", "name": "PigTVUITests", "children": ui},
                                                                  {"nodeType": "Unit test bundle", "name": "PigTVTests", "children": rules}]},
              open(value("-resultBundlePath") + "/r.json", "w"))
sys.exit(1 if hook("fail-" + part) else 0)
X
cat > "$S/bin/xcrun" <<'X'
#!/bin/sh
case "$*" in
    "simctl list devices available") printf '    iPad Pro 13-inch (11111111-1111-1111-1111-111111111111) (Shutdown)\n    iPhone 17e (22222222-2222-2222-2222-222222222222) (Shutdown)\n' ;;
    "xcresulttool get test-results tests --path "*) cat "$6/r.json" ;;
esac
exit 0
X
for t in codesign plistbuddy zsh; do printf '#!/bin/sh\nexit 0\n' > "$S/bin/$t"; done
chmod +x "$S/bin"/*

cd "$S/repo" || exit 1
for f in mac-gate.sh tree-id.sh test-impact.py release-evidence.py; do cp "$SRC/Tools/$f" Tools/; done
sed 's|/usr/libexec/PlistBuddy|plistbuddy|' "$SRC/Tools/testflight.sh" > Tools/testflight.sh
sed "s|/private/tmp/pig-deep-media|$HOOK-media|g" "$SRC/Tools/test.sh" > Tools/test.sh
for f in test-contracts.sh test_contracts_test.sh test_release_gate_test.sh; do echo 'exit 0' > "Tools/$f"; done
echo 'pass' > Tools/test_impact_test.py
cp "$SRC/.gitignore" "$SRC/PigTV.xctestplan" "$SRC/XcodeCloud.xctestplan" .
echo '<plist/>' > Tools/ExportOptions-AppStore.plist
project() { printf 'CURRENT_PROJECT_VERSION = 789;\n\t\t\t\tMARKETING_VERSION = %s;\n\t\t\t\t%s\n' "$1" "${2-MARKETING_VERSION = $1;}" > PigTV.xcodeproj/project.pbxproj; } # $2 = the second configuration's line
project 1.24.0
# a package of three areas, one of them shared: SportUI names what PigBase/Look declares, nothing names PigBase/Quiet
printf 'let areas: [(String, [String])] = [\n    ("PigBase", []),\n    ("SportUI", ["PigBase"]),\n    ("GuideUI", ["PigBase"])\n]\n' > PigKit/Package.swift
printf 'package struct Look {\n}\n' > PigKit/Sources/PigBase/Look.swift
printf 'package struct Quiet {\n}\n' > PigKit/Sources/PigBase/Quiet.swift
printf 'struct Card { let look = Look() }\n' > PigKit/Sources/SportUI/Card.swift
printf 'struct Row {}\n' > PigKit/Sources/GuideUI/Row.swift
echo 'let a = 1' > PigTV/App.swift
echo 'let b = 1' > 'PigTV/Name with space.swift'
VISUAL="$(sed -n 's/^VISUAL="\(.*\)"$/\1/p' Tools/test.sh)"
SMOKE="$(sed -n 's/^SMOKE_[A-Z]*="\(.*\)"$/\1/p' Tools/test.sh)"
SMOKED="$(for t in $SMOKE; do echo "${t%/*}"; done | sort -u)"
/usr/bin/python3 - $SMOKED > Tools/test-areas.json <<'X'
import json, sys
suites = {"HomeUITests": ["SportUI"], "SearchUITests": ["GuideUI"], "RemoteUITests": ["GuideUI"], **{s: [] for s in sys.argv[1:]}}
print(json.dumps({"version": 1, "areas": ["GuideUI", "SportUI"], "shared": {"PigBase": "x"}, "skips": {},
                  "suites": {s: {"areas": a, "asserts": "x"} for s, a in suites.items()}}))
X
{ for c in $VISUAL GuidePerfUITests HomeUITests SearchUITests $SMOKED; do printf 'class %s: XCTestCase {\nfunc testA() {}\n}\n' "$c"; done
  printf '#if os(tvOS)\nclass RemoteUITests: XCTestCase {\nfunc testA() {}\n}\n#endif\n'; } > PigTVUITests/All.swift
git init -q . && git add -A && git commit -qm one
touch "$S/key.p8"; mkdir "$HOOK-media"
export PIGTV_TEAM_ID=T PIGTV_ASC_KEY_ID=K PIGTV_ASC_ISSUER_ID=I PIGTV_ASC_KEY_PATH="$S/key.p8"

gate() { touch "$HOOK-media/review.mp4"; : > "$CALLS"; sh Tools/mac-gate.sh "$@" >"$S/gate.out" 2>&1; }
refused() { # $1 = what; the upload must fail, for the reason $2, and send nothing
    : > "$UPLOADS"
    if sh Tools/testflight.sh tvos >"$S/up.out" 2>&1; then bad "$1: uploaded"
    elif [ -s "$UPLOADS" ]; then bad "$1: failed, but only after sending"
    elif grep -Eq "$2" "$S/up.out"; then ok "$1: refused"
    else bad "$1: failed for another reason"; tail -3 "$S/up.out"; fi
}
accepted() { # both apps are sent, built from the tested files
    : > "$UPLOADS"
    if sh Tools/testflight.sh both >"$S/up.out" 2>&1 && [ "$(grep -cx 'upload let a = 1' "$UPLOADS")" = 2 ]; then ok "$1: uploaded"
    else bad "$1: not uploaded as tested"; tail -3 "$S/up.out"; cat "$UPLOADS"; fi
}
NOPASS="has not passed"
not_a_pass() { # $1 = what, $2 = hooks: a release run that must not pass, after one that did (its pass must go too)
    echo "$(git rev-parse HEAD) $(git rev-parse 'HEAD^{tree}') Xcode_27.3_Build_version_27D1_ earlier" > "$RECORD"
    # shellcheck disable=SC2086
    hook $2
    if gate release; then bad "$1: the run passed"; else refused "$1" "$NOPASS"; fi
    hook
}

[ "$(git ls-files -z | sh Tools/tree-id.sh)" = "$(git rev-parse 'HEAD^{tree}')" ] && ok "the fingerprint is git's" || bad "the fingerprint is not git's"
(cd "$SRC" && /usr/bin/python3 Tools/release-evidence.py skips) && ok "every skip reason in the tests is known" || bad "unknown skip reasons"

refused "no run at all" "$NOPASS"
for tier in fast push changed visual all; do
    gate "$tier" || { bad "the stand-in $tier run"; tail -5 "$S/gate.out"; }
    [ -f "$RECORD" ] && bad "$tier left a record" || refused "only a $tier run" "$NOPASS"
done
grep -q '^iPhone|XcodeCloud|' "$CALLS" && bad "calls are not reset"
git rev-parse HEAD > .ui-full-passed; refused "the old marker" "$NOPASS"; rm -f .ui-full-passed

for args in "release --worktree" "release --only PigTVTests/A" "release --dest x"; do
    # shellcheck disable=SC2086
    gate $args; [ $? = 2 ] && [ ! -f "$RECORD" ] && ok "mac-gate $args: refused" || bad "mac-gate $args was taken"
done

gate release || { bad "a clean release run"; cat .gate-logs/*release.log | tail -40; }
grep -q " release PASS " .gate-log && ok "a clean release run is logged" || bad "no release PASS in .gate-log"
OUT="$(echo $VISUAL GuidePerfUITests | tr ' ' '\n' | sort | tr '\n' ' ' | sed 's/ $//')"
printf 'Apple TV|PigTV|unit\nApple TV|PigTV|all but %s\niPhone|PigTV|unit and all but %s\niPad|PigTV|unit and all but %s\nApple TV|PigTV|%s\n' "$OUT" "$OUT" "$OUT" "$VISUAL" > "$S/want"
# (the unit tests' own filter also names the contract check it leaves out; the stand-in prints "unit" for it)
cmp -s "$S/want" "$CALLS" && ok "release runs every part on its device, under the full plan" || { bad "release ran something else"; diff "$S/want" "$CALLS"; }
accepted "a clean release run"
[ -d build/testflight/PigTV-tvOS.xcarchive ] && [ -d build/testflight/PigTV-iOS.xcarchive ] && ok "the archives are kept" || bad "the archives are gone"
[ -z "$(ls "$S/tmp" | grep -v "^xcrun_db")" ] && ok "nothing left in the temporary folder" || { bad "left behind:"; ls "$S/tmp"; }

hook undone; accepted "an edit in the clone taken back while archiving"
hook overlap; echo 'let a = 1' > PigTV/App.swift; accepted "another archive run meanwhile"
hook xcode; refused "another Xcode than the tests had" "another Xcode"; hook
hook withdrawn; refused "the pass withdrawn while archiving" "$NOPASS"; hook
gate release
echo 'let c = 1' > PigTV/New.swift; accepted "a stray file in the clone (left out)"; rm PigTV/New.swift
echo 'let a = 2' > PigTV/App.swift; refused "an uncommitted edit" "uncommitted changes"
git update-index --assume-unchanged PigTV/App.swift; accepted "an edit git was told to ignore (left out)"
git update-index --no-assume-unchanged PigTV/App.swift; git checkout -q PigTV/App.swift
git commit -q --allow-empty -m two; refused "another commit with the same files" "$NOPASS"
git reset -q --hard HEAD~1; accepted "back on the tested commit"

not_a_pass "files changed on the way" send; [ -s "$CALLS" ] && bad "tested files that are not the commit's"
not_a_pass "the run could not be set up" nostage
not_a_pass "the build failed" nobuild
[ "$(grep -c . "$CALLS")" = 0 ] && ok "a failed build stops the run" || bad "tests ran after a failed build"
not_a_pass "a unit test failed" fail-unit; [ "$(grep -c . "$CALLS")" = 1 ] && ok "a failed unit test stops the run" || bad "a failed unit test did not stop the run"
not_a_pass "Xcode replaced during the run" newxcode
not_a_pass "a file edited during the run" edit
not_a_pass "a file edited and put back during the run" back
not_a_pass "the project file edited and put back during the run" project
not_a_pass "a source file added and removed during the run" addback
not_a_pass "a source file added during the run" add
not_a_pass "a file added in a folder Xcode makes" xcodefile
not_a_pass "a package manifest added and removed during the run" manifest
not_a_pass "a source file added where git would not see it" hidden
not_a_pass "iPad: too narrow for its landscape test" wide-iPad
not_a_pass "iPhone: a UI test standing in for a unit test of the same name" twin-iPhone
not_a_pass "iPad: no unit tests on the list" nounits-iPad
not_a_pass "unit: a skip for a missing fixture" fixture-unit
not_a_pass "AppleTV: another test skipped as the staging ones may" stage-AppleTV
for part in unit AppleTV iPhone iPad visual; do
    not_a_pass "$part: a test failed" "fail-$part"
    not_a_pass "$part: no result bundle" "nobundle-$part"
    not_a_pass "$part: nothing ran" "none-$part"
    not_a_pass "$part: a test skipped for want of something" "needs-$part"
    not_a_pass "$part: a test without a result" "short-$part"
    not_a_pass "$part: a test skipped on its own device" "own-$part"
    not_a_pass "$part: no list of the tests" "nolist-$part"
    [ $part = unit ] || not_a_pass "$part: a suite without a result" "lost-$part"
done
gate release; hook rerun; accepted "a release run started while sending"
[ "$(cat "$HOOK.rerun")" = 4 ] && [ -f "$RECORD" ] && ok "that run had to wait" || bad "that run was let in"; hook
mkdir "$HOME/pigtv-build/gate.lock"; refused "a gate run has the Mac" "a gate run has the Mac"; [ -d "$HOME/pigtv-build/gate.lock" ] && ok "its lock is left alone" || bad "its lock was taken"; rm -r "$HOME/pigtv-build/gate.lock"
gate release && accepted "a clean run after all that" || bad "a clean run after all that"

# --- light: a fix-only version on top of a full run that passed
fix() { git reset -q --hard "$FULLY"; project "$2"; echo "// $1" >> "$1"; git add -A; git commit -qm "fix $1"; } # $1 = the file changed, $2 = the version
FULLY="$(git rev-parse HEAD)"; UI=PigKit/Sources
FULLRUN="$FULLY Xcode_27.3_Build_version_27D1_"; [ "$(cat "$FULL")" = "$FULLRUN" ] && ok "a full pass is remembered" || bad "a full pass is not remembered"
names() { for t in $1; do echo "${t#*/}"; done | tr '\n' ' ' | sed 's/ $//'; }
smoke() { names "$(sed -n "s/^SMOKE_$1=\"\(.*\)\"$/\1/p" Tools/test.sh)"; }
fix $UI/SportUI/Card.swift 1.24.1; refused "a fix before its light run" "$NOPASS"
gate light && ok "light: a fix in one area" || { bad "light: a fix in one area"; tail -5 "$S/gate.out"; tail -30 .gate-logs/*light.log; }
printf 'Apple TV|PigTV|unit\nApple TV|PigTV|HomeUITests %s\niPhone|PigTV|unit and HomeUITests %s\niPad|PigTV|unit and HomeUITests %s\n' "$(smoke TVOS)" "$(smoke IPHONE)" "$(smoke IPAD)" > "$S/want"
cmp -s "$S/want" "$CALLS" && ok "light runs the unit tests on each device, the area's suite and the smoke tests" || { bad "light ran something else"; diff "$S/want" "$CALLS"; }
[ -f "$LIGHT" ] && [ ! -f "$RECORD" ] && [ "$(cat "$FULL")" = "$FULLRUN" ] && ok "light leaves its own record" || bad "light's records are wrong"
accepted "a fix after its light run"
for hooks in fail-unit fail-iPhone nounits-iPhone nounits-iPad nobundle-iPad short-AppleTV smokeskip-iPhone smokelost-AppleTV edit; do
    gate light >/dev/null; hook $hooks
    if gate light; then bad "light with $hooks passed"; else refused "light with $hooks" "$NOPASS"; fi; hook
done
fix $UI/PigBase/Look.swift 1.24.2; gate light && grep -q 'Apple TV|PigTV|HomeUITests ' "$CALLS" && ! grep -q SearchUITests "$CALLS" && ok "light: a shared file runs the area that uses it" || bad "light: a shared file"
fix docs.md 1.24.1; gate light && grep -q "iPad|PigTV|unit and $(smoke IPAD)" "$CALLS" && ok "light: the smoke tests run whatever changed" || bad "light without an area"
no_light() { # $1 = what, $2 = the words
    : > "$CALLS"; gate light; [ $? = 2 ] && grep -q "$2" "$S/gate.out" && [ ! -s "$CALLS" ] && ok "light, $1: sent to a full run" || { bad "light, $1"; tail -3 "$S/gate.out"; }
}
git reset -q --hard "$FULLY"; mkdir -p PigTVUITests/More; printf 'class NewUITests: XCTestCase {\nfunc testA() {}\n}\n' > PigTVUITests/More/NewUITests.swift; project 1.24.1; git add -A; git commit -qm folder
gate light && grep -q NewUITests "$CALLS" && ok "light: a new suite in a folder runs" || { bad "light: a new suite in a folder"; tail -5 "$S/gate.out"; }
git reset -q --hard "$FULLY"; printf 'class OddUITests: SharedCase {\nfunc testA() {}\n}\n' > PigTVUITests/OddUITests.swift; project 1.24.1; git add -A; git commit -qm odd; no_light "a test file with no suite it can see" "needs every suite"
fix $UI/PigBase/Quiet.swift 1.24.1; no_light "a shared file nobody names" "needs every suite"
fix PigKit/Package.swift 1.24.1; no_light "the package's own file" "needs every suite"
fix Tools/test.sh 1.24.1; no_light "a gate file" "needs every suite"
fix $UI/SportUI/Card.swift 1.25.0; no_light "a feature version" "not a fix-only version"
fix $UI/SportUI/Card.swift 1.24.00; no_light "a patch number of 00" "not a fix-only version"
fix Tools/testflight.sh 1.24.1; no_light "the uploader" "needs every suite"
fix $UI/SportUI/Card.swift 1.24.1; hook baseline; no_light "the last full run taken back meanwhile" "changed meanwhile"; hook; echo "$FULLRUN" > "$FULL"
for line in 'MARKETING_VERSION=1.25.0;' 'MARKETING_VERSION  =  1.25.0 ;' 'MARKETING_VERSION = "1.25.0";' '"MARKETING_VERSION[sdk=*]" = 1.25.0;' 'MARKETING_VERSION
= 1.25.0;'; do
    fix $UI/SportUI/Card.swift 1.24.1; project 1.24.1 "$line"; git commit -qam other; no_light "one configuration with $line" "cannot read"
done
fix $UI/SportUI/Card.swift 1.24.1; project 1.24.1 'MARKETING_VERSION = 1.25.0;'; git commit -qam other; no_light "one configuration with another version" "not a fix-only version"
fix $UI/SportUI/Card.swift 1.24.1; project 1.24.1 ''; git commit -qam none; no_light "one configuration without a version" "lost or gained"
two() { fix $UI/SportUI/Card.swift 1.24.1; printf "$1" > PigTVUITests/TwoUITests.swift; git add -A; git commit -qm two; }
two 'class TwoUITests: XCTestCase {\nfunc testA() {}\n}\nclass HiddenUITests:\n    XCTestCase {\nfunc testB() {}\n}\n'; no_light "a second suite it cannot see in a file" "needs every suite"
two 'class TwoUITests: XCTestCase {\nfunc testA() {}\n}\nextension HomeUITests {\nfunc testB() {}\n}\n'; no_light "more tests for another file's suite" "needs every suite"
fix $UI/SportUI/Card.swift 1.24.1; printf 'class BrandSplashUITests: XCTestCase {\nfunc testA() {}\n}\n' > PigTVUITests/BrandSplashUITests.swift; git add -A; git commit -qm splash; no_light "a screenshot suite" "needs every suite"
git reset -q --hard "$FULLY"; printf 'class TabFlashUITests: XCTestCase {\nfunc testA() {}\n}\n' > PigTVUITests/TabFlashUITests.swift; sed '/class TabFlashUITests/,/^}/d' PigTVUITests/All.swift > "$S/all"; cp "$S/all" PigTVUITests/All.swift; git add -A; git commit -qm flash
WITH="$(git rev-parse HEAD)"; echo "$WITH Xcode_27.3_Build_version_27D1_" > "$FULL"; git rm -q PigTVUITests/TabFlashUITests.swift; project 1.24.1; git commit -qam gone; no_light "a screenshot suite taken out" "needs every suite"; echo "$FULLRUN" > "$FULL"
fix $UI/SportUI/Card.swift 1.24.1; : > "$CALLS"; hook xcode; gate light; RC=$?; hook
[ $RC != 0 ] && [ ! -s "$CALLS" ] && grep -q "another Xcode" "$(ls -t .gate-logs/*light.log | head -1)" && ok "light with another Xcode than the full run: nothing tested" || bad "light with another Xcode than the full run"
refused "a fix with another Xcode than the full run" "$NOPASS"
fix $UI/SportUI/Card.swift 1.25.1; no_light "a fix on a version never fully tested" "not a fix on top of"
fix $UI/SportUI/Card.swift 1.24.1; gate light; hook fail-visual; gate release && bad "the full run passed"; hook
refused "a light pass after a full run that failed" "$NOPASS"; no_light "after a full run that failed" "did not pass"
git reset -q --hard "$FULLY"; gate release; git checkout -q --orphan other; git commit -qm other; project 1.24.1; git commit -qam x; no_light "another history" "is not before this one"

[ $FAILS = 0 ] && echo "release gate: all as it should be" || { echo "release gate: $FAILS wrong"; exit 1; }
