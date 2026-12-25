# Eject It

Shows what's keeping a disk busy. Quit that program, then eject the disk.

![Eject It with made-up data](screenshots/demo.png)

Click the eject icon in the menu bar and you see every USB stick, external drive, disk image and network folder. If a program is using one, Eject It names the program and the file it has open. Quit it from there, then eject.

## What it does

- Name each program that's using a disk, and the file or folder it has open
- Quit that program, or close the shell that's in a folder on the disk
- Eject one disk or all of them
- Force Eject, after a warning about unsaved work

## Good to know

- macOS 14 or later
- Asks for no permissions
- Can't name programs that belong to macOS or another user until you try to eject

## Why it exists

macOS says the disk wasn't ejected because one or more programs may be using it. It doesn't say which program, so people pull the plug or restart the Mac.

- [“The volume can't be ejected because it's currently in use”, viewed 205,000 times](https://apple.stackexchange.com/q/104842)

Counts are from December 25, 2026.

## Build it

From the repo's folder:

```bash
./gc build eject-it --install
```

```bash
"build/Eject It.app/Contents/MacOS/EjectIt" --selftest
```

The first installs it to `~/Applications`. The second runs its checks on made-up data. A build you make
yourself doesn't look for updates.
