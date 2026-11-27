"""./gc build: compile an app with the Command Line Tools (no Xcode), embed Sparkle, sign, optionally install.

    ./gc build openclipboard                    build into build/ (no updates)
    ./gc build openclipboard --install          build, quit the running copy, install to ~/Applications, open
    ./gc build openclipboard --site URL         turn on in-app updates from URL (release builds)
"""
import glob
import hashlib
import os
import plistlib
import shutil
import subprocess
import tempfile
import time

from . import apps

CERT = "Graft & Craft Local"


def fingerprint(root, app):
    """Short hash of everything that goes into the app: its sources, app.json, resources, and CraftKit."""
    files = sorted(set(
        app.sources
        + [os.path.join(app.dir, "app.json")]
        + glob.glob(os.path.join(app.dir, "Resources", "*"))
        + apps.craftkit_sources(root)
        + glob.glob(os.path.join(root, "vendor", "sparkle", "VERSION"))))
    h = hashlib.sha256()
    for f in files:
        h.update(os.path.relpath(f, root).encode())
        with open(f, "rb") as fh:
            h.update(hashlib.sha256(fh.read()).digest())
    return h.hexdigest()[:16]


def default_identity(root):
    """The shared local certificate if it exists (made by tools/setup-signing.sh), else ad-hoc."""
    if os.environ.get("GC_SIGN"):
        return os.environ["GC_SIGN"]
    found = subprocess.run(["security", "find-certificate", "-c", CERT], capture_output=True).returncode == 0
    return CERT if found else "-"


def _run(cmd, **kw):
    p = subprocess.run(cmd, capture_output=True, text=True, **kw)
    if p.returncode != 0:
        raise RuntimeError(f"{' '.join(cmd[:3])}… failed:\n{p.stderr[-3000:]}")
    return p


def build(root, slug, out_dir=None, site=None, sign_identity=None, install=False):
    """Builds apps/<slug> and returns the path of the .app."""
    app = apps.load(root, slug)
    out_dir = out_dir or os.path.join(root, "build")
    identity = sign_identity or default_identity(root)
    stage = tempfile.mkdtemp(prefix=f"gc-{slug}-")
    try:
        bundle = os.path.join(stage, f"{app.name}.app")
        contents = os.path.join(bundle, "Contents")
        for d in ("MacOS", "Frameworks", "Resources"):
            os.makedirs(os.path.join(contents, d))
        _run(apps.swiftc_build_cmd(root, app, os.path.join(contents, "MacOS", app.executable)))
        _run(["ditto", os.path.join(root, "vendor", "sparkle", "Sparkle.framework"),
              os.path.join(contents, "Frameworks", "Sparkle.framework")])
        plist = apps.info_plist(root, app, site)
        plist["GCSourceFingerprint"] = fingerprint(root, app)
        with open(os.path.join(contents, "Info.plist"), "wb") as fh:
            plistlib.dump(plist, fh)
        for f in glob.glob(os.path.join(app.dir, "Resources", "*")):
            shutil.copy(f, os.path.join(contents, "Resources"))
        # Sparkle (and the helpers inside it) is signed with the same identity before the app.
        _run(["codesign", "--force", "--deep", "--sign", identity, os.path.join(contents, "Frameworks", "Sparkle.framework")])
        _run(["codesign", "--force", "--sign", identity, "--identifier", app.bundle_id, bundle])

        os.makedirs(out_dir, exist_ok=True)
        final = os.path.join(out_dir, os.path.basename(bundle))
        shutil.rmtree(final, ignore_errors=True)
        shutil.move(bundle, final)
    finally:
        shutil.rmtree(stage, ignore_errors=True)
    if install:
        final = _install(app, final)
    return final


def _install(app, built):
    """Quit the running copy, replace ~/Applications/<Name>.app, open it."""
    dest = os.path.expanduser(f"~/Applications/{app.name}.app")
    subprocess.run(["pkill", "-x", app.executable], capture_output=True)
    for _ in range(50):
        if subprocess.run(["pgrep", "-x", app.executable], capture_output=True).returncode != 0:
            break
        time.sleep(0.1)
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    shutil.rmtree(dest, ignore_errors=True)
    shutil.move(built, dest)
    subprocess.run(["open", dest])
    return dest
