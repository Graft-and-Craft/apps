# DiffDrop

Shows what changed between two files. Works for folders, PDF and Word files too.

![DiffDrop with made-up data](screenshots/demo.png)

Drop two files or two folders to compare them. Text, code, PDF and Word files are shown side by side with the changed words marked, pictures next to each other, and folders as a list of what's changed, missing or new.

## What it does

- Changed words marked inside the line
- Text from PDF and Word files
- Folders: changed, only left, only right
- Ignore spaces, or show only the changes
- Copy the changes as a patch for git

## Good to know

- macOS 14 or later
- Works offline
- Shows differences; it doesn't merge files

## Why it exists

Two versions of a contract, a config file or a folder of photos: what's different? Apple's own compare tool comes only with Xcode.

- [“What's a good Mac equivalent of WinMerge?”, viewed 249,000 times](https://apple.stackexchange.com/q/3653)
- [“What file comparison tool can I use under OS X?”, viewed 231,000 times](https://apple.stackexchange.com/q/10099)
- [“What directory comparison tools can I use on OS X?”, viewed 198,000 times](https://apple.stackexchange.com/q/10252)

Counts are from December 25, 2026.

## Build it

From the repo's folder:

```bash
./gc build diffdrop --install
```

```bash
"build/DiffDrop.app/Contents/MacOS/DiffDrop" --selftest
```

The first installs it to `~/Applications`. The second runs its checks on made-up data. A build you make
yourself doesn't look for updates.
