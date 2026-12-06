import Foundation
import Combine
import UserNotifications
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Pomodoro: la lógica vive en `Pomodoro` (núcleo, con pruebas); aquí solo se conecta con avisos y con la isla.
@MainActor
final class PomodoroService: ObservableObject {
    @Published private(set) var state = Pomodoro()
    /// Ajustes vigentes; los fija el modelo cada vez que cambian las preferencias.
    var config = PomodoroConfig()
    var onChange: () -> Void = {}
    var onTransition: (PomodoroTransition) -> Void = { _ in }

    private static let requestID = "macisland.pomodoro"

    var isActive: Bool { state.isActive }

    /// Inicia, pausa o reanuda según el estado.
    func toggle() {
        switch state.run {
        case .idle: state.start(config: config, now: Date())
        case .running: state.pause(now: Date())
        case .paused: state.resume(now: Date())
        }
        didMutate()
    }

    func skip() {
        state.skip(config: config, now: Date())
        didMutate()
    }

    func reset() {
        guard state != Pomodoro() else { return }
        state.reset()
        didMutate()
    }

    /// Lo invoca el modelo desde `refresh()`; no llama a `onChange` para evitar recursión.
    func update(now: Date) {
        var copy = state
        guard let transition = copy.update(now: now, config: config) else { return }
        state = copy
        scheduleSystemNotification()
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onTransition(transition) }
        }
    }

    private func didMutate() {
        scheduleSystemNotification()
        onChange()
    }

    /// Respaldo con una notificación del sistema para el final de la fase en curso.
    private func scheduleSystemNotification() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.requestID])
        guard let end = state.scheduledEnd else { return }
        let interval = max(1, end.timeIntervalSinceNow)
        let identifier = Self.requestID
        let title: String
        let body: String
        switch state.phase {
        case .focus: title = "Enfoque terminado"; body = "Es hora de descansar."
        case .shortBreak, .longBreak: title = "Descanso terminado"; body = "Vuelve a concentrarte."
        }
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        }
    }
}
