import SwiftUI
#if canImport(MacIslandCore)
import MacIslandCore
#endif

struct CompactView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaService
    @ObservedObject var timers: TimerService
    @ObservedObject var volume: VolumeService
    @ObservedObject var brightness: BrightnessService
    @ObservedObject var battery: BatteryService
    @ObservedObject var clipboard: ClipboardService
    let namespace: Namespace.ID

    var body: some View {
        // Siempre la disposición compacta, aunque la isla ya esté creciendo.
        let layout = IslandLayout.compute(state: .compact, presentation: model.presentation, notch: model.notch,
                                          prefs: model.store.prefs,
                                          hovering: model.machine.pointerInside && model.state == .compact)
        let wing = max(0, (layout.size.width - model.notch.width) / 2)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                leading.frame(width: wing)
                Spacer(minLength: 0)
                trailing.frame(width: wing)
            }
            .frame(height: model.notch.height)
            .opacity(wing > 20 ? 1 : 0)

            if model.presentation.primary == .notification || model.presentation.primary == .criticalAlert,
               let note = model.queue.current {
                NotificationRow(note: note)
                    .padding(.horizontal, 14)
                    .frame(height: 50)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .id(note.id)
            }
        }
        .foregroundStyle(.white)
        .font(.system(size: 12, weight: .semibold))
    }

    @ViewBuilder private var leading: some View {
        switch model.presentation.primary {
        case .media:
            ArtworkView(image: media.artwork, width: media.nowPlaying?.isVideo == true ? 24 : 20,
                        height: media.nowPlaying?.isVideo == true ? 15 : 20, video: media.nowPlaying?.isVideo == true)
                .matchedGeometryEffect(id: "artwork", in: namespace)
        case .timer: Image(systemName: "timer").foregroundStyle(.orange)
        case .stopwatch: Image(systemName: "stopwatch").foregroundStyle(.yellow)
        case .pomodoro:
            PomodoroGlyph(service: model.pomodoro)
        case .volume: Image(systemName: volume.symbolName)
        case .brightness: Image(systemName: "sun.max.fill")
        case .clipboard: Image(systemName: clipboard.latest?.symbol ?? "doc.on.clipboard")
        case .battery: Image(systemName: battery.reading?.symbolName ?? "battery.100percent")
                .foregroundStyle((battery.reading?.percent ?? 100) <= 20 ? Color.red : Color.green)
        case .notification: Image(systemName: "bell.fill")
        case .criticalAlert: Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
        case nil:
            if model.store.prefs.showClock {
                TimelineView(.everyMinute) { context in
                    Text(context.date, format: .dateTime.hour().minute()).monospacedDigit()
                }
            }
        }
    }

    @ViewBuilder private var trailing: some View {
        switch model.presentation.primary {
        case .media:
            if model.presentation.secondary == .timer { countdownText }
            else if model.presentation.secondary == .pomodoro { pomodoroText }
            else if model.presentation.secondary == .stopwatch { stopwatchText }
            else { EqualizerView(playing: media.nowPlaying?.isPlaying ?? false, tint: media.accent).frame(width: 16, height: 13) }
        case .timer: countdownText
        case .stopwatch: stopwatchText
        case .pomodoro: pomodoroText
        case .volume: LevelBar(value: volume.muted ? 0 : volume.level).padding(.horizontal, 14)
        case .brightness: LevelBar(value: brightness.level, tint: .yellow).padding(.horizontal, 14)
        case .clipboard: Text("Copiado")
        case .battery: Text("\(battery.reading?.percent ?? 0) %").monospacedDigit()
        case .notification, .criticalAlert:
            if !model.queue.pending.isEmpty { Text("+\(model.queue.pending.count)").foregroundStyle(.secondary) }
        case nil: EmptyView()
        }
    }

    private var countdownText: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            Text(Format.time(timers.countdown.remaining(at: context.date), roundUp: true))
                .monospacedDigit().foregroundStyle(.orange)
                .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 2)
        }
    }

    private var pomodoroText: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let state = model.pomodoro.state
            Text(Format.time(state.remaining(at: context.date, config: model.pomodoro.config), roundUp: true))
                .monospacedDigit().foregroundStyle(state.phase.tint)
                .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 2)
        }
    }

    private var stopwatchText: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            Text(Format.time(timers.stopwatch.elapsed(at: context.date)))
                .monospacedDigit().foregroundStyle(.yellow)
                .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 2)
        }
    }
}

struct PomodoroGlyph: View {
    @ObservedObject var service: PomodoroService

    var body: some View {
        Image(systemName: service.state.phase.symbol).foregroundStyle(service.state.phase.tint)
    }
}

struct NotificationRow: View {
    let note: IslandNotification

    var body: some View {
        HStack(spacing: 10) {
            AppIconView(bundleID: note.bundleID)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(note.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    if note.count > 1 {
                        Text("×\(note.count)").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                    }
                }
                Text(note.message.isEmpty ? note.appName : note.message)
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}
