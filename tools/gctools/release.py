"""./gc release <slug> <version>: build, zip, sign and publish into the releases folder the website serves.

Before running it:
  1. set "version" (and a higher "build") in apps/<slug>/app.json
  2. write apps/<slug>/releases/<version>.json:
       {"summary": "One line people read first.",
        "ships": [{"requirement": "R-3", "thread": 1, "comment": "C-12", "title": "What shipped", "media": null}],
        "fixes": ["What got fixed"]}

The signing key lives in the login keychain (account "graftandcraft"); only sign_update reads it.
"""
import datetime
import json
import os
import shutil
import subprocess
import tempfile

from . import appcast, apps
from .apps import AppError

DEFAULT_SITE = "http://localhost:3000"
DEFAULT_OUT = os.path.expanduser("~/workspaces/graftandcraft-releases")
KEY_ACCOUNT = "graftandcraft"


def _notes(app, version):
    path = os.path.join(app.dir, "releases", f"{version}.json")
    rel_path = f"apps/{app.slug}/releases/{version}.json"
    if not os.path.isfile(path):
        raise AppError(f"write the release notes first: {rel_path} (summary, ships, fixes)")
    with open(path) as fh:
        notes = json.load(fh)
    if not str(notes.get("summary", "")).strip():
        raise AppError(f"{rel_path} needs a one-line summary")
    for i, ship in enumerate(notes.get("ships", []), 1):
        missing = [k for k in ("requirement", "thread", "title") if not ship.get(k)]
        if missing:
            raise AppError(f"{rel_path}: ships[{i}] needs " + ", ".join(f"'{k}'" for k in missing))
    return notes


def sparkle_signer(root):
    tool = os.path.join(root, "vendor", "sparkle", "bin", "sign_update")

    def sign(zip_path):
        p = subprocess.run([tool, "--account", KEY_ACCOUNT, zip_path], capture_output=True, text=True)
        if p.returncode != 0:
            raise RuntimeError(f"sign_update failed (is the key in the keychain?):\n{p.stderr}")
        return p.stdout.strip()
    return sign


def _default_builder(root, slug, out_dir, site):
    from . import build
    return build.build(root, slug, out_dir=out_dir, site=site)


def release(root, slug, version, out_root=None, site=None, builder=None, signer=None, today=None):
    """Publishes apps/<slug> at `version` and returns the release folder."""
    app = apps.load(root, slug)
    if version != app.version:
        raise AppError(f"app.json says {app.slug} is {app.version}; set \"version\": \"{version}\" "
                       f"and a higher \"build\" in apps/{slug}/app.json first")
    notes = _notes(app, version)
    out = os.path.join(out_root or os.environ.get("GC_RELEASES", DEFAULT_OUT), slug)
    site = (site or os.environ.get("GC_SITE", DEFAULT_SITE)).rstrip("/")
    if os.path.exists(os.path.join(out, version, "release.json")):
        raise AppError(f"{slug} {version} is already published; bump the version")
    newest = appcast.published(out)
    if newest and app.build <= int(newest[0]["build"]):
        raise AppError(f"build {app.build} must be higher than the last published build ({newest[0]['build']})")

    builder = builder or _default_builder
    signer = signer or sparkle_signer(root)
    stage = tempfile.mkdtemp(prefix=f"gc-release-{slug}-")
    try:
        bundle = builder(root, slug, stage, site)
        zip_path = os.path.join(stage, f"{app.executable}-{version}.zip")
        subprocess.run(["ditto", "-c", "-k", "--keepParent", bundle, zip_path], check=True)
        signature = signer(zip_path)  # raises before anything is published

        rel = {"app": slug, "version": version, "build": app.build,
               "date": today or datetime.date.today().isoformat(),
               "summary": notes["summary"], "ships": notes.get("ships", []), "fixes": notes.get("fixes", [])}
        dest = os.path.join(out, version)
        os.makedirs(dest)
        shutil.move(zip_path, os.path.join(dest, os.path.basename(zip_path)))
        appcast.write_release(out, rel, signature)
        appcast.regenerate(out, site, slug, app.name, app.minimum_system)
        return dest
    finally:
        shutil.rmtree(stage, ignore_errors=True)
