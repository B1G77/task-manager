import AppKit
import Carbon.HIToolbox
import Combine
import HotKey
import SwiftUI

extension Notification.Name {
    /// Posted by File ▸ Run new task; the command bar owns the sheet.
    static let runNewTaskRequested = Notification.Name("TaskManager.runNewTaskRequested")
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSWindowDelegate {

    private var window: TwoSizeWindow!
    private var cancellables: Set<AnyCancellable> = []
    private var hotKey: GlobalHotKey?
    /// A newer reconcileHotKey() call makes the callbacks of older ones stale.
    private var hotKeyGeneration = 0
    /// True while the window is closed and sampling is stopped.
    private var inBackground = false

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenus()
        buildWindow()

        AppState.shared.$alwaysOnTop
            .sink { [weak self] onTop in
                self?.window.level = onTop ? .floating : .normal
            }
            .store(in: &cancellables)

        // ⌘⇧Esc from any app, like Ctrl+Shift+Esc on Windows. The helper owns it
        // and keeps it working after this app quits.
        reconcileHotKey()

        showMainWindow()
    }

    /// Closing the window keeps the app running (so ⌘⇧Esc works) but idle.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func windowWillClose(_ notification: Notification) {
        enterBackground()
    }

    /// Sets up the helper, then makes sure someone holds ⌘⇧Esc: the helper when
    /// it runs, else this app itself (helper off, disabled or failed to start).
    func reconcileHotKey(enableIfDisabled: Bool = false) {
        hotKeyGeneration += 1
        let generation = hotKeyGeneration
        hotKey = nil   // let go, so the helper can register the key exclusively
        HotKeyLauncher.sync(enableIfDisabled: enableIfDisabled) { [weak self] error in
            // The helper takes the key within moments of starting.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                MainActor.assumeIsolated {
                    guard let self, generation == self.hotKeyGeneration else { return }
                    AppState.shared.hotKeyMessage = error
                    if !HotKeyLauncher.helperRunning, self.hotKey == nil {
                        self.hotKey = GlobalHotKey(keyCode: kVK_Escape, modifiers: cmdKey | shiftKey) { [weak self] in
                            MainActor.assumeIsolated { self?.showMainWindow() }
                        }
                    }
                }
            }
        }
    }

    /// Brings the window back from the background, or to the front if it is open.
    func showMainWindow() {
        if inBackground {
            inBackground = false
            NSApp.setActivationPolicy(.regular)
            SystemMonitor.shared.start(interval: AppState.shared.updateInterval)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        Bench.mark("window ordered front")
    }

    /// No window, no Dock icon and no sampling: waits for ⌘⇧Esc at no CPU cost.
    private func enterBackground() {
        inBackground = true
        SystemMonitor.shared.stop()
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationWillTerminate(_ notification: Notification) {
        SystemMonitor.shared.stop()
    }

    // MARK: - Window

    /// The window has two designed sizes and nothing in between. The green
    /// button switches them. Small shows the sidebar as icons so every
    /// Processes column still fits.
    enum WindowSize: String {
        case small, large

        var preferred: NSSize {
            self == .large ? NSSize(width: 1360, height: 840) : NSSize(width: 1120, height: 720)
        }

        static var current: WindowSize {
            get { UserDefaults.standard.string(forKey: "windowSize").flatMap(WindowSize.init) ?? .large }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: "windowSize") }
        }
    }

    /// The current mode's size, shrunk to fit a smaller screen.
    static func windowSize(on screen: NSScreen?) -> NSSize {
        let preferred = WindowSize.current.preferred
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame.size else { return preferred }
        return NSSize(width: min(preferred.width, visible.width - 40), height: min(preferred.height, visible.height - 40))
    }

    @objc func toggleWindowSize() {
        WindowSize.current = WindowSize.current == .large ? .small : .large
        AppState.shared.sidebarExpanded = WindowSize.current == .large
        applyWindowSize(animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// Sizes the window for its screen, keeps its top-left corner, and pulls it
    /// back inside the screen if it would overflow.
    private func applyWindowSize(animate: Bool) {
        let size = Self.windowSize(on: window.screen)
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        }
        window.lockContentSize(size, resize: false)
        guard frame != window.frame else { return }
        window.setFrame(frame, display: true, animate: animate)
    }

    func windowDidChangeScreen(_ notification: Notification) {
        applyWindowSize(animate: false)
    }

    private func buildWindow() {
        // Two designed sizes, switched by the green button; no free resizing.
        let window = TwoSizeWindow(
            contentRect: NSRect(origin: .zero, size: Self.windowSize(on: NSScreen.main)),
            // .resizable keeps the green button active; the locked min/max size
            // stops the edges from resizing.
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Task Manager"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // Deliberately NOT movableByWindowBackground: it makes AppKit claim drags that
        // start anywhere over the content, which steals every column-divider drag in
        // the table headers and moves the window instead of resizing the column. The
        // transparent titlebar still drags the window normally.
        window.isMovableByWindowBackground = false
        window.collectionBehavior.formUnion([.fullScreenNone, .fullScreenDisallowsTiling])
        AppState.shared.sidebarExpanded = WindowSize.current == .large
        window.onZoom = { [weak self] in self?.toggleWindowSize() }
        window.contentView = NSHostingView(rootView: RootView())
        window.setFrameAutosaveName("TaskManagerMainWindow")
        window.center()
        // Restores the last position only; an older build may have saved another size.
        window.setFrameUsingName("TaskManagerMainWindow")
        window.level = AppState.shared.alwaysOnTop ? .floating : .normal
        window.isReleasedWhenClosed = false
        window.delegate = self
        self.window = window
        applyWindowSize(animate: false)
        #if DEBUG
        DebugSnapshot.scheduleIfRequested(window: window)
        #endif
    }

    // MARK: - Menus

    private func buildMenus() {
        let main = NSMenu()

        // App
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Task Manager", action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Task Manager", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Task Manager", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        // File
        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Run new task…", action: #selector(runNewTask), keyEquivalent: "n")
        let endTask = fileMenu.addItem(withTitle: "End task", action: #selector(endTask), keyEquivalent: "\u{8}")
        endTask.keyEquivalentModifierMask = []
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        // View
        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        let refresh = viewMenu.addItem(withTitle: "Refresh now", action: #selector(refreshNow), keyEquivalent: String(format: "%C", 0xF708))
        refresh.keyEquivalentModifierMask = []
        viewMenu.addItem(.separator())
        let speed = NSMenuItem(title: "Update speed", action: nil, keyEquivalent: "")
        let speedMenu = NSMenu(title: "Update speed")
        for option in UpdateSpeed.allCases {
            let item = speedMenu.addItem(withTitle: option.title, action: #selector(setUpdateSpeed(_:)), keyEquivalent: "")
            item.representedObject = option
        }
        speed.submenu = speedMenu
        viewMenu.addItem(speed)
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Toggle Sidebar", action: #selector(toggleSidebar), keyEquivalent: "s")
        viewItem.submenu = viewMenu
        main.addItem(viewItem)

        // Window
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Switch Window Size", action: #selector(toggleWindowSize), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Always on Top", action: #selector(toggleAlwaysOnTop), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        // Help
        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: "Help")
        helpMenu.addItem(withTitle: "Task Manager Help", action: #selector(showHelp), keyEquivalent: "?")
        helpItem.submenu = helpMenu
        main.addItem(helpItem)
        NSApp.helpMenu = helpMenu

        NSApp.mainMenu = main
    }

    // MARK: - Validation

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(endTask):
            return AppState.shared.selectedPID != nil
        case #selector(setUpdateSpeed(_:)):
            let speed = item.representedObject as? UpdateSpeed
            item.state = speed == UpdateSpeed.current ? .on : .off
            return true
        case #selector(toggleAlwaysOnTop):
            item.state = AppState.shared.alwaysOnTop ? .on : .off
            return true
        default:
            return true
        }
    }

    // MARK: - Actions

    @objc private func runNewTask() {
        NotificationCenter.default.post(name: .runNewTaskRequested, object: nil)
    }

    @objc private func endTask() {
        guard let pid = AppState.shared.selectedPID else { return }
        TaskCommands.endTask(pid: pid, in: window)
    }

    @objc private func refreshNow() {
        SystemMonitor.shared.refreshNow()
        NotificationCenter.default.post(name: .energyRefreshRequested, object: nil)
    }

    @objc private func setUpdateSpeed(_ sender: NSMenuItem) {
        guard let speed = sender.representedObject as? UpdateSpeed else { return }
        AppDelegate.apply(speed)
    }

    /// Shared by the View menu and Settings' radio group so both stay in
    /// agreement with each other and with the persisted state.
    @MainActor
    static func apply(_ speed: UpdateSpeed) {
        AppState.shared.isPaused = (speed == .paused)
        if let interval = speed.interval {
            AppState.shared.updateInterval = interval
        }
        SystemMonitor.shared.start(interval: AppState.shared.updateInterval)
    }

    @objc private func toggleSidebar() {
        AppState.shared.sidebarExpanded.toggle()
    }

    @objc private func toggleAlwaysOnTop() {
        AppState.shared.alwaysOnTop.toggle()
    }

    @objc private func openSettings() {
        RootView.settingsRequested.send()
    }

    @objc private func showAbout() {
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc private func showHelp() {
        let alert = NSAlert()
        alert.messageText = "Task Manager"
        alert.informativeText = """
        Select a process and use File ▸ End task to terminate it.
        Press F5 to refresh immediately, or set View ▸ Update speed.
        """
        alert.runModal()
    }
}

/// The four rates the Windows Task Manager offers in View ▸ Update speed.
enum UpdateSpeed: CaseIterable, Equatable {
    case high, normal, low, paused

    var title: String {
        switch self {
        case .high: return "High"
        case .normal: return "Normal"
        case .low: return "Low"
        case .paused: return "Paused"
        }
    }

    /// nil for `.paused`: there is no interval, sampling stops entirely.
    var interval: TimeInterval? {
        switch self {
        case .high: return 0.5
        case .normal: return 1.0
        case .low: return 2.0
        case .paused: return nil
        }
    }

    /// The speed that matches the app's current persisted state.
    @MainActor
    static var current: UpdateSpeed {
        if AppState.shared.isPaused { return .paused }
        return allCases.first { $0.interval == AppState.shared.updateInterval } ?? .normal
    }
}

/// A window with only the app's two sizes: the green button switches them,
/// and the edges do not resize.
final class TwoSizeWindow: NSWindow {
    var onZoom: (() -> Void)?
    override func zoom(_ sender: Any?) { onZoom?() }

    func lockContentSize(_ size: NSSize, resize: Bool = true) {
        contentMinSize = size
        contentMaxSize = size
        if resize { setContentSize(size) }
    }
}
