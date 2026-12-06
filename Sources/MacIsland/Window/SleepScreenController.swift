import AppKit
import SwiftUI
import Combine
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Panel transparente a pantalla completa, por encima del salvapantallas y sin recibir clics.
final class SleepPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Muestra la canción y su letra: sobre el salvapantallas de macOS, o en una pantalla propia tras un rato
/// sin tocar el Mac (por defecto, un minuto).
///
/// Limitaciones de macOS: ninguna app puede dibujar sobre la pantalla de bloqueo (la ventana de
/// inicio de sesión). Con cualquier tecla o movimiento del ratón, todo esto se desvanece.
@MainActor
final class SleepScreenController {
    private static let engineID = "com.apple.ScreenSaver.Engine"

    private let model: IslandModel
    private let store: SettingsStore
    private let lyrics = LyricsService()
    private var panels: [SleepPanel] = []
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private var monitors: [Any] = []
    private var cancellables: Set<AnyCancellable> = []
    private var shownAt = Date.distantPast
    private var idleMode = false
    private var idleTimer: Timer?

    init(model: IslandModel, store: SettingsStore) {
        self.model = model
        self.store = store
    }

    func start() {
        func watch(_ center: NotificationCenter, _ name: Notification.Name, _ handler: @escaping @MainActor (Notification) -> Void) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { note in
                Task { @MainActor in handler(note) }
            }
            tokens.append((center, token))
        }
        let workspace = NSWorkspace.shared.notificationCenter
        func isEngine(_ note: Notification) -> Bool {
            (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == Self.engineID
        }
        watch(workspace, NSWorkspace.didLaunchApplicationNotification) { [weak self] note in
            if isEngine(note) { self?.show() }
        }
        watch(workspace, NSWorkspace.didTerminateApplicationNotification) { [weak self] note in
            if isEngine(note) { self?.hide() }
        }
        // Avisos de macOS de inicio y fin del salvapantallas. No están documentados por Apple,
        // pero llevan años estables; se usan además de lo anterior por si la app no aparece en la lista.
        let distributed = DistributedNotificationCenter.default()
        watch(distributed, Notification.Name("com.apple.screensaver.didstart")) { [weak self] _ in self?.show() }
        watch(distributed, Notification.Name("com.apple.screensaver.didstop")) { [weak self] _ in self?.hide() }
        watch(workspace, NSWorkspace.screensDidSleepNotification) { [weak self] _ in self?.hide() }
        watch(distributed, Notification.Name("com.apple.screenIsLocked")) { [weak self] _ in self?.hide(animated: false) }
        scheduleIdleCheck(after: 3)
    }

    func stop() {
        idleTimer?.invalidate()
        idleTimer = nil
        hide(animated: false)
        tokens.forEach { $0.0.removeObserver($0.1) }
        tokens = []
    }

    // MARK: - Reposo propio

    /// Segundos desde la última tecla, clic o movimiento. No requiere ningún permiso.
    private var idleSeconds: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// Un solo temporizador de un disparo: espaciado mientras no pasa nada, ágil mientras se muestra.
    private func scheduleIdleCheck(after seconds: TimeInterval) {
        idleTimer?.invalidate()
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.idleCheck() }
        }
        timer.tolerance = seconds * 0.2
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
    }

    private func idleCheck() {
        let prefs = store.prefs
        guard prefs.enabled, prefs.sleepScreenEnabled, prefs.sleepIdleScene else {
            if idleMode { hide() }
            scheduleIdleCheck(after: 5)
            return
        }
        if panels.isEmpty {
            // Solo con música de Música o Spotify sonando: un vídeo a pantalla completa no se tapa.
            if let info = model.media.nowPlaying, info.isPlaying, info.source == .appleMusic || info.source == .spotify,
               idleSeconds >= prefs.sleepIdleDelay {
                show(backdrop: true)
            }
            scheduleIdleCheck(after: panels.isEmpty ? 3 : 0.5)
        } else {
            if idleMode, idleSeconds < 1, Date().timeIntervalSince(shownAt) > 1.5 { hide() }
            scheduleIdleCheck(after: idleMode ? 0.5 : 3)
        }
    }

    private func show(backdrop: Bool = false) {
        let prefs = store.prefs
        guard prefs.enabled, prefs.sleepScreenEnabled, panels.isEmpty, model.media.nowPlaying != nil else { return }
        shownAt = Date()
        idleMode = backdrop
        for screen in NSScreen.screens {
            let panel = SleepPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.isReleasedWhenClosed = false
            panel.animationBehavior = .none
            panel.hidesOnDeactivate = false
            // Apple documenta este nivel para mostrar algo por encima de un salvapantallas.
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            let view = SleepScreenView(media: model.media, lyrics: lyrics, showLyrics: prefs.sleepLyrics, backdrop: backdrop)
            panel.contentView = NSHostingView(rootView: view)
            panel.setFrame(screen.frame, display: true)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 1.0
                panel.animator().alphaValue = 1
            }
            panels.append(panel)
        }
        if prefs.sleepLyrics {
            lyrics.load(for: model.media.nowPlaying)
            model.media.$nowPlaying
                .receive(on: DispatchQueue.main)
                .sink { [weak self] info in self?.lyrics.load(for: info) }
                .store(in: &cancellables)
        }
        // Si el salvapantallas se cierra sin aviso, cualquier entrada también lo retira.
        let inputs: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: inputs, handler: { [weak self] _ in
            Task { @MainActor in
                guard let self = self, Date().timeIntervalSince(self.shownAt) > 1.5 else { return }
                self.hide()
            }
        }) { monitors.append(monitor) }
    }

    private func hide(animated: Bool = true) {
        idleMode = false
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        cancellables.removeAll()
        lyrics.reset()
        let closing = panels
        panels = []
        guard !closing.isEmpty else { return }
        if animated {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.4
                closing.forEach { $0.animator().alphaValue = 0 }
            }, completionHandler: {
                closing.forEach { $0.orderOut(nil) }
            })
        } else {
            closing.forEach { $0.orderOut(nil) }
        }
    }
}
