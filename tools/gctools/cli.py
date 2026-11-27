"""`./gc` subcommands. Each one lives in its own module; this file only parses arguments."""
import argparse


def main(argv, root):
    parser = argparse.ArgumentParser(prog="gc", description="Graft & Craft apps: build, release and scaffold.")
    sub = parser.add_subparsers(dest="cmd", required=True)

    t = sub.add_parser("test", help="run the checks (the git hooks call this)")
    t.add_argument("--tier", choices=["fast", "full"], default="fast")
    t.add_argument("--no-report", action="store_true", help="don't write test-reports/<time>_<tier>.md")

    args = parser.parse_args(argv)
    if args.cmd == "test":
        from . import testrun
        return testrun.run(root, args.tier, report=not args.no_report)
    return 2
