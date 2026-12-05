import AppKit
import ApplicationServices
import Combine
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Reproducción actual.
/// - Música y Spotify: notificaciones distribuidas + AppleScript (permiso de Automatización).
/// - Otras apps: opcionalmente `media-control` (herramienta externa que usa MediaRemote, privado).
/// - Sin datos: teclas multimedia simuladas (permiso de Accesibilidad).
@MainActor
final class MediaService: ObservableObject {
    @Published private(set) var nowPlaying: NowPlaying?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var lastError: String?
    var onChange: () -> Void = {}

    private var observers: [NSObjectProtocol] = []
    private var quitObserver: NSObjectProtocol?
    private var enabled = false
    private var external: Process?
    private var externalBuffer = Data()
    private var wantsExternal = false
    private var artworkKey = ""
    private var generation = 0

    static let externalToolPaths = ["/opt/homebrew/bin/media-control", "/usr/local/bin/media-control"]
    static var externalTool: String? {
        externalToolPaths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func configure(enabled: Bool, useExternalTool: Bool) {
        if enabled != self.enabled || useExternalTool != wantsExternal {
            stop()
            self.enabled = enabled
            wantsExternal = useExternalTool
            if enabled { start() }
        }
    }

    private func start() {
        if wantsExternal {
            if let tool = Self.externalTool { startExternal(tool); return }
            lastError = "media-control no está instalado (brew install media-control)."
        }
        observe("com.spotify.client.PlaybackStateChanged", source: .spotify)
        observe("com.apple.Music.playerInfo", source: .appleMusic)
        quitObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let id = app?.bundleIdentifier
            Task { @MainActor in
                if let current = self?.nowPlaying, current.source.bundleID == id { self?.set(nil) }
            }
        }
        query(.appleMusic)
        query(.spotify)
    }

    func stop() {
        observers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        observers = []
        if let token = quitObserver { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        quitObserver = nil
        if let process = external {
            (process.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
            process.terminationHandler = nil
            if process.isRunning { process.terminate() }
        }
        external = nil
        externalBuffer = Data()
        enabled = false
        generation += 1
        set(nil)
        lastError = nil
    }

    private func observe(_ name: String, source: MediaSource) {
        let token = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(name), object: nil, queue: .main
        ) { [weak self] note in
            let state = note.userInfo?["Player State"] as? String
            Task { @MainActor in
                if state == "Stopped" { self?.clear(source) } else { self?.query(source) }
            }
        }
        observers.append(token)
    }

    private func clear(_ source: MediaSource) {
        if nowPlaying?.source == source { set(nil) }
    }

    private func set(_ info: NowPlaying?) {
        if info?.trackKey != nowPlaying?.trackKey { artwork = nil; artworkKey = "" }
        nowPlaying = info
        onChange()
    }

    private func isRunning(_ source: MediaSource) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: source.bundleID).isEmpty
    }

    // MARK: - AppleScript

    private func query(_ source: MediaSource) {
        // Nunca se abre una app solo para preguntarle qué suena.
        guard enabled, isRunning(source) else { clear(source); return }
        let script = """
        tell application id "\(source.bundleID)"
            if player state is stopped then return "stopped"
            set sep to character id 31
            set s to "paused"
            if player state is playing then set s to "playing"
            set t to current track
            return s & sep & (name of t) & sep & (artist of t) & sep & (album of t) & sep & ((duration of t) as text) & sep & ((player position) as text)
        end tell
        """
        let token = generation
        ScriptRunner.run(script) { [weak self] result in
            guard let self = self, token == self.generation else { return }
            switch result {
            case .success(let output):
                self.lastError = nil
                guard let info = MediaParsing.scriptOutput(output, source: source, now: Date()) else {
                    self.clear(source)
                    return
                }
                // Una app en pausa no desplaza a otra que está sonando.
                if let current = self.nowPlaying, current.source != source, current.isPlaying, !info.isPlaying { return }
                self.set(info)
                self.loadArtwork(for: info)
            case .failure(let error):
                self.lastError = error.message
                self.onChange()
            }
        }
    }

    private func loadArtwork(for info: NowPlaying) {
        guard artworkKey != info.trackKey else { return }
        artworkKey = info.trackKey
        let key = info.trackKey
        if info.source == .spotify {
            ScriptRunner.run("tell application id \"com.spotify.client\" to return artwork url of current track") { [weak self] result in
                guard case .success(let text) = result,
                      let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
                      url.scheme == "https" else { return }
                URLSession.shared.dataTask(with: url) { data, _, _ in
                    Task { @MainActor in self?.applyArtwork(data, key: key) }
                }.resume()
            }
        } else if info.source == .appleMusic {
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
                self?.applyArtwork(data, key: key)
            }
        }
    }

    private func applyArtwork(_ data: Data?, key: String) {
        guard nowPlaying?.trackKey == key, let data = data, let image = NSImage(data: data) else { return }
        artwork = image
    }

    // MARK: - Controles

    func togglePlayPause() { control(script: "playpause", external: "toggle-play-pause", key: 16) }
    func next() { control(script: "next track", external: "next-track", key: 17) }
    func previous() { control(script: "previous track", external: "previous-track", key: 18) }

    private func control(script: String, external command: String, key: Int) {
        guard let info = nowPlaying else { postMediaKey(key); return }
        switch info.source {
        case .external:
            runExternal([command])
        case .spotify, .appleMusic:
            ScriptRunner.run("tell application id \"\(info.source.bundleID)\" to \(script)") { [weak self] result in
                if case .failure(let error) = result { self?.lastError = error.message }
                self?.query(info.source)
            }
        }
    }

    func seek(to seconds: TimeInterval) {
        guard var info = nowPlaying, seconds.isFinite, seconds >= 0 else { return }
        info.anchorPosition = seconds
        info.anchorDate = Date()
        nowPlaying = info
        let whole = Int(seconds)
        switch info.source {
        case .external: runExternal(["seek", "\(whole)"])
        case .spotify, .appleMusic:
            ScriptRunner.run("tell application id \"\(info.source.bundleID)\" to set player position to \(whole)") { _ in }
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
                self.set(nil)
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
            set(parsed.info)
            if let data = parsed.artwork, let image = NSImage(data: data) { artwork = image }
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

struct ScriptError: Error { let message: String }

/// Ejecuta AppleScript con `osascript` fuera del hilo principal: una app colgada no bloquea la isla.
enum ScriptRunner {
    private static let queue = DispatchQueue(label: "macisland.script", qos: .userInitiated)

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
                    let text = String(decoding: errors, as: UTF8.self)
                    result = .failure(ScriptError(message: text.contains("-1743")
                        ? "Permite el control en Ajustes del Sistema → Privacidad y seguridad → Automatización."
                        : "El reproductor no respondió."))
                }
            } catch {
                result = .failure(ScriptError(message: error.localizedDescription))
            }
            Task { @MainActor in completion(result) }
        }
    }
}
