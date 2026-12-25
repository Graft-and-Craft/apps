# PortList

Shows which app is using each port. Open it, copy its address or stop it.

![PortList with made-up data](screenshots/demo.png)

Click the icon in the menu bar for every server on your Mac: the port, what it is (Next.js, Vite, Postgres), its project folder and how long it has run. Open it, copy its address or stop it.

## What it does

- Names the tool behind the port, not only “node”
- Open in the browser, copy the address, or stop it
- Marks servers that other devices on your network can reach, and copies the address a phone can open
- Type a port to see who has it, or that it's free

## Good to know

- macOS 14 or later
- Asks for no permissions
- Doesn't name programs run by macOS or another user; says the port is in use

## Why it exists

“Port 3000 is already in use.” Finding out by what takes a Terminal command that people look up again each time.

- [“How can I list my open network ports with netstat?”, viewed 1.07 million times](https://apple.stackexchange.com/q/117644)

Counts are from December 25, 2026.

## Build it

From the repo's folder:

```bash
./gc build portlist --install
```

```bash
"build/PortList.app/Contents/MacOS/PortList" --selftest
```

The first installs it to `~/Applications`. The second runs its checks on made-up data. A build you make
yourself doesn't look for updates.
