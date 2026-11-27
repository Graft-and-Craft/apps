"""Integration (full tier): ./gc build produces a real, signed, self-testing app."""
import os
import plistlib
import subprocess
import sys
import tempfile
import unittest

from tests.helpers import ROOT, rm

sys.path.insert(0, os.path.join(ROOT, "tools"))
from gctools import build  # noqa: E402


class BuildOpenClipboard(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.out = tempfile.mkdtemp(prefix="gc-build-")
        # ad-hoc signing keeps the test off the keychain
        cls.app = build.build(ROOT, "openclipboard", out_dir=cls.out, site="http://localhost:3100", sign_identity="-")
        with open(os.path.join(cls.app, "Contents", "Info.plist"), "rb") as fh:
            cls.plist = plistlib.load(fh)

    @classmethod
    def tearDownClass(cls):
        rm(cls.out)

    def test_bundle_layout(self):
        self.assertEqual(os.path.basename(self.app), "OpenClipboard.app")
        for rel in ("Contents/MacOS/OpenClipboard", "Contents/Resources/AppIcon.icns",
                    "Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"):
            self.assertTrue(os.path.exists(os.path.join(self.app, rel)), rel)

    def test_info_plist_comes_from_app_json_and_site(self):
        self.assertEqual(self.plist["CFBundleIdentifier"], "app.graftandcraft.openclipboard")
        self.assertEqual(self.plist["CFBundleShortVersionString"], "1.0.0")
        self.assertEqual(self.plist["SUFeedURL"], "http://localhost:3100/apps/openclipboard/appcast.xml")
        self.assertTrue(self.plist["LSUIElement"])
        self.assertIn("GCSourceFingerprint", self.plist)

    def test_signature_is_valid(self):
        p = subprocess.run(["codesign", "--verify", "--deep", "--strict", self.app], capture_output=True, text=True)
        self.assertEqual(p.returncode, 0, p.stderr)

    def test_built_app_passes_its_self_test(self):
        exe = os.path.join(self.app, "Contents", "MacOS", "OpenClipboard")
        p = subprocess.run([exe, "--selftest"], capture_output=True, text=True, timeout=300)
        self.assertEqual(p.returncode, 0, p.stdout[-3000:])
        self.assertIn("ALL PASSED", p.stdout)


class BuildWithoutSite(unittest.TestCase):
    def test_no_site_leaves_updates_off(self):
        out = tempfile.mkdtemp(prefix="gc-build-")
        try:
            app = build.build(ROOT, "openclipboard", out_dir=out, site=None, sign_identity="-")
            with open(os.path.join(app, "Contents", "Info.plist"), "rb") as fh:
                plist = plistlib.load(fh)
            self.assertNotIn("SUFeedURL", plist)
        finally:
            rm(out)


if __name__ == "__main__":
    unittest.main()
