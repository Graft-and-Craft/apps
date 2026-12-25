# KeepMic

Keeps your microphone when AirPods connect. The AirPods then keep their full sound.

![KeepMic with made-up data](screenshots/demo.png)

Put your microphones in order once. Your Mac then uses the first one that's connected, and KeepMic switches back when headphones take over. Use Now picks another one until it disconnects.

## What it does

- Your own order of microphones
- Switches back when headphones take over
- Use Now, for one call with another microphone
- New Bluetooth microphones go last by themselves

## Good to know

- macOS 14 or later
- Never listens: macOS doesn't even ask for the microphone permission
- Does nothing until a device changes

## Why it exists

Connect AirPods and the Mac switches to their microphone too. On a call, that makes everything you hear sound like a phone line.

- [“Is there a way to stop macos from changing audio input when new device connects?”, viewed 24,000 times](https://apple.stackexchange.com/q/405489)
- [“Show HN: A macOS app to prevent sound quality degradation on AirPods”, 309 comments](https://news.ycombinator.com/item?id=41695756)

Counts are from December 25, 2026.

## Build it

From the repo's folder:

```bash
./gc build keepmic --install
```

```bash
"build/KeepMic.app/Contents/MacOS/KeepMic" --selftest
```

The first installs it to `~/Applications`. The second runs its checks on made-up data. A build you make
yourself doesn't look for updates.
