import json
import os
import shutil
import sys
import unittest

from tests.helpers import ROOT, make_repo, rm

sys.path.insert(0, os.path.join(ROOT, "tools"))
from gctools import apps, scaffold  # noqa: E402


class ScaffoldTests(unittest.TestCase):
    def setUp(self):
        self.root = make_repo()
        shutil.copytree(os.path.join(ROOT, "templates"), os.path.join(self.root, "templates"))

    def tearDown(self):
        rm(self.root)

    def test_new_app_loads_with_the_expected_config(self):
        scaffold.new(self.root, "menu-timer", "Menu Timer", thread=7)
        app = apps.load(self.root, "menu-timer")
        self.assertEqual(app.name, "Menu Timer")
        self.assertEqual(app.bundle_id, "app.graftandcraft.menu-timer")
        self.assertEqual(app.executable, "MenuTimer")
        self.assertEqual((app.version, app.build), ("1.0.0", 100))
        with open(os.path.join(app.dir, "app.json")) as fh:
            self.assertEqual(json.load(fh)["thread"], 7)

    def test_every_placeholder_is_filled(self):
        scaffold.new(self.root, "menu-timer", "Menu Timer")
        d = os.path.join(self.root, "apps", "menu-timer")
        for base, _, files in os.walk(d):
            for f in files:
                path = os.path.join(base, f)
                if f.endswith((".swift", ".json", ".md")):
                    with open(path) as fh:
                        text = fh.read()
                    self.assertNotIn("{{", text, path)

    def test_has_sources_self_test_icon_and_releases_folder(self):
        scaffold.new(self.root, "menu-timer", "Menu Timer")
        d = os.path.join(self.root, "apps", "menu-timer")
        for rel in ("Sources/main.swift", "Sources/SelfTest.swift", "Resources/AppIcon.icns",
                    "releases/.gitkeep", "README.md"):
            self.assertTrue(os.path.exists(os.path.join(d, rel)), rel)

    def test_refuses_an_existing_app(self):
        scaffold.new(self.root, "menu-timer", "Menu Timer")
        with self.assertRaises(apps.AppError):
            scaffold.new(self.root, "menu-timer", "Menu Timer")

    def test_refuses_a_bad_slug(self):
        for bad in ("Menu", "menu timer", "1menu", "m", "menu_timer"):
            with self.assertRaises(apps.AppError, msg=bad):
                scaffold.new(self.root, bad, "Menu")
        self.assertFalse(os.path.exists(os.path.join(self.root, "apps")) and os.listdir(os.path.join(self.root, "apps")))

    def test_refuses_a_name_without_letters(self):
        with self.assertRaises(apps.AppError):
            scaffold.new(self.root, "menu-timer", "   ")


if __name__ == "__main__":
    unittest.main()
