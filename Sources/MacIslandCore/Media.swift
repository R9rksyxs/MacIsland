import Foundation

public enum MediaSource: Equatable, Sendable {
    case spotify, appleMusic
    case external(bundleID: String)

    public var bundleID: String {
        switch self {
        case .spotify: return "com.spotify.client"
        case .appleMusic: return "com.apple.Music"
        case .external(let id): return id
        }
    }
}

public struct NowPlaying: Equatable {
    public var source: MediaSource
    public var title: String
    public var artist: String
    public var album: String
    public var duration: TimeInterval
    public var anchorPosition: TimeInterval
    public var anchorDate: Date
    public var isPlaying: Bool

    public init(source: MediaSource, title: String, artist: String, album: String,
                duration: TimeInterval, position: TimeInterval, date: Date, isPlaying: Bool) {
        self.source = source
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = max(0, duration)
        self.anchorPosition = max(0, position)
        self.anchorDate = date
        self.isPlaying = isPlaying
    }

    /// Posición extrapolada, sin consultar de nuevo al reproductor.
    public func position(at now: Date) -> TimeInterval {
        let p = anchorPosition + (isPlaying ? max(0, now.timeIntervalSince(anchorDate)) : 0)
        return duration > 0 ? min(p, duration) : p
    }

    public var trackKey: String { "\(source.bundleID)|\(title)|\(artist)|\(album)" }
}

public enum MediaParsing {
    public static let fieldSeparator: Character = "\u{1F}"

    /// AppleScript escribe los decimales según la región (en España, con coma).
    public static func number(_ text: String) -> Double {
        Double(text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    /// Salida del script: estado, título, artista, álbum, duración, posición.
    public static func scriptOutput(_ output: String, source: MediaSource, now: Date) -> NowPlaying? {
        let parts = output.trimmingCharacters(in: .newlines)
            .split(separator: fieldSeparator, omittingEmptySubsequences: false)
            .map(String.init)
        guard parts.count >= 6, parts[0] != "stopped", !parts[1].isEmpty else { return nil }
        var duration = number(parts[4])
        if source == .spotify { duration /= 1000 }   // Spotify informa en milisegundos
        return NowPlaying(source: source, title: parts[1], artist: parts[2], album: parts[3],
                          duration: duration, position: number(parts[5]),
                          date: now, isPlaying: parts[0] == "playing")
    }

    /// Línea JSON de `media-control stream --micros --no-diff`.
    public static func externalLine(_ data: Data, now: Date) -> (info: NowPlaying?, artwork: Data?)? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let payload = root["payload"] as? [String: Any] else { return nil }
        guard let title = payload["title"] as? String, !title.isEmpty,
              let bundle = (payload["parentApplicationBundleIdentifier"] as? String)
                ?? (payload["bundleIdentifier"] as? String)
        else { return (nil, nil) }
        func seconds(_ key: String) -> Double {
            ((payload[key] as? NSNumber)?.doubleValue ?? 0) / 1_000_000
        }
        var anchor = now
        let stamp = seconds("timestampEpochMicros")
        if stamp > 0 { anchor = Date(timeIntervalSince1970: stamp) }
        let info = NowPlaying(source: .external(bundleID: bundle),
                              title: title,
                              artist: payload["artist"] as? String ?? "",
                              album: payload["album"] as? String ?? "",
                              duration: seconds("durationMicros"),
                              position: seconds("elapsedTimeMicros"),
                              date: anchor,
                              isPlaying: payload["playing"] as? Bool ?? false)
        let art = (payload["artworkData"] as? String).flatMap { Data(base64Encoded: $0) }
        return (info, art)
    }
}
