import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt

/// Battery state and the programs that keep the Mac awake: the parts of Activity
/// Monitor's Energy tab that are not per process. All public IOKit; no root.
struct EnergySnapshot: Equatable {
    struct Battery: Equatable {
        var percent: Int
        var isCharging: Bool
        var onAdapter: Bool
        /// Minutes to empty (on battery) or to full (charging); nil while macOS estimates.
        var minutesRemaining: Int?
        /// The whole Mac's draw from the battery, in watts; nil on the adapter.
        var drawWatts: Double?
        /// Maximum capacity as System Settings › Battery › Battery Health shows it.
        var healthPercent: Int?
        var cycles: Int?
    }

    struct SleepBlocker: Equatable, Identifiable {
        var id: String { "\(pid)-\(reason)" }
        var pid: pid_t
        var process: String
        /// The program that started it, e.g. the script behind a `caffeinate`.
        var startedBy: String?
        var reason: String
        var preventsDisplaySleep: Bool
    }

    var battery: Battery?
    /// false: this Mac has no battery. nil: macOS did not answer.
    var hasBattery: Bool?
    var lowPowerMode: Bool
    var sleepBlockers: [SleepBlocker]
}

enum EnergySampler {
    static func sample() -> EnergySnapshot {
        let (battery, hasBattery) = battery()
        return EnergySnapshot(
            battery: battery,
            hasBattery: hasBattery,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            sleepBlockers: sleepBlockers()
        )
    }

    private static func battery() -> (EnergySnapshot.Battery?, hasBattery: Bool?) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return (nil, nil) }
        let descriptions = list.map { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
        guard let source = descriptions.compactMap({ $0 }).first(where: { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType })
        else {
            // "No battery" only when every source could be read.
            return (nil, descriptions.contains { $0 == nil } ? nil : false)
        }

        let current = source[kIOPSCurrentCapacityKey] as? Int ?? 0
        let max = source[kIOPSMaxCapacityKey] as? Int ?? 100
        let isCharging = source[kIOPSIsChargingKey] as? Bool ?? false
        let onAdapter = source[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        let minutesKey = isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
        let minutes = (source[minutesKey] as? Int).flatMap { $0 > 0 ? $0 : nil }

        var battery = EnergySnapshot.Battery(
            percent: max > 0 ? current * 100 / max : current,
            isCharging: isCharging,
            onAdapter: onAdapter,
            minutesRemaining: onAdapter && !isCharging ? nil : minutes,
            drawWatts: nil,
            healthPercent: nil,
            cycles: nil
        )

        // The smart battery's registry entry has the live current, voltage and
        // health. Readable by any user.
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        if service != 0,
           IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
           let registry = properties?.takeRetainedValue() as? [String: Any] {
            battery.cycles = registry["CycleCount"] as? Int
            // Apple silicon reports MaxCapacity as the health percentage.
            if let health = registry["MaxCapacity"] as? Int, health <= 100 { battery.healthPercent = health }
            if !onAdapter,
               let millivolts = registry["Voltage"] as? Int,
               let amperage = (registry["InstantAmperage"] as? NSNumber)?.int64Value {
                // Discharge current is negative (stored as a two's-complement 64-bit value).
                battery.drawWatts = Double(abs(amperage)) * Double(millivolts) / 1_000_000
            }
        }
        return (battery, true)
    }

    /// Who holds a "do not sleep" assertion, as Activity Monitor's Preventing
    /// Sleep column shows. powerd's own "display is on" assertion is normal and
    /// left out.
    private static func sleepBlockers() -> [EnergySnapshot.SleepBlocker] {
        var byProcess: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&byProcess) == kIOReturnSuccess,
              let dictionary = byProcess?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
        else { return [] }

        let systemTypes: Set<String> = ["PreventUserIdleSystemSleep", "PreventSystemSleep", "NoIdleSleepAssertion"]
        let displayTypes: Set<String> = ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"]
        var blockers: [EnergySnapshot.SleepBlocker] = []
        for (pidNumber, assertions) in dictionary {
            let pid = pidNumber.int32Value
            // One entry per process: caffeinate -ims, for example, holds several.
            let relevant = assertions.filter {
                let type = $0["AssertType"] as? String ?? ""
                let name = $0["AssertName"] as? String ?? ""
                return (systemTypes.contains(type) || displayTypes.contains(type))
                    && !name.hasPrefix("Powerd - Prevent sleep while display is on")
            }
            guard let first = relevant.first else { continue }
            blockers.append(.init(
                pid: pid,
                process: first["Process Name"] as? String ?? processName(pid),
                startedBy: parentName(of: pid),
                reason: first["AssertName"] as? String ?? "",
                preventsDisplaySleep: relevant.contains { displayTypes.contains($0["AssertType"] as? String ?? "") }
            ))
        }
        return blockers.sorted { ($0.process, $0.pid) < ($1.process, $1.pid) }
    }

    private static func parentName(of pid: pid_t) -> String? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_ppid > 1 else { return nil }
        return processName(pid_t(info.pbi_ppid))
    }

    private static func processName(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        return proc_name(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : "PID \(pid)"
    }
}
