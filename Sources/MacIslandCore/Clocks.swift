import Foundation

/// Cuenta atrás basada en fechas absolutas: sigue siendo exacta tras suspender el Mac.
public struct CountdownTimer: Equatable {
    public enum Phase: Equatable { case idle, running, paused, finished }

    public private(set) var phase: Phase = .idle
    public private(set) var duration: TimeInterval = 0
    private var endDate: Date?
    private var frozen: TimeInterval = 0

    public init() {}

    public func remaining(at now: Date) -> TimeInterval {
        switch phase {
        case .idle, .finished: return 0
        case .paused: return frozen
        case .running: return max(0, endDate?.timeIntervalSince(now) ?? 0)
        }
    }

    public func progress(at now: Date) -> Double {
        guard duration > 0 else { return 0 }
        if phase == .finished { return 1 }
        if phase == .idle { return 0 }
        return min(1, max(0, 1 - remaining(at: now) / duration))
    }

    public var scheduledEnd: Date? { phase == .running ? endDate : nil }

    public mutating func start(_ seconds: TimeInterval, now: Date) {
        guard seconds > 0, seconds.isFinite else { return }
        duration = min(seconds, 99 * 3600)
        endDate = now.addingTimeInterval(duration)
        phase = .running
    }

    public mutating func pause(now: Date) {
        guard phase == .running else { return }
        frozen = remaining(at: now)
        phase = .paused
    }

    public mutating func resume(now: Date) {
        guard phase == .paused else { return }
        endDate = now.addingTimeInterval(frozen)
        phase = .running
    }

    public mutating func add(_ seconds: TimeInterval, now: Date) {
        switch phase {
        case .running:
            endDate = endDate?.addingTimeInterval(seconds)
            duration = max(1, duration + seconds)
        case .paused:
            frozen = max(1, frozen + seconds)
            duration = max(frozen, duration + seconds)
        default: break
        }
    }

    public mutating func reset() {
        phase = .idle
        duration = 0
        endDate = nil
        frozen = 0
    }

    /// Devuelve `true` exactamente una vez, al terminar.
    public mutating func update(now: Date) -> Bool {
        guard phase == .running, remaining(at: now) <= 0 else { return false }
        phase = .finished
        return true
    }
}

public struct Stopwatch: Equatable {
    public private(set) var laps: [TimeInterval] = []
    private var accumulated: TimeInterval = 0
    private var startedAt: Date?

    public init() {}

    public var isRunning: Bool { startedAt != nil }
    /// Duración de cada vuelta, la más reciente primero.
    public var splits: [TimeInterval] {
        laps.indices.map { laps[$0] - ($0 + 1 < laps.count ? laps[$0 + 1] : 0) }
    }
    public var isActive: Bool { isRunning || accumulated > 0 }

    public func elapsed(at now: Date) -> TimeInterval {
        accumulated + (startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    public mutating func start(now: Date) {
        guard startedAt == nil else { return }
        startedAt = now
    }

    public mutating func pause(now: Date) {
        guard startedAt != nil else { return }
        accumulated = elapsed(at: now)
        startedAt = nil
    }

    public mutating func lap(now: Date) {
        guard isRunning else { return }
        laps.insert(elapsed(at: now), at: 0)
        if laps.count > 50 { laps.removeLast() }
    }

    public mutating func reset() {
        laps = []
        accumulated = 0
        startedAt = nil
    }
}
