# HiddenSwitches

Mac settings that need Terminal, as switches. Off puts back what you had.

![HiddenSwitches with made-up data](screenshots/demo.png)

15 switches for the keyboard, Dock, Finder, saving, screenshots and devices. Off puts back exactly what you had. Every setting was checked against macOS 27: three that web pages still recommend do nothing now, so they aren't here.

## What it does

- Home and End go to the start and end of the line
- A hidden Dock that shows without the wait
- No .DS_Store files on network folders
- Window screenshots without the shadow, or saved as JPEG
- Undo All puts back every setting as it was

## Good to know

- macOS 14 or later
- Asks for no permissions
- Some switches work after you log out and in; each one says so

## Why it exists

Home and End that go to the start and end of a line, no wait before the Dock shows, no .DS_Store files on network folders: macOS can do all of it, but only through commands copied from web pages, and nothing remembers what the setting was before.

- [“How can I make auto-hide/show for the dock faster?”, viewed 262,000 times](https://apple.stackexchange.com/q/33600)
- [“Remap ‘Home’ and ‘End’ to beginning and end of line”, viewed 231,000 times](https://apple.stackexchange.com/q/16135)

Counts are from December 25, 2026.

## Build it

From the repo's folder:

```bash
./gc build hiddenswitches --install
```

```bash
"build/HiddenSwitches.app/Contents/MacOS/HiddenSwitches" --selftest
```

The first installs it to `~/Applications`. The second runs its checks on made-up data. A build you make
yourself doesn't look for updates.
