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
    @ObservedObject var shelf: ShelfService
    let namespace: Namespace.ID

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: model.notch.height)
            ZStack { card }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 10)
                .frame(maxHeight: .infinity)
                .animation(.spring(response: 0.38, dampingFraction: 0.85), value: model.presentation)
        }
        .foregroundStyle(.white)
    }

    /// Estado secundario arriba, para que la música siga siendo la página principal.
    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                TimelineView(.everyMinute) { context in
                    Text(context.date, format: .dateTime.hour().minute()).monospacedDigit()
                }
                if timers.isCountdownActive {
                    Button { model.openLarge(.time) } label: {
                        TimelineView(.periodic(from: .now, by: 0.5)) { context in
                            Text(Format.time(timers.countdown.remaining(at: context.date), roundUp: true))
                                .monospacedDigit().foregroundStyle(.orange)
                        }
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.leading, 16)
            if model.store.prefs.shelfEnabled && !shelf.items.isEmpty {
                Button { model.openLarge(.files) } label: {
                    Label("\(shelf.items.count)", systemImage: "tray.full.fill").monospacedDigit()
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Abrir la bandeja")
                .padding(.leading, 8)
            }
            Spacer()
            status
            Button { model.openLarge(.media) } label: {
                Image(systemName: "chevron.down").frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Ampliar")
            .padding(.leading, 4)
            .padding(.trailing, 12)
        }
        .font(.system(size: 11, weight: .semibold))
    }

    @ViewBuilder private var status: some View {
        switch model.presentation.primary {
        case .volume:
            Label("\(Int(((volume.muted ? 0 : volume.level) * 100).rounded())) %", systemImage: volume.symbolName).monospacedDigit()
        case .brightness:
            Label("\(Int((brightness.level * 100).rounded())) %", systemImage: "sun.max.fill").monospacedDigit()
        case .clipboard:
            Label("Copiado", systemImage: clipboard.latest?.symbol ?? "doc.on.clipboard")
        default:
            if model.store.prefs.batteryEnabled, let r = battery.reading {
                Label("\(r.percent) %", systemImage: r.symbolName).monospacedDigit()
            }
        }
    }

    @ViewBuilder private var card: some View {
        if model.presentation.primary == .notification || model.presentation.primary == .criticalAlert,
           let note = model.queue.current {
            HStack {
                NotificationRow(note: note)
                IconButton(symbol: "xmark", label: "Descartar") { model.dismissNotification() }
            }
            .transition(.opacity.combined(with: .offset(y: -10)))
        } else if model.store.prefs.mediaEnabled, let info = media.nowPlaying {
            MediaHero(media: media, info: info, namespace: namespace)
                .transition(.opacity)
        } else if timers.isCountdownActive || timers.stopwatch.isActive {
            TimerCard(timers: timers)
        } else if model.store.prefs.mediaEnabled {
            MediaEmptyView(model: model, media: media)
        } else {
            OverviewCard(model: model)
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
