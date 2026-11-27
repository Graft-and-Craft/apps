import os
import sys
import unittest

from tests.helpers import ROOT, make_repo, rm

sys.path.insert(0, os.path.join(ROOT, "tools"))
from gctools import apps, build  # noqa: E402


class FingerprintTests(unittest.TestCase):
    def setUp(self):
        self.root = make_repo([("alpha", {})])
        self.app = apps.load(self.root, "alpha")

    def tearDown(self):
        rm(self.root)

    def test_stable_for_the_same_inputs(self):
        self.assertEqual(build.fingerprint(self.root, self.app), build.fingerprint(self.root, self.app))

    def test_changes_when_a_source_changes(self):
        before = build.fingerprint(self.root, self.app)
        with open(os.path.join(self.app.dir, "Sources", "main.swift"), "w") as fh:
            fh.write("// changed\n")
        self.assertNotEqual(before, build.fingerprint(self.root, self.app))

    def test_changes_when_app_json_changes(self):
        before = build.fingerprint(self.root, self.app)
        with open(os.path.join(self.app.dir, "app.json"), "a") as fh:
            fh.write(" ")
        self.assertNotEqual(before, build.fingerprint(self.root, self.app))

    def test_is_16_hex_chars(self):
        fp = build.fingerprint(self.root, self.app)
        self.assertRegex(fp, r"^[0-9a-f]{16}$")


if __name__ == "__main__":
    unittest.main()
