#!/usr/bin/env python3
import sys
sys.dont_write_bytecode = True
"""Tests for Tools/move-check.py (python3 Tools/move_check_test.py), on a made-up repository."""
import os
import subprocess
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
BODY = "".join("let line%d = %d\n" % (i, i) for i in range(40))


def sh(cwd, *args):
    subprocess.run(args, cwd=cwd, check=True, capture_output=True)


class MoveCheckTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.repo = self.tmp.name
        sh(self.repo, "git", "init", "-q")
        sh(self.repo, "git", "config", "user.email", "t@example.com")
        sh(self.repo, "git", "config", "user.name", "t")
        os.makedirs(os.path.join(self.repo, "PigTV"))
        os.makedirs(os.path.join(self.repo, "Tools"))
        self.write("PigTV/A.swift", "import SwiftUI\n" + BODY)
        self.write("PigTV/B.swift", "import SwiftUI\n" + BODY.replace("line", "item"))
        sh(self.repo, "git", "add", "-A")
        sh(self.repo, "git", "commit", "-qm", "base")
        self.base = subprocess.run(["git", "rev-parse", "HEAD"], cwd=self.repo, capture_output=True, text=True).stdout.strip()
        os.makedirs(os.path.join(self.repo, "PigKit/Sources/PigKit"))

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, path, text):
        with open(os.path.join(self.repo, path), "w") as f:
            f.write(text)

    def run_check(self):
        sh(self.repo, "git", "add", "-A")
        sh(self.repo, "git", "commit", "-qm", "move")
        env = dict(os.environ, PIGTV_MOVE_CHECK_ROOT=self.repo)
        return subprocess.run([sys.executable, os.path.join(HERE, "move-check.py"), self.base], env=env,
                              capture_output=True, text=True)

    def test_pure_renames_and_import_edits_pass(self):
        sh(self.repo, "git", "mv", "PigTV/A.swift", "PigKit/Sources/PigKit/A.swift")
        sh(self.repo, "git", "mv", "PigTV/B.swift", "PigKit/Sources/PigKit/B.swift")
        self.write("PigKit/Sources/PigKit/B.swift", "import SwiftUI\nimport PigShared\n" + BODY.replace("line", "item"))
        r = self.run_check()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_a_body_edit_in_a_moved_file_fails(self):
        sh(self.repo, "git", "mv", "PigTV/A.swift", "PigKit/Sources/PigKit/A.swift")
        self.write("PigKit/Sources/PigKit/A.swift", "import SwiftUI\n" + BODY.replace("let line3 = 3", "let line3 = 4"))
        r = self.run_check()
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("beyond imports", r.stdout)

    def test_an_added_file_fails_unless_allowlisted(self):
        self.write("PigTV/Main.swift", "@main enum Main {}\n")
        r = self.run_check()
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("PigTV/Main.swift: added, not in the allowlist", r.stdout)
        self.write("Tools/move-allowlist.txt", "PigTV/Main.swift  the entry point\nTools/move-allowlist.txt  the list\n")
        r = self.run_check()
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_a_deleted_file_fails(self):
        os.remove(os.path.join(self.repo, "PigTV/B.swift"))
        r = self.run_check()
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("deleted", r.stdout)


if __name__ == "__main__":
    unittest.main()
