<div align="center">

<img src="assets/icon.png" width="128" height="128" alt="Task Manager icon">

# Task Manager for Mac

**See what every app is doing to your Mac — and your battery.**

Processes · Performance · Energy · Startup apps · Services — one <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Esc</kbd> away.

[![Download](https://img.shields.io/badge/Download-TaskManager.dmg-0A84FF?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/B1G77/task-manager/releases/latest/download/TaskManager.dmg)
&nbsp;
[![Website](https://img.shields.io/badge/Website-b1g77.github.io-1c1c1e?style=for-the-badge)](https://b1g77.github.io/task-manager/)

![macOS 26+](https://img.shields.io/badge/macOS-26%2B-1c1c1e?style=flat-square&logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white)
![Dependencies](https://img.shields.io/badge/dependencies-0-30D158?style=flat-square)
![License MIT](https://img.shields.io/badge/license-MIT-8E8E93?style=flat-square)

</div>

<br>

![The Processes tab in dark mode with Liquid Glass panels: apps, background processes and macOS processes, with CPU, memory, disk, network, GPU and power columns](docs/screenshot-processes.png)

<br>

Activity Monitor tells you *something* is slow. Task Manager tells you **what**, **why**, and **what it costs you** — in a native Liquid Glass window that opens instantly from anywhere.

<br>

## Why this exists

- **Your battery is dying and you don't know why.** The Energy tab shows real watts per app, from the kernel's own energy counter — not a vague "energy impact" score. It also tells you which program is keeping your Mac awake.
- **"What is `fileproviderd` and why is it eating my CPU?"** Right-click any process → **Properties**. The inspector explains what it is and which app it belongs to.
- **Muscle memory.** <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Esc</kbd> opens it from any app — even after you quit it. A tiny helper waits for the keys and uses no CPU.

<br>

## Energy, properly

![The Energy tab: battery percentage and time left, whole-Mac power draw in watts, battery health with cycle count, and Low Power Mode](docs/screenshot-energy.png)

| You see | Where it comes from |
|:--|:--|
| **Power per app, in watts** — now and averaged | `proc_pid_rusage` energy counter (`ri_energy_nj`) |
| **Whole-Mac power draw** | Battery current × voltage, from the smart battery |
| **Battery health and cycles** | The same value System Settings shows |
| **Who keeps your Mac awake** | Power assertions (`caffeinate`, video calls, downloads…) |
| **Idle wake-ups per second** | Apps that keep waking the CPU drain the battery quietly |

<br>

## Everything inside

| Tab | What it shows |
|:--|:--|
| **Processes** | Every app and process, grouped, with icons and a heatmap that turns yellow → red as things get busy |
| **Performance** | Live CPU, memory, disk, network and GPU graphs |
| **Energy** | Watts per app, battery, sleep blockers — see above |
| **App history** | How much CPU and network each app has used over time |
| **Startup apps** | What launches when you log in — and what it actually is |
| **Users** | Who's signed in and what they're running |
| **Details** | The dense list: PID, threads, priority |
| **Services** | Background `launchd` services: start and stop them |

Right-click anything to **End task**, **End process tree**, **Suspend**, **Resume** or open **Properties**.

Two window sizes — large and compact — switched with the green button. Built to look like it belongs on macOS Tahoe.

![The Performance tab: a live CPU graph with utilisation, processes, threads, handles, uptime and the chip's cores and caches](docs/screenshot-performance.png)

<br>

## Install

1. **[Download `TaskManager.dmg`](https://github.com/B1G77/task-manager/releases/latest/download/TaskManager.dmg)** and drag **Task Manager** to **Applications**.
2. Open it. macOS says *"Apple could not verify…"* — click **Done**.
3. Open **System Settings → Privacy & Security**, scroll down, click **Open Anyway**.

That warning appears because the app is not notarized (notarization needs a paid Apple Developer account). You only see it once. If you'd rather not trust a download, build it yourself — it takes a minute:

```bash
git clone https://github.com/B1G77/task-manager.git
cd task-manager
swift Tools/make-icon.swift /tmp/Icon.iconset && iconutil -c icns /tmp/Icon.iconset -o Resources/Icon.icns
./build.sh              # universal release build, needs Xcode 26
open "Task Manager.app"
```

<br>

## Safe by design

This started as a fork of [yatindma/task-manager-for-mac](https://github.com/yatindma/task-manager-for-mac). Before adding anything, it was hardened:

- **No root helper.** The original installed a setuid-root binary that didn't check who called it. It's gone; nothing runs as root.
- **No shell injection.** Programs are started with argument arrays, never with strings built from system data. The only shell is **Run new task**, where you type the command yourself.
- **No network, no tracking.** The app itself sends nothing and collects nothing. (**Search online** opens your browser.)
- **Light on the battery.** It polls less in the background and stops sampling completely when its window is closed.

<br>

## What macOS won't tell any app

Rather than invent numbers, Task Manager leaves these empty:

- **GPU % per process** — no public API. The whole-GPU graph is real.
- **System processes** (`WindowServer`, `kernel_task`…) — macOS hides their CPU and energy from normal apps. They show as `—`.
- **Startup impact** — macOS never measures it.

[The full, honest list →](docs/limitations.md)

<br>

## Under the hood

Swift 6 + SwiftUI + AppKit, built with SwiftPM, **zero third-party dependencies**. Universal binary (Apple silicon + Intel), macOS 26 Tahoe or later. Tested on Apple silicon.

Opens in about 0.3 s, with a full process list on the first frame. Idle, it uses around 3–4 % of one CPU core while the window is open, and nothing when it's closed.

<br>

## Credits

Built on [Task Manager for Mac](https://github.com/yatindma/task-manager-for-mac) by **Yatin Arora** (MIT). This fork adds the security hardening, the Liquid Glass redesign, the process inspector, the Energy tab and the global hotkey.

Developed with AI pair-programming (Claude Code and Codex), reviewed and tested on real hardware.

## License

MIT — see [LICENSE](LICENSE). Issues and pull requests welcome. Reporting a wrong number? Tell us your Mac's chip and what Activity Monitor says.
