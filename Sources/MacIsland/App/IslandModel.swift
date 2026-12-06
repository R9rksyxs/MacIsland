import AppKit
import SwiftUI
import Combine
#if canImport(MacIslandCore)
import MacIslandCore
#endif

enum MediaPage { case player, library }

enum LargeTab: String, CaseIterable, Identifiable {
    case media, time, weather, pomodoro, system
    var id: String { rawValue }
    var title: String {
        switch self {
        case .media: return "Música y vídeo"
        case .time: return "Temporizador"
        case .weather: return "El tiempo"
        case .pomodoro: return "Pomodoro"
        case .system: return "Sistema"
        }
    }
    var symbol: String {
        switch self {
        case .media: return "music.note"
        case .time: return "timer"
        case .weather: return "cloud.sun"
        case .pomodoro: return "hourglass"
        case .system: return "slider.horizontal.3"
        }
    }
}

/// Desplazamiento en vivo del paginador. Aparte del modelo para no redibujar toda la isla.
@MainActor
final class PagerState: ObservableObject {
    @Published var travel: Double = 0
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
    let weather = WeatherService()
    let pomodoro = PomodoroService()
    let library = MusicLibraryService()
    let pager = PagerState()
    let alerts = AlertService()

    @Published private(set) var machine = IslandStateMachine()
    /// Se notifica a mano: el reloj interno de la cola no debe redibujar la interfaz.
    private(set) var queue = IslandQueue()
    @Published private(set) var presentation = Presentation(primary: nil, secondary: nil)
    @Published var notch = NotchGeometry(hasPhysicalNotch: false, width: 180, height: 32, centerX: 0, topY: 0)
    @Published var largeTab = LargeTab.media
    @Published var mediaPage = MediaPage.player
    /// `true` mientras la isla tiene el teclado para escribir una búsqueda.
    @Published private(set) var typing = false

    var openPreferences: () -> Void = {}
    var openWeatherSettings: () -> Void = {}
    /// Lo implementa la ventana: concede o retira el teclado. Devuelve `false` si no se pudo.
    var keyboardHandler: (Bool) -> Bool = { _ in false }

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
        timers.onFinish = { [weak self] in
            self?.post(IslandNotification(appName: "MacIsland", title: "Temporizador terminado",
                                          message: "La cuenta atrás ha llegado a cero.", isCritical: true))
            NSSound(named: "Glass")?.play()
        }
        pomodoro.onChange = { [weak self] in self?.refresh() }
        pomodoro.onTransition = { [weak self] transition in self?.pomodoroChanged(transition) }
        volume.onChange = { [weak self] in self?.flash(.volume) }
        brightness.onChange = { [weak self] in self?.flash(.brightness) }
        battery.onEvent = { [weak self] _ in self?.flash(.battery, duration: 3) }
        clipboard.onCopy = { [weak self] in self?.flash(.clipboard) }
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
        weather.stop()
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
        clipboard.configure(enabled: on && p.clipboardEnabled)
        weather.configure(enabled: on && p.weatherEnabled)
        alerts.configure(calendar: on && p.notificationsEnabled && p.calendarAlerts)
        if !p.notificationsEnabled { changeQueue { $0.clear() } }
        pomodoro.config = p.pomodoroConfig
        if !p.pomodoroEnabled { pomodoro.reset() }
        if !p.timerEnabled { timers.cancel() }
        if !p.stopwatchEnabled { timers.resetStopwatch() }
        if !on { advance(.close) }
        objectWillChange.send()          // las preferencias afectan a la disposición
        refresh()
    }

    // MARK: - Intenciones

    @discardableResult
    private func advance(_ event: IslandEvent, now: Date = Date()) -> Bool {
        var next = machine
        let playPause = next.handle(event, now: now, config: interaction)
        guard next != machine else { return playPause }
        let before = machine.state
        machine = next
        if next.state == .large && before != .large && event != .openLarge { largeTab = .media }
        if before == .large && next.state != .large {
            mediaPage = .player
            if typing { DispatchQueue.main.async { [weak self] in self?.setTyping(false) } }
        }
        if before == .compact && next.state != .compact {
            largeTab = event == .openLarge ? largeTab : .media
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        return playPause
    }

    private func changeQueue(_ change: (inout IslandQueue) -> Void) {
        var next = queue
        change(&next)
        if next.current != queue.current || next.pending != queue.pending || next.history != queue.history {
            objectWillChange.send()
        }
        queue = next
    }

    func pointer(inside: Bool) {
        guard inside != machine.pointerInside else { return }
        advance(inside ? .pointerEntered : .pointerExited)
        refresh()
    }

    func click() {
        if advance(.click) { media.togglePlayPause() }
        refresh()
    }

    func send(_ event: IslandEvent) {
        advance(event)
        refresh()
    }

    func openLarge(_ tab: LargeTab) {
        largeTab = tab
        send(.openLarge)
    }

    // MARK: - Pestañas

    var tabs: [LargeTab] {
        let p = store.prefs
        return LargeTab.allCases.filter {
            switch $0 {
            case .media: return p.mediaEnabled
            case .time: return p.timerEnabled || p.stopwatchEnabled
            case .weather: return p.weatherEnabled
            case .pomodoro: return p.pomodoroEnabled
            case .system: return true
            }
        }
    }

    var selectedTab: LargeTab { tabs.contains(largeTab) ? largeTab : (tabs.first ?? .system) }

    /// Concede el teclado a la isla solo mientras se escribe; el resto del tiempo no roba el foco a otras apps.
    func setTyping(_ on: Bool) {
        guard on != typing else { return }
        if on {
            guard state == .large else { return }
            guard keyboardHandler(true) else {
                library.report("macOS no ha dado el teclado a la isla. Busca desde la app Música.")
                return
            }
            typing = true
        } else {
            typing = false
            _ = keyboardHandler(false)
        }
    }

    func toggleLibrary() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
            mediaPage = mediaPage == .library ? .player : .library
        }
    }

    func selectTab(_ tab: LargeTab) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
            pager.travel = 0
            largeTab = tab
        }
    }

    func swipeChanged(travel: Double) {
        guard state == .large, let index = tabs.firstIndex(of: selectedTab) else { return }
        pager.travel = SwipeGesture.resisted(travel, canGoBack: index > 0, canGoForward: index < tabs.count - 1)
    }

    func swipeEnded(travel: Double) {
        let step = SwipeGesture.step(for: travel)
        let list = tabs
        guard let index = list.firstIndex(of: state == .large ? selectedTab : .media) else {
            selectTab(selectedTab)
            return
        }
        let target = min(list.count - 1, max(0, index + step))
        if state == .large {
            if target != index { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            selectTab(list[target])
        } else if state == .expanded && step > 0 && target != index {
            // Desde el reproductor, deslizar abre directamente la pestaña siguiente.
            openLarge(list[target])
        }
    }

    func dismissNotification() {
        changeQueue { $0.dismissCurrent() }
        refresh()
    }

    /// Los avisos propios de MacIsland (temporizador) se muestran aunque venga de dentro.
    func post(_ note: IslandNotification) {
        guard store.prefs.enabled, store.prefs.notificationsEnabled || note.isCritical else { return }
        let duration = store.prefs.notificationDuration
        changeQueue { $0.duration = duration; $0.push(note) }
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

    /// Fin de una fase: aviso en la isla (y sonido si está activado).
    private func pomodoroChanged(_ transition: PomodoroTransition) {
        let title: String
        let message: String
        switch (transition.from, transition.to) {
        case (.focus, .longBreak): title = "Descanso largo"; message = "Ciclo completado: tómate un buen descanso."
        case (.focus, _): title = "Hora de descansar"; message = "Has terminado un enfoque."
        default: title = "A concentrarse"; message = "El descanso ha terminado."
        }
        let detail = transition.autoStarted ? message : message + " Pulsa iniciar cuando quieras."
        post(IslandNotification(appName: "Pomodoro", title: title, message: detail, isCritical: true))
        if store.prefs.pomodoroSound { NSSound(named: "Glass")?.play() }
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
        let elapsed = now.timeIntervalSince(lastRefresh)
        let visible = notificationWasVisible
        changeQueue { $0.elapse(elapsed, visible: visible) }
        lastRefresh = now
        advance(.tick, now: now)
        timers.update(now: now)
        pomodoro.update(now: now)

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
        persistent(.pomodoro, p.pomodoroEnabled && pomodoro.isActive)
        persistent(.stopwatch, p.stopwatchEnabled && timers.stopwatch.isRunning)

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
        if let end = pomodoro.state.scheduledEnd { dates.append(end) }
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
