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
    b.add_argument("--site", help="turn on in-app updates from this site, e.g. http://localhost:3100")
    b.add_argument("--sign", help="signing identity (default: 'Graft & Craft Local' if set up, else ad-hoc)")

    n = sub.add_parser("new", help="start a new app from templates/app")
    n.add_argument("slug", help="lowercase-with-dashes; also the web address: /apps/<slug>")
    n.add_argument("name", help='the name people see, e.g. "Menu Timer"')
    n.add_argument("--thread", type=int, default=0, help="the request thread number on the site")
    n.add_argument("--summary", default="", help="one line for the app page and README")

    r = sub.add_parser("release", help="build, sign and publish a version into the releases folder")
    r.add_argument("slug")
    r.add_argument("version", help="must match app.json; notes come from apps/<slug>/releases/<version>.json")
    r.add_argument("--site", help="where the feed and downloads live (default $GC_SITE or http://localhost:3100)")
    r.add_argument("--out", help="releases folder (default $GC_RELEASES or ~/workspaces/graftandcraft-releases)")

    s = sub.add_parser("screenshot", help="capture the app running on made-up data (--demo) into apps/<slug>/screenshots/")
    s.add_argument("slug")
    s.add_argument("--out", help="where to write the PNG (default apps/<slug>/screenshots/demo.png)")

    args = parser.parse_args(argv)
    try:
        if args.cmd == "test":
            from . import testrun
            return testrun.run(root, args.tier, report=not args.no_report)
        if args.cmd == "new":
            from . import scaffold
            path = scaffold.new(root, args.slug, args.name, thread=args.thread, summary=args.summary)
            print(f"Created {path}\n\nNext:\n  ./gc build {args.slug} --install   # try it\n"
                  f"  edit apps/{args.slug}/Sources/ and add checks to SelfTest.swift\n"
                  f"  ./gc release {args.slug} 1.0.0      # when it's ready")
            return 0
        if args.cmd == "release":
            from . import release
            path = release.release(root, args.slug, args.version, out_root=args.out, site=args.site)
            print(f"Published {args.slug} {args.version} -> {path}")
            return 0
        if args.cmd == "screenshot":
            from . import screenshot
            print(screenshot.screenshot(root, args.slug, out=args.out))
            return 0
        if args.cmd == "build":
            from . import build
            path = build.build(root, args.slug, site=args.site, sign_identity=args.sign, install=args.install)
            print(path)
            return 0
    except (AppError, RuntimeError) as e:
        print(f"gc {args.cmd}: {e}", file=sys.stderr)
        return 1
    return 2
