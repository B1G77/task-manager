import AppKit
import SwiftUI

/// Activity Monitor's Energy tab, with real numbers: the kernel's per-process
/// energy counter in watts instead of an "energy impact" score, the battery,
/// and the programs that keep the Mac awake.
struct EnergyView: View {
    @ObservedObject private var monitor = SystemMonitor.shared
    @ObservedObject private var app = AppState.shared
    @StateObject private var energy = EnergyModel()
    @StateObject private var columnState = TableColumnState(tableID: "energy")
    @Environment(\.colorScheme) private var scheme

    @State private var sortColumn: EnergyColumn = .power
    @State private var direction: SortDirection = .descending

    var body: some View {
        VStack(spacing: 0) {
            summary
                .padding(.horizontal, WinTheme.Metrics.contentInset)
                .padding(.top, 20)
                .padding(.bottom, 16)

            TableScroller(minimumWidth: columnState.minimumWidth(of: specs)) {
                VStack(spacing: 0) {
                    TableHeaderView(
                        columns: specs,
                        sortColumnID: sortColumn.rawValue,
                        direction: direction,
                        onSort: sort(by:),
                        state: columnState
                    )
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) {
                            ForEach(rows) { row in
                                EnergyRowView(
                                    row: row,
                                    columns: specs,
                                    isSelected: app.selectedPID == row.pid,
                                    state: columnState
                                )
                                .onTapGesture { app.selectedPID = row.pid }
                                .contextMenu {
                                    Button("Properties") {
                                        app.selectedPID = row.pid
                                        app.showInspector = true
                                    }
                                    Button("End task") { _ = ProcessActions.endTask(row.pid) }
                                }
                            }
                        }
                    }
                }
            }
        }
        .background(WinTheme.Palette.card(scheme))
        .onAppear { energy.setActive(true, paused: app.isPaused) }
        .onDisappear { energy.setActive(false, paused: app.isPaused) }
        .onChange(of: app.isPaused) { _, paused in energy.setActive(true, paused: paused) }
        // End task acts on the selection, so it must be a row this table shows.
        .onChange(of: rows.map(\.pid), initial: true) { _, visible in
            if let pid = app.selectedPID, !visible.contains(pid) { app.selectedPID = nil }
        }
    }

    // MARK: Summary

    private var summary: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if energy.snapshot == nil {
                    EnergyCard(symbol: "battery.100percent", title: "Battery", value: "—", detail: "Reading…")
                } else if let battery = energy.snapshot?.battery {
                    EnergyCard(symbol: batterySymbol(battery), title: "Battery",
                               value: "\(battery.percent)%", detail: batteryDetail(battery))
                    EnergyCard(symbol: "bolt", title: "Power draw",
                               value: battery.drawWatts.map(Self.watts) ?? (battery.onAdapter ? "On adapter" : "—"),
                               detail: battery.drawWatts != nil ? "Whole Mac, screen included"
                                   : (battery.onAdapter ? "Measured only on battery" : "Not available right now"))
                    EnergyCard(symbol: "heart", title: "Battery health",
                               value: battery.healthPercent.map { "\($0)%" } ?? "—",
                               detail: battery.cycles.map { "Maximum capacity · \($0) cycles" } ?? "Maximum capacity")
                } else if energy.snapshot?.hasBattery == false {
                    EnergyCard(symbol: "powerplug", title: "Power", value: "Adapter", detail: "This Mac has no battery")
                } else {
                    EnergyCard(symbol: "battery.100percent", title: "Battery", value: "—", detail: "Not available right now")
                }
                let lowPower = energy.snapshot?.lowPowerMode ?? false
                EnergyCard(symbol: "leaf", title: "Low Power Mode",
                           value: energy.snapshot == nil ? "—" : (lowPower ? "On" : "Off"),
                           detail: lowPower ? "Saving energy" : "Saves battery",
                           action: ("Battery Settings", Self.openBatterySettings))
            }

            if !(energy.snapshot?.sleepBlockers.isEmpty ?? true) {
                awakeNotice
            }
        }
    }

    private var awakeNotice: some View {
        let names = (energy.snapshot?.sleepBlockers ?? []).map { blocker in
            blocker.startedBy.map { "\(blocker.process) (started by \($0))" } ?? blocker.process
        }
        return HStack(spacing: 10) {
            Image(systemName: "moon.zzz.fill")
                .foregroundStyle(.orange)
            Text("Keeping your Mac awake: ") .fontWeight(.semibold) + Text(names.joined(separator: ", "))
        }
        .font(WinTheme.Typography.row)
        .foregroundStyle(WinTheme.Palette.textPrimary(scheme))
        .lineLimit(2)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func batterySymbol(_ battery: EnergySnapshot.Battery) -> String {
        if battery.isCharging { return "battery.100percent.bolt" }
        switch battery.percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    private func batteryDetail(_ battery: EnergySnapshot.Battery) -> String {
        let time = battery.minutesRemaining.map { Self.duration($0) }
        if battery.isCharging { return time.map { "Charging · full in \($0)" } ?? "Charging" }
        if battery.onAdapter { return "On power adapter" }
        return time.map { "On battery · \($0) left" } ?? "On battery · estimating…"
    }

    private static func openBatterySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    static func duration(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }

    static func watts(_ value: Double) -> String {
        value < 1 ? "\(Int((value * 1000).rounded())) mW" : String(format: "%.1f W", value)
    }

    // MARK: Table

    private var specs: [TableColumnSpec] {
        EnergyColumn.allCases.map { column in
            TableColumnSpec(
                id: column.rawValue,
                title: column.rawValue,
                defaultWidth: column.width,
                alignment: column == .name || column == .sleep ? .leading : .trailing,
                canHide: column != .name
            )
        }
    }

    /// One row per app or top-level process, with its helpers added in.
    private var rows: [EnergyRow] {
        let blockers = Dictionary(grouping: energy.snapshot?.sleepBlockers ?? [], by: \.pid)
        func pids(_ row: ProcRow) -> [pid_t] { [row.pid] + row.children.flatMap(pids) }
        let query = app.searchText.trimmingCharacters(in: .whitespaces)
        let roots = query.isEmpty ? monitor.processes : monitor.processes.filter {
            $0.displayName.localizedCaseInsensitiveContains(query) || String($0.pid) == query
        }
        let items = roots.map { row -> EnergyRow in
            let held = pids(row).compactMap { blockers[$0] }.flatMap { $0 }
            return EnergyRow(
                pid: row.pid,
                name: row.displayName,
                icon: row.icon,
                power: row.totalPower,
                averagePower: row.totalAveragePower,
                cpu: row.totalCPU,
                wakeups: row.totalWakeups,
                sleep: held.isEmpty ? nil : (held.contains(where: \.preventsDisplaySleep) ? "Yes, and display" : "Yes")
            )
        }
        let column = sortColumn, ascending = direction == .ascending
        return items.sorted { a, b in
            let order: Bool? = switch column {
            case .name: a.name == b.name ? nil : (a.name.localizedStandardCompare(b.name) == .orderedAscending)
            case .sleep: (a.sleep != nil) == (b.sleep != nil) ? nil : (a.sleep == nil)
            default: Self.number(a, column) == Self.number(b, column) ? nil : Self.number(a, column) < Self.number(b, column)
            }
            guard let order else { return a.pid < b.pid }
            return ascending ? order : !order
        }
    }

    private static func number(_ row: EnergyRow, _ column: EnergyColumn) -> Double {
        switch column {
        case .power: row.power ?? -1
        case .average: row.averagePower ?? -1
        case .cpu: row.cpu
        case .wakeups: row.wakeups
        case .name, .sleep: 0
        }
    }

    private func sort(by columnID: String) {
        guard let column = EnergyColumn(rawValue: columnID) else { return }
        if column == sortColumn {
            direction = direction.flipped
        } else {
            sortColumn = column
            direction = column == .name ? .ascending : .descending
        }
    }
}

enum EnergyColumn: String, CaseIterable {
    case name = "Name"
    case power = "Power"
    case average = "Average power"
    case cpu = "CPU"
    case wakeups = "Idle wake-ups"
    case sleep = "Preventing sleep"

    var width: CGFloat? {
        switch self {
        case .name: nil
        case .power: 96
        case .average: 120
        case .cpu: 72
        case .wakeups: 112
        case .sleep: 140
        }
    }
}

struct EnergyRow: Identifiable {
    var id: pid_t { pid }
    let pid: pid_t
    let name: String
    let icon: NSImage?
    let power: Double?
    let averagePower: Double?
    let cpu: Double
    let wakeups: Double
    let sleep: String?
}

/// Polls the battery and sleep assertions every 5 s, only while the tab is open
/// and updates are not paused. View › Refresh Now also refreshes it.
@MainActor
final class EnergyModel: ObservableObject {
    /// nil until the first reading arrives.
    @Published private(set) var snapshot: EnergySnapshot?
    private var timer: Timer?
    private var active = false
    /// Results from an earlier start, or older than the newest shown, are dropped.
    private var generation = 0
    private var shownRequest = 0
    private var nextRequest = 0
    private static let queue = DispatchQueue(label: "TaskManager.energy", qos: .utility)
    private var refreshObserver: NSObjectProtocol?

    init() {
        refreshObserver = NotificationCenter.default.addObserver(
            forName: .energyRefreshRequested, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { if self?.active == true { self?.refresh() } }
        }
    }

    deinit {
        if let refreshObserver { NotificationCenter.default.removeObserver(refreshObserver) }
    }

    func setActive(_ active: Bool, paused: Bool) {
        self.active = active
        timer?.invalidate()
        timer = nil
        generation += 1
        guard active else { return }
        // While paused, only a first reading (so the cards are not empty) and
        // View › Refresh Now sample.
        if !paused || snapshot == nil { refresh() }
        guard !paused else { return }
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func refresh() {
        nextRequest += 1
        let request = nextRequest, generation = generation
        Self.queue.async {
            let snapshot = EnergySampler.sample()
            DispatchQueue.main.async { [weak self] in
                guard let self, generation == self.generation, request > self.shownRequest else { return }
                self.shownRequest = request
                if self.snapshot != snapshot { self.snapshot = snapshot }
            }
        }
    }
}

extension Notification.Name {
    static let energyRefreshRequested = Notification.Name("TaskManager.energyRefreshRequested")
}

private struct EnergyCard: View {
    let symbol: String
    let title: String
    let value: String
    let detail: String
    var action: (String, () -> Void)?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(WinTheme.Palette.textSecondary(scheme))
            Text(value)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(WinTheme.Palette.textPrimary(scheme))
                .contentTransition(.numericText())
            HStack(spacing: 6) {
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(WinTheme.Palette.textSecondary(scheme))
                    .lineLimit(1)
                if let action {
                    Spacer(minLength: 4)
                    Button(action.0, action: action.1)
                        .buttonStyle(.link)
                        .font(.system(size: 12, weight: .medium))
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(scheme == .dark ? 0.05 : 0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(WinTheme.Palette.border(scheme), lineWidth: 1)
        )
    }
}

private struct EnergyRowView: View {
    let row: EnergyRow
    let columns: [TableColumnSpec]
    let isSelected: Bool
    @ObservedObject var state: TableColumnState
    @Environment(\.colorScheme) private var scheme
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 0) {
            let visible = state.visibleColumns(columns)
            ForEach(Array(visible.enumerated()), id: \.element.id) { index, spec in
                cell(spec)
                if index < visible.count - 1 {
                    Color.clear.frame(width: TableColumnState.dividerWidth)
                }
            }
        }
        .frame(height: WinTheme.Metrics.rowHeight)
        .background(isSelected ? WinTheme.Palette.rowSelected(scheme) : (isHovering ? WinTheme.Palette.rowHover(scheme) : .clear))
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
    }

    @ViewBuilder
    private func cell(_ spec: TableColumnSpec) -> some View {
        let column = EnergyColumn(rawValue: spec.id) ?? .name
        Group {
            if column == .name {
                HStack(spacing: 8) {
                    if let icon = row.icon {
                        Image(nsImage: icon).resizable().interpolation(.high).frame(width: 16, height: 16)
                    }
                    Text(row.name).lineLimit(1).truncationMode(.tail)
                }
            } else {
                Text(text(column))
                    .monospacedDigit()
                    .foregroundStyle(column == .sleep ? Color.orange : WinTheme.Palette.textPrimary(scheme))
            }
        }
        .font(WinTheme.Typography.row)
        .foregroundStyle(WinTheme.Palette.textPrimary(scheme))
        .padding(.horizontal, WinTheme.Metrics.cellPadding)
        .frame(width: state.width(spec), alignment: spec.alignment)
        .frame(maxWidth: state.width(spec) == nil ? .infinity : nil, alignment: spec.alignment)
    }

    private func text(_ column: EnergyColumn) -> String {
        switch column {
        case .name: row.name
        case .power: row.power.map(EnergyView.watts) ?? "—"
        case .average: row.averagePower.map(EnergyView.watts) ?? "—"
        case .cpu: String(format: "%.1f%%", row.cpu)
        case .wakeups: String(Int(row.wakeups.rounded()))
        case .sleep: row.sleep ?? ""
        }
    }
}
