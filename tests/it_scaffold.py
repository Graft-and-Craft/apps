"""Integration (full tier): a freshly scaffolded app builds and passes its own self-test."""
import os
import subprocess
import sys
import tempfile
import unittest

from tests.helpers import ROOT, rm

sys.path.insert(0, os.path.join(ROOT, "tools"))
from gctools import build, scaffold  # noqa: E402


class ScaffoldedAppBuilds(unittest.TestCase):
    def test_new_app_builds_and_self_tests(self):
        root = tempfile.mkdtemp(prefix="gc-scaffold-")
        try:
            for shared in ("templates", "craftkit", "vendor", "keys"):
                os.symlink(os.path.join(ROOT, shared), os.path.join(root, shared))
            scaffold.new(root, "menu-timer", "Menu Timer")
            app = build.build(root, "menu-timer", out_dir=os.path.join(root, "out"),
                              site="http://localhost:3000", sign_identity="-")
            exe = os.path.join(app, "Contents", "MacOS", "MenuTimer")
            p = subprocess.run([exe, "--selftest"], capture_output=True, text=True, timeout=120)
            self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
            self.assertIn("ALL PASSED", p.stdout)
        finally:
            rm(root)


if __name__ == "__main__":
    unittest.main()
