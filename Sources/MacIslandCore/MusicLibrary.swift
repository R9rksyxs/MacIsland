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

    public init(id: Int, title: String, artist: String) {
        self.id = id
        self.title = title
        self.artist = artist
    }
}

/// Playlists de la app Música mediante su diccionario AppleScript (API pública con permiso de Automatización).
/// Spotify no ofrece nada equivalente: su lista de playlists solo está en una API web con cuenta de desarrollador.
public enum MusicLibrary {
    public static let fieldSeparator: Character = "\u{1F}"
    public static let recordSeparator: Character = "\u{1E}"
    public static let maxTracks = 200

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
            if class of titleList is not list then set titleList to {titleList}
            if class of artistList is not list then set artistList to {artistList}
            set sep to character id 31
            set rec to character id 30
            set out to ""
            repeat with i from 1 to n
                set out to out & (item i of titleList) & sep & (item i of artistList) & rec
            end repeat
            return out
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
            return MusicTrackItem(id: offset + 1, title: title, artist: fields.count > 1 ? fields[1] : "")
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
