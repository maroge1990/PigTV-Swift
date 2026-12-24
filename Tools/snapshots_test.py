#!/usr/bin/env python3
"""Tools/snapshots.sh reference | check | accept with stand-ins for Xcode: what must never pass for a match, or be kept.
Run: python3 Tools/snapshots_test.py (no Mac needed, about 20 s)."""
import glob
import os
import shutil
import subprocess
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SIGN_IN = "PigKit/Sources/SettingsUI/SignInView.swift"

# Pictures are a PNG header and the text of the area's file, so an edit there changes them. FAKE_* make one thing go wrong.
FAKE = r'''#!/usr/bin/env python3
import glob, json, os, plistlib, re, shutil, sys
args, env = sys.argv[1:], os.environ
tool = os.path.basename(sys.argv[0])
PNG = b"\x89PNG\r\n\x1a\n"
NAMES = {"Apple TV 4K (3rd generation)": "tvOS-27-0", "iPad Pro 13-inch (M5)": "iOS-27-0"}
def after(flag): return args[args.index(flag) + 1]
if tool == "xcodebuild":
    if "-version" in args: print("Xcode 27.3"); sys.exit()
    if "build-for-testing" in args:
        folder = os.path.join(after("-derivedDataPath"), "Build/Products"); os.makedirs(folder, exist_ok=True)
        sdk = "appletvsimulator" if "tvOS" in after("-destination") else "iphonesimulator"
        with open("%s/PigTV_%s27.0.xctestrun" % (folder, sdk), "wb") as f:
            plistlib.dump({"TestConfigurations": [{"TestTargets": [{"UITargetAppPath": "x"}, {"BlueprintName": "units"}]}]}, f)
        sys.exit()
    assert after("-derivedDataPath").endswith("/build/snapshots/derived"), "a folder of its own in the user's DerivedData for every run"
    with open(after("-xctestrun"), "rb") as f: app = plistlib.load(f)["TestConfigurations"][0]["TestTargets"][0]["UITargetAppEnvironmentVariables"]
    assert app["DYLD_INSERT_LIBRARIES"].endswith(".dylib")
    if env.get("FAKE_EDIT_DURING") and "again" in after("-resultBundlePath"):
        open(env["FAKE_EDIT_DURING"], "a").write("// meanwhile\n")
    if env.get("FAKE_TOUCH_DURING"):
        text = open(env["FAKE_TOUCH_DURING"]).read(); open(env["FAKE_TOUCH_DURING"], "w").write(text)  # changed and put back
    device = "tv" if "tvOS" in after("-destination") else "ipad13"
    if env.get("FAKE_TESTS_FAIL") == device: sys.exit(65)
    screens = re.findall(r'"([\w-]+)"', re.search(r"static let screens = \[(.*?)\]", open("PigTVUITests/SnapshotBaselineUITests.swift").read(), re.S).group(1))
    chosen = [s for s in env.get("TEST_RUNNER_PIGTV_SNAPSHOT_SCREENS", "").split(",") if s] or screens
    result = after("-resultBundlePath"); os.makedirs(result)
    look = env["TEST_RUNNER_PIGTV_SNAPSHOT_APPEARANCES"]
    assert any("Screen" + look.capitalize() in a for a in args), args
    for way in ["", "landscape-"][:1 + any("Landscape" in a for a in args)]:
        for s in chosen:
            with open("%s/%s-%s-%s%s.png" % (result, device, s, way, look), "wb") as f:
                f.write(PNG + (open("PigKit/Sources/SettingsUI/SignInView.swift", "rb").read() if s == "onboarding" else b"same"))
            if s == "player":
                for n in "12": open("%s/%s-player-%s%s-moving-%s.png" % (result, device, way, look, n), "wb").write(PNG + n.encode())
            if s != env.get("FAKE_NO_CLOCK"):
                with open(app["PIGTV_CLOCK_PROOF"], "a") as f: f.write("%s %s %s\n" % (app["PIGTV_CLOCK_AT"], s, look))
    sys.exit()
if args[0] == "simctl":
    if "--json" in args: print(json.dumps({"devices": {"SimRuntime." + r: [{"name": n, "udid": r}] for n, r in NAMES.items()}}))
    elif args[1] == "list": print("\n".join("-- %s --\n    %s (%s) (Shutdown)" % (r, n, r) for n, r in NAMES.items()))
elif args[0] == "xcresulttool":
    if "export" in args:
        out = after("--output-path"); os.makedirs(out, exist_ok=True)
        files = sorted(glob.glob(after("--path") + "/*.png"))
        for f in files: shutil.copy(f, out)
        json.dump([{"attachments": [{"exportedFileName": os.path.basename(f)} for f in files]}], open(out + "/manifest.json", "w"))
    else: print("{}")
elif args[0] == "swiftc":
    if env.get("FAKE_NO_COMPILER"): sys.exit(1)
    shutil.copy(__file__, after("-o")); os.chmod(after("-o"), 0o755)
'''
# snapshot-diff's stand-in: the same exits and results file; a picture whose stored pair differs is masked.
DIFF = r'''
if tool == "snapshot-diff":
    read = lambda d: {os.path.basename(p)[:-4]: open(p, "rb").read() for p in glob.glob(d + "/*.png")}
    if "--pair" in args: print("pair compared"); sys.exit()
    base, cand, again, only = read(args[0]), read(args[1]), read(after("--noise")) if "--noise" in args else {}, after("--screens").split(",") if "--screens" in args else None
    if env.get("FAKE_DIFF_FAILS"): sys.exit(2)
    if env.get("FAKE_RETAKEN"): open(sorted(glob.glob(args[0] + "/*.png"))[0], "ab").write(b"retaken")
    screen = lambda k: re.sub(r"(-landscape)?-(dark|light)$", "", k.split("-", 1)[1])
    lines = []
    for k, v in base.items():
        if only and screen(k) not in only: continue
        lines.append("%s\t%s" % ("gone" if k not in cand else "ok" if v == cand[k] or v != again.get(k, v) else "differs", k))
    lines += ["new\t" + k for k in cand if k not in base]
    if "--results" in args: open(after("--results"), "w").write("".join(l + "\n" for l in lines))
    sys.exit(any(not l.startswith("ok") for l in lines))
'''


class Snapshots(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = tempfile.mkdtemp(prefix="pictures-")  # a folder above may be called like the file the run adds
        cls.first = os.path.join(cls.folder, "first")
        repo, fakes = os.path.join(cls.first, "repo"), os.path.join(cls.folder, "bin")
        os.makedirs(fakes)
        tracked = subprocess.run(["git", "-C", HERE + "/..", "ls-files", "-co", "--exclude-standard", "Tools", "PigKit", "PigTVUITests", "*.xctestplan", "AppConfiguration*.plist"],
                                 capture_output=True, text=True, check=True).stdout.splitlines()
        for path in tracked:
            if os.path.exists(os.path.join(HERE, "..", path)):
                os.makedirs(os.path.dirname(os.path.join(repo, path)), exist_ok=True)
                shutil.copy(os.path.join(HERE, "..", path), os.path.join(repo, path))
        with open(repo + "/.gitignore", "w") as f:
            f.write("build/\n__pycache__/\n")
        for tool in ("xcodebuild", "xcrun"):
            with open(os.path.join(fakes, tool), "w") as f:
                f.write(FAKE.replace("if tool == \"xcodebuild\":", DIFF + "\nif tool == \"xcodebuild\":", 1))
            os.chmod(os.path.join(fakes, tool), 0o755)
        cls.env = dict(os.environ, PATH=fakes + ":" + os.environ["PATH"], PIGTV_SNAPSHOT_DEVICES="tv ipad13", DEVELOPER_DIR=fakes,
                       PIGTV_SNAPSHOT_SIM_IPAD13="iPad Pro 13-inch (M5)", GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.invalid",
                       GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@example.invalid")
        cls.at = cls.first
        subprocess.run(["git", "init", "-q", repo], check=True)
        cls.commit("first")
        code, text = cls.snapshots("reference")
        assert code == 0, text

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.folder)

    def setUp(self):
        type(self).at = os.path.join(self.folder, self.id().rsplit(".", 1)[1])
        shutil.copytree(self.first, self.at)

    @classmethod
    def commit(cls, message):
        for command in (["add", "-A"], ["-c", "commit.gpgsign=false", "commit", "-qm", message]):
            subprocess.run(["git", "-C", cls.at + "/repo"] + command, check=True, env=cls.env)

    @classmethod
    def snapshots(cls, *args, **env):
        r = subprocess.run(["sh", "Tools/snapshots.sh"] + list(args), cwd=cls.at + "/repo", capture_output=True, text=True,
                           env=dict(cls.env, PIGTV_SNAPSHOT_STORE=cls.at + "/store", **env))
        return r.returncode, r.stdout + r.stderr

    def edit(self, extra="// changed\n", path=SIGN_IN):
        with open(self.at + "/repo/" + path, "a") as f:
            f.write(extra)
        self.commit("edit")

    def stored(self, pattern):
        found = glob.glob(self.at + "/store/*/" + pattern)
        self.assertTrue(found, pattern)
        return found[0]

    def expect(self, code, *args, **env):
        got, text = self.snapshots(*args, **env)
        self.assertEqual(got, code, text)
        return text

    def test_a_change_is_found_on_the_screens_it_reaches(self):
        self.edit()
        text = self.expect(1, "check")
        self.assertIn("(36 shots)", text)  # 12 of the 39 screens: the Apple TV, and the iPad both ways up

    def test_an_edit_that_changes_no_picture_matches(self):
        self.edit("// x\n", "PigKit/Sources/SearchUI/SearchTab.swift")
        self.assertIn("(21 shots)", self.expect(0, "check"))

    def test_a_failure_on_one_device_stops_the_run(self):
        self.edit()
        text = self.expect(2, "check", FAKE_TESTS_FAIL="tv")
        self.assertNotIn("== snapshots: ipad13", text)

    def test_a_reference_retaken_during_the_comparison_is_not_recorded(self):
        self.edit()
        self.assertIn("run check again", self.expect(2, "check", FAKE_RETAKEN="1"))
        self.expect(2, "accept")

    def test_a_reference_replaced_after_the_check_is_not_accepted(self):
        self.edit()
        self.expect(1, "check")
        with open(self.stored("again/tv/tv-guide-dark.png"), "ab") as f:
            f.write(b"retaken")
        self.assertIn("run check again", self.expect(2, "accept"))

    def test_light_mode_has_pictures_of_its_own(self):
        light = {"PIGTV_SNAPSHOT_APPEARANCE": "light"}
        self.assertIn("no pictures", self.expect(2, "check", **light))  # the dark ones are no answer
        self.expect(0, "reference", **light)
        self.edit()
        self.expect(1, "check", **light)
        self.expect(2, "accept")  # a light check is not accepted as a dark one
        self.expect(0, "accept", **light)
        self.assertEqual(len(glob.glob(self.at + "/store/light/*/shots/tv/*-light.png")), 78)
        self.expect(1, "check")  # the dark reference is still the first commit's
        self.expect(2, "check", PIGTV_SNAPSHOT_APPEARANCE="blue")

    def test_only_docs_take_nothing_and_say_so(self):
        self.edit("x\n", "Tools/notes.md")
        self.assertIn("nothing to take", self.expect(3, "check"))
        self.expect(2, "accept")

    def test_an_accepted_change_is_no_mask_undoing_it_is_found(self):
        self.edit()
        self.expect(1, "check")
        self.expect(0, "accept")
        subprocess.run(["git", "-C", self.at + "/repo", "revert", "--no-edit", "HEAD"], check=True, env=self.env, stdout=subprocess.DEVNULL)
        self.expect(1, "check")

    def test_a_checkout_that_changes_during_the_run_keeps_nothing(self):
        kept = self.stored("shots/tv/tv-onboarding-dark.png")
        before = os.stat(kept).st_ino
        self.assertIn("the checkout changed", self.expect(2, "reference", FAKE_TOUCH_DURING=SIGN_IN))
        for path in (SIGN_IN, "PigKit/Sources/SettingsUI/New.swift"):
            self.assertIn("the checkout changed", self.expect(2, "reference", FAKE_EDIT_DURING=path))
            subprocess.run(["git", "-C", self.at + "/repo", "checkout", "-q", "."], check=True)
            if os.path.exists(self.at + "/repo/PigKit/Sources/SettingsUI/New.swift"):
                self.expect(2, "check")  # a new file is not committed either
        self.assertEqual(os.stat(kept).st_ino, before)

    def test_a_plain_comparison_needs_a_baseline_and_takes_all_of_it(self):
        self.expect(2, "compare", "nosuch", "reference")
        self.assertIn("== ipad13", self.expect(0, "compare", "reference", "reference-again", PIGTV_SNAPSHOT_DEVICES="tv"))

    def test_accept_replaces_only_the_pictures_that_differed(self):
        old = {"shots/tv/tv-onboarding-dark.png": b"old", "again/tv/tv-onboarding-dark.png": b"old",  # differs from the new one
               "shots/ipad13/ipad13-onboarding-dark.png": b"left", "again/ipad13/ipad13-onboarding-dark.png": b"right"}  # masked, so matches
        for path, text in old.items():
            with open(self.stored(path), "wb") as f:
                f.write(b"\x89PNG\r\n\x1a\n" + text)
        self.edit("// x\n", "PigKit/Sources/SettingsUI/SettingsView.swift")
        self.expect(1, "check")
        self.assertIn("pair compared", self.expect(0, "accept"))
        head = subprocess.run(["git", "-C", self.at + "/repo", "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
        for path, text in old.items():
            with open(self.at + "/store/" + head + "/" + path, "rb") as f:
                self.assertEqual(f.read().endswith(text), "ipad13" in path, path)

    def test_where_a_picture_moves_is_kept_with_it_and_not_counted(self):
        self.assertEqual(len(glob.glob(os.path.dirname(self.stored("shots/tv/moving")) + "/*.png")), 39)
        self.edit()
        self.assertIn("(36 shots)", self.expect(1, "check"))
        self.expect(0, "accept")
        head = subprocess.run(["git", "-C", self.at + "/repo", "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
        for side in ("shots", "again"):
            self.assertEqual(sorted(os.listdir("%s/store/%s/%s/ipad13/moving" % (self.at, head, side))),
                             ["ipad13-player-%sdark-moving-%d.png" % (way, n) for way in ("", "landscape-") for n in (1, 2)])

    def test_a_missing_stored_picture_or_device_is_no_match(self):
        self.edit()
        for path in ("shots/tv/tv-onboarding-dark.png", "again/tv/tv-guide-dark.png"):
            os.rename(self.stored(path), self.at + "/aside")
            self.assertIn("missing", self.expect(2, "check"))
            os.rename(self.at + "/aside", glob.glob(self.at + "/store/*")[0] + "/" + path)
        shutil.rmtree(self.stored("shots/ipad13"))
        self.expect(2, "check")

    def test_one_launch_without_the_clock_stops_it(self):
        self.edit()
        self.assertIn("front was launched on the fixed clock 0 times", self.expect(2, "check", FAKE_NO_CLOCK="front"))
        self.expect(2, "reference", FAKE_NO_CLOCK="front")

    def test_a_comparison_that_did_not_run_is_no_match_and_cannot_be_accepted(self):
        self.edit()
        for fault in ("FAKE_NO_COMPILER", "FAKE_DIFF_FAILS"):
            self.expect(2, "check", **{fault: "1"})
            self.expect(2, "accept")

    def test_only_the_pictures_that_were_compared_can_be_accepted(self):
        self.edit()
        self.expect(1, "check")
        with open(self.at + "/repo/build/snapshots/check/tv/tv-front-dark.png", "ab") as f:
            f.write(b"another")
        self.assertIn("run check again", self.expect(2, "accept"))
        self.expect(1, "check")
        self.edit("// later\n")
        self.assertIn("not of this commit", self.expect(2, "accept"))

    def test_another_xcode_or_a_damaged_picture_is_not_compared(self):
        self.edit()
        with open(self.stored("conditions.txt"), "a") as f:
            f.write("other\n")
        self.expect(2, "check")
        with open(self.stored("shots/tv/tv-front-dark.png"), "wb") as f:
            f.write(b"no")
        self.assertIn("not a picture", self.expect(2, "check"))

    def test_a_screen_added_to_or_gone_from_the_suite_is_a_difference_then_kept_right(self):
        suite = self.at + "/repo/PigTVUITests/SnapshotBaselineUITests.swift"
        with open(suite) as f:
            text = f.read()
        with open(suite, "w") as f:
            f.write(text.replace('"home", "guide",', '"guide", "brand-new",'))
        self.commit("suite")
        self.expect(1, "check")
        self.expect(0, "accept")
        kept = [os.path.basename(p) for p in glob.glob(self.at + "/store/*/shots/tv/*.png")]
        self.assertEqual((kept.count("tv-brand-new-dark.png"), kept.count("tv-home-dark.png")), (1, 1))  # the old commit still has home


if __name__ == "__main__":
    unittest.main()
