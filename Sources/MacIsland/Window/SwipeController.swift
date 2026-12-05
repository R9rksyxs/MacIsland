import AppKit
import CoreGraphics
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Traduce los gestos del trackpad sobre la isla en cambios de pestaña.
/// - Dos dedos (desplazamiento horizontal) y tres dedos (toques que llegan a la ventana): sin permisos.
/// - Captura avanzada opcional: lee los eventos de gesto del sistema (Monitorización de entrada).
@MainActor
final class SwipeController {
    private let model: IslandModel
    private var monitors: [Any] = []
    private var fingers = ThreeFingerTracker()
    private var gesture = SwipeGesture()
    private var tracking = false
    private var scrolling = false
    private var swallowMomentum = false
    private var scrollX = 0.0
    private var scrollY = 0.0
    private var watchdog: Timer?
    private var lastStep = Date.distantPast
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?

    init(model: IslandModel) { self.model = model }

    private var active: Bool {
        model.store.prefs.enabled && model.store.prefs.swipeEnabled
            && model.state != .compact && model.machine.pointerInside
    }

    func install() {
        if let m = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.scroll(event) ?? false }
            return consumed ? nil : event
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .gesture, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.touches(event) }
            return event
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .swipe, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.systemSwipe(event) }
            return event
        }) { monitors.append(m) }
    }

    func stop() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        watchdog?.invalidate()
        setAdvancedCapture(false)
    }

    // MARK: - Dos dedos

    private func scroll(_ event: NSEvent) -> Bool {
        guard event.hasPreciseScrollingDeltas else { return false }
        if !event.momentumPhase.isEmpty { return swallowMomentum }
        if event.phase.contains(.began) {
            scrolling = active && !tracking
            swallowMomentum = false
            scrollX = 0
            scrollY = 0
            if scrolling { gesture = SwipeGesture() }
        }
        guard scrolling else { return false }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            scrolling = false
            swallowMomentum = gesture.isHorizontal == true
            finish(cancelled: event.phase.contains(.cancelled))
            return false
        }
        // Se mide el movimiento de los dedos, con o sin desplazamiento "natural".
        scrollX += Double(event.scrollingDeltaX) * (event.isDirectionInvertedFromDevice ? 1 : -1) / 300
        scrollY += Double(event.scrollingDeltaY) / 300
        move(x: scrollX, y: scrollY)
        // Los desplazamientos verticales siguen llegando a las listas.
        return gesture.isHorizontal == true
    }

    // MARK: - Tres dedos

    func touches(_ event: NSEvent) {
        let all = event.allTouches()
        guard !all.isEmpty else { return }
        let points = all
            .filter { $0.type == .indirect && NSTouch.Phase.touching.contains($0.phase) && !$0.isResting }
            .map { $0.normalizedPosition }
        switch fingers.update(points) {
        case let .moved(dx, dy):
            guard active else { return }
            if !tracking {
                tracking = true
                scrolling = false
                gesture = SwipeGesture()
            }
            move(x: dx * 2.4, y: dy * 1.5)
        case .ended:
            if tracking { finish(cancelled: false) }
        case .cancelled:
            if tracking { finish(cancelled: true) }
        case .idle:
            break
        }
    }

    /// Si macOS tiene "deslizar entre páginas" con tres dedos, el gesto llega ya reconocido.
    private func systemSwipe(_ event: NSEvent) {
        guard active, !tracking, event.deltaX != 0, Date().timeIntervalSince(lastStep) > 0.4 else { return }
        lastStep = Date()
        model.swipeEnded(travel: event.deltaX > 0 ? -0.5 : 0.5)
    }

    private func move(x: Double, y: Double) {
        gesture.update(x: x, y: y)
        model.swipeChanged(travel: gesture.travel)
        watchdog?.invalidate()
        let timer = Timer(timeInterval: 0.7, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scrolling = false
                self?.finish(cancelled: false)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    private func finish(cancelled: Bool) {
        watchdog?.invalidate()
        watchdog = nil
        if tracking { fingers = ThreeFingerTracker() }
        tracking = false
        // Justo después de un cambio no se admite otro: evita saltar dos pestañas.
        let recent = Date().timeIntervalSince(lastStep) <= 0.25
        let travel = cancelled || recent ? 0 : gesture.travel
        gesture = SwipeGesture()
        if SwipeGesture.step(for: travel) != 0 { lastStep = Date() }
        model.swipeEnded(travel: travel)
    }

    // MARK: - Captura avanzada

    func setAdvancedCapture(_ enabled: Bool) {
        if !enabled {
            if let port = tap { CGEvent.tapEnable(tap: port, enable: false); CFMachPortInvalidate(port) }
            if let source = tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
            tap = nil
            tapSource = nil
            return
        }
        guard tap == nil, CGPreflightListenEventAccess() else { return }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            if let refcon = refcon {
                let controller = Unmanaged<SwipeController>.fromOpaque(refcon).takeUnretainedValue()
                MainActor.assumeIsolated { controller.tapped(type, event) }
            }
            return Unmanaged.passUnretained(event)
        }
        // Solo escucha y solo gestos del trackpad: ni teclado ni clics.
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                           eventsOfInterest: CGEventMask(NSEvent.EventTypeMask.gesture.rawValue),
                                           callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        tapSource = source
    }

    private func tapped(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = tap { CGEvent.tapEnable(tap: port, enable: true) }
            return
        }
        guard active || tracking, let converted = NSEvent(cgEvent: event) else { return }
        touches(converted)
    }
}
