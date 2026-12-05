import Foundation
import CoreGraphics

/// Datos de una pantalla, extraídos de NSScreen. Se separan de AppKit para poder probarlos.
public struct ScreenMetrics: Equatable {
    public var frame: CGRect
    public var visibleMaxY: CGFloat
    /// `NSScreen.safeAreaInsets.top`. Mayor que cero solo si hay alojamiento de cámara.
    public var safeAreaTop: CGFloat
    /// Ancho de `auxiliaryTopLeftArea` / `auxiliaryTopRightArea`.
    public var leftAreaWidth: CGFloat?
    public var rightAreaWidth: CGFloat?

    public init(frame: CGRect, visibleMaxY: CGFloat, safeAreaTop: CGFloat,
                leftAreaWidth: CGFloat?, rightAreaWidth: CGFloat?) {
        self.frame = frame
        self.visibleMaxY = visibleMaxY
        self.safeAreaTop = safeAreaTop
        self.leftAreaWidth = leftAreaWidth
        self.rightAreaWidth = rightAreaWidth
    }
}

/// Posición del notch (real o virtual) en coordenadas globales de AppKit (origen abajo-izquierda).
public struct NotchGeometry: Equatable {
    public var hasPhysicalNotch: Bool
    public var width: CGFloat
    public var height: CGFloat
    public var centerX: CGFloat
    public var topY: CGFloat

    public static let virtualWidth: CGFloat = 180
    public static let fallbackHeight: CGFloat = 32

    public init(hasPhysicalNotch: Bool, width: CGFloat, height: CGFloat, centerX: CGFloat, topY: CGFloat) {
        self.hasPhysicalNotch = hasPhysicalNotch
        self.width = width
        self.height = height
        self.centerX = centerX
        self.topY = topY
    }

    public static func detect(_ m: ScreenMetrics, widthAdjustment: CGFloat = 0) -> NotchGeometry {
        if m.safeAreaTop > 0, let l = m.leftAreaWidth, let r = m.rightAreaWidth {
            let width = m.frame.width - l - r
            // Valores fuera de rango indican datos incoherentes: se usa la cápsula virtual.
            if width > 40, width < m.frame.width / 2 {
                return NotchGeometry(hasPhysicalNotch: true,
                                     width: width + widthAdjustment,
                                     height: m.safeAreaTop,
                                     centerX: m.frame.minX + l + width / 2,
                                     topY: m.frame.maxY)
            }
        }
        let menuBar = m.frame.maxY - m.visibleMaxY
        let height = menuBar >= 20 && menuBar <= 60 ? menuBar : fallbackHeight
        return NotchGeometry(hasPhysicalNotch: false,
                             width: virtualWidth + widthAdjustment,
                             height: height,
                             centerX: m.frame.midX,
                             topY: m.frame.maxY)
    }

    /// Rectángulo en pantalla de un cuerpo centrado bajo el borde superior.
    public func rect(for size: CGSize) -> CGRect {
        CGRect(x: centerX - size.width / 2, y: topY - size.height, width: size.width, height: size.height)
    }

    /// Prueba de impacto que incluye el borde superior: el puntero puede quedar exactamente en `maxY`.
    public static func hit(_ point: CGPoint, in rect: CGRect, slack: CGFloat = 0) -> Bool {
        let r = rect.insetBy(dx: -slack, dy: -slack)
        return point.x >= r.minX && point.x <= r.maxX && point.y >= r.minY && point.y <= r.maxY + 2
    }
}
