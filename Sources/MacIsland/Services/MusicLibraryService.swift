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
    /// Búsqueda dentro de la playlist elegida.
    @Published private(set) var query = ""
    @Published private(set) var searching = false
    private var hits: [MusicTrackItem] = []
    private var hitsQuery = ""
    private var searchToken = 0
    private var searchTask: Task<Void, Never>?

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
        if !musicRunning { playlists = []; tracks = []; selected = nil; loadedAt = .distantPast; clearSearch() }
    }

    /// La página de playlists se ha abierto o cerrado.
    func setVisible(_ visible: Bool) {
        wantsLibrary = visible
        guard visible else { clearSearch(); return }
        musicRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.musicID).isEmpty
        if musicRunning, playlists.isEmpty || Date().timeIntervalSince(loadedAt) > 300 { refresh() }
    }

    func report(_ text: String) { message = text }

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
        clearSearch()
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

    func play(_ track: MusicTrackItem, in playlist: MusicPlaylist, done: @escaping () -> Void) {
        let script: String?
        if let trackID = track.persistentID {
            script = MusicLibrary.playTrackScript(playlistID: playlist.id, trackID: trackID)
        } else {
            script = MusicLibrary.playTrackScript(playlistID: playlist.id, index: track.id)
        }
        guard let script = script else { return }
        run(script, done: done)
    }

    // MARK: - Búsqueda

    var isSearching: Bool { !MusicLibrary.cleanQuery(query).isEmpty }

    /// Canciones a mostrar: todas, o las que coinciden con la búsqueda.
    /// En playlists de más de `maxTracks` canciones se consulta a Música la playlist entera.
    var visibleTracks: [MusicTrackItem] {
        guard isSearching else { return tracks }
        if hitsQuery == MusicLibrary.cleanQuery(query) { return hits }
        return MusicLibrary.filter(tracks, query: query)
    }

    /// Playlists largas: lo que se ve hasta que llega la respuesta de Música es solo una parte.
    var searchIsPartial: Bool {
        guard isSearching, let playlist = selected, playlist.count > MusicLibrary.maxTracks else { return false }
        return hitsQuery != MusicLibrary.cleanQuery(query)
    }

    func setQuery(_ raw: String) {
        let text = String(raw.prefix(MusicLibrary.maxQueryLength * 2))
        guard text != query else { return }
        query = text
        searchTask?.cancel()
        searchToken += 1
        hits = []
        hitsQuery = ""
        searching = false
        guard let playlist = selected, playlist.count > MusicLibrary.maxTracks,
              MusicLibrary.searchKey(text) != nil else { return }
        let token = searchToken
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self?.runSearch(playlist, token: token)
        }
    }

    private func runSearch(_ playlist: MusicPlaylist, token: Int) {
        let cleaned = MusicLibrary.cleanQuery(query)
        guard token == searchToken, let script = MusicLibrary.searchScript(playlistID: playlist.id, query: query) else { return }
        searching = true
        ScriptRunner.run(script, timeout: 20) { [weak self] result in
            guard let self = self, token == self.searchToken else { return }
            self.searching = false
            switch result {
            case .success(let output):
                self.hits = MusicLibrary.filter(MusicLibrary.parseTracks(output), query: cleaned)
                self.hitsQuery = cleaned
                self.objectWillChange.send()
            case .failure(let error):
                self.message = error.message
            }
        }
    }

    private func clearSearch() {
        searchTask?.cancel()
        searchToken += 1
        query = ""
        hits = []
        hitsQuery = ""
        searching = false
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
