import AppKit
import Foundation
import Security

/// A plain-language answer to "what is this, and which app does it belong to?"
/// for a process, a login item, a launch agent/daemon or a service.
struct ItemIdentity: Equatable {
    struct AppRef: Equatable {
        var name: String
        var bundleID: String
        var path: String
        var version: String
    }

    enum Trust: Equatable {
        case apple, identified, adHoc, unsigned, unknown
    }

    struct Developer: Equatable {
        var name: String
        var teamID: String?
        var trust: Trust
    }

    struct Fact: Equatable, Hashable {
        var label: String
        var value: String
    }

    var title: String
    var kindLabel: String
    var summary: String
    var summarySource: String?
    var parentApp: AppRef?
    /// How the parent app was found: "path", "bundle ID" or "same developer".
    var parentReason: String?
    var developer: Developer?
    var launchFacts: [String] = []
    var facts: [Fact] = []
    var warning: String?
    var revealPath: String?
}

/// Builds `ItemIdentity` values. Every input comes from local files and APIs —
/// nothing leaves the Mac. Slow work (code signatures, the app index) runs off
/// the main thread; callers use `Task.detached`.
enum IdentityResolver {

    // MARK: - Entry points

    static func process(_ row: ProcRow) -> ItemIdentity {
        var id = ItemIdentity(
            title: row.displayName,
            kindLabel: row.kind == .app ? "App" : (row.kind == .system ? "System process" : "Background process"),
            summary: ""
        )
        let path = row.path
        id.revealPath = path.isEmpty ? nil : path

        let app = path.isEmpty ? nil : enclosingApp(of: path)
        if let app {
            id.parentApp = app
            id.parentReason = "path"
        }
        id.developer = developer(of: app?.path ?? path)

        if id.parentApp == nil, let teamID = id.developer?.teamID, let match = AppIndex.app(forTeam: teamID) {
            id.parentApp = match
            id.parentReason = "same developer"
        }

        (id.summary, id.summarySource) = describe(name: row.name, path: path, app: id.parentApp, reason: id.parentReason, isMainExecutable: isMainExecutable(path, of: app))

        id.facts = [
            .init(label: "Process name", value: row.name),
            .init(label: "PID", value: String(row.pid)),
            .init(label: "User", value: row.user),
            .init(label: "Started", value: row.startTime.formatted(date: .abbreviated, time: .shortened)),
        ]
        if let app = id.parentApp, id.parentReason == "path" {
            id.facts.append(.init(label: "Bundle ID", value: app.bundleID))
        }
        if !path.isEmpty { id.facts.append(.init(label: "Path", value: path)) }
        if path.isEmpty {
            id.warning = "macOS does not let Task Manager read this process's location, because it belongs to another user or to the system."
        }
        return id
    }

    static func loginItem(name: String, path: String) -> ItemIdentity {
        var id = ItemIdentity(title: name, kindLabel: "Login item", summary: "")
        let exists = !path.isEmpty && path != "missing value" && FileManager.default.fileExists(atPath: path)
        id.launchFacts = ["Opens automatically when you log in", "Installed for your user account"]

        guard exists else {
            id.summary = "An app that macOS opens when you log in."
            id.warning = "macOS cannot find the app for this login item. It was probably deleted or moved. Use Disable to remove the leftover entry."
            id.facts = [.init(label: "Path", value: path == "missing value" ? "Not found" : path)]
            return id
        }

        id.revealPath = path
        id.parentApp = enclosingApp(of: path) ?? appRef(atBundlePath: path)
        id.parentReason = "path"
        id.developer = developer(of: path)
        if let app = id.parentApp {
            id.summary = "Opens \(app.name) automatically when you log in."
        } else {
            (id.summary, id.summarySource) = describe(name: name, path: path, app: nil, reason: nil, isMainExecutable: true)
        }
        id.facts = [.init(label: "Path", value: path)]
        if let app = id.parentApp { id.facts.insert(.init(label: "Bundle ID", value: app.bundleID), at: 0) }
        return id
    }

    /// The file whose icon best shows a startup item: the app it belongs to (by
    /// bundle ID or by location). nil for plain programs and scripts, which get
    /// the standard program icon.
    static func iconPath(forStartupPath path: String) -> String? {
        guard path.hasSuffix(".plist") else {
            return FileManager.default.fileExists(atPath: path) ? path : nil
        }
        let plist = NSDictionary(contentsOfFile: path) as? [String: Any] ?? [:]
        let associated = (plist["AssociatedBundleIdentifiers"] as? [String]) ?? (plist["AssociatedBundleIdentifiers"] as? String).map { [$0] } ?? []
        for bundleID in associated {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) { return url.path }
        }
        guard let program = plist["Program"] as? String ?? (plist["ProgramArguments"] as? [String])?.first else { return nil }
        return enclosingApp(of: program)?.path
    }

    static func launchItem(plistPath: String, displayName: String, isService: Bool) -> ItemIdentity {
        let plist = NSDictionary(contentsOfFile: plistPath) as? [String: Any] ?? [:]
        let label = plist["Label"] as? String ?? ((plistPath as NSString).lastPathComponent as NSString).deletingPathExtension
        var program = plist["Program"] as? String ?? (plist["ProgramArguments"] as? [String])?.first

        // BundleProgram is relative to the app that registered the item (SMAppService).
        let associated = (plist["AssociatedBundleIdentifiers"] as? [String]) ?? (plist["AssociatedBundleIdentifiers"] as? String).map { [$0] } ?? []
        var app: ItemIdentity.AppRef?
        var reason: String?
        for bundleID in associated {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
               let ref = appRef(atBundlePath: url.path) {
                app = ref
                reason = "bundle ID"
                break
            }
        }
        if let relative = plist["BundleProgram"] as? String, program == nil, let app {
            program = (app.path as NSString).appendingPathComponent(relative)
        }

        let isDaemon = plistPath.contains("/LaunchDaemons/")
        var id = ItemIdentity(
            title: displayName,
            kindLabel: isService ? (isDaemon ? "System service (launch daemon)" : "Service (launch agent)") : (isDaemon ? "Launch daemon" : "Launch agent"),
            summary: ""
        )

        if app == nil, let program, let enclosing = enclosingApp(of: program) {
            app = enclosing
            reason = "path"
        }
        let signedPath = program.flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil }
        id.developer = signedPath.flatMap { developer(of: $0) }
        if app == nil, let teamID = id.developer?.teamID, let match = AppIndex.app(forTeam: teamID) {
            app = match
            reason = "same developer"
        }
        id.parentApp = app
        id.parentReason = reason

        let executableName = program.map { ($0 as NSString).lastPathComponent } ?? label
        (id.summary, id.summarySource) = describe(name: executableName, path: program ?? plistPath, app: app, reason: reason, isMainExecutable: false)
        id.launchFacts = launchFacts(plist, plistPath: plistPath, isDaemon: isDaemon)
        id.revealPath = plistPath

        if let program, !program.hasPrefix("/usr/bin/"), !program.hasPrefix("/bin/"),
           program.hasPrefix("/"), !FileManager.default.fileExists(atPath: program) {
            id.warning = "The program this item starts is missing (\(program)). The app that installed it was probably deleted. You can disable this item."
        }

        id.facts = [.init(label: "Label", value: label)]
        if let program { id.facts.append(.init(label: "Runs", value: program)) }
        id.facts.append(.init(label: "Defined in", value: plistPath))
        return id
    }

    // MARK: - Description

    /// The best plain-language description available, and where it came from.
    private static func describe(name: String, path: String, app: ItemIdentity.AppRef?, reason: String?, isMainExecutable: Bool) -> (String, String?) {
        if let known = KnownProcesses.description(for: name) {
            return (known, nil)
        }
        if let manual = manualSummary(for: name) {
            return (manual, "From the macOS manual page for \(name)")
        }
        if let app {
            if isMainExecutable {
                return ("The \(app.name) app\(category(of: app).map { ", " + $0 } ?? "").", nil)
            }
            switch reason {
            case "same developer":
                return ("Probably part of \(app.name): it is signed by the same developer.", nil)
            case "bundle ID":
                return ("A background helper of \(app.name), according to the item's own settings.", nil)
            default:
                return ("A helper of \(app.name). It does background work for the app.", nil)
            }
        }
        if let framework = frameworkName(in: path) {
            return ("Part of macOS: a background component of the \(framework) system framework.", nil)
        }
        if path.hasPrefix("/System/") || path.hasPrefix("/usr/libexec/") || path.hasPrefix("/usr/sbin/") || path.hasPrefix("/sbin/") {
            return ("A built-in macOS system component.", nil)
        }
        if path.hasPrefix("/Library/PrivilegedHelperTools/") {
            return ("A privileged helper tool. A third-party app installed it so it can do tasks that need administrator rights.", nil)
        }
        if path.hasPrefix("/opt/homebrew/") || path.hasPrefix("/usr/local/") {
            return ("A command-line program installed with Homebrew or another package manager.", nil)
        }
        return ("No description is available for this item.", nil)
    }

    /// `.Nd` (mdoc) or `name \- text` (man) from the local manual pages.
    private static func manualSummary(for name: String) -> String? {
        guard !name.isEmpty, !name.contains("/") else { return nil }
        for section in ["8", "1", "5"] {
            let file = "/usr/share/man/man\(section)/\(name).\(section)"
            guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { continue }
            // Only the NAME line: ".Nd text" (mdoc) or "name \- text" (man).
            let lines = Array(text.split(separator: "\n").prefix(150))
            for (index, line) in lines.enumerated() {
                var candidate: Substring?
                if line == ".Nd" || line.hasPrefix(".Nd ") {
                    candidate = line.dropFirst(3)
                    // Some pages continue the text on the next lines, e.g. ".Tn NFS" + "server daemon".
                    if candidate!.trimmingCharacters(in: .whitespaces).isEmpty {
                        let following = lines[(index + 1)...].prefix(4).prefix { !$0.hasPrefix(".Sh") }
                        candidate = Substring(following.map { line in
                            line.hasPrefix(".") ? line.split(separator: " ").dropFirst().joined(separator: " ") : String(line)
                        }.joined(separator: " "))
                    }
                } else if line.hasPrefix(name), let range = line.range(of: " \\- ") {
                    candidate = line[range.upperBound...]
                }
                if let candidate, let summary = sentence(String(candidate)) {
                    return summary
                }
            }
        }
        return nil
    }

    private static func sentence(_ text: String) -> String? {
        var cleaned = text
        // An inline roff comment runs from \" to the end of the line.
        if let comment = cleaned.range(of: "\\\"", options: .literal) {
            cleaned = String(cleaned[..<comment.lowerBound])
        }
        for escape in ["\\fB", "\\fI", "\\fR", "\\fP", "\\&", "\""] {
            cleaned = cleaned.replacingOccurrences(of: escape, with: "", options: .literal)
        }
        let trimmed = String(cleaned.trimmingCharacters(in: .whitespaces).prefix(300))
        guard let first = trimmed.first else { return nil }
        let body = first.uppercased() + trimmed.dropFirst()
        return body.hasSuffix(".") ? body : body + "."
    }

    private static func frameworkName(in path: String) -> String? {
        guard let range = path.range(of: ".framework/") else { return nil }
        let before = path[..<range.lowerBound]
        return before.split(separator: "/").last.map(String.init)
    }

    private static func category(of app: ItemIdentity.AppRef) -> String? {
        guard let bundle = Bundle(path: app.path),
              let raw = bundle.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
        else { return nil }
        let words = raw.replacingOccurrences(of: "public.app-category.", with: "").replacingOccurrences(of: "-", with: " ")
        return "a \(words) app"
    }

    // MARK: - Launch facts

    private static func launchFacts(_ plist: [String: Any], plistPath: String, isDaemon: Bool) -> [String] {
        var facts: [String] = []
        if plist["RunAtLoad"] as? Bool == true {
            facts.append(isDaemon ? "Starts when the Mac starts up" : "Starts when you log in")
        }
        if plist["KeepAlive"] as? Bool == true {
            facts.append("Restarted automatically if it quits")
        } else if plist["KeepAlive"] is [String: Any] {
            facts.append("Restarted automatically under certain conditions")
        }
        if let interval = plist["StartInterval"] as? Int {
            facts.append(interval % 60 == 0 ? "Runs every \(interval / 60) min" : "Runs every \(interval) seconds")
        }
        if plist["StartCalendarInterval"] != nil { facts.append("Runs on a schedule") }
        if plist["WatchPaths"] != nil || plist["QueueDirectories"] != nil { facts.append("Runs when certain files change") }
        if plist["MachServices"] != nil, plist["RunAtLoad"] as? Bool != true {
            facts.append("Starts on demand, when another program asks for it")
        }
        if plistPath.hasPrefix(NSHomeDirectory()) {
            facts.append("Installed for your user account only")
        } else if plistPath.hasPrefix("/System/") {
            facts.append("Part of macOS")
        } else {
            facts.append("Installed for all users of this Mac")
        }
        if isDaemon {
            let user = plist["UserName"] as? String
            facts.append(user == nil || user == "root" ? "Runs as root (administrator)" : "Runs as the system account \(user!)")
        }
        return facts
    }

    // MARK: - Apps

    /// The outermost `.app` bundle that contains `path`, so a helper deep inside
    /// Contents/Frameworks still maps to the app the user knows.
    static func enclosingApp(of path: String) -> ItemIdentity.AppRef? {
        guard let range = path.range(of: ".app/") ?? (path.hasSuffix(".app") ? path.range(of: ".app", options: .backwards) : nil) else {
            return nil
        }
        return appRef(atBundlePath: String(path[..<range.upperBound]).trimmingCharacters(in: CharacterSet(charactersIn: "/")).prepending("/"))
    }

    private static func isMainExecutable(_ path: String, of app: ItemIdentity.AppRef?) -> Bool {
        guard let app, let bundle = Bundle(path: app.path) else { return false }
        return bundle.executablePath == path
    }

    static func appRef(atBundlePath path: String) -> ItemIdentity.AppRef? {
        guard path.hasSuffix(".app"), let bundle = Bundle(path: path) else { return nil }
        let info = bundle.infoDictionary ?? [:]
        let name = (bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String)
            ?? info["CFBundleDisplayName"] as? String
            ?? info["CFBundleName"] as? String
            ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        return ItemIdentity.AppRef(
            name: name,
            bundleID: bundle.bundleIdentifier ?? "",
            path: path,
            version: info["CFBundleShortVersionString"] as? String ?? ""
        )
    }

    // MARK: - Code signature

    /// Who signed the code at `path`. Reads the signature only (no full
    /// validation of every file), which is fast enough for an inspector.
    static func developer(of path: String) -> ItemIdentity.Developer? {
        guard !path.isEmpty else { return nil }
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &staticCode) == errSecSuccess,
              let code = staticCode
        else { return nil }

        var infoRef: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &infoRef) == errSecSuccess,
              let info = infoRef as? [String: Any]
        else { return ItemIdentity.Developer(name: "Not signed", teamID: nil, trust: .unsigned) }

        let teamID = info[kSecCodeInfoTeamIdentifier as String] as? String
        let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate] ?? []
        guard let leaf = certificates.first else {
            if info[kSecCodeInfoIdentifier as String] != nil {
                return ItemIdentity.Developer(name: "Not signed by a developer (ad-hoc)", teamID: nil, trust: .adHoc)
            }
            return ItemIdentity.Developer(name: "Not signed", teamID: nil, trust: .unsigned)
        }

        // The signing information is only what the file claims. Check it against
        // Apple's certificate chain before showing a trusted badge.
        if satisfies(code, "anchor apple") {
            return ItemIdentity.Developer(name: "Apple", teamID: teamID, trust: .apple)
        }
        let verified = satisfies(code, "anchor apple generic")
        var name = SecCertificateCopySubjectSummary(leaf) as String? ?? "Unknown developer"
        for prefix in ["Developer ID Application: ", "Apple Development: ", "Apple Distribution: ", "3rd Party Mac Developer Application: "] where name.hasPrefix(prefix) {
            name = String(name.dropFirst(prefix.count))
        }
        if let open = name.range(of: " (", options: .backwards), name.hasSuffix(")") {
            name = String(name[..<open.lowerBound])
        }
        return ItemIdentity.Developer(name: name, teamID: teamID, trust: verified ? .identified : .unknown)
    }

    /// Validates the code's signature (not every bundled resource, which would
    /// be slow for large apps) against a code requirement.
    private static func satisfies(_ code: SecStaticCode, _ requirementText: String) -> Bool {
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(requirementText as CFString, [], &requirement) == errSecSuccess,
              let requirement
        else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSDoNotValidateResources), requirement) == errSecSuccess
    }

    /// The team ID a file's signature claims, without validation. Only used to
    /// index installed apps; trust badges come from `developer(of:)`.
    static func claimedTeamID(of path: String) -> String? {
        var staticCode: SecStaticCode?
        var infoRef: CFDictionary?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &staticCode) == errSecSuccess,
              let code = staticCode,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &infoRef) == errSecSuccess
        else { return nil }
        return (infoRef as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }
}

// MARK: - Installed apps by signing team

/// Maps a signing team ID to an installed app, so a privileged helper or a
/// launch daemon outside any bundle can still name the app it came with.
/// Built once, lazily, off the main thread.
enum AppIndex {
    private static let lock = NSLock()
    private static var byTeam: [String: [ItemIdentity.AppRef]]?

    /// The installed app signed by `teamID` — only when exactly one app is, so a
    /// developer with several apps never produces a guess.
    static func app(forTeam teamID: String) -> ItemIdentity.AppRef? {
        lock.lock()
        defer { lock.unlock() }
        if byTeam == nil { byTeam = build() }
        guard let apps = byTeam?[teamID], apps.count == 1 else { return nil }
        return apps[0]
    }

    private static func build() -> [String: [ItemIdentity.AppRef]] {
        let folders = ["/Applications", "/Applications/Utilities", NSHomeDirectory() + "/Applications"]
        var result: [String: [ItemIdentity.AppRef]] = [:]
        for folder in folders {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            for name in names.sorted() where name.hasSuffix(".app") {
                let path = folder + "/" + name
                guard let team = IdentityResolver.claimedTeamID(of: path),
                      let ref = IdentityResolver.appRef(atBundlePath: path)
                else { continue }
                result[team, default: []].append(ref)
            }
        }
        return result
    }
}

private extension String {
    func prepending(_ prefix: String) -> String { hasPrefix(prefix) ? self : prefix + self }
}
