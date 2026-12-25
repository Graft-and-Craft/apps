# NextPic

Shows the next picture with the arrow keys. Open one, and see the whole folder.

![NextPic with made-up data](screenshots/demo.png)

Open a picture and press the right arrow for the next one in its folder. Zoom, turn it on screen, or move it to the Trash and put it back. NextPic can open pictures from Finder in place of Preview.

## What it does

- Arrow keys and Space go through the folder
- Order by name, newest or oldest
- JPEG, PNG, HEIC, WebP, TIFF, SVG and moving GIFs
- Move to Trash, with Put Back

## Good to know

- macOS 14 or later
- Never changes your pictures
- macOS asks once before it can see Desktop, Documents or Downloads

## Why it exists

On Windows, opening a photo lets you press the arrow key for the next one. Preview shows only the file you opened, unless you select all of them first.

- [“Move through images in a folder with Preview.app”, viewed 202,000 times](https://apple.stackexchange.com/q/37914)

Counts are from December 25, 2026.

## Build it

From the repo's folder:

```bash
./gc build nextpic --install
```

```bash
"build/NextPic.app/Contents/MacOS/NextPic" --selftest
```

The first installs it to `~/Applications`. The second runs its checks on made-up data. A build you make
yourself doesn't look for updates.
