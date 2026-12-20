import SwiftUI

/// Windows 11 Task Manager visual language, with a light macOS accent.
///
/// Layout, metrics and the heatmap are matched to Windows. Typography uses SF Pro
/// and chrome uses native vibrancy, so the app still reads as a Mac app.
enum WinTheme {

    // MARK: - Palette

    /// A colour that resolves differently in light and dark appearance.
    struct Duo {
        let light: Color
        let dark: Color

        func callAsFunction(_ scheme: ColorScheme) -> Color {
            scheme == .dark ? dark : light
        }
    }

    /// Tahoe dark glass: translucent surfaces over a blurred, tinted backdrop,
    /// white-alpha text and hairlines, and the system accent as the only colour.
    enum Palette {
        /// Tint laid over the behind-window blur.
        static let mica = Duo(light: Color(hex: 0xF2F3F7), dark: Color(hex: 0x0B0C10))
        /// The content panel to the right of the sidebar — translucent, so the glass shows.
        static let card = Duo(light: Color(white: 1, opacity: 0.55), dark: Color(white: 1, opacity: 0.035))
        /// Hairlines around panels and between columns.
        static let border = Duo(light: Color(white: 0, opacity: 0.08), dark: Color(white: 1, opacity: 0.08))
        /// Table header strip.
        static let header = Duo(light: Color(white: 0, opacity: 0.025), dark: Color(white: 1, opacity: 0.025))

        static let textPrimary = Duo(light: Color(white: 0, opacity: 0.88), dark: Color(white: 1, opacity: 0.93))
        static let textSecondary = Duo(light: Color(white: 0, opacity: 0.55), dark: Color(white: 1, opacity: 0.56))

        /// The user's macOS accent colour.
        static let accent = Duo(light: .accentColor, dark: .accentColor)
        static let rowHover = Duo(light: Color(white: 0, opacity: 0.04), dark: Color(white: 1, opacity: 0.05))
        static let rowSelected = Duo(light: Color.accentColor.opacity(0.18), dark: Color.accentColor.opacity(0.28))
        static let gridLine = Duo(light: Color(white: 0, opacity: 0.07), dark: Color(white: 1, opacity: 0.06))
    }

    /// Per-metric graph colours on the Performance tab: Apple's system colours.
    enum Graph {
        static let cpu = Duo(light: Color(hex: 0x007AFF), dark: Color(hex: 0x0A84FF))
        static let memory = Duo(light: Color(hex: 0xAF52DE), dark: Color(hex: 0xBF5AF2))
        static let disk = Duo(light: Color(hex: 0x34C759), dark: Color(hex: 0x30D158))
        static let network = Duo(light: Color(hex: 0x32ADE6), dark: Color(hex: 0x64D2FF))
        static let gpu = Duo(light: Color(hex: 0xFF9500), dark: Color(hex: 0xFF9F0A))
        /// Opacity of the filled area under a graph line.
        static let fillOpacity: Double = 0.22
    }

    // MARK: - Heatmap

    /// A cell's load as a quiet amber wash, stronger as the load rises.
    /// `load` is 0...1; 0 returns clear so idle rows stay flat.
    static func heat(_ load: Double, _ scheme: ColorScheme) -> Color {
        let t = min(max(load, 0), 1)
        guard t > 0.001 else { return .clear }
        let amber = scheme == .dark ? Color(hex: 0xFF9F0A) : Color(hex: 0xFF9500)
        return amber.opacity(0.07 + 0.33 * t)
    }

    // MARK: - Metrics

    enum Metrics {
        static let rowHeight: CGFloat = 28
        static let headerHeight: CGFloat = 34
        static let sidebarExpandedWidth: CGFloat = 206
        static let sidebarCollapsedWidth: CGFloat = 52
        static let sidebarItemHeight: CGFloat = 32
        static let commandBarHeight: CGFloat = 58
        static let cardCornerRadius: CGFloat = 16
        static let cellPadding: CGFloat = 10
        static let indentPerLevel: CGFloat = 16
        /// Space around and between the floating panels, as in System Settings.
        static let panelGap: CGFloat = 16
        /// Leading and trailing margin inside the content panel.
        static let contentInset: CGFloat = 24
        /// Extra margin that keeps table columns off the panel's edges.
        static let tableInset: CGFloat = 12
    }

    enum Typography {
        static let row = Font.system(size: 12)
        static let rowEmphasis = Font.system(size: 12, weight: .medium)
        static let columnHeader = Font.system(size: 12)
        static let sidebarItem = Font.system(size: 13, weight: .medium)
        static let sectionTitle = Font.system(size: 20, weight: .semibold)
        static let pageTitle = Font.system(size: 20, weight: .bold)
        static let statValue = Font.system(size: 28, weight: .light)
        static let statLabel = Font.system(size: 11)
        static let mono = Font.system(size: 12, design: .monospaced)
    }

    // MARK: - Formatting

    /// Windows-style byte sizes: "412.3 MB", "1.2 GB".
    static func bytes(_ value: UInt64) -> String {
        bytes(Double(value))
    }

    static func bytes(_ value: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var v = max(value, 0)
        var unit = 0
        while v >= 1024 && unit < units.count - 1 {
            v /= 1024
            unit += 1
        }
        let digits = (v < 10 && unit > 0) ? 1 : 0
        return String(format: "%.\(digits)f %@", v, units[unit])
    }

    /// Throughput as Windows shows it: "0 MB/s", "1.4 MB/s".
    static func rate(_ bytesPerSecond: Double) -> String {
        bytesPerSecond < 1 ? "0 MB/s" : bytes(bytesPerSecond) + "/s"
    }

    /// Percentages as Windows shows them: "0%", "3.2%", "100%".
    static func percent(_ value: Double) -> String {
        if value <= 0 { return "0%" }
        if value < 10 { return String(format: "%.1f%%", value) }
        return String(format: "%.0f%%", value)
    }

    /// Uptime as "d:hh:mm:ss", matching the Performance tab.
    static func uptime(_ seconds: TimeInterval) -> String {
        let total = Int(max(seconds, 0))
        let days = total / 86_400
        let hours = (total % 86_400) / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        return String(format: "%d:%02d:%02d:%02d", days, hours, minutes, secs)
    }
}

// MARK: - Color helpers

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

/// Native macOS vibrancy behind the sidebar — the "slight Mac touch" on top of
/// the Windows layout, standing in for Mica.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blending: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
    }
}
