import AppKit
import Combine
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Playlists de la app Música. Nunca abre Música por su cuenta: solo pregunta si ya está en marcha.
@MainActor
final class MusicLibraryService: ObservableObject {
    @Published private(set) var playlists: [MusicPlaylist] = []
    @Published private(set) var tracks: [MusicTrackItem] = []
    @Published private(set) var selected: MusicPlaylist?
    @Published private(set) var loadingPlaylists = false
    @Published private(set) var loadingTracks = false
    @Published private(set) var message: String?
    @Published private(set) var musicRunning = false

    private nonisolated static let musicID = MediaSource.appleMusic.bundleID
    private var loadedAt = Date.distantPast
    private var trackToken = 0
    private var wantsLibrary = false
    private var observers: [NSObjectProtocol] = []

    init() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                guard id == Self.musicID else { return }
                Task { @MainActor in self?.musicStateChanged() }
            }
            observers.append(token)
        }
    }

    private func musicStateChanged() {
        musicRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.musicID).isEmpty
        if musicRunning, wantsLibrary { refresh() }
        if !musicRunning { playlists = []; tracks = []; selected = nil; loadedAt = .distantPast }
    }

    /// La página de playlists se ha abierto o cerrado.
    func setVisible(_ visible: Bool) {
        wantsLibrary = visible
        guard visible else { return }
        musicRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.musicID).isEmpty
        if musicRunning, playlists.isEmpty || Date().timeIntervalSince(loadedAt) > 300 { refresh() }
    }

    func openMusic() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.musicID) else {
            message = "No se encuentra la app Música."
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func refresh() {
        guard musicRunning, !loadingPlaylists else { return }
        loadingPlaylists = true
        message = nil
        ScriptRunner.run(MusicLibrary.playlistsScript, timeout: 25) { [weak self] result in
            guard let self = self else { return }
            self.loadingPlaylists = false
            switch result {
            case .success(let output):
                self.playlists = MusicLibrary.parsePlaylists(output)
                self.loadedAt = Date()
                if self.playlists.isEmpty { self.message = "No hay playlists en tu biblioteca." }
                if let current = self.selected, !self.playlists.contains(where: { $0.id == current.id }) {
                    self.selected = nil
                    self.tracks = []
                }
            case .failure(let error):
                self.message = error.message
            }
        }
    }

    func select(_ playlist: MusicPlaylist) {
        guard let script = MusicLibrary.tracksScript(playlistID: playlist.id) else { return }
        selected = playlist
        tracks = []
        loadingTracks = true
        trackToken += 1
        let token = trackToken
        ScriptRunner.run(script, timeout: 25) { [weak self] result in
            guard let self = self, token == self.trackToken else { return }
            self.loadingTracks = false
            switch result {
            case .success(let output): self.tracks = MusicLibrary.parseTracks(output)
            case .failure(let error): self.message = error.message
            }
        }
    }

    func play(_ playlist: MusicPlaylist, shuffle: Bool, done: @escaping () -> Void) {
        guard let script = MusicLibrary.playScript(playlistID: playlist.id, shuffle: shuffle) else { return }
        run(script, done: done)
    }

    func play(trackAt index: Int, in playlist: MusicPlaylist, done: @escaping () -> Void) {
        guard let script = MusicLibrary.playTrackScript(playlistID: playlist.id, index: index) else { return }
        run(script, done: done)
    }

    private func run(_ script: String, done: @escaping () -> Void) {
        message = nil
        ScriptRunner.run(script) { [weak self] result in
            switch result {
            case .success: done()
            case .failure(let error): self?.message = error.message
            }
        }
    }
}
