"""./gc screenshot: the app on screen with made-up data, for its page on the site and its README.

    ./gc screenshot openclipboard        -> apps/openclipboard/screenshots/demo.png

Builds a scratch copy (ad-hoc signed, never installed) and runs it with `--demo-shot <file>`:
the app shows its window over made-up data, draws that window into the PNG itself and quits.
No screen capture, so no Screen Recording permission and nothing of the real desktop in the
picture. The app's demo must use made-up data only; see apps/openclipboard/Sources/Demo.swift.
The window opens for about a second on the screen under the mouse.
"""
import os
import shutil
import subprocess
import tempfile

from . import apps, build
from .apps import AppError


def demo_command(exe, out):
    return [exe, "--demo-shot", out]


def screenshot(root, slug, out=None, timeout=30):
    app = apps.load(root, slug)
    out = os.path.abspath(out or os.path.join(app.dir, "screenshots", "demo.png"))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    scratch = tempfile.mkdtemp(prefix=f"gc-shot-{slug}-")
    try:
        bundle = build.build(root, slug, out_dir=scratch, sign_identity="-")
        exe = os.path.join(bundle, "Contents", "MacOS", app.executable)
        if os.path.exists(out):
            os.remove(out)
        try:
            p = subprocess.run(demo_command(exe, out), capture_output=True, text=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            raise AppError(f"{slug} didn't finish its demo shot in {timeout}s: does it handle --demo-shot? "
                           "(see apps/openclipboard/Sources/Demo.swift)")
        if p.returncode != 0 or not os.path.exists(out):
            raise AppError(f"{slug} --demo-shot wrote no picture (exit {p.returncode}): does it have a demo mode? "
                           "(see apps/openclipboard/Sources/Demo.swift)")
        return out
    finally:
        shutil.rmtree(scratch, ignore_errors=True)
