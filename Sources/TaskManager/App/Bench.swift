import Foundation
import QuartzCore

/// Launch timing, printed to stderr only when TM_BENCH=1. Used to measure the
/// launch → first populated process list path; silent and free otherwise.
enum Bench {
    static let enabled = ProcessInfo.processInfo.environment["TM_BENCH"] == "1"
    static let launch = CACurrentMediaTime()

    static func mark(_ label: String) {
        guard enabled else { return }
        FileHandle.standardError.write(Data(String(format: "[bench] %7.1f ms  %@\n", (CACurrentMediaTime() - launch) * 1000, label).utf8))
    }

    /// Times `work` and prints its duration under `label`.
    static func time<T>(_ label: String, _ work: () -> T) -> T {
        guard enabled else { return work() }
        let start = CACurrentMediaTime()
        let result = work()
        FileHandle.standardError.write(Data(String(format: "[bench]   %@: %.1f ms\n", label, (CACurrentMediaTime() - start) * 1000).utf8))
        return result
    }
}

#if DEBUG
import AppKit
import QuartzCore

/// Debug builds only: TM_SNAPSHOT=/path.png renders the window to a PNG after a
/// few seconds (layout check without screen access). TM_TAB picks a tab by its
/// title, TM_SELECT selects the first row whose name contains the text, and
/// TM_INSPECT=1 opens the inspector.
@MainActor
enum DebugSnapshot {
    static func scheduleIfRequested(window: NSWindow) {
        let env = ProcessInfo.processInfo.environment
        guard let out = env["TM_SNAPSHOT"] else { return }
        if let tab = env["TM_TAB"].flatMap(Tab.init(rawValue:)) { AppState.shared.tab = tab }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if let needle = env["TM_SELECT"] { select(needle) }
            if env["TM_INSPECT"] == "1" { AppState.shared.showInspector = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                guard let view = window.contentView,
                      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
                view.layoutSubtreeIfNeeded()
                view.display()
                CATransaction.flush()
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
                exit(0)
            }
        }
    }

    private static func select(_ needle: String) {
        let monitor = SystemMonitor.shared
        switch AppState.shared.tab {
        case .startupApps:
            TabSelectionBridge.shared.selectedStartupID = monitor.startupItems.first { $0.name.localizedCaseInsensitiveContains(needle) }?.id
        case .services:
            TabSelectionBridge.shared.selectedServiceLabel = monitor.services.first { $0.label.localizedCaseInsensitiveContains(needle) }?.label
        default:
            AppState.shared.selectedPID = DetailsView.flatten(monitor.processes).first { $0.displayName.localizedCaseInsensitiveContains(needle) }?.pid
        }
    }
}
#endif
