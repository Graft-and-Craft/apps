"""./gc new <slug> "<Name>": a new app from templates/app, ready to build, self-test and release."""
import json
import os
import re
import shutil

from .apps import SLUG, AppError

TEXT = (".swift", ".json", ".md")


def new(root, slug, name, thread=0, summary=""):
    """Creates apps/<slug>/ from templates/app and returns its folder."""
    if not SLUG.match(slug):
        raise AppError(f"'{slug}' isn't a usable slug: lowercase letters, digits and dashes, starting with a letter")
    name = name.strip()
    executable = re.sub(r"[^A-Za-z0-9]", "", name)
    if not executable or not executable[0].isalpha():
        raise AppError(f"'{name}' isn't a usable app name: it needs to start with a letter")
    dest = os.path.join(root, "apps", slug)
    if os.path.exists(dest):
        raise AppError(f"apps/{slug} already exists")
    values = {
        "NAME": name,
        "SLUG": slug,
        "BUNDLE_ID": f"app.graftandcraft.{slug}",
        "EXECUTABLE": executable,
        "THREAD": str(int(thread)),
        # summary lands inside a JSON string and Markdown, so escape it for JSON once.
        "SUMMARY": json.dumps(summary or f"{name}, a small Mac app made on Graft & Craft.")[1:-1],
    }
    shutil.copytree(os.path.join(root, "templates", "app"), dest)
    for base, _, files in os.walk(dest):
        for f in files:
            if not f.endswith(TEXT):
                continue
            path = os.path.join(base, f)
            with open(path) as fh:
                text = fh.read()
            for key, value in values.items():
                text = text.replace("{{" + key + "}}", value)
            with open(path, "w") as fh:
                fh.write(text)
    return dest
