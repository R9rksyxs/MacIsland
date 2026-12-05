import Foundation

/// AppleScript de cada reproductor. Vive en la lógica para compilarlo en las pruebas.
public enum MediaScripts {
    /// Devuelve estado, título, artista, álbum, duración y posición, o "stopped".
    public static func status(_ source: MediaSource) -> String? {
        switch source {
        case .spotify, .appleMusic:
            return """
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
            return """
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
            return BrowserMedia.probeScript(bundleID: id)
        case .external:
            return nil
        }
    }

    public static var quickTimeToggle: String {
        """
        tell application id "\(MediaSource.quickTime.bundleID)"
            if playing of front document then
                pause front document
            else
                play front document
            end if
        end tell
        """
    }

    public static func quickTimeSeek(_ seconds: Int) -> String {
        "tell application id \"\(MediaSource.quickTime.bundleID)\" to set current time of front document to \(seconds)"
    }

    /// Orden de un solo verbo para Música y Spotify.
    public static func tell(_ source: MediaSource, _ command: String) -> String {
        "tell application id \"\(source.bundleID)\" to \(command)"
    }
}
