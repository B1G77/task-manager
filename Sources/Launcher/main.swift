import AppKit
import Carbon.HIToolbox
import HotKey
import os

let log = Logger(subsystem: "io.github.b1g77.taskmanager.launcher", category: "hotkey")

// A background-only helper: no window, no Dock icon, no menu bar. It waits for
// ⌘⇧Esc and opens Task Manager, so the shortcut works after the app quits.
// It lives inside Task Manager.app and runs as a per-user launch agent that
// Task Manager installs (HotKeyLauncher; switched in Settings).

let mainAppURL = Bundle.main.bundleURL   // …/Task Manager Launcher.app
    .deletingLastPathComponent()         // LoginItems
    .deletingLastPathComponent()         // Library
    .deletingLastPathComponent()         // Contents
    .deletingLastPathComponent()         // Task Manager.app

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

let mainAppID = "io.github.b1g77.taskmanager"

/// Each press gets a number; a newer press cancels the checks of an older one.
var pressGeneration = 0

/// Launches the app, or sends a running one a reopen event, which shows its window.
func openTaskManager(generation: Int, attempt: Int = 0) {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    log.notice("open attempt \(attempt, privacy: .public)")
    NSWorkspace.shared.openApplication(at: mainAppURL, configuration: configuration) { _, error in
        if let error { log.error("open failed: \(error.localizedDescription, privacy: .public)") }
        DispatchQueue.main.async { confirm(generation: generation, attempt: attempt, check: 0) }
    }
}

/// A press while the app is quitting reaches the instance that is going away,
/// and nothing opens. Watch for up to 3 s; launch again only once that instance
/// has gone. A running instance is never re-activated later, so the helper
/// does not pull Task Manager to the front after the user has moved on.
func confirm(generation: Int, attempt: Int, check: Int) {
    guard generation == pressGeneration else { return }
    if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == mainAppID { return }
    let alive = NSRunningApplication.runningApplications(withBundleIdentifier: mainAppID).contains { !$0.isTerminated }
    if !alive {
        if attempt < 3 { openTaskManager(generation: generation, attempt: attempt + 1) }
        return
    }
    guard check < 12 else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
        confirm(generation: generation, attempt: attempt, check: check + 1)
    }
}

let hotKey = GlobalHotKey(keyCode: kVK_Escape, modifiers: cmdKey | shiftKey) {
    pressGeneration += 1
    openTaskManager(generation: pressGeneration)
}
guard hotKey != nil else {
    log.error("⌘⇧Esc is taken by another app.")
    exit(0)   // a clean exit, so launchd does not restart it in a loop
}

app.run()
