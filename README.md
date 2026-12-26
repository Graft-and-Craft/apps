# Graft & Craft apps

Small, free, open-source Mac apps, each one built for a problem people have written about. A new one
starts as a request on [graftandcraft.app](https://graftandcraft.app): people like it, add the features it
should have, and the app gets built here.

| App | What it does |
|---|---|
| [OpenClipboard](apps/openclipboard) | Remembers your last 100 copies. Press ⌃⌘Z to paste any of them. |
| [Eject It](apps/eject-it) | Shows what's keeping a disk busy. Quit that program, then eject the disk. |
| [PagePile](apps/pagepile) | Combines pictures and PDFs into one PDF. Drop them, put them in order, save. |
| [WhatsBusy](apps/whatsbusy) | Shows what's keeping your Mac busy. Each program is explained in plain words. |
| [PortList](apps/portlist) | Shows which app is using each port. Open it, copy its address or stop it. |
| [HiddenSwitches](apps/hiddenswitches) | Mac settings that need Terminal, as switches. Off puts back what you had. |
| [KeepMic](apps/keepmic) | Keeps your microphone when AirPods connect. The AirPods then keep their full sound. |
| [DiffDrop](apps/diffdrop) | Shows what changed between two files. Works for folders, PDF and Word files too. |
| [NextPic](apps/nextpic) | Shows the next picture with the arrow keys. Open one, and see the whole folder. |
| [CleanZip](apps/cleanzip) | Makes zips without the extra Mac files. Clears them off USB sticks too. |
| [SpaceBack](apps/spaceback) | Shows what's filling your Mac. Moves what's safe to clear to the Trash. |

![OpenClipboard's strip of recent copies: a link, code, a message, a colour, a picture and an address](apps/openclipboard/screenshots/demo.png)

There's nothing to download yet: the first downloads come once Apple has checked them. Until then you can
[build any app yourself](#build-and-try-it).

Every released app updates itself through [Sparkle](https://sparkle-project.org) and has the same
Graft & Craft menu section: its version, Check for Updates…, Install Updates Automatically,
What's New & Release Notes, and Suggest a Feature…. That shared part is **CraftKit**
(`craftkit/Sources/CraftKit.swift`), compiled into every app. Beside it are the parts most apps need:
`AppShell.swift` (window, menus, menu-bar panel, screenshots, and self-tests that press real buttons)
and `Processes.swift` (running programs, their open files and ports).

Everything builds with the Xcode Command Line Tools (`xcode-select --install`) and the system
Python 3. No Xcode project, no package manager.

## Set up a clone (once)

```bash
git config core.hooksPath .githooks
```

```bash
tools/setup-signing.sh
```

The first turns on the git hooks: fast checks before each commit, the full suite before each push.
The second makes a local signing certificate, "Graft & Craft Local", shared by every app here.
macOS ties permissions such as Accessibility to the certificate, so with it an app keeps its
permissions across rebuilds. Without it, builds are signed ad hoc and still run.

## Start a new app

```bash
./gc new menu-timer "Menu Timer" --thread 7 --summary "A countdown in the menu bar."
```

That makes `apps/menu-timer/` from `templates/app/`:

- `app.json`: name, bundle ID (`app.graftandcraft.<slug>`), minimum macOS, version, build,
  the request's number on the site (`thread`), and any extra Info.plist keys
- `Sources/main.swift`: a menu-bar app with the shared menu section already in place
- `Sources/SelfTest.swift`: `--selftest` checks that the full test tier runs
- `Resources/AppIcon.icns`: the Graft & Craft icon, until the app has its own (`tools/make-icons.swift` draws them)
- `releases/`: one notes file per version

The slug is also the app's web address: `graftandcraft.app/apps/<slug>`.

## Build and try it

```bash
./gc build menu-timer --install
```

This builds `build/Menu Timer.app`, quits the running copy, installs it to `~/Applications` and opens it.
Without `--install` it only builds. A plain build has no update feed, so it never checks for updates;
`--site http://localhost:3100` builds one that updates from a website running on your Mac.

## Screenshot it

```bash
./gc screenshot menu-timer
```

Runs a scratch build with `--demo-shot`, which shows the app over made-up data, draws its own window
into `apps/menu-timer/screenshots/demo.png` and quits. It never reads your real data, and it needs no
Screen Recording permission because an app may capture its own windows. The app needs a demo mode for
this: see `apps/openclipboard/Sources/Demo.swift`. The window shows for about a second.

## Test

```bash
./gc test
```

```bash
./gc test --tier full
```

The fast tier (the pre-commit hook) runs the tooling unit tests (`tests/test_*.py`) and typechecks
every app. The full tier (the pre-push hook) adds the integration tests (`tests/it_*.py`), which
build real apps and run their self-tests. Reports go to `test-reports/`, which git ignores.

## Release a version

1. In `apps/<slug>/app.json`, set `version` (MAJOR.MINOR.PATCH, what people see) and raise `build`
   (a whole number that only goes up, what Sparkle compares).
2. Write `apps/<slug>/releases/<version>.json`. `ships` names the features this version builds, so
   the website can mark them built on the app's request. Each entry must be a feature that is still
   Crafting on that request (`requirement` is its `R-` number, `thread` the request's number,
   `comment` the reply it came with), or the website rejects the release; work nobody suggested as a feature goes
   under `fixes` (or suggest the feature on the site first):

   ```json
   {"summary": "One line people read first.",
    "ships": [{"requirement": "R-3", "thread": 1, "comment": "C-12", "title": "Pin clips", "media": null}],
    "fixes": ["The strip no longer flickers on a second screen"]}
   ```

3. Publish:

   ```bash
   ./gc release <slug> <version>
   ```

`gc release` refuses a version that doesn't match `app.json`, a version already published, a build
number that doesn't go up, and missing notes. It builds with the update feed on, zips the app, signs
the zip with the Sparkle key, and writes:

```
$GC_RELEASES/<slug>/            (default ~/workspaces/graftandcraft-releases)
  appcast.xml                   the Sparkle feed, newest first
  <version>/<App>-<version>.zip
  <version>/release.json        notes + app, version, build, date
  <version>/notes.html          shown in the update window
  <version>/signature.txt
```

The website serves `appcast.xml` at `/apps/<slug>/appcast.xml` and the zip at
`/download/<slug>/<version>`. Without
`GC_SITE` an app looks for updates on `http://localhost:3100`, to try a release on your own Mac. For a
release people download, set `GC_SITE=https://graftandcraft.app`.

### The signing key

Updates are signed with an EdDSA key. The public half is `keys/sparkle-ed25519.pub` and goes into
every app. The private half stays in the maintainer's login keychain (account `graftandcraft`) and is
never committed or exported; `vendor/sparkle/bin/sign_update` reads it from there.

## Layout

```
apps/<slug>/          one folder per app
craftkit/             code the apps share: updates, menus, windows, self-tests, running programs
templates/app/        what ./gc new copies
tools/gctools/        the ./gc commands (Python standard library only)
tests/                test_*.py fast, it_*.py full
vendor/sparkle/       Sparkle 2.10.1 framework and its signing tools
keys/                 the public update key
```

## License

Graft and Craft's code is under the MIT license, see [LICENSE](LICENSE).
