import SwiftUI
import AppKit
import QuartzCore
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Panel plano que se inclina en 3D con una perspectiva real de Core Animation.
/// El contenido se dibuja con SwiftUI en una imagen y se vuelve a dibujar solo cuando cambia `key`.
struct Tilted<Content: View>: NSViewRepresentable {
    let design: CGSize
    let scale: CGFloat
    /// Grados sobre el eje vertical. Positivo: el borde derecho se aleja. Negativo: lo hace el izquierdo.
    let angle: Double
    let key: AnyHashable
    let content: Content

    func makeNSView(context: Context) -> TiltView {
        let view = TiltView()
        view.angle = angle
        view.show(render(), key: key, animated: false)
        return view
    }

    func updateNSView(_ view: TiltView, context: Context) {
        view.angle = angle
        if view.key != key { view.show(render(), key: key, animated: true) }
    }

    @MainActor private func render() -> CGImage? {
        let renderer = ImageRenderer(content: content.frame(width: design.width, height: design.height))
        renderer.scale = max(2, ceil(scale * 2))
        return renderer.cgImage
    }
}

final class TiltView: NSView {
    private let face = CALayer()
    private(set) var key: AnyHashable?
    var angle = 0.0 { didSet { if oldValue != angle { needsLayout = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        face.contentsGravity = .resize
        face.minificationFilter = .trilinear
        face.shadowColor = NSColor.black.cgColor
        face.shadowOpacity = 0.55
        face.shadowRadius = 36
        face.shadowOffset = CGSize(width: 0, height: -14)
        layer?.addSublayer(face)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ image: CGImage?, key: AnyHashable, animated: Bool) {
        self.key = key
        if animated {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.45
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            face.add(fade, forKey: "content")
        }
        face.contents = image
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        face.bounds = CGRect(origin: .zero, size: bounds.size)
        face.position = CGPoint(x: bounds.midX, y: bounds.midY)
        face.contentsScale = window?.backingScaleFactor ?? 2
        var transform = CATransform3DIdentity
        transform.m34 = -1.0 / max(600, bounds.width * 2.2)      // perspectiva: cuanto menor, más marcada
        face.transform = CATransform3DRotate(transform, CGFloat(angle) * .pi / 180, 0, 1, 0)
        CATransaction.commit()
    }
}

/// Canción y letra sobre el salvapantallas: letra a la izquierda y carátula a la derecha, ambas
/// inclinadas hacia el centro como dos pantallas.
struct SleepScreenView: View {
    @ObservedObject var media: MediaService
    @ObservedObject var lyrics: LyricsService
    let showLyrics: Bool
    /// Fondo propio (pantalla de reposo de MacIsland). Sin él, el salvapantallas se ve detrás.
    let backdrop: Bool

    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.height / 900, geometry.size.width / 1700)
            let lyricsSize = CGSize(width: 640, height: 640)
            let cardSize = CGSize(width: 440, height: 600)
            ZStack {
                if backdrop { background }
                // Un velo suave en los bordes para que se lea sobre cualquier salvapantallas.
                HStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .leading, endPoint: .trailing)
                }
                if let info = media.nowPlaying {
                    HStack(spacing: 0) {
                        if showLyrics {
                            lyricsPanel(info: info, size: lyricsSize, scale: scale)
                        }
                        Spacer(minLength: 0)
                        Tilted(design: cardSize, scale: scale, angle: -24,
                               key: AnyHashable(info.trackKey + (media.artwork == nil ? "·" : "▪")),
                               content: SleepCard(info: info, artwork: media.artwork, accent: Color(nsColor: media.accent)))
                            .frame(width: cardSize.width * scale, height: cardSize.height * scale)
                    }
                    .padding(.horizontal, geometry.size.width * 0.07)
                    .transition(.opacity)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .animation(.easeInOut(duration: 0.6), value: media.nowPlaying?.trackKey)
        }
        .ignoresSafeArea()
    }

    /// Negro puro con un resplandor desenfocado de la carátula.
    private var background: some View {
        ZStack {
            Color.black
            if let art = media.artwork {
                Image(nsImage: art).resizable().scaledToFill()
                    .blur(radius: 90).opacity(0.32).scaleEffect(1.4)
            } else {
                Color(nsColor: media.accent).opacity(0.12)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: media.nowPlaying?.trackKey)
    }

    private func lyricsPanel(info: NowPlaying, size: CGSize, scale: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            lyricsFace(info: info, date: context.date, size: size, scale: scale)
        }
    }

    private func lyricsFace(info: NowPlaying, date: Date, size: CGSize, scale: CGFloat) -> some View {
        var current: Int?
        var kind = "f"
        switch lyrics.state {
        case .found(let found): current = found.index(at: info.position(at: date))
        case .loading: kind = "l"
        case .missing: kind = "m"
        case .idle: kind = "i"
        }
        let key = "\(info.trackKey)|\(kind)|\(current ?? -1)"
        return Tilted(design: size, scale: scale, angle: 24, key: AnyHashable(key),
                      content: LyricsPanel(state: lyrics.state, current: current, accent: Color(nsColor: media.accent)))
            .frame(width: size.width * scale, height: size.height * scale)
    }
}

struct SleepCard: View {
    let info: NowPlaying
    let artwork: NSImage?
    let accent: Color

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                // Halo del color de la portada.
                if let artwork = artwork {
                    Image(nsImage: artwork).resizable().scaledToFill()
                        .frame(width: 330, height: 330).blur(radius: 44).opacity(0.55)
                } else {
                    Circle().fill(accent.opacity(0.35)).frame(width: 300, height: 300).blur(radius: 50)
                }
                cover.frame(width: 340, height: 340)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            }
            .frame(width: 440, height: 380)
            VStack(spacing: 6) {
                Text(info.title).font(.system(size: 30, weight: .semibold)).lineLimit(2)
                if !info.artist.isEmpty {
                    Text(info.artist).font(.system(size: 20, weight: .medium)).foregroundStyle(Color.white.opacity(0.7))
                        .lineLimit(1)
                }
                if !info.album.isEmpty {
                    Text(info.album).font(.system(size: 15)).foregroundStyle(Color.white.opacity(0.45)).lineLimit(1)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .shadow(color: .black.opacity(0.6), radius: 8)
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder private var cover: some View {
        if let artwork = artwork {
            Image(nsImage: artwork).resizable().scaledToFill()
        } else {
            ZStack {
                LinearGradient(colors: [accent.opacity(0.9), Color(white: 0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "music.note").font(.system(size: 110, weight: .light)).foregroundStyle(.white.opacity(0.85))
            }
        }
    }
}

struct LyricsPanel: View {
    let state: LyricsService.State
    let current: Int?
    let accent: Color

    var body: some View {
        Group {
            switch state {
            case .found(let lyrics) where lyrics.synced: synced(lyrics)
            case .found(let lyrics): plain(lyrics)
            case .missing: note("Letra no disponible para esta canción")
            case .idle, .loading: Color.clear
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.leading, 30)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 20, weight: .medium)).foregroundStyle(Color.white.opacity(0.4))
            .frame(maxHeight: .infinity)
    }

    /// Línea actual en el centro, las anteriores arriba y las siguientes abajo, cada vez más tenues.
    private func synced(_ lyrics: Lyrics) -> some View {
        let index = current ?? -1
        let before = Array(max(0, index - 3)..<max(0, index))
        let after = Array((index + 1)..<min(lyrics.lines.count, index + 5))
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(before, id: \.self) { i in
                    row(lyrics.lines[i].text, distance: index - i)
                }
            }
            .frame(height: 220, alignment: .bottom)
            Group {
                if index >= 0 {
                    Text(display(lyrics.lines[index].text))
                        .font(.system(size: 40, weight: .bold))
                        .shadow(color: accent.opacity(0.55), radius: 18)
                } else {
                    Text("♪").font(.system(size: 40, weight: .bold)).foregroundStyle(Color.white.opacity(0.5))
                }
            }
            .frame(height: 130, alignment: .leading)
            .lineLimit(3).minimumScaleFactor(0.7)
            VStack(alignment: .leading, spacing: 16) {
                ForEach(after, id: \.self) { i in row(lyrics.lines[i].text, distance: i - index) }
            }
            .frame(height: 220, alignment: .top)
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.22),
                                     .init(color: .black, location: 0.78), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
    }

    private func row(_ text: String, distance: Int) -> some View {
        Text(display(text)).font(.system(size: 26, weight: .semibold)).lineLimit(2)
            .foregroundStyle(Color.white.opacity(max(0.12, 0.5 - Double(distance - 1) * 0.14)))
    }

    private func display(_ text: String) -> String { text.isEmpty ? "♪" : text }

    /// Letra sin tiempos: se muestra quieta, sin fingir sincronización.
    private func plain(_ lyrics: Lyrics) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("LETRA SIN SINCRONIZAR").font(.system(size: 13, weight: .bold)).tracking(2)
                .foregroundStyle(Color.white.opacity(0.4))
            ForEach(Array(lyrics.lines.prefix(12).enumerated()), id: \.offset) { _, line in
                Text(display(line.text)).font(.system(size: 22, weight: .medium)).lineLimit(1)
                    .foregroundStyle(Color.white.opacity(0.75))
            }
        }
        .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
    }
}
