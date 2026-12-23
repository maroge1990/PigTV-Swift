#!/usr/bin/env python3
import sys
sys.dont_write_bytecode = True
"""Tests for Tools/test-impact.py (python3 Tools/test_impact_test.py; the fast tier runs them)."""
import importlib.util
import os
import re
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("test_impact", os.path.join(HERE, "test-impact.py"))
ti = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ti)

SUITES = {
    "GuideUITests": {"file": "PigTVUITests/GuideUITests.swift", "os": {"tvOS"}},
    "SportUITests": {"file": "PigTVUITests/SportUITests.swift", "os": {"tvOS"}},
    "IPadSportUITests": {"file": "PigTVUITests/IPadSportUITests.swift", "os": {"iOS"}},
    "SplashUITests": {"file": "PigTVUITests/SplashUITests.swift", "os": {"tvOS", "iOS"}},
    "GuidePerfUITests": {"file": "PigTVUITests/GuidePerfUITests.swift", "os": {"tvOS"}},
}
MAP = {
    "version": 1, "commit": "abc",
    "platforms": {
        "tvos": {"files": ["PigTV/Guide.swift", "PigTV/Sport.swift", "PigTV/App.swift", "PigTV/TVOnly.swift"],
                 "suites": {"GuideUITests": ["PigTV/Guide.swift", "PigTV/App.swift"],
                            "SportUITests": ["PigTV/Sport.swift", "PigTV/App.swift"],
                            "SplashUITests": ["PigTV/App.swift"]}},
        "iphone": {"files": ["PigTV/Sport.swift", "PigTV/App.swift"],
                   "suites": {"IPadSportUITests": [], "SplashUITests": ["PigTV/App.swift"]}},
        "ipad": {"files": ["PigTV/Sport.swift", "PigTV/App.swift"],
                 "suites": {"IPadSportUITests": ["PigTV/Sport.swift"], "SplashUITests": ["PigTV/App.swift"]}},
    },
}


def run(changed, mapping=MAP, **kw):
    return ti.plan(changed, mapping, SUITES, **kw)


class SelectTests(unittest.TestCase):
    def test_a_file_runs_only_the_suites_that_ran_it_on_each_platform(self):
        r = run(["PigTV/Sport.swift"])
        self.assertEqual(r["tvos"]["run"], ["SportUITests"])
        self.assertEqual(r["iphone"]["mode"], "none")
        self.assertEqual(r["ipad"]["run"], ["IPadSportUITests"])

    def test_no_map_or_no_diff_runs_everything(self):
        for r in (run(["PigTV/Sport.swift"], mapping=None), run(None)):
            for p in ti.PLATFORMS:
                self.assertEqual(r[p]["mode"], "full")
        self.assertNotIn("GuidePerfUITests", run(None)["tvos"]["run"], "the speed suites stay in the perf tier")

    def test_docs_unit_tests_and_build_numbers_run_no_ui_suite(self):
        r = run(["docs/x.md", "AGENTS.md", "PigTVTests/SportTests.swift", "PigTV.xcodeproj/project.pbxproj"])
        for p in ti.PLATFORMS:
            self.assertEqual(r[p]["mode"], "none", p)

    def test_a_project_change_beyond_numbers_and_file_entries_runs_everything(self):
        r = run(["PigTV.xcodeproj/project.pbxproj"], project_ok=False)
        self.assertEqual(r["tvos"]["mode"], "full")
        self.assertTrue(ti.project_change_is_harmless("+\t\tCURRENT_PROJECT_VERSION = 705;\n-\t\tCURRENT_PROJECT_VERSION = 704;"))
        self.assertFalse(ti.project_change_is_harmless("+\t\tAB12 /* New.swift in Sources */ = {isa = PBXBuildFile; };"))
        self.assertFalse(ti.project_change_is_harmless("+\t\tSWIFT_VERSION = 6.0;"))
        self.assertFalse(ti.project_change_is_harmless(
            '+\t\tAB12 /* Guide.swift in Sources */ = {isa = PBXBuildFile; settings = {COMPILER_FLAGS = "-DX"; }; };'))
        self.assertFalse(ti.project_change_is_harmless('+\t\tEXCLUDED_SOURCE_FILE_NAMES = "Guide.swift";'))

    def test_shared_test_helpers_plans_scripts_and_assets_run_everything(self):
        for f in ["PigTVUITests/Waiting.swift", "XcodeCloud.xctestplan", "Tools/test.sh", "Tools/test-impact.py",
                  "PigTV/Assets.xcassets/Brand.colorset/Contents.json", "Shared/TopShelfSnapshot.swift", "PigTV/Info.plist"]:
            self.assertEqual(run([f])["tvos"]["mode"], "full", f)

    def test_an_unknown_file_outside_the_sources_runs_everything(self):
        self.assertEqual(run(["Something/else.txt"])["iphone"]["mode"], "full")

    def test_a_changed_suite_runs_where_it_compiles(self):
        r = run(["PigTVUITests/SplashUITests.swift"])
        for p in ti.PLATFORMS:
            self.assertEqual(r[p]["run"], ["SplashUITests"], p)
        r = run(["PigTVUITests/IPadSportUITests.swift"])
        self.assertEqual(r["tvos"]["mode"], "none")
        self.assertEqual(r["iphone"]["run"], ["IPadSportUITests"])

    def test_a_suite_the_map_does_not_know_or_whose_recording_failed_always_runs(self):
        m = {"version": 1, "commit": "abc", "platforms": dict(MAP["platforms"])}
        m["platforms"]["tvos"] = {"files": MAP["platforms"]["tvos"]["files"],
                                  "suites": {"GuideUITests": None, "SportUITests": ["PigTV/Sport.swift"]}}
        r = run(["docs/x.md"], mapping=m)
        self.assertEqual(r["tvos"]["run"], ["GuideUITests", "SplashUITests"])

    def test_a_file_not_built_for_a_platform_selects_nothing_there(self):
        r = run(["PigTV/TVOnly.swift"])
        self.assertEqual(r["iphone"]["mode"], "none")
        self.assertEqual(r["tvos"]["mode"], "none", "mapped, but no suite ran it")

    def test_a_new_app_file_runs_everything_even_beside_a_mapped_change(self):
        self.assertEqual(run(["PigTV/New.swift"])["tvos"]["mode"], "full")
        self.assertEqual(run(["PigTV/New.swift", "PigTV/Guide.swift"])["tvos"]["mode"], "full")

    def test_any_fixture_change_runs_everything(self):
        self.assertEqual(run(["PigTVTests/Fixtures/sport-pages-d43.json"])["ipad"]["mode"], "full")

    def test_resume_reruns_failures_and_what_changed_since_and_reuses_the_rest(self):
        state = {"tvos": {"passed": ["GuideUITests"], "failed": ["SportUITests"]}}
        r = run(["PigTV/App.swift"], state=state, since_state=["PigTVTests/X.swift"])
        self.assertEqual(r["tvos"]["run"], ["SplashUITests", "SportUITests"])
        self.assertEqual(r["tvos"]["reused"], ["GuideUITests"])
        r = run(["PigTV/App.swift"], state=state, since_state=["PigTV/Guide.swift"])
        self.assertIn("GuideUITests", r["tvos"]["run"], "a change since the last run touches it again")
        r = run(["PigTV/App.swift"], state=state, since_state=None)
        self.assertEqual(len(r["tvos"]["run"]), 3, "an unknown change since the last run reuses nothing")
        r = run(["PigTV/App.swift"], state=state, since_state=["Tools/test.sh"])
        self.assertEqual(len(r["tvos"]["run"]), 3, "a change since that runs everything reuses nothing")

    def test_resume_keeps_a_failure_and_what_changed_since_even_when_the_selection_drops_them(self):
        # The fix reverted the only change that selected SportUITests: the map diff now selects nothing, but the
        # failure and the suite the revert touched must still run.
        state = {"tvos": {"passed": ["GuideUITests"], "failed": ["SportUITests"]}}
        r = run(["docs/x.md"], state=state, since_state=["PigTV/Sport.swift"])
        self.assertEqual(r["tvos"]["run"], ["SportUITests"])
        r = run(["docs/x.md"], state=state, since_state=["PigTV/Guide.swift"])
        self.assertEqual(r["tvos"]["run"], ["GuideUITests", "SportUITests"])
        r = run(["docs/x.md"], state=state, since_state=[])
        self.assertEqual(r["tvos"]["run"], ["SportUITests"], "a failure runs until it passes")

    def test_a_since_change_that_needs_everything_runs_everything_even_after_a_revert(self):
        # Round 2: a fixture edit failed the gate; the next commit reverts it, so the map diff is empty again.
        state = {"tvos": {"passed": ["GuideUITests"], "failed": ["SportUITests"]}}
        # (select passes since=None when the project file changed since beyond its numbers)
        for since in (["PigTVTests/Fixtures/sport.json"], ["PigTV/New.swift"], None):
            r = run(["docs/x.md"], state=state, since_state=since)
            self.assertEqual(r["tvos"]["mode"], "full", since)

    def test_an_app_change_since_the_last_run_reuses_no_pass(self):
        # Round 2: A made Guide.swift call Sport.swift (unknown to the map for GuideUITests); B breaks Sport.swift.
        state = {"tvos": {"passed": ["GuideUITests", "SportUITests"], "failed": []}}
        r = run(["PigTV/Guide.swift", "PigTV/Sport.swift"], state=state, since_state=["PigTV/Sport.swift"])
        self.assertEqual(r["tvos"]["run"], ["GuideUITests", "SportUITests"])
        self.assertEqual(r["tvos"].get("reused"), [])

    def test_a_suite_that_skips_everywhere_on_a_device_is_selected_only_by_its_own_file(self):
        m = {"version": 1, "commit": "abc", "platforms": dict(MAP["platforms"])}
        m["platforms"]["iphone"] = {"files": ["PigTV/Sport.swift", "PigTV/App.swift"],
                                    "suites": {"IPadSportUITests": "skip", "SplashUITests": ["PigTV/App.swift"]}}
        r = run(["PigTV/Sport.swift"], mapping=m)
        self.assertEqual(r["iphone"]["mode"], "none")
        self.assertEqual(r["iphone"]["skip_ok"], ["IPadSportUITests"])
        self.assertEqual(run(["PigTVUITests/IPadSportUITests.swift"], mapping=m)["iphone"]["run"], ["IPadSportUITests"])
        self.assertIn("PIGTV_SKIPOK_IPHONE='IPadSportUITests'", ti.env_lines(run(["docs/x.md"], mapping=m)))

    def test_a_commit_run_reads_the_suites_of_the_commit(self):
        try:
            head = ti.git("rev-parse", "HEAD").strip()
        except Exception:
            self.skipTest("not a git checkout")
        self.assertEqual(set(ti.ui_suites(rev=head)), set(ti.ui_suites()) | set(ti.ui_suites(rev=head)))
        self.assertIn("SportHomeUITests", ti.ui_suites(rev=head))

    def test_a_suite_the_platforms_plan_skips_whole_is_never_selected_there(self):
        r = run(["PigTV/App.swift"], excluded={"iphone": {"SplashUITests"}})
        self.assertEqual(r["iphone"]["mode"], "none")
        self.assertEqual(r["tvos"]["run"], ["GuideUITests", "SplashUITests", "SportUITests"])

    def test_the_cloud_plan_skips_player_slow_start_whole_on_the_iphone_only(self):
        whole = ti.plan_skipped_suites(ti.ui_suites())
        self.assertIn("PlayerSlowStartUITests", whole["iphone"])
        self.assertIn("GuidePerfUITests", whole["iphone"])
        self.assertNotIn("TabSwitchUITests", whole["iphone"], "only one of its two tests is skipped")
        self.assertEqual(whole["tvos"], set())
        self.assertEqual(whole["ipad"], set())

    def test_the_real_suites_parse_by_platform(self):
        s = ti.ui_suites()
        self.assertEqual(s["SportHomeUITests"]["os"], {"tvOS"})
        self.assertEqual(s["PadPlayerShotsUITests"]["os"], {"iOS"})
        self.assertEqual(s["IPadSettingsSportPopUpsUITests"]["os"], {"tvOS", "iOS"})
        self.assertEqual(s["SettingsSportPopUpsUITests"]["os"], {"tvOS"})

    def test_screenshot_suites_are_never_selected_by_the_changed_gate(self):
        # Mark (21 Dec, "both trims"): a change a screenshot suite ran plus a regular suite selects only the regular one,
        # and the full fallback names no screenshot suite. Before: both selected it.
        self.assertIn("SportReorderShotsUITests", ti.VISUAL_SUITES)
        suites = dict(SUITES, SportReorderShotsUITests={"file": "PigTVUITests/SportReorderShotsUITests.swift", "os": {"tvOS"}})
        mapping = {"version": 1, "commit": "abc", "platforms": dict(MAP["platforms"])}
        tv = dict(MAP["platforms"]["tvos"])
        tv["suites"] = dict(tv["suites"], SportReorderShotsUITests=["PigTV/Sport.swift"])
        mapping["platforms"]["tvos"] = tv
        r = ti.plan(["PigTV/Sport.swift"], mapping, suites)
        self.assertEqual(r["tvos"]["run"], ["SportUITests"])
        full = ti.plan(None, None, suites)
        self.assertNotIn("SportReorderShotsUITests", full["tvos"]["run"])
        self.assertIn("SportUITests", full["tvos"]["run"])

    def test_a_commit_run_excludes_the_commits_screenshot_list_not_the_working_trees(self):
        # Codex round 1 (medium): mac-gate.sh runs the commit's test.sh, so a commit selection reads the commit's VISUAL.
        # Fails before: the list was read from the working tree whatever the commit.
        import subprocess, tempfile
        with tempfile.TemporaryDirectory() as repo:
            def g(*args):
                return subprocess.run(["git", "-C", repo, *args], check=True, capture_output=True, text=True).stdout.strip()
            g("init", "-q"); g("config", "user.email", "t@example.com"); g("config", "user.name", "t")
            os.makedirs(os.path.join(repo, "Tools"))
            with open(os.path.join(repo, "Tools", "test.sh"), "w") as f:
                f.write('PERF="CommittedSpeedUITests"\nVISUAL="CommittedShotsUITests"\n')
            g("add", "-A"); g("commit", "-qm", "c")
            head = g("rev-parse", "HEAD")
            with open(os.path.join(repo, "Tools", "test.sh"), "w") as f:
                f.write('PERF="WorkingTreeSpeedUITests"\nVISUAL="WorkingTreeShotsUITests"\n')
            saved = ti.ROOT
            ti.ROOT = repo
            try:
                self.assertEqual(ti.never_suites(head), {"CommittedSpeedUITests", "CommittedShotsUITests"})
                self.assertEqual(ti.never_suites(), {"WorkingTreeSpeedUITests", "WorkingTreeShotsUITests"})
            finally:
                ti.ROOT = saved
        suites = dict(SUITES, CommittedShotsUITests={"file": "PigTVUITests/CommittedShotsUITests.swift", "os": {"tvOS"}})
        full = ti.plan(None, None, suites, never=ti.PERF_SUITES | {"CommittedShotsUITests"})
        self.assertNotIn("CommittedShotsUITests", full["tvos"]["run"])

    def test_the_screenshot_list_is_read_from_test_sh(self):
        visual = ti._test_sh_list("VISUAL")
        self.assertTrue({"GuideScreensUITests", "BrandSplashUITests", "PigTVUITestsLaunchTests"} <= visual, visual)
        self.assertEqual(ti._test_sh_list("NO_SUCH_LIST"), set())

    def test_the_package_layout_reads_as_the_old_layout(self):
        # Restructure (phase 2): a moved file selects what its old path selected; the manifest runs everything.
        self.assertEqual(ti.canonical("PigKit/Sources/PigKit/Sport.swift"), "PigTV/Sport.swift")
        self.assertEqual(ti.canonical("PigKit/Sources/PigShared/TopShelfSnapshot.swift"), "Shared/TopShelfSnapshot.swift")
        self.assertEqual(ti.canonical("PigTV/Sport.swift"), "PigTV/Sport.swift")
        self.assertEqual(run(["PigKit/Sources/PigKit/Sport.swift"]), run(["PigTV/Sport.swift"]))
        self.assertEqual(run(["PigKit/Package.swift"])["tvos"]["mode"], "full")
        self.assertEqual(run(["PigKit/Sources/PigShared/TopShelfSnapshot.swift"])["tvos"]["mode"], "full")
        self.assertEqual(ti._relative("/r/src/PigKit/Sources/PigKit/Guide.swift", "/r/src"), "PigTV/Guide.swift")

    def test_an_areas_folder_and_a_files_parts_read_as_the_old_file(self):
        # The split by area: whichever area holds a file or a part of it, a change selects what the whole file selected.
        self.assertEqual(ti.canonical("PigKit/Sources/SportUI/Sport.swift"), "PigTV/Sport.swift")
        self.assertEqual(ti.canonical("PigKit/Sources/PigBase/Sport+PigBase.swift"), "PigTV/Sport.swift")
        self.assertEqual(run(["PigKit/Sources/PigBase/Sport+PigBase.swift"]), run(["PigTV/Sport.swift"]))
        self.assertEqual(ti._relative("/r/src/PigKit/Sources/GuideUI/Guide+GuideUI.swift", "/r/src"), "PigTV/Guide.swift")
        # Another area's name after the + is not a part, and an unknown folder runs everything.
        self.assertEqual(ti.canonical("PigKit/Sources/PigBase/Sport+GuideUI.swift"), "PigTV/Sport+GuideUI.swift")
        self.assertEqual(ti.canonical("PigKit/Sources/Scratch/Sport.swift"), "PigKit/Sources/Scratch/Sport.swift")
        self.assertEqual(run(["PigKit/Sources/Scratch/Sport.swift"])["tvos"]["mode"], "full")

    def test_relative_paths_come_only_from_the_run_root(self):
        self.assertEqual(ti._relative("/r/src/PigTV/Guide.swift", "/r/src"), "PigTV/Guide.swift")
        self.assertIsNone(ti._relative("/elsewhere/PigTV/Guide.swift", "/r/src"))
        self.assertIsNone(ti._relative("/r/src/PigTVTests/X.swift", "/r/src"))


class StateTests(unittest.TestCase):
    def test_a_state_file_that_cannot_be_placed_before_the_commit_is_bad(self):
        import json, tempfile
        try:
            head = ti.git("rev-parse", "HEAD").strip()
        except Exception:
            self.skipTest("not a git checkout")
        with tempfile.TemporaryDirectory() as d:
            st = os.path.join(d, "state.json")
            for body in ({"commit": "0" * 40, "tvos": {"failed": ["X"]}}, {"tvos": {}}, "not json"):
                with open(st, "w") as f:
                    f.write(body if isinstance(body, str) else json.dumps(body))
                self.assertEqual(ti.read_state(st, head, False), (None, None, True), body)
            with open(st, "w") as f:
                json.dump({"commit": head, "tvos": {"passed": [], "failed": []}}, f)
            state, since, bad = ti.read_state(st, head, False)
            self.assertFalse(bad)
            self.assertEqual(since, [])


class MergeTests(unittest.TestCase):
    def test_a_report_without_usable_coverage_is_unknown_not_empty(self):
        # The old layout (PigTV/ only), pinned on a made-up checkout so the test reads the same before and after the
        # move: in the package layout a report without PigKit.framework's coverage is unknown by design.
        import json, tempfile
        with tempfile.TemporaryDirectory() as d, tempfile.TemporaryDirectory() as fake:
            root = os.path.realpath(fake)
            os.makedirs(os.path.join(root, "PigTV"))
            saved = ti.ROOT
            ti.ROOT = root
            self.addCleanup(setattr, ti, "ROOT", saved)
            good = {"targets": [{"name": "PigTV.app", "files": [
                {"path": root + "/PigTV/Guide.swift", "coveredLines": 3},
                {"path": root + "/PigTV/Sport.swift", "coveredLines": 0}]}]}
            elsewhere = {"targets": [{"name": "PigTV.app", "files": [{"path": "/other/PigTV/Guide.swift", "coveredLines": 3}]}]}
            nothing = {"targets": [{"name": "PigTV.app", "files": [{"path": root + "/PigTV/Guide.swift", "coveredLines": 0}]}]}
            for name, rep in (("A", good), ("B", elsewhere), ("C", nothing), ("D", {"failed": True}), ("E", {"targets": []})):
                with open(os.path.join(d, name + ".json"), "w") as f:
                    json.dump(rep, f)
            out = os.path.join(d, "map.json")
            ti.main(["merge", "--platform", "tvos", "--dir", d, "--map", out])
            with open(out) as f:
                m = json.load(f)["platforms"]["tvos"]
            self.assertEqual(m["suites"], {"A": ["PigTV/Guide.swift"], "B": None, "C": None, "D": None, "E": None})

    def test_the_frameworks_coverage_counts_in_the_package_layout(self):
        # Restructure (Codex round 1 high on the gate inputs): after the move the code is in PigKit.framework; its
        # coverage must reach the map under the old keys, and a report without it is unknown. Fails before: only .app
        # targets were read, so the suite touched nothing and was never selected.
        import json, tempfile, subprocess
        with tempfile.TemporaryDirectory() as root:
            os.makedirs(os.path.join(root, "PigKit", "Sources", "PigKit"))
            os.makedirs(os.path.join(root, "PigTV"))
            d = os.path.join(root, "reports")
            os.makedirs(d)
            both = {"targets": [
                {"name": "PigTV.app", "files": [{"path": root + "/PigTV/PigTVMain.swift", "coveredLines": 2}]},
                {"name": "PigKit.framework", "files": [{"path": root + "/PigKit/Sources/PigKit/Sport.swift", "coveredLines": 5},
                                                       {"path": root + "/PigKit/Sources/PigKit/Guide.swift", "coveredLines": 0}]}]}
            app_only = {"targets": [{"name": "PigTV.app", "files": [{"path": root + "/PigTV/PigTVMain.swift", "coveredLines": 2}]}]}
            for name, r in (("SportUITests", both), ("GuideUITests", app_only)):
                with open(os.path.join(d, name + ".json"), "w") as f:
                    json.dump(r, f)
            out = os.path.join(d, "map.json")
            saved = ti.ROOT
            ti.ROOT = root
            try:
                ti.main(["merge", "--platform", "tvos", "--dir", d, "--map", out])
            finally:
                ti.ROOT = saved
            with open(out) as f:
                m = json.load(f)["platforms"]["tvos"]
            self.assertEqual(m["suites"]["SportUITests"], ["PigTV/PigTVMain.swift", "PigTV/Sport.swift"])
            self.assertIsNone(m["suites"]["GuideUITests"])
            self.assertIn("PigTV/Guide.swift", m["files"])



TABLE = {
    "version": 1, "shared": {"PigBase": "", "PigKit": ""}, "areas": ["GuideUI", "SportCore", "SportUI"],
    "suites": {"GuideUITests": {"areas": ["GuideUI", "SportCore"], "asserts": "the Guide, its game marks"},
               "SportUITests": {"areas": ["SportCore", "SportUI"], "asserts": "Sport"},
               "IPadSportUITests": {"areas": ["SportCore", "SportUI"], "asserts": "Sport on the iPad"},
               "SplashUITests": {"areas": [], "asserts": "the splash"}},
    "skips": {"tvos": [], "iphone": [], "ipad": []},
}
MANIFEST = """let areas: [(name: String, uses: [String])] = [
    ("PigBase", []),
    ("SportCore", ["PigBase"]),
    ("SportUI", ["PigBase", "SportCore"]),
    ("GuideUI", ["PigBase", "SportCore"]),
    ("PigKit", ["PigBase", "SportUI", "GuideUI"]),
]
"""


def by_area(raw, table=TABLE, suites=SUITES, **kw):
    name = ti.area_name(table)
    since = kw.pop("since_state", None)
    keys = lambda files: None if files is None else [k for x in map(name, files) for k in ([x] if isinstance(x, str) else x)]
    return ti.plan(keys(raw), ti.area_map(table), suites, since_state=keys(since), **kw)


class AreaTests(unittest.TestCase):
    """The split by area: a change runs the suites that assert that area's behaviour, and anything unclear runs them all."""

    def test_a_screens_change_runs_its_own_suites_only(self):
        r = by_area(["PigKit/Sources/SportUI/SportHomePage.swift"])
        self.assertEqual(r["tvos"]["run"], ["SportUITests"])
        self.assertEqual(r["ipad"]["run"], ["IPadSportUITests"])

    def test_a_crossing_suite_runs_for_each_area_it_asserts(self):
        for f in ("PigKit/Sources/SportCore/SportHomeRules.swift", "PigKit/Sources/SportCore/BrowseModel+SportCore.swift"):
            self.assertEqual(by_area([f])["tvos"]["run"], ["GuideUITests", "SportUITests"], f)

    def test_a_shared_area_or_the_package_or_an_unknown_folder_runs_everything(self):
        for f in ("PigKit/Sources/PigBase/PigFocus.swift", "PigKit/Sources/PigBase/SportModels+PigBase.swift", "PigKit/Sources/PigKit/LibraryView.swift",
                  "PigKit/Sources/NewArea/X.swift", "PigKit/Sources/SportUI/art.json", "PigKit/Package.swift", "PigTV/PigTVMain.swift",
                  "Shared/X.swift", "PigTVTopShelf/ContentProvider.swift", "Tools/test-areas.json", "PigTVUITests/UIFixture.swift",
                  "PigTVTests/Fixtures/x.json", "PigTV.xctestplan"):
            r = by_area([f, "PigKit/Sources/SportUI/SportHomePage.swift"])
            for p in ti.PLATFORMS:
                self.assertEqual(r[p]["mode"], "full", "%s %s" % (p, f))

    def test_two_parts_of_one_file_are_two_areas(self):
        self.assertEqual(by_area(["PigKit/Sources/SportUI/SettingsPad+SportUI.swift"])["tvos"]["run"], ["SportUITests"])
        self.assertEqual(by_area(["PigKit/Sources/GuideUI/SettingsPad+GuideUI.swift"])["tvos"]["run"], ["GuideUITests"])

    def test_a_push_of_several_areas_runs_the_union_and_a_changed_suite(self):
        r = by_area(["PigKit/Sources/GuideUI/GuideView.swift", "PigTVUITests/SportUITests.swift", "docs/x.md", "PigTVTests/A.swift"])
        self.assertEqual(r["tvos"]["run"], ["GuideUITests", "SportUITests"])

    def test_a_suite_the_table_does_not_name_always_runs(self):
        t = dict(TABLE, suites={k: v for k, v in TABLE["suites"].items() if k != "SportUITests"})
        self.assertEqual(by_area(["PigKit/Sources/GuideUI/GuideView.swift"], t)["tvos"]["run"], ["GuideUITests", "SportUITests"])

    def test_the_last_runs_failure_runs_again_and_a_pass_after_a_change_is_not_reused(self):
        change = ["PigKit/Sources/GuideUI/GuideView.swift"]
        state = {"tvos": {"passed": ["GuideUITests"], "failed": ["SportUITests"]}}
        r = by_area(change, state=state, since_state=[])
        self.assertEqual((r["tvos"]["run"], r["tvos"]["reused"]), (["SportUITests"], ["GuideUITests"]))
        self.assertEqual(by_area(change, state=state, since_state=change)["tvos"]["run"], ["GuideUITests", "SportUITests"])
        self.assertEqual(by_area(change, state=state)["tvos"]["mode"], "full", "an unknown change since")
        self.assertEqual(by_area(change, state=state, since_state=["PigKit/Sources/PigBase/X.swift"])["tvos"]["mode"], "full")

    def test_a_table_that_disagrees_with_the_package_is_refused(self):
        self.assertIsNone(ti.areas_problem(TABLE, MANIFEST))
        for bad, why in ((dict(TABLE, version=2), "version"), (dict(TABLE, areas=["SportUI", "GuideUI"]), "SportCore"),
                         (dict(TABLE, areas=TABLE["areas"] + ["Old"]), "Old"), (dict(TABLE, suites=None), "damaged"),
                         (dict(TABLE, suites={"A": {"areas": ["PigBase"]}}), "A names")):
            self.assertIn(why, ti.areas_problem(bad, MANIFEST))
        self.assertIn("SportUI", ti.areas_problem(TABLE, "no list here"))

    def test_the_real_table_names_every_suite_and_every_crossing_has_one(self):
        table, problem = ti.load_areas(ti.DEFAULT_AREAS)
        if not os.path.isdir(os.path.join(ti.ROOT, "PigKit", "Sources", "SportUI")):
            self.skipTest("the package is not split yet")
        self.assertIsNone(problem)
        suites = ti.ui_suites()
        gate = {p: set(ti.platform_suites(p, suites, ti.plan_skipped_suites(suites))) for p in ti.PLATFORMS}
        every = set().union(*gate.values())
        self.assertEqual(sorted(every - set(table["suites"])), [], "name the suite's areas in Tools/test-areas.json")
        self.assertEqual(sorted(set(table["suites"]) - every), [], "no such suite in the gate")
        with open(os.path.join(ti.ROOT, "PigKit", "Package.swift"), encoding="utf-8") as f:
            uses = ti.manifest_areas(f.read())
        for area, used in uses.items():
            for low in set(used) & set(table["areas"]) if area in table["areas"] else ():
                for p in ("tvos", "ipad"):
                    self.assertTrue([s for s in gate[p] if {area, low} <= set(table["suites"][s]["areas"])],
                                    "%s uses %s, and no %s suite asserts both" % (area, low, p))

    def real(self):
        if not os.path.isdir(os.path.join(ti.ROOT, "PigKit", "Sources", "SportUI")):
            self.skipTest("the package is not split yet")
        table, problem = ti.load_areas(ti.DEFAULT_AREAS)
        self.assertIsNone(problem)
        sources = ti.package_sources()
        return table, sources, ti.area_users(sources, table["uses"], table["shared"])

    def test_a_file_used_on_another_areas_screen_runs_that_areas_suites(self):
        sources = {"PigKit/Sources/SportUI/Field.swift": "import PigBase\nextension View {\n    package func pigField() -> some View { self }\n}\n",
                   "PigKit/Sources/SportUI/Card.swift": "struct Card: View {\n    var body: some View { x } // pigThing\n}\n",
                   "PigKit/Sources/SportCore/Low.swift": "let low = pigField\n",
                   "PigKit/Sources/GuideUI/SignIn.swift": "struct SignIn: View {\n    var body: some View { name.pigField() }\n}\n"}
        users = ti.area_users(sources, {"GuideUI": ["SportCore", "SportUI"], "SportUI": ["SportCore"], "SportCore": []})
        self.assertEqual(users["PigKit/Sources/SportUI/Field.swift"], ["GuideUI"], "not SportCore, which cannot import it")
        self.assertEqual(users["PigKit/Sources/SportUI/Card.swift"], [])
        name = ti.area_name(TABLE, users)
        self.assertEqual(ti.plan(name("PigKit/Sources/SportUI/Field.swift"), ti.area_map(TABLE), SUITES)["tvos"]["run"], ["GuideUITests", "SportUITests"])

    def test_a_member_reached_through_a_shared_forward_counts_for_its_owner(self):
        sources = {"PigKit/Sources/SportCore/SportData.swift": "package final class SportData {\n    package func quickRecord() {}\n    package var count = 0\n}\n",
                   "PigKit/Sources/PigBase/Browse.swift": "extension Browse {\n    package func quickRecord() { sport.quickRecord() }\n}\n",
                   "PigKit/Sources/GuideUI/Page.swift": "struct Page { func press() { browse.quickRecord() } }\n",
                   "PigKit/Sources/SportUI/List.swift": "struct List { let n = games.count }\nlet count = 1\n"}
        users = ti.area_users(sources, {"GuideUI": ["PigBase", "SportCore"], "SportUI": ["PigBase", "SportCore"], "PigBase": []}, ["PigBase"])
        self.assertEqual(users["PigKit/Sources/SportCore/SportData.swift"], ["GuideUI"], "a common name alone is no use of it")
        sources["PigKit/Sources/PigBase/BrowseModel.swift"] = "package final class BrowseModel {\n    package var count: Int { sport.count }\n}\n"
        sources["PigKit/Sources/SportUI/List.swift"] += "let n = browse?.count\n"
        users = ti.area_users(sources, {"GuideUI": ["PigBase", "SportCore"], "SportUI": ["PigBase", "SportCore"], "PigBase": []}, ["PigBase"])
        self.assertEqual(users["PigKit/Sources/SportCore/SportData.swift"], ["GuideUI", "SportUI"], "asked of browse, whoever else has the name")

    def test_the_reviews_faults_choose_the_suites_that_assert_them(self):
        """Opus review, 22 Dec 2026: each was skipped while a file counted for its own area only."""
        table, _, users = self.real()
        suites = ti.ui_suites()
        for f, p, wanted in (("SportUI/DetailComponents+SportUI", "tvos", ["SignInUITests", "OfflineUITests"]),
                             ("PlayerUI/SportSkeletonViews+PlayerUI", "tvos", ["SportJourneysUITests", "SportPagesUITests"]),
                             ("PlayerUI/SportSkeletonViews+PlayerUI", "ipad", ["SportTouchSkeletonUITests"]),
                             ("SportUI/ProgrammeMenu+SportUI", "tvos", ["GuideJourneysUITests"]),
                             ("SportUI/ProgrammeMenu+SportUI", "iphone", ["PhoneGuideFilterUITests"]),
                             ("SettingsUI/SettingsView", "iphone", ["ReturnFromBackgroundUITests"])):
            keys = ti.area_name(table, users)("PigKit/Sources/%s.swift" % f)
            r = ti.plan(keys, ti.area_map(table), suites, excluded=ti.plan_skipped_suites(suites))[p]
            self.assertEqual([s for s in wanted if s not in r["run"]], [], "%s on %s" % (f, p))

    def test_a_suite_names_the_area_of_every_identifier_it_looks_for(self):
        """The area whose file gives a control its name, or one that uses that file: a suite that looks for Settings' menu asserts
        Settings. A name given in several areas is satisfied by any of them; shared areas run every suite anyway."""
        table, sources, users = self.real()
        given = {}
        for path, text in sources.items():
            for line in text.splitlines():
                if "dentifier" in line and not line.lstrip().startswith("//"):
                    for word in re.findall(r'"([a-z]\w*(?:\.\w+)+)"', line):
                        given.setdefault(word, set()).update([path.split("/")[2]] + users[path])
        self.assertGreater(len(given), 150)
        missing = []
        for suite, v in ti.ui_suites().items():
            if suite not in table["suites"]:
                continue
            with open(os.path.join(ti.ROOT, v["file"]), encoding="utf-8") as f:
                body = re.split(r"\bclass (\w+): XCTestCase", f.read())
            text = dict(zip(body[1::2], body[2::2])).get(suite, "")
            named = set(table["suites"][suite]["areas"]) | set(table["shared"])
            missing += ["%s: %s is in %s" % (suite, w, " ".join(sorted(given[w]))) for w in sorted(set(re.findall(r'"([a-z]\w*(?:\.\w+)+)"', text)))
                        if w in given and not given[w] & named]
        self.assertEqual(missing, [], "add the area in Tools/test-areas.json")

    def test_a_suite_said_to_skip_a_device_still_can(self):
        table, _, _ = self.real()
        suites = ti.ui_suites()
        for p, skipped in table["skips"].items():
            for s in skipped:
                with open(os.path.join(ti.ROOT, suites[s]["file"]), encoding="utf-8") as f:
                    self.assertRegex(f.read(), r"XCTSkip|func setUp", "%s no longer skips: take it out of skips.%s" % (s, p))

    def test_the_lighter_choice_runs_the_area_the_named_users_of_a_shared_file(self):
        sources = {"PigKit/Sources/PigBase/Look.swift": "package struct Look {\n    package var glow = 1\n}\n",
                   "PigKit/Sources/PigBase/Hidden.swift": "extension Notification {}\n",
                   "PigKit/Sources/SportUI/Card.swift": "let look = Look()\n",
                   "PigKit/Sources/GuideUI/Row.swift": "// Look\nlet row = 1\n"}
        shared_by = ti.direct_users(sources, {"GuideUI": ["PigBase"], "SportUI": ["PigBase"], "PigBase": []}, ["PigBase"])
        self.assertEqual(shared_by, {"PigKit/Sources/PigBase/Look.swift": ["SportUI"]})
        def light(f):
            keys = ti.area_name(TABLE, None, shared_by)(f)
            return ti.plan([keys] if isinstance(keys, str) else keys, ti.area_map(TABLE), SUITES)["tvos"]
        self.assertEqual(light("PigKit/Sources/PigBase/Look.swift")["run"], ["SportUITests"])
        self.assertEqual(light("PigKit/Sources/PigBase/Hidden.swift")["mode"], "full", "nothing names it")
        self.assertEqual(light("PigKit/Sources/PigBase/New.swift")["mode"], "full")
        self.assertEqual(light("docs/x.md")["run"], [], "the smoke tests are test.sh's own")

    def test_the_smoke_tests_are_real_and_every_device_has_a_play_and_a_record_test(self):
        with open(os.path.join(ti.ROOT, "Tools", "test.sh"), encoding="utf-8") as f:
            text = f.read()
        suites = ti.ui_suites()
        for p in ti.PLATFORMS:
            names = re.search(r'(?m)^SMOKE_%s="(.*)"$' % p.upper(), text).group(1).split()
            for suite, test in (n.split("/") for n in names):
                self.assertIn(test, suites[suite]["tests"])
                self.assertIn(ti.PLATFORM_OS[p], suites[suite]["os"])
                self.assertNotIn(suite, ti.never_suites())
            self.assertTrue(any("Play" in n or "LiveTV" in n or "Player" in n for n in names) and any("Record" in n for n in names), p)

    def test_the_light_level_reads_the_plan_its_runner_uses(self):
        suites = ti.ui_suites()
        cloud, full = ti.plan_skipped_suites(suites), ti.plan_skipped_suites(suites, plans={p: ti.PLATFORM_PLAN["tvos"] for p in ti.PLATFORMS})
        self.assertIn("PlayerSlowStartUITests", cloud["iphone"])
        self.assertEqual(full, {p: set() for p in ti.PLATFORMS})
        with open(os.path.join(ti.ROOT, "Tools", "test.sh"), encoding="utf-8") as f:
            self.assertRegex(f.read(), r'"\$TIER" != light \] \|\| IPHONE_PLAN=PigTV')

    def test_what_the_top_shelf_is_built_from_runs_every_suite(self):
        f = "PigKit/Sources/PigShared/TopShelfSnapshot.swift"
        self.assertEqual(ti.area_name(TABLE, None, {f: ["SportUI"]})(f), ti.SHARED + "PigShared")

    def test_a_file_the_suite_list_cannot_place_is_named(self):
        plain = "/// The class that opens Home.\nfinal class AUITests: XCTestCase {\n    override class func setUp() {}\n    func testA() {}\n}\n"
        self.assertEqual(ti.unread_suites([("AUITests.swift", plain), ("Help.swift", "class Marker {}\n")]), [])
        self.assertEqual(ti.unread_suites([("AUITests.swift", plain + 'let s = "a \\"first class seat\\"" // class C\n')]), [], "words, not code")
        for words in ("/* class C\nclass D: AUITests {} */\n", 'let s = """\nclass C: AUITests\n"""\n', 'let u = "http://x"; // " class C\n'):
            self.assertEqual(ti.unread_suites([("AUITests.swift", words + plain)]), [], words)
        for more in ("final class B\n    : XCTestCase {}\n", "final class B: AUITests {}\n", "extension CUITests { func testB() {} }\n",
                     "#if os(tvOS)\nclass B\n    : XCTestCase {}\n#else\nclass B: XCTestCase {}\n#endif\n",
                     "#if os(tvOS)\nclass B: XCTestCase {}\n#else\nclass B: XCTestCase {}\n#endif\n"):
            self.assertEqual(ti.unread_suites([("AUITests.swift", plain + more)]), ["AUITests.swift"], more)
        self.assertEqual(ti.unread_suites([("AUITests.swift", "struct A {}\n")]), ["AUITests.swift"])
        self.assertEqual(ti.unread_suites([("AUITests.swift", plain), ("Help.swift", plain)]), ["AUITests.swift", "Help.swift"], "one name in two files")

    def test_a_suite_named_in_a_comment_is_not_taken_from_its_own_file(self):
        import tempfile
        with tempfile.TemporaryDirectory() as root:
            os.makedirs(os.path.join(root, "PigTVUITests"))
            for name, text in (("AUITests", ""), ("BUITests", "// Moved out: final class AUITests: XCTestCase\nlet s = \"class AUITests: XCTestCase\"\n")):
                with open(os.path.join(root, "PigTVUITests", name + ".swift"), "w", encoding="utf-8") as f:
                    f.write("%sfinal class %s: XCTestCase {\n    func testA() {}\n}\n" % (text, name))
            self.assertEqual({s: v["file"] for s, v in ti.ui_suites(root).items()},
                             {s: "PigTVUITests/%s.swift" % s for s in ("AUITests", "BUITests")})

    def test_a_suite_in_a_folder_is_found_there(self):
        import tempfile
        with tempfile.TemporaryDirectory() as root:
            os.makedirs(os.path.join(root, "PigTVUITests", "Sport"))
            with open(os.path.join(root, "PigTVUITests", "Sport", "NewUITests.swift"), "w", encoding="utf-8") as f:
                f.write("final class NewUITests: XCTestCase {\n    func testA() {}\n}\n")
            self.assertEqual(ti.ui_suites(root)["NewUITests"]["file"], "PigTVUITests/Sport/NewUITests.swift")

    def test_both_choices_run_every_suite_either_names(self):
        a = by_area(["PigKit/Sources/SportUI/SportHomePage.swift"])
        b = by_area(["PigKit/Sources/GuideUI/GuideView.swift"])
        self.assertEqual(ti.both(a, b)["tvos"]["run"], ["GuideUITests", "SportUITests"])
        self.assertEqual(ti.both(a, by_area(["PigKit/Package.swift"]))["tvos"]["mode"], "full")
        self.assertEqual(ti.both(by_area(None), a)["tvos"]["mode"], "full")

    def test_an_area_choice_without_a_tested_base_runs_everything_and_says_so(self):
        import subprocess
        self.real()
        if not os.path.exists(os.path.join(ti.ROOT, ".git")):
            self.skipTest("not a git checkout")  # the Mac's copy of the commit
        for extra in ([], ["--base", "0000000"]):
            out = subprocess.run([sys.executable, os.path.join(ti.ROOT, "Tools", "test-impact.py"), "select", "--areas", *extra],
                                 cwd=ti.ROOT, capture_output=True, text=True, check=True).stdout
            self.assertIn("tvos: full (%s" % ("no usable list of changed files" if extra else "an area selection needs --base"), out)

    def test_a_moved_file_is_a_change_in_both_areas(self):
        import subprocess, tempfile
        with tempfile.TemporaryDirectory() as root:
            run_git = lambda *a: subprocess.run(["git", "-C", root, "-c", "user.name=t", "-c", "user.email=t@t", *a], check=True, capture_output=True)
            os.makedirs(os.path.join(root, "PigKit/Sources/SportUI"))
            os.makedirs(os.path.join(root, "PigKit/Sources/GuideUI"))
            with open(os.path.join(root, "PigKit/Sources/SportUI/Card.swift"), "w") as f:
                f.write("struct Card {}\n" * 30)
            run_git("init", "-q")
            run_git("add", "-A")
            run_git("commit", "-qm", "a")
            run_git("mv", "PigKit/Sources/SportUI/Card.swift", "PigKit/Sources/GuideUI/Card.swift")
            run_git("commit", "-qm", "b")
            saved, ti.ROOT = ti.ROOT, root
            try:
                self.assertEqual(ti.changed_files("HEAD~1", False, name=ti.area_name(TABLE)), ["PigTV/@GuideUI.swift", "PigTV/@SportUI.swift"])
            finally:
                ti.ROOT = saved


if __name__ == "__main__":
    unittest.main()
