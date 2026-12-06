import Foundation

public enum PomodoroPhase: String, Equatable, Sendable {
    case focus, shortBreak, longBreak

    public var isBreak: Bool { self != .focus }
}

/// Ajustes del método Pomodoro. Por defecto 25 min de enfoque y 5 de descanso.
public struct PomodoroConfig: Equatable, Sendable {
    public var focusMinutes = 25
    public var shortBreakMinutes = 5
    public var longBreakMinutes = 15
    /// Rondas de enfoque antes del descanso largo.
    public var rounds = 4
    public var autoStartBreaks = true
    public var autoStartFocus = false

    public init() {}

    public init(focus: Int, shortBreak: Int, longBreak: Int, rounds: Int,
                autoStartBreaks: Bool = true, autoStartFocus: Bool = false) {
        focusMinutes = focus
        shortBreakMinutes = shortBreak
        longBreakMinutes = longBreak
        self.rounds = rounds
        self.autoStartBreaks = autoStartBreaks
        self.autoStartFocus = autoStartFocus
    }

    public static let focusRange = 1...180
    public static let shortBreakRange = 1...60
    public static let longBreakRange = 1...120
    public static let roundsRange = 2...12

    public func sanitized() -> PomodoroConfig {
        var c = self
        c.focusMinutes = min(max(c.focusMinutes, Self.focusRange.lowerBound), Self.focusRange.upperBound)
        c.shortBreakMinutes = min(max(c.shortBreakMinutes, Self.shortBreakRange.lowerBound), Self.shortBreakRange.upperBound)
        c.longBreakMinutes = min(max(c.longBreakMinutes, Self.longBreakRange.lowerBound), Self.longBreakRange.upperBound)
        c.rounds = min(max(c.rounds, Self.roundsRange.lowerBound), Self.roundsRange.upperBound)
        return c
    }

    public func seconds(for phase: PomodoroPhase) -> TimeInterval {
        let c = sanitized()
        switch phase {
        case .focus: return TimeInterval(c.focusMinutes * 60)
        case .shortBreak: return TimeInterval(c.shortBreakMinutes * 60)
        case .longBreak: return TimeInterval(c.longBreakMinutes * 60)
        }
    }
}

/// Cambio de fase producido por `update`.
public struct PomodoroTransition: Equatable, Sendable {
    public var from: PomodoroPhase
    public var to: PomodoroPhase
    /// `true` si la nueva fase arranca sola.
    public var autoStarted: Bool
}

/// Máquina de estados del Pomodoro con fechas absolutas: sigue exacta tras suspender el Mac.
public struct Pomodoro: Equatable {
    public enum Run: Equatable, Sendable { case idle, running, paused }

    public private(set) var phase = PomodoroPhase.focus
    public private(set) var run = Run.idle
    /// Ronda de enfoque actual, empezando en 1.
    public private(set) var round = 1
    /// Sesiones de enfoque terminadas por completo.
    public private(set) var completedFocus = 0
    private var duration: TimeInterval = 0
    private var endDate: Date?
    private var frozen: TimeInterval = 0

    public init() {}

    public var isActive: Bool { run != .idle }
    public var scheduledEnd: Date? { run == .running ? endDate : nil }

    /// Duración de la fase actual: la fijada al arrancar o, en reposo, la de los ajustes.
    public func total(config: PomodoroConfig) -> TimeInterval {
        run == .idle ? config.seconds(for: phase) : duration
    }

    public func remaining(at now: Date, config: PomodoroConfig) -> TimeInterval {
        switch run {
        case .idle: return config.seconds(for: phase)
        case .paused: return frozen
        case .running: return max(0, endDate?.timeIntervalSince(now) ?? 0)
        }
    }

    public func progress(at now: Date, config: PomodoroConfig) -> Double {
        let whole = total(config: config)
        guard whole > 0, run != .idle else { return 0 }
        return min(1, max(0, 1 - remaining(at: now, config: config) / whole))
    }

    /// Fase que sigue a la actual.
    public func nextPhase(config: PomodoroConfig) -> PomodoroPhase {
        switch phase {
        case .focus: return round >= config.sanitized().rounds ? .longBreak : .shortBreak
        case .shortBreak, .longBreak: return .focus
        }
    }

    public mutating func start(config: PomodoroConfig, now: Date) {
        guard run == .idle else { return }
        begin(config: config, now: now)
    }

    public mutating func pause(now: Date) {
        guard run == .running else { return }
        frozen = remaining(at: now, config: PomodoroConfig())
        run = .paused
    }

    public mutating func resume(now: Date) {
        guard run == .paused else { return }
        endDate = now.addingTimeInterval(frozen)
        run = .running
    }

    /// Salta a la fase siguiente. Si estaba en marcha, la nueva fase arranca; si no, queda lista.
    /// Saltarse un enfoque no lo cuenta como completado.
    public mutating func skip(config: PomodoroConfig, now: Date) {
        let wasRunning = run == .running
        moveToNext(config: config)
        if wasRunning { begin(config: config, now: now) }
    }

    /// Vuelve a la primera ronda de enfoque, en reposo.
    public mutating func reset() {
        phase = .focus
        run = .idle
        round = 1
        completedFocus = 0
        duration = 0
        endDate = nil
        frozen = 0
    }

    /// Cambia de fase cuando se acaba el tiempo. Devuelve la transición exactamente una vez.
    public mutating func update(now: Date, config: PomodoroConfig) -> PomodoroTransition? {
        guard run == .running, let end = endDate, now >= end else { return nil }
        let from = phase
        if from == .focus { completedFocus += 1 }
        moveToNext(config: config)
        let auto = phase.isBreak ? config.autoStartBreaks : config.autoStartFocus
        if auto {
            begin(config: config, now: now)
        }
        return PomodoroTransition(from: from, to: phase, autoStarted: auto)
    }

    // MARK: - Interno

    private mutating func begin(config: PomodoroConfig, now: Date) {
        duration = config.seconds(for: phase)
        endDate = now.addingTimeInterval(duration)
        frozen = 0
        run = .running
    }

    private mutating func moveToNext(config: PomodoroConfig) {
        let next = nextPhase(config: config)
        switch (phase, next) {
        case (.focus, _): break
        case (.shortBreak, .focus): round += 1
        case (.longBreak, .focus): round = 1
        default: break
        }
        phase = next
        run = .idle
        duration = 0
        endDate = nil
        frozen = 0
    }
}
