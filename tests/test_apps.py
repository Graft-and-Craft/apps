import os
import sys
import unittest

from tests.helpers import ROOT, make_repo, rm

sys.path.insert(0, os.path.join(ROOT, "tools"))
from gctools import apps  # noqa: E402


class DiscoveryTests(unittest.TestCase):
    def setUp(self):
        self.root = make_repo([("zeta", {}), ("alpha", {"name": "Alpha Tool"})])

    def tearDown(self):
        rm(self.root)

    def test_finds_every_app_sorted_by_slug(self):
        self.assertEqual([a.slug for a in apps.all_apps(self.root)], ["alpha", "zeta"])

    def test_reads_app_json(self):
        a = apps.load(self.root, "alpha")
        self.assertEqual(a.name, "Alpha Tool")
        self.assertEqual(a.bundle_id, "app.graftandcraft.alpha")
        self.assertEqual((a.version, a.build), ("1.0.0", 100))
        self.assertEqual(a.executable, "AlphaTool")

    def test_unknown_app_is_a_clear_error(self):
        with self.assertRaisesRegex(apps.AppError, "no app 'nope'"):
            apps.load(self.root, "nope")


class ValidationTests(unittest.TestCase):
    def tearDown(self):
        rm(self.root)

    def test_slug_must_match_folder(self):
        self.root = make_repo([("alpha", {"slug": "beta"})])
        with self.assertRaisesRegex(apps.AppError, "slug"):
            apps.load(self.root, "alpha")

    def test_version_must_be_semver(self):
        self.root = make_repo([("alpha", {"version": "1.0"})])
        with self.assertRaisesRegex(apps.AppError, "version"):
            apps.load(self.root, "alpha")

    def test_build_must_be_a_positive_integer(self):
        self.root = make_repo([("alpha", {"build": "7"})])
        with self.assertRaisesRegex(apps.AppError, "build"):
            apps.load(self.root, "alpha")


class InfoPlistTests(unittest.TestCase):
    def setUp(self):
        self.root = make_repo([("alpha", {"name": "Alpha Tool"})])
        self.app = apps.load(self.root, "alpha")

    def tearDown(self):
        rm(self.root)

    def test_identity_and_version(self):
        p = apps.info_plist(self.root, self.app, site=None)
        self.assertEqual(p["CFBundleIdentifier"], "app.graftandcraft.alpha")
        self.assertEqual(p["CFBundleName"], "Alpha Tool")
        self.assertEqual(p["CFBundleExecutable"], "AlphaTool")
        self.assertEqual(p["CFBundleShortVersionString"], "1.0.0")
        self.assertEqual(p["CFBundleVersion"], "100")
        self.assertEqual(p["LSMinimumSystemVersion"], "14.0")

    def test_no_site_means_no_updater(self):
        p = apps.info_plist(self.root, self.app, site=None)
        for key in ("SUFeedURL", "SUPublicEDKey", "GCAppPageURL"):
            self.assertNotIn(key, p)

    def test_site_turns_on_updates_for_this_app(self):
        p = apps.info_plist(self.root, self.app, site="http://localhost:3100")
        self.assertEqual(p["SUFeedURL"], "http://localhost:3100/apps/alpha/appcast.xml")
        self.assertEqual(p["GCAppPageURL"], "http://localhost:3100/apps/alpha")
        self.assertEqual(p["SUPublicEDKey"], "PUBKEY=")
        self.assertTrue(p["SUEnableAutomaticChecks"])
        self.assertFalse(p["SUAutomaticallyUpdate"])

    def test_app_json_can_add_its_own_keys(self):
        rm(self.root)
        self.root = make_repo([("alpha", {"infoPlist": {"LSUIElement": True}})])
        p = apps.info_plist(self.root, apps.load(self.root, "alpha"), site=None)
        self.assertTrue(p["LSUIElement"])


class SwiftcTests(unittest.TestCase):
    def setUp(self):
        self.root = make_repo([("alpha", {})])
        self.app = apps.load(self.root, "alpha")

    def tearDown(self):
        rm(self.root)

    def test_typecheck_includes_craftkit_and_sparkle(self):
        cmd = apps.swiftc_typecheck_cmd(self.root, self.app)
        self.assertIn("-typecheck", cmd)
        self.assertIn(os.path.join(self.root, "vendor", "sparkle"), cmd)
        self.assertTrue(any(c.endswith(os.path.join("apps", "alpha", "Sources", "main.swift")) for c in cmd))
        self.assertTrue(any("craftkit" in c for c in cmd) or not os.path.isdir(os.path.join(self.root, "craftkit")))


if __name__ == "__main__":
    unittest.main()
