import Foundation
import Combine
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Letra de la canción que suena, de lrclib.net. Solo se consulta mientras se muestra la pantalla de reposo.
@MainActor
final class LyricsService: ObservableObject {
    enum State: Equatable {
        case idle, loading, missing
        case found(Lyrics)
    }

    @Published private(set) var state = State.idle
    private var key = ""
    private var token = 0
    private var cache: [String: State] = [:]

    func load(for info: NowPlaying?) {
        guard let info = info, !info.isVideo, info.source != .quickTime else { reset(); return }
        guard info.trackKey != key else { return }
        key = info.trackKey
        token += 1
        if let known = cache[key] { state = known; return }
        state = .loading
        let current = token
        let trackKey = key
        Task { [weak self] in
            let found = await Self.fetch(info)
            guard let self = self, current == self.token else { return }
            // Un fallo de red no se recuerda: se volverá a intentar la próxima vez.
            if let found = found {
                let result: State = found.map { .found($0) } ?? .missing
                if self.cache.count > 30 { self.cache.removeAll() }
                self.cache[trackKey] = result
                self.state = result
            } else {
                self.key = ""
                self.state = .missing
            }
        }
    }

    func reset() {
        key = ""
        token += 1
        state = .idle
    }

    /// `nil`: fallo de red. `.some(nil)`: el servicio responde que no hay letra.
    private static func fetch(_ info: NowPlaying) async -> Lyrics?? {
        func get(_ url: URL?) async -> (Data, Int)? {
            guard let url = url else { return nil }
            var request = URLRequest(url: url)
            request.setValue(LRCLib.userAgent, forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 10
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let status = (response as? HTTPURLResponse)?.statusCode else { return nil }
            return (data, status)
        }
        guard let first = await get(LRCLib.getURL(title: info.title, artist: info.artist, album: info.album,
                                                  duration: info.duration)) else { return nil }
        if first.1 == 200, let found = LRCLib.lyrics(fromGet: first.0) { return .some(found) }
        guard first.1 == 200 || first.1 == 404 else { return nil }
        guard let second = await get(LRCLib.searchURL(title: info.title, artist: info.artist)) else { return nil }
        if second.1 == 200 { return .some(LRCLib.lyrics(fromSearch: second.0, duration: info.duration)) }
        return second.1 == 404 ? .some(nil) : nil
    }
}
