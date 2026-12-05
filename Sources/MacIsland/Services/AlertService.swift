import Foundation
import EventKit
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Avisos de Calendario (EventKit, API pública, con permiso expreso). macOS no ofrece ninguna API
/// para leer las notificaciones de otras apps ni para detectar llamadas.
@MainActor
final class AlertService {
    var onAlert: (IslandNotification) -> Void = { _ in }

    private let store = EKEventStore()
    private var timer: Timer?
    private var enabled = false
    private var announced: Set<String> = []

    func configure(calendar: Bool) {
        guard calendar != enabled else { return }
        enabled = calendar
        if calendar { start() } else { stop() }
    }

    private func start() {
        store.requestFullAccessToEvents { [weak self] granted, _ in
            Task { @MainActor in
                guard let self = self, self.enabled else { return }
                guard granted else {
                    self.onAlert(IslandNotification(appName: "MacIsland", title: "Sin acceso a Calendario",
                                                    message: "Actívalo en Privacidad y seguridad.", isCritical: true))
                    return
                }
                let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.check() }
                }
                t.tolerance = 5
                RunLoop.main.add(t, forMode: .common)
                self.timer?.invalidate()
                self.timer = t
                self.check()
            }
        }
    }

    func stop() {
        enabled = false
        timer?.invalidate()
        timer = nil
        announced = []
    }

    private func check() {
        let now = Date()
        let predicate = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(600), calendars: nil)
        for event in store.events(matching: predicate) where !event.isAllDay {
            guard let start = event.startDate else { continue }
            let seconds = start.timeIntervalSince(now)
            guard seconds > -60 else { continue }
            let imminent = seconds <= 90
            let key = "\(event.calendarItemIdentifier)|\(start.timeIntervalSince1970)|\(imminent)"
            guard !announced.contains(key) else { continue }
            announced.insert(key)
            let when = imminent ? "Empieza ahora" : "Empieza en \(Int((seconds / 60).rounded(.up))) min"
            onAlert(IslandNotification(appName: "Calendario", bundleID: "com.apple.iCal",
                                       title: event.title ?? "Evento", message: when, isCritical: imminent))
        }
    }
}
