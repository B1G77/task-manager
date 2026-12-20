import Combine
import SwiftUI

/// A floating glass sidebar, a translucent content panel with its toolbar, and
/// the "what is this?" inspector, all over a blurred dark backdrop.
struct RootView: View {
    /// Lets the app menu open Settings, which is not a `Tab` case.
    static let settingsRequested = PassthroughSubject<Void, Never>()

    @ObservedObject private var state = AppState.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Settings is a gear pinned below the nav, not one of the tabs, so it
    /// needs its own selection state rather than a `Tab` case.
    @State private var showingSettings = false

    init() {}

    var body: some View {
        HStack(spacing: WinTheme.Metrics.panelGap) {
            Sidebar(showingSettings: $showingSettings)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            VStack(spacing: 0) {
                CommandBar(title: showingSettings ? "Settings" : state.tab.rawValue, showsActions: !showingSettings)
                content
            }
            .background(WinTheme.Palette.card(scheme))
            .clipShape(RoundedRectangle(cornerRadius: WinTheme.Metrics.cardCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: WinTheme.Metrics.cardCornerRadius, style: .continuous)
                    .strokeBorder(WinTheme.Palette.border(scheme), lineWidth: 1)
            )
            // The inspector floats over the table's right side, so the window keeps
            // its one size and no column is squeezed out.
            .overlay(alignment: .trailing) {
                // Settings has no inspector button, so the panel must not cover it.
                if state.showInspector && !showingSettings {
                    InspectorView()
                        .frame(width: 320)
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: .black.opacity(0.35), radius: 24, x: -4, y: 8)
                        .padding(.vertical, 10)
                        .padding(.trailing, 10)
                        .padding(.top, WinTheme.Metrics.commandBarHeight)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
        .padding(WinTheme.Metrics.panelGap)
        .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.12), value: state.showInspector)
        .background { Backdrop().ignoresSafeArea() }
        .frame(minWidth: 640, minHeight: 400)
        .onReceive(RootView.settingsRequested) { _ in
            showingSettings = true
        }
        .onChange(of: state.tab) { _, _ in
            showingSettings = false
        }
    }

    @ViewBuilder
    private var content: some View {
        if showingSettings {
            SettingsView()
        } else {
            switch state.tab {
            case .processes: ProcessesView()
            case .performance: PerformanceView()
            case .energy: EnergyView()
            case .appHistory: AppHistoryView()
            case .startupApps: StartupView()
            case .users: UsersView()
            case .details: DetailsView()
            case .services: ServicesView()
            }
        }
    }
}

/// Behind-window blur, darkened, with a faint accent glow in the top corner so
/// the glass panels have something to refract.
private struct Backdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            VisualEffectBackground(material: .underWindowBackground)
            LinearGradient(
                colors: scheme == .dark
                    ? [Color(hex: 0x12141B).opacity(0.82), Color(hex: 0x07080B).opacity(0.94)]
                    : [Color(hex: 0xF5F6FA).opacity(0.75), Color(hex: 0xE9EBF1).opacity(0.9)],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [Color.accentColor.opacity(scheme == .dark ? 0.20 : 0.12), .clear],
                center: .topLeading,
                startRadius: 0,
                endRadius: 560
            )
        }
    }
}
