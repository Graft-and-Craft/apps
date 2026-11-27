"""`./gc` subcommands. Each one lives in its own module; this file only parses arguments."""
import argparse
import sys

from .apps import AppError


def main(argv, root):
    parser = argparse.ArgumentParser(prog="gc", description="Graft & Craft apps: build, release and scaffold.")
    sub = parser.add_subparsers(dest="cmd", required=True)

    t = sub.add_parser("test", help="run the checks (the git hooks call this)")
    t.add_argument("--tier", choices=["fast", "full"], default="fast")
    t.add_argument("--no-report", action="store_true", help="don't write test-reports/<time>_<tier>.md")

    b = sub.add_parser("build", help="build apps/<slug> into build/ (signed, with Sparkle inside)")
    b.add_argument("slug")
    b.add_argument("--install", action="store_true", help="quit the running copy, install to ~/Applications, open it")
    b.add_argument("--site", help="turn on in-app updates from this site, e.g. http://localhost:3000")
    b.add_argument("--sign", help="signing identity (default: 'Graft & Craft Local' if set up, else ad-hoc)")

    args = parser.parse_args(argv)
    try:
        if args.cmd == "test":
            from . import testrun
            return testrun.run(root, args.tier, report=not args.no_report)
        if args.cmd == "build":
            from . import build
            path = build.build(root, args.slug, site=args.site, sign_identity=args.sign, install=args.install)
            print(path)
            return 0
    except (AppError, RuntimeError) as e:
        print(f"gc {args.cmd}: {e}", file=sys.stderr)
        return 1
    return 2
