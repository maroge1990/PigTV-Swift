#!/usr/bin/env python3
"""Tools/snapshot-diff.swift on small made pictures: what a mask may hide, and what it may not.
Run on a Mac: python3 Tools/snapshot_diff_test.py (elsewhere it is skipped: no swiftc with CoreGraphics)."""
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
SIDE = 320


def png(path, boxes):
    """A black picture with white boxes (x, y, side)."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    rows = [bytearray(1 + SIDE * 3) for _ in range(SIDE)]
    for x, y, side in boxes:
        for row in rows[y:y + side]:
            row[1 + x * 3:1 + (x + side) * 3] = b"\xff" * side * 3
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", SIDE, SIDE, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(b"".join(map(bytes, rows)))) + chunk(b"IEND", b""))


# A spinner: one spoke at a time, at one of four places. LABEL is somewhere else.
SPOKES = [(100, 100, 10), (130, 100, 10), (130, 130, 10), (100, 130, 10)]
LABEL = (200, 200, 20)


@unittest.skipUnless(sys.platform == "darwin", "needs a Mac")
class SnapshotDiff(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = tempfile.mkdtemp()
        cls.tool = cls.folder + "/snapshot-diff"
        subprocess.run(["xcrun", "swiftc", "-O", HERE + "/snapshot-diff.swift", "-o", cls.tool], check=True)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.folder)

    def setUp(self):
        self.at = tempfile.mkdtemp(dir=self.folder)

    def take(self, folder, last, earlier=()):
        """A set of one picture; one with `earlier` shots never settled."""
        png("%s/%s/tv-x-dark%s.png" % (self.at, folder, "-unsettled" if earlier else ""), last)
        for n, boxes in enumerate(earlier):
            png("%s/%s/moving/tv-x-dark-moving-%d.png" % (self.at, folder, n + 1), boxes)

    def verdict(self):
        r = subprocess.run([self.tool, "a", "c", "--noise", "b", "--results", "r.tsv"], cwd=self.at, capture_output=True, text=True)
        self.assertIn(r.returncode, (0, 1), r.stdout + r.stderr)
        with open(self.at + "/r.tsv") as f:
            verdict = f.read().split("\t")[0]
        self.assertEqual(verdict == "ok", r.returncode == 0)
        return verdict

    def spinning(self, folder, at=0, also=lambda shot: []):
        shots = [[SPOKES[(at + n) % 4]] + also(n) for n in range(7)]
        self.take(folder, shots[-1], shots[:-1])

    def test_a_spinner_caught_twice_at_the_same_moment_is_still_masked(self):
        self.spinning("a"), self.spinning("b"), self.spinning("c", at=1)
        self.assertEqual(self.verdict(), "ok")

    def test_a_label_beside_a_spinner_is_compared(self):
        self.spinning("a"), self.spinning("b"), self.spinning("c", at=1, also=lambda shot: [LABEL])
        self.assertEqual(self.verdict(), "differs")

    def test_a_label_that_came_late_is_not_masked(self):
        late = lambda shot: [LABEL] if shot > 3 else []
        self.spinning("a", also=late), self.spinning("b", also=late), self.spinning("c", at=1)
        self.assertEqual(self.verdict(), "differs")

    def test_a_spinner_that_is_gone_or_new_is_a_difference(self):
        self.spinning("a"), self.spinning("b"), self.take("c", [])
        self.assertEqual(self.verdict(), "differs")
        self.setUp()
        self.take("a", [SPOKES[2]]), self.take("b", [SPOKES[2]]), self.spinning("c")  # its last shot is the same picture
        self.assertEqual(self.verdict(), "differs")

    def test_movement_outside_the_mask_is_a_difference(self):
        self.spinning("a"), self.spinning("b")
        self.spinning("c", also=lambda shot: [LABEL] if shot in (1, 3) else [])
        self.assertEqual(self.verdict(), "differs")

    def test_a_label_in_one_of_the_two_baselines_only_is_never_masked(self):
        self.take("a", [LABEL]), self.take("b", []), self.take("c", [])
        self.assertEqual(self.verdict(), "differs")
        self.setUp()
        self.spinning("a", also=lambda shot: [LABEL]), self.spinning("b"), self.spinning("c")
        self.assertEqual(self.verdict(), "differs")

    def test_a_still_picture(self):
        for folder in "abc":
            self.take(folder, [LABEL])
        self.assertEqual(self.verdict(), "ok")
        self.take("c", [])
        self.assertEqual(self.verdict(), "differs")


if __name__ == "__main__":
    unittest.main()
