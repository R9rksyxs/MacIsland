import Foundation
import Combine
import IOKit.ps
#if canImport(MacIslandCore)
import MacIslandCore
#endif

@MainActor
final class BatteryService: ObservableObject {
    @Published private(set) var reading: BatteryReading?
    var onEvent: (BatteryEvent) -> Void = { _ in }

    private var source: CFRunLoopSource?

    func start() {
        guard source == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context = context else { return }
            let service = Unmanaged<BatteryService>.fromOpaque(context).takeUnretainedValue()
            // La fuente está en el bucle principal.
            MainActor.assumeIsolated { service.refresh() }
        }
        if let s = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), s, .commonModes)
            source = s
        }
        refresh()
    }

    func stop() {
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        source = nil
        reading = nil
    }

    private func refresh() {
        guard let new = Self.read() else { reading = nil; return }
        let event = BatteryEvent.between(reading, new)
        if new != reading { reading = new }
        if let event = event { onEvent(event) }
    }

    private static func read() -> BatteryReading? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for item in list {
            guard let d = IOPSGetPowerSourceDescription(blob, item)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = d[kIOPSCurrentCapacityKey] as? Int,
                  let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let onAC = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let minutes = d[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
            return BatteryReading(percent: current * 100 / max, isCharging: charging, onAC: onAC,
                                  minutesRemaining: onAC && !charging ? nil : minutes)
        }
        return nil
    }
}
