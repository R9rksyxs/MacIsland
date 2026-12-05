import Foundation
import Combine
import IOKit.ps
#if canImport(MacIslandCore)
import MacIslandCore
#endif

@MainActor
final class BatteryService: ObservableObject {
    @Published private(set) var reading: BatteryReading?
    @Published private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var switchingPower = false
    @Published private(set) var powerError: String?
    var onEvent: (BatteryEvent) -> Void = { _ in }
    private var powerObserver: NSObjectProtocol?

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
        powerObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.readLowPower() }
        }
        readLowPower()
        refresh()
    }

    func stop() {
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        source = nil
        reading = nil
        if let observer = powerObserver { NotificationCenter.default.removeObserver(observer) }
        powerObserver = nil
    }

    // MARK: - Ahorro de batería

    func toggleLowPower() {
        guard !switchingPower else { return }
        switchingPower = true
        powerError = nil
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", PowerScripts.lowPowerMode(!ProcessInfo.processInfo.isLowPowerModeEnabled)]
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        process.terminationHandler = { [weak self] finished in
            let text = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let status = finished.terminationStatus
            Task { @MainActor in self?.powerSwitched(status: status, errors: text) }
        }
        do {
            try process.run()
        } catch {
            switchingPower = false
            powerError = "No se pudo cambiar el ahorro de batería."
        }
    }

    private func powerSwitched(status: Int32, errors: String) {
        switchingPower = false
        // -128: el usuario canceló el diálogo.
        if status != 0 && !errors.contains("-128") { powerError = "No se pudo cambiar el ahorro de batería." }
        readLowPower()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.readLowPower() }
    }

    func readLowPower() {
        let value = ProcessInfo.processInfo.isLowPowerModeEnabled
        if value != lowPower { lowPower = value }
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
