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
    @ObservedObject var downloads: DownloadService
    let namespace: Namespace.ID
    @State var minutes = 10
    @Namespace var tabSpace

    private var prefs: Preferences { model.store.prefs }

    private var tabs: [LargeTab] {
        LargeTab.allCases.filter {
            switch $0 {
            case .media: return prefs.mediaEnabled
            case .time: return prefs.timerEnabled || prefs.stopwatchEnabled
            case .activity: return prefs.notificationsEnabled || prefs.clipboardEnabled
            case .downloads: return prefs.downloadsEnabled
            case .system: return true
            }
        }
    }

    private var selected: LargeTab { tabs.contains(model.largeTab) ? model.largeTab : (tabs.first ?? .system) }

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: model.notch.height)
            ZStack(alignment: .top) {
                Group {
                    switch selected {
                    case .media: mediaTab
                    case .time: timeTab
                    case .activity: activityTab
                    case .downloads: downloadsTab
                    case .system: systemTab
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .id(selected)
                .transition(.opacity.combined(with: .offset(y: 10)))
            }
        }
        .foregroundStyle(.white)
        .font(.system(size: 12))
    }

    private var header: some View {
        HStack(spacing: 2) {
            ForEach(tabs) { tab in
                Button { withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) { model.largeTab = tab } } label: {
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
                .accessibilityLabel(tab.rawValue)
            }
            Spacer()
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
        if let info = media.nowPlaying {
            MediaStage(media: media, volume: volume, info: info, showVolume: prefs.volumeEnabled, namespace: namespace)
        } else {
            MediaEmptyView(model: model, media: media, large: true)
        }
    }

    private var timeTab: some View {
        VStack(spacing: 14) {
            if prefs.timerEnabled && !timers.isCountdownActive {
                HStack(spacing: 8) {
                    ForEach([1, 5, 15, 25], id: \.self) { m in
                        Button("\(m) min") { timers.start(Double(m * 60)) }.buttonStyle(IslandButtonStyle())
                    }
                    Spacer()
                    IconButton(symbol: "minus", label: "Menos") { minutes = max(1, minutes - (minutes > 10 ? 5 : 1)) }
                    Text("\(minutes) min").monospacedDigit().frame(width: 52)
                    IconButton(symbol: "plus", label: "Más") { minutes = min(600, minutes + (minutes >= 10 ? 5 : 1)) }
                    IconButton(symbol: "play.fill", label: "Iniciar", prominent: true) { timers.start(Double(minutes * 60)) }
                }
            }
            TimerCard(timers: timers)
            if timers.isCountdownActive {
                Button("+1 min") { timers.addMinute() }.buttonStyle(IslandButtonStyle())
            }
            if prefs.stopwatchEnabled {
                if !timers.stopwatch.isActive {
                    Button { timers.toggleStopwatch() } label: { Label("Iniciar cronómetro", systemImage: "stopwatch") }
                        .buttonStyle(IslandButtonStyle())
                } else if timers.stopwatch.isRunning {
                    Button("Vuelta") { timers.lap() }.buttonStyle(IslandButtonStyle())
                }
                if !timers.stopwatch.laps.isEmpty {
                    ScrollView {
                        ForEach(Array(timers.stopwatch.laps.enumerated()), id: \.offset) { index, lap in
                            HStack {
                                Text("Vuelta \(timers.stopwatch.laps.count - index)")
                                Spacer()
                                Text(Format.stopwatch(lap)).monospacedDigit()
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var activityTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Actividad reciente").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button("Limpiar") { model.clearActivity() }.buttonStyle(IslandButtonStyle())
                }
                if let entry = clipboard.latest { ClipboardCard(clipboard: clipboard).id(entry.id) }
                if prefs.clipboardHistory {
                    ForEach(clipboard.history.dropFirst()) { entry in
                        HStack {
                            Image(systemName: entry.symbol)
                            Text(entry.preview ?? entry.kind).lineLimit(1)
                            Spacer()
                            if entry.text != nil {
                                IconButton(symbol: "doc.on.doc", label: "Copiar de nuevo") { clipboard.copyAgain(entry) }
                            }
                        }
                    }
                }
                ForEach(model.queue.history) { NotificationRow(note: $0) }
                if model.queue.history.isEmpty && clipboard.latest == nil {
                    Text("Todavía no hay actividad.").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var downloadsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Descargas").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button("Descargar enlace copiado") { downloads.startFromPasteboard() }
                        .buttonStyle(IslandButtonStyle())
                }
                if let error = downloads.lastError { Text(error).foregroundStyle(.orange) }
                ForEach(downloads.items) { DownloadRow(item: $0, downloads: downloads) }
                if downloads.items.isEmpty {
                    Text("Aquí aparecen las descargas iniciadas en MacIsland y las que otras apps publiquen al sistema.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var systemTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            if prefs.batteryEnabled, let r = battery.reading {
                HStack {
                    Label("Batería \(r.percent) %", systemImage: r.symbolName)
                    Spacer()
                    Text(r.timeText ?? (r.onAC ? "Conectado a la corriente" : "Calculando…")).foregroundStyle(.secondary)
                }
                LevelBar(value: Double(r.percent) / 100, tint: r.percent <= 20 ? .red : .green)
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

struct DownloadRow: View {
    let item: DownloadItem
    @ObservedObject var downloads: DownloadService

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                LevelBar(value: item.progress ?? 0, tint: .blue)
                Text(item.detail).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
            }
            if item.isOwn && item.status == .downloading {
                IconButton(symbol: "pause.fill", label: "Pausar") { downloads.pause(item.id) }
            }
            if item.isOwn && item.status == .paused {
                IconButton(symbol: "play.fill", label: "Reanudar") { downloads.resume(item.id) }
            }
            if item.status == .finished {
                IconButton(symbol: "folder", label: "Mostrar en Finder") { downloads.reveal(item.id) }
            }
            if item.isOwn || !item.isActive {
                IconButton(symbol: "xmark", label: "Quitar") { downloads.remove(item.id) }
            }
        }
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
