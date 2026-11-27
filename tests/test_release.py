import json
import os
import sys
import unittest
import xml.etree.ElementTree as ET

from tests.helpers import make_repo, rm, ROOT

sys.path.insert(0, os.path.join(ROOT, "tools"))
from gctools import apps, release  # noqa: E402


def fake_builder(root, slug, out_dir, site):
    app = os.path.join(out_dir, "Alpha.app", "Contents", "MacOS")
    os.makedirs(app)
    with open(os.path.join(app, "Alpha"), "w") as fh:
        fh.write(f"built for {site}")
    return os.path.dirname(os.path.dirname(app))


def fake_signer(zip_path):
    return f'sparkle:edSignature="SIG==" length="{os.path.getsize(zip_path)}"'


NOTES = {"summary": "First release.", "fixes": [],
         "ships": [{"requirement": "R-1", "thread": 1, "comment": "C-1", "title": "Pin clips", "media": None}]}


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.root = make_repo([("alpha", {})])
        self.out = os.path.join(self.root, "published")
        self.notes(NOTES)

    def tearDown(self):
        rm(self.root)

    def notes(self, data, version="1.0.0"):
        d = os.path.join(self.root, "apps", "alpha", "releases")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, f"{version}.json"), "w") as fh:
            json.dump(data, fh)

    def bump(self, version, build):
        p = os.path.join(self.root, "apps", "alpha", "app.json")
        with open(p) as fh:
            cfg = json.load(fh)
        cfg.update(version=version, build=build)
        with open(p, "w") as fh:
            json.dump(cfg, fh)

    def run_release(self, version="1.0.0"):
        return release.release(self.root, "alpha", version, out_root=self.out, site="http://localhost:3100",
                               builder=fake_builder, signer=fake_signer, today="2026-11-27")

    def test_writes_the_folder_contract_and_the_feed(self):
        self.run_release()
        d = os.path.join(self.out, "alpha", "1.0.0")
        self.assertEqual(sorted(os.listdir(d)), ["Alpha-1.0.0.zip", "notes.html", "release.json", "signature.txt"])
        with open(os.path.join(d, "release.json")) as fh:
            rel = json.load(fh)
        self.assertEqual((rel["app"], rel["version"], rel["build"], rel["date"]), ("alpha", "1.0.0", 100, "2026-11-27"))
        self.assertEqual(rel["ships"][0]["title"], "Pin clips")
        feed = ET.parse(os.path.join(self.out, "alpha", "appcast.xml")).getroot()
        self.assertEqual(len(feed.findall("./channel/item")), 1)

    def test_default_site_is_the_local_website_on_3100(self):
        os.environ.pop("GC_SITE", None)
        release.release(self.root, "alpha", "1.0.0", out_root=self.out, builder=fake_builder,
                        signer=fake_signer, today="2026-11-27")
        feed = ET.parse(os.path.join(self.out, "alpha", "appcast.xml")).getroot()
        self.assertEqual(feed.find("./channel/item/enclosure").get("url"),
                         "http://localhost:3100/download/alpha/1.0.0")

    def test_version_must_match_app_json(self):
        with self.assertRaisesRegex(apps.AppError, "app.json"):
            self.run_release("1.1.0")

    def test_refuses_to_publish_the_same_version_twice(self):
        self.run_release()
        with self.assertRaisesRegex(apps.AppError, "already"):
            self.run_release()

    def test_build_number_must_go_up(self):
        self.run_release()
        self.bump("1.1.0", 100)
        self.notes(NOTES, "1.1.0")
        with self.assertRaisesRegex(apps.AppError, "build"):
            self.run_release("1.1.0")
        self.bump("1.1.0", 110)
        self.run_release("1.1.0")
        feed = ET.parse(os.path.join(self.out, "alpha", "appcast.xml")).getroot()
        self.assertEqual(len(feed.findall("./channel/item")), 2)

    def test_needs_release_notes(self):
        os.remove(os.path.join(self.root, "apps", "alpha", "releases", "1.0.0.json"))
        with self.assertRaisesRegex(apps.AppError, "releases/1.0.0.json"):
            self.run_release()

    def test_notes_need_a_summary_and_complete_ships(self):
        self.notes({"summary": "", "ships": [], "fixes": []})
        with self.assertRaisesRegex(apps.AppError, "summary"):
            self.run_release()
        self.notes({"summary": "x", "ships": [{"title": "No thread"}], "fixes": []})
        with self.assertRaisesRegex(apps.AppError, "thread"):
            self.run_release()

    def test_a_failed_sign_leaves_nothing_published(self):
        def broken(zip_path):
            raise RuntimeError("no key")
        with self.assertRaises(RuntimeError):
            release.release(self.root, "alpha", "1.0.0", out_root=self.out, site="http://localhost:3100",
                            builder=fake_builder, signer=broken, today="2026-11-27")
        self.assertFalse(os.path.exists(os.path.join(self.out, "alpha", "1.0.0")))


if __name__ == "__main__":
    unittest.main()
