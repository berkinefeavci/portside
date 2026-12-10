# Portside

🇹🇷 [Türkçe README](README.tr.md)

**Your local dev servers, with a memory.** Portside is a small, open-source macOS menu bar app (free to use; a few features are Pro) that shows every dev server running on your Mac, and remembers each one after it stops. Closed a terminal by mistake? Rebooted? One click starts the server again, with the same command, folder and environment it ran with before.

<p align="center">
  <a href="../../releases/latest"><img alt="Download the latest release" src="https://img.shields.io/github/v/release/berkinefeavci/portside?label=Download&style=for-the-badge"></a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-black?style=for-the-badge&logo=apple">
  <img alt="MIT license" src="https://img.shields.io/github/license/berkinefeavci/portside?style=for-the-badge">
</p>

<p align="center">
  <img src="docs/screenshots/hero.png" alt="Portside in the menu bar: running servers and recently closed servers, each with a picture of its page">
</p>

## Free and Pro

The source is open (MIT) and the app is free to use. Pro is a one-time purchase, with no subscription: pay what you like, from $1.

- **Free:** the list of running servers with their ports, and Stop (including Stop All).
- **Pro:** Restart, Recently Closed and History (start a closed server again), and site previews.
- **Early users:** if you used Portside before 1.1, Pro is yours for free, permanently.
- **New installs** get a 7-day Pro trial, then the free version. History keeps being recorded on the free version, so nothing is lost when you buy.
- Keys are checked on your Mac, offline. **Get Pro** and **Lost your license?** only open a web page when you click them.

Because the code is MIT-licensed you can build it yourself, license check included; buying Pro is how you support the work.

## Features

- **Running servers as cards, with a preview of each page.** Port, project name, framework (Next.js, Vite, Nuxt, Remix, Astro, Django, Flask, FastAPI, Rails, Go, Cargo, PHP, plain Python and more) and how long each one has been up. Click a card to open it in the browser.
- **Recently Closed.** When a server stops, for whatever reason, its card fades and stays, still showing the last picture of its page so you recognise it at a glance. A server started again with different arguments keeps its project's picture. Click it to start the server again; Portside opens it in your browser once it is listening.
- **A menu bar icon that counts.** A small browser window with the number of running servers inside. The number rolls when it changes, counts up when you point at it, and a loading bar runs while a server is starting.
- **Liquid Glass panel** on macOS 26 and later.
- **Reopen the last closed server** with the ↩ button, or with ⌃⌥⌘T from anywhere (optional shortcut).
- **History** of every server Portside has seen: grouped by day and searchable by project, port or command. Keeps up to 200 servers; pinned ones never age out.
- **Pin** the servers you start every day so they stay at the top.
- **Restart and stop** running servers. Stop takes down the whole process tree (npm → sh → node → next-server), not just the process holding the port.
- **Edit Command…** when the detected command isn't what you want, such as `npm run dev` instead of the raw `node …` call. Your command runs in the project folder through your login shell, as it would in Terminal.
- **Failures explained in place.** If a server doesn't come back, the row shows the relevant lines of its output, with the full log one click away.
- **Servers outlive Portside.** Servers started by Portside write to a log file, not a pipe, so quitting Portside doesn't take them down.
- **Hide projects** you don't want to see (a background API, a docs server…).
- **iOS Simulators:** booted simulators with the app running inside; relaunch the app or shut the simulator down.
- **Quick actions** on right-click: Show in Finder, Open in Terminal, Copy Address, Copy Command, Open Output Log.
- English and Türkçe; Portside follows your macOS language.

## Screenshots

<p align="center">
  <img src="docs/screenshots/panel.png" alt="Main panel: running servers and recently closed servers" width="270">
  &nbsp;
  <img src="docs/screenshots/history.png" alt="History: searchable, grouped by day, pinned servers on top" width="270">
  &nbsp;
  <img src="docs/screenshots/settings.png" alt="Settings" width="270">
</p>

## Install

1. Download `Portside-x.y.z.dmg` from the [latest release](../../releases/latest).
2. Open it and drag **Portside** to **Applications**.
3. Open Portside. A small window icon appears in the menu bar and the panel opens once to show you where it lives.

Releases are signed with a Developer ID and notarized by Apple. Portside runs on macOS 14 Sonoma or later, on Apple Silicon and Intel Macs.

> **First run:** if your projects live in Desktop, Documents or Downloads, macOS asks whether Portside may access that folder. Portside needs it to read a project's `package.json` for its name and to start servers inside that folder. Until you answer, those projects show their folder name.

## How it works

Portside checks every 3 seconds while its panel is open (every 10 seconds otherwise, since the menu bar count only has to be roughly right) with standard macOS tools and APIs:

- **Listening ports:** `lsof -iTCP -sTCP:LISTEN`, filtered to dev runtimes (node, bun, deno, python, ruby, php, java, uvicorn, gunicorn, puma…). Programs built by `go run` or `cargo run` have arbitrary names, so they are recognised by where the binary lives (`go-build…/exe/`, `target/debug|release/`) and started again with `go run` / `cargo run`. Databases and system services aren't listed.
- **The real command:** Next.js and npm overwrite their own process title, so the process holding a port often can't be started again from what `ps` shows. Portside reads the real arguments and binary from the kernel (`KERN_PROCARGS2`) and walks up the parent processes to the first one that can be launched again, without leaving the project folder. This part comes from Blink.
- **Environment:** the same kernel call gives the server's environment, so `PATH` and settings like `NODE_ENV` are restored when it starts again, even from a menu bar app with no shell.
- **Identity:** a server is identified by its folder and command, not its port. A Vite server that moved from 5173 to 5174 is still the same server.

## Privacy and what is stored

Portside has no analytics and talks to no server of its own. Everything stays on your Mac:

| What | Where |
|---|---|
| History (folder, command, environment, port, timestamps) | `~/Library/Application Support/Portside/history.json` (readable only by you, `0600`) |
| Output of servers Portside started | `~/Library/Logs/Portside/` (`0600`; the latest run of each server, cut back past 8 MB; deleted with its history entry) |
| Page previews (small JPEGs) | `~/Library/Application Support/Portside/Previews/` (`0600`; deleted with the history entry) |
| Settings, hidden projects | `UserDefaults` (`io.github.berkinefeavci.portside`) |

**Site previews** open each running server's page (`http://localhost:<port>`) in a hidden web view for a moment, the way a browser tab would. Pages that load fonts, scripts or analytics from the internet will do so then too. Turn previews off in Settings to stop this and delete the saved pictures.

Environment variables whose names look secret (containing `SECRET`, `TOKEN`, `PASSWORD`, `PASSWD`, `PASS`, `PWD`, `KEY` as a word, `AUTH`, `CREDENTIAL`, `PRIVATE`, `SESSION`, `COOKIE`, `DSN`, `DATABASE_URL`…) and variables whose *value* looks like one (a URL with a password, a private key, a JWT, a well-known token format) are **never written** to the history file, and older history files are cleaned the first time they are read. A server that needs such a value from your shell (not from a `.env` file) may fail to reopen. Use **Edit Command…** to run it through your login shell, which loads your usual environment. Command-line arguments are stored as you typed them, so keep secrets out of them. See [PRIVACY.md](PRIVACY.md).

### Permissions

- **Folder access** (Desktop, Documents, Downloads): asked by macOS the first time Portside reads or starts something there.
- **Accessibility** (optional): only to bring the right Simulator window to the front when you click a simulator. Portside reads the window titles of Simulator.app for that and nothing else. Without it, clicking a simulator brings Simulator forward and the row tells you to allow Portside in System Settings → Privacy & Security → Accessibility (Settings → Simulator focus opens it).
- **Login Items** (optional): *Open at login*. If macOS asks for approval, Settings shows *Open Login Items Settings*.

## Limitations

- Portside starts servers it has **seen running**. It doesn't scan your disk for projects.
- A server whose command couldn't be read shows "no command". Use **Edit Command…** to give it one.
- A history file that can't be read is moved aside as `history.corrupt-<date>.json` and history starts empty (or keeps the entries that were fine); Settings says so.
- If a runtime is updated in place (for example a Homebrew Python upgrade that changes the versioned path), the saved binary may be gone. Portside says so, and **Edit Command…** fixes it.
- Docker containers, databases and other non-dev listeners are intentionally ignored.

## Build from source

Requires Xcode 26 or later (the app icon is an Icon Composer file; tests and `./build.sh --compile-only` work with Xcode 16).

```bash
git clone https://github.com/berkinefeavci/portside.git
cd portside
./check.sh              # unit tests + universal build + localization check
./build.sh --install    # builds dist/Portside.app, copies it to /Applications and opens it
```

`./release.sh` produces a Developer ID signed, notarized DMG (needs your own signing identity and a `notarytool` profile).

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md). For security problems, see [SECURITY.md](SECURITY.md).

## Credits

Portside is inspired by [Blink](https://github.com/megootronic/Blink) by mo.software and reuses parts of its code under the MIT License. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## License

[MIT](LICENSE) © 2026 Berkin Efe Avcı. The source stays open; Pro features are paid (see [Free and Pro](#free-and-pro)).
