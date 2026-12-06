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

/// Muestra la canción y su letra mientras el salvapantallas está activo.
///
/// Limitaciones de macOS: ninguna app puede dibujar sobre la pantalla de la contraseña (la ventana de
/// inicio de sesión), así que esto solo aparece sobre el salvapantallas. Con cualquier tecla o movimiento
/// del ratón macOS lo cierra y se desvanece también.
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
    }

    func stop() {
        hide(animated: false)
        tokens.forEach { $0.0.removeObserver($0.1) }
        tokens = []
    }

    private func show() {
        let prefs = store.prefs
        guard prefs.enabled, prefs.sleepScreenEnabled, panels.isEmpty, model.media.nowPlaying != nil else { return }
        shownAt = Date()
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
            let view = SleepScreenView(media: model.media, lyrics: lyrics, showLyrics: prefs.sleepLyrics)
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
