import json
import os
import shutil
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def make_repo(apps=()):
    """A throwaway repo with the given apps: [(slug, {app.json overrides})]."""
    root = tempfile.mkdtemp(prefix="gc-test-")
    for slug, extra in apps:
        d = os.path.join(root, "apps", slug)
        os.makedirs(os.path.join(d, "Sources"))
        cfg = {"name": slug.title(), "slug": slug, "bundleId": f"app.graftandcraft.{slug}",
               "minimumSystem": "14.0", "version": "1.0.0", "build": 100}
        cfg.update(extra)
        with open(os.path.join(d, "app.json"), "w") as fh:
            json.dump(cfg, fh)
        open(os.path.join(d, "Sources", "main.swift"), "w").close()
    os.makedirs(os.path.join(root, "keys"))
    with open(os.path.join(root, "keys", "sparkle-ed25519.pub"), "w") as fh:
        fh.write("PUBKEY=\n")
    return root


def rm(path):
    shutil.rmtree(path, ignore_errors=True)
