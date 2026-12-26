# OpenClipboard

Remembers your last 100 copies. Press ⌃⌘Z to paste any of them.

![OpenClipboard's strip of recent copies: a link, code, a message, a colour, a picture and an address](screenshots/demo.png)

A menu-bar app that keeps your last 100 copies (text, links, code, colours, images and files) plus anything you pin. Press ⌃⌘Z (Control-Command-Z) anywhere to show them as cards across the bottom of the screen, pick one, and it pastes into the app you were in.

## What it does

- Remember your last 100 copies
- Show them as cards and paste with one shortcut
- Search by text, type or the app a copy came from
- Keep things you reuse on pinboards
- Paste as plain text with Shift-Return
- Skip what you copy from password managers, and any other app you exclude
- Let you change the shortcut

## Good to know

- macOS 14 or later
- History stays on this Mac. Its only network call is the update check
- Needs Accessibility permission to paste for you

## Why it exists

A Mac remembers one copy. Copy a link, then some code, and the link is gone.

## Build it

From the repo's folder:

```bash
./gc build openclipboard --install
```

```bash
"build/OpenClipboard.app/Contents/MacOS/OpenClipboard" --selftest
```

The first installs it to `~/Applications`. The second runs its checks on made-up data. A build you make
yourself doesn't look for updates.
