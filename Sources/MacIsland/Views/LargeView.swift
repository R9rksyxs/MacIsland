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
    @ObservedObject var shelf: ShelfService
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
        case .files: ShelfPane(shelf: shelf)
        case .activity: activityTab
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
