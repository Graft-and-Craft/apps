# WhatsBusy

Shows what's keeping your Mac busy. Each program is explained in plain words.

![WhatsBusy with made-up data](screenshots/demo.png)

Click the dial in the menu bar for the programs using the most processor time. Each one has a plain explanation: what it is, why it gets busy and what helps. You can also look up a name, running or not.

## What it does

- The busiest programs, with an app's helpers added together
- Plain explanations for 81 of macOS's own programs
- Look up any name, like rapportd
- Quit an app from the list; parts of macOS can't be quit by accident

## Good to know

- macOS 14 or later
- Asks for no permissions
- Measures only while its panel is open

## Why it exists

The fan runs, Activity Monitor says photoanalysisd or mds_stores, and nothing says what that is, whether it's safe or when it stops.

- [“How to find cause of high kernel_task cpu usage?”, viewed 619,000 times](https://apple.stackexchange.com/q/363337)
- [“What is ‘photoanalysisd’ and why is it using 77% of my CPU?”, viewed 315,000 times](https://apple.stackexchange.com/q/310594)
- [“What is rapportd and why does it want incoming network connections?”, viewed 278,000 times](https://apple.stackexchange.com/q/308294)

Counts are from December 25, 2026.

## Build it

From the repo's folder:

```bash
./gc build whatsbusy --install
```

```bash
"build/WhatsBusy.app/Contents/MacOS/WhatsBusy" --selftest
```

The first installs it to `~/Applications`. The second runs its checks on made-up data. A build you make
yourself doesn't look for updates.
