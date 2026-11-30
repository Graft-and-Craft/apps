import os
import subprocess
import sys
import unittest

from tests.helpers import ROOT

GC = os.path.join(ROOT, "gc")


def gc(*args):
    return subprocess.run([sys.executable, GC, *args], capture_output=True, text=True)


class CliTests(unittest.TestCase):
    def test_lists_every_command(self):
        out = gc("--help").stdout
        for cmd in ("test", "build", "new", "release", "screenshot"):
            self.assertIn(cmd, out)

    def test_unknown_app_is_a_clear_error_not_a_traceback(self):
        p = gc("build", "no-such-app")
        self.assertNotEqual(p.returncode, 0)
        self.assertIn("no-such-app", p.stderr)
        self.assertNotIn("Traceback", p.stderr)


    def test_screenshot_of_unknown_app_is_a_clear_error(self):
        p = gc("screenshot", "no-such-app")
        self.assertNotEqual(p.returncode, 0)
        self.assertIn("no-such-app", p.stderr)
        self.assertNotIn("Traceback", p.stderr)


if __name__ == "__main__":
    unittest.main()
