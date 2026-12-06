import Darwin
import Foundation
import IOKit.ps

struct BatteryClockSample: Equatable {
    let continuous: UInt64
    let uptime: UInt64

    static func now() -> Self {
        // The continuous clock includes sleep. The uptime clock stops during sleep.
        Self(continuous: clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW),
             uptime: clock_gettime_nsec_np(CLOCK_UPTIME_RAW))
    }
}

struct BatterySession: Equatable {
    let start: BatteryClockSample
    let partial: Bool

    func durations(at now: BatteryClockSample) -> (total: Double, awake: Double) {
        let total = max(now.continuous, start.continuous) - start.continuous
        let awake = max(now.uptime, start.uptime) - start.uptime
        return (Double(total) / 1e9, Double(min(total, awake)) / 1e9)
    }
}

struct BatterySessionTracker {
    private var hasObservedPowerSource = false
    private(set) var session: BatterySession?

    mutating func observe(onBattery: Bool, at time: BatteryClockSample, afterSleep: Bool = false) {
        if onBattery {
            if session == nil {
                session = BatterySession(start: time, partial: !hasObservedPowerSource || afterSleep)
            }
        } else {
            session = nil
        }
        hasObservedPowerSource = true
    }
}

/// Owned and called on the main run loop, including the IOKit callback.
final class BatterySessionObserver {
    private var tracker = BatterySessionTracker()
    private var source: CFRunLoopSource?
    private var sleeping = false
    var onChange: ((BatterySession?) -> Void)?

    func start() {
        guard source == nil else { return }
        source = IOPSCreateLimitedPowerNotification({ context in
            guard let context else { return }
            Unmanaged<BatterySessionObserver>.fromOpaque(context).takeUnretainedValue().refresh()
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        refresh()
    }

    func stop() {
        if let source { CFRunLoopSourceInvalidate(source) }
        source = nil
        sleeping = false
        tracker = BatterySessionTracker()
    }

    deinit { stop() }

    func willSleep() {
        refresh()
        sleeping = true
    }

    func didWake() {
        refresh()
        sleeping = false
    }

    private func refresh() {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let provider = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String?
        else { return }

        let onBattery: Bool
        switch provider {
        case kIOPMBatteryPowerKey: onBattery = true
        case kIOPMACPowerKey, kIOPMUPSPowerKey: onBattery = false
        default: return
        }
        let previous = tracker.session
        tracker.observe(onBattery: onBattery, at: .now(), afterSleep: sleeping)
        if tracker.session != previous { onChange?(tracker.session) }
    }
}
