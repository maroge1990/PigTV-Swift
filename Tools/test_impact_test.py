#!/usr/bin/env python3
"""Tests for Tools/test-impact.py (python3 Tools/test_impact_test.py; the fast tier runs them)."""
import importlib.util
import os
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
        self.assertTrue(ti.project_change_is_harmless("+\t\tAB12 /* New.swift in Sources */ = {isa = PBXBuildFile; };"))
        self.assertFalse(ti.project_change_is_harmless("+\t\tSWIFT_VERSION = 6.0;"))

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

    def test_a_new_app_file_alone_runs_everything_but_beside_a_mapped_change_follows_it(self):
        self.assertEqual(run(["PigTV/New.swift"])["tvos"]["mode"], "full")
        r = run(["PigTV/New.swift", "PigTV/Guide.swift"])
        self.assertEqual(r["tvos"]["run"], ["GuideUITests"])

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

    def test_the_real_suites_parse_by_platform(self):
        s = ti.ui_suites()
        self.assertEqual(s["SportFrontUITests"]["os"], {"tvOS"})
        self.assertEqual(s["PadPlayerShotsUITests"]["os"], {"iOS"})
        self.assertEqual(s["IPadSettingsSportPopUpsUITests"]["os"], {"tvOS", "iOS"})
        self.assertEqual(s["SettingsSportPopUpsUITests"]["os"], {"tvOS"})

    def test_relative_paths_come_only_from_the_run_root(self):
        self.assertEqual(ti._relative("/r/src/PigTV/Guide.swift", "/r/src"), "PigTV/Guide.swift")
        self.assertIsNone(ti._relative("/elsewhere/PigTV/Guide.swift", "/r/src"))
        self.assertIsNone(ti._relative("/r/src/PigTVTests/X.swift", "/r/src"))


if __name__ == "__main__":
    unittest.main()
