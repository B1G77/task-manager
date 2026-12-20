<div align="center">

<img src="assets/icon.png" width="120" height="120" alt="Task Manager icon">

# Task Manager for Mac

### The Windows 11 Task Manager, on your Mac.

<sub>macOS 26+ · Apple Silicon & Intel · Free & open source · No dependencies</sub>

<sub>A hardened fork of [yatindma/task-manager-for-mac](https://github.com/yatindma/task-manager-for-mac): no setuid-root helper, no shell strings built from plist data, slower background polling.</sub>

</div>

![Task Manager on macOS — the Processes tab sorted by CPU, with the heatmap running yellow to red](docs/screenshot-processes.png)

<br>

You press <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>Esc</kbd> a hundred times a week on Windows. Then you sit at a Mac, and it's Activity Monitor — different layout, different words, no heatmap, no muscle memory.

This is the actual Task Manager. Same seven tabs. Same colours. Same graphs. On your Mac.

<br>

## Get it

Build it from source (needs Xcode):

```sh
swift Tools/make-icon.swift /tmp/Icon.iconset && iconutil -c icns /tmp/Icon.iconset -o Resources/Icon.icns
./build.sh            # universal release build
open "Task Manager.app"
```

<br>

## What's inside

| Tab | What it shows |
|:--|:--|
| **Processes** | Every app and process, with the heatmap that turns yellow → red as things get busy |
| **Performance** | Live CPU, memory, disk, network and GPU graphs |
| **App history** | How much CPU and network each app has used over time |
| **Startup apps** | What launches when you log in — turn things off |
| **Users** | Who's signed in and what they're running |
| **Details** | The dense list: PID, threads, priority |
| **Services** | Background system services |

Right-click anything to **End task**, **End process tree**, **Suspend** or **Resume** — exactly like Windows.

![The Performance tab — a live CPU graph, with speed, cores, cache and uptime read from the machine itself](docs/screenshot-performance.png)

<br>

## Three things it can't do

macOS won't let *any* app read these, so instead of showing you a made-up number, it shows nothing:

- **GPU % per process** — the overall GPU graph works, the per-app column doesn't
- **Startup impact** — macOS never measures it
- **Set affinity** — no such control on macOS

There's also a **one-time password prompt** if you want to see system processes like `WindowServer`. You can say no and everything else still works.

[Read the full honest list →](docs/limitations.md)

<br>

## Build it yourself

```bash
git clone https://github.com/yatindma/task-manager-for-mac.git
cd task-manager-for-mac
./build.sh
open "Task Manager.app"
```

You'll need Xcode installed. That's it — no packages to install, nothing to configure.

<br>

## Under the hood

Swift 6 + SwiftUI, built with SwiftPM, **zero third-party dependencies**, about 5 MB.

Some of it was more interesting than it should have been — [the notes are here](docs/limitations.md#things-that-bit-us), including the one where every process reported 41× too little CPU because Apple's docs say "nanoseconds" and mean something else.

<br>

## License

MIT — do what you like. See [LICENSE](LICENSE).

## Contributing

Issues and PRs welcome — and if this saved you some muscle memory, a ⭐ helps other people find it.

Reporting a wrong number? Tell us your Mac's chip and what Activity Monitor says — that comparison has already caught real bugs.
