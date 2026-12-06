import SwiftUI
import AppKit
import QuartzCore
#if canImport(MacIslandCore)
import MacIslandCore
#endif

struct IslandButtonStyle: ButtonStyle {
    var prominent = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 10)
            .frame(minWidth: 28, minHeight: 28)
            .background(Capsule().fill(Color.white.opacity(prominent ? 0.2 : 0.1)))
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct IconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 13
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
        }
        .buttonStyle(IslandButtonStyle(prominent: prominent))
        .help(label)
        .accessibilityLabel(label)
    }
}

struct ArtworkView: View {
    let image: NSImage?
    let width: CGFloat
    let height: CGFloat
    var accent: Color = .white
    var video = false
    var glow = false

    var body: some View {
        let radius = min(width, height) * (video ? 0.16 : 0.22)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if let image = image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: width, height: height)
                    .id(ObjectIdentifier(image))
                    .transition(.opacity)
            } else {
                LinearGradient(colors: [Color(white: 0.22), Color(white: 0.1)], startPoint: .top, endPoint: .bottom)
                Image(systemName: video ? "play.rectangle.fill" : "music.note")
                    .font(.system(size: min(width, height) * 0.4)).foregroundStyle(Color.white.opacity(0.45))
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
        .shadow(color: glow && image != nil ? accent.opacity(0.4) : .clear, radius: glow ? 14 : 0, y: 3)
        .animation(.easeInOut(duration: 0.35), value: image)
    }
}

/// Barras animadas con Core Animation: el trabajo lo hace el servidor de render, sin CPU de la app.
struct EqualizerView: NSViewRepresentable {
    var playing: Bool
    var tint: NSColor = .white

    func makeNSView(context: Context) -> EqualizerNSView { EqualizerNSView() }
    func updateNSView(_ view: EqualizerNSView, context: Context) {
        view.tint = tint
        view.playing = playing
    }
}

final class EqualizerNSView: NSView {
    private let bars: [CALayer] = (0..<4).map { _ in CALayer() }
    var playing = false { didSet { if oldValue != playing { animate() } } }
    var tint = NSColor.white { didSet { for bar in bars { bar.backgroundColor = tint.cgColor } } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        for bar in bars {
            bar.backgroundColor = NSColor.white.cgColor
            bar.cornerRadius = 1.25
            bar.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer?.addSublayer(bar)
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let width: CGFloat = 2.5, gap: CGFloat = 2
        let total = CGFloat(bars.count) * width + CGFloat(bars.count - 1) * gap
        for (i, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            bar.position = CGPoint(x: (bounds.width - total) / 2 + width / 2 + CGFloat(i) * (width + gap),
                                   y: bounds.midY)
        }
        CATransaction.commit()
        animate()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        animate()
    }

    private func animate() {
        for (i, bar) in bars.enumerated() {
            bar.removeAllAnimations()
            bar.transform = CATransform3DMakeScale(1, 0.25, 1)
            guard playing, window != nil else { continue }
            let a = CAKeyframeAnimation(keyPath: "transform.scale.y")
            a.values = [0.25, 0.9, 0.45, 1.0, 0.25]
            a.duration = 0.9 + Double(i) * 0.17
            a.repeatCount = .infinity
            a.timeOffset = Double(i) * 0.31
            a.isRemovedOnCompletion = false
            bar.add(a, forKey: "level")
        }
    }
}

struct LevelBar: View {
    var value: Double
    var tint: Color = .white
    var onChange: ((Double) -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18))
                Capsule().fill(tint).frame(width: geo.size.width * min(1, max(0, value)))
            }
            .frame(height: 5)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                onChange?(min(1, max(0, g.location.x / max(1, geo.size.width))))
            }, including: onChange == nil ? .none : .all)
        }
        .frame(height: 14)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: value)
    }
}

struct ProgressRing<Label: View>: View {
    var progress: Double
    var tint: Color = .orange
    @ViewBuilder var label: Label

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.15), lineWidth: 4)
            Circle().trim(from: 0, to: min(1, max(0, progress)))
                .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            label
        }
    }
}

struct AppIconView: View {
    let bundleID: String?
    var fallback = "bell.fill"
    var size: CGFloat = 30

    var body: some View {
        if let id = bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: size, height: size)
        } else {
            Image(systemName: fallback)
                .font(.system(size: size * 0.5, weight: .semibold))
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * 0.25).fill(Color.white.opacity(0.14)))
        }
    }
}

func appName(for bundleID: String) -> String {
    switch bundleID {
    case "com.spotify.client": return "Spotify"
    case "com.apple.Music": return "Música"
    default:
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return url.deletingPathExtension().lastPathComponent
    }
}
