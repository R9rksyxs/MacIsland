import Foundation
import Combine
import UserNotifications
#if canImport(MacIslandCore)
import MacIslandCore
#endif

@MainActor
final class TimerService: ObservableObject {
    @Published private(set) var countdown = CountdownTimer()
    @Published private(set) var stopwatch = Stopwatch()
    /// Estado de la pestaña: se conserva al cambiar de página o cerrar la isla.
    @Published var draftMinutes = 10
    @Published var showsStopwatch = false
    var onChange: () -> Void = {}
    var onFinish: () -> Void = {}

    private static let requestID = "macisland.countdown"

    var isCountdownActive: Bool { countdown.phase == .running || countdown.phase == .paused }

    func start(_ seconds: TimeInterval) {
        countdown.start(seconds, now: Date())
        scheduleSystemNotification()
        onChange()
    }

    func togglePause() {
        if countdown.phase == .paused { countdown.resume(now: Date()) } else { countdown.pause(now: Date()) }
        scheduleSystemNotification()
        onChange()
    }

    func addMinute() {
        countdown.add(60, now: Date())
        scheduleSystemNotification()
        onChange()
    }

    func cancel() {
        guard countdown.phase != .idle else { return }
        countdown.reset()
        scheduleSystemNotification()
        onChange()
    }

    func toggleStopwatch() {
        if stopwatch.isRunning { stopwatch.pause(now: Date()) } else { stopwatch.start(now: Date()) }
        onChange()
    }

    func lap() { stopwatch.lap(now: Date()) }

    func resetStopwatch() {
        guard stopwatch.isActive else { return }
        stopwatch.reset()
        onChange()
    }

    /// Lo invoca el modelo; no llama a `onChange` para evitar recursión.
    func update(now: Date) {
        var copy = countdown
        guard copy.update(now: now) else { return }
        copy.reset()
        countdown = copy
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onFinish() }
        }
    }

    /// Respaldo con una notificación del sistema, por si el Mac está en otra cosa o la isla oculta.
    private func scheduleSystemNotification() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.requestID])
        guard let end = countdown.scheduledEnd else { return }
        let interval = max(1, end.timeIntervalSinceNow)
        let identifier = Self.requestID
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Temporizador terminado"
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        }
    }
}
