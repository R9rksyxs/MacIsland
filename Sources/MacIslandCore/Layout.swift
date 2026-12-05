import Foundation
import CoreGraphics

public struct IslandLayout: Equatable {
    /// Cuerpo de la isla, sin contar las curvas cóncavas superiores.
    public var size: CGSize
    public var topRadius: CGFloat
    public var bottomRadius: CGFloat
    public var visible: Bool

    public static func compute(state: IslandState, presentation: Presentation,
                               notch: NotchGeometry, prefs: Preferences,
                               hovering: Bool) -> IslandLayout {
        switch state {
        case .expanded:
            let width = max(CGFloat(prefs.expandedWidth), notch.width + 140)
            return IslandLayout(size: CGSize(width: width, height: notch.height + 136),
                                topRadius: 12, bottomRadius: CGFloat(prefs.cornerRadius), visible: true)
        case .large:
            let width = max(CGFloat(prefs.largeWidth), notch.width + 300)
            return IslandLayout(size: CGSize(width: width, height: notch.height + 262),
                                topRadius: 14, bottomRadius: CGFloat(prefs.cornerRadius) + 4, visible: true)
        case .compact:
            let wing = compactWing(presentation, prefs: prefs)
            var width = notch.width + wing * 2
            var height = notch.height
            var bottom: CGFloat = 10
            if presentation.primary == .notification || presentation.primary == .criticalAlert {
                width = max(width, notch.width + 150)
                height += 54
                bottom = 20
            }
            if hovering && prefs.hoverBehavior != .none {
                width += 12
                height += 4
            }
            // Sin notch físico y sin actividad, la cápsula puede ocultarse por completo.
            let visible = presentation.primary != nil || prefs.showIdleCapsule || hovering
            return IslandLayout(size: CGSize(width: width, height: height),
                                topRadius: 6, bottomRadius: bottom, visible: visible)
        }
    }

    public static func compactWing(_ p: Presentation, prefs: Preferences) -> CGFloat {
        let base = CGFloat(prefs.compactWing)
        switch p.primary {
        case nil: return prefs.showClock ? max(base, 52) : 0
        case .media: return p.secondary == .timer || p.secondary == .stopwatch ? max(base, 64) : base
        case .timer, .stopwatch: return max(base, 64)
        case .volume, .brightness: return max(base, 90)
        case .clipboard: return max(base, 76)
        case .battery, .download: return max(base, 60)
        case .notification, .criticalAlert: return base
        }
    }

    /// Tamaño fijo de la ventana: la isla se anima dentro, sin redimensionar el NSPanel.
    public static func canvas(notch: NotchGeometry, prefs: Preferences) -> CGSize {
        let large = compute(state: .large, presentation: Presentation(primary: nil, secondary: nil),
                            notch: notch, prefs: prefs, hovering: false)
        return CGSize(width: large.size.width + 80, height: large.size.height + 50)
    }
}
