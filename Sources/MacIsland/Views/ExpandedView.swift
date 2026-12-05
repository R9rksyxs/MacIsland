import SwiftUI
#if canImport(MacIslandCore)
import MacIslandCore
#endif

struct ExpandedView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaService
    @ObservedObject var timers: TimerService
    @ObservedObject var volume: VolumeService
    @ObservedObject var brightness: BrightnessService
    @ObservedObject var battery: BatteryService
    @ObservedObject var clipboard: ClipboardService
    @ObservedObject var downloads: DownloadService

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: model.notch.height)
            card
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 14)
                .frame(maxHeight: .infinity)
        }
        .foregroundStyle(.white)
    }

    private var header: some View {
        HStack(spacing: 0) {
            TimelineView(.everyMinute) { context in
                Text(context.date, format: .dateTime.hour().minute()).monospacedDigit()
            }
            .padding(.leading, 16)
            Spacer()
            if model.store.prefs.batteryEnabled, let r = battery.reading {
                Label("\(r.percent) %", systemImage: r.symbolName).monospacedDigit().labelStyle(.titleAndIcon)
            }
            Button { model.openLarge(model.largeTab) } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ampliar")
            .padding(.leading, 8)
            .padding(.trailing, 16)
        }
        .font(.system(size: 11, weight: .semibold))
    }

    @ViewBuilder private var card: some View {
        switch model.presentation.primary {
        case .notification, .criticalAlert:
            if let note = model.queue.current {
                HStack {
                    NotificationRow(note: note)
                    IconButton(symbol: "xmark", label: "Descartar") { model.dismissNotification() }
                }
            }
        case .volume:
            LevelCard(symbol: volume.symbolName, title: "Volumen", value: volume.muted ? 0 : volume.level) {
                volume.setLevel($0)
            }
        case .brightness:
            LevelCard(symbol: "sun.max.fill", title: "Brillo", value: brightness.level) { brightness.setLevel($0) }
        case .clipboard:
            ClipboardCard(clipboard: clipboard)
        case .timer, .stopwatch:
            TimerCard(timers: timers)
        case .download:
            if let item = downloads.items.first(where: { $0.isActive }) {
                DownloadRow(item: item, downloads: downloads)
            }
        default:
            if model.store.prefs.mediaEnabled, let info = media.nowPlaying {
                MediaCard(media: media, info: info)
            } else if timers.isCountdownActive || timers.stopwatch.isActive {
                TimerCard(timers: timers)
            } else {
                OverviewCard(model: model)
            }
        }
    }
}

struct MediaCard: View {
    @ObservedObject var media: MediaService
    let info: NowPlaying
    var artSize: CGFloat = 52

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                ArtworkView(image: media.artwork, size: artSize)
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(info.artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    Text(appName(for: info.source.bundleID)).font(.system(size: 10)).foregroundStyle(.tertiary)
                }
                Spacer(minLength: 4)
                MediaControls(media: media, playing: info.isPlaying)
            }
            TimelineView(.periodic(from: .now, by: info.isPlaying ? 0.5 : 60)) { context in
                let position = info.position(at: context.date)
                HStack(spacing: 8) {
                    Text(Format.time(position))
                    LevelBar(value: info.duration > 0 ? position / info.duration : 0,
                             onChange: info.duration > 0 ? { media.seek(to: $0 * info.duration) } : nil)
                    Text(info.duration > 0 ? "-" + Format.time(info.duration - position) : "--:--")
                }
                .font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }
}

struct MediaControls: View {
    @ObservedObject var media: MediaService
    var playing: Bool

    var body: some View {
        HStack(spacing: 6) {
            IconButton(symbol: "backward.fill", label: "Anterior") { media.previous() }
            IconButton(symbol: playing ? "pause.fill" : "play.fill", label: playing ? "Pausar" : "Reproducir",
                       size: 16, prominent: true) { media.togglePlayPause() }
            IconButton(symbol: "forward.fill", label: "Siguiente") { media.next() }
        }
    }
}

struct LevelCard: View {
    let symbol: String
    let title: String
    let value: Double
    let onChange: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Text("\(Int((value * 100).rounded())) %").monospacedDigit()
            }
            .font(.system(size: 13, weight: .semibold))
            LevelBar(value: value, onChange: onChange)
        }
    }
}

struct ClipboardCard: View {
    @ObservedObject var clipboard: ClipboardService

    var body: some View {
        if let entry = clipboard.latest {
            HStack(spacing: 12) {
                Image(systemName: entry.symbol).font(.system(size: 22))
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.kind).font(.system(size: 13, weight: .semibold))
                    Text(entry.preview ?? "Vista previa desactivada")
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                if entry.text != nil {
                    IconButton(symbol: "doc.on.doc", label: "Copiar de nuevo") { clipboard.copyAgain(entry) }
                }
            }
        }
    }
}

struct TimerCard: View {
    @ObservedObject var timers: TimerService

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            VStack(spacing: 10) {
                if timers.isCountdownActive {
                    HStack(spacing: 14) {
                        ProgressRing(progress: timers.countdown.progress(at: context.date)) {
                            Image(systemName: "timer").font(.system(size: 13))
                        }
                        .frame(width: 38, height: 38)
                        Text(Format.time(timers.countdown.remaining(at: context.date), roundUp: true))
                            .font(.system(size: 28, weight: .medium, design: .rounded)).monospacedDigit()
                        Spacer()
                        IconButton(symbol: timers.countdown.phase == .paused ? "play.fill" : "pause.fill",
                                   label: "Pausar o reanudar", prominent: true) { timers.togglePause() }
                        IconButton(symbol: "xmark", label: "Cancelar") { timers.cancel() }
                    }
                }
                if timers.stopwatch.isActive {
                    HStack(spacing: 14) {
                        Image(systemName: "stopwatch").font(.system(size: 18)).foregroundStyle(.yellow)
                        Text(Format.stopwatch(timers.stopwatch.elapsed(at: context.date)))
                            .font(.system(size: 24, weight: .medium, design: .rounded)).monospacedDigit()
                        Spacer()
                        IconButton(symbol: timers.stopwatch.isRunning ? "pause.fill" : "play.fill",
                                   label: "Pausar o reanudar", prominent: true) { timers.toggleStopwatch() }
                        IconButton(symbol: "arrow.counterclockwise", label: "Reiniciar") { timers.resetStopwatch() }
                    }
                }
            }
        }
    }
}

struct OverviewCard: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                .font(.system(size: 15, weight: .semibold))
            HStack(spacing: 8) {
                if model.store.prefs.timerEnabled {
                    ForEach([5, 15, 25], id: \.self) { m in
                        Button("\(m) min") { model.timers.start(Double(m * 60)) }.buttonStyle(IslandButtonStyle())
                    }
                }
                if model.store.prefs.stopwatchEnabled {
                    IconButton(symbol: "stopwatch", label: "Iniciar cronómetro") { model.timers.toggleStopwatch() }
                }
                Spacer()
                if model.store.prefs.mediaEnabled {
                    IconButton(symbol: "playpause.fill", label: "Reproducir o pausar") { model.media.togglePlayPause() }
                }
            }
            .font(.system(size: 12, weight: .medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
