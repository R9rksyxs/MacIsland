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

/// Entrada y salida del contenido: desenfoque, fundido y una ligera escala desde el notch.
struct BlurFade: ViewModifier {
    var hidden: Bool
    func body(content: Content) -> some View {
        content
            .blur(radius: hidden ? 6 : 0)
            .opacity(hidden ? 0 : 1)
            .scaleEffect(hidden ? 0.94 : 1, anchor: .top)
    }
}

extension AnyTransition {
    static var island: AnyTransition {
        let fade = AnyTransition.modifier(active: BlurFade(hidden: true), identity: BlurFade(hidden: false))
        // El contenido acompaña a la forma desde el primer fotograma: nunca crece un bloque vacío.
        return .asymmetric(insertion: fade.animation(.spring(response: 0.3, dampingFraction: 0.88)),
                           removal: fade.animation(.easeOut(duration: 0.14)))
    }
}

struct IslandRootView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var store: SettingsStore
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Namespace var namespace

    /// Al abrir hay un rebote contenido; al cerrar, la isla se recoge sin oscilar.
    private var spring: Animation {
        if reduceMotion { return .easeInOut(duration: 0.15) }
        let speed = store.prefs.animationSpeed
        return model.state == .compact
            ? .spring(response: 0.38 / speed, dampingFraction: 0.88, blendDuration: 0.12)
            : .spring(response: 0.46 / speed, dampingFraction: 0.75, blendDuration: 0.12)
    }

    private func contentSize(_ state: IslandState) -> CGSize {
        IslandLayout.compute(state: state, presentation: model.presentation, notch: model.notch,
                             prefs: store.prefs,
                             hovering: model.machine.pointerInside && state == .compact).size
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

    /// Cada contenido se maqueta con su tamaño final: el texto no se recoloca mientras la isla crece.
    @ViewBuilder private var content: some View {
        let transition: AnyTransition = reduceMotion ? .opacity : .island
        switch model.state {
        case .compact:
            CompactView(model: model, media: model.media, timers: model.timers, volume: model.volume,
                        brightness: model.brightness, battery: model.battery,
                        clipboard: model.clipboard, namespace: namespace)
                .frame(width: contentSize(.compact).width, height: contentSize(.compact).height, alignment: .top)
                .transition(transition)
        case .expanded:
            ExpandedView(model: model, media: model.media, timers: model.timers, volume: model.volume,
                         brightness: model.brightness, battery: model.battery,
                         clipboard: model.clipboard, shelf: model.shelf, namespace: namespace)
                .frame(width: contentSize(.expanded).width, height: contentSize(.expanded).height, alignment: .top)
                .transition(transition)
        case .large:
            LargeView(model: model, media: model.media, timers: model.timers, volume: model.volume,
                      brightness: model.brightness, battery: model.battery,
                      clipboard: model.clipboard, shelf: model.shelf, pager: model.pager,
                      namespace: namespace)
                .frame(width: contentSize(.large).width, height: contentSize(.large).height, alignment: .top)
                .transition(transition)
        }
    }
}
