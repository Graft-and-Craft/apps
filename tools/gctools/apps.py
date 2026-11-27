"""Apps in this repo: apps/<slug>/app.json, and what a build needs from it.

app.json:
  {"name": "OpenClipboard", "slug": "openclipboard", "bundleId": "app.graftandcraft.openclipboard",
   "minimumSystem": "14.0", "version": "1.0.0", "build": 100, "infoPlist": {...extra keys...}}

version is semantic (MAJOR.MINOR.PATCH) and is what people see; build is a whole number that only goes
up, and is what Sparkle compares.
"""
import glob
import json
import os
import re
from dataclasses import dataclass, field

SLUG = re.compile(r"^[a-z][a-z0-9-]{1,38}$")
SEMVER = re.compile(r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$")


class AppError(Exception):
    pass


@dataclass
class App:
    slug: str
    name: str
    bundle_id: str
    minimum_system: str
    version: str
    build: int
    dir: str
    info_plist_extra: dict = field(default_factory=dict)

    @property
    def executable(self):
        """The binary's name: the display name without spaces ("Alpha Tool" -> "AlphaTool")."""
        return re.sub(r"[^A-Za-z0-9]", "", self.name)

    @property
    def sources(self):
        return sorted(glob.glob(os.path.join(self.dir, "Sources", "*.swift")))


def load(root, slug):
    path = os.path.join(root, "apps", slug, "app.json")
    if not os.path.isfile(path):
        raise AppError(f"no app '{slug}' (expected {os.path.relpath(path, root)})")
    with open(path) as fh:
        cfg = json.load(fh)
    if cfg.get("slug") != slug or not SLUG.match(slug):
        raise AppError(f"{slug}: app.json slug must be '{slug}' (lowercase letters, digits, dashes)")
    if not SEMVER.match(str(cfg.get("version", ""))):
        raise AppError(f"{slug}: version must be MAJOR.MINOR.PATCH, got {cfg.get('version')!r}")
    build = cfg.get("build")
    if not isinstance(build, int) or isinstance(build, bool) or build < 1:
        raise AppError(f"{slug}: build must be a positive whole number, got {build!r}")
    for key in ("name", "bundleId", "minimumSystem"):
        if not cfg.get(key):
            raise AppError(f"{slug}: app.json needs '{key}'")
    return App(slug=slug, name=cfg["name"], bundle_id=cfg["bundleId"], minimum_system=cfg["minimumSystem"],
               version=cfg["version"], build=build, dir=os.path.dirname(path),
               info_plist_extra=cfg.get("infoPlist", {}))


def all_apps(root):
    found = sorted(os.path.basename(os.path.dirname(p)) for p in glob.glob(os.path.join(root, "apps", "*", "app.json")))
    return [load(root, slug) for slug in found]


def public_key(root):
    with open(os.path.join(root, "keys", "sparkle-ed25519.pub")) as fh:
        return fh.read().strip()


def info_plist(root, app, site):
    """The app's Info.plist. `site` (e.g. https://graftandcraft.app) turns on in-app updates; None leaves them off."""
    p = {
        "CFBundleIdentifier": app.bundle_id,
        "CFBundleName": app.name,
        "CFBundleDisplayName": app.name,
        "CFBundleExecutable": app.executable,
        "CFBundleIconFile": "AppIcon",
        "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": app.version,
        "CFBundleVersion": str(app.build),
        "LSMinimumSystemVersion": app.minimum_system,
        "NSHighResolutionCapable": True,
        "NSHumanReadableCopyright": "Open source (MIT). Made on Graft & Craft.",
    }
    p.update(app.info_plist_extra)
    if site:
        site = site.rstrip("/")
        p.update({
            "SUFeedURL": f"{site}/apps/{app.slug}/appcast.xml",
            "SUPublicEDKey": public_key(root),
            "GCAppPageURL": f"{site}/apps/{app.slug}",
            "SUEnableAutomaticChecks": True,   # checks daily; installing automatically is the user's toggle
            "SUAutomaticallyUpdate": False,
            "NSAppTransportSecurity": {"NSAllowsLocalNetworking": True},   # local dev serves the feed over http
        })
    return p


def craftkit_sources(root):
    return sorted(glob.glob(os.path.join(root, "craftkit", "Sources", "*.swift")))


def swiftc_typecheck_cmd(root, app):
    return (["swiftc", "-swift-version", "5", "-typecheck", "-F", os.path.join(root, "vendor", "sparkle")]
            + craftkit_sources(root) + app.sources)


def swiftc_build_cmd(root, app, out_binary, optimize=True):
    return (["swiftc", "-swift-version", "5"] + (["-O"] if optimize else [])
            + ["-F", os.path.join(root, "vendor", "sparkle"), "-framework", "Sparkle",
               "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]
            + craftkit_sources(root) + app.sources + ["-o", out_binary])
