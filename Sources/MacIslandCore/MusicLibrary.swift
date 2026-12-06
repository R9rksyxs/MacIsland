import Foundation

public struct MusicPlaylist: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var count: Int

    public init(id: String, name: String, count: Int) {
        self.id = id
        self.name = name
        self.count = count
    }
}

public struct MusicTrackItem: Equatable, Identifiable, Sendable {
    /// Posición en la playlist, empezando en 1.
    public var id: Int
    public var title: String
    public var artist: String
    /// Identificador persistente de la pista en Música; permite reproducirla aunque cambie su posición.
    public var persistentID: String?

    public init(id: Int, title: String, artist: String, persistentID: String? = nil) {
        self.id = id
        self.title = title
        self.artist = artist
        self.persistentID = persistentID
    }
}

/// Playlists de la app Música mediante su diccionario AppleScript (API pública con permiso de Automatización).
/// Spotify no ofrece nada equivalente: su lista de playlists solo está en una API web con cuenta de desarrollador.
public enum MusicLibrary {
    public static let fieldSeparator: Character = "\u{1F}"
    public static let recordSeparator: Character = "\u{1E}"
    public static let maxTracks = 200
    public static let maxSearchResults = 100
    public static let maxQueryLength = 60

    private static let app = "com.apple.Music"

    public static let playlistsScript = """
    tell application id "\(app)"
        set sep to character id 31
        set rec to character id 30
        set out to ""
        repeat with p in (every user playlist whose special kind is none)
            set out to out & (persistent ID of p) & sep & (name of p) & sep & ((count of tracks of p) as text) & rec
        end repeat
        return out
    end tell
    """

    /// El identificador se interpola en el script: solo se aceptan dígitos hexadecimales.
    public static func isValid(id: String) -> Bool {
        (8...32).contains(id.count) && id.allSatisfy { $0.isHexDigit && $0.isASCII }
    }

    public static func tracksScript(playlistID id: String) -> String? {
        guard isValid(id: id) else { return nil }
        return """
        tell application id "\(app)"
            set p to first user playlist whose persistent ID is "\(id)"
            set n to count of tracks of p
            if n is 0 then return ""
            if n > \(maxTracks) then set n to \(maxTracks)
            set titleList to name of (tracks 1 thru n of p)
            set artistList to artist of (tracks 1 thru n of p)
            set idList to persistent ID of (tracks 1 thru n of p)
            if class of titleList is not list then set titleList to {titleList}
            if class of artistList is not list then set artistList to {artistList}
            if class of idList is not list then set idList to {idList}
            set sep to character id 31
            set rec to character id 30
            set out to ""
            repeat with i from 1 to n
                set out to out & (item i of titleList) & sep & (item i of artistList) & sep & (item i of idList) & rec
            end repeat
            return out
        end tell
        """
    }

    // MARK: - Búsqueda

    /// Quita lo que no sea texto visible y limita la longitud.
    public static func cleanQuery(_ raw: String) -> String {
        let scalars = raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let text = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
        return String(text.prefix(maxQueryLength))
    }

    /// Sin mayúsculas ni tildes, para comparar «Canción» con «cancion».
    public static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    /// Todas las palabras de la búsqueda deben aparecer en el título o en el artista.
    public static func matches(_ track: MusicTrackItem, query: String) -> Bool {
        let tokens = normalize(cleanQuery(query)).split(whereSeparator: { $0.isWhitespace })
        guard !tokens.isEmpty else { return true }
        let haystack = normalize(track.title + " " + track.artist)
        return tokens.allSatisfy { haystack.contains($0) }
    }

    public static func filter(_ tracks: [MusicTrackItem], query: String) -> [MusicTrackItem] {
        cleanQuery(query).isEmpty ? tracks : tracks.filter { matches($0, query: query) }
    }

    /// Literal de AppleScript: se escapan la barra y las comillas, así que el texto no puede salirse de él.
    public static func literal(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Palabra más larga de la búsqueda: Música filtra con ella y el resto se afina aquí.
    public static func searchKey(_ query: String) -> String? {
        cleanQuery(query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
            .max { $0.count < $1.count }
    }

    /// Busca en toda la playlist, también más allá de las primeras `maxTracks` pistas.
    public static func searchScript(playlistID id: String, query: String) -> String? {
        guard isValid(id: id), let key = searchKey(query) else { return nil }
        return """
        tell application id "\(app)"
            set p to first user playlist whose persistent ID is "\(id)"
            set hitList to (every track of p whose name contains \(literal(key)) or artist contains \(literal(key)))
            set n to count of hitList
            if n is 0 then return ""
            if n > \(maxSearchResults) then set n to \(maxSearchResults)
            set titleList to name of (items 1 thru n of hitList)
            set artistList to artist of (items 1 thru n of hitList)
            set idList to persistent ID of (items 1 thru n of hitList)
            if class of titleList is not list then set titleList to {titleList}
            if class of artistList is not list then set artistList to {artistList}
            if class of idList is not list then set idList to {idList}
            set sep to character id 31
            set rec to character id 30
            set out to ""
            repeat with i from 1 to n
                set out to out & (item i of titleList) & sep & (item i of artistList) & sep & (item i of idList) & rec
            end repeat
            return out
        end tell
        """
    }

    public static func playTrackScript(playlistID id: String, trackID: String) -> String? {
        guard isValid(id: id), isValid(id: trackID) else { return nil }
        return """
        tell application id "\(app)"
            set p to first user playlist whose persistent ID is "\(id)"
            play (first track of p whose persistent ID is "\(trackID)")
        end tell
        """
    }

    public static func playScript(playlistID id: String, shuffle: Bool) -> String? {
        guard isValid(id: id) else { return nil }
        return """
        tell application id "\(app)"
            set p to first user playlist whose persistent ID is "\(id)"
            \(shuffle ? "set shuffle enabled to true" : "")
            play p
        end tell
        """
    }

    public static func playTrackScript(playlistID id: String, index: Int) -> String? {
        guard isValid(id: id), (1...maxTracks).contains(index) else { return nil }
        return """
        tell application id "\(app)"
            set p to first user playlist whose persistent ID is "\(id)"
            play (track \(index) of p)
        end tell
        """
    }

    public static func parsePlaylists(_ output: String) -> [MusicPlaylist] {
        records(output).compactMap { fields in
            guard fields.count >= 3, isValid(id: fields[0]), !fields[1].isEmpty else { return nil }
            return MusicPlaylist(id: fields[0], name: fields[1], count: Int(MediaParsing.number(fields[2])))
        }
    }

    public static func parseTracks(_ output: String) -> [MusicTrackItem] {
        records(output).enumerated().compactMap { offset, fields in
            guard let title = fields.first, !title.isEmpty else { return nil }
            let pid = fields.count > 2 && isValid(id: fields[2]) ? fields[2] : nil
            return MusicTrackItem(id: offset + 1, title: title, artist: fields.count > 1 ? fields[1] : "", persistentID: pid)
        }
    }

    private static func records(_ output: String) -> [[String]] {
        output.split(separator: recordSeparator, omittingEmptySubsequences: true).compactMap { record in
            let text = record.trimmingCharacters(in: .newlines)
            return text.isEmpty ? nil
                : text.split(separator: fieldSeparator, omittingEmptySubsequences: false).map(String.init)
        }
    }
}
