import SwiftUI
import AppKit
#if canImport(MacIslandCore)
import MacIslandCore
#endif

struct LargeView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaService
    @ObservedObject var timers: TimerService
    @ObservedObject var volume: VolumeService
    @ObservedObject var brightness: BrightnessService
    @ObservedObject var battery: BatteryService
    @ObservedObject var clipboard: ClipboardService
    @ObservedObject var pager: PagerState
    let namespace: Namespace.ID
    @Namespace var tabSpace

    private var prefs: Preferences { model.store.prefs }

    private var tabs: [LargeTab] { model.tabs }
    private var selected: LargeTab { model.selectedTab }

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: model.notch.height)
            pages
        }
        .foregroundStyle(.white)
        .font(.system(size: 12))
    }

    /// Las pestañas están una al lado de otra: la página acompaña a los dedos.
    private var pages: some View {
        GeometryReader { geometry in
            let list = tabs
            let index = list.firstIndex(of: selected) ?? 0
            HStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element) { position, tab in
                    Group {
                        // Solo existen la página visible y sus vecinas.
                        if abs(position - index) <= 1 { page(tab) } else { Color.clear }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                    .opacity(1 - 0.85 * min(1, abs(Double(position - index) + pager.travel)))
                    .allowsHitTesting(position == index)
                }
            }
            .offset(x: (CGFloat(pager.travel) - CGFloat(index)) * geometry.size.width)
        }
        .clipped()
    }

    @ViewBuilder private func page(_ tab: LargeTab) -> some View {
        switch tab {
        case .media: mediaTab
        case .time: TimerPane(timers: timers, showTimer: prefs.timerEnabled, showStopwatch: prefs.stopwatchEnabled)
        case .weather:
            WeatherPane(weather: model.weather) { model.send(.close); model.openWeatherSettings() }
        case .pomodoro: PomodoroPane(service: model.pomodoro, store: model.store)
        case .system: systemTab
        }
    }

    private var header: some View {
        HStack(spacing: 2) {
            ForEach(tabs) { tab in
                Button { model.selectTab(tab) } label: {
                    Image(systemName: tab.symbol)
                        .frame(width: 28, height: 22)
                        .foregroundStyle(Color.white.opacity(selected == tab ? 1 : 0.5))
                        .background {
                            if selected == tab {
                                Capsule().fill(Color.white.opacity(0.17))
                                    .matchedGeometryEffect(id: "tab", in: tabSpace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .help(tab.title)
                .accessibilityLabel(tab.title)
            }
            Spacer()
            if selected == .media {
                let open = model.mediaPage == .library
                Button { model.toggleLibrary() } label: {
                    Image(systemName: "music.note.list")
                        .frame(width: 28, height: 22)
                        .foregroundStyle(Color.white.opacity(open ? 1 : 0.5))
                        .background { if open { Capsule().fill(Color.white.opacity(0.17)) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .help(open ? "Volver al reproductor" : "Mis playlists")
                .accessibilityLabel(open ? "Volver al reproductor" : "Mis playlists")
            }
            Button { model.send(.close); model.openPreferences() } label: {
                Image(systemName: "gearshape").frame(width: 26, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Preferencias")
            Button { model.send(.close) } label: {
                Image(systemName: "chevron.up").frame(width: 26, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Contraer")
        }
        .font(.system(size: 12, weight: .semibold))
        .padding(.horizontal, 20)
    }

    // MARK: - Pestañas

    @ViewBuilder private var mediaTab: some View {
        if model.mediaPage == .library {
            LibraryPane(library: model.library, accent: Color(nsColor: media.accent),
                        typing: model.typing, setTyping: { model.setTyping($0) }) {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { model.mediaPage = .player }
            }
            .transition(.opacity)
        } else if let info = media.nowPlaying {
            MediaStage(media: media, volume: volume, info: info, showVolume: prefs.volumeEnabled, namespace: namespace)
        } else {
            MediaEmptyView(model: model, media: media, large: true)
        }
    }

    private var systemTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            if prefs.batteryEnabled, let r = battery.reading {
                BatteryCard(battery: battery, reading: r)
            }
            if prefs.volumeEnabled {
                LevelCard(symbol: volume.symbolName, title: "Volumen", value: volume.muted ? 0 : volume.level) {
                    volume.setLevel($0)
                }
            }
            if prefs.brightnessEnabled {
                if brightness.available {
                    LevelCard(symbol: "sun.max.fill", title: "Brillo", value: brightness.level) { brightness.setLevel($0) }
                } else {
                    Text("El control de brillo no está disponible en este sistema.").foregroundStyle(.orange)
                }
            }
            TimelineView(.periodic(from: .now, by: 5)) { _ in
                HStack {
                    Label(SystemInfo.thermal, systemImage: "thermometer.medium")
                    Spacer()
                    Label(SystemInfo.freeDisk, systemImage: "internaldrive")
                }
                .foregroundStyle(.secondary)
            }
        }
    }
}

/// Batería: al pulsarla se activa o desactiva el ahorro de batería.
struct BatteryCard: View {
    @ObservedObject var battery: BatteryService
    let reading: BatteryReading

    var body: some View {
        let on = battery.lowPower
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button { battery.toggleLowPower() } label: {
            VStack(spacing: 8) {
                HStack {
                    Label("Batería \(reading.percent) %", systemImage: reading.symbolName).monospacedDigit()
                    Spacer()
                    Text(reading.timeText ?? (reading.onAC ? "Conectado a la corriente" : "Calculando…"))
                        .foregroundStyle(.secondary)
                }
                LevelBar(value: Double(reading.percent) / 100, tint: on ? .yellow : reading.percent <= 20 ? .red : .green)
                    .allowsHitTesting(false)
                HStack(spacing: 6) {
                    Image(systemName: on ? "leaf.fill" : "leaf").foregroundStyle(on ? Color.yellow : Color.white.opacity(0.6))
                    Text(status).foregroundStyle(battery.powerError == nil ? Color.white.opacity(0.65) : .orange)
                        .lineLimit(1)
                    Spacer()
                    if battery.switchingPower {
                        ProgressView().controlSize(.mini)
                    } else {
                        Capsule().fill(on ? Color.yellow : Color.white.opacity(0.18))
                            .frame(width: 28, height: 16)
                            .overlay(Circle().fill(Color.white).padding(2), alignment: on ? .trailing : .leading)
                    }
                }
                .font(.system(size: 11, weight: .medium))
            }
            .padding(10)
            .background(shape.fill(on ? Color.yellow.opacity(0.13) : Color.white.opacity(0.06)))
            .overlay(shape.strokeBorder(on ? Color.yellow.opacity(0.35) : Color.white.opacity(0.08), lineWidth: 0.5))
            .contentShape(shape)
        }
        .buttonStyle(PressStyle())
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: on)
        .onAppear { battery.readLowPower() }
        .accessibilityLabel(on ? "Desactivar el ahorro de batería" : "Activar el ahorro de batería")
    }

    private var status: String {
        if let error = battery.powerError { return error }
        if battery.switchingPower { return "Esperando tu autorización…" }
        return battery.lowPower ? "Ahorro de batería activado" : "Pulsa para activar el ahorro de batería"
    }
}

enum SystemInfo {
    static var thermal: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "Temperatura normal"
        case .fair: return "Temperatura moderada"
        case .serious: return "Temperatura alta"
        case .critical: return "Temperatura crítica"
        @unknown default: return "Temperatura desconocida"
        }
    }

    static var freeDisk: String {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage else { return "Disco: sin datos" }
        return "\(Format.bytes(free)) libres"
    }
}
