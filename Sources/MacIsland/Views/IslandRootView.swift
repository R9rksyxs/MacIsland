import SwiftUI
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Silueta del notch: curvas cóncavas arriba (se funden con el borde) y esquinas redondas abajo.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let t = min(topRadius, rect.height / 2, rect.width / 4)
        let b = min(bottomRadius, rect.height - t, rect.width / 2 - t)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY + t),
                       control: CGPoint(x: rect.minX + t, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t + b, y: rect.maxY),
                       control: CGPoint(x: rect.minX + t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - t, y: rect.maxY - b),
                       control: CGPoint(x: rect.maxX - t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                       control: CGPoint(x: rect.maxX - t, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

struct IslandRootView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var store: SettingsStore
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    private var spring: Animation {
        reduceMotion ? .easeInOut(duration: 0.15)
                     : .spring(response: 0.42 / store.prefs.animationSpeed, dampingFraction: 0.76)
    }

    var body: some View {
        VStack(spacing: 0) {
            island
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }

    private var island: some View {
        let layout = model.layout
        let shape = NotchShape(topRadius: layout.topRadius, bottomRadius: layout.bottomRadius)
        return ZStack(alignment: .top) {
            background
            content
                .frame(width: layout.size.width, height: layout.size.height, alignment: .top)
        }
        .frame(width: layout.size.width + layout.topRadius * 2, height: layout.size.height, alignment: .top)
        .clipShape(shape)
        .contentShape(shape)
        .onTapGesture { model.click() }
        .shadow(color: .black.opacity(store.prefs.showShadow && model.state != .compact ? 0.35 : 0),
                radius: 14, y: 6)
        .opacity(layout.visible ? 1 : 0)
        .animation(spring, value: layout)
        .animation(spring, value: model.state)
    }

    /// La franja del notch es siempre negro puro; el tema solo afecta a lo que crece por debajo.
    @ViewBuilder private var background: some View {
        if model.state == .compact {
            Color.black
        } else {
            let opacity = store.prefs.backgroundOpacity
            VStack(spacing: 0) {
                Color.black.frame(height: model.notch.height)
                switch store.prefs.theme {
                case .black:
                    LinearGradient(colors: [.black, .black.opacity(opacity)], startPoint: .top, endPoint: .bottom)
                case .graphite:
                    LinearGradient(colors: [.black, Color(white: 0.13).opacity(opacity)], startPoint: .top, endPoint: .bottom)
                case .glass:
                    ZStack {
                        Rectangle().fill(.ultraThinMaterial)
                        LinearGradient(colors: [.black, .black.opacity(min(opacity, 0.75))],
                                       startPoint: .top, endPoint: .bottom)
                    }
                }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .compact:
            CompactView(model: model, media: model.media, timers: model.timers, volume: model.volume,
                        brightness: model.brightness, battery: model.battery,
                        clipboard: model.clipboard, downloads: model.downloads)
                .transition(.opacity)
        case .expanded:
            ExpandedView(model: model, media: model.media, timers: model.timers, volume: model.volume,
                         brightness: model.brightness, battery: model.battery,
                         clipboard: model.clipboard, downloads: model.downloads)
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
        case .large:
            LargeView(model: model, media: model.media, timers: model.timers, volume: model.volume,
                      brightness: model.brightness, battery: model.battery,
                      clipboard: model.clipboard, downloads: model.downloads)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        }
    }
}
