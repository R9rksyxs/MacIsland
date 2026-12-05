import AppKit
import ApplicationServices
import Combine
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Música y vídeo de varias fuentes.
/// - Música y Spotify: notificaciones distribuidas + AppleScript.
/// - QuickTime y navegadores (opcional): AppleScript, consultados solo mientras están abiertos.
/// - Cualquier app: opcionalmente `media-control` (herramienta externa que usa MediaRemote, privado).
/// - Sin datos: teclas multimedia simuladas (permiso de Accesibilidad).
@MainActor
final class MediaService: ObservableObject {
    @Published private(set) var nowPlaying: NowPlaying?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var accent: NSColor = .white
    @Published private(set) var sources: [MediaSource] = []
    @Published private(set) var lastError: String?
    var onChange: () -> Void = {}

    private struct Art { var key: String; var image: NSImage?; var accent: NSColor }

    private var sessions = MediaSessions()
    private var artCache: [MediaSource: Art] = [:]
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var pollTimer: Timer?
    private var inFlight: Set<MediaSource> = []
    private var problems: [MediaSource: String] = [:]
    private var external: Process?
    private var externalBuffer = Data()
    private var enabled = false
    private var wantsExternal = false
    private var wantsBrowsers = false
    private var generation = 0

    static let externalToolPaths = ["/opt/homebrew/bin/media-control", "/usr/local/bin/media-control"]
    static var externalTool: String? {
        externalToolPaths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func configure(enabled: Bool, useExternalTool: Bool, browsers: Bool) {
        guard enabled != self.enabled || useExternalTool != wantsExternal || browsers != wantsBrowsers else { return }
        stop()
        self.enabled = enabled
        wantsExternal = useExternalTool
        wantsBrowsers = browsers
        if enabled { start() }
    }

    private func start() {
        if wantsExternal {
            if let tool = Self.externalTool { startExternal(tool); return }
            lastError = "media-control no está instalado (brew install media-control)."
        }
        observe("com.spotify.client.PlaybackStateChanged", source: .spotify)
        observe("com.apple.Music.playerInfo", source: .appleMusic)
        observeApps(NSWorkspace.didLaunchApplicationNotification, terminated: false)
        observeApps(NSWorkspace.didTerminateApplicationNotification, terminated: true)
        query(.appleMusic)
        query(.spotify)
        updatePolling()
    }

    func stop() {
        observers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        observers = []
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers = []
        pollTimer?.invalidate()
        pollTimer = nil
        inFlight = []
        problems = [:]
        if let process = external {
            (process.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
            process.terminationHandler = nil
            if process.isRunning { process.terminate() }
        }
        external = nil
        externalBuffer = Data()
        enabled = false
        generation += 1
        sessions.removeAll()
        artCache = [:]
        lastError = nil
        publish()
    }

    private func observe(_ name: String, source: MediaSource) {
        let token = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(name), object: nil, queue: .main
        ) { [weak self] note in
            let state = note.userInfo?["Player State"] as? String
            Task { @MainActor in
                if state == "Stopped" { self?.remove(source) } else { self?.query(source) }
            }
        }
        observers.append(token)
    }

    private func observeApps(_ name: Notification.Name, terminated: Bool) {
        let token = NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let id = app?.bundleIdentifier
            Task { @MainActor in
                guard let self = self else { return }
                if terminated {
                    for source in self.sessions.sources where source.bundleID == id { self.remove(source) }
                    for source in Array(self.problems.keys) where source.bundleID == id { self.note(nil, for: source) }
                }
                self.updatePolling()
            }
        }
        workspaceObservers.append(token)
    }

    // MARK: - Estado

    private func apply(_ info: NowPlaying) {
        sessions.update(info, now: Date())
        publish()
    }

    private func note(_ problem: String?, for source: MediaSource) {
        guard problems[source] != problem else { return }
        let old = problems[source]
        problems[source] = problem
        if let problem = problem {
            lastError = problem
        } else if lastError == old {
            lastError = problems.values.first
        }
    }

    private func remove(_ source: MediaSource) {
        guard sessions.session(source) != nil else { return }
        sessions.remove(source)
        artCache[source] = nil
        publish()
    }

    /// Solo se publica lo que cambia: menos redibujados, animaciones más limpias.
    private func publish() {
        let current = sessions.current
        let art = current.flatMap { info in artCache[info.source].flatMap { $0.key == info.trackKey ? $0 : nil } }
        let list = sessions.sources
        if list != sources { sources = list }
        if art?.image !== artwork { artwork = art?.image }
        let color = art?.accent ?? .white
        if color != accent { accent = color }
        if current != nowPlaying {
            nowPlaying = current
            onChange()
        }
    }

    func select(_ source: MediaSource) {
        sessions.pin(source)
        publish()
    }

    private func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    // MARK: - Consultas

    private var pollTargets: [MediaSource] {
        [.quickTime] + (wantsBrowsers ? BrowserMedia.browserIDs.map { MediaSource.browser(bundleID: $0) } : [])
    }

    private func updatePolling() {
        let needed = enabled && external == nil && pollTargets.contains { isRunning($0.bundleID) }
        if needed, pollTimer == nil {
            let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.poll() }
            }
            timer.tolerance = 0.4
            RunLoop.main.add(timer, forMode: .common)
            pollTimer = timer
            poll()
        } else if !needed {
            pollTimer?.invalidate()
            pollTimer = nil
        }
    }

    private func poll() {
        for source in pollTargets { query(source) }
    }

    private func query(_ source: MediaSource) {
        // Nunca se abre una app solo para preguntarle qué suena.
        guard enabled, isRunning(source.bundleID) else {
            note(nil, for: source)
            remove(source)
            return
        }
        let script: String
        switch source {
        case .spotify, .appleMusic:
            script = """
            tell application id "\(source.bundleID)"
                if player state is stopped then return "stopped"
                set sep to character id 31
                set s to "paused"
                if player state is playing then set s to "playing"
                set t to current track
                return s & sep & (name of t) & sep & (artist of t) & sep & (album of t) & sep & ((duration of t) as text) & sep & ((player position) as text)
            end tell
            """
        case .quickTime:
            script = """
            tell application id "\(source.bundleID)"
                if (count of documents) is 0 then return "stopped"
                set d to front document
                set sep to character id 31
                set s to "paused"
                if playing of d then set s to "playing"
                return s & sep & (name of d) & sep & "" & sep & "" & sep & ((duration of d) as text) & sep & ((current time of d) as text)
            end tell
            """
        case .browser(let id):
            script = BrowserMedia.probeScript(bundleID: id)
        case .external:
            return
        }
        guard !inFlight.contains(source) else { return }
        inFlight.insert(source)
        let token = generation
        ScriptRunner.run(script) { [weak self] result in
            guard let self = self, token == self.generation else { return }
            self.inFlight.remove(source)
            switch result {
            case .success(let output):
                self.note(nil, for: source)
                self.received(output, from: source)
            case .failure(let error):
                self.note(error.message, for: source)
            }
        }
    }

    private func received(_ output: String, from source: MediaSource) {
        if case .browser(let id) = source {
            guard let found = BrowserMedia.parse(output, bundleID: id, now: Date()) else { remove(source); return }
            apply(found.info)
            loadRemoteArtwork(found.artworkURL, for: found.info)
        } else {
            guard let info = MediaParsing.scriptOutput(output, source: source, now: Date()) else { remove(source); return }
            apply(info)
            loadArtwork(for: info)
        }
    }

    // MARK: - Portadas

    /// Reserva la entrada para no pedir dos veces la misma portada.
    private func needsArtwork(_ info: NowPlaying) -> Bool {
        guard artCache[info.source]?.key != info.trackKey else { return false }
        artCache[info.source] = Art(key: info.trackKey, image: nil, accent: .white)
        publish()
        return true
    }

    private func loadRemoteArtwork(_ url: URL?, for info: NowPlaying) {
        guard let url = url, url.scheme == "https", needsArtwork(info) else { return }
        download(url, source: info.source, key: info.trackKey)
    }

    private func download(_ url: URL, source: MediaSource, key: String) {
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            Task { @MainActor in self?.storeArtwork(data, source: source, key: key) }
        }.resume()
    }

    private func loadArtwork(for info: NowPlaying) {
        guard info.source == .spotify || info.source == .appleMusic, needsArtwork(info) else { return }
        let source = info.source
        let key = info.trackKey
        if source == .spotify {
            ScriptRunner.run("tell application id \"com.spotify.client\" to return artwork url of current track") { [weak self] result in
                guard case .success(let text) = result,
                      let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
                      url.scheme == "https" else { return }
                self?.download(url, source: source, key: key)
            }
        } else {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("macisland-artwork-\(UUID().uuidString)")
            let script = """
            tell application id "com.apple.Music"
                set d to raw data of artwork 1 of current track
            end tell
            set f to open for access (POSIX file "\(file.path)") with write permission
            try
                write d to f
            end try
            close access f
            """
            ScriptRunner.run(script) { [weak self] _ in
                let data = try? Data(contentsOf: file)
                try? FileManager.default.removeItem(at: file)
                self?.storeArtwork(data, source: source, key: key)
            }
        }
    }

    private func storeArtwork(_ data: Data?, source: MediaSource, key: String) {
        guard artCache[source]?.key == key, let data = data, data.count < 8_000_000,
              let image = NSImage(data: data) else { return }
        artCache[source] = Art(key: key, image: image, accent: ArtworkColor.accent(of: image))
        publish()
    }

    // MARK: - Controles

    func togglePlayPause() {
        guard var info = nowPlaying else { postMediaKey(16); return }
        // La interfaz responde al instante; la lectura posterior confirma el estado real.
        let now = Date()
        info.anchorPosition = info.position(at: now)
        info.anchorDate = now
        info.isPlaying.toggle()
        sessions.update(info, now: now)
        sessions.pin(info.source)
        publish()
        send(info, script: "playpause", external: "toggle-play-pause", key: 16,
             javaScript: BrowserMedia.toggleJavaScript,
             quickTime: "if playing of front document then\npause front document\nelse\nplay front document\nend if")
    }

    func next() { skip(forward: true) }
    func previous() { skip(forward: false) }

    private func skip(forward: Bool) {
        guard let info = nowPlaying else { postMediaKey(forward ? 17 : 18); return }
        guard info.source.supportsTrackSkipping else {
            seek(to: info.position(at: Date()) + (forward ? 10 : -10))
            return
        }
        send(info, script: forward ? "next track" : "previous track",
             external: forward ? "next-track" : "previous-track", key: forward ? 17 : 18,
             javaScript: nil, quickTime: nil)
    }

    private func send(_ info: NowPlaying, script: String, external command: String, key: Int,
                      javaScript: String?, quickTime: String?) {
        switch info.source {
        case .external:
            runExternal([command])
        case .spotify, .appleMusic:
            run("tell application id \"\(info.source.bundleID)\" to \(script)", then: info.source)
        case .quickTime:
            guard let body = quickTime else { return }
            run("tell application id \"\(info.source.bundleID)\"\n\(body)\nend tell", then: info.source)
        case .browser(let id):
            guard let js = javaScript, let page = info.pageURL,
                  let source = BrowserMedia.controlScript(bundleID: id, pageURL: page, javaScript: js) else {
                postMediaKey(key)
                return
            }
            run(source, then: info.source)
        }
    }

    private func run(_ script: String, then source: MediaSource) {
        ScriptRunner.run(script) { [weak self] result in
            guard let self = self else { return }
            if case .failure(let error) = result { self.lastError = error.message }
            self.query(source)
        }
    }

    func seek(to seconds: TimeInterval) {
        guard var info = nowPlaying, seconds.isFinite else { return }
        let target = max(0, info.duration > 0 ? min(seconds, info.duration) : seconds)
        let now = Date()
        info.anchorPosition = target
        info.anchorDate = now
        sessions.update(info, now: now)
        sessions.pin(info.source)
        publish()
        let whole = Int(target)
        switch info.source {
        case .external:
            runExternal(["seek", "\(whole)"])
        case .spotify, .appleMusic:
            run("tell application id \"\(info.source.bundleID)\" to set player position to \(whole)", then: info.source)
        case .quickTime:
            run("tell application id \"\(info.source.bundleID)\" to set current time of front document to \(whole)", then: info.source)
        case .browser(let id):
            if let page = info.pageURL,
               let source = BrowserMedia.controlScript(bundleID: id, pageURL: page, javaScript: BrowserMedia.seekJavaScript(target)) {
                run(source, then: info.source)
            }
        }
    }

    private func postMediaKey(_ key: Int) {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            lastError = "Concede el permiso de Accesibilidad para usar las teclas multimedia."
            return
        }
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data1 = (key << 16) | ((down ? 0xA : 0xB) << 8)
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: 0,
                               windowNumber: 0, context: nil, subtype: 8, data1: data1, data2: -1)?
                .cgEvent?.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Herramienta externa

    private func startExternal(_ tool: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = ["stream", "--micros", "--no-diff", "--debounce=200"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let token = generation
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil; return }
            // La cola principal conserva el orden de los fragmentos.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.consume(chunk, token: token) }
            }
        }
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                guard let self = self, token == self.generation else { return }
                self.lastError = "media-control se ha detenido. Desactiva y vuelve a activar la opción."
                self.sessions.removeAll()
                self.publish()
            }
        }
        do {
            try process.run()
            external = process
        } catch {
            lastError = "No se pudo iniciar media-control: \(error.localizedDescription)"
        }
    }

    private func consume(_ chunk: Data, token: Int) {
        guard token == generation else { return }
        externalBuffer.append(chunk)
        while let newline = externalBuffer.firstIndex(of: 0x0A) {
            let line = Data(externalBuffer[externalBuffer.startIndex..<newline])
            externalBuffer = Data(externalBuffer[externalBuffer.index(after: newline)...])
            guard let parsed = MediaParsing.externalLine(line, now: Date()) else { continue }
            for source in sessions.sources where source != parsed.info?.source { sessions.remove(source) }
            guard let info = parsed.info else { publish(); continue }
            apply(info)
            if let data = parsed.artwork {
                artCache[info.source] = Art(key: info.trackKey, image: nil, accent: .white)
                storeArtwork(data, source: info.source, key: info.trackKey)
            }
        }
        if externalBuffer.count > 20_000_000 { externalBuffer = Data() }
    }

    private func runExternal(_ arguments: [String]) {
        guard let tool = Self.externalTool else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { lastError = error.localizedDescription }
    }
}

/// Color dominante de una portada, ajustado para que se lea sobre negro.
enum ArtworkColor {
    static func accent(of image: NSImage) -> NSColor {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return .white }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                                          bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return .white }
        var red = 0.0, green = 0.0, blue = 0.0, total = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
            let high = max(r, g, b), low = min(r, g, b)
            let saturation = high > 0 ? (high - low) / high : 0
            let weight = saturation * saturation * high
            red += r * weight; green += g * weight; blue += b * weight; total += weight
        }
        guard total > 0.5 else { return .white }
        let mixed = NSColor(srgbRed: red / total, green: green / total, blue: blue / total, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        mixed.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return NSColor(hue: hue, saturation: min(saturation, 0.75), brightness: max(brightness, 0.9), alpha: 1)
    }
}

struct ScriptError: Error { let message: String }

/// Ejecuta AppleScript con `osascript` fuera del hilo principal: una app colgada no bloquea la isla.
enum ScriptRunner {
    private static let queue = DispatchQueue(label: "macisland.script", qos: .userInitiated, attributes: .concurrent)

    @MainActor
    static func run(_ source: String, completion: @escaping @MainActor (Result<String, ScriptError>) -> Void) {
        queue.async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", "with timeout of 5 seconds\n\(source)\nend timeout"]
            let out = Pipe(), err = Pipe()
            process.standardOutput = out
            process.standardError = err
            let result: Result<String, ScriptError>
            do {
                try process.run()
                let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
                // El diálogo de permiso puede tardar: margen amplio.
                DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: watchdog)
                let output = out.fileHandleForReading.readDataToEndOfFile()
                let errors = err.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                watchdog.cancel()
                if process.terminationStatus == 0 {
                    result = .success(String(decoding: output, as: UTF8.self))
                } else {
                    result = .failure(ScriptError(message: message(for: String(decoding: errors, as: UTF8.self))))
                }
            } catch {
                result = .failure(ScriptError(message: error.localizedDescription))
            }
            Task { @MainActor in completion(result) }
        }
    }

    private static func message(for errors: String) -> String {
        if errors.contains("(-1743)") {
            return "Permite el control en Ajustes del Sistema → Privacidad y seguridad → Automatización."
        }
        if errors.contains("(\(BrowserMedia.javaScriptErrorCode))") {
            return "Activa «Permitir JavaScript desde eventos de Apple» en tu navegador."
        }
        return "El reproductor no respondió."
    }
}
