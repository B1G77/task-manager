import AppKit
import ServiceManagement

/// The background helper that owns ⌘⇧Esc, so the shortcut works after Task
/// Manager quits. It runs as a per-user launch agent: launchd starts it at login
/// and restarts it if it crashes. It uses no CPU while it waits.
///
/// A launch agent, not SMAppService.loginItem: macOS ties a login item to the
/// exact signature of the build that registered it, and refuses to start an
/// ad-hoc signed helper after any rebuild ("Launch Constraint Violation").
enum HotKeyLauncher {
    private static let label = "io.github.b1g77.taskmanager.hotkey"
    private static let helperBundleID = "io.github.b1g77.taskmanager.launcher"
    private static let wantedKey = "hotKeyWhenQuit"
    /// Every change runs here, one at a time, so a launch-time sync and a
    /// Settings change never interleave.
    private static let queue = DispatchQueue(label: "TaskManager.hotkey-helper", qos: .utility)

    /// The user's choice in Settings; on by default.
    static var wanted: Bool {
        get { UserDefaults.standard.object(forKey: wantedKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: wantedKey) }
    }

    static var helperRunning: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: helperBundleID).contains { !$0.isTerminated }
    }

    /// Installs, updates or removes the helper to match `wanted`, off the main
    /// thread. `enableIfDisabled` is true only when the user switches it on in
    /// Settings; otherwise a Disable from the Startup apps tab is respected.
    /// The completion runs on the main thread with an error text, or nil.
    static func sync(enableIfDisabled: Bool = false, completion: @escaping (String?) -> Void) {
        queue.async {
            let result = reconcile(enableIfDisabled: enableIfDisabled)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    private static var helperBinary: String {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/LoginItems/Task Manager Launcher.app/Contents/MacOS/TaskManagerLauncher")
            .path
    }

    private static var domain: String { "gui/\(getuid())" }
    private static var service: String { "\(domain)/\(label)" }

    private static func reconcile(enableIfDisabled: Bool) -> String? {
        removeEarlierRegistrations()

        guard let loaded = loadState() else { return unknownState }
        guard wanted else {
            if loaded {
                launchctl(["bootout", service])
                if loadState() != false { return "Could not stop the ⌘⇧Esc helper." }
            }
            if FileManager.default.fileExists(atPath: plistURL.path) {
                do { try FileManager.default.removeItem(at: plistURL) } catch {
                    return "Could not remove the ⌘⇧Esc helper: \(error.localizedDescription)"
                }
            }
            return nil
        }

        if isDisabled {
            guard enableIfDisabled else {
                return "Turned off in Startup apps, so ⌘⇧Esc works only while Task Manager is open."
            }
            launchctl(["enable", service])
        }

        let desired = agentPlist()
        if NSDictionary(contentsOf: plistURL) == desired, loaded {
            // Starts the helper only if it is not running.
            if launchctl(["kickstart", service]).status == 0 { return nil }
        }
        // New install, moved app or new build: replace the loaded job.
        if loaded {
            launchctl(["bootout", service])
            if loadState() != false { return "Could not restart the ⌘⇧Esc helper." }
        }
        do {
            try FileManager.default.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try desired.write(to: plistURL)
        } catch {
            return "Could not save the ⌘⇧Esc helper: \(error.localizedDescription)"
        }
        let status = launchctl(["bootstrap", domain, plistURL.path]).status
        return status == 0 ? nil : "macOS did not start the ⌘⇧Esc helper (launchctl error \(status))."
    }

    /// true when launchd has the job, false when it does not (launchctl exit
    /// 113, "Could not find service"), nil when the query itself failed.
    private static func loadState() -> Bool? {
        switch launchctl(["print", service]).status {
        case 0: true
        case 113: false
        default: nil
        }
    }

    private static let unknownState = "Could not check the ⌘⇧Esc helper with launchctl."

    /// launchctl keeps a Disable (from the Startup apps tab) across restarts.
    private static var isDisabled: Bool {
        let output = launchctl(["print-disabled", domain]).output
        return output.split(separator: "\n").contains {
            $0.contains("\"\(label)\"") && ($0.contains("=> disabled") || $0.contains("=> true"))
        }
    }

    private static func agentPlist() -> NSDictionary {
        // The build stamp changes the file on every new build, which makes
        // reconcile() restart the helper with the new binary.
        let modified = (try? FileManager.default.attributesOfItem(atPath: helperBinary)[.modificationDate] as? Date)?
            .timeIntervalSince1970 ?? 0
        return [
            "Label": label,
            "ProgramArguments": [helperBinary],
            "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false],
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua",
            "EnvironmentVariables": ["TM_HELPER_BUILD": String(Int(modified))],
        ]
    }

    /// Earlier builds registered the app, then the helper, with SMAppService.
    private static func removeEarlierRegistrations() {
        for item in [SMAppService.mainApp, SMAppService.loginItem(identifier: helperBundleID)]
        where item.status != .notRegistered {
            try? item.unregister()
        }
    }

    @discardableResult
    private static func launchctl(_ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        } catch {
            return (-1, "")
        }
    }
}
