import Foundation

public struct LyricLine: Equatable, Sendable {
    /// Segundos desde el inicio de la canción; `nil` si la letra no está sincronizada.
    public var time: Double?
    public var text: String

    public init(time: Double?, text: String) {
        self.time = time
        self.text = text
    }
}

public struct Lyrics: Equatable, Sendable {
    public var lines: [LyricLine]
    public var synced: Bool

    public init(lines: [LyricLine], synced: Bool) {
        self.lines = lines
        self.synced = synced
    }

    /// Línea que suena en `position`; `nil` antes de la primera o si no hay sincronización.
    public func index(at position: Double) -> Int? {
        guard synced else { return nil }
        // Un poco de adelanto: la línea aparece justo cuando empieza a cantarse.
        let target = position + 0.25
        var low = 0, high = lines.count - 1, found: Int?
        while low <= high {
            let mid = (low + high) / 2
            if let t = lines[mid].time, t <= target { found = mid; low = mid + 1 } else { high = mid - 1 }
        }
        return found
    }
}

/// Letras de lrclib.net: servicio público y gratuito, sin clave, con letras sincronizadas.
public enum LRCLib {
    public static let userAgent = "MacIsland/1.3 (https://github.com/R9rksyxs/MacIsland)"

    public static func getURL(title: String, artist: String, album: String, duration: TimeInterval) -> URL? {
        var parts = URLComponents(string: "https://lrclib.net/api/get")
        var items = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        if !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
        if duration > 0 { items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        parts?.queryItems = items
        return parts?.url
    }

    public static func searchURL(title: String, artist: String) -> URL? {
        var parts = URLComponents(string: "https://lrclib.net/api/search")
        parts?.queryItems = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        return parts?.url
    }

    /// Respuesta de `/api/get`. `nil` si no hay letra o la pista es instrumental.
    public static func lyrics(fromGet data: Data) -> Lyrics? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return lyrics(from: object)
    }

    /// Respuesta de `/api/search`: se prefiere la de duración más parecida.
    public static func lyrics(fromSearch data: Data, duration: TimeInterval) -> Lyrics? {
        guard let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        let candidates = list.compactMap { item in lyrics(from: item).map { (item, $0) } }
        let close = candidates.first { item, found in
            found.synced && duration > 0 && abs(((item["duration"] as? NSNumber)?.doubleValue ?? -100) - duration) <= 4
        }
        return (close ?? candidates.first { $0.1.synced } ?? candidates.first)?.1
    }

    private static func lyrics(from object: [String: Any]) -> Lyrics? {
        if object["instrumental"] as? Bool == true { return nil }
        if let synced = object["syncedLyrics"] as? String {
            let lines = parseLRC(synced)
            if lines.count >= 2 { return Lyrics(lines: lines, synced: true) }
        }
        if let plain = object["plainLyrics"] as? String {
            let lines = plain.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                .map { LyricLine(time: nil, text: $0.trimmingCharacters(in: .whitespaces)) }
            if lines.contains(where: { !$0.text.isEmpty }) { return Lyrics(lines: lines, synced: false) }
        }
        return nil
    }

    /// Formato LRC: `[mm:ss.xx] texto`, con varias marcas por línea posibles.
    public static func parseLRC(_ text: String) -> [LyricLine] {
        var found: [(order: Int, line: LyricLine)] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            var rest = Substring(raw.trimmingCharacters(in: .whitespaces))
            var times: [Double] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                guard let t = timestamp(rest[rest.index(after: rest.startIndex)..<close]) else { break }
                times.append(t)
                rest = rest[rest.index(after: close)...]
            }
            guard !times.isEmpty else { continue }     // etiquetas como [ar:…] o líneas sueltas
            var content = String(rest)
            while let range = content.range(of: "<[0-9:.]+>", options: .regularExpression) {
                content.removeSubrange(range)          // marcas por palabra del LRC ampliado
            }
            content = content.trimmingCharacters(in: .whitespaces)
            for t in times { found.append((found.count, LyricLine(time: t, text: content))) }
        }
        return found.sorted { ($0.line.time ?? 0, $0.order) < ($1.line.time ?? 0, $1.order) }.map { $0.line }
    }

    private static func timestamp(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]),
              minutes >= 0, seconds >= 0, seconds < 100 else { return nil }
        return minutes * 60 + seconds
    }
}
