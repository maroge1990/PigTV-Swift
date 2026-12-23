#!/usr/bin/env python3
"""Tools/snapshot-select.py: which screens a change is photographed on. Run: python3 Tools/snapshot_select_test.py"""
import importlib.util
import json
import os
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))


def load(name):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), os.path.join(HERE, name + ".py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


select = load("snapshot-select")
impact = select.load_impact()
AREAS = {"areas": ["GuideUI", "SportUI", "SettingsUI"], "shared": {"PigBase": ""}}
TABLE = {"version": 1, "key": ["front"], "screens": {"front": ["SportUI"], "guide": ["GuideUI"], "settings": ["SettingsUI"]}}
SCREENS = ["front", "guide", "settings"]


def choose(changed, ok=True, screens=SCREENS, table=TABLE, users=None):
    return select.choose(changed, ok, screens, table, AREAS, impact.area_name(AREAS, users), impact)[0]


class Choice(unittest.TestCase):
    def test_a_change_in_one_area_takes_its_screens_and_the_key_ones(self):
        self.assertEqual(choose(["PigKit/Sources/GuideUI/X.swift"]), "front,guide")

    def test_a_file_another_area_uses_takes_that_areas_screens_too(self):
        path = "PigKit/Sources/GuideUI/X.swift"
        self.assertEqual(choose([path], users={path: ["SettingsUI"]}), "front,guide,settings")

    def test_shared_code_assets_fixtures_and_the_suite_itself_take_everything(self):
        for path in ("PigKit/Sources/PigBase/X.swift", "PigKit/Sources/PigShared/X.swift", "PigKit/Sources/New/X.swift", "PigKit/Package.swift",
                     "PigTV/Assets.xcassets/a/Contents.json", "PigTVTests/Fixtures/sport-front-0381.json", "AppConfiguration.plist",
                     "Tools/snapshot-clock.c", "Tools/snapshots.sh", "Tools/snapshot-areas.json", "PigTV.xctestplan", "PigTV.xcodeproj/xcshareddata/xcschemes/PigTV.xcscheme", "Something/else.txt"):
            self.assertEqual(choose(["PigKit/Sources/GuideUI/X.swift", path]), "*", path)
        self.assertEqual(choose([select.SUITE_FILE]), "front,guide,settings")

    def test_what_no_picture_shows_takes_nothing(self):
        self.assertEqual(choose(["docs/a.md", "PigTVTests/ATests.swift", "PigTVUITests/SportHomeUITests.swift", "Tools/mac-gate.sh",
                                 "XcodeCloud.xctestplan", "PigTV.xcodeproj/project.pbxproj"]), "-")
        self.assertEqual(choose([]), "-")

    def test_what_cannot_be_judged_takes_everything(self):
        self.assertEqual(choose(None), "*")
        self.assertEqual(choose(["PigTV.xcodeproj/project.pbxproj"], ok=False), "*")
        self.assertEqual(choose(["PigKit/Sources/GuideUI/X.swift"], screens=[]), "*")
        self.assertEqual(choose(["PigKit/Sources/GuideUI/X.swift"], table=dict(TABLE, screens={"front": ["Gone"]})), "*")

    def test_a_screen_the_table_does_not_name_is_taken_with_any_change(self):
        self.assertEqual(choose(["PigKit/Sources/GuideUI/X.swift"], screens=SCREENS + ["new"]), "front,guide,new")
        self.assertEqual(choose(["docs/a.md"], screens=SCREENS + ["new"]), "-")


class Table(unittest.TestCase):
    def test_the_table_names_every_screen_of_the_suite_and_the_packages_areas(self):
        with open(os.path.join(HERE, "snapshot-areas.json"), encoding="utf-8") as f:
            table = json.load(f)
        with open(os.path.join(HERE, "..", select.SUITE_FILE), encoding="utf-8") as f:
            screens = select.screens_in(f.read())
        self.assertGreater(len(screens), 30)
        self.assertEqual(set(table["screens"]), set(screens))
        self.assertLessEqual(set(table["key"]), set(screens))
        areas, problem = impact.load_areas(impact.DEFAULT_AREAS)
        self.assertIsNone(problem)
        self.assertLessEqual(set(a for v in table["screens"].values() for a in v), set(areas["areas"]))


if __name__ == "__main__":
    unittest.main()
