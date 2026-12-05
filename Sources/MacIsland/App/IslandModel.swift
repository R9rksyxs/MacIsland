import AppKit
import Combine
#if canImport(MacIslandCore)
import MacIslandCore
#endif

enum LargeTab: String, CaseIterable, Identifiable {
    case media, time, activity, downloads, system
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .media: return "music.note"
        case .time: return "timer"
        case .activity: return "bell"
        case .downloads: return "arrow.down.circle"
        case .system: return "slider.horizontal.3"
        }
    }
}

/// Coordina servicios, prioridades y estados. Las vistas solo leen de aquí y envían intenciones.
@MainActor
final class IslandModel: ObservableObject {
    let store: SettingsStore
    let media = MediaService()
    let timers = TimerService()
    let volume = VolumeService()
    let brightness = BrightnessService()
    let battery = BatteryService()
    let clipboard = ClipboardService()
    let downloads = DownloadService()
    let alerts = AlertService()

    @Published private(set) var machine = IslandStateMachine()
    @Published private(set) var queue = NotificationQueue()
    @Published private(set) var presentation = Presentation(primary: nil, secondary: nil)
    @Published var notch = NotchGeometry(hasPhysicalNotch: false, width: 180, height: 32, centerX: 0, topY: 0)
    @Published var largeTab = LargeTab.media

    var openPreferences: () -> Void = {}

    private var transients: [ActivityKind: Activity] = [:]
    private var since: [ActivityKind: Date] = [:]
    private var wake: Timer?
    private var lastRefresh = Date()
    private var notificationWasVisible = false
    private var limiter = RateLimiter(limit: 5, window: 10)
    private var cancellables: Set<AnyCancellable> = []
    private var started = false

    init(store: SettingsStore) {
        self.store = store
    }

    var state: IslandState { machine.state }

    var layout: IslandLayout {
        IslandLayout.compute(state: machine.state, presentation: presentation, notch: notch,
                             prefs: store.prefs, hovering: machine.pointerInside && machine.state == .compact)
    }

    private var interaction: InteractionConfig {
        let p = store.prefs
        return InteractionConfig(hover: p.hoverBehavior, click: p.clickBehavior,
                                 hoverDelay: p.hoverDelay, collapseDelay: p.collapseDelay)
    }

    // MARK: - Ciclo de vida

    func start() {
        guard !started else { return }
        started = true
        media.onChange = { [weak self] in self?.refresh() }
        timers.onChange = { [weak self] in self?.refresh() }
        downloads.onChange = { [weak self] in self?.refresh() }
        timers.onFinish = { [weak self] in
            self?.post(IslandNotification(appName: "MacIsland", title: "Temporizador terminado",
                                          message: "La cuenta atrás ha llegado a cero.", isCritical: true))
            NSSound(named: "Glass")?.play()
        }
        volume.onChange = { [weak self] in self?.flash(.volume) }
        brightness.onChange = { [weak self] in self?.flash(.brightness) }
        battery.onEvent = { [weak self] _ in self?.flash(.battery, duration: 3) }
        clipboard.onCopy = { [weak self] in self?.flash(.clipboard) }
        downloads.onFinish = { [weak self] name in
            self?.post(IslandNotification(appName: "Descargas", title: "Descarga completada", message: name))
        }
        alerts.onAlert = { [weak self] note in self?.post(note) }

        store.$prefs
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] prefs in self?.apply(prefs) }
            .store(in: &cancellables)
    }

    func stop() {
        wake?.invalidate()
        wake = nil
        cancellables.removeAll()
        media.stop()
        volume.stop()
        brightness.stop()
        battery.stop()
        clipboard.stop()
        downloads.stop()
        alerts.stop()
        started = false
    }

    private func apply(_ p: Preferences) {
        let on = p.enabled
        queue.duration = p.notificationDuration
        media.configure(enabled: on && p.mediaEnabled, useExternalTool: p.externalNowPlaying)
        on && p.volumeEnabled ? volume.start() : volume.stop()
        on && p.brightnessEnabled ? brightness.start() : brightness.stop()
        on && p.batteryEnabled ? battery.start() : battery.stop()
        clipboard.configure(enabled: on && p.clipboardEnabled, preview: p.clipboardPreview, history: p.clipboardHistory)
        downloads.configure(watchPublished: on && p.downloadsEnabled && p.watchPublishedDownloads)
        alerts.configure(calendar: on && p.notificationsEnabled && p.calendarAlerts)
        if !p.notificationsEnabled { queue.clear() }
        if !p.timerEnabled { timers.cancel() }
        if !p.stopwatchEnabled { timers.resetStopwatch() }
        if !on { machine.handle(.close, now: Date(), config: interaction) }
        refresh()
    }

    // MARK: - Intenciones

    func pointer(inside: Bool) {
        guard inside != machine.pointerInside else { return }
        machine.handle(inside ? .pointerEntered : .pointerExited, now: Date(), config: interaction)
        refresh()
    }

    func click() {
        if machine.handle(.click, now: Date(), config: interaction) { media.togglePlayPause() }
        refresh()
    }

    func send(_ event: IslandEvent) {
        machine.handle(event, now: Date(), config: interaction)
        refresh()
    }

    func openLarge(_ tab: LargeTab) {
        largeTab = tab
        send(.openLarge)
    }

    func dismissNotification() {
        queue.dismissCurrent()
        refresh()
    }

    func clearActivity() {
        queue.clear()
        clipboard.clearHistory()
        refresh()
    }

    /// Los avisos propios de MacIsland (temporizador, descargas) se muestran aunque venga de dentro.
    func post(_ note: IslandNotification) {
        guard store.prefs.enabled, store.prefs.notificationsEnabled || note.isCritical else { return }
        queue.duration = store.prefs.notificationDuration
        queue.push(note)
        refresh()
    }

    func perform(_ command: URLCommand) {
        switch command {
        case let .notify(app, title, message, critical):
            guard store.prefs.notificationsEnabled, limiter.allow() else { return }
            post(IslandNotification(appName: "\(app) · externa", title: title, message: message, isCritical: critical))
        case let .timer(seconds):
            guard store.prefs.timerEnabled else { return }
            timers.start(seconds)
        case .open:
            openPreferences()
        }
    }

    private func flash(_ kind: ActivityKind, duration: TimeInterval? = nil) {
        guard store.prefs.enabled else { return }
        let now = Date()
        transients[kind] = Activity(kind: kind, since: now,
                                    expiresAt: now.addingTimeInterval(duration ?? store.prefs.hudDuration))
        refresh()
    }

    // MARK: - Resolución

    func refresh() {
        let now = Date()
        queue.elapse(now.timeIntervalSince(lastRefresh), visible: notificationWasVisible)
        lastRefresh = now
        machine.handle(.tick, now: now, config: interaction)
        timers.update(now: now)

        let p = store.prefs
        transients = transients.filter { ($0.value.expiresAt ?? now) > now }
        var list = Array(transients.values)

        func persistent(_ kind: ActivityKind, _ active: Bool) {
            guard active else { since[kind] = nil; return }
            let start = since[kind] ?? now
            since[kind] = start
            list.append(Activity(kind: kind, since: start))
        }
        persistent(.media, p.mediaEnabled && media.nowPlaying?.isPlaying == true)
        persistent(.timer, p.timerEnabled && timers.isCountdownActive)
        persistent(.stopwatch, p.stopwatchEnabled && timers.stopwatch.isRunning)
        persistent(.download, p.downloadsEnabled && downloads.hasActive)

        if let note = queue.current {
            list.append(Activity(kind: note.isCritical ? .criticalAlert : .notification, since: note.date))
        }

        let next = p.enabled ? PriorityResolver.resolve(list, order: p.priorityOrder, now: now)
                             : Presentation(primary: nil, secondary: nil)
        if next != presentation { presentation = next }
        notificationWasVisible = (next.primary == .notification || next.primary == .criticalAlert)
            && !machine.pointerInside
        schedule(now: now)
    }

    /// Un único temporizador de un disparo: sin actividad no hay despertares.
    private func schedule(now: Date) {
        wake?.invalidate()
        wake = nil
        var dates: [Date] = []
        if let d = machine.nextDeadline { dates.append(d) }
        dates += transients.values.compactMap { $0.expiresAt }
        if let end = timers.countdown.scheduledEnd { dates.append(end) }
        if notificationWasVisible { dates.append(now.addingTimeInterval(0.25)) }
        guard let first = dates.min() else { return }
        let timer = Timer(timeInterval: max(0.03, first.timeIntervalSince(now) + 0.01), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer.tolerance = 0.03
        RunLoop.main.add(timer, forMode: .common)
        wake = timer
    }
}
