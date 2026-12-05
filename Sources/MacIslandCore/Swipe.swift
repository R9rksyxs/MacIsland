import Foundation
import CoreGraphics

/// Gesto horizontal para cambiar de pestaña. Las distancias se miden en "anchos de página":
/// negativo = dedos hacia la izquierda (pestaña siguiente).
public struct SwipeGesture: Equatable {
    /// `nil` mientras no se sabe si el movimiento es horizontal o vertical.
    public private(set) var isHorizontal: Bool?
    private var x = 0.0

    public init() {}

    public var travel: Double { isHorizontal == true ? x : 0 }

    public mutating func update(x: Double, y: Double) {
        self.x = x
        if isHorizontal == nil && max(abs(x), abs(y)) > 0.03 {
            isHorizontal = abs(x) > abs(y) * 1.3
        }
    }

    /// +1 pestaña siguiente, -1 anterior, 0 vuelve a su sitio.
    public static func step(for travel: Double) -> Int {
        travel <= -0.16 ? 1 : (travel >= 0.16 ? -1 : 0)
    }

    /// En los extremos la página opone resistencia.
    public static func resisted(_ travel: Double, canGoBack: Bool, canGoForward: Bool) -> Double {
        let value = min(1, max(-1, travel))
        let blocked = (value > 0 && !canGoBack) || (value < 0 && !canGoForward)
        return blocked ? value * 0.18 : value
    }
}

/// Convierte posiciones normalizadas del trackpad en el desplazamiento de un gesto de tres dedos.
public struct ThreeFingerTracker {
    public enum Output: Equatable { case idle, moved(dx: Double, dy: Double), ended, cancelled }

    private var origin: CGPoint?

    public init() {}

    public mutating func update(_ points: [CGPoint]) -> Output {
        if points.count == 3 {
            let centre = CGPoint(x: points.reduce(0) { $0 + $1.x } / 3, y: points.reduce(0) { $0 + $1.y } / 3)
            guard let start = origin else {
                origin = centre
                return .moved(dx: 0, dy: 0)
            }
            return .moved(dx: Double(centre.x - start.x), dy: Double(centre.y - start.y))
        }
        guard origin != nil else { return .idle }
        origin = nil
        // Cuatro o más dedos son un gesto del sistema.
        return points.count > 3 ? .cancelled : .ended
    }
}
