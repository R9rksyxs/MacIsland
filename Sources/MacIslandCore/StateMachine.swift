import Foundation

public enum IslandState: Equatable {
    case compact, expanded, large
}

public enum IslandEvent: Equatable {
    case pointerEntered, pointerExited, click, openLarge, close, clickOutside, tick
}

public struct InteractionConfig: Equatable {
    public var hover: HoverBehavior
    public var click: ClickBehavior
    public var hoverDelay: TimeInterval
    public var collapseDelay: TimeInterval

    public init(hover: HoverBehavior, click: ClickBehavior, hoverDelay: TimeInterval, collapseDelay: TimeInterval) {
        self.hover = hover
        self.click = click
        self.hoverDelay = hoverDelay
        self.collapseDelay = collapseDelay
    }
}

/// Transiciones entre los tres estados. No usa temporizadores propios: expone `nextDeadline`.
public struct IslandStateMachine: Equatable {
    public private(set) var state: IslandState = .compact
    public private(set) var pointerInside = false
    public private(set) var expandAt: Date?
    public private(set) var collapseAt: Date?

    public init() {}

    public var nextDeadline: Date? {
        [expandAt, collapseAt].compactMap { $0 }.min()
    }

    /// Devuelve `true` si el clic debe alternar la reproducción en vez de cambiar de estado.
    @discardableResult
    public mutating func handle(_ event: IslandEvent, now: Date, config: InteractionConfig) -> Bool {
        switch event {
        case .pointerEntered:
            pointerInside = true
            collapseAt = nil
            if state == .compact && config.hover == .expand {
                expandAt = now.addingTimeInterval(config.hoverDelay)
            }
        case .pointerExited:
            pointerInside = false
            expandAt = nil
            if state != .compact { collapseAt = now.addingTimeInterval(config.collapseDelay) }
        case .click:
            expandAt = nil
            collapseAt = nil
            switch state {
            case .compact:
                switch config.click {
                case .expand: state = .expanded
                case .openLarge: state = .large
                case .playPause: return true
                }
            case .expanded: state = .large
            case .large: break
            }
        case .openLarge:
            state = .large
            expandAt = nil
            collapseAt = nil
        case .close, .clickOutside:
            state = .compact
            expandAt = nil
            collapseAt = nil
        case .tick:
            if let t = expandAt, now >= t {
                expandAt = nil
                if pointerInside && state == .compact { state = .expanded }
            }
            if let t = collapseAt, now >= t {
                collapseAt = nil
                if !pointerInside { state = .compact }
            }
        }
        return false
    }
}
