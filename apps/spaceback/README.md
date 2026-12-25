# SpaceBack

Shows what's filling your Mac. Moves what's safe to clear to the Trash.

![SpaceBack with made-up data](screenshots/demo.png)

Safe to clear lists caches, Xcode leftovers, command-line downloads, old installers and logs, each with what happens when it goes. Folders shows what takes the most space, level by level. Nothing is deleted: it goes to the Trash.

## What it does

- Says what each kind of file is and what clearing it does
- Leaves the caches of open apps alone
- Moves things to the Trash, so you can put them back
- Largest folders first, level by level

## Good to know

- macOS 14 or later
- Never offers your documents, photos or macOS's own files
- The space comes back when you empty the Trash
- macOS asks before it can look in Desktop, Documents or Downloads

## Why it exists

The disk is full, and System Settings shows a gray bar called System Data. It doesn't say what's in it or what can go.

- [“Is it safe to delete ~/Library/Caches?”, viewed 773,000 times](https://apple.stackexchange.com/q/118941)
- [“‘System’ storage on macOS Sierra is 470GB!”, viewed 229,000 times](https://apple.stackexchange.com/q/261252)
- [“Can I delete unnecessary device simulators of Xcode?”, viewed 177,000 times](https://apple.stackexchange.com/q/306566)

Counts are from December 25, 2026.

## Build it

From the repo's folder:

```bash
./gc build spaceback --install
```

```bash
"build/SpaceBack.app/Contents/MacOS/SpaceBack" --selftest
```

The first installs it to `~/Applications`. The second runs its checks on made-up data. A build you make
yourself doesn't look for updates.
