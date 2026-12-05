import SwiftUI
import AppKit
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Pulsación con rebote, común a todos los controles.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.82 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

struct TransportButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 16
    var diameter: CGFloat = 36
    let action: () -> Void
    @State var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: diameter, height: diameter)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.13 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .onHover { inside in withAnimation(.easeOut(duration: 0.16)) { hovering = inside } }
        .animation(.snappy(duration: 0.25), value: symbol)
        .help(label)
        .accessibilityLabel(label)
    }
}

struct TransportRow: View {
    @ObservedObject var media: MediaService
    let info: NowPlaying
    var large = false

    var body: some View {
        let tracks = info.source.supportsTrackSkipping
        HStack(spacing: large ? 22 : 18) {
            TransportButton(symbol: tracks ? "backward.fill" : "gobackward.10", label: tracks ? "Anterior" : "Retroceder 10 segundos",
                            size: large ? 19 : 16, diameter: large ? 40 : 34) { media.previous() }
            TransportButton(symbol: info.isPlaying ? "pause.fill" : "play.fill", label: info.isPlaying ? "Pausar" : "Reproducir",
                            size: large ? 27 : 22, diameter: large ? 48 : 38) { media.togglePlayPause() }
            TransportButton(symbol: tracks ? "forward.fill" : "goforward.10", label: tracks ? "Siguiente" : "Avanzar 10 segundos",
                            size: large ? 19 : 16, diameter: large ? 40 : 34) { media.next() }
        }
    }
}

/// Barra de progreso continua. Engorda al pasar el cursor y solo salta al soltar.
struct Scrubber: View {
    let info: NowPlaying
    let accent: Color
    let onSeek: (TimeInterval) -> Void
    @State var drag: Double? = nil
    @State var hovering = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !info.isPlaying || drag != nil)) { context in
            let live = info.position(at: context.date)
            let fraction = drag ?? (info.duration > 0 ? live / info.duration : 0)
            let shown = drag.map { $0 * info.duration } ?? live
            HStack(spacing: 8) {
                Text(Format.time(shown)).frame(width: 40, alignment: .trailing)
                bar(fraction)
                Text(info.duration > 0 ? "-" + Format.time(info.duration - shown) : "EN VIVO")
                    .frame(width: 46, alignment: .leading)
            }
            .font(.system(size: 10, weight: .semibold)).monospacedDigit()
            .foregroundStyle(Color.white.opacity(drag == nil ? 0.5 : 0.95))
        }
        .frame(height: 16)
    }

    private func bar(_ fraction: Double) -> some View {
        let active = hovering || drag != nil
        return GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.17))
                Rectangle()
                    .fill(LinearGradient(colors: [accent.opacity(0.75), accent], startPoint: .leading, endPoint: .trailing))
                    .frame(width: geometry.size.width * min(1, max(0, fraction)))
            }
            .frame(height: active ? 8 : 5)
            .clipShape(Capsule())
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard info.duration > 0 else { return }
                    drag = min(1, max(0, value.location.x / max(1, geometry.size.width)))
                }
                .onEnded { _ in
                    if let target = drag { onSeek(target * info.duration) }
                    drag = nil
                })
        }
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.28, dampingFraction: 0.75), value: active)
    }
}

/// Texto principal que se sustituye con un deslizamiento al cambiar de pista.
struct TrackText: View {
    let info: NowPlaying
    var large = false

    var body: some View {
        ZStack(alignment: .leading) { lines }
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: large ? 4 : 2) {
            Text(info.title)
                .font(.system(size: large ? 18 : 14, weight: .semibold))
                .lineLimit(large ? 2 : 1)
            Text(info.artist.isEmpty ? appName(for: info.source.bundleID) : info.artist)
                .font(.system(size: large ? 13 : 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.6))
                .lineLimit(1)
            if large && !info.album.isEmpty {
                Text(info.album).font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.4)).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(info.trackKey)
        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)),
                                removal: .opacity.combined(with: .offset(y: -8))))
    }
}

/// Reproductor de la vista expandida: la página principal.
struct MediaHero: View {
    @ObservedObject var media: MediaService
    let info: NowPlaying
    let namespace: Namespace.ID

    var body: some View {
        let accent = Color(nsColor: media.accent)
        VStack(spacing: 6) {
            HStack(spacing: 14) {
                ArtworkView(image: media.artwork, width: info.isVideo ? 102 : 60, height: info.isVideo ? 58 : 60,
                            accent: accent, video: info.isVideo, glow: true)
                    .matchedGeometryEffect(id: "artwork", in: namespace)
                TrackText(info: info)
                EqualizerView(playing: info.isPlaying, tint: media.accent).frame(width: 20, height: 16)
            }
            .frame(height: 62)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: info.trackKey)
            Scrubber(info: info, accent: accent) { media.seek(to: $0) }
            TransportRow(media: media, info: info)
        }
    }
}

/// Reproductor de la vista ampliada.
struct MediaStage: View {
    @ObservedObject var media: MediaService
    @ObservedObject var volume: VolumeService
    let info: NowPlaying
    let showVolume: Bool
    let namespace: Namespace.ID

    var body: some View {
        let accent = Color(nsColor: media.accent)
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 18) {
                ArtworkView(image: media.artwork, width: info.isVideo ? 232 : 142, height: info.isVideo ? 132 : 142,
                            accent: accent, video: info.isVideo, glow: true)
                    .matchedGeometryEffect(id: "artwork", in: namespace)
                VStack(alignment: .leading, spacing: 8) {
                    sourceChips
                    TrackText(info: info, large: true)
                    if let error = media.lastError {
                        Text(error).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(2)
                    }
                }
                .animation(.spring(response: 0.4, dampingFraction: 0.85), value: info.trackKey)
            }
            .frame(height: 146)
            Scrubber(info: info, accent: accent) { media.seek(to: $0) }
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    if showVolume {
                        Image(systemName: volume.symbolName).frame(width: 18)
                            .contentTransition(.symbolEffect(.replace))
                        LevelBar(value: volume.muted ? 0 : volume.level) { volume.setLevel($0) }
                    }
                }
                .frame(width: 130)
                Spacer(minLength: 0)
                TransportRow(media: media, info: info, large: true)
                Spacer(minLength: 0)
                HStack {
                    Spacer()
                    EqualizerView(playing: info.isPlaying, tint: media.accent).frame(width: 24, height: 18)
                }
                .frame(width: 130)
            }
        }
    }

    @ViewBuilder private var sourceChips: some View {
        HStack(spacing: 6) {
            ForEach(media.sources, id: \.self) { source in
                let selected = source == info.source
                Button { withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { media.select(source) } } label: {
                    HStack(spacing: 5) {
                        AppIconView(bundleID: source.bundleID, fallback: "play.fill", size: 14)
                        if selected { Text(appName(for: source.bundleID)).lineLimit(1) }
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 8).frame(height: 22)
                    .background(Capsule().fill(Color.white.opacity(selected ? 0.14 : 0.06)))
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(appName(for: source.bundleID))
            }
        }
    }
}

struct MediaEmptyView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaService
    var large = false

    var body: some View {
        VStack(spacing: large ? 14 : 8) {
            Image(systemName: "play.square.stack.fill")
                .font(.system(size: large ? 46 : 28))
                .foregroundStyle(LinearGradient(colors: [.pink, .purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
            Text("Nada reproduciéndose").font(.system(size: large ? 17 : 13, weight: .semibold))
            if large {
                Text("Pon música o un vídeo y aparecerá aquí.")
                    .foregroundStyle(Color.white.opacity(0.5))
            }
            HStack(spacing: 8) {
                appButton("Música", id: "com.apple.Music")
                appButton("Spotify", id: "com.spotify.client")
                Button("YouTube") { if let url = URL(string: "https://www.youtube.com") { NSWorkspace.shared.open(url) } }
                if !model.store.prefs.browserVideo {
                    Button("Activar vídeos") {
                        model.store.prefs.browserVideo = true
                        model.send(.close)
                        model.openPreferences()
                    }
                }
            }
            .buttonStyle(IslandButtonStyle())
            .font(.system(size: 11, weight: .semibold))
            if let error = media.lastError {
                Text(error).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(2).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func appButton(_ title: String, id: String) -> some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Button(title) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
        }
    }
}
