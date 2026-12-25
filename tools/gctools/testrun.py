"""Tiered test runner.

fast (pre-commit, seconds):  tooling unit tests, plus a typecheck of every app.
full (pre-push, minutes):    fast, plus integration tests that build every app, run its --selftest,
                             and build a freshly scaffolded app.

Writes test-reports/<YYYY-MM-DD_HH-MM-SS>_<tier>.md (git-ignored) and exits non-zero on any failure.
"""
import datetime
import io
import os
import subprocess
import sys
import time
import unittest
from concurrent.futures import ThreadPoolExecutor


def _unit(root, pattern):
    loader = unittest.TestLoader()
    suite = loader.discover(os.path.join(root, "tests"), pattern=pattern, top_level_dir=root)
    stream = io.StringIO()
    result = unittest.TextTestRunner(stream=stream, verbosity=2).run(suite)
    return result.wasSuccessful(), stream.getvalue(), result.testsRun


def _typecheck_apps(root):
    from . import apps
    lines, ok = [], True

    def check(app):
        return app, subprocess.run(apps.swiftc_typecheck_cmd(root, app), cwd=root, capture_output=True, text=True)

    # Four at a time: one after another, a dozen apps take minutes.
    with ThreadPoolExecutor(4) as pool:
        checked = list(pool.map(check, apps.all_apps(root)))
    for app, p in checked:
        good = p.returncode == 0
        ok &= good
        lines.append(f"{'PASS' if good else 'FAIL'}  typecheck {app.slug}" + ("" if good else "\n" + p.stderr[-2000:]))
    return ok, "\n".join(lines), len(lines)


def run(root, tier, report=True):
    started = time.time()
    steps = [("tooling unit tests", lambda: _unit(root, "test_*.py")),
             ("typecheck every app", lambda: _typecheck_apps(root))]
    if tier == "full":
        steps.append(("integration: build, self-test, scaffold", lambda: _unit(root, "it_*.py")))
    results = []
    for name, fn in steps:
        t0 = time.time()
        ok, log, count = fn()
        results.append((name, ok, count, time.time() - t0, log))
        print(f"{'PASS' if ok else 'FAIL'}  {name} ({count} checks, {time.time() - t0:.1f}s)", flush=True)
        if not ok:
            print(log, file=sys.stderr)
    all_ok = all(r[1] for r in results)
    if report:
        os.makedirs(os.path.join(root, "test-reports"), exist_ok=True)
        stamp = datetime.datetime.now().strftime("%Y-%m-%d_%H-%M-%S")
        path = os.path.join(root, "test-reports", f"{stamp}_{tier}.md")
        with open(path, "w") as fh:
            fh.write(f"# {tier} tier: {'PASS' if all_ok else 'FAIL'} ({time.time() - started:.1f}s)\n\n")
            fh.write("| Step | Result | Checks | Time |\n|---|---|---|---|\n")
            for name, ok, count, secs, _ in results:
                fh.write(f"| {name} | {'PASS' if ok else 'FAIL'} | {count} | {secs:.1f}s |\n")
            for name, ok, _, _, log in results:
                if not ok:
                    fh.write(f"\n## Why {name} failed\n\n```\n{log[-6000:]}\n```\n")
        print(f"report: {os.path.relpath(path, root)}")
    return 0 if all_ok else 1
