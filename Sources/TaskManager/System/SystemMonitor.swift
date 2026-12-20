import Combine
import Foundation

/// What the fast path produces every tick.
private struct Snapshot {
    var cpu: CPUStats
    var memory: MemoryStats
    var disks: [DiskStats]
    var networks: [NetworkStats]
    var gpus: [GPUStats]
    var processes: [ProcRow]
    var appHistory: [AppHistoryRow]
}

/// The subprocess-backed samplers, which answer in seconds rather than
/// milliseconds and whose answers barely move.
private struct SlowSnapshot {
    var services: [ServiceRow]
    var startupItems: [StartupRow]
    var users: [UserRow]
}

/// Holds the samplers off the main actor. Every method here runs on the
/// monitor's serial sampling queue, which is what gives the samplers their
/// one-caller-at-a-time guarantee.
private final class SamplerSet {
    private let cpu = CPUSampler()
    private let memory = MemorySampler()
    private let disk = DiskSampler()
    private let network = NetworkSampler()
    private let gpu = GPUSampler()
    private let process = ProcessSampler()
    private let service = ServiceSampler()
    private let startup = StartupSampler()
    private let user = UserSampler()
    private let history = AppHistoryStore()

    /// The first snapshot has no previous sample to diff against, so every CPU
    /// figure would read 0. Take a baseline and a short window first, so the
    /// first rows on screen already show real CPU use.
    func firstSnapshot() -> Snapshot {
        _ = process.sample()
        _ = cpu.sample()
        Thread.sleep(forTimeInterval: 0.05)
        return snapshot()
    }

    func snapshot() -> Snapshot {
        let processes = Bench.time("process.sample") { process.sample() }
        Bench.time("history.record") { history.record(processes) }
        lastProcesses = processes

        var cpuStats = Bench.time("cpu.sample") { cpu.sample() }
        cpuStats.processCount = countProcesses(processes)
        cpuStats.threadCount = countThreads(processes)
        cpuStats.handleCount = countHandles(processes)

        return Snapshot(
            cpu: cpuStats,
            memory: Bench.time("memory.sample") { memory.sample() },
            disks: Bench.time("disk.sample") { disk.sample() },
            networks: Bench.time("network.sample") { network.sample() },
            gpus: Bench.time("gpu.sample") { gpu.sample() },
            processes: processes,
            appHistory: Bench.time("history.rows") { history.rows() }
        )
    }

    /// Runs on its own queue. UserSampler needs the process list, and reusing the
    /// last fast snapshot avoids a second full enumeration just to attribute rows
    /// to accounts.
    func slowSnapshot() -> SlowSnapshot {
        SlowSnapshot(
            services: service.sample(),
            startupItems: startup.sample(),
            users: user.sample(processes: lastProcesses)
        )
    }

    /// Written on the fast queue, read on the slow one — hence the lock.
    private var lastProcesses: [ProcRow] {
        get { lock.withLock { _lastProcesses } }
        set { lock.withLock { _lastProcesses = newValue } }
    }
    private var _lastProcesses: [ProcRow] = []
    private let lock = NSLock()

    private func countProcesses(_ rows: [ProcRow]) -> Int {
        rows.reduce(0) { $0 + 1 + countProcesses($1.children) }
    }

    private func countThreads(_ rows: [ProcRow]) -> Int {
        rows.reduce(0) { $0 + $1.threads + countThreads($1.children) }
    }

    private func countHandles(_ rows: [ProcRow]) -> Int {
        rows.reduce(0) { $0 + $1.handles + countHandles($1.children) }
    }
}

/// Drives every sampler on a timer and publishes the results to the UI.
@MainActor
final class SystemMonitor: ObservableObject {

    static let shared = SystemMonitor()

    @Published var cpu = CPUStats()
    @Published var memory = MemoryStats()
    @Published var disks: [DiskStats] = []
    @Published var networks: [NetworkStats] = []
    @Published var gpus: [GPUStats] = []
    @Published var processes: [ProcRow] = []
    @Published var services: [ServiceRow] = []
    @Published var startupItems: [StartupRow] = []
    @Published var users: [UserRow] = []
    @Published var appHistory: [AppHistoryRow] = []

    /// True once the first fast sample lands, so tables can say "loading" instead
    /// of rendering as an empty list that looks broken.
    @Published private(set) var hasLoaded = false

    /// The slow set answers seconds later than the fast one, so the tabs backed by
    /// it need their own flag — sharing `hasLoaded` would show them as empty.
    @Published private(set) var hasLoadedSlow = false

    /// launchctl / system_profiler / login-item scans are subprocesses costing
    /// seconds between them, and their answers barely move. They run on their own
    /// queue at this cadence so they can never stall the 1 Hz fast path. A minute
    /// keeps the subprocess churn low on battery; actions call refreshNow().
    private static let slowInterval: TimeInterval = 60

    private let samplers = SamplerSet()
    private let queue = DispatchQueue(label: "com.taskmanager.sampling", qos: .utility)
    private let slowQueue = DispatchQueue(label: "com.taskmanager.sampling.slow", qos: .background)
    private var timer: Timer?
    private var slowTimer: Timer?
    private var sampling = false
    private var samplingSlow = false
    private var benchApplies = 0
    private var firstSampleTaken = false
    /// An explicit refresh that arrived mid-sample; run once that sample lands, so
    /// a pre-action snapshot cannot leave the list stale for a whole slow interval.
    private var slowRefreshPending = false

    private init() {}

    /// Starts the timer at `interval`, unless the user has paused updates —
    /// in which case sampling stays fully stopped until `refreshNow()` or an
    /// explicit resume. This lets every call site just pass the configured
    /// cadence without re-checking `AppState.shared.isPaused` itself.
    func start(interval: TimeInterval) {
        stop()
        guard !AppState.shared.isPaused else { return }

        fire()
        fireSlow()

        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.fire() }
        }
        timer.tolerance = interval * 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let slow = Timer(timeInterval: Self.slowInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.fireSlow() }
        }
        slow.tolerance = Self.slowInterval * 0.5
        RunLoop.main.add(slow, forMode: .common)
        self.slowTimer = slow
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        slowTimer?.invalidate()
        slowTimer = nil
        slowRefreshPending = false
        // The next start takes a fresh CPU baseline instead of averaging over
        // however long sampling was stopped.
        firstSampleTaken = false
    }

    func refreshNow() {
        fire()
        fireSlow()
    }

    // MARK: - Tick

    private func fire() {
        // A tick can outlast the timer interval; dropping the overlap keeps the
        // queue from growing a backlog of stale work.
        guard !sampling else { return }
        sampling = true

        let first = !firstSampleTaken
        firstSampleTaken = true
        // The first snapshot is what the user waits on at launch: run it at
        // user-initiated QoS, since a utility thread's 50 ms sleep can take 170 ms.
        queue.async(qos: first ? .userInitiated : .unspecified, flags: first ? .enforceQoS : []) { [samplers] in
            let snapshot = first ? samplers.firstSnapshot() : samplers.snapshot()
            if first { Bench.mark("first snapshot computed (off main)") }
            Task { @MainActor [weak self] in
                self?.apply(snapshot)
            }
        }
    }

    private func fireSlow() {
        guard !samplingSlow else {
            slowRefreshPending = true
            return
        }
        samplingSlow = true

        slowQueue.async { [samplers] in
            let snapshot = samplers.slowSnapshot()
            Task { @MainActor [weak self] in
                self?.applySlow(snapshot)
            }
        }
    }

    private func apply(_ snapshot: Snapshot) {
        if Bench.enabled && benchApplies < 3 {
            benchApplies += 1
            Bench.mark("snapshot #\(benchApplies) applied, cpu total \(String(format: "%.1f", snapshot.cpu.usage))%")
            if benchApplies == 1 {
                let busiest = snapshot.processes.map(\.totalCPU).max() ?? 0
                DispatchQueue.main.async { Bench.mark(String(format: "first snapshot handed to UI (next main-queue turn; busiest row %.1f%% CPU)", busiest)) }
            }
        }
        cpu = snapshot.cpu
        memory = snapshot.memory
        disks = snapshot.disks
        networks = snapshot.networks
        gpus = snapshot.gpus
        processes = snapshot.processes
        appHistory = snapshot.appHistory
        sampling = false
        hasLoaded = true
    }

    private func applySlow(_ snapshot: SlowSnapshot) {
        services = snapshot.services
        startupItems = snapshot.startupItems
        users = snapshot.users
        samplingSlow = false
        hasLoadedSlow = true
        if slowRefreshPending {
            slowRefreshPending = false
            fireSlow()
        }
    }
}
