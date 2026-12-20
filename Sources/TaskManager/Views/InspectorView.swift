import AppKit
import SwiftUI

/// The trailing inspector: explains the selected process, startup item or
/// service in plain language — what it is, which app it belongs to, who signed
/// it and how it starts. Follows the selection of whichever tab is showing.
struct InspectorView: View {
    @ObservedObject private var state = AppState.shared
    @ObservedObject private var monitor = SystemMonitor.shared
    @ObservedObject private var bridge = TabSelectionBridge.shared

    @State private var identity: ItemIdentity?
    @State private var resolvedKey: String?

    init() {}

    var body: some View {
        let target = currentTarget
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let target {
                    if let identity, resolvedKey == target.key {
                        content(identity)
                    } else {
                        loading(target)
                    }
                } else {
                    emptyState
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Tone.primary)
        }
        .scrollContentBackground(.hidden)
        .task(id: target?.key) {
            guard let target else { return }
            let resolved = await Task.detached(priority: .userInitiated) { target.resolve() }.value
            // A newer selection cancelled this lookup; its own task shows the result.
            guard !Task.isCancelled else { return }
            identity = resolved
            resolvedKey = target.key
        }
    }

    // MARK: - States

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "info.circle")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Tone.tertiary)
            Text("Nothing selected")
                .font(.headline)
            Text("Select a process, startup item or service to see what it is and which app it belongs to.")
                .font(.callout)
                .foregroundStyle(Tone.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    private func loading(_ target: Target) -> some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Looking up \(target.title)…")
                .font(.callout)
                .foregroundStyle(Tone.secondary)
        }
        .padding(.top, 24)
    }

    // MARK: - Content

    @ViewBuilder
    private func content(_ id: ItemIdentity) -> some View {
        header(id)

        if let warning = id.warning {
            Card(tint: .orange) {
                Label {
                    Text(warning).font(.callout).foregroundStyle(Tone.primary).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
        }

        InspectorSection("What it is") {
            Text(id.summary)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if let source = id.summarySource {
                Text(source).font(.caption).foregroundStyle(Tone.tertiary)
            }
        }

        if let app = id.parentApp {
            InspectorSection("Belongs to") {
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                        .resizable()
                        .frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name).font(.callout.weight(.semibold))
                        Text(app.version.isEmpty ? app.bundleID : "Version \(app.version)")
                            .font(.caption)
                            .foregroundStyle(Tone.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Button {
                        ProcessActions.revealInFinder(app.path)
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                    }
                    .buttonStyle(.glass)
                    .help("Show \(app.name) in Finder")
                }
                Text(reasonText(id.parentReason))
                    .font(.caption)
                    .foregroundStyle(Tone.tertiary)
            }
        }

        if let developer = id.developer {
            InspectorSection("Developer") {
                HStack(spacing: 8) {
                    Image(systemName: trustSymbol(developer.trust))
                        .foregroundStyle(trustColor(developer.trust))
                    Text(developer.name).font(.callout)
                    Spacer(minLength: 0)
                }
                Text(trustText(developer))
                    .font(.caption)
                    .foregroundStyle(Tone.tertiary)
            }
        }

        if !id.launchFacts.isEmpty {
            InspectorSection("How it starts") {
                ForEach(id.launchFacts, id: \.self) { fact in
                    Label(fact, systemImage: "circle.fill")
                        .labelStyle(DotLabelStyle())
                        .font(.callout)
                }
            }
        }

        if !id.facts.isEmpty {
            InspectorSection("Details") {
                ForEach(id.facts, id: \.self) { fact in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fact.label).font(.caption).foregroundStyle(Tone.secondary)
                        Text(fact.value)
                            .font(fact.value.hasPrefix("/") ? .system(.caption, design: .monospaced) : .callout)
                            .textSelection(.enabled)
                            .lineLimit(4)
                            .truncationMode(.middle)
                    }
                }
            }
        }

        HStack(spacing: 8) {
            if let path = id.revealPath {
                Button { ProcessActions.revealInFinder(path) } label: {
                    Label("Show in Finder", systemImage: "folder").foregroundStyle(Tone.primary)
                }
            }
            Button { ProcessActions.searchOnline(id.title) } label: {
                Label("Search online", systemImage: "magnifyingglass").foregroundStyle(Tone.primary)
            }
        }
        .buttonStyle(.glass)
        .controlSize(.small)
    }

    private func header(_ id: ItemIdentity) -> some View {
        HStack(alignment: .center, spacing: 12) {
            icon(for: id)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(id.title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                    .textSelection(.enabled)
                Text(id.kindLabel)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Tone.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(.white.opacity(0.08), in: Capsule())
            }
        }
    }

    @ViewBuilder
    private func icon(for id: ItemIdentity) -> some View {
        if let app = id.parentApp {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable()
        } else {
            Image(systemName: id.developer?.trust == .apple ? "apple.logo" : "gearshape.2")
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(Tone.secondary)
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    // MARK: - Wording

    private func reasonText(_ reason: String?) -> String {
        switch reason {
        case "path": return "Found from its location inside the app."
        case "bundle ID": return "The item's settings name this app as its owner."
        case "same developer": return "Signed by the same developer as this app, so it probably came with it."
        default: return ""
        }
    }

    private func trustSymbol(_ trust: ItemIdentity.Trust) -> String {
        switch trust {
        case .apple, .identified: return "checkmark.seal.fill"
        case .adHoc, .unsigned, .unknown: return "exclamationmark.triangle.fill"
        }
    }

    private func trustColor(_ trust: ItemIdentity.Trust) -> Color {
        switch trust {
        case .apple, .identified: return .green
        case .adHoc, .unsigned, .unknown: return .orange
        }
    }

    private func trustText(_ developer: ItemIdentity.Developer) -> String {
        switch developer.trust {
        case .apple: return "Signed by Apple. Part of macOS or an Apple app."
        case .identified: return "Signed by an identified developer, verified with Apple's certificate" + (developer.teamID.map { " (team \($0))" } ?? "") + "."
        case .adHoc: return "Signed on this Mac only, not by an identified developer."
        case .unsigned: return "Not signed. macOS cannot confirm who made it."
        case .unknown: return "The signature names this developer, but it does not check out against Apple's certificates."
        }
    }

    // MARK: - Target

    /// What the inspector shows, taken from the selection of the visible tab.
    struct Target: @unchecked Sendable {
        enum Kind { case process(ProcRow), login(name: String, path: String), launch(path: String, name: String, isService: Bool) }
        let kind: Kind
        let key: String
        let title: String

        func resolve() -> ItemIdentity {
            switch kind {
            case .process(let row): return IdentityResolver.process(row)
            case .login(let name, let path): return IdentityResolver.loginItem(name: name, path: path)
            case .launch(let path, let name, let isService): return IdentityResolver.launchItem(plistPath: path, displayName: name, isService: isService)
            }
        }
    }

    private var currentTarget: Target? {
        switch state.tab {
        case .processes, .details, .users, .energy:
            guard let pid = state.selectedPID,
                  let row = DetailsView.flatten(monitor.processes).first(where: { $0.pid == pid })
            else { return nil }
            return Target(kind: .process(row), key: "p\(pid)-\(row.startTime.timeIntervalSince1970)", title: row.displayName)
        case .startupApps:
            guard let id = bridge.selectedStartupID,
                  let row = monitor.startupItems.first(where: { $0.id == id })
            else { return nil }
            let kind: Target.Kind = row.isLoginItem
                ? .login(name: row.name, path: row.path)
                : .launch(path: row.path, name: row.name, isService: false)
            return Target(kind: kind, key: "s\(row.path)", title: row.name)
        case .services:
            guard let label = bridge.selectedServiceLabel,
                  let row = monitor.services.first(where: { $0.label == label }),
                  !row.plistPath.isEmpty
            else { return nil }
            return Target(kind: .launch(path: row.plistPath, name: row.displayName, isService: true), key: "v\(row.plistPath)", title: row.displayName)
        case .performance, .appHistory:
            return nil
        }
    }
}

// MARK: - Building blocks

private struct InspectorSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(Tone.secondary)
            Card { VStack(alignment: .leading, spacing: 8) { content } }
        }
    }
}

private struct Card<Content: View>: View {
    var tint: Color = .white
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(tint == .white ? 0.05 : 0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(tint.opacity(tint == .white ? 0.08 : 0.3), lineWidth: 1)
            )
    }
}

private struct DotLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(Color.accentColor).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
            configuration.title.foregroundStyle(Tone.primary)
        }
    }
}

/// Explicit text tones for the inspector. Hierarchical styles turn vibrant on
/// glass, which can fall below comfortable contrast over a dark backdrop.
private enum Tone {
    static let primary = adaptive(0.93, light: 0.88)
    static let secondary = adaptive(0.62, light: 0.6)
    static let tertiary = adaptive(0.45, light: 0.45)

    /// White text in dark appearance, black in light, at the given opacity.
    private static func adaptive(_ dark: CGFloat, light: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(white: 1, alpha: dark)
                : NSColor(white: 0, alpha: light)
        })
    }
}
