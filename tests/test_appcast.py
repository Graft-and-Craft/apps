import json
import os
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

from tests.helpers import ROOT, rm

sys.path.insert(0, os.path.join(ROOT, "tools"))
from gctools import appcast  # noqa: E402

SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


def release(version, build, ships=(), fixes=(), date="2026-11-27"):
    return {"app": "alpha", "version": version, "build": build, "date": date, "summary": f"Release {version}",
            "ships": [{"requirement": f"R-{i}", "thread": 1, "comment": f"C-{i}", "title": t, "media": None}
                      for i, t in enumerate(ships, 1)],
            "fixes": list(fixes)}


class AppcastTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="gc-appcast-")

    def tearDown(self):
        rm(self.dir)

    def publish(self, rel, length=1234):
        appcast.write_release(self.dir, rel, f'sparkle:edSignature="SIG{rel["build"]}==" length="{length}"')

    def feed(self):
        appcast.regenerate(self.dir, site="http://localhost:3100", slug="alpha", name="Alpha", minimum_system="14.0")
        return ET.parse(os.path.join(self.dir, "appcast.xml")).getroot()

    def test_write_release_lays_out_the_folder_contract(self):
        self.publish(release("1.0.0", 100, ships=["Pin clips"]))
        files = sorted(os.listdir(os.path.join(self.dir, "1.0.0")))
        self.assertEqual(files, ["notes.html", "release.json", "signature.txt"])
        with open(os.path.join(self.dir, "1.0.0", "release.json")) as fh:
            self.assertEqual(json.load(fh)["build"], 100)

    def test_items_are_newest_build_first(self):
        self.publish(release("1.0.0", 100))
        self.publish(release("1.2.0", 120))
        self.publish(release("1.1.0", 110))
        items = self.feed().findall("./channel/item")
        self.assertEqual([i.find(f"{SPARKLE}shortVersionString").text for i in items], ["1.2.0", "1.1.0", "1.0.0"])
        self.assertEqual([i.find(f"{SPARKLE}version").text for i in items], ["120", "110", "100"])

    def test_enclosure_points_at_the_site_download_route_with_signature(self):
        self.publish(release("1.0.0", 100), length=4321)
        enc = self.feed().find("./channel/item/enclosure")
        self.assertEqual(enc.get("url"), "http://localhost:3100/download/alpha/1.0.0")
        self.assertEqual(enc.get(f"{SPARKLE}edSignature"), "SIG100==")
        self.assertEqual(enc.get("length"), "4321")

    def test_minimum_system_and_notes(self):
        self.publish(release("1.0.0", 100, ships=["Pin <clips> & more"], fixes=["No more jumps"]))
        item = self.feed().find("./channel/item")
        self.assertEqual(item.find(f"{SPARKLE}minimumSystemVersion").text, "14.0")
        desc = item.find("description").text
        self.assertIn("Pin &lt;clips&gt; &amp; more", desc)
        self.assertIn("from Request #1", desc)
        self.assertIn("No more jumps", desc)

    def test_folders_without_a_signature_are_skipped(self):
        self.publish(release("1.0.0", 100))
        os.makedirs(os.path.join(self.dir, "2.0.0"))
        with open(os.path.join(self.dir, "2.0.0", "release.json"), "w") as fh:
            json.dump(release("2.0.0", 200), fh)
        self.assertEqual(len(self.feed().findall("./channel/item")), 1)

    def test_parse_signature_rejects_garbage(self):
        with self.assertRaises(ValueError):
            appcast.parse_signature("not a signature")


if __name__ == "__main__":
    unittest.main()
