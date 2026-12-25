"""Integration (full tier): ./gc build produces a real, signed, self-testing app."""
import os
import plistlib
import subprocess
import sys
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor

from tests.helpers import ROOT, rm

sys.path.insert(0, os.path.join(ROOT, "tools"))
from gctools import apps, build  # noqa: E402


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


class EveryApp(unittest.TestCase):
    def test_builds_and_passes_its_self_test(self):
        def check(app):
            out = tempfile.mkdtemp(prefix=f"gc-{app.slug}-")
            try:
                bundle = build.build(ROOT, app.slug, out_dir=out, site="http://localhost:3100", sign_identity="-")
                exe = os.path.join(bundle, "Contents", "MacOS", app.executable)
                p = subprocess.run([exe, "--selftest"], capture_output=True, text=True, timeout=300)
                failed = [line for line in p.stdout.splitlines() if line.startswith("FAIL")]
                return app.slug, p.returncode == 0 and "ALL PASSED" in p.stdout, "\n".join(failed) + p.stderr[-1000:]
            finally:
                rm(out)

        others = [a for a in apps.all_apps(ROOT) if a.slug != "openclipboard"]   # has its own class above
        with ThreadPoolExecutor(3) as pool:
            for slug, ok, why in pool.map(check, others):
                with self.subTest(app=slug):
                    self.assertTrue(ok, why)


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
