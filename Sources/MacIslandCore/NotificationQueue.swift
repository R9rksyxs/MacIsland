import Foundation

public struct IslandNotification: Equatable, Identifiable {
    public var id: UUID
    public var appName: String
    public var bundleID: String?
    public var title: String
    public var message: String
    public var isCritical: Bool
    public var date: Date
    public var count: Int

    public init(appName: String, bundleID: String? = nil, title: String, message: String,
                isCritical: Bool = false, date: Date = Date()) {
        self.id = UUID()
        self.appName = appName
        self.bundleID = bundleID
        self.title = title
        self.message = message
        self.isCritical = isCritical
        self.date = date
        self.count = 1
    }

    var groupKey: String { "\(appName)\u{1F}\(title)\u{1F}\(isCritical)" }
}

/// Cola con agrupación. El tiempo de una notificación solo corre mientras está visible,
/// así un aviso de volumen no la "consume" en segundo plano.
public struct NotificationQueue {
    public private(set) var current: IslandNotification?
    public private(set) var pending: [IslandNotification] = []
    public private(set) var history: [IslandNotification] = []
    public private(set) var remaining: TimeInterval = 0
    public var duration: TimeInterval
    public let maxPending: Int
    public let maxHistory: Int

    public init(duration: TimeInterval = 5, maxPending: Int = 20, maxHistory: Int = 30) {
        self.duration = duration
        self.maxPending = maxPending
        self.maxHistory = maxHistory
    }

    public mutating func push(_ n: IslandNotification) {
        record(n)
        if var c = current, c.groupKey == n.groupKey {
            c.count += 1
            c.message = n.message
            current = c
            remaining = duration
            return
        }
        if let i = pending.firstIndex(where: { $0.groupKey == n.groupKey }) {
            pending[i].count += 1
            pending[i].message = n.message
            return
        }
        if n.isCritical {
            if let c = current, !c.isCritical { pending.insert(c, at: 0); current = nil }
            let index = pending.firstIndex { !$0.isCritical } ?? pending.count
            pending.insert(n, at: index)
        } else {
            pending.append(n)
        }
        while pending.count > maxPending { pending.removeLast() }
        if current == nil { advance() }
    }

    public mutating func elapse(_ dt: TimeInterval, visible: Bool) {
        guard current != nil, visible else { return }
        remaining -= max(0, dt)
        if remaining <= 0 { advance() }
    }

    public mutating func dismissCurrent() { advance() }

    public mutating func clear() {
        current = nil
        pending = []
        history = []
        remaining = 0
    }

    private mutating func advance() {
        if pending.isEmpty {
            current = nil
            remaining = 0
        } else {
            current = pending.removeFirst()
            // Las críticas permanecen el doble.
            remaining = (current?.isCritical == true) ? duration * 2 : duration
        }
    }

    private mutating func record(_ n: IslandNotification) {
        history.insert(n, at: 0)
        if history.count > maxHistory { history.removeLast(history.count - maxHistory) }
    }
}

public struct RateLimiter {
    private var stamps: [Date] = []
    public let limit: Int
    public let window: TimeInterval

    public init(limit: Int, window: TimeInterval) {
        self.limit = limit
        self.window = window
    }

    public mutating func allow(now: Date = Date()) -> Bool {
        stamps.removeAll { now.timeIntervalSince($0) >= window }
        guard stamps.count < limit else { return false }
        stamps.append(now)
        return true
    }
}
