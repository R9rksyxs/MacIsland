import SwiftUI
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Pestaña de temporizador y cronómetro.
struct TimerPane: View {
    @ObservedObject var timers: TimerService
    let showTimer: Bool
    let showStopwatch: Bool
    @Namespace var segmentSpace

    private var stopwatchMode: Bool { showStopwatch && (!showTimer || timers.showsStopwatch) }

    var body: some View {
        VStack(spacing: 10) {
            if showTimer && showStopwatch { segments }
            ZStack {
                if stopwatchMode {
                    StopwatchPanel(timers: timers).transition(.opacity.combined(with: .offset(x: 26)))
                } else if timers.isCountdownActive {
                    CountdownRunning(timers: timers).transition(.opacity.combined(with: .scale(scale: 0.92)))
                } else {
                    CountdownSetup(timers: timers).transition(.opacity.combined(with: .offset(x: -26)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.84), value: stopwatchMode)
        .animation(.spring(response: 0.38, dampingFraction: 0.84), value: timers.isCountdownActive)
    }

    private var segments: some View {
        HStack(spacing: 0) {
            segment("Temporizador", symbol: "timer", stopwatch: false)
            segment("Cronómetro", symbol: "stopwatch", stopwatch: true)
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.07)))
    }

    private func segment(_ title: String, symbol: String, stopwatch: Bool) -> some View {
        let selected = stopwatchMode == stopwatch
        return Button {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) { timers.showsStopwatch = stopwatch }
        } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(selected ? 1 : 0.5))
                .frame(width: 124, height: 22)
                .background {
                    if selected {
                        Capsule().fill(Color.white.opacity(0.16))
                            .matchedGeometryEffect(id: "segment", in: segmentSpace)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

struct CircleControl: View {
    var symbol: String = ""
    var text: String? = nil
    let label: String
    var tint: Color = .white
    var diameter: CGFloat = 46
    let action: () -> Void
    @State var hovering = false

    var body: some View {
        Button(action: action) {
            Group {
                if let text = text { Text(text) } else {
                    Image(systemName: symbol).contentTransition(.symbolEffect(.replace))
                }
            }
            .font(.system(size: diameter * 0.32, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .frame(width: diameter, height: diameter)
            .background(Circle().fill(tint.opacity(hovering ? 0.28 : 0.16)))
            .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .onHover { inside in withAnimation(.easeOut(duration: 0.15)) { hovering = inside } }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Elección de la duración: arrastrar sobre las cifras, botones o accesos rápidos.
struct CountdownSetup: View {
    @ObservedObject var timers: TimerService
    @State var dragStart: Int? = nil
    let presets = [1, 5, 10, 15, 25, 45, 60]

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 24) {
                CircleControl(symbol: "minus", label: "Menos tiempo", diameter: 38) { step(-1) }
                Text(Format.time(Double(timers.draftMinutes * 60)))
                    .font(.system(size: 54, weight: .thin, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText())
                    .frame(width: 210, height: 62)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            let base = dragStart ?? timers.draftMinutes
                            dragStart = base
                            set(base + Int(value.translation.width / 6))
                        }
                        .onEnded { _ in dragStart = nil })
                    .help("Arrastra a los lados para ajustar")
                CircleControl(symbol: "plus", label: "Más tiempo", diameter: 38) { step(1) }
            }
            HStack(spacing: 6) {
                ForEach(presets, id: \.self) { minutes in
                    let selected = timers.draftMinutes == minutes
                    Button { set(minutes) } label: {
                        Text("\(minutes) min")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(selected ? Color.orange : Color.white.opacity(0.7))
                            .frame(width: 58, height: 24)
                            .background(Capsule().fill(selected ? Color.orange.opacity(0.18) : Color.white.opacity(0.07)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
            }
            Button { timers.start(Double(timers.draftMinutes * 60)) } label: {
                Label("Iniciar", systemImage: "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: 220, height: 34)
                    .background(Capsule().fill(LinearGradient(colors: [Color(red: 1, green: 0.72, blue: 0.25), .orange],
                                                              startPoint: .top, endPoint: .bottom)))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressStyle())
        }
    }

    private func step(_ direction: Int) {
        let current = timers.draftMinutes
        let size = (direction > 0 ? current >= 10 : current > 10) ? 5 : 1
        set(current + direction * size)
    }

    private func set(_ minutes: Int) {
        let value = min(600, max(1, minutes))
        guard value != timers.draftMinutes else { return }
        withAnimation(.snappy(duration: 0.22)) { timers.draftMinutes = value }
    }
}

struct CountdownRunning: View {
    @ObservedObject var timers: TimerService

    var body: some View {
        let paused = timers.countdown.phase == .paused
        HStack(spacing: 42) {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused)) { context in
                let progress = timers.countdown.progress(at: context.date)
                ZStack {
                    Circle().stroke(Color.white.opacity(0.09), lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: max(0.001, 1 - progress))
                        .stroke(Color.orange, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: Color.orange.opacity(paused ? 0 : 0.45), radius: 6)
                    VStack(spacing: 2) {
                        Text(Format.time(timers.countdown.remaining(at: context.date), roundUp: true))
                            .font(.system(size: 32, weight: .light, design: .rounded)).monospacedDigit()
                            .minimumScaleFactor(0.6).lineLimit(1)
                        if let end = timers.countdown.scheduledEnd {
                            Label { Text(end, format: .dateTime.hour().minute()) } icon: { Image(systemName: "bell.fill") }
                                .font(.system(size: 10, weight: .medium)).foregroundStyle(Color.white.opacity(0.45))
                        } else {
                            Text("En pausa").font(.system(size: 10, weight: .semibold)).foregroundStyle(.orange)
                        }
                    }
                    .padding(.horizontal, 14)
                }
            }
            .frame(width: 154, height: 154)
            VStack(spacing: 16) {
                HStack(spacing: 18) {
                    CircleControl(symbol: "xmark", label: "Cancelar") { timers.cancel() }
                    CircleControl(symbol: paused ? "play.fill" : "pause.fill", label: paused ? "Reanudar" : "Pausar",
                                  tint: .orange, diameter: 64) { timers.togglePause() }
                    CircleControl(text: "+1", label: "Añadir un minuto") { timers.addMinute() }
                }
                Text("Temporizador de \(Format.time(timers.countdown.duration))")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.white.opacity(0.4))
            }
        }
    }
}

struct StopwatchPanel: View {
    @ObservedObject var timers: TimerService

    var body: some View {
        let watch = timers.stopwatch
        HStack(spacing: 22) {
            VStack(spacing: 18) {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !watch.isRunning)) { context in
                    Text(Format.stopwatch(watch.elapsed(at: context.date)))
                        .font(.system(size: 48, weight: .thin, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                HStack(spacing: 26) {
                    CircleControl(symbol: watch.isRunning ? "flag.fill" : "arrow.counterclockwise",
                                  label: watch.isRunning ? "Marcar vuelta" : "Reiniciar") {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            if timers.stopwatch.isRunning { timers.lap() } else { timers.resetStopwatch() }
                        }
                    }
                    .disabled(!watch.isActive)
                    .opacity(watch.isActive ? 1 : 0.35)
                    CircleControl(symbol: watch.isRunning ? "pause.fill" : "play.fill",
                                  label: watch.isRunning ? "Detener" : "Iniciar",
                                  tint: watch.isRunning ? .orange : .green, diameter: 58) { timers.toggleStopwatch() }
                }
            }
            .frame(maxWidth: .infinity)
            if !watch.laps.isEmpty {
                laps(watch.splits, totals: watch.laps)
                    .frame(width: 208)
                    .transition(.opacity.combined(with: .offset(x: 20)))
            }
        }
    }

    private func laps(_ splits: [TimeInterval], totals: [TimeInterval]) -> some View {
        // Con tres vueltas o más se marcan la más rápida y la más lenta.
        let best = splits.count > 2 ? splits.min() : nil
        let worst = splits.count > 2 ? splits.max() : nil
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                ForEach(Array(splits.enumerated()), id: \.offset) { index, split in
                    HStack {
                        Text("Vuelta \(splits.count - index)").foregroundStyle(Color.white.opacity(0.45))
                        Spacer()
                        Text(Format.stopwatch(split)).monospacedDigit()
                            .foregroundStyle(split == best ? Color.green : (split == worst ? Color.red : Color.white))
                    }
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .padding(.vertical, 6)
                    .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5) }
                    .help("Total \(Format.stopwatch(totals[index]))")
                }
            }
            .padding(.horizontal, 12)
        }
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.05)))
    }
}
