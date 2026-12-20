import Foundation
import ServiceManagement

/// The background helper that owns ⌘⇧Esc, so the shortcut works after Task
/// Manager quits. macOS starts it at login; it uses no CPU while it waits.
enum HotKeyLauncher {
    static let service = SMAppService.loginItem(identifier: "io.github.b1g77.taskmanager.launcher")
    private static let wantedKey = "hotKeyWhenQuit"

    /// The user's choice in Settings; on by default.
    static var wanted: Bool {
        get { UserDefaults.standard.object(forKey: wantedKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: wantedKey) }
    }

    /// Registers or removes the helper to match `wanted`. Returns macOS's error text.
    @discardableResult
    static func sync() -> String? {
        // An earlier build registered the whole app as a login item instead.
        if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
        do {
            if wanted, service.status != .enabled { try service.register() }
            if !wanted, service.status != .notRegistered { try service.unregister() }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
