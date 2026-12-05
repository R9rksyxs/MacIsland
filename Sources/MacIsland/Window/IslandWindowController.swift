import AppKit
import SwiftUI
import Combine
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Panel sin bordes que puede ocupar la franja del notch.
final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// AppKit empuja las ventanas por debajo de la barra de menús; aquí se evita.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class IslandHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class IslandWindowController {
    private let model: IslandModel
    private let store: SettingsStore
    private let panel: IslandPanel
    private var monitors: [Any] = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var cancellables: Set<AnyCancellable> = []
    private var hoverPoll: Timer?
    private let swipes: SwipeController
    private var dragBaseline = NSPasteboard(name: .drag).changeCount
    private var incomingDrag = false

    init(model: IslandModel, store: SettingsStore) {
        self.model = model
        self.store = store
        swipes = SwipeController(model: model)
        panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        panel.animationBehavior = .none
        // Un nivel por encima de la barra de menús.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)

        let host = IslandHostingView(rootView: IslandRootView(model: model, store: store))
        host.sizingOptions = []
        host.allowedTouchTypes = [.indirect]      // toques del trackpad para el gesto de tres dedos
        panel.contentView = host

        installMonitors()
        installObservers()
        swipes.install()
        applySwipeCapture()
        reposition()
    }

    private func applySwipeCapture() {
        let p = store.prefs
        swipes.setAdvancedCapture(p.enabled && p.swipeEnabled && p.swipeAdvanced)
    }

    func stop() {
        swipes.stop()
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        cancellables.removeAll()
        hoverPoll?.invalidate()
        hoverPoll = nil
        panel.orderOut(nil)
    }

    private var targetScreen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
    }

    func reposition() {
        guard let screen = targetScreen else { panel.orderOut(nil); return }
        let prefs = store.prefs
        let metrics = ScreenMetrics(frame: screen.frame,
                                    visibleMaxY: screen.visibleFrame.maxY,
                                    safeAreaTop: screen.safeAreaInsets.top,
                                    leftAreaWidth: screen.auxiliaryTopLeftArea?.width,
                                    rightAreaWidth: screen.auxiliaryTopRightArea?.width)
        let notch = NotchGeometry.detect(metrics, widthAdjustment: CGFloat(prefs.notchWidthAdjustment))
        if model.notch != notch { model.notch = notch }

        var behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if prefs.showInFullScreen { behavior.insert(.fullScreenAuxiliary) }
        panel.collectionBehavior = behavior

        let canvas = IslandLayout.canvas(notch: notch, prefs: prefs)
        panel.setFrame(notch.rect(for: canvas), display: true)
        if prefs.enabled { panel.orderFrontRegardless() } else { panel.orderOut(nil) }
        trackPointer()
    }

    private func trackPointer() {
        guard store.prefs.enabled, panel.isVisible else {
            panel.ignoresMouseEvents = true
            updatePoll(inside: false)
            return
        }
        let layout = model.layout
        let size = CGSize(width: layout.size.width + layout.topRadius * 2, height: layout.size.height)
        let rect = model.notch.rect(for: size)
        // Histéresis: cuesta un poco más salir que entrar.
        let inside = NotchGeometry.hit(NSEvent.mouseLocation, in: rect,
                                       slack: model.machine.pointerInside ? 6 : 0)
        let dragging = NSEvent.pressedMouseButtons & 1 != 0
        if !dragging { incomingDrag = false }
        if incomingDrag {
            // Con un archivo en la mano la zona sensible es más generosa y se abre la bandeja.
            let zone = model.notch.rect(for: CGSize(width: size.width + 90, height: size.height + 34))
            if NotchGeometry.hit(NSEvent.mouseLocation, in: zone, slack: 0) {
                panel.ignoresMouseEvents = false
                model.openShelf()
                model.pointer(inside: true)
                updatePoll(inside: true)
                return
            }
        }
        // Al sacar un archivo, el resto de la pantalla debe poder recibirlo.
        if model.shelf.isDraggingOut { panel.ignoresMouseEvents = !inside }
        // Mientras se arrastra (barra de progreso, volumen) no se da la isla por abandonada.
        if !inside && NSEvent.pressedMouseButtons != 0 && model.machine.pointerInside { return }
        panel.ignoresMouseEvents = !inside
        model.pointer(inside: inside)
        updatePoll(inside: inside)
    }

    /// Red de seguridad: si se pierde un evento de salida, se detecta sondeando solo mientras está dentro.
    private func updatePoll(inside: Bool) {
        if inside, hoverPoll == nil {
            let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.trackPointer() }
            }
            RunLoop.main.add(timer, forMode: .common)
            hoverPoll = timer
        } else if !inside {
            hoverPoll?.invalidate()
            hoverPoll = nil
        }
    }

    private func installMonitors() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        // Los monitores llegan en el hilo principal: se responde en el mismo fotograma.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.trackPointer() }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.trackPointer() }
            return event
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.detectFileDrag() }
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.dragBaseline = NSPasteboard(name: .drag).changeCount }
            Task { @MainActor in
                guard let self = self, self.model.state != .compact, !self.model.machine.pointerInside else { return }
                self.model.send(.clickOutside)
            }
        }) { monitors.append(m) }
    }

    /// Solo se miran los tipos del portapapeles de arrastre, nunca su contenido.
    private func detectFileDrag() {
        guard !incomingDrag, store.prefs.shelfEnabled, !model.shelf.isDraggingOut else { return }
        let board = NSPasteboard(name: .drag)
        guard board.changeCount != dragBaseline,
              board.availableType(from: [.fileURL, .png, .tiff]) != nil else { return }
        incomingDrag = true
        trackPointer()
    }

    private func installObservers() {
        func observe(_ center: NotificationCenter, _ name: Notification.Name) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.reposition() }
            }
            observers.append((center, token))
        }
        observe(.default, NSApplication.didChangeScreenParametersNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification)

        store.$prefs
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.applySwipeCapture()
                self?.reposition()
            }
            .store(in: &cancellables)
    }
}
