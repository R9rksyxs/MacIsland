import Foundation

public enum ActivityKind: String, Equatable {
    case criticalAlert, volume, brightness, notification, clipboard, battery, download, timer, stopwatch, media

    public var category: PriorityCategory {
        switch self {
        case .criticalAlert: return .critical
        case .volume, .brightness: return .system
        case .notification: return .notification
        case .clipboard: return .clipboard
        case .battery: return .battery
        case .download: return .download
        case .timer, .stopwatch: return .timer
        case .media: return .media
        }
    }
}

public struct Activity: Equatable {
    public var kind: ActivityKind
    public var since: Date
    /// `nil` para actividades persistentes (música, temporizador, descarga).
    public var expiresAt: Date?

    public init(kind: ActivityKind, since: Date, expiresAt: Date? = nil) {
        self.kind = kind
        self.since = since
        self.expiresAt = expiresAt
    }
}

public struct Presentation: Equatable {
    /// Lo único que ocupa la isla; nunca se superponen dos eventos.
    public var primary: ActivityKind?
    /// Actividad persistente que puede asomar como indicador secundario.
    public var secondary: ActivityKind?

    public init(primary: ActivityKind?, secondary: ActivityKind?) {
        self.primary = primary
        self.secondary = secondary
    }
}

public enum PriorityResolver {
    public static func resolve(_ activities: [Activity], order: [PriorityCategory], now: Date) -> Presentation {
        let live = activities.filter { $0.expiresAt.map { $0 > now } ?? true }
        func rank(_ a: Activity) -> Int {
            if a.kind == .criticalAlert { return -1 }
            return order.firstIndex(of: a.kind.category) ?? order.count
        }
        let sorted = live.sorted {
            let l = rank($0), r = rank($1)
            return l != r ? l < r : $0.since > $1.since
        }
        guard let first = sorted.first else { return Presentation(primary: nil, secondary: nil) }
        let second = sorted.dropFirst().first { $0.expiresAt == nil && $0.kind != first.kind }
        return Presentation(primary: first.kind, secondary: second?.kind)
    }
}
