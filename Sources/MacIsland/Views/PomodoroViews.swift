import SwiftUI
#if canImport(MacIslandCore)
import MacIslandCore
#endif

extension PomodoroPhase {
    var title: String {
        switch self {
        case .focus: return "Enfoque"
        case .shortBreak: return "Descanso"
        case .longBreak: return "Descanso largo"
        }
    }

    var symbol: String {
        switch self {
        case .focus: return "flame.fill"
        case .shortBreak: return "cup.and.saucer.fill"
        case .longBreak: return "leaf.fill"
        }
    }

    var tint: Color {
        isBreak ? Color(red: 0.35, green: 0.85, blue: 0.55) : Color(red: 1, green: 0.38, blue: 0.33)
    }
}

/// Pestaña Pomodoro: anillo de progreso, rondas y ajustes en la misma página.
struct PomodoroPane: View {
    @ObservedObject var service: PomodoroService
    @ObservedObject var store: SettingsStore
    @State private var tuning = false

    private var config: PomodoroConfig { store.prefs.pomodoroConfig }
    private let presets: [(Int, Int)] = [(15, 3), (25, 5), (50, 10)]

    var body: some View {
        let state = service.state
        HStack(spacing: 38) {
            ring(state)
            VStack(alignment: .leading, spacing: 12) {
                if tuning { settings } else { overview(state) }
            }
            .frame(width: 230, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.38, dampingFraction: 0.84), value: tuning)
        .animation(.spring(response: 0.38, dampingFraction: 0.84), value: state.phase)
    }

    // MARK: - Anillo

    private func ring(_ state: Pomodoro) -> some View {
        let paused = state.run != .running
        return TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused)) { context in
            let progress = state.progress(at: context.date, config: config)
            let tint = state.phase.tint
            ZStack {
                Circle().stroke(Color.white.opacity(0.09), lineWidth: 7)
                Circle()
                    .trim(from: 0, to: max(0.001, state.run == .idle ? 1 : 1 - progress))
                    .stroke(tint.opacity(state.run == .idle ? 0.35 : 1),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: tint.opacity(state.run == .running ? 0.45 : 0), radius: 6)
                VStack(spacing: 3) {
                    Label(state.phase.title, systemImage: state.phase.symbol)
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
                    Text(Format.time(state.remaining(at: context.date, config: config), roundUp: true))
                        .font(.system(size: 32, weight: .light, design: .rounded)).monospacedDigit()
                        .minimumScaleFactor(0.6).lineLimit(1)
                    Text(subtitle(state)).font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.45))
                }
                .padding(.horizontal, 14)
            }
        }
        .frame(width: 154, height: 154)
    }

    private func subtitle(_ state: Pomodoro) -> String {
        switch state.run {
        case .idle: return "Listo"
        case .paused: return "En pausa"
        case .running: return "Hasta las " + (state.scheduledEnd?.formatted(date: .omitted, time: .shortened) ?? "")
        }
    }

    // MARK: - Resumen y controles

    @ViewBuilder private func overview(_ state: Pomodoro) -> some View {
        HStack(spacing: 6) {
            ForEach(1...config.rounds, id: \.self) { index in
                let done = index < state.round || (index == state.round && state.phase.isBreak)
                Circle()
                    .fill(done ? PomodoroPhase.focus.tint : Color.white.opacity(index == state.round ? 0.4 : 0.14))
                    .frame(width: 8, height: 8)
            }
            Spacer(minLength: 4)
            Text("Ronda \(state.round) de \(config.rounds)")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.white.opacity(0.55))
        }
        HStack(spacing: 16) {
            CircleControl(symbol: "arrow.counterclockwise", label: "Reiniciar el ciclo") { service.reset() }
            CircleControl(symbol: state.run == .running ? "pause.fill" : "play.fill",
                          label: state.run == .running ? "Pausar" : state.run == .paused ? "Reanudar" : "Iniciar",
                          tint: state.phase.tint, diameter: 62) { service.toggle() }
            CircleControl(symbol: "forward.end.fill", label: "Saltar a la fase siguiente") { service.skip() }
        }
        .frame(maxWidth: .infinity)
        HStack(spacing: 6) {
            ForEach(presets, id: \.0) { preset in
                let selected = config.focusMinutes == preset.0 && config.shortBreakMinutes == preset.1
                Button { apply(preset) } label: {
                    Text("\(preset.0)/\(preset.1)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(selected ? state.phase.tint : Color.white.opacity(0.7))
                        .frame(width: 50, height: 24)
                        .background(Capsule().fill(selected ? state.phase.tint.opacity(0.18) : Color.white.opacity(0.07)))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressStyle())
                .help("\(preset.0) min de enfoque, \(preset.1) de descanso")
            }
            Spacer(minLength: 0)
            Button { tuning = true } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 12, weight: .semibold))
                    .frame(width: 30, height: 24)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressStyle())
            .help("Personalizar")
            .accessibilityLabel("Personalizar el Pomodoro")
        }
        Text("\(state.completedFocus) enfoques completados")
            .font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.4))
    }

    private func apply(_ preset: (Int, Int)) {
        store.prefs.pomodoroFocus = preset.0
        store.prefs.pomodoroBreak = preset.1
        store.prefs.pomodoroLongBreak = min(60, max(preset.1 * 3, 10))
    }

    // MARK: - Ajustes

    @ViewBuilder private var settings: some View {
        HStack {
            Text("Personalizar").font(.system(size: 12, weight: .semibold))
            Spacer()
            Button { tuning = false } label: {
                Text("Listo").font(.system(size: 11, weight: .semibold)).foregroundStyle(.black)
                    .padding(.horizontal, 12).frame(height: 22)
                    .background(Capsule().fill(Color.white))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressStyle())
        }
        MiniStepper(title: "Enfoque", unit: "min", value: $store.prefs.pomodoroFocus, range: PomodoroConfig.focusRange)
        MiniStepper(title: "Descanso", unit: "min", value: $store.prefs.pomodoroBreak, range: PomodoroConfig.shortBreakRange)
        MiniStepper(title: "Descanso largo", unit: "min", value: $store.prefs.pomodoroLongBreak,
                    range: PomodoroConfig.longBreakRange)
        MiniStepper(title: "Rondas", unit: "", value: $store.prefs.pomodoroRounds, range: PomodoroConfig.roundsRange)
        MiniSwitch(title: "Descanso automático", isOn: $store.prefs.pomodoroAutoBreaks)
        MiniSwitch(title: "Enfoque automático", isOn: $store.prefs.pomodoroAutoFocus)
        if service.isActive {
            Text("Se aplica a partir de la siguiente fase.")
                .font(.system(size: 9.5)).foregroundStyle(Color.white.opacity(0.4))
        }
    }
}

struct MiniStepper: View {
    let title: String
    let unit: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 11.5, weight: .medium))
            Spacer(minLength: 4)
            button("minus", enabled: value > range.lowerBound) { value = max(range.lowerBound, value - step(down: true)) }
            Text(unit.isEmpty ? "\(value)" : "\(value) \(unit)")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded)).monospacedDigit()
                .frame(width: 52)
                .contentTransition(.numericText())
            button("plus", enabled: value < range.upperBound) { value = min(range.upperBound, value + step(down: false)) }
        }
    }

    /// Pasos de 5 a partir de 10 minutos, de 1 por debajo.
    private func step(down: Bool) -> Int {
        guard unit == "min" else { return 1 }
        return (down ? value > 10 : value >= 10) ? 5 : 1
    }

    private func button(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy(duration: 0.2)) { action() } } label: {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold))
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.white.opacity(0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .opacity(enabled ? 1 : 0.35)
        .disabled(!enabled)
    }
}

struct MiniSwitch: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { isOn.toggle() } } label: {
            HStack {
                Text(title).font(.system(size: 11.5, weight: .medium))
                Spacer()
                Capsule().fill(isOn ? Color.green : Color.white.opacity(0.18))
                    .frame(width: 28, height: 16)
                    .overlay(Circle().fill(Color.white).padding(2), alignment: isOn ? .trailing : .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOn ? "Activado" : "Desactivado")
    }
}
