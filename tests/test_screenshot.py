import os
import sys
import unittest

from tests.helpers import ROOT

sys.path.insert(0, os.path.join(ROOT, "tools"))
from gctools import screenshot  # noqa: E402


class DemoCommandTests(unittest.TestCase):
    def test_asks_the_app_to_draw_itself_into_the_file(self):
        self.assertEqual(screenshot.demo_command("/x/OpenClipboard", "/out/demo.png"),
                         ["/x/OpenClipboard", "--demo-shot", "/out/demo.png"])


if __name__ == "__main__":
    unittest.main()
