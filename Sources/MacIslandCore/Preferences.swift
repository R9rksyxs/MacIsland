import Foundation

public enum ClickBehavior: String, Codable, CaseIterable {
    case expand, openLarge, playPause
}

public enum HoverBehavior: String, Codable, CaseIterable {
    case none, highlight, expand
}

public enum PriorityCategory: String, Codable, CaseIterable {
    case critical, system, notification, clipboard, battery, timer, media
}

public struct Preferences: Codable, Equatable {
    // General
    public var enabled = true
    public var showIdleCapsule = true
    public var showClock = false
    public var showInFullScreen = true
    public var clickBehavior = ClickBehavior.expand
    public var hoverBehavior = HoverBehavior.expand

    // Apariencia
    /// Ancho a cada lado del notch en compacto. Clave nueva: las versiones anteriores guardaban 44.
    public var sideWidth: Double = 32
    public var notchWidthAdjustment: Double = 0
    public var expandedWidth: Double = 420
    public var largeWidth: Double = 580
    public var animationSpeed: Double = 1.0
    public var cornerRadius: Double = 26
    public var showShadow = true

    // Funcionalidades
    public var mediaEnabled = true
    public var notificationsEnabled = true
    public var timerEnabled = true
    public var stopwatchEnabled = true
    public var batteryEnabled = true
    public var clipboardEnabled = true
    public var volumeEnabled = true
    public var brightnessEnabled = false      // usa una API privada: desactivado por defecto
    public var weatherEnabled = true
    public var pomodoroEnabled = true
    public var pomodoroFocus = 25             // minutos
    public var pomodoroBreak = 5
    public var pomodoroLongBreak = 15
    public var pomodoroRounds = 4             // enfoques antes del descanso largo
    public var pomodoroAutoBreaks = true      // el descanso empieza solo
    public var pomodoroAutoFocus = false      // el siguiente enfoque espera a que lo inicies
    public var pomodoroSound = true
    public var sleepScreenEnabled = true      // canción sobre el salvapantallas
    public var sleepLyrics = true             // descarga la letra de lrclib.net mientras se muestra
    public var sleepIdleScene = true          // pantalla propia tras un rato sin tocar el Mac
    public var sleepIdleDelay: Double = 60    // segundos sin tocar el Mac
    public var swipeEnabled = true
    public var swipeAdvanced = false          // requiere Monitorización de entrada

    // Opciones que requieren consentimiento expreso
    public var calendarAlerts = false
    public var externalNowPlaying = false     // herramienta externa que usa MediaRemote (privado)

    // Comportamiento
    public var collapseDelay: Double = 1.0
    public var hoverDelay: Double = 0.12
    public var notificationDuration: Double = 5
    public var hudDuration: Double = 1.6
    public var priorityOrder = PriorityCategory.allCases

    public init() {}

    /// Decodifica tolerando claves ausentes (versiones antiguas) o valores no válidos.
    public static func decode(_ data: Data) -> Preferences {
        let defaults = Preferences()
        guard let base = try? JSONEncoder().encode(defaults),
              var merged = (try? JSONSerialization.jsonObject(with: base)) as? [String: Any],
              let stored = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return defaults }
        for (key, value) in stored where merged[key] != nil {
            let previous = merged[key]
            merged[key] = value
            // Si una clave rompe la decodificación, se conserva el valor por defecto.
            if decodeStrict(merged) == nil { merged[key] = previous }
        }
        return (decodeStrict(merged) ?? defaults).sanitized()
    }

    private static func decodeStrict(_ object: [String: Any]) -> Preferences? {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? JSONDecoder().decode(Preferences.self, from: data)
    }

    public var pomodoroConfig: PomodoroConfig {
        PomodoroConfig(focus: pomodoroFocus, shortBreak: pomodoroBreak, longBreak: pomodoroLongBreak,
                       rounds: pomodoroRounds, autoStartBreaks: pomodoroAutoBreaks,
                       autoStartFocus: pomodoroAutoFocus).sanitized()
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    public func sanitized() -> Preferences {
        var p = self
        p.sideWidth = clamp(p.sideWidth, 28, 90)
        p.notchWidthAdjustment = clamp(p.notchWidthAdjustment, -12, 12)
        p.expandedWidth = clamp(p.expandedWidth, 360, 520)
        p.largeWidth = clamp(p.largeWidth, 520, 700)
        p.animationSpeed = clamp(p.animationSpeed, 0.5, 2)
        p.cornerRadius = clamp(p.cornerRadius, 14, 40)
        p.collapseDelay = clamp(p.collapseDelay, 0.2, 8)
        let pomodoro = p.pomodoroConfig
        p.pomodoroFocus = pomodoro.focusMinutes
        p.pomodoroBreak = pomodoro.shortBreakMinutes
        p.pomodoroLongBreak = pomodoro.longBreakMinutes
        p.pomodoroRounds = pomodoro.rounds
        p.sleepIdleDelay = clamp(p.sleepIdleDelay, 15, 600)
        p.hoverDelay = clamp(p.hoverDelay, 0, 1.5)
        p.notificationDuration = clamp(p.notificationDuration, 2, 20)
        p.hudDuration = clamp(p.hudDuration, 0.8, 5)
        // El orden de prioridad contiene cada categoría una vez; lo crítico va primero.
        var seen: [PriorityCategory] = [.critical]
        for c in p.priorityOrder + PriorityCategory.allCases where !seen.contains(c) { seen.append(c) }
        p.priorityOrder = seen
        return p
    }

    private func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        v.isFinite ? min(max(v, lo), hi) : lo
    }
}
