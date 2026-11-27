"""The public repo never carries secrets or build output, and always says how to start."""
import os
import subprocess
import unittest

from tests.helpers import ROOT


def tracked():
    return subprocess.run(["git", "ls-files"], cwd=ROOT, capture_output=True, text=True).stdout.split()


class RepoTests(unittest.TestCase):
    def test_only_the_public_key_is_tracked_under_keys(self):
        self.assertEqual([f for f in tracked() if f.startswith("keys/")], ["keys/sparkle-ed25519.pub"])

    def test_no_private_keys_anywhere(self):
        for f in tracked():
            if f.endswith((".p12", ".pem", ".key", ".priv")):
                self.fail(f"{f} looks like a private key")

    def test_build_output_and_reports_are_ignored(self):
        for path in ("build/OpenClipboard.app", "test-reports/x.md"):
            p = subprocess.run(["git", "check-ignore", "-q", path], cwd=ROOT)
            self.assertEqual(p.returncode, 0, f"{path} should be git-ignored")

    def test_has_a_readme_with_the_bootstrap_steps_and_a_license(self):
        with open(os.path.join(ROOT, "README.md")) as fh:
            readme = fh.read()
        for step in ("git config core.hooksPath .githooks", "./gc new", "./gc build", "./gc release",
                     "tools/setup-signing.sh"):
            self.assertIn(step, readme)
        with open(os.path.join(ROOT, "LICENSE")) as fh:
            self.assertIn("MIT License", fh.read())

    def test_security_policy_names_the_private_reporting_channel(self):
        with open(os.path.join(ROOT, "SECURITY.md")) as fh:
            policy = fh.read()
        self.assertIn("https://github.com/Graft-and-Craft/apps/security/advisories/new", policy)

    def test_no_app_icon_script_writes_into_resources_png(self):
        # Everything in Resources/ is copied into the app, so generated artwork lives in icon/.
        for f in tracked():
            if f.startswith("apps/") and "/Resources/" in f:
                self.assertTrue(f.endswith(".icns"), f)


if __name__ == "__main__":
    unittest.main()
