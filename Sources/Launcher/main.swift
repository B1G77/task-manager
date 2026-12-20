import AppKit
import Carbon.HIToolbox
import HotKey

// A background-only helper: no window, no Dock icon, no menu bar. It waits for
// ⌘⇧Esc and opens Task Manager, so the shortcut works after the app quits.
// It lives at Task Manager.app/Contents/Library/LoginItems/, and macOS starts it
// at login (SMAppService.loginItem, switched in Task Manager's Settings).

let mainAppURL = Bundle.main.bundleURL   // …/Task Manager Launcher.app
    .deletingLastPathComponent()         // LoginItems
    .deletingLastPathComponent()         // Library
    .deletingLastPathComponent()         // Contents
    .deletingLastPathComponent()         // Task Manager.app

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

let hotKey = GlobalHotKey(keyCode: kVK_Escape, modifiers: cmdKey | shiftKey) {
    // Launches the app, or sends a running one a reopen event, which shows its window.
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    NSWorkspace.shared.openApplication(at: mainAppURL, configuration: configuration)
}
guard hotKey != nil else {
    NSLog("Task Manager Launcher: ⌘⇧Esc is taken by another app.")
    exit(1)
}

app.run()
