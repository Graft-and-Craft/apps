# PagePile

Combines pictures and PDFs into one PDF. Drop them, put them in order, save.

![PagePile with made-up data](screenshots/demo.png)

Drop pictures, PDFs or whole folders. Move, turn or remove pages, then save one PDF or one long picture. It works on your Mac and uploads nothing.

## What it does

- Mix JPEG, PNG, HEIC and PDF in one file
- Move, turn and remove single pages
- Fit pictures on US Letter or A4, or keep their own size
- Smaller file: pictures at 150 dots per inch, for email
- Save as one picture, stacked or side by side

## Good to know

- macOS 14 or later
- Works offline
- Says which files it couldn't add, such as a locked PDF

## Why it exists

Sending receipts, homework or a signed form often means one PDF. On a Mac that takes several steps in Preview, and dropping a page a little too low makes a separate file instead.

- [“How do I combine two or more images to get a single pdf file?”, viewed 1.5 million times](https://apple.stackexchange.com/q/11163)
- [“How to combine two images into one on a Mac?”, viewed 890,000 times](https://apple.stackexchange.com/q/52879)
- [“How to decrease .pdf size without losing quality”, viewed 114,000 times](https://apple.stackexchange.com/q/297417)

Counts are from December 25, 2026.

## Build it

From the repo's folder:

```bash
./gc build pagepile --install
```

```bash
"build/PagePile.app/Contents/MacOS/PagePile" --selftest
```

The first installs it to `~/Applications`. The second runs its checks on made-up data. A build you make
yourself doesn't look for updates.
