# CleanZip

Makes zips without the extra Mac files. Clears them off USB sticks too.

![CleanZip with made-up data](screenshots/demo.png)

Drop files to get a zip without the Mac-only files. Drop a zip to get a clean copy; the original stays. Or choose a folder or USB stick, see what's there and delete it.

## What it does

- Zips without __MACOSX, .DS_Store and ._ files
- A clean copy of a zip you were sent, also one with a password
- Clears USB sticks and folders, after showing what it found
- Names with accents arrive whole on Windows

## Good to know

- macOS 14 or later
- Works offline
- Leaves files inside apps alone

## Why it exists

A zip made in Finder shows people on Windows a __MACOSX folder and files called ._photo.jpg. USB sticks get them too, and car radios try to play them.

- [“Why are dot underscore ._ files created, and how can I avoid them?”, viewed 400,000 times](https://apple.stackexchange.com/q/14980)
- [“How to stop OS X from writing Spotlight and Trash files to memory cards and USB sticks?”, viewed 194,000 times](https://apple.stackexchange.com/q/6707)
- [“How to compress a Zip archive without .DS_Store and __MACOSX files/folders in macOS?”, viewed 159,000 times](https://apple.stackexchange.com/q/239578)

Counts are from December 25, 2026.

## Build it

From the repo's folder:

```bash
./gc build cleanzip --install
```

```bash
"build/CleanZip.app/Contents/MacOS/CleanZip" --selftest
```

The first installs it to `~/Applications`. The second runs its checks on made-up data. A build you make
yourself doesn't look for updates.
